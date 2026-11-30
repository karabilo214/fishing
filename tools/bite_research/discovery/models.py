"""Count-model families compared by the discovery engine.

Every family predicts expected catch ``mu = effort * rate`` with ``log(effort)`` as an offset,
so all of them are scored with the same held-out Poisson deviance. Families:

* ``glm_poisson`` — Poisson GLM, Wald intervals with a Pearson (quasi-Poisson) scale.
* ``negative_binomial`` — NB2: maximum-likelihood dispersion, then coefficients and Wald
  intervals conditional on it.
* ``gam`` — penalised regression spline (P-IRLS, GCV-selected smoothing).
* ``gamm`` — the same smooth plus a waterbody random intercept (ridge penalty, as in mgcv);
  unseen waterbodies are predicted at the population level.
* ``catboost`` — gradient boosting with a Poisson loss; a flexible benchmark, never exported.
* ``symbolic`` — constrained symbolic regression: closed-form shapes selected by nested
  grouped cross-validation, then refitted as a Poisson GLM.
"""

from __future__ import annotations

import math
import warnings
from dataclasses import dataclass

import numpy as np

from .features import FEATURES, cyclic_columns

FAMILIES = (
    "glm_poisson",
    "negative_binomial",
    "gam",
    "gamm",
    "catboost",
    "symbolic",
    "neural_additive",
)
SHAPE_COMPLEXITY = ("linear", "log", "cyclic", "gaussian", "hinge", "quadratic")


class ModelError(Exception):
    """A fit or prediction could not be produced; reported, never silently replaced."""


@dataclass(frozen=True)
class Term:
    feature: str
    shape: str  # linear | log | quadratic | cyclic | hinge | categorical | interaction
    other: str | None = None

    @property
    def label(self):
        if self.shape == "interaction":
            return f"{self.feature}:{self.other}"
        return f"{self.shape}({self.feature})"


def default_shape(feature):
    return "categorical" if FEATURES[feature].kind == "categorical" else "linear"


def poisson_deviance(y, mu):
    y = np.asarray(y, dtype=float)
    mu = np.asarray(mu, dtype=float)
    if np.any(~np.isfinite(mu)) or np.any(mu <= 0):
        raise ModelError("non_positive_prediction")
    with np.errstate(divide="ignore", invalid="ignore"):
        term = np.where(y > 0, y * np.log(y / mu), 0.0)
    return float(2 * np.sum(term - (y - mu)))


class Design:
    """Fits term encodings on training rows and applies them unchanged to new rows."""

    def __init__(self, terms):
        self.terms = list(terms)
        self.state = {}

    def fit(self, frame):
        for t in self.terms:
            x = frame.values[t.feature]
            if t.shape == "categorical":
                levels, counts = np.unique(x.astype(str), return_counts=True)
                if len(levels) < 2:
                    raise ModelError(f"no_variation:{t.feature}")
                order = sorted(zip(-counts, levels, strict=True))
                self.state[t.label] = {"reference": order[0][1], "levels": sorted(levels)}
                continue
            x = x.astype(float)
            if np.ptp(x) == 0:
                raise ModelError(f"no_variation:{t.feature}")
            s = {
                "center": float(np.mean(x)),
                "scale": float(np.std(x)) or 1.0,
                "min": float(np.min(x)),
                "max": float(np.max(x)),
            }
            if t.shape == "log":
                if np.any(x <= 0):
                    raise ModelError(f"log_requires_positive:{t.feature}")
                s["log_center"] = float(np.mean(np.log(x)))
            if t.shape == "hinge":
                s["knot"] = float(np.median(x))
            if t.shape == "interaction":
                o = frame.values[t.other].astype(float)
                if np.ptp(o) == 0:
                    raise ModelError(f"no_variation:{t.other}")
                s["other_center"] = float(np.mean(o))
            self.state[t.label] = s
        return self

    def columns(self, frame):
        cols, names = [np.ones(len(frame))], ["intercept"]
        for t in self.terms:
            s = self.state[t.label]
            x = frame.values[t.feature]
            if t.shape == "categorical":
                x = x.astype(str)
                unknown = set(x.tolist()) - set(s["levels"])
                if unknown:
                    raise ModelError(f"unseen_level:{t.feature}")
                for level in s["levels"]:
                    if level != s["reference"]:
                        cols.append((x == level).astype(float))
                        names.append(f"{t.feature}[{level}]")
                continue
            x = x.astype(float)
            z = (x - s["center"]) / s["scale"]
            if t.shape == "linear":
                cols.append(x - s["center"])
                names.append(t.feature)
            elif t.shape == "log":
                if np.any(x <= 0):
                    raise ModelError(f"log_requires_positive:{t.feature}")
                cols.append(np.log(x) - s["log_center"])
                names.append(f"log({t.feature})")
            elif t.shape == "gaussian":
                cols += [x - s["center"], (x - s["center"]) ** 2]
                names += [f"{t.feature}~lin", f"{t.feature}~sq"]
            elif t.shape == "quadratic":
                cols += [z, z**2]
                names += [f"z({t.feature})", f"z({t.feature})^2"]
            elif t.shape == "hinge":
                cols += [x - s["center"], np.maximum(0.0, x - s["knot"])]
                names += [t.feature, f"max(0,{t.feature}-knot)"]
            elif t.shape == "cyclic":
                period = FEATURES[t.feature].period
                if period is None:
                    raise ModelError(f"not_cyclic:{t.feature}")
                c = cyclic_columns(x, period)
                cols += [c[:, 0], c[:, 1]]
                names += [f"sin({t.feature})", f"cos({t.feature})"]
            elif t.shape == "interaction":
                o = frame.values[t.other].astype(float)
                cols.append((x - s["center"]) * (o - s["other_center"]))
                names.append(f"{t.feature}*{t.other}")
            else:
                raise ModelError(f"unknown_shape:{t.shape}")
        return np.column_stack(cols), names

    def describe(self):
        return {t.label: self.state[t.label] for t in self.terms}


