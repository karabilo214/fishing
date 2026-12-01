"""Five activity levels from training-only empirical distributions; ordinal backprop model."""

from __future__ import annotations

import math
from collections import Counter

import numpy as np

from .models import ModelError
from .neural import _Network
from .validation_model import Encoder, MaskedCountModel

LEVELS = ("very_low", "low", "medium", "high", "very_high")


def cuts(values):
    values = np.asarray(values, dtype=float)
    if not len(values) or not np.all(np.isfinite(values)) or np.ptp(values) <= 1e-12:
        return None
    return np.quantile(values, [0.2, 0.4, 0.6, 0.8], method="inverted_cdf").tolist()


def classify(value, thresholds):
    """Equal outcomes always keep the same level, even when some levels are absent."""
    return int(np.searchsorted(thresholds, value, side="left"))


class ActivityTargets:
    """One species and one source/exposure cohort; no mixed fish, protocols or test data."""

    def __init__(self, train):
        if len({r.get("cohort") for r in train}) > 1:
            raise ValueError("Activity target protocols must remain separate")
        self.thresholds, self.training_counts, self.unavailable = {}, {}, {}
        for species in sorted({r["species"] for r in train}):
            rows = [r for r in train if r["species"] == species]
            values = [r["count"] / r["effort"] for r in rows]
            thresholds = cuts(values)
            if thresholds is None:
                self.unavailable[species] = "no_variation_in_training_activity_observations"
                continue
            self.thresholds[species] = thresholds
            self.training_counts[species] = dict(
                Counter(classify(value, thresholds) for value in values)
            )

    def label(self, row):
        thresholds = self.thresholds.get(row["species"])
        return None if thresholds is None else classify(row["count"] / row["effort"], thresholds)

    def baseline(self, species):
        counts = self.training_counts[species]
        return min(counts, key=lambda label: (-counts[label], label))

    def median_baseline(self, species):
        counts = self.training_counts[species]
        return min(
            counts,
            key=lambda value: (sum(n * abs(value - label) for label, n in counts.items()), value),
        )

    def mean_baseline(self, species):
        counts = self.training_counts[species]
        mean = sum(level * n for level, n in counts.items()) / sum(counts.values())
        thresholds = self.thresholds[species]
        possible = [0] + [i for i in range(1, 4) if thresholds[i - 1] < thresholds[i]] + [4]
        return min(possible, key=lambda value: (abs(value - mean), value))

    def describe(self):
        return {
            "levels": LEVELS,
            "boundary_method": "empirical quantiles 0.2/0.4/0.6/0.8, inverted_cdf; right-closed outcome intervals; equal outcomes kept together",
            "training_scope": "outer_training_only, by species within separate source/exposure cohort",
            "observed_activity_basis": "source species quantity divided by known source exposure; not a forecast quantity",
            "thresholds": self.thresholds,
            "training_level_counts": self.training_counts,
            "represented_level_counts": {k: len(v) for k, v in self.training_counts.items()},
            "unavailable": self.unavailable,
        }


def level_metrics(actual, predicted):
    actual, predicted = np.asarray(actual, dtype=int), np.asarray(predicted, dtype=int)
    if (
        not len(actual)
        or len(actual) != len(predicted)
        or np.any((actual < 0) | (actual > 4))
        or np.any((predicted < 0) | (predicted > 4))
    ):
        raise ValueError("Five-level metrics need nonempty labels in 0..4")
    confusion = np.zeros((5, 5), dtype=int)
    np.add.at(confusion, (actual, predicted), 1)
    recalls, f1 = [], []
    for label in range(5):
        tp = confusion[label, label]
        support, assigned = confusion[label].sum(), confusion[:, label].sum()
        if support:
            recalls.append(float(tp / support))
        if support or assigned:
            f1.append(float(2 * tp / (support + assigned)))
    distance = np.abs(actual - predicted)
    return {
        "observations": len(actual),
        "exact_level_fraction": float((distance == 0).mean()),
        "within_one_level_fraction": float((distance <= 1).mean()),
        "mean_absolute_level_error": float(distance.mean()),
        "large_error_two_or_more_levels_fraction": float((distance >= 2).mean()),
        "balanced_recall_present_levels": float(np.mean(recalls)),
        "macro_f1_present_or_predicted_levels": float(np.mean(f1)),
        "actual_level_counts": np.bincount(actual, minlength=5).tolist(),
        "predicted_level_counts": np.bincount(predicted, minlength=5).tolist(),
        "confusion_actual_rows_predicted_columns": confusion.tolist(),
    }


def ordinal_prediction(eta):
    return 4 / (1 + np.exp(-np.clip(eta, -30, 30)))


