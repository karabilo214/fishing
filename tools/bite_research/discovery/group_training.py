"""Research-only joint feeding-group training; source response contracts stay separate."""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import platform
import sqlite3
from collections import Counter, defaultdict
from datetime import date
from pathlib import Path

import numpy as np

from .features import Frame
from .models import ModelError, poisson_deviance
from .neural import NeuralAdditive, NeuralComponent

ROOT = Path(__file__).resolve().parents[3]
HERE = Path(__file__).parent
CLUSTERS = (
    "party_cluster_hash",
    "probable_shared_outing_cluster_hash",
    "verified_event_session_cluster_hash",
    "party_session_cluster_hash",
    "site_day_cluster_sha256",
)


def digest(path):
    with Path(path).open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def noaa_names():
    from ..noaa_historical_pilot import NAMES
    from ..noaa_mixed_extension import EXACT_TARGETS
    from ..noaa_recent_five_target_baseline import TARGETS as FIVE
    from ..noaa_trait_extension import TARGETS

    result = dict(NAMES)
    for mapping in (EXACT_TARGETS, FIVE, TARGETS):
        result.update({code: pair[1] for code, pair in mapping.items()})
    review = json.loads((HERE.parent / "noaa_target_review.json").read_text())
    result.update(
        {"noaa_sp_code:" + m["source_code"]: m["scientific_name"] for m in review["mappings"]}
    )
    return result


def convert(row, profiles, names):
    """Never infer target, group zero, natural catch, or individual effort from catch lists."""
    if not row["rate_ready"]:
        return [], "not_rate_ready"
    if row["kind"] not in {"angling_session", "angler_site_day"}:
        return [], "not_count_session"
    if not row.get("local_date"):
        return [], "date_missing"
    date.fromisoformat(row["local_date"])
    effort = row["effort"]
    if type(effort) not in (float, int) or not math.isfinite(effort) or effort <= 0:
        return [], "invalid_effort"
    ctx = row["context"]
    if {"effort_denominator_unresolved", "design_discrepancy_unresolved"} & set(row["flags"]):
        return [], "fitting_blocker"
    targets = []
    for name in row["target_taxa"]:
        profile = profiles.get(name)
        override = row.get("target_group_override")
        if override or (profile and profile["status"] == "reviewed_typical_profile"):
            targets.append((name, override or profile["group"]))
    if not targets:
        return [], "reviewed_target_missing"
    source = row["source_id"]
    cluster = next((ctx[k] for k in CLUSTERS if ctx.get(k)), row["unit_key"])
    if source.startswith("noaa_mrip") and not ctx.get("party_cluster_hash"):
        return [], "party_identity_missing"
    family = "noaa_mrip" if source.startswith("noaa_mrip") else source
    outcomes = dict(row["outcomes"])
    if family == "noaa_mrip":
        outcomes = {names.get(k, k): v for k, v in outcomes.items()}
    result = []
    for name, group in targets:
        outcome = outcomes.get(name, {})
        count = outcome.get("count")
        if family == "noaa_mrip":
            count = outcome.get("source_unadjusted_count")
            if (
                count is None
                and ctx.get("explicit_unspecified_zero_record")
                and ctx.get("individual_unadjusted_total") == 0
            ):
                count = 0
        # These are declared source quantities, never relabelled natural captures.
        if count is None and len(targets) == 1:
            if row["effort_unit"] == "source_reported_outing_window_seconds":
                count = outcomes.get("reported_outing_quantity", {}).get("count")
            elif row["effort_unit"] == "source_reported_elapsed_seconds":
                count = outcomes.get("reported_catches", {}).get("reported_total_count")
                if count is None:
                    count = outcomes.get("source_reported_quantity", {}).get("count")
        if type(count) not in (float, int) or not math.isfinite(count) or count < 0:
            continue
        if count != int(count):
            continue
        # Scaling seconds to hours changes only the intercept, never the exposure basis.
        scaled = effort / 3600 if "seconds" in row["effort_unit"] else effort
        result.append(
            {
                "id": f"{source}:{row['unit_key']}:{name}",
                "cluster": f"{family}:{cluster}",
                "source": source,
                "cohort": f"{family}/{row['effort_unit']}",
                "species": f"{group}/{name}",
                "group": group,
                "date": row["local_date"],
                "waterbody": row["waterbody_key"],
                "count": count,
                "effort": scaled,
            }
        )
    return result, "eligible" if result else "target_point_count_missing"