def _check_training(frame):
    if len(frame) == 0:
        raise ModelError("empty_training")
    if frame.y.sum() == 0:
        raise ModelError("no_training_catches")


def _ci(estimates, se, level):
    from scipy.stats import norm

    q = float(norm.ppf(0.5 + level / 2))
    return estimates - q * se, estimates + q * se


class GlmPoisson:
    family = "glm_poisson"
    exportable = True

    def __init__(self, terms, policy, **_):
        self.design = Design(terms)
        self.level = policy["ci_level"]

    def fit(self, frame):
        import statsmodels.api as sm

        _check_training(frame)
        X, self.names = self.design.fit(frame).columns(frame)
        if np.linalg.matrix_rank(X) < X.shape[1]:
            raise ModelError("rank_deficient_design")
        with warnings.catch_warnings():
            warnings.simplefilter("ignore")
            res = sm.GLM(frame.y, X, family=sm.families.Poisson(), offset=frame.offset).fit(
                scale="X2"
            )
        if not np.all(np.isfinite(res.params)):
            raise ModelError("non_finite_estimate")
        self.params = np.asarray(res.params)
        self.se = np.asarray(res.bse)
        self.cov = np.asarray(res.cov_params())
        self.scale = float(res.scale)
        for t in self.design.terms:
            if t.shape == "gaussian":
                g = self.gaussian(t.feature)
                lo, hi = self.design.state[t.label]["min"], self.design.state[t.label]["max"]
                if g is None or not lo < g["optimum"] < hi:
                    raise ModelError(f"no_interior_optimum:{t.feature}")
        self.n = len(frame)
        return self

    def predict(self, frame):
        X, _ = self.design.columns(frame)
        return np.exp(X @ self.params + frame.offset)

    def gaussian(self, feature):
        """Optimum form K(x) = exp(-(x - x_opt)^2 / (2 sigma^2)) with delta-method intervals.

        Returns None when the curvature is not negative (no optimum)."""
        from scipy.stats import norm

        i, j = self.names.index(f"{feature}~lin"), self.names.index(f"{feature}~sq")
        b1, b2 = self.params[i], self.params[j]
        if not b2 < 0:
            return None
        center = self.design.state[Term(feature, "gaussian").label]["center"]
        V = self.cov[np.ix_([i, j], [i, j])]
        optimum = center - b1 / (2 * b2)
        sigma = math.sqrt(-1 / (2 * b2))
        g_opt = np.array([-1 / (2 * b2), b1 / (2 * b2**2)])
        g_sig = np.array([0.0, (-2 * b2) ** -1.5])
        q = float(norm.ppf(0.5 + self.level / 2))
        se_opt = float(math.sqrt(g_opt @ V @ g_opt))
        se_sig = float(math.sqrt(g_sig @ V @ g_sig))
        return {
            "formula": "exp(-(x - optimum)^2 / (2 * sigma^2))",
            "optimum": float(optimum),
            "optimum_ci": [float(optimum - q * se_opt), float(optimum + q * se_opt)],
            "sigma": sigma,
            "sigma_ci": [max(0.0, sigma - q * se_sig), sigma + q * se_sig],
            "curvature": float(b2),
        }

    def coefficients(self):
        low, high = _ci(self.params, self.se, self.level)
        return [
            {
                "name": n,
                "estimate": float(b),
                "std_error": float(s),
                "ci_low": float(lo),
                "ci_high": float(hi),
            }
            for n, b, s, lo, hi in zip(self.names, self.params, self.se, low, high, strict=True)
        ]

    def describe(self):
        return {
            "family": self.family,
            "link": "log",
            "offset": "log(effort)",
            "dispersion_scale": self.scale,
            "coefficients": self.coefficients(),
            "encoding": self.design.describe(),
            "observations": self.n,
        }


