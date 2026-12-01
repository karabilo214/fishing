"""Train the species-conditioned shared activity model on every audited response cohort."""

import argparse
import json
import sqlite3
from collections import Counter, defaultdict
from datetime import date
from pathlib import Path

import numpy as np

from ..ordinal_activity import ActivityTargets, level_metrics
from ..validation_data import load
from ..validation_run import temporal_split
from .biology import BiologicalEngine
from .mobile_package import reference
from .models import (
    BiologicalReadout,
    JointActivityNetwork,
    LearnedFusion,
    Vectorizer,
    activity_index_from_score,
)

SHARED = "shared/all_species"
PHONE = {
    "season_sin",
    "season_cos",
    "moon_illuminated_fraction",
    "day_length",
    "time_sin",
    "time_cos",
    "waterbody_mean_depth_m",
}


def catalog(path):
    connection = sqlite3.connect(f"file:{path}?mode=ro", uri=True)
    result = {}
    by_id = {}
    languages = {"rus": "ru", "eng": "en", "deu": "de", "ukr": "uk"}
    for name, payload in connection.execute(
        "SELECT scientific_name, payload FROM species WHERE extinct IS NULL OR extinct = 0"
    ):
        p = json.loads(payload)
        context = {"taxon_name": name}
        for field in ("family", "order"):
            if p["classification"].get(field):
                context["taxon_" + field] = p["classification"][field]
        for field, evidence in p.get("environment", {}).items():
            if isinstance(evidence.get("value"), bool):
                context["habitat_" + field] = evidence["value"]
        names = {}
        for item in p.get("common_names", []):
            lang = languages.get(item["language"])
            if lang and lang not in names:
                names[lang] = item["name"]
        by_id[p["id"]] = name
        result[name] = {
            "context": context,
            "names": names,
            "source": p.get("classification_source_id"),
        }
    connection.close()
    biology_path = path.with_name("empirical-fishbase-1000.sqlite")
    if biology_path.exists():
        candidates = defaultdict(Counter)
        evidence = defaultdict(list)
        biological = sqlite3.connect(f"file:{biology_path}?mode=ro", uri=True)
        for (payload,) in biological.execute(
            "SELECT payload FROM records WHERE kind = 'biological_fact'"
        ):
            record = json.loads(payload)
            name = by_id.get(record.get("species_id"))
            if name is None or record.get("source_table") != "ecology":
                continue
            values = record.get("values", {})
            for field in ("FeedingType", "Herbivory2"):
                value = values.get(field)
                if isinstance(value, str) and value.strip():
                    candidates[(name, "trait_" + field)].update([value])
                    evidence[(name, "trait_" + field)].append(
                        {
                            "provider_taxon_id": record.get("provider_taxon_id"),
                            "table": "ecology",
                            "field": field,
                            "value": value,
                            "references": values.get("EcologyRefNo"),
                            "scope": "species_categorical_context_not_local_measurement",
                        }
                    )
        biological.close()
        for (name, field), counts in candidates.items():
            result[name]["context"][field] = min(counts, key=lambda v: (-counts[v], v))
            result[name].setdefault("trait_sources", {})[field] = evidence[(name, field)]
    return result


def dynamic(row):
    features = dict(row["features"])
    if "session_midpoint" in features:
        phase = 2 * np.pi * features.pop("session_midpoint") / 1440
        features["time_sin"], features["time_cos"] = float(np.sin(phase)), float(np.cos(phase))
    if "historical_waterbody_mean_depth" in features:
        features["waterbody_mean_depth_m"] = features.pop("historical_waterbody_mean_depth")
    return {**row, "features": features}


