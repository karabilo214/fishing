"""Independent validation of five observed activity levels, with frozen and ordinal models."""

from __future__ import annotations

import argparse
import json
from collections import Counter
from pathlib import Path

import numpy as np

from .activity_validation import activity_scores
from .group_training import digest
from .models import ModelError
from .ordinal_activity import ActivityTargets, OrdinalActivityModel, level_metrics
from .validation_data import GROUPS, load
from .validation_model import MaskedCountModel
from .validation_run import hashed, inner_split, outer_folds

HERE = Path(__file__).parent
ROOT = HERE.parents[2]


def isotonic_fit(x, y):
    """Monotone training-only readout of frozen relative scores into ordered levels."""
    values = sorted(set(x))
    blocks = []
    for i, value in enumerate(values):
        targets = [target for score, target in zip(x, y, strict=True) if score == value]
        blocks.append([i, i, len(targets), float(sum(targets))])
        while len(blocks) > 1 and blocks[-2][3] / blocks[-2][2] > blocks[-1][3] / blocks[-1][2]:
            right, left = blocks.pop(), blocks.pop()
            blocks.append([left[0], right[1], left[2] + right[2], left[3] + right[3]])
    fitted = np.zeros(len(values))
    for start, end, weight, total in blocks:
        fitted[start : end + 1] = total / weight
    return {"x": values, "level_score": fitted.tolist()}


def round_level(value, thresholds):
    # Repeated empirical boundaries define empty middle intervals, not arbitrary split labels.
    possible = [0] + [i for i in range(1, 4) if thresholds[i - 1] < thresholds[i]] + [4]
    return min(possible, key=lambda level: (abs(level - value), level))


def restore_frozen(folder, fold):
    path = folder / (fold["fold_id"] + ".npz")
    if digest(path) != fold["weights_sha256"]:
        raise ValueError("Frozen weights changed")
    metadata = json.loads((folder / (fold["fold_id"] + ".model.json")).read_text())
    with np.load(path, allow_pickle=False) as archive:
        return MaskedCountModel.restore(metadata, archive)


def score_fold(
    rows, label, train_idx, test_idx, scheme, policy, frozen_fold, frozen_folder, output
):
    train_original = [rows[i] for i in train_idx]
    frozen_species = {r["species"] for r in train_original}
    frozen_test = [rows[i] for i in test_idx if rows[i]["species"] in frozen_species]
    if (
        hashed("\n".join(r["id"] for r in train_original)) != frozen_fold["train_membership_sha256"]
        or hashed("\n".join(r["id"] for r in frozen_test)) != frozen_fold["test_membership_sha256"]
    ):
        raise ValueError("Frozen activity fold membership differs")
    targets = ActivityTargets(train_original)
    train = [r for r in train_original if targets.label(r) is not None]
    test = [rows[i] for i in test_idx if targets.label(rows[i]) is not None]
    if len(train) < 12 or not test:
        raise ModelError("insufficient_variable_training_activity_or_known_test_species")
    fit_idx, validation_idx, inner_scheme = inner_split(train, scheme)
    fit, validation = [train[i] for i in fit_idx], [train[i] for i in validation_idx]
    if len(fit) < 5 or not validation:
        raise ModelError("insufficient_inner_activity_split")
    if {r["cluster"] for r in train} & {r["cluster"] for r in test}:
        raise ValueError("Activity cluster leakage")
    if scheme == "unseen_waterbody" and {r["verified_waterbody"] for r in train} & {
        r["verified_waterbody"] for r in test
    }:
        raise ValueError("Activity waterbody leakage")
    model = OrdinalActivityModel(policy).fit(fit, validation, targets).refit(train, targets)
    inference = [{k: v for k, v in r.items() if k != "count"} for r in test]
    prediction = model.predict(inference)
    frozen = restore_frozen(frozen_folder, frozen_fold)
    calibration_scores = activity_scores(
        frozen, train_original, [{k: v for k, v in r.items() if k != "count"} for r in train]
    )
    test_scores = activity_scores(frozen, train_original, inference)
    calibrators = {}
    for species in targets.thresholds:
        pairs = [
            (score["log_relative_activity"], targets.label(row))
            for row, score in zip(train, calibration_scores, strict=True)
            if row["species"] == species and score["log_relative_activity"] is not None
        ]
        if pairs:
            calibrators[species] = isotonic_fit([x for x, _ in pairs], [y for _, y in pairs])
    predictions = []
    for row, estimate, frozen_score in zip(test, prediction, test_scores, strict=True):
        species = row["species"]
        previous = None
        if species in calibrators and frozen_score["log_relative_activity"] is not None:
            calibrator = calibrators[species]
            score = float(
                np.interp(
                    frozen_score["log_relative_activity"],
                    calibrator["x"],
                    calibrator["level_score"],
                )
            )
            previous = round_level(score, targets.thresholds[species])
        predictions.append(
            {
                "response_hash": hashed(row["id"]),
                "cluster_hash": hashed(row["cluster"]),
                "place_hash": hashed(row["verified_waterbody"] or row["waterbody"]),
                "spatial_scope": "verified_waterbody"
                if row["verified_waterbody"]
                else "unverified_source_location_marker",
                "group": row["group"],
                "actual_activity_level": targets.label(row),
                "ordinal_model_level": round_level(float(estimate), targets.thresholds[species]),
                "ordinal_model_level_score": float(estimate),
                "frequent_training_level": targets.baseline(species),
                "median_training_level": targets.median_baseline(species),
                "mean_training_level": targets.mean_baseline(species),
                "frozen_model_level": previous,
            }
        )
    fold_id = hashed(rows[0]["cohort"] + scheme + label)[:20]
    np.savez_compressed(
        output / (fold_id + ".ordinal.npz"),
        **{
            f"seed{i}/{key}": value
            for i, network in enumerate(model.members)
            for key, value in network.p.items()
        },
    )
    metadata = {
        "model": model.describe(),
        "activity_targets": targets.describe(),
        "frozen_monotone_calibrators": calibrators,
        "cohort": rows[0]["cohort"],
        "scheme": scheme,
        "held_out": label,
    }
    (output / (fold_id + ".model.json")).write_text(
        json.dumps(metadata, indent=2, allow_nan=False) + "\n"
    )
    # Check saved ordinal weights using the same general encoder, without outcome fields.
    with np.load(output / (fold_id + ".ordinal.npz"), allow_pickle=False) as archive:
        restored = OrdinalActivityModel.restore(model.describe(), archive)
        replay = restored.predict(inference)
    if not np.array_equal(prediction, replay):
        raise ValueError("Ordinal saved model inference differs")
    (output / (fold_id + ".levels.json")).write_text(
        json.dumps(predictions, indent=2, allow_nan=False) + "\n"
    )
    public_model = model.describe()
    public_model["categorical_level_counts"] = {
        key: len(value) for key, value in public_model.pop("categorical_levels").items()
    }
    return {
        "fold_id": fold_id,
        "held_out": label,
        "scheme": scheme,
        "training_rows": len(train),
        "test_rows": len(test),
        "test_rows_before_target_eligibility": len(test_idx),
        "test_target_exclusions": dict(
            Counter(rows[i]["species"] for i in test_idx if targets.label(rows[i]) is None)
        ),
        "inner_scheme": inner_scheme,
        "inner_fit_rows": len(fit),
        "inner_validation_rows": len(validation),
        "activity_targets": targets.describe(),
        "model": public_model,
        "frozen_readout": "Isotonic monotone calibration trained only on outer-training activity levels; frozen weights unchanged.",
        "saved_ordinal_inference_matches_exactly": True,
        "ordinal_weights_sha256": digest(output / (fold_id + ".ordinal.npz")),
        "levels_sha256": digest(output / (fold_id + ".levels.json")),
        "underpowered": len(train) < policy["min_observations"] or len(test) < 15,
    }, predictions


