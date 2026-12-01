"""Nested held-out biology/neural/fusion activity pipeline and calibrated uncertainty."""

from collections import Counter

import numpy as np

from ..ordinal_activity import ActivityTargets
from ..validation_run import hashed, purge_clusters
from .biology import BiologicalEngine
from .evidence import contrasts, select_weak_strength
from .models import (
    BiologicalReadout,
    JointActivityNetwork,
    LearnedFusion,
    activity_index_from_score,
)


def calibration_folds(rows, scheme):
    if scheme == "unseen_waterbody":
        labels = sorted(
            {r["verified_waterbody"] for r in rows if r["verified_waterbody"]}, key=hashed
        )
        if len(labels) >= 3:
            parts = [set(labels[i::3]) for i in range(3)]
            return [
                (
                    purge_clusters(
                        rows,
                        [i for i, r in enumerate(rows) if r["verified_waterbody"] not in part],
                        [i for i, r in enumerate(rows) if r["verified_waterbody"] in part],
                    ),
                    [i for i, r in enumerate(rows) if r["verified_waterbody"] in part],
                )
                for part in parts
            ]
    dates = sorted({r["date"] for r in rows})
    parts = np.array_split(dates, 4)
    folds = []
    for part in parts[1:]:
        if len(part):
            test = [i for i, r in enumerate(rows) if r["date"] in set(part)]
            train = purge_clusters(
                rows, [i for i, r in enumerate(rows) if r["date"] < part[0]], test
            )
            if len(train) >= 5 and test:
                folds.append((train, test))
    return folds


