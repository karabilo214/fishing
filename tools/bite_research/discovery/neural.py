"""Neural additive count model trained by backpropagation (customer approach, 30.11.2026).

    log(mu) = log(E) + alpha_category + sum_k f_k(x_k) + embeddings + u_waterbody + u_angler

Every numeric component f_k is a small tanh network (one input for a factor, two for
``f(P, dP)`` or ``g(T, Hydrology)``); categorical components and random effects are
learned embeddings with weight decay. All weights are trained jointly by backpropagating
the Poisson negative log-likelihood with Adam.

Training stops at the minimum of the error on an *inner* validation split carved out of
the training rows (grouped by waterbody when possible) and restores the best weights.
The outer held-out fold used by the engine is never seen during training, so the reported
error is measured on data the model did not learn from. Several seeds are averaged.
"""

from __future__ import annotations

import hashlib
import math
from dataclasses import dataclass

import numpy as np

from .features import FEATURES
from .models import ModelError, _check_training

DEFAULTS = {
    "hidden": 8,
    "learning_rate": 0.01,
    "max_epochs": 2000,
    "patience": 150,
    "weight_decay": 1e-3,
    "embedding_decay": 1e-2,
    "seeds": 3,
    "inner_validation_fraction": 0.25,
}


@dataclass(frozen=True)
class NeuralComponent:
    name: str
    features: tuple[str, ...]  # one or two numeric features, or one categorical feature

    @property
    def categorical(self):
        return FEATURES[self.features[0]].kind == "categorical"


def components_from_terms(terms):
    out = []
    for t in terms:
        features = (t.feature, t.other) if t.shape == "interaction" else (t.feature,)
        out.append(NeuralComponent(t.label, features))
    return out


class _Encoder:
    """Standardises numeric inputs and indexes categorical levels on training rows only."""

    def __init__(self, components, random_effects, frame):
        self.numeric = [c for c in components if not c.categorical]
        self.categorical = [c for c in components if c.categorical]
        self.random_effects = list(random_effects)
        self.stats = {}
        for c in self.numeric:
            for f in c.features:
                x = frame.values[f].astype(float)
                if np.ptp(x) == 0:
                    raise ModelError(f"no_variation:{f}")
                self.stats[f] = (
                    float(x.mean()),
                    float(x.std()) or 1.0,
                    float(x.min()),
                    float(x.max()),
                )
        self.levels = {}
        self.references = {}
        for c in self.categorical:
            values, counts = np.unique(frame.values[c.features[0]].astype(str), return_counts=True)
            if len(values) < 2:
                raise ModelError(f"no_variation:{c.features[0]}")
            reference = sorted(zip(-counts, values, strict=True))[0][1]
            self.references[c.name] = reference
            self.levels[c.name] = [v for v in sorted(values) if v != reference]
        for group in ["species"] + self.random_effects:
            values = sorted(v for v in set(frame.groups[group].tolist()) if v)
            self.levels[f"group:{group}"] = values

    def numeric_inputs(self, frame):
        """(n, K, 2) standardised inputs; single-feature components use a zero second slot."""
        n = len(frame)
        out = np.zeros((n, len(self.numeric), 2))
        for k, c in enumerate(self.numeric):
            for j, f in enumerate(c.features):
                mean, sd, _, _ = self.stats[f]
                out[:, k, j] = (frame.values[f].astype(float) - mean) / sd
        return out

    def embeddings(self, frame):
        blocks = {}
        for c in self.categorical:
            values = frame.values[c.features[0]].astype(str)
            unknown = set(values.tolist()) - set(self.levels[c.name]) - {self.references[c.name]}
            if unknown:
                raise ModelError(f"unseen_level:{c.features[0]}")
            blocks[c.name] = np.column_stack(
                [(values == lv).astype(float) for lv in self.levels[c.name]]
            )
        for group in ["species"] + self.random_effects:
            values = frame.groups[group]
            levels = self.levels[f"group:{group}"]
            blocks[f"group:{group}"] = (
                np.column_stack([(values == lv).astype(float) for lv in levels])
                if levels
                else np.zeros((len(values), 0))
            )
        return blocks