def temporal_split(rows):
    """Forward split on whole dates; purge clusters crossing the boundary."""
    dates = sorted({r["date"] for r in rows})
    if len(dates) < 5:
        raise ModelError("insufficient_dates")
    boundary = dates[min(len(dates) - 1, max(1, int(len(dates) * 0.8)))]
    test_clusters = {r["cluster"] for r in rows if r["date"] >= boundary}
    train = [
        i for i, r in enumerate(rows) if r["date"] < boundary and r["cluster"] not in test_clusters
    ]
    test = [i for i, r in enumerate(rows) if r["date"] >= boundary]
    return train, test, boundary


def frame_for(rows, unit):
    # Cluster labels force the existing inner split to keep related rows together.
    # They are never encoded as waterbody effects or claimed as actual lakes.
    return Frame(
        y=np.array([r["count"] for r in rows], dtype=float),
        offset=np.log([r["effort"] for r in rows]),
        values={
            "day_of_year": np.array(
                [date.fromisoformat(r["date"]).timetuple().tm_yday for r in rows], dtype=float
            )
        },
        groups={
            "species": np.array([r["species"] for r in rows]),
            "waterbody": np.array([r["cluster"] for r in rows]),
        },
        order=np.array([r["date"] for r in rows]),
        effort_unit=unit,
        observation_ids=[r["cluster"] for r in rows],
    )


def paired_cluster_interval(y, baseline, candidate, clusters, seed, repeats=1000):
    """Paired cluster bootstrap on untouched test errors; no refitting or selection."""
    _, inverse = np.unique(clusters, return_inverse=True)
    n = int(inverse.max()) + 1
    losses = []
    for mu in (baseline, candidate):
        terms = mu - y
        positive = y > 0
        terms[positive] += y[positive] * np.log(y[positive] / mu[positive])
        losses.append(np.bincount(inverse, weights=2 * terms, minlength=n))
    rng = np.random.default_rng(seed)
    gains = []
    for _ in range(repeats):
        selected = rng.integers(0, n, size=n)
        base = losses[0][selected].sum()
        if base > 0:
            gains.append((base - losses[1][selected].sum()) / base)
    interval = np.quantile(gains, [0.025, 0.975]).tolist() if gains else None
    return {"clusters": n, "resamples": repeats, "relative_gain_ci95": interval}