class NegativeBinomial(GlmPoisson):
    family = "negative_binomial"

    def fit(self, frame):
        from statsmodels.discrete.discrete_model import NegativeBinomial as NB

        _check_training(frame)
        X, self.names = self.design.fit(frame).columns(frame)
        if np.linalg.matrix_rank(X) < X.shape[1]:
            raise ModelError("rank_deficient_design")
        with warnings.catch_warnings():
            warnings.simplefilter("ignore")
            try:
                res = NB(frame.y, X, offset=frame.offset, loglike_method="nb2").fit(
                    disp=0, maxiter=500
                )
            except (np.linalg.LinAlgError, ValueError) as error:
                raise ModelError("nb_fit_failed") from error
        if not res.mle_retvals.get("converged", False):
            raise ModelError("nb_not_converged")
        alpha = float(np.asarray(res.params)[-1])
        if not np.isfinite(alpha) or alpha < 0:
            raise ModelError("invalid_dispersion")
        # Coefficients and Wald intervals are computed conditional on the ML dispersion.
        # With alpha on its zero boundary the joint Hessian is near-singular and its
        # inversion fails on some BLAS builds; the conditional GLM stays well posed.
        import statsmodels.api as sm

        with warnings.catch_warnings():
            warnings.simplefilter("ignore")
            glm = sm.GLM(
                frame.y,
                X,
                family=sm.families.NegativeBinomial(alpha=max(alpha, 1e-8)),
                offset=frame.offset,
            ).fit()
        params, se = np.asarray(glm.params), np.asarray(glm.bse)
        if not (np.all(np.isfinite(params)) and np.all(np.isfinite(se))):
            raise ModelError("non_finite_estimate")
        self.params, self.se = params, se
        self.cov = np.asarray(glm.cov_params())
        self.alpha = alpha
        self.alpha_at_boundary = alpha < 1e-6
        self.scale = 1.0
        self.n = len(frame)
        return self

    def describe(self):
        d = super().describe()
        d["dispersion_alpha"] = self.alpha
        d["dispersion_alpha_at_boundary"] = self.alpha_at_boundary
        d.pop("dispersion_scale")
        return d


def _bspline_basis(x, lo, hi, n_basis):
    from scipy.interpolate import BSpline

    degree = 3
    inner = n_basis - degree + 1
    core = np.linspace(lo, hi, inner)
    step = core[1] - core[0]
    knots = np.concatenate(
        [lo - step * np.arange(degree, 0, -1), core, hi + step * np.arange(1, degree + 1)]
    )
    x = np.clip(np.asarray(x, dtype=float), core[0], core[-1])
    return BSpline.design_matrix(x, knots, degree).toarray()


GCV_GAMMA = 1.4


def gcv_score(fit, n, gamma=GCV_GAMMA):
    """GCV with the usual gamma = 1.4 inflation of effective degrees of freedom, which
    counteracts GCV's tendency to undersmooth small samples (Kim & Gu 2004; mgcv gamma)."""
    denominator = n - gamma * fit["edf"]
    if denominator <= 1:
        return None
    return n * fit["deviance"] / denominator**2