class _Network:
    """All component sub-networks batched as tensors so one epoch is a few numpy calls."""

    def __init__(self, n_components, hidden, embedding_sizes, rng, base):
        k, h = n_components, hidden
        self.p = {
            "W1": rng.normal(0, 1.0, (k, 2, h)),
            "b1": np.zeros((k, h)),
            "W2": rng.normal(0, 1 / math.sqrt(h), (k, h, h)),
            "b2": np.zeros((k, h)),
            "W3": rng.normal(0, 0.1 / math.sqrt(h), (k, h)),
            "b3": np.zeros(k),
            "bias": np.array([base]),
        }
        for name, size in embedding_sizes.items():
            self.p[f"E:{name}"] = np.zeros(size)
        self.m = {k_: np.zeros_like(v) for k_, v in self.p.items()}
        self.v = {k_: np.zeros_like(v) for k_, v in self.p.items()}
        self.t = 0

    def forward(self, X, E, offset, component_mask=None):
        p = self.p
        if X.shape[1]:
            a1 = np.einsum("nki,kih->nkh", X, p["W1"]) + p["b1"]
            h1 = np.tanh(a1)
            a2 = np.einsum("nkh,khj->nkj", h1, p["W2"]) + p["b2"]
            h2 = np.tanh(a2)
            f = np.einsum("nkh,kh->nk", h2, p["W3"]) + p["b3"]
        else:
            h1 = h2 = f = np.zeros((len(offset), 0))
        effects = f if component_mask is None else f * component_mask
        eta = offset + p["bias"][0] + effects.sum(axis=1)
        for name, block in E.items():
            eta = eta + block @ p[f"E:{name}"]
        cache = (X, h1, h2, E) if component_mask is None else (X, h1, h2, E, component_mask)
        return np.clip(eta, -30, 30), f, cache

    def loss(self, y, eta):
        mu = np.exp(eta)
        return float(np.mean(mu - y * eta))

    def gradients(self, y, eta, cache, decay, embedding_decay, output_gradient=None):
        X, h1, h2, E = cache[:4]
        component_mask = cache[4] if len(cache) == 5 else None
        p = self.p
        n = len(y)
        d_eta = (
            (np.exp(eta) - y) / n if output_gradient is None else np.asarray(output_gradient) / n
        )
        g = {"bias": np.array([d_eta.sum()])}
        if X.shape[1]:
            d_f = np.repeat(d_eta[:, None], X.shape[1], axis=1)
            if component_mask is not None:
                d_f *= component_mask
            g["W3"] = np.einsum("nk,nkh->kh", d_f, h2)
            g["b3"] = d_f.sum(axis=0)
            d_h2 = d_f[:, :, None] * p["W3"][None]
            d_a2 = d_h2 * (1 - h2**2)
            g["W2"] = np.einsum("nkh,nkj->khj", h1, d_a2)
            g["b2"] = d_a2.sum(axis=0)
            d_h1 = np.einsum("nkj,khj->nkh", d_a2, p["W2"])
            d_a1 = d_h1 * (1 - h1**2)
            g["W1"] = np.einsum("nki,nkh->kih", X, d_a1)
            g["b1"] = d_a1.sum(axis=0)
            for key in ("W1", "W2", "W3"):
                g[key] = g[key] + 2 * decay * p[key]
        else:
            for key in ("W1", "b1", "W2", "b2", "W3", "b3"):
                g[key] = np.zeros_like(p[key])
        for name, block in E.items():
            key = f"E:{name}"
            g[key] = block.T @ d_eta + 2 * embedding_decay * p[key]
        return g

    def penalised_loss(self, y, eta, decay, embedding_decay):
        reg = decay * sum(float(np.sum(self.p[k] ** 2)) for k in ("W1", "W2", "W3"))
        reg += embedding_decay * sum(
            float(np.sum(v**2)) for k, v in self.p.items() if k.startswith("E:")
        )
        return self.loss(y, eta) + reg

    def adam(self, g, lr, beta1=0.9, beta2=0.999, eps=1e-8):
        self.t += 1
        for k in self.p:
            self.m[k] = beta1 * self.m[k] + (1 - beta1) * g[k]
            self.v[k] = beta2 * self.v[k] + (1 - beta2) * g[k] ** 2
            m_hat = self.m[k] / (1 - beta1**self.t)
            v_hat = self.v[k] / (1 - beta2**self.t)
            self.p[k] = self.p[k] - lr * m_hat / (np.sqrt(v_hat) + eps)

    def snapshot(self):
        return {k: v.copy() for k, v in self.p.items()}


