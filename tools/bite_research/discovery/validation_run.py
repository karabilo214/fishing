"""Audit the whole corpus, validate unseen lakes and future dates, report absolute errors."""

from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path

import numpy as np

from .group_training import digest, paired_cluster_interval, temporal_split
from .models import ModelError, poisson_deviance
from .validation_data import GROUPS, load
from .validation_model import MaskedCountModel, group_mean_predict

HERE = Path(__file__).parent
ROOT = HERE.parents[2]


def hashed(value):
    return hashlib.sha256(value.encode()).hexdigest()


def metrics(y, prediction):
    y, prediction = np.asarray(y, dtype=float), np.asarray(prediction, dtype=float)
    if not len(y) or np.any(~np.isfinite(prediction)) or np.any(prediction < 0):
        raise ValueError("Metrics need nonempty finite nonnegative predictions")
    errors = np.abs(prediction - y)
    zeros = y == 0
    rounded_zero = prediction < 0.5
    return {
        "response_rows": len(y),
        "actual_mean_fish": float(y.mean()),
        "prediction_mean_fish": float(prediction.mean()),
        "mae_fish": float(errors.mean()),
        "rmse_fish": float(np.sqrt(np.mean((prediction - y) ** 2))),
        "median_absolute_error_fish": float(np.median(errors)),
        "absolute_error_p90_fish": float(np.quantile(errors, 0.9)),
        "within_one_fish_fraction": float((errors <= 1).mean()),
        "within_two_fish_fraction": float((errors <= 2).mean()),
        "mean_signed_error_fish": float((prediction - y).mean()),
        "poisson_deviance": poisson_deviance(y, np.maximum(prediction, 1e-12)),
        "observed_zero_rows": int(zeros.sum()),
        "observed_zero_fraction": float(zeros.mean()),
        "actual_zero_mean_prediction_fish": float(prediction[zeros].mean())
        if zeros.any()
        else None,
        "actual_zero_within_one_fish_fraction": float((prediction[zeros] <= 1).mean())
        if zeros.any()
        else None,
        "rounded_zero_recall": float(rounded_zero[zeros].mean()) if zeros.any() else None,
        "rounded_zero_precision": float(zeros[rounded_zero].mean()) if rounded_zero.any() else None,
        "rounded_zero_threshold": "expected count < 0.5; descriptive rounding, not a calibrated no-catch probability",
    }


def purge_clusters(rows, train, test):
    blocked = {rows[i]["cluster"] for i in test}
    return [i for i in train if rows[i]["cluster"] not in blocked]


def outer_folds(rows, scheme):
    if scheme == "future_time":
        try:
            train, test, boundary = temporal_split(rows)
            return [(boundary, train, test)], None
        except ModelError as error:
            return [], str(error)
    known = [i for i, row in enumerate(rows) if row["verified_waterbody"]]
    lakes = sorted({rows[i]["verified_waterbody"] for i in known})
    if len(lakes) < 2:
        return [], "fewer_than_two_verified_waterbodies"
    folds = []
    for lake in lakes:
        test = [i for i in known if rows[i]["verified_waterbody"] == lake]
        train = [i for i in known if rows[i]["verified_waterbody"] != lake]
        folds.append((lake, purge_clusters(rows, train, test), test))
    return folds, None


def inner_split(rows, outer_scheme):
    if outer_scheme == "unseen_waterbody":
        lakes = sorted(
            {r["verified_waterbody"] for r in rows if r["verified_waterbody"]}, key=hashed
        )
        if len(lakes) >= 3:
            held = set(lakes[: max(1, round(len(lakes) * 0.25))])
            val = [i for i, r in enumerate(rows) if r["verified_waterbody"] in held]
            train = purge_clusters(
                rows, [i for i, r in enumerate(rows) if r["verified_waterbody"] not in held], val
            )
            return train, val, "waterbody"
    train, val, _ = temporal_split(rows)
    return train, val, "forward_time"


