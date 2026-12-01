"""A joint nonlinear empirical model and a learned OOF fusion with no agreement bonus."""

import math

import numpy as np

from ..ordinal_activity import ordinal_prediction
from ..validation_data import finite


def weighted_ridge(x, y, weights, penalty=1.0):
    """Ridge is regularization; predictive coefficients are estimated from observations."""
    x, y, weights = np.asarray(x), np.asarray(y), np.asarray(weights)
    design = np.column_stack([np.ones(len(x)), x])
    regularizer = penalty * np.eye(design.shape[1])
    regularizer[0, 0] = 0
    return np.linalg.solve(
        design.T @ (weights[:, None] * design) + regularizer, design.T @ (weights * y)
    )


def ridge_predict(coef, x):
    return np.column_stack([np.ones(len(x)), x]) @ coef


class Vectorizer:
    """Training-only numeric, boolean, categorical and set-valued condition encoding."""

    def __init__(self, rows, drop_constant=False):
        self.encoder = self
        features = sorted({key for row in rows for key in row["features"]})
        self.numeric, self.stats, self.categories, self.collections = [], {}, {}, {}
        for key in features:
            values = [r["features"].get(key) for r in rows]
            numbers = [float(v) for v in values if isinstance(v, bool) or finite(v)]
            strings = sorted({v for v in values if isinstance(v, str)})
            collections = [v for v in values if isinstance(v, (list, tuple, set))]
            if numbers and (not drop_constant or max(numbers) > min(numbers)):
                self.numeric.append(key)
                self.stats[key] = [float(np.mean(numbers)), max(float(np.std(numbers)), 1e-6)]
            if strings:
                self.categories[key] = strings
            if collections:
                self.collections[key] = sorted({str(item) for v in collections for item in v})
        # Species identity is context, never evidence that present conditions are known.
        self.species = sorted({r["species"] for r in rows})

    def transform(self, rows):
        result = []
        for row in rows:
            values, vector = row["features"], []
            for key in self.numeric:
                value = values.get(key)
                known = isinstance(value, bool) or finite(value)
                mean, scale = self.stats[key]
                vector.extend([(float(value) - mean) / scale if known else 0.0, float(known)])
            for key, vocabulary in self.categories.items():
                value = values.get(key)
                vector.extend(float(value == item) for item in vocabulary)
                vector.append(float(value in vocabulary))
            for key, vocabulary in self.collections.items():
                value = values.get(key)
                known = isinstance(value, (list, tuple, set))
                observed = {str(item) for item in value} if known else set()
                vector.extend(float(item in observed) for item in vocabulary)
                vector.append(float(known))
            vector.extend(float(row["species"] == species) for species in self.species)
            result.append(vector)
        return np.asarray(result, dtype=float)

    def observed_fraction(self, rows):
        keys = set(self.numeric) | set(self.categories) | set(self.collections)
        result = []
        for row in rows:
            known = 0
            for key in keys:
                value = row["features"].get(key)
                if key in self.numeric and (isinstance(value, bool) or finite(value)):
                    known += 1
                elif (
                    key in self.categories
                    and isinstance(value, str)
                    and value in self.categories[key]
                ):
                    known += 1
                elif key in self.collections and isinstance(value, (list, tuple, set)):
                    known += 1
            result.append(known / max(1, len(keys)))
        return np.asarray(result)