class OrdinalActivityModel:
    """Bounded ordinal score, squared level loss; no count offset or count likelihood."""

    def __init__(self, policy):
        self.policy = policy
        self.settings = policy["neural"]

    @staticmethod
    def gradient(network, y, eta, cache, settings):
        prediction = ordinal_prediction(eta)
        derivative = 2 * (prediction - y) * prediction * (1 - prediction / 4)
        return network.gradients(
            y,
            eta,
            cache,
            settings["weight_decay"],
            settings["embedding_decay"],
            output_gradient=derivative,
        )

    def fit(self, fit, validation, targets):
        self.encoder = Encoder(fit)
        xt, mt, et = self.encoder.encode(fit)
        xv, mv, ev = self.encoder.encode(validation)
        yt = np.array([targets.label(r) for r in fit], dtype=float)
        yv = np.array([targets.label(r) for r in validation], dtype=float)
        if not len(yt) or not len(yv) or np.any(~np.isfinite(yt)) or np.any(~np.isfinite(yv)):
            raise ModelError("ordinal_inner_target_unavailable")
        fraction = float(np.clip(yt.mean() / 4, 0.01, 0.99))
        base = math.log(fraction / (1 - fraction))
        settings = self.settings
        self.history = []
        for member in range(settings["seeds"]):
            net = _Network(
                len(self.encoder.numeric),
                settings["hidden"],
                {k: v.shape[1] for k, v in et.items()},
                np.random.default_rng(self.policy["seed"] + member),
                base,
            )
            best_loss, best_epoch, waited = math.inf, 0, 0
            for epoch in range(1, settings["max_epochs"] + 1):
                eta, _, cache = net.forward(xt, et, np.zeros(len(fit)), mt)
                net.adam(self.gradient(net, yt, eta, cache, settings), settings["learning_rate"])
                prediction = ordinal_prediction(
                    net.forward(xv, ev, np.zeros(len(validation)), mv)[0]
                )
                loss = float(np.mean((prediction - yv) ** 2))
                if not math.isfinite(loss):
                    raise ModelError("nonfinite_ordinal_inner_loss")
                if loss < best_loss - 1e-9:
                    best_loss, best_epoch, waited = loss, epoch, 0
                else:
                    waited += 1
                    if waited >= settings["patience"]:
                        break
            self.history.append(
                {
                    "seed": self.policy["seed"] + member,
                    "best_epoch": best_epoch,
                    "epochs_run": epoch,
                    "inner_level_mse": best_loss,
                }
            )
        return self

    def refit(self, train, targets):
        selected = self.encoder
        encoder = Encoder(train)
        encoder.numeric = [v for v in encoder.numeric if v in selected.numeric]
        encoder.stats = {k: v for k, v in encoder.stats.items() if k in selected.stats}
        encoder.categories = {
            k: v for k, v in encoder.categories.items() if k in selected.categories
        }
        encoder.rejected.update(selected.rejected)
        self.encoder = encoder
        x, mask, embeddings = encoder.encode(train)
        y = np.array([targets.label(r) for r in train], dtype=float)
        fraction = float(np.clip(y.mean() / 4, 0.01, 0.99))
        base = math.log(fraction / (1 - fraction))
        settings = self.settings
        self.members = []
        for member, history in enumerate(self.history):
            net = _Network(
                len(encoder.numeric),
                settings["hidden"],
                {k: v.shape[1] for k, v in embeddings.items()},
                np.random.default_rng(self.policy["seed"] + member),
                base,
            )
            for _ in range(history["best_epoch"]):
                eta, _, cache = net.forward(x, embeddings, np.zeros(len(train)), mask)
                net.adam(self.gradient(net, y, eta, cache, settings), settings["learning_rate"])
            if not all(np.all(np.isfinite(value)) for value in net.p.values()):
                raise ModelError("nonfinite_ordinal_weights")
            self.members.append(net)
        return self

    def predict(self, rows):
        x, mask, embeddings = self.encoder.encode(rows)
        return np.mean(
            [
                ordinal_prediction(net.forward(x, embeddings, np.zeros(len(rows)), mask)[0])
                for net in self.members
            ],
            axis=0,
        )

    @classmethod
    def restore(cls, metadata, archive):
        if metadata.get("family") != "ordinal_activity_neural_additive":
            raise ValueError("Not an ordinal activity model")
        restored = MaskedCountModel.restore(metadata, archive)
        model = cls({"neural": {}})
        model.encoder, model.members, model.history = (
            restored.encoder,
            restored.members,
            restored.history,
        )
        return model

    def describe(self):
        return {
            "family": "ordinal_activity_neural_additive",
            "target": "five ordered activity levels",
            "loss": "mean squared ordered-level distance",
            "output": "bounded ordinal score 0..4, rounded for level diagnostics; no mapping to production index changed",
            "numeric_components": [f"{group}/{feature}" for group, feature in self.encoder.numeric],
            "numeric_stats": self.encoder.stats,
            "categorical_levels": self.encoder.categories,
            "not_estimable": self.encoder.rejected,
            "history": self.history,
            "exportable": False,
        }