class HybridActivityModel:
    def __init__(self, scheme, seed=20261130, epochs=160):
        self.scheme, self.seed, self.epochs = scheme, seed, epochs
        self.biology = BiologicalEngine()

    def _branches(self, train, y, weak_weight):
        extra = contrasts(train) if weak_weight is not None else []
        weights = np.array([1.0] * len(train) + [weak_weight] * len(extra))
        neural = JointActivityNetwork(self.seed, epochs=self.epochs).fit(
            train + extra, np.array(list(y) + [np.nan] * len(extra)), weights
        )
        bio = BiologicalReadout().fit([self.biology.assess(r) for r in train], y)
        return bio, neural

    def fit_core(self, train, targets, weak_weight=None):
        self.train = train
        y = np.array([targets.label(r) for r in train], dtype=float)
        self.support = Counter(r["species"] for r in train)
        biological, empirical = np.full(len(train), np.nan), np.full(len(train), np.nan)
        available = np.zeros(len(train), dtype=bool)
        support = np.zeros(len(train))
        assessments = [self.biology.assess(r) for r in train]
        for fit_idx, val_idx in calibration_folds(train, self.scheme):
            fit, val = [train[i] for i in fit_idx], [train[i] for i in val_idx]
            if len(fit) < 5 or not val:
                continue
            if {r["cluster"] for r in fit} & {r["cluster"] for r in val}:
                raise ValueError("Fusion branch-fold cluster leakage")
            bio, neural = self._branches(fit, y[fit_idx], weak_weight)
            biological[val_idx] = bio.predict([assessments[i] for i in val_idx])
            empirical[val_idx] = neural.predict(val)
            counts = Counter(r["species"] for r in fit)
            support[val_idx] = [counts[r["species"]] for r in val]
            available[val_idx] = True
        self.fusion = None
        if available.sum() >= 8:
            self.fusion = LearnedFusion().fit(
                biological[available],
                empirical[available],
                np.array([a["coverage"] for a in assessments])[available],
                support[available],
                y[available],
            )
        self.biological_model, self.neural_model = self._branches(train, y, weak_weight)
        self.branch_oof_rows = int(available.sum())
        return self

    def fit(self, train, targets):
        folds = calibration_folds(train, self.scheme)
        self.weak_calibration = {"value": None, "status": "no_inner_split", "trials": []}
        if folds:
            fit_idx, val_idx = folds[0]
            self.weak_calibration = select_weak_strength(
                [train[i] for i in fit_idx],
                targets,
                [train[i] for i in val_idx],
                lambda: JointActivityNetwork(self.seed, epochs=60),
            )
        weight = self.weak_calibration["value"]
        errors = []
        # Whole-pipeline errors: Fusion for each held-out part is itself fit without it.
        for fit_idx, val_idx in folds:
            if len(fit_idx) < 10:
                continue
            fit, val = [train[i] for i in fit_idx], [train[i] for i in val_idx]
            nested_targets = ActivityTargets(fit)
            fit = [r for r in fit if nested_targets.label(r) is not None]
            val = [r for r in val if nested_targets.label(r) is not None]
            if len(fit) < 10 or not val:
                continue
            nested_weight = None
            nested_folds = calibration_folds(fit, self.scheme)
            if nested_folds:
                ni, nv = nested_folds[0]
                nested_weight = select_weak_strength(
                    [fit[i] for i in ni],
                    targets,
                    [fit[i] for i in nv],
                    lambda: JointActivityNetwork(self.seed, epochs=60),
                )["value"]
            nested = HybridActivityModel(self.scheme, self.seed, self.epochs).fit_core(
                fit, nested_targets, nested_weight
            )
            prediction = nested.predict_scores(val)["fusion"]
            for row, value in zip(val, prediction, strict=True):
                if np.isfinite(value):
                    errors.append(abs(value - nested_targets.label(row)))
        self.calibration_errors = np.asarray(errors)
        return self.fit_core(train, targets, weight)

    def predict_scores(self, rows):
        assessments = [self.biology.assess(r) for r in rows]
        b = self.biological_model.predict(assessments)
        n = self.neural_model.predict(rows)
        coverage = np.array([a["coverage"] for a in assessments])
        support = np.array([self.support[r["species"]] for r in rows])
        if self.fusion is None:
            f = np.array(
                [
                    bv
                    if np.isfinite(bv) and not np.isfinite(nv)
                    else nv
                    if not np.isfinite(bv)
                    else np.nan
                    for bv, nv in zip(b, n, strict=True)
                ]
            )
        else:
            f = self.fusion.predict(b, n, coverage, support)
        return {"biology": b, "neural": n, "fusion": f, "assessments": assessments}

    def assess(self, rows):
        neutral = []
        for row in rows:
            candidates = [r for r in self.train if r["species"] == row["species"]]
            values = {}
            for key in row["features"]:
                monthly = [
                    r["features"][key]
                    for r in candidates
                    if r["date"][5:7] == row["date"][5:7] and key in r["features"]
                ]
                known = monthly or [r["features"][key] for r in candidates if key in r["features"]]
                if known:
                    if all(type(v) in (float, int) for v in known):
                        values[key] = float(np.median(known))
                    else:
                        known = [
                            tuple(sorted(v)) if isinstance(v, (list, set)) else v for v in known
                        ]
                        frequencies = Counter(known)
                        values[key] = min(
                            frequencies, key=lambda value: (-frequencies[value], str(value))
                        )
            features = {k: values.get(k, v) for k, v in row["features"].items()}
            neutral.append({**row, "features": features})
        current, typical = self.predict_scores(rows), self.predict_scores(neutral)
        margin = (
            float(np.quantile(self.calibration_errors, 0.9))
            if len(self.calibration_errors) >= 5
            else None
        )
        result = []
        for i, row in enumerate(rows):
            indices = {
                key: activity_index_from_score(float(current[key][i]), float(typical[key][i]))
                for key in ("biology", "neural", "fusion")
            }
            score, baseline = current["fusion"][i], typical["fusion"][i]
            interval = (
                None
                if margin is None or not np.isfinite(score)
                else [
                    activity_index_from_score(
                        float(np.clip(score - margin, 0, 4)), float(baseline)
                    ),
                    activity_index_from_score(
                        float(np.clip(score + margin, 0, 4)), float(baseline)
                    ),
                ]
            )
            result.append(
                {
                    "activity_index": indices["fusion"],
                    "branch_indices": indices,
                    "confidence": {
                        "biological_coverage": current["assessments"][i]["coverage"],
                        "empirical_training_observations": self.support[row["species"]],
                        "whole_pipeline_calibration_observations": len(self.calibration_errors),
                        "interval_meaning": "descriptive_nested_holdout_q90_not_coverage_guarantee",
                        "empirical_condition_coverage": float(
                            self.neural_model.vectorizer.observed_fraction([row])[0]
                        ),
                        "activity_index_interval": interval,
                        "missing_biological_functions": current["assessments"][i]["missing"],
                        "branch_difference_levels": float(
                            abs(current["biology"][i] - current["neural"][i])
                        )
                        if np.isfinite(current["biology"][i]) and np.isfinite(current["neural"][i])
                        else None,
                    },
                    "sources": current["assessments"][i]["sources"],
                    "status": "both_branches"
                    if indices["biology"] is not None and indices["fusion"] is not None
                    else "single_branch"
                    if indices["fusion"] is not None
                    else "fusion_not_calibrated",
                }
            )
        return result

    def describe(self):
        return {
            "architecture": ["source_biology", "joint_nonlinear_empirical", "learned_fusion"],
            "biological_profile_sha256": self.biology.sha256,
            "branch_oof_rows": self.branch_oof_rows,
            "weak_evidence_calibration": self.weak_calibration,
            "fusion": self.fusion.describe() if self.fusion else None,
            "whole_pipeline_calibration_rows": len(self.calibration_errors),
            "whole_pipeline_calibration_level_mae": float(self.calibration_errors.mean())
            if len(self.calibration_errors)
            else None,
            "epochs": self.epochs,
            "seed": self.seed,
            "individual_coefficient_significance_required": False,
            "whole_model_validation_required": True,
        }