class SharedModel:
    def __init__(self, taxa, epochs=160):
        self.taxa, self.epochs, self.biology = taxa, epochs, BiologicalEngine()

    def prepare(self, rows):
        prepared = []
        for row in rows:
            name = row["species"].split("/", 1)[-1]
            context = self.taxa.get(name, {}).get("context", {"taxon_name": name})
            bio = self.biology.assess(row)
            features = {
                **row["features"],
                **context,
                **{"bio_" + key: value for key, value in bio["features"].items()},
            }
            prepared.append({**row, "species": SHARED, "features": features})
        return prepared

    def fit(self, rows, targets, learn_fusion=True):
        fusion = None
        if learn_fusion:
            inner_train, inner_test = [], []
            for cohort in sorted({r["cohort"] for r in rows}):
                subset = [r for r in rows if r["cohort"] == cohort]
                if len(subset) < 15:
                    continue
                ti, vi, _ = temporal_split(subset)
                inner_train.extend(subset[i] for i in ti)
                inner_test.extend(subset[i] for i in vi)
            blocked = {r["cluster"] for r in inner_test}
            inner_train = [r for r in inner_train if r["cluster"] not in blocked]
            if len(inner_train) >= 15 and len(inner_test) >= 8:
                inner = SharedModel(self.taxa, epochs=80).fit(
                    inner_train, targets, learn_fusion=False
                )
                scores = inner.scores(inner_test)
                counts = Counter(r["cohort"] for r in inner_test)
                fusion = LearnedFusion().fit(
                    scores["biology"],
                    scores["neural"],
                    [self.biology.assess(r)["coverage"] for r in inner_test],
                    np.ones(len(inner_test)),
                    [targets[r["cohort"]].label(r) for r in inner_test],
                    [1 / counts[r["cohort"]] for r in inner_test],
                )
        self.rows = rows
        y = np.array([targets[r["cohort"]].label(r) for r in rows], dtype=float)
        counts = Counter(r["cohort"] for r in rows)
        weights = np.array([1 / counts[r["cohort"]] for r in rows])
        self.neural = JointActivityNetwork(epochs=self.epochs).fit(self.prepare(rows), y, weights)
        assessments = [self.biology.assess(r) for r in rows]
        self.biological = BiologicalReadout().fit(assessments, y, weights)
        self.fusion = fusion
        self.support = Counter(r["species"].split("/", 1)[-1] for r in rows)
        return self

    def scores(self, rows):
        assessments = [self.biology.assess(r) for r in rows]
        b = self.biological.predict(assessments)
        n = self.neural.predict(self.prepare(rows))
        coverage = np.array([a["coverage"] for a in assessments])
        f = n if self.fusion is None else self.fusion.predict(b, n, coverage, np.ones(len(rows)))
        return {"biology": b, "neural": n, "fusion": f}

    def refs(self, rows):
        groups = defaultdict(list)
        for row in rows:
            name = row["species"].split("/", 1)[-1]
            groups["all"].append(row)
            groups["species/" + name].append(row)
            context = self.taxa.get(name, {}).get("context", {})
            for key in ("family", "order"):
                if context.get("taxon_" + key):
                    groups[key + "/" + context["taxon_" + key]].append(row)
        return {
            key: {str(m): reference(values, m) for m in range(1, 13)}
            for key, values in groups.items()
        }

    def neutral(self, rows, references):
        output = []
        for row in rows:
            name = row["species"].split("/", 1)[-1]
            context = self.taxa.get(name, {}).get("context", {})
            key = next(
                k
                for k in [
                    "species/" + name,
                    "family/" + str(context.get("taxon_family")),
                    "order/" + str(context.get("taxon_order")),
                    "all",
                ]
                if k in references
            )
            typical = references[key][str(int(row["date"][5:7]))]
            output.append(
                {**row, "features": {k: typical.get(k, v) for k, v in row["features"].items()}}
            )
        return output

    def export(self):
        encoder = self.neural.vectorizer
        return {
            "species": SHARED,
            "scientific_name": "__shared__",
            "training_rows": len(self.rows),
            "species_support": dict(self.support),
            "fusion_support": 1,
            "training_months": sorted({int(r["date"][5:7]) for r in self.rows}),
            "numeric_ranges": {
                key: [min(v), max(v)]
                for key in encoder.numeric
                if (
                    v := [
                        float(r["features"][key])
                        for r in self.rows
                        if type(r["features"].get(key)) in (float, int)
                    ]
                )
            },
            "encoder": {
                key: getattr(encoder, key)
                for key in ("numeric", "stats", "categories", "collections", "species")
            },
            "weights": {key: v.tolist() for key, v in self.neural.p.items()},
            "biology_names": self.biological.names,
            "biology_coefficients": None
            if self.biological.coef is None
            else self.biological.coef.tolist(),
            "fusion_coefficients": None if self.fusion is None else self.fusion.coef.tolist(),
            "references": self.refs(self.rows)["all"],
            "reference_groups": self.refs(self.rows),
            "biology_profiles": {
                name: self.biology.definitions(name) for name in self.biology.profiles
            },
            "use_biological_features": True,
        }


def restore(bundle):
    """Restore frozen parameters for cross-runtime checks without retraining."""
    model = SharedModel(bundle["taxa"])
    data = bundle["shared_model"]
    model.neural = JointActivityNetwork()
    model.neural.p = {k: np.asarray(v) for k, v in data["weights"].items()}
    model.neural.vectorizer = Vectorizer.__new__(Vectorizer)
    for key, value in data["encoder"].items():
        setattr(model.neural.vectorizer, key, value)
    model.biological = BiologicalReadout()
    model.biological.names = data["biology_names"]
    model.biological.coef = (
        None if data["biology_coefficients"] is None else np.asarray(data["biology_coefficients"])
    )
    model.fusion = None
    if data["fusion_coefficients"] is not None:
        model.fusion = LearnedFusion()
        model.fusion.coef = np.asarray(data["fusion_coefficients"])
    return model


