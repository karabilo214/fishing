"""Reproducible held-out pilot of the complete biological/neural/fusion architecture."""

import argparse
import json
from pathlib import Path

import numpy as np

from ..group_training import digest
from ..ordinal_activity import ActivityTargets, level_metrics
from ..validation_data import load
from ..validation_run import hashed, outer_folds
from .biology import PROFILE_PATH
from .models import JointActivityNetwork, Vectorizer
from .pipeline import HybridActivityModel

ROOT = Path(__file__).resolve().parents[4]
PILOT = {"turunen2026-pike-cpue/seconds", "turunen2022-perch-ice/seconds"}


def save_model(model, folder, stem):
    encoder = model.neural_model.vectorizer.encoder
    metadata = {
        "pipeline": model.describe(),
        "neural_encoder": {
            "numeric": encoder.numeric,
            "stats": encoder.stats,
            "categories": encoder.categories,
            "collections": encoder.collections,
            "species": encoder.species,
        },
        "biology_names": model.biological_model.names,
        "biology_coefficients": None
        if model.biological_model.coef is None
        else model.biological_model.coef.tolist(),
        "fusion_coefficients": None if model.fusion is None else model.fusion.coef.tolist(),
    }
    np.savez_compressed(folder / (stem + ".npz"), **model.neural_model.p)
    (folder / (stem + ".model.json")).write_text(
        json.dumps(metadata, indent=2, allow_nan=False) + "\n"
    )


def verify_saved_neural(model, folder, stem, rows):
    """Reload weights and training-only encoder, then repeat inference without outcomes."""
    metadata = json.loads((folder / (stem + ".model.json")).read_text())
    vectorizer = Vectorizer.__new__(Vectorizer)
    vectorizer.encoder = vectorizer
    for key, value in metadata["neural_encoder"].items():
        setattr(vectorizer, key, value)
    restored = JointActivityNetwork()
    restored.vectorizer = vectorizer
    with np.load(folder / (stem + ".npz"), allow_pickle=False) as weights:
        restored.p = {key: weights[key] for key in weights.files}
    np.testing.assert_allclose(
        restored.predict(rows), model.neural_model.predict(rows), rtol=0, atol=0, equal_nan=True
    )
    return True


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=ROOT / "research-data")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--all-cohorts", action="store_true")
    parser.add_argument("--epochs", type=int, default=160)
    args = parser.parse_args(argv)
    cohorts, audit = load(args.data)
    args.output.mkdir(parents=True, exist_ok=False)
    report = {
        "format": "hybrid-activity-pilot/v1",
        "architecture": [
            "source_biological_correspondence_0_1",
            "joint_nonlinear_empirical_model",
            "learned_out_of_fold_fusion",
        ],
        "audit_snapshot_sha256": audit["snapshot_sha256"],
        "biological_profile_sha256": digest(PROFILE_PATH),
        "code_sha256": {p.name: digest(p) for p in Path(__file__).parent.glob("*.py")},
        "epochs": args.epochs,
        "runs": [],
        "individual_coefficient_confirmation_required": False,
        "publication_unit": "validated_complete_model",
        "deployed_to_product": False,
        "limitations": [
            "Biological profiles currently cover three sourced species; not all ten biological functions have source parameters/current observations.",
            "Environment temperature ranges are not silently treated as feeding optima or lethal boundaries.",
            "Pilot scores are experimental activity indices, not event chances, expected catches or a forecast for the user's current location.",
            "No fixed bonus for agreement; learned fusion can amplify, damp or reverse a branch contribution.",
        ],
    }
    for cohort, rows in sorted(cohorts.items()):
        if not args.all_cohorts and cohort not in PILOT:
            continue
        for scheme in ("unseen_waterbody", "future_time"):
            folds, reason = outer_folds(rows, scheme)
            run = {
                "cohort": cohort,
                "scheme": scheme,
                "unusable_reason": reason,
                "folds": [],
                "summary": {},
            }
            pooled = []
            for label, ti, vi in folds:
                training = [rows[i] for i in ti]
                targets = ActivityTargets(training)
                train = [r for r in training if targets.label(r) is not None]
                test = [rows[i] for i in vi if targets.label(rows[i]) is not None]
                if len(train) < 12 or not test:
                    continue
                print(cohort, scheme, label, "training", len(train), "test", len(test), flush=True)
                model = HybridActivityModel(scheme, epochs=args.epochs).fit(train, targets)
                inference = [
                    {k: v for k, v in r.items() if k not in {"count", "effort"}} for r in test
                ]
                scores = model.predict_scores(inference)
                assessments = model.assess(inference)
                stem = hashed(cohort + scheme + label)[:20]
                save_model(model, args.output, stem)
                verified = verify_saved_neural(model, args.output, stem, inference)
                predictions = []
                for i, row in enumerate(test):
                    record = {
                        "response_hash": hashed(row["id"]),
                        "waterbody": row["verified_waterbody"],
                        "observed_activity_level": targets.label(row),
                        "typical_training_level": targets.median_baseline(row["species"]),
                        "branch_level_scores": {
                            key: float(scores[key][i]) if np.isfinite(scores[key][i]) else None
                            for key in ("biology", "neural", "fusion")
                        },
                        **assessments[i],
                    }
                    predictions.append(record)
                pooled += predictions
                (args.output / (stem + ".predictions.json")).write_text(
                    json.dumps(predictions, indent=2, allow_nan=False) + "\n"
                )
                description = model.describe()
                # Individual encoder labels remain local, never enter public aggregate metadata.
                run["folds"].append(
                    {
                        "held_out": label,
                        "training_rows": len(train),
                        "test_rows": len(test),
                        "fold_id": stem,
                        "saved_neural_replay_exact": verified,
                        "model": description,
                        "weights_sha256": digest(args.output / (stem + ".npz")),
                        "prediction_sha256": digest(args.output / (stem + ".predictions.json")),
                    }
                )
            for name in ("typical", "biology", "neural", "fusion"):
                known = [
                    r
                    for r in pooled
                    if name == "typical" or r["branch_level_scores"][name] is not None
                ]
                if not known:
                    run["summary"][name] = {"test_rows": 0, "status": "no_applicable_branch"}
                    continue
                actual = [r["observed_activity_level"] for r in known]
                predicted = [
                    r["typical_training_level"]
                    if name == "typical"
                    else int(np.clip(np.floor(r["branch_level_scores"][name] + 0.5), 0, 4))
                    for r in known
                ]
                run["summary"][name] = level_metrics(actual, predicted)
            report["runs"].append(run)
            (args.output / "report.json").write_text(
                json.dumps(report, indent=2, allow_nan=False) + "\n"
            )
            print(
                {k: v.get("mean_absolute_level_error") for k, v in run["summary"].items()},
                flush=True,
            )
    print(args.output / "report.json", flush=True)


if __name__ == "__main__":
    main()