def pirls(X, y, offset, S, max_iter=200, tol=1e-9):
    """Penalised IRLS for a Poisson log-link model. Returns a dict of fit quantities."""
    n, p = X.shape
    beta = np.zeros(p)
    beta[0] = math.log(max(y.sum(), 1e-9) / np.exp(offset).sum())

    def deviance_of(b):
        mu = np.exp(np.clip(X @ b + offset, -50, 50))
        return poisson_deviance(y, mu) + float(b @ S @ b), mu

    dev, mu = deviance_of(beta)
    for _ in range(max_iter):
        eta = X @ beta
        z = eta + (y - mu) / mu
        XtW = X.T * mu
        A = XtW @ X + S
        try:
            candidate = np.linalg.solve(A, XtW @ z)
        except np.linalg.LinAlgError as error:
            raise ModelError("singular_penalised_system") from error
        new_dev, new_mu = deviance_of(candidate)
        halvings = 0
        while new_dev > dev + 1e-12 and halvings < 30:
            candidate = (candidate + beta) / 2
            new_dev, new_mu = deviance_of(candidate)
            halvings += 1
        converged = abs(dev - new_dev) <= tol * (abs(dev) + 1)
        beta, dev, mu = candidate, new_dev, new_mu
        if converged:
            break
    else:
        raise ModelError("pirls_not_converged")
    XtWX = (X.T * mu) @ X
    A_inv = np.linalg.inv(XtWX + S)
    edf = float(np.trace(A_inv @ XtWX))
    pearson = float(np.sum((y - mu) ** 2 / mu))
    return {
        "beta": beta,
        "mu": mu,
        "edf": edf,
        "A_inv": A_inv,
        "deviance": poisson_deviance(y, mu),
        "pearson": pearson,
    }


class Gam:
    """Penalised cubic regression spline of one numeric factor plus linear adjustments."""

    family = "gam"
    exportable = False
    LAMBDAS = np.logspace(-3, 4, 15)
    RE_LAMBDAS = None

    def __init__(self, terms, policy, smooth=None, random_effect=None, **_):
        self.smooth = smooth
        self.random_effect = random_effect if self.family == "gamm" else None
        self.linear = Design([t for t in terms if t.feature != smooth])
        self.level = policy["ci_level"]

    def _blocks(self, frame, fit):
        X, names = (self.linear.fit(frame) if fit else self.linear).columns(frame)
        blocks = [X]
        sizes = {"linear": X.shape[1]}
        if self.smooth is not None:
            x = frame.values[self.smooth].astype(float)
            if fit:
                unique = len(np.unique(x))
                if unique < 4:
                    raise ModelError("too_few_unique_values_for_smooth")
                self.lo, self.hi = float(x.min()), float(x.max())
                self.k = int(min(10, max(4, unique)))
                B = _bspline_basis(x, self.lo, self.hi, self.k)
                q, _ = np.linalg.qr(B.mean(axis=0).reshape(-1, 1), mode="complete")
                self.Z = q[:, 1:]
                D = np.diff(np.eye(self.k), 2, axis=0)
                self.S_smooth = self.Z.T @ D.T @ D @ self.Z
            B = _bspline_basis(x, self.lo, self.hi, self.k) @ self.Z
            blocks.append(B)
            sizes["smooth"] = B.shape[1]
        if self.random_effect is not None:
            g = frame.groups[self.random_effect]
            if fit:
                self.levels = sorted(set(g.tolist()))
                if len(self.levels) < 3:
                    raise ModelError("too_few_groups_for_random_effect")
            R = np.column_stack([(g == lv).astype(float) for lv in self.levels])
            blocks.append(R)
            sizes["random"] = R.shape[1]
        return np.column_stack(blocks), names, sizes

    def _penalty(self, sizes, lam_s, lam_r):
        p = sum(sizes.values())
        S = np.zeros((p, p))
        i = sizes["linear"]
        if "smooth" in sizes:
            S[i : i + sizes["smooth"], i : i + sizes["smooth"]] = lam_s * self.S_smooth
            i += sizes["smooth"]
        if "random" in sizes:
            S[i:, i:] = lam_r * np.eye(sizes["random"])
        return S

    def fit(self, frame):
        _check_training(frame)
        X, self.names, self.sizes = self._blocks(frame, fit=True)
        n = len(frame)
        lam_s_grid = self.LAMBDAS if "smooth" in self.sizes else [0.0]
        lam_r_grid = np.logspace(-2, 3, 11) if "random" in self.sizes else [0.0]
        best = None
        for lam_s in lam_s_grid:
            for lam_r in lam_r_grid:
                try:
                    fit = pirls(X, frame.y, frame.offset, self._penalty(self.sizes, lam_s, lam_r))
                except ModelError:
                    continue
                gcv = gcv_score(fit, n)
                if gcv is None:
                    continue
                if best is None or gcv < best[0] - 1e-12:
                    best = (gcv, lam_s, lam_r, fit)
        if best is None:
            raise ModelError("no_admissible_smoothing_parameter")
        self.gcv, self.lam_s, self.lam_r, fit = best
        self.beta, self.edf = fit["beta"], fit["edf"]
        self.scale = max(fit["pearson"] / max(n - self.edf, 1.0), 1.0)
        self.cov = fit["A_inv"] * self.scale
        self.n = n
        return self

    def predict(self, frame):
        # Unseen random-effect groups get a zero column, i.e. the population-level rate.
        X, _, _ = self._blocks(frame, fit=False)
        return np.exp(X @ self.beta + frame.offset)

    def extrapolated_rows(self, frame):
        if self.smooth is None:
            return 0
        x = frame.values[self.smooth].astype(float)
        return int(np.sum((x < self.lo) | (x > self.hi)))

    def curve(self, points=25):
        if self.smooth is None:
            return None
        from scipy.stats import norm

        grid = np.linspace(self.lo, self.hi, points)
        B = _bspline_basis(grid, self.lo, self.hi, self.k) @ self.Z
        i = self.sizes["linear"]
        coef = self.beta[i : i + self.sizes["smooth"]]
        V = self.cov[i : i + self.sizes["smooth"], i : i + self.sizes["smooth"]]
        f = B @ coef
        se = np.sqrt(np.einsum("ij,jk,ik->i", B, V, B))
        q = float(norm.ppf(0.5 + self.level / 2))
        return [
            {
                "x": float(x),
                "log_rate_effect": float(v),
                "ci_low": float(v - q * s),
                "ci_high": float(v + q * s),
            }
            for x, v, s in zip(grid, f, se, strict=True)
        ]

    def describe(self):
        return {
            "family": self.family,
            "link": "log",
            "offset": "log(effort)",
            "smooth": self.smooth,
            "basis": "cubic B-spline, second-order difference penalty, sum-to-zero constraint",
            "basis_dimension": getattr(self, "k", None),
            "smoothing_lambda": self.lam_s,
            "random_effect": self.random_effect,
            "random_effect_lambda": self.lam_r if self.random_effect else None,
            "effective_degrees_of_freedom": self.edf,
            "gcv": self.gcv,
            "dispersion_scale": self.scale,
            "domain": [self.lo, self.hi] if self.smooth else None,
            "curve": self.curve(),
            "observations": self.n,
        }