def evaluate_fold(rows, label, train_idx, test_idx, scheme, policy, output):
    train, test = [rows[i] for i in train_idx], [rows[i] for i in test_idx]
    if len(train) < 12 or not test:
        raise ModelError("fewer_than_12_outer_training_rows_or_empty_test")
    # Unseen species are disclosed instead of scored with an arbitrary intercept.
    seen_species = {r["species"] for r in train}
    excluded = sum(r["species"] not in seen_species for r in test)
    test = [r for r in test if r["species"] in seen_species]
    if not test:
        raise ModelError("no_test_species_seen_in_training")
    fit_idx, val_idx, inner_scheme = inner_split(train, scheme)
    fit, validation = [train[i] for i in fit_idx], [train[i] for i in val_idx]
    if len(fit) < 5 or not validation:
        raise ModelError("insufficient_inner_split")
    if {r["cluster"] for r in train} & {r["cluster"] for r in test}:
        raise ValueError("Outer cluster leakage")
    if {r["cluster"] for r in fit} & {r["cluster"] for r in validation}:
        raise ValueError("Inner cluster leakage")
    if scheme == "unseen_waterbody" and {r["verified_waterbody"] for r in train} & {
        r["verified_waterbody"] for r in test
    }:
        raise ValueError("Outer waterbody leakage")
    if scheme == "future_time" and max(r["date"] for r in train) >= min(r["date"] for r in test):
        raise ValueError("Outer time leakage")
    baseline, rates = group_mean_predict(train, test)
    model = MaskedCountModel(policy).fit(fit, validation).refit(train)
    prediction = model.predict(test)
    y = np.array([r["count"] for r in test], dtype=float)
    result_groups = {}
    for group in sorted({r["group"] for r in test}):
        mask = np.array([r["group"] == group for r in test])
        result_groups[group] = {
            "mean_rate": metrics(y[mask], baseline[mask]),
            "full_neural": metrics(y[mask], prediction[mask]),
            "paired_cluster_deviance_gain": paired_cluster_interval(
                y[mask],
                baseline[mask],
                prediction[mask],
                np.array([r["cluster"] for r in test])[mask],
                policy["seed"],
                policy["bootstrap_replicates"],
            ),
        }
    fold_id = hashed(rows[0]["cohort"] + scheme + label)[:20]
    parameters = {
        f"seed{member}/{key}": value
        for member, network in enumerate(model.members)
        for key, value in network.p.items()
    }
    np.savez_compressed(output / f"{fold_id}.npz", **parameters)
    (output / f"{fold_id}.model.json").write_text(
        json.dumps(model.describe(), indent=2, allow_nan=False) + "\n"
    )
    with np.load(output / f"{fold_id}.npz", allow_pickle=False) as archive:
        restored = MaskedCountModel.restore(model.describe(), archive)
        inference_rows = [{k: v for k, v in row.items() if k != "count"} for row in test]
        if not np.array_equal(restored.predict(inference_rows), prediction):
            raise ValueError("Saved model inference differs from scored predictions")
    # Private local row comparisons; no coordinates, names, URLs, dates or original IDs.
    predictions = [
        {
            "response_hash": hashed(row["id"]),
            "cluster_hash": hashed(row["cluster"]),
            "waterbody_hash": hashed(row["verified_waterbody"])
            if row["verified_waterbody"]
            else None,
            "group": row["group"],
            "species": row["species"].split("/", 1)[1],
            "effort_source_units_scaled_to_hours_where_seconds": row["effort"],
            "actual_count": row["count"],
            "mean_rate_prediction": float(baseline[i]),
            "full_prediction": float(prediction[i]),
        }
        for i, row in enumerate(test)
    ]
    (output / f"{fold_id}.predictions.json").write_text(
        json.dumps(predictions, indent=2, allow_nan=False) + "\n"
    )
    return {
        "fold_id": fold_id,
        "held_out": label,
        "scheme": scheme,
        "outer_training_rows": len(train),
        "test_rows": len(test),
        "unseen_species_test_rows_excluded": excluded,
        "train_waterbodies": sorted(
            {r["verified_waterbody"] for r in train if r["verified_waterbody"]}
        ),
        "test_waterbodies": sorted(
            {r["verified_waterbody"] for r in test if r["verified_waterbody"]}
        ),
        "train_end": max(r["date"] for r in train),
        "test_start": min(r["date"] for r in test),
        "inner_split_scheme": inner_scheme,
        "inner_fit_rows": len(fit),
        "inner_validation_rows": len(validation),
        "cluster_overlap": 0,
        "waterbody_overlap": len(
            {r["verified_waterbody"] for r in train if r["verified_waterbody"]}
            & {r["verified_waterbody"] for r in test if r["verified_waterbody"]}
        ),
        "train_membership_sha256": hashed("\n".join(r["id"] for r in train)),
        "test_membership_sha256": hashed("\n".join(r["id"] for r in test)),
        "groups": result_groups,
        "model": model.describe(),
        "mean_rate_model": rates,
        "test_domain": model.encoder.diagnostics(test),
        "saved_model_inference_matches_exactly": True,
        "weights_sha256": digest(output / f"{fold_id}.npz"),
        "predictions_sha256": digest(output / f"{fold_id}.predictions.json"),
        "underpowered": len(train) < policy["min_observations"] or len(test) < 15,
    }, predictions


