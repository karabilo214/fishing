"""Full species model in the structure agreed with the customer (ADR-0012):

    log(mu_i) = log(E_i) + alpha_s + sum_k f_sk(group_k) + g_s(T_i, Hydrology_i)
                + u_waterbody + u_angler

Components are penalised cubic B-spline smooths (one feature), full bivariate tensor smooths
(``tensor``, like mgcv ``te`` — e.g. ``f(P, dP)``), pure interactions (``interaction``, like
mgcv ``ti`` — e.g. ``g(T, Hydrology)`` next to its main effects), unpenalised linear or categorical terms, and Gaussian
random intercepts expressed as ridge penalties. All smoothing parameters are selected by GCV
with coordinate search. Unseen waterbodies and anglers are predicted at the population level.
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from .features import FEATURES, GROUPS
from .models import ModelError, _bspline_basis, _check_training, gcv_score, pirls

KINDS = ("smooth", "tensor", "interaction", "linear", "categorical")
RANDOM_EFFECTS = ("waterbody", "angler")
LAMBDA_GRID = np.logspace(-3, 5, 17)


@dataclass(frozen=True)
class Component:
    name: str
    group: str
    kind: str
    features: tuple[str, ...]

    def __post_init__(self):
        if self.group not in GROUPS + ("interaction",):
            raise ValueError(f"Unknown factor group: {self.group}")
        if self.kind not in KINDS:
            raise ValueError(f"Unknown component kind: {self.kind}")
        expected = 2 if self.kind in ("tensor", "interaction") else 1
        if len(self.features) != expected or any(f not in FEATURES for f in self.features):
            raise ValueError(f"Component {self.name} needs {expected} known feature(s)")
        numeric = all(FEATURES[f].kind != "categorical" for f in self.features)
        if (self.kind == "categorical") == numeric:
            raise ValueError(f"Component {self.name}: kind does not match feature type")

    @classmethod
    def from_dict(cls, d):
        return cls(d["name"], d["group"], d["kind"], tuple(d["features"]))


def _smooth_basis(x, lo, hi, k):
    return _bspline_basis(x, lo, hi, k)


def _row_kron(a, b):
    return np.einsum("ni,nj->nij", a, b).reshape(len(a), -1)


def _centering(B):
    q, _ = np.linalg.qr(B.mean(axis=0).reshape(-1, 1), mode="complete")
    return q[:, 1:]


class _Block:
    """One component's columns and penalties, fitted on training rows."""

    def __init__(self, component):
        self.c = component

    def fit(self, frame):
        c = self.c
        if c.kind == "linear":
            x = frame.values[c.features[0]].astype(float)
            if np.ptp(x) == 0:
                raise ModelError(f"no_variation:{c.features[0]}")
            self.center = float(x.mean())
            self.domain = [[float(x.min()), float(x.max())]]
            self.penalties = []
        elif c.kind == "categorical":
            x = frame.values[c.features[0]].astype(str)
            levels, counts = np.unique(x, return_counts=True)
            if len(levels) < 2:
                raise ModelError(f"no_variation:{c.features[0]}")
            self.reference = sorted(zip(-counts, levels, strict=True))[0][1]
            self.levels = [lv for lv in sorted(levels) if lv != self.reference]
            self.penalties = []
        else:
            self.margins = []
            for f in c.features:
                x = frame.values[f].astype(float)
                unique = len(np.unique(x))
                if unique < 4:
                    raise ModelError(f"too_few_unique_values:{f}")
                k = int(min(10 if c.kind == "smooth" else 5, max(4, unique)))
                self.margins.append((float(x.min()), float(x.max()), k))
            self.domain = [[lo, hi] for lo, hi, _ in self.margins]
            xs = [frame.values[f].astype(float) for f in c.features]
            margins = [
                _smooth_basis(x, lo, hi, k) for x, (lo, hi, k) in zip(xs, self.margins, strict=True)
            ]
            diffs = [np.diff(np.eye(k), 2, axis=0) for _, _, k in self.margins]
            if c.kind == "smooth":
                self.Z = _centering(margins[0])
                self.penalties = [self.Z.T @ diffs[0].T @ diffs[0] @ self.Z]
            elif c.kind == "tensor":
                # te(): full bivariate surface (includes both main effects), one constraint.
                self.Z = _centering(_row_kron(*margins))
                (_, _, k1), (_, _, k2) = self.margins
                S1 = np.kron(diffs[0].T @ diffs[0], np.eye(k2))
                S2 = np.kron(np.eye(k1), diffs[1].T @ diffs[1])
                self.penalties = [self.Z.T @ S1 @ self.Z, self.Z.T @ S2 @ self.Z]
            else:
                # ti(): pure interaction; each margin is centred first, so the main effects
                # stay with their own components and the model remains identifiable.
                self.Zm = [_centering(B) for B in margins]
                P = [Z.T @ D.T @ D @ Z for Z, D in zip(self.Zm, diffs, strict=True)]
                w1, w2 = P[0].shape[0], P[1].shape[0]
                self.penalties = [np.kron(P[0], np.eye(w2)), np.kron(np.eye(w1), P[1])]
        self.width = self.columns(frame).shape[1]
        return self

    def basis(self, xs):
        """Constrained basis of a smooth, tensor or interaction at the given feature values."""
        margins = [
            _smooth_basis(np.asarray(x, dtype=float), lo, hi, k)
            for x, (lo, hi, k) in zip(xs, self.margins, strict=True)
        ]
        if self.c.kind == "smooth":
            return margins[0] @ self.Z
        if self.c.kind == "tensor":
            return _row_kron(*margins) @ self.Z
        return _row_kron(*(B @ Z for B, Z in zip(margins, self.Zm, strict=True)))

    def columns(self, frame):
        c = self.c
        if c.kind == "linear":
            return (frame.values[c.features[0]].astype(float) - self.center)[:, None]
        if c.kind == "categorical":
            x = frame.values[c.features[0]].astype(str)
            unknown = set(x.tolist()) - set(self.levels) - {self.reference}
            if unknown:
                raise ModelError(f"unseen_level:{c.features[0]}")
            return np.column_stack([(x == lv).astype(float) for lv in self.levels])
        return self.basis([frame.values[f] for f in c.features])

    def extrapolated(self, frame):
        if self.c.kind not in ("smooth", "tensor", "interaction"):
            return 0
        out = np.zeros(len(frame), dtype=bool)
        for f, (lo, hi, _) in zip(self.c.features, self.margins, strict=True):
            x = frame.values[f].astype(float)
            out |= (x < lo) | (x > hi)
        return int(out.sum())