def parity(bundle, rows, output):
    model = restore(bundle)
    selected = []
    for name in sorted({r["species"] for r in rows}):
        selected += [r for r in rows if r["species"] == name][-3:]
    selected = [
        {
            **r,
            "features": {
                k: v for k, v in r["features"].items() if k in PHONE or k == "water_temperature"
            },
        }
        for r in selected
    ]
    scores = model.scores(selected)
    typical = model.scores(model.neutral(selected, bundle["shared_model"]["reference_groups"]))
    cases = []
    for i, row in enumerate(selected):

        def clean(value):
            return float(value) if np.isfinite(value) else None

        cases.append(
            {
                "scientific_name": row["species"].split("/", 1)[-1],
                "date": row["date"],
                "features": row["features"],
                "scores": {k: clean(v[i]) for k, v in scores.items()},
                "index": activity_index_from_score(scores["fusion"][i], typical["fusion"][i]),
            }
        )
    output.write_text(json.dumps({"cases": cases}, ensure_ascii=False, allow_nan=False) + "\n")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=Path("research-data"))
    parser.add_argument(
        "--output", type=Path, default=Path("mobile/assets/models/hybrid_activity.json")
    )
    parser.add_argument("--parity-only", type=Path)
    args = parser.parse_args(argv)
    taxa = catalog(args.data / "fishtactix-species.sqlite")
    cohorts, audit = load(args.data)
    rows = [dynamic(r) for cohort in cohorts.values() for r in cohort]
    if args.parity_only:
        parity(json.loads(args.output.read_text()), rows, args.parity_only)
        return
    targets = {c: ActivityTargets([r for r in rows if r["cohort"] == c]) for c in cohorts}
    # Constant outcomes cannot define ordinal boundaries; keep their audit count explicit.
    usable = [r for r in rows if targets[r["cohort"]].label(r) is not None]
    train, test = [], []
    for cohort in cohorts:
        group = [r for r in usable if r["cohort"] == cohort]
        if len(group) < 15:
            continue
        ti, vi, _ = temporal_split(group)
        train += [group[i] for i in ti]
        test += [group[i] for i in vi]
    blocked = {r["cluster"] for r in test}
    train = [r for r in train if r["cluster"] not in blocked]
    training_targets = {c: ActivityTargets([r for r in train if r["cohort"] == c]) for c in cohorts}
    train = [r for r in train if training_targets[r["cohort"]].label(r) is not None]
    test = [r for r in test if training_targets[r["cohort"]].label(r) is not None]
    print("Fitting shared validation:", len(train), len(test), flush=True)
    model = SharedModel(taxa).fit(train, training_targets)
    inference = [{k: v for k, v in r.items() if k not in {"count", "effort"}} for r in test]
    inference = [
        {**r, "features": {k: v for k, v in r["features"].items() if k in PHONE}} for r in inference
    ]
    score = model.scores(inference)["fusion"]
    typical = model.scores(model.neutral(inference, model.refs(train)))["fusion"]
    records = []
    for i, row in enumerate(test):
        target = training_targets[row["cohort"]]
        records.append(
            {
                "scientific_name": row["species"].split("/", 1)[-1],
                "cohort": row["cohort"],
                "observed_level": target.label(row),
                "predicted_level": float(score[i]),
                "index": activity_index_from_score(float(score[i]), float(typical[i])),
                "typical_level": target.median_baseline(row["species"]),
            }
        )

    def describe(records):
        actual = [r["observed_level"] for r in records]
        return {
            key: level_metrics(
                actual, [int(np.clip(np.floor(r[key] + 0.5), 0, 4)) for r in records]
            )
            for key in ["predicted_level", "typical_level"]
        }

    validation = {
        "scheme": "future_time_all_cohorts",
        "metrics": describe(records),
        "by_species": {},
        "records": records[:60],
    }
    for name in sorted({r["scientific_name"] for r in records}):
        selected = [r for r in records if r["scientific_name"] == name]
        validation["by_species"][name] = {"metrics": describe(selected), "records": selected[:10]}
    print("Validation:", validation["metrics"], flush=True)
    print(
        "Final refit:",
        len(usable),
        "species",
        len({r["species"].split("/", 1)[-1] for r in usable}),
        flush=True,
    )
    final = SharedModel(taxa).fit(usable, targets)
    bundle = json.loads(args.output.read_text())
    bundle.update(
        shared_model=final.export(),
        taxa=taxa,
        shared_validation=validation,
        shared_training={
            "responses": len(usable),
            "cohorts": len(cohorts),
            "ungradable_responses": len(rows) - len(usable),
            "corpus_sha256": audit["snapshot_sha256"],
            "trained_on": date.today().isoformat(),
            "weighting": "equal source/protocol cohorts; within-species/protocol training quantiles",
            "held_out_clusters_disjoint": True,
        },
    )
    args.output.write_text(
        json.dumps(bundle, ensure_ascii=False, separators=(",", ":"), allow_nan=False) + "\n"
    )
    print("Exported", args.output, flush=True)


if __name__ == "__main__":
    main()
