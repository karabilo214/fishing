"""Joint count neural model with observed-only components and training-only encoders."""

from __future__ import annotations

import math

import numpy as np

from .models import ModelError
from .neural import _Network
from .validation_data import CATEGORICAL, finite


def arrays(rows):
    return np.array([r["count"] for r in rows], dtype=float), np.log([r["effort"] for r in rows])


class Encoder:
    """Fit on inner training only; absent measurements produce no factor contribution."""

    def __init__(self, rows, minimum_observed=5):
        self.numeric, self.stats, self.categories, self.rejected = [], {}, {}, {}
        groups = sorted({r["group"] for r in rows})
        features = sorted({k for r in rows for k in r["features"]})
        for group in groups:
            for feature in features:
                key = f"{group}/{feature}"
                observed = [
                    r["features"][feature]
                    for r in rows
                    if r["group"] == group and feature in r["features"]
                ]
                if len(observed) < minimum_observed or len(set(observed)) < 2:
                    self.rejected[key] = "insufficient_observed_training_values_or_no_variation"
                    continue
                if feature in CATEGORICAL:
                    self.categories[key] = sorted(set(observed))
                else:
                    x = np.asarray(observed, dtype=float)
                    self.numeric.append((group, feature))
                    self.stats[key] = [
                        float(x.mean()),
                        float(x.std()) or 1.0,
                        float(x.min()),
                        float(x.max()),
                    ]
        self.categories["species"] = sorted({r["species"] for r in rows})
        for effect, field in (
            ("waterbody_effect", "verified_waterbody"),
            ("angler_effect", "angler"),
        ):
            levels = sorted({r[field] for r in rows if r.get(field)})
            if levels:
                self.categories[effect] = levels

    def encode(self, rows):
        x = np.zeros((len(rows), len(self.numeric), 2))
        mask = np.zeros((len(rows), len(self.numeric)))
        for j, (group, feature) in enumerate(self.numeric):
            mean, sd, _, _ = self.stats[f"{group}/{feature}"]
            for i, row in enumerate(rows):
                value = row["features"].get(feature)
                if row["group"] == group and finite(value):
                    x[i, j, 0] = (value - mean) / sd
                    mask[i, j] = 1
        embeddings = {}
        for key, levels in self.categories.items():
            if key == "species":
                values = [r["species"] for r in rows]
            elif key in {"waterbody_effect", "angler_effect"}:
                field = "verified_waterbody" if key == "waterbody_effect" else "angler"
                values = [r.get(field) for r in rows]
            else:
                group, feature = key.split("/", 1)
                values = [r["features"].get(feature) if r["group"] == group else None for r in rows]
            embeddings[key] = np.column_stack(
                [np.array(values, dtype=object) == level for level in levels]
            ).astype(float)
        return x, mask, embeddings

    def diagnostics(self, rows):
        unknown = {}
        for key, levels in self.categories.items():
            if key == "species":
                unknown[key] = sum(r["species"] not in levels for r in rows)
            elif key in {"waterbody_effect", "angler_effect"}:
                field = "verified_waterbody" if key == "waterbody_effect" else "angler"
                unknown[key] = sum(bool(r.get(field)) and r[field] not in levels for r in rows)
            else:
                group, feature = key.split("/", 1)
                unknown[key] = sum(
                    r["group"] == group
                    and feature in r["features"]
                    and r["features"][feature] not in levels
                    for r in rows
                )
        outside = 0
        for row in rows:
            if any(
                row["group"] == group
                and feature in row["features"]
                and not self.stats[f"{group}/{feature}"][2]
                <= row["features"][feature]
                <= self.stats[f"{group}/{feature}"][3]
                for group, feature in self.numeric
            ):
                outside += 1
        return {"unknown_category_rows": unknown, "rows_outside_numeric_training_domain": outside}


def group_mean_predict(train, test):
    """Fallback mean rates are learned from training only; no test counts or new-lake fitting."""
    rates = {}
    for key in sorted({r["species"] for r in train}):
        rows = [r for r in train if r["species"] == key]
        rates[key] = sum(r["count"] for r in rows) / sum(r["effort"] for r in rows)
    group_rates = {}
    for group in sorted({r["group"] for r in train}):
        rows = [r for r in train if r["group"] == group]
        group_rates[group] = sum(r["count"] for r in rows) / sum(r["effort"] for r in rows)
    predictions = []
    for row in test:
        rate = rates.get(row["species"], group_rates.get(row["group"]))
        if rate is None:
            predictions.append(float("nan"))
        else:
            predictions.append(max(1e-12, rate * row["effort"]))
    return np.asarray(predictions), {"species_rates": rates, "group_fallback_rates": group_rates}