class AdditiveModel:
    family = "gamm_full"
    exportable = False

    def __init__(self, components, random_effects, policy):
        self.components = list(components)
        self.random_effects = [r for r in random_effects if r in RANDOM_EFFECTS]
        self.level = policy["ci_level"]

    def _design(self, frame, fit):
        cols, spans, penalties = [np.ones((len(frame), 1))], {}, []
        start = 1
        if fit:
            self.blocks = [_Block(c).fit(frame) for c in self.components]
            self.re_levels = {}
        for block in self.blocks:
            X = block.columns(frame)
            cols.append(X)
            spans[block.c.name] = (start, start + X.shape[1])
            for P in block.penalties:
                penalties.append((block.c.name, start, P))
            start += X.shape[1]
        for re in self.random_effects:
            g = frame.groups[re]
            if fit:
                levels = sorted(v for v in set(g.tolist()) if v)
                if len(levels) < 3:
                    raise ModelError(f"too_few_groups_for_random_effect:{re}")
                self.re_levels[re] = levels
            R = np.column_stack([(g == lv).astype(float) for lv in self.re_levels[re]])
            cols.append(R)
            spans[f"u_{re}"] = (start, start + R.shape[1])
            penalties.append((f"u_{re}", start, np.eye(R.shape[1])))
            start += R.shape[1]
        return np.column_stack(cols), spans, penalties

    @staticmethod
    def _penalty(p, penalties, lambdas):
        S = np.zeros((p, p))
        for (_, start, P), lam in zip(penalties, lambdas, strict=True):
            w = P.shape[0]
            S[start : start + w, start : start + w] += lam * P
        return S

    def fit(self, frame):
        _check_training(frame)
        X, self.spans, penalties = self._design(frame, fit=True)
        n, p = X.shape
        lambdas = [1.0] * len(penalties)
        # Penalised models may have more coefficients than rows; what must stay identifiable
        # is the unpenalised subspace (intercept, linear and categorical terms, spline null
        # spaces).
        unpenalised = p - np.linalg.matrix_rank(self._penalty(p, penalties, lambdas))
        if unpenalised >= n - 1:
            raise ModelError("unpenalised_terms_exceed_rows")

        def score(lams):
            try:
                fit = pirls(X, frame.y, frame.offset, self._penalty(p, penalties, lams))
            except ModelError:
                return None, None
            value = gcv_score(fit, n)
            return (None, None) if value is None else (value, fit)

        best_score, best_fit = score(lambdas)
        if best_score is None:
            lambdas = [LAMBDA_GRID[-1]] * len(penalties)
            best_score, best_fit = score(lambdas)
        if best_score is None:
            raise ModelError("no_admissible_smoothing_parameters")
        for _ in range(3):
            improved = False
            for j in range(len(lambdas)):
                for lam in LAMBDA_GRID:
                    trial = lambdas.copy()
                    trial[j] = lam
                    s, f = score(trial)
                    if s is not None and s < best_score - 1e-10:
                        best_score, best_fit, lambdas, improved = s, f, trial, True
            if not improved:
                break
        self.lambdas = {
            f"{name}#{i}": lam
            for i, ((name, _, _), lam) in enumerate(zip(penalties, lambdas, strict=True))
        }
        self.beta, self.edf, self.gcv = best_fit["beta"], best_fit["edf"], best_score
        self.scale = max(best_fit["pearson"] / max(n - self.edf, 1.0), 1.0)
        self.cov = best_fit["A_inv"] * self.scale
        W = best_fit["mu"]
        F = best_fit["A_inv"] @ ((X.T * W) @ X)
        self.component_edf = {k: float(np.trace(F[a:b, a:b])) for k, (a, b) in self.spans.items()}
        self.n = n
        return self

    def predict(self, frame):
        X, _, _ = self._design(frame, fit=False)
        return np.exp(X @ self.beta + frame.offset)

    def extrapolated_rows(self, frame):
        return sum(b.extrapolated(frame) for b in self.blocks)

    def _component_summary(self, block):
        from scipy.stats import norm

        a, b = self.spans[block.c.name]
        coef, V = self.beta[a:b], self.cov[a:b, a:b]
        q = float(norm.ppf(0.5 + self.level / 2))
        out = {
            "group": block.c.group,
            "kind": block.c.kind,
            "features": list(block.c.features),
            "edf": self.component_edf[block.c.name],
        }
        if block.c.kind == "linear":
            se = float(np.sqrt(max(V[0, 0], 0.0)))
            out.update(
                coefficient=float(coef[0]),
                ci=[float(coef[0] - q * se), float(coef[0] + q * se)],
                reference=block.center,
                domain=block.domain[0],
            )
        elif block.c.kind == "categorical":
            se = np.sqrt(np.clip(np.diag(V), 0.0, None))
            out.update(
                reference_level=block.reference,
                levels={
                    lv: {"coefficient": float(c), "ci": [float(c - q * s), float(c + q * s)]}
                    for lv, c, s in zip(block.levels, coef, se, strict=True)
                },
            )
        elif block.c.kind == "smooth":
            lo, hi, _ = block.margins[0]
            grid = np.linspace(lo, hi, 25)
            B = block.basis([grid])
            f = B @ coef
            se = np.sqrt(np.clip(np.einsum("ij,jk,ik->i", B, V, B), 0.0, None))
            out.update(
                domain=[lo, hi],
                curve=[
                    {
                        "x": float(x),
                        "log_rate_effect": float(v),
                        "ci_low": float(v - q * s),
                        "ci_high": float(v + q * s),
                    }
                    for x, v, s in zip(grid, f, se, strict=True)
                ],
            )
        else:
            (lo1, hi1, _), (lo2, hi2, _) = block.margins
            g1, g2 = np.linspace(lo1, hi1, 7), np.linspace(lo2, hi2, 7)
            T = block.basis([np.repeat(g1, 7), np.tile(g2, 7)])
            out.update(
                domain=block.domain,
                surface=[
                    {"x1": float(x1), "x2": float(x2), "log_rate_effect": float(v)}
                    for x1, x2, v in zip(np.repeat(g1, 7), np.tile(g2, 7), T @ coef, strict=True)
                ],
            )
        return out

    def describe(self):
        random = {}
        for re in self.random_effects:
            a, b = self.spans[f"u_{re}"]
            lam = next(v for k, v in self.lambdas.items() if k.startswith(f"u_{re}#"))
            random[re] = {
                "levels": b - a,
                "variance": float(self.scale / lam),
                "edf": self.component_edf[f"u_{re}"],
            }
        return {
            "family": self.family,
            "link": "log",
            "offset": "log(effort)",
            "structure": "log(mu) = log(E) + alpha + sum f_k + g + u_waterbody + u_angler",
            "intercept": float(self.beta[0]),
            "components": {b.c.name: self._component_summary(b) for b in self.blocks},
            "random_effects": random,
            "smoothing_lambdas": self.lambdas,
            "effective_degrees_of_freedom": self.edf,
            "gcv": self.gcv,
            "dispersion_scale": self.scale,
            "observations": self.n,
        }