class Gamm(Gam):
    family = "gamm"


class CatBoostPoisson:
    family = "catboost"
    exportable = False
    PARAMS = {"iterations": 300, "depth": 3, "learning_rate": 0.05, "l2_leaf_reg": 3.0}

    def __init__(self, terms, policy, **_):
        self.features = [t.feature for t in terms]
        self.seed = policy["seed"]

    def _matrix(self, frame):
        import pandas as pd

        data = {}
        for f in self.features:
            v = frame.values[f]
            data[f] = v.astype(str) if FEATURES[f].kind == "categorical" else v.astype(float)
        return pd.DataFrame(data)

    def fit(self, frame):
        _check_training(frame)
        self.rate = float(frame.y.sum() / np.exp(frame.offset).sum())
        self.n = len(frame)
        if not self.features:
            self.model = None
            return self
        from catboost import CatBoostRegressor, Pool

        cats = [f for f in self.features if FEATURES[f].kind == "categorical"]
        self.model = CatBoostRegressor(
            loss_function="Poisson",
            random_seed=self.seed,
            thread_count=1,
            allow_writing_files=False,
            verbose=False,
            **self.PARAMS,
        )
        base = frame.offset + math.log(self.rate)
        from catboost import CatBoostError

        try:
            self.model.fit(Pool(self._matrix(frame), frame.y, baseline=base, cat_features=cats))
        except CatBoostError as error:
            raise ModelError("catboost_fit_failed") from error
        self.cats = cats
        return self

    def predict(self, frame):
        base = frame.offset + math.log(self.rate)
        if self.model is None:
            return np.exp(base)
        from catboost import Pool

        raw = self.model.predict(
            Pool(self._matrix(frame), cat_features=self.cats), prediction_type="RawFormulaVal"
        )
        return np.exp(np.asarray(raw) + base)

    def describe(self):
        importance = (
            dict(zip(self.features, map(float, self.model.get_feature_importance()), strict=True))
            if self.model is not None
            else {}
        )
        return {
            "family": self.family,
            "loss": "Poisson",
            "offset": "log(effort) baseline",
            "params": self.PARAMS,
            "seed": self.seed,
            "feature_importance": importance,
            "observations": self.n,
            "exportable": False,
        }