class MaskedCountModel:
    """Group-specific factor curves and species intercepts trained jointly by backprop."""

    def __init__(self, policy):
        self.policy = policy
        self.settings = policy["neural"]

    def fit(self, fit_rows, validation_rows):
        if not fit_rows or not validation_rows or sum(r["count"] for r in fit_rows) == 0:
            raise ModelError("insufficient_inner_training_or_validation")
        self.encoder = Encoder(fit_rows)
        xt, mt, et = self.encoder.encode(fit_rows)
        xv, mv, ev = self.encoder.encode(validation_rows)
        yt, ot = arrays(fit_rows)
        yv, ov = arrays(validation_rows)
        settings = self.settings
        base = math.log(max(yt.sum(), 1e-9) / np.exp(ot).sum())
        self.members, self.history = [], []
        for member in range(settings["seeds"]):
            net = _Network(
                len(self.encoder.numeric),
                settings["hidden"],
                {k: v.shape[1] for k, v in et.items()},
                np.random.default_rng(self.policy["seed"] + member),
                base,
            )
            best, best_loss, best_epoch, waited = net.snapshot(), math.inf, 0, 0
            for epoch in range(1, settings["max_epochs"] + 1):
                eta, _, cache = net.forward(xt, et, ot, mt)
                gradient = net.gradients(
                    yt, eta, cache, settings["weight_decay"], settings["embedding_decay"]
                )
                net.adam(gradient, settings["learning_rate"])
                eta_val, _, _ = net.forward(xv, ev, ov, mv)
                loss = net.loss(yv, eta_val)
                if not math.isfinite(loss):
                    raise ModelError("nonfinite_inner_validation_loss")
                if loss < best_loss - 1e-9:
                    best, best_loss, best_epoch, waited = net.snapshot(), loss, epoch, 0
                else:
                    waited += 1
                    if waited >= settings["patience"]:
                        break
            net.p = best
            self.members.append(net)
            self.history.append(
                {
                    "seed": self.policy["seed"] + member,
                    "best_epoch": best_epoch,
                    "epochs_run": epoch,
                    "inner_validation_loss": best_loss,
                    "stopped_early": epoch < settings["max_epochs"],
                }
            )
        return self

    def refit(self, rows):
        """Use all outer-training rows for epochs selected without outer-test access."""
        selected = self.encoder
        encoder = Encoder(rows)
        encoder.numeric = [item for item in encoder.numeric if item in selected.numeric]
        encoder.stats = {
            key: value for key, value in encoder.stats.items() if key in selected.stats
        }
        encoder.categories = {
            key: value for key, value in encoder.categories.items() if key in selected.categories
        }
        encoder.rejected.update(selected.rejected)
        self.encoder = encoder
        x, mask, embeddings = encoder.encode(rows)
        y, offset = arrays(rows)
        base = math.log(max(y.sum(), 1e-9) / np.exp(offset).sum())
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
                eta, _, cache = net.forward(x, embeddings, offset, mask)
                gradient = net.gradients(
                    y, eta, cache, settings["weight_decay"], settings["embedding_decay"]
                )
                net.adam(gradient, settings["learning_rate"])
            if not all(np.all(np.isfinite(value)) for value in net.p.values()):
                raise ModelError("nonfinite_refitted_weights")
            self.members.append(net)
            history["refit_epochs_on_all_outer_training"] = history["best_epoch"]
        return self

    def predict(self, rows):
        x, mask, embeddings = self.encoder.encode(rows)
        offset = np.log([r["effort"] for r in rows])
        return np.exp(
            np.mean([net.forward(x, embeddings, offset, mask)[0] for net in self.members], axis=0)
        )

    @classmethod
    def restore(cls, metadata, archive):
        """Restore numeric weights/encoders without executing pickle or fitting test data."""
        model = cls({"neural": {}})
        model.history = metadata["history"]
        encoder = Encoder.__new__(Encoder)
        encoder.numeric = [tuple(key.split("/", 1)) for key in metadata["numeric_components"]]
        encoder.stats = metadata["numeric_stats"]
        encoder.categories = metadata["categorical_levels"]
        encoder.rejected = metadata["not_estimable"]
        model.encoder, model.members = encoder, []
        for member in range(len(model.history)):
            prefix = f"seed{member}/"
            net = _Network.__new__(_Network)
            net.p = {
                key[len(prefix) :]: archive[key].copy()
                for key in archive.files
                if key.startswith(prefix)
            }
            if not net.p or not all(np.all(np.isfinite(value)) for value in net.p.values()):
                raise ValueError("Missing or nonfinite saved network weights")
            model.members.append(net)
        return model

    def describe(self):
        return {
            "family": "observed_only_group_neural_additive",
            "offset": "log(source exposure)",
            "numeric_components": [f"{group}/{feature}" for group, feature in self.encoder.numeric],
            "numeric_stats": self.encoder.stats,
            "categorical_levels": self.encoder.categories,
            "not_estimable": self.encoder.rejected,
            "history": self.history,
            "missingness": "Unknown measurement means zero component contribution, never an invented measurement; masks also multiply backprop gradients.",
            "unknown_category": "Zero category deviation; no new category estimated from test outcomes.",
            "encoder_fit_scope": "inner_training_for_epoch_selection_then_all_outer_training_for_refit; no outer_test",
            "exportable": False,
        }