def paired_absolute_interval(rows, repeats, seed):
    """Absolute-error difference in fish, resampling entire source-session clusters."""
    labels, inverse = np.unique([r["cluster_hash"] for r in rows], return_inverse=True)
    counts = np.bincount(inverse)
    baseline = np.bincount(
        inverse, weights=[abs(r["actual_count"] - r["mean_rate_prediction"]) for r in rows]
    )
    candidate = np.bincount(
        inverse, weights=[abs(r["actual_count"] - r["full_prediction"]) for r in rows]
    )
    rng = np.random.default_rng(seed)
    differences = []
    for _ in range(repeats):
        sample = rng.integers(0, len(labels), size=len(labels))
        differences.append(
            float((candidate[sample].sum() - baseline[sample].sum()) / counts[sample].sum())
        )
    return {
        "mae_difference_full_minus_mean_fish": float(
            (candidate.sum() - baseline.sum()) / counts.sum()
        ),
        "ci95_fish": np.quantile(differences, [0.025, 0.975]).tolist(),
        "resamples": repeats,
        "clusters": len(labels),
        "meaning": "Negative is lower absolute error; conditional test-sample uncertainty, no refitting.",
    }


def aggregate(predictions, repeats=2000, seed=20261130, scheme="future_time"):
    result = {}
    for group in sorted({r["group"] for r in predictions}):
        rows = [r for r in predictions if r["group"] == group]
        if len({r["response_hash"] for r in rows}) != len(rows):
            raise ValueError("Repeated response in pooled outer tests")
        y = np.array([r["actual_count"] for r in rows])
        result[group] = {
            "test_response_rows": len(rows),
            "test_clusters": len({r["cluster_hash"] for r in rows}),
            "test_verified_waterbodies": len(
                {r["waterbody_hash"] for r in rows if r["waterbody_hash"]}
            ),
            "paired_absolute_error": {
                **paired_absolute_interval(
                    [{**r, "cluster_hash": r["waterbody_hash"]} for r in rows]
                    if scheme == "unseen_waterbody"
                    else rows,
                    repeats,
                    seed,
                ),
                "resampling_unit": "waterbody"
                if scheme == "unseen_waterbody"
                else "source_session_cluster",
            },
            "mean_rate": metrics(y, np.array([r["mean_rate_prediction"] for r in rows])),
            "full_neural": metrics(y, np.array([r["full_prediction"] for r in rows])),
        }
    return result


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=ROOT / "research-data")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--audit-only", action="store_true")
    args = parser.parse_args(argv)
    args.output.mkdir(parents=True, exist_ok=False)
    cohorts, audit = load(args.data)
    policy = json.loads((HERE / "policy.json").read_text())
    report = {
        "format": "independent-group-validation/v1",
        "audit": audit,
        "policy": policy,
        "source_code_sha256": {
            p.name: digest(p)
            for p in [
                Path(__file__),
                HERE / "validation_data.py",
                HERE / "validation_model.py",
                HERE / "neural.py",
            ]
        },
        "runs": [],
        "confirmed_rules": 0,
        "limitations": [
            "Retrospective research evaluation; prior temporal test results have already been inspected, not a fresh confirmatory study.",
            "No outcome-based hyperparameter tuning on outer test data. Epochs chosen on inner validation and refitted on all outer-training rows.",
            "Models predict expected source counts, not deterministic catches or calibrated bite probabilities.",
            "Protocols, source selections and exposure bases remain separate; source-specific errors are not pooled into one worldwide accuracy.",
            "Missing factors contribute no learned component; factor coverage is reported, not silently imputed.",
            "No policy for releasing coefficients has been relaxed. Independent study replication remains required.",
        ],
    }
    path = args.output / "report.json"
    path.write_text(json.dumps(report, indent=2, allow_nan=False) + "\n")
    print(f"Audited {audit['scanned_units']} units; {audit['response_rows_by_group']}", flush=True)
    if args.audit_only:
        return
    for cohort, rows in sorted(cohorts.items()):
        for scheme in ("unseen_waterbody", "future_time"):
            folds, reason = outer_folds(rows, scheme)
            run = {
                "cohort": cohort,
                "scheme": scheme,
                "unusable_reason": reason,
                "folds": [],
                "skipped": [],
                "groups": {},
                "unknown_waterbody_rows_excluded_from_lake_test": sum(
                    r["verified_waterbody"] is None for r in rows
                )
                if scheme == "unseen_waterbody"
                else 0,
            }
            pooled = []
            for label, train, test in folds:
                print(
                    f"{cohort} / {scheme} / {label}: train={len(train)}, test={len(test)}",
                    flush=True,
                )
                try:
                    fold, predictions = evaluate_fold(
                        rows, label, train, test, scheme, policy, args.output
                    )
                    run["folds"].append(fold)
                    pooled += predictions
                    print(
                        {
                            g: {m: round(v[m]["mae_fish"], 4) for m in ("mean_rate", "full_neural")}
                            for g, v in fold["groups"].items()
                        },
                        flush=True,
                    )
                except ModelError as error:
                    run["skipped"].append(
                        {
                            "held_out": label,
                            "reason": str(error),
                            "training_rows": len(train),
                            "test_rows": len(test),
                        }
                    )
            run["groups"] = aggregate(
                pooled, policy["bootstrap_replicates"], policy["seed"], scheme
            )
            report["runs"].append(run)
            path.write_text(json.dumps(report, indent=2, allow_nan=False) + "\n")
    report["group_validation_status"] = {}
    for group in GROUPS:
        lakes = [
            r for r in report["runs"] if r["scheme"] == "unseen_waterbody" and group in r["groups"]
        ]
        times = [r for r in report["runs"] if r["scheme"] == "future_time" and group in r["groups"]]
        report["group_validation_status"][group] = {
            "lake_test_cohorts": len(lakes),
            "time_test_cohorts": len(times),
            "new_lake_test_response_rows": sum(
                r["groups"][group]["test_response_rows"] for r in lakes
            ),
            "confirmed_for_production": False,
            "missing_lake_test_reason": None
            if lakes
            else "insufficient_verified_waterbodies_with_aligned_species_count_and_exposure",
        }
    path.write_text(json.dumps(report, indent=2, allow_nan=False) + "\n")
    print(path, flush=True)


if __name__ == "__main__":
    main()