class SymbolicRegression:
    """Closed-form shape search with nested grouped cross-validation (no leakage)."""

    family = "symbolic"
    exportable = True
    TOLERANCE = 0.01

    def __init__(self, terms, policy, factor=None, **_):
        self.base_terms = [t for t in terms if t.feature != factor]
        self.factor = factor
        self.policy = policy

    def shapes(self, frame):
        f = FEATURES[self.factor]
        if f.kind == "categorical":
            return ["categorical"]
        out = ["linear"]
        if f.positive and np.all(frame.values[self.factor].astype(float) > 0):
            out.append("log")
        if f.kind == "cyclic":
            out.append("cyclic")
        if len(np.unique(frame.values[self.factor])) >= 4:
            out += ["gaussian", "hinge", "quadratic"]
        return out

    def _inner_folds(self, frame):
        groups = frame.groups["waterbody"]
        labels = sorted(set(groups.tolist()))
        if len(labels) >= 3:
            return [(np.flatnonzero(groups != g), np.flatnonzero(groups == g)) for g in labels]
        import hashlib

        bucket = np.array(
            [int(hashlib.sha256(i.encode()).hexdigest(), 16) % 5 for i in frame.observation_ids]
        )
        return [
            (np.flatnonzero(bucket != b), np.flatnonzero(bucket == b))
            for b in range(5)
            if np.any(bucket == b)
        ]

    def fit(self, frame):
        _check_training(frame)
        scores = {}
        for shape in self.shapes(frame):
            total = 0.0
            try:
                for train, test in self._inner_folds(frame):
                    model = GlmPoisson(self.base_terms + [Term(self.factor, shape)], self.policy)
                    model.fit(frame.subset(train))
                    total += poisson_deviance(frame.y[test], model.predict(frame.subset(test)))
            except ModelError:
                continue
            scores[shape] = total
        if not scores:
            raise ModelError("no_shape_fitted")
        best = min(scores.values())
        order = [s for s in SHAPE_COMPLEXITY + ("categorical",) if s in scores]
        self.shape = next(s for s in order if scores[s] <= best * (1 + self.TOLERANCE))
        self.inner_scores = scores
        self.model = GlmPoisson(self.base_terms + [Term(self.factor, self.shape)], self.policy)
        self.model.fit(frame)
        return self

    def predict(self, frame):
        return self.model.predict(frame)

    def expression(self):
        s = self.model.design.state[Term(self.factor, self.shape).label]
        x = self.factor
        forms = {
            "linear": f"b*({x} - {s.get('center')})",
            "log": f"b*(ln({x}) - {s.get('log_center')})",
            "quadratic": f"b1*z + b2*z^2, z = ({x} - {s.get('center')})/{s.get('scale')}",
            "hinge": f"b1*({x} - {s.get('center')}) + b2*max(0, {x} - {s.get('knot')})",
            "cyclic": f"b1*sin(2*pi*{x}/P) + b2*cos(2*pi*{x}/P)",
            "gaussian": f"-({x} - x_opt)^2 / (2*sigma^2)",
            "categorical": f"b[level of {x}] (reference {s.get('reference')})",
        }
        return f"log(rate multiplier) = {forms[self.shape]}"

    def describe(self):
        d = self.model.describe()
        if self.shape == "gaussian":
            d["gaussian"] = self.model.gaussian(self.factor)
        d.update(
            {
                "family": self.family,
                "selected_shape": self.shape,
                "expression": self.expression(),
                "inner_cv_deviance": self.inner_scores,
            }
        )
        return d

    @property
    def coefficients(self):
        return self.model.coefficients


def make(family, terms, policy, factor=None, random_effect="waterbody"):
    """Instantiate a family. ``factor`` names the studied term (smooth / symbolic target)."""
    if family == "glm_poisson":
        return GlmPoisson(terms, policy)
    if family == "negative_binomial":
        return NegativeBinomial(terms, policy)
    if family in ("gam", "gamm"):
        cls = Gam if family == "gam" else Gamm
        smooth = factor if factor and FEATURES[factor].kind != "categorical" else None
        return cls(terms, policy, smooth=smooth, random_effect=random_effect)
    if family == "catboost":
        return CatBoostPoisson(terms, policy)
    if family == "symbolic":
        if factor is None:
            return GlmPoisson(terms, policy)
        return SymbolicRegression(terms, policy, factor=factor)
    if family == "neural_additive":
        from .neural import make_neural

        return make_neural(terms, policy)
    raise ValueError(f"Unknown family: {family}")
