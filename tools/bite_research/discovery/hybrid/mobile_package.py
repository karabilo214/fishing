"""Export real fitted hybrid weights and honest phone-input held-out errors for Flutter."""

import argparse
import hashlib
import json
from collections import Counter
from datetime import date
from pathlib import Path

import numpy as np

from ..group_training import digest
from ..ordinal_activity import ActivityTargets, level_metrics
from ..validation_data import load
from ..validation_run import outer_folds
from .pipeline import HybridActivityModel
from .run import PILOT, ROOT

PHONE_FEATURES = {"season_sin", "season_cos", "moon_illuminated_fraction", "day_length"}


def reference(rows, month):
    values = {}
    for key in sorted({k for r in rows for k in r["features"]}):
        monthly = [
            r["features"][key]
            for r in rows
            if int(r["date"][5:7]) == month and key in r["features"]
        ]
        known = monthly or [r["features"][key] for r in rows if key in r["features"]]
        if all(type(v) in (float, int) for v in known):
            values[key] = float(np.median(known))
        else:
            known = [tuple(sorted(v)) if isinstance(v, (list, set)) else v for v in known]
            counts = Counter(known)
            values[key] = min(counts, key=lambda v: (-counts[v], str(v)))
    return values


def portable(model, rows, targets):
    encoder = model.neural_model.vectorizer
    names = sorted({r["species"] for r in rows})
    if len(names) != 1:
        raise ValueError("Mobile pilot requires a separate species model")
    species = names[0]
    numeric_ranges = {}
    for key in encoder.numeric:
        values = [
            float(r["features"][key]) for r in rows if type(r["features"].get(key)) in (int, float)
        ]
        if values:
            numeric_ranges[key] = [min(values), max(values)]
    return {
        "species": species,
        "scientific_name": species.split("/", 1)[1],
        "cohort": rows[0]["cohort"],
        "training_rows": len(rows),
        "training_months": sorted({int(r["date"][5:7]) for r in rows}),
        "numeric_ranges": numeric_ranges,
        "encoder": {
            key: getattr(encoder, key)
            for key in ("numeric", "stats", "categories", "collections", "species")
        },
        "weights": {key: value.tolist() for key, value in model.neural_model.p.items()},
        "biology_definitions": model.biology.definitions(species.split("/", 1)[1]),
        "biology_names": model.biological_model.names,
        "biology_coefficients": None
        if model.biological_model.coef is None
        else model.biological_model.coef.tolist(),
        "fusion_coefficients": None if model.fusion is None else model.fusion.coef.tolist(),
        "references": {str(month): reference(rows, month) for month in range(1, 13)},
        "activity_thresholds": targets.thresholds[species],
    }


def metrics(records):
    actual = [r["observed_level"] for r in records]
    result = {}
    for key in ("typical_level", "predicted_level"):
        predicted = [int(np.clip(np.floor(r[key] + 0.5), 0, 4)) for r in records]
        result[key] = level_metrics(actual, predicted)
    return result


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=ROOT / "research-data")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--parity", type=Path, required=True)
    parser.add_argument("--trained-on", default=date.today().isoformat())
    args = parser.parse_args(argv)
    date.fromisoformat(args.trained_on)
    cohorts, audit = load(args.data)
    package = {
        "format": "experimental-hybrid-mobile/v1",
        "experimental": True,
        "trained_on": args.trained_on,
        "corpus_sha256": audit["snapshot_sha256"],
        "code_sha256": {p.name: digest(p) for p in Path(__file__).parent.glob("*.py")},
        "models": [],
        "validation": [],
        "phone_features": sorted(PHONE_FEATURES),
        "validation_meaning": "Real held-out outcomes, phone-available inputs only; not training accuracy. Other locations/seasons/protocols remain experimental.",
    }
    parity = {"models": [], "cases": []}
    for cohort in sorted(PILOT):
        rows = cohorts[cohort]
        print(cohort, len(rows), flush=True)
        for scheme in ("unseen_waterbody", "future_time"):
            folds, _ = outer_folds(rows, scheme)
            records = []
            for label, train_i, test_i in folds:
                training = [rows[i] for i in train_i]
                targets = ActivityTargets(training)
                train = [r for r in training if targets.label(r) is not None]
                test = [rows[i] for i in test_i if targets.label(rows[i]) is not None]
                model = HybridActivityModel(scheme).fit(train, targets)
                model_id = len(parity["models"])
                parity["models"].append(portable(model, train, targets))
                for mode in ("native", "phone"):
                    inference = [
                        {k: v for k, v in r.items() if k not in {"count", "effort"}} for r in test
                    ]
                    if mode == "phone":
                        inference = [
                            {
                                **r,
                                "features": {
                                    k: v for k, v in r["features"].items() if k in PHONE_FEATURES
                                },
                            }
                            for r in inference
                        ]
                    predictions, scores = model.assess(inference), model.predict_scores(inference)
                    for i, r in enumerate(inference):
                        parity["cases"].append(
                            {
                                "model": model_id,
                                "date": r["date"],
                                "features": r["features"],
                                "index": predictions[i]["activity_index"],
                                "scores": {
                                    k: float(scores[k][i]) if np.isfinite(scores[k][i]) else None
                                    for k in ("biology", "neural", "fusion")
                                },
                            }
                        )
                        if mode == "phone":
                            records.append(
                                {
                                    "waterbody": label
                                    if scheme == "unseen_waterbody"
                                    else test[i]["verified_waterbody"],
                                    "observed_level": targets.label(test[i]),
                                    "predicted_level": float(scores["fusion"][i]),
                                    "index": predictions[i]["activity_index"],
                                    "typical_level": targets.median_baseline(r["species"]),
                                }
                            )
            package["validation"].append(
                {
                    "cohort": cohort,
                    "scheme": scheme,
                    "metrics": metrics(records),
                    "records": records,
                }
            )
        targets = ActivityTargets(rows)
        train = [r for r in rows if targets.label(r) is not None]
        model = HybridActivityModel("unseen_waterbody").fit(train, targets)
        package["models"].append(portable(model, train, targets))
    content = json.dumps(package, ensure_ascii=False, separators=(",", ":"), allow_nan=False) + "\n"
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(content)
    args.parity.parent.mkdir(parents=True, exist_ok=True)
    args.parity.write_text(json.dumps(parity, separators=(",", ":"), allow_nan=False) + "\n")
    print(args.output, hashlib.sha256(content.encode()).hexdigest(), flush=True)
    for item in package["validation"]:
        print(
            item["cohort"],
            item["scheme"],
            {k: v["mean_absolute_level_error"] for k, v in item["metrics"].items()},
            flush=True,
        )


if __name__ == "__main__":
    main()