class JointActivityNetwork:
    """Two dense hidden layers learn nonlinear interactions of all observed factors."""

    def __init__(self, seed=20261130, hidden=12, epochs=400, drop_constant=False):
        self.seed, self.hidden, self.epochs = seed, hidden, epochs
        self.drop_constant = drop_constant

    def fit(self, rows, y, weights=None):
        y = np.asarray(y, dtype=float)
        weights = np.ones(len(y)) if weights is None else np.asarray(weights, dtype=float)
        if (
            not len(y)
            or len(rows) != len(y)
            or np.any(np.isinf(y))
            or np.any((y[np.isfinite(y)] < 0) | (y[np.isfinite(y)] > 4))
            or weights.shape != y.shape
            or np.any(~np.isfinite(weights))
            or np.any(weights < 0)
            or weights.sum() <= 0
        ):
            raise ValueError("Weighted activity observations required")
        self.vectorizer = Vectorizer(
            [r for r, w in zip(rows, weights, strict=True) if w > 0],
            drop_constant=self.drop_constant,
        )
        x = self.vectorizer.transform(rows)
        weights = weights / weights.sum()
        rng = np.random.default_rng(self.seed)
        h, d = self.hidden, x.shape[1]
        known = y[np.isfinite(y) & (weights > 0)]
        mean = float(np.clip((known.mean() if len(known) else 2.0) / 4, 0.01, 0.99))
        self.p = {
            "w1": rng.normal(0, 1 / math.sqrt(max(1, d)), (d, h)),
            "b1": np.zeros(h),
            "w2": rng.normal(0, 1 / math.sqrt(h), (h, h)),
            "b2": np.zeros(h),
            "w3": rng.normal(0, 0.1 / math.sqrt(h), h),
            "b3": np.array([math.log(mean / (1 - mean))]),
        }
        m = {k: np.zeros_like(v) for k, v in self.p.items()}
        v = {k: np.zeros_like(value) for k, value in self.p.items()}
        for epoch in range(1, self.epochs + 1):
            gradients = self.gradients(x, y, weights, rows)
            for key in self.p:
                if key.startswith("w"):
                    gradients[key] += 0.002 * self.p[key]
                m[key] = 0.9 * m[key] + 0.1 * gradients[key]
                v[key] = 0.999 * v[key] + 0.001 * gradients[key] ** 2
                self.p[key] -= (
                    0.01
                    * (m[key] / (1 - 0.9**epoch))
                    / (np.sqrt(v[key] / (1 - 0.999**epoch)) + 1e-8)
                )
        return self

    def gradients(self, x, y, weights, rows):
        a, b, prediction = self.forward(x)
        graded = np.isfinite(y)
        derivative = np.zeros(len(y))
        derivative[graded] = (
            weights[graded]
            * 2
            * (prediction[graded] - y[graded])
            * prediction[graded]
            * (1 - prediction[graded] / 4)
        )
        for i in np.flatnonzero(~graded):
            # A weak contrast is a soft direction loss, never a measured zero count.
            direction = 1.0 if rows[i].get("signal_kind") == "unreported_species" else -1.0
            derivative[i] = weights[i] * (
                prediction[i] / 4 if direction > 0 else prediction[i] / 4 - 1
            )
        db = derivative[:, None] * self.p["w3"] * (1 - b * b)
        da = (db @ self.p["w2"].T) * (1 - a * a)
        gradients = {
            "w3": b.T @ derivative,
            "b3": np.array([derivative.sum()]),
            "w2": a.T @ db,
            "b2": db.sum(axis=0),
            "w1": x.T @ da,
            "b1": da.sum(axis=0),
        }
        return gradients

    def forward(self, x):
        a = np.tanh(x @ self.p["w1"] + self.p["b1"])
        b = np.tanh(a @ self.p["w2"] + self.p["b2"])
        return a, b, ordinal_prediction(b @ self.p["w3"] + self.p["b3"][0])

    def predict(self, rows):
        predictions = self.forward(self.vectorizer.transform(rows))[2]
        return np.where(self.vectorizer.observed_fraction(rows) > 0, predictions, np.nan)