class NeuralAdditive:
    family = "neural_additive"
    exportable = False

    def __init__(self, components, policy, random_effects=("waterbody",)):
        self.components = list(components)
        self.random_effects = list(random_effects)
        self.settings = {**DEFAULTS, **policy.get("neural", {})}
        self.seed = policy["seed"]

    def _split(self, frame):
        """Inner validation rows: whole waterbodies when there are enough, else hashed rows."""
        groups = frame.groups["waterbody"]
        labels = sorted(set(groups.tolist()))
        fraction = self.settings["inner_validation_fraction"]
        if len(labels) >= 4:
            ranked = sorted(labels, key=lambda g: hashlib.sha256(g.encode()).hexdigest())
            held = set(ranked[: max(1, round(len(labels) * fraction))])
            mask = np.array([g in held for g in groups.tolist()])
        else:
            mask = np.array(
                [
                    int(hashlib.sha256(i.encode()).hexdigest(), 16) % 100 < fraction * 100
                    for i in frame.observation_ids
                ]
            )
        if mask.all() or not mask.any():
            raise ModelError("inner_validation_split_failed")
        return np.flatnonzero(~mask), np.flatnonzero(mask)

    def fit(self, frame):
        _check_training(frame)
        train_idx, val_idx = self._split(frame)
        if frame.y[train_idx].sum() == 0:
            raise ModelError("no_training_catches")
        self.encoder = _Encoder(self.components, self.random_effects, frame)
        X = self.encoder.numeric_inputs(frame)
        E = self.encoder.embeddings(frame)
        sizes = {name: block.shape[1] for name, block in E.items()}
        base = math.log(max(frame.y[train_idx].sum(), 1e-9) / np.exp(frame.offset[train_idx]).sum())
        s = self.settings
        self.members, self.history = [], []
        for member in range(s["seeds"]):
            rng = np.random.Generator(np.random.PCG64(self.seed + member))
            net = _Network(X.shape[1], s["hidden"], sizes, rng, base)
            best, best_loss, best_epoch, waited = net.snapshot(), math.inf, 0, 0
            for epoch in range(1, s["max_epochs"] + 1):
                Et = {k: v[train_idx] for k, v in E.items()}
                eta, _, cache = net.forward(X[train_idx], Et, frame.offset[train_idx])
                g = net.gradients(
                    frame.y[train_idx], eta, cache, s["weight_decay"], s["embedding_decay"]
                )
                net.adam(g, s["learning_rate"])
                Ev = {k: v[val_idx] for k, v in E.items()}
                val_eta, _, _ = net.forward(X[val_idx], Ev, frame.offset[val_idx])
                val_loss = net.loss(frame.y[val_idx], val_eta)
                if val_loss < best_loss - 1e-9:
                    best, best_loss, best_epoch, waited = net.snapshot(), val_loss, epoch, 0
                else:
                    waited += 1
                    if waited >= s["patience"]:
                        break
            net.p = best
            train_eta, _, _ = net.forward(
                X[train_idx], {k: v[train_idx] for k, v in E.items()}, frame.offset[train_idx]
            )
            self.members.append(net)
            self.history.append(
                {
                    "seed": self.seed + member,
                    "best_epoch": best_epoch,
                    "epochs_run": epoch,
                    "inner_validation_loss": best_loss,
                    "train_loss": net.loss(frame.y[train_idx], train_eta),
                }
            )
        self.n = len(frame)
        return self

    def _eta(self, frame):
        X = self.encoder.numeric_inputs(frame)
        E = self.encoder.embeddings(frame)
        return np.mean([net.forward(X, E, frame.offset)[0] for net in self.members], axis=0)

    def predict(self, frame):
        return np.exp(self._eta(frame))

    def extrapolated_rows(self, frame):
        out = np.zeros(len(frame), dtype=bool)
        for c in self.encoder.numeric:
            for f in c.features:
                _, _, lo, hi = self.encoder.stats[f]
                x = frame.values[f].astype(float)
                out |= (x < lo) | (x > hi)
        return int(out.sum())

    def curve(self, component, points=25):
        """Centred learned effect of a one-input component, mean and spread across seeds."""
        k = self.encoder.numeric.index(component)
        f = component.features[0]
        mean, sd, lo, hi = self.encoder.stats[f]
        grid = np.linspace(lo, hi, points)
        X = np.zeros((points, len(self.encoder.numeric), 2))
        X[:, k, 0] = (grid - mean) / sd
        values = []
        for net in self.members:
            _, fk, _ = net.forward(X, {}, np.zeros(points))
            values.append(fk[:, k] - fk[:, k].mean())
        values = np.array(values)
        return [
            {"x": float(x), "log_rate_effect": float(m), "seed_min": float(a), "seed_max": float(b)}
            for x, m, a, b in zip(
                grid, values.mean(axis=0), values.min(axis=0), values.max(axis=0), strict=True
            )
        ]

    def describe(self):
        numeric = set(self.encoder.numeric)
        components = {
            c.name: {
                "features": list(c.features),
                "curve": self.curve(c) if c in numeric and len(c.features) == 1 else None,
            }
            for c in self.components
        }
        return {
            "family": self.family,
            "link": "log",
            "offset": "log(effort)",
            "training": "backpropagation, Adam, early stopping on an inner validation split",
            "settings": self.settings,
            "components": components,
            "curves": {k: v["curve"] for k, v in components.items() if v["curve"]},
            "random_effects": self.random_effects,
            "species_levels": self.encoder.levels.get("group:species", []),
            "history": self.history,
            "observations": self.n,
            "exportable": False,
        }


def make_neural(terms, policy):
    return NeuralAdditive(components_from_terms(terms), policy)