def paired_interval(rows, repeats, seed, baseline="median_training_level"):
    labels, inverse = np.unique([r["place_hash"] for r in rows], return_inverse=True)
    if len(labels) < 2:
        return {
            "ci95_level_error_difference": None,
            "reason": "single_spatial_marker",
            "spatial_units": len(labels),
        }
    n = np.bincount(inverse)
    errors = np.bincount(
        inverse,
        weights=[
            abs(r["ordinal_model_level"] - r["actual_activity_level"])
            - abs(r[baseline] - r["actual_activity_level"])
            for r in rows
        ],
    )
    rng = np.random.default_rng(seed)
    differences = []
    for _ in range(repeats):
        selected = rng.integers(0, len(labels), size=len(labels))
        differences.append(float(errors[selected].sum() / n[selected].sum()))
    return {
        "ci95_level_error_difference": np.quantile(differences, [0.025, 0.975]).tolist(),
        "baseline": baseline,
        "mean_level_error_difference": float(errors.sum() / n.sum()),
        "spatial_units": len(labels),
        "resampling_unit": "whole spatial markers; actual waters only for verified_waterbody scope",
    }


def summarize(rows, policy):
    result = []
    for group in sorted({r["group"] for r in rows}):
        for scope in ("verified_waterbody", "unverified_source_location_marker"):
            records = [r for r in rows if r["group"] == group and r["spatial_scope"] == scope]
            if not records:
                continue
            y = [r["actual_activity_level"] for r in records]
            frozen = [r for r in records if r["frozen_model_level"] is not None]
            result.append(
                {
                    "group": group,
                    "spatial_scope": scope,
                    "test_rows": len(records),
                    "spatial_markers": len({r["place_hash"] for r in records}),
                    "frequent_level_baseline": level_metrics(
                        y, [r["frequent_training_level"] for r in records]
                    ),
                    "median_level_baseline": level_metrics(
                        y, [r["median_training_level"] for r in records]
                    ),
                    "mean_level_baseline": level_metrics(
                        y, [r["mean_training_level"] for r in records]
                    ),
                    "ordinal_activity_model": level_metrics(
                        y, [r["ordinal_model_level"] for r in records]
                    ),
                    "paired_level_error_vs_median": paired_interval(
                        records, policy["bootstrap_replicates"], policy["seed"]
                    ),
                    "frozen_model_coverage_rows": len(frozen),
                    "frozen_model_on_covered_rows": level_metrics(
                        [r["actual_activity_level"] for r in frozen],
                        [r["frozen_model_level"] for r in frozen],
                    )
                    if frozen
                    else None,
                    "median_baseline_on_frozen_covered_rows": level_metrics(
                        [r["actual_activity_level"] for r in frozen],
                        [r["median_training_level"] for r in frozen],
                    )
                    if frozen
                    else None,
                    "frequent_baseline_on_frozen_covered_rows": level_metrics(
                        [r["actual_activity_level"] for r in frozen],
                        [r["frequent_training_level"] for r in frozen],
                    )
                    if frozen
                    else None,
                }
            )
    return result


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=ROOT / "research-data")
    parser.add_argument(
        "--frozen",
        type=Path,
        default=ROOT
        / "research-data/discovery/independent-validation-20261201-complete/report.json",
    )
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args(argv)
    original = json.loads(args.frozen.read_text())
    cohorts, audit = load(args.data)
    if audit["snapshot_sha256"] != original["audit"]["snapshot_sha256"]:
        raise ValueError("Training data snapshot changed")
    args.output.mkdir(parents=True, exist_ok=False)
    report = {
        "format": "five-level-activity-validation/v1",
        "target_approved": "Fish observations define observed activity; five ordered levels from outer-training distributions by species and comparable protocol, known effort accounted for, no artificial separation of tied outcomes.",
        "target_levels": ["very_low", "low", "medium", "high", "very_high"],
        "training_policy": original["policy"],
        "frozen_report_sha256": digest(args.frozen),
        "audit_snapshot_sha256": audit["snapshot_sha256"],
        "source_sha256": {
            p.name: digest(p)
            for p in [
                Path(__file__),
                HERE / "ordinal_activity.py",
                HERE / "activity_validation.py",
                HERE / "neural.py",
            ]
        },
        "runs": [],
        "confirmed_rules": 0,
        "limitations": [
            "Source/exposure protocols and species remain separate; isolated individual fish, surveys and unknown session totals are not multiplied into graded sessions.",
            "Unknown effort is not invented; these folds cover the audited aligned-quantity/exposure corpus. Other positive fish evidence remains in the source registry.",
            "Tied quantile boundaries can leave some of five levels absent; no fabricated class balancing.",
            "Ordinal model optimizes activity-level distance directly, not quantity. Its diagnostic level score 0..4 does not change the production index mapping.",
            "Frozen model readout is monotone and calibrated only on outer-training labels; weights are unchanged.",
            "Old temporal tests have been inspected before; all results remain retrospective research. No outer-test hyperparameter selection.",
            "Unverified spatial markers are not waterbodies; repeated study sources do not prove independent replication.",
        ],
    }
    for old_run in original["runs"]:
        rows = cohorts[old_run["cohort"]]
        old_folds = {f["held_out"]: f for f in old_run["folds"]}
        run = {
            "cohort": old_run["cohort"],
            "scheme": old_run["scheme"],
            "folds": [],
            "skipped": [],
            "groups": [],
            "unusable_reason": old_run["unusable_reason"],
        }
        all_rows = []
        for label, train, test in outer_folds(rows, old_run["scheme"])[0]:
            if label not in old_folds:
                continue
            print(old_run["cohort"], old_run["scheme"], label, flush=True)
            try:
                fold, predictions = score_fold(
                    rows,
                    label,
                    train,
                    test,
                    old_run["scheme"],
                    original["policy"],
                    old_folds[label],
                    args.frozen.parent,
                    args.output,
                )
                run["folds"].append(fold)
                all_rows += predictions
            except ModelError as error:
                run["skipped"].append({"held_out": label, "reason": str(error)})
        run["groups"] = summarize(all_rows, original["policy"])
        report["runs"].append(run)
        (args.output / "report.json").write_text(
            json.dumps(report, indent=2, allow_nan=False) + "\n"
        )
        for group in run["groups"]:
            print(
                group["group"],
                "level error",
                group["frequent_level_baseline"]["mean_absolute_level_error"],
                group["ordinal_activity_model"]["mean_absolute_level_error"],
                flush=True,
            )
    report["group_coverage"] = {
        group: {
            "new_waterbody_activity_rows": sum(
                g["test_rows"]
                for run in report["runs"]
                if run["scheme"] == "unseen_waterbody"
                for g in run["groups"]
                if g["group"] == group and g["spatial_scope"] == "verified_waterbody"
            ),
            "validated_for_release": False,
        }
        for group in GROUPS
    }
    (args.output / "report.json").write_text(json.dumps(report, indent=2, allow_nan=False) + "\n")
    print(args.output / "report.json", flush=True)


if __name__ == "__main__":
    main()