class BiologicalReadout:
    """Calibrate deterministic biological descriptors on training observations only."""

    def fit(self, assessments, y, weights=None):
        self.names = sorted({k for a in assessments for k in a["features"]})
        if not self.names:
            self.coef = None
            return self
        x = self.transform(assessments)
        y = np.asarray(y)
        weights = np.ones(len(y)) if weights is None else np.asarray(weights)
        available = np.array([bool(a["features"]) for a in assessments])
        self.coef = weighted_ridge(x[available], y[available], weights[available])
        return self

    def transform(self, assessments):
        return np.asarray(
            [
                [a["features"].get(k, 0.0) for k in self.names]
                + [float(k in a["features"]) for k in self.names]
                for a in assessments
            ]
        )

    def predict(self, assessments):
        if self.coef is None:
            return np.full(len(assessments), np.nan)
        prediction = np.clip(ridge_predict(self.coef, self.transform(assessments)), 0, 4)
        return np.array(
            [
                value if a["features"] else np.nan
                for value, a in zip(prediction, assessments, strict=True)
            ]
        )


def fusion_features(biological, empirical, coverage, support):
    """Agreement is a learned input; shared inputs never imply independent evidence."""
    bio = np.asarray(biological)
    neural = np.asarray(empirical)
    known_b, known_n = np.isfinite(bio), np.isfinite(neural)
    b = np.where(known_b, bio - 2, 0.0)
    n = np.where(known_n, neural - 2, 0.0)
    return np.column_stack(
        [
            b,
            n,
            b * n,
            np.abs(b - n) * known_b * known_n,
            known_b,
            known_n,
            coverage,
            np.log1p(support),
        ]
    )


class LearnedFusion:
    def fit(self, biological_oof, empirical_oof, coverage, support, actual_levels, weights=None):
        x = fusion_features(biological_oof, empirical_oof, coverage, support)
        y = np.asarray(actual_levels, dtype=float)
        weights = np.ones(len(y)) if weights is None else np.asarray(weights)
        usable = np.isfinite(biological_oof) | np.isfinite(empirical_oof)
        if usable.sum() < 8:
            raise ValueError("Insufficient out-of-fold fusion observations")
        self.coef = weighted_ridge(x[usable], y[usable], weights[usable])
        self.residuals = np.abs(np.clip(ridge_predict(self.coef, x[usable]), 0, 4) - y[usable])
        self.calibration_rows = int(usable.sum())
        self.coefficient_names = [
            "intercept",
            "biology_deviation",
            "neural_deviation",
            "agreement_interaction",
            "disagreement",
            "biology_available",
            "neural_available",
            "biological_coverage",
            "log_species_support",
        ]
        return self

    def predict(self, biological, empirical, coverage, support):
        result = np.clip(
            ridge_predict(self.coef, fusion_features(biological, empirical, coverage, support)),
            0,
            4,
        )
        # One branch is a real fallback, not synthetic agreement with a missing branch.
        for i, (b, n) in enumerate(zip(biological, empirical, strict=True)):
            if not np.isfinite(b):
                result[i] = n
            elif not np.isfinite(n):
                result[i] = b
        return result

    def describe(self):
        return {
            "training": "out-of-fold branch predictions only",
            "coefficients": dict(zip(self.coefficient_names, self.coef.tolist(), strict=True)),
            "calibration_rows": self.calibration_rows,
            "fusion_fit_level_mae_on_branch_oof": float(self.residuals.mean()),
            "fusion_fit_absolute_error_q90_levels": float(np.quantile(self.residuals, 0.9)),
            "no_fixed_agreement_bonus": True,
        }


def activity_index_from_score(score, neutral_score):
    if (
        score is None
        or neutral_score is None
        or not np.isfinite(score)
        or not np.isfinite(neutral_score)
    ):
        return None
    # Convert bounded level scores to latent relative activity; preserve ADR-0013's midpoint/range.
    value = np.clip(score / 4, 1e-6, 1 - 1e-6)
    neutral = np.clip(neutral_score / 4, 1e-6, 1 - 1e-6)
    deviation = np.log(value / (1 - value)) - np.log(neutral / (1 - neutral))
    return float(np.clip(100 / (1 + np.exp(-deviation)), 10, 85))