def evaluate(rows, cohort, policy, output):
    train_idx, test_idx, boundary = temporal_split(rows)
    if len(train_idx) < 30 or len(test_idx) < 10:
        raise ModelError("insufficient_train_or_test")
    frame = frame_for(rows, cohort)
    train, test = frame.subset(train_idx), frame.subset(test_idx)
    known = set(train.groups["species"])
    keep = np.array([i for i, s in enumerate(test.groups["species"]) if s in known])
    if len(keep) < 10:
        raise ModelError("insufficient_seen_species_test")
    test = test.subset(keep)
    baseline = NeuralAdditive([], policy, random_effects=()).fit(train)
    candidate = NeuralAdditive(
        [NeuralComponent("season", ("day_of_year",))], policy, random_effects=()
    ).fit(train)
    mu0, mu1 = baseline.predict(test), candidate.predict(test)
    d0, d1 = poisson_deviance(test.y, mu0), poisson_deviance(test.y, mu1)
    by_group = {}
    for group in sorted({s.split("/")[0] for s in test.groups["species"]}):
        mask = np.array([s.startswith(group + "/") for s in test.groups["species"]])
        b, c = poisson_deviance(test.y[mask], mu0[mask]), poisson_deviance(test.y[mask], mu1[mask])
        by_group[group] = {
            "test_rows": int(mask.sum()),
            "baseline_deviance": b,
            "candidate_deviance": c,
            "relative_gain": (b - c) / b if b else None,
            "uncertainty": paired_cluster_interval(
                test.y[mask], mu0[mask], mu1[mask], test.groups["waterbody"][mask], policy["seed"]
            ),
        }
    # Save research weights, not a deployable discovery package.
    weights = {}
    for label, model in (("baseline", baseline), ("season", candidate)):
        for i, member in enumerate(model.members):
            for key, value in member.p.items():
                weights[f"{label}/{i}/{key}"] = value
    stem = hashlib.sha256(cohort.encode()).hexdigest()[:16]
    np.savez_compressed(output / f"{stem}.npz", **weights)
    (output / f"{stem}.json").write_text(
        json.dumps(
            {
                "cohort": cohort,
                "models": {
                    label: {
                        "stats": model.encoder.stats,
                        "levels": model.encoder.levels,
                        "description": model.describe(),
                    }
                    for label, model in (("baseline", baseline), ("season", candidate))
                },
            },
            indent=2,
            allow_nan=False,
        )
        + "\n"
    )
    return {
        "cohort": cohort,
        "rows": len(rows),
        "train_rows_including_inner_validation": len(train),
        "test_rows": len(test),
        "unseen_species_test_rows_excluded": len(test_idx) - len(test),
        "test_start": boundary,
        "train_end": max(train.order),
        "train_membership_sha256": hashlib.sha256(
            "\n".join(train.observation_ids).encode()
        ).hexdigest(),
        "test_membership_sha256": hashlib.sha256(
            "\n".join(test.observation_ids).encode()
        ).hexdigest(),
        "baseline_deviance": d0,
        "candidate_deviance": d1,
        "relative_gain": (d0 - d1) / d0 if d0 else None,
        "groups": by_group,
        "baseline_history": baseline.history,
        "candidate_history": candidate.history,
        "weights": f"{stem}.npz",
        "weights_sha256": digest(output / f"{stem}.npz"),
        "status": "exploratory_only",
        "waterbody_transfer_validated": False,
    }


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=ROOT / "research-data")
    parser.add_argument("--output", type=Path)
    args = parser.parse_args(argv)
    path = args.data / "pooled-corpus/corpus.sqlite"
    for suffix in ("-wal", "-journal"):
        if Path(str(path) + suffix).exists() and Path(str(path) + suffix).stat().st_size:
            raise ValueError("Active corpus journal")
    before = digest(path)
    profiles_path = HERE.parent / "feeding_profiles.json"
    profiles = {p["scientific_name"]: p for p in json.loads(profiles_path.read_text())["profiles"]}
    policy = json.loads((HERE / "policy.json").read_text())
    names = noaa_names()
    cohorts, exclusions = defaultdict(list), Counter()
    source_exclusions = defaultdict(Counter)
    scanned = 0
    with sqlite3.connect(f"file:{path.resolve()}?mode=ro", uri=True) as db:
        db.execute("PRAGMA query_only=ON")
        for (payload,) in db.execute("SELECT payload FROM units ORDER BY source_id, unit_key"):
            row = json.loads(payload)
            scanned += 1
            converted, reason = convert(row, profiles, names)
            exclusions[reason] += 1
            source_exclusions[row["source_id"]][reason] += 1
            for item in converted:
                cohorts[item["cohort"]].append(item)
    if digest(path) != before:
        raise ValueError("Corpus changed during export")
    output = args.output or args.data / "discovery/group-training-20261201"
    output.mkdir(parents=True, exist_ok=False)
    report = {
        "format": "feeding-group-training/v1",
        "corpus_sha256": before,
        "profiles_sha256": digest(profiles_path),
        "noaa_mapping_sha256": hashlib.sha256(
            json.dumps(names, sort_keys=True).encode()
        ).hexdigest(),
        "adapter_sha256": digest(Path(__file__)),
        "policy": policy,
        "python": platform.python_version(),
        "training_engine_sha256": digest(HERE / "neural.py"),
        "numpy": np.__version__,
        "scanned_units": scanned,
        "eligibility": dict(exclusions),
        "source_eligibility": {k: dict(v) for k, v in source_exclusions.items()},
        "response_rows_by_group": dict(
            Counter(r["group"] for rows in cohorts.values() for r in rows)
        ),
        "results": [],
        "not_fitted": [],
        "confirmed_rules": 0,
        "limitations": [
            "Only exact reviewed directed count responses with known exposure and dates are trainable; other source facts remain inventoried.",
            "Separate source/exposure cohorts; NOAA survey estimates are unweighted sample prediction, not population inference.",
            "Joint species intercepts and a shared seasonal curve within each cohort; no causal interpretation or weather model claimed.",
            "Source-reported quantities remain conditional on publication, decoys and actor scope; not natural personal CPUE.",
            "Forward dates and whole related clusters held out. Inner validation uses clusters, not invented lakes.",
            "No independent waterbody/region/source replication; five groups are not validated for production.",
            "Mass event responses require another likelihood; not fitted as Poisson counts.",
        ],
    }
    for cohort, rows in sorted(cohorts.items()):
        print(f"Training {cohort}: {len(rows)} responses", flush=True)
        try:
            result = evaluate(rows, cohort, policy, output)
            report["results"].append(result)
            print(f"Held-out gain: {result['relative_gain']}", flush=True)
        except ModelError as error:
            report["not_fitted"].append({"cohort": cohort, "rows": len(rows), "reason": str(error)})
        (output / "report.json").write_text(json.dumps(report, indent=2, allow_nan=False) + "\n")
    print(output / "report.json", flush=True)


if __name__ == "__main__":
    main()
