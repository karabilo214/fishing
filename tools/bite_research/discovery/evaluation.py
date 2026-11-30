"""Held-out comparison of every candidate against a baseline without the studied factor,
and the evidence gate that decides the candidate's status."""

from __future__ import annotations

import numpy as np

from . import models
from .features import FEATURES
from .models import ModelError, Term, poisson_deviance
from .splits import SCHEMES, folds_for

STATUSES = (
    "insufficient_data",
    "not_identifiable",
    "rejected",
    "experimental",
    "supported_single_source",
    "confirmed",
)


def applicable(family, factor, interaction):
    kind = FEATURES[factor].kind
    if interaction and family not in ("glm_poisson", "negative_binomial", "neural_additive"):
        return "interaction_requires_explicit_product_term"
    if family == "gam" and kind == "categorical":
        return "smooth_requires_numeric_factor"
    return None


def terms_for(adjustments, factor=None, interaction=None):
    base = [Term(a, models.default_shape(a)) for a in adjustments]
    if interaction:
        a, b = interaction
        base += [Term(a, "linear"), Term(b, "linear")]
        return base, base + [Term(a, "interaction", b)]
    if factor is None:
        return base, base
    return base, base + [Term(factor, models.default_shape(factor))]


def _fit_predict(family, terms, train, test, policy, factor):
    model = models.make(family, terms, policy, factor=factor).fit(train)
    return model, model.predict(test)


def compare_fold(family, base_terms, cand_terms, frame, train, test, policy, factor):
    tr, te = frame.subset(train), frame.subset(test)
    try:
        _, base_mu = _fit_predict(family, base_terms, tr, te, policy, None)
        cand, cand_mu = _fit_predict(family, cand_terms, tr, te, policy, factor)
        base_dev = poisson_deviance(te.y, base_mu)
        cand_dev = poisson_deviance(te.y, cand_mu)
    except ModelError as error:
        return {"status": "failed", "reason": str(error)}
    out = {
        "status": "ok",
        "baseline_deviance": base_dev,
        "candidate_deviance": cand_dev,
        "test_rows": len(test),
    }
    if hasattr(cand, "extrapolated_rows"):
        out["extrapolated_test_rows"] = cand.extrapolated_rows(te)
    if family == "symbolic" and hasattr(cand, "shape"):
        out["selected_shape"] = cand.shape
    return out


def bootstrap_lower(base, cand, policy, rng):
    base, cand = np.asarray(base), np.asarray(cand)
    n = len(base)
    idx = rng.integers(0, n, size=(policy["bootstrap_replicates"], n))
    b, c = base[idx].sum(axis=1), cand[idx].sum(axis=1)
    rel = (b - c) / np.where(b > 0, b, np.nan)
    return float(np.nanquantile(rel, (1 - policy["ci_level"]) / 2))


def primary_coefficient(model, factor):
    """The single coefficient carrying the studied term, or None for multi-column shapes."""
    if not hasattr(model, "coefficients"):
        return None
    coefs = [c for c in model.coefficients() if c["name"] != "intercept"]
    curvature = [c for c in coefs if c["name"] == f"{factor}~sq"]
    if curvature:
        return curvature[0]
    product = [c for c in coefs if "*" in c["name"]]
    if product:
        return product[0] if len(product) == 1 else None
    matches = [
        c
        for c in coefs
        if c["name"] in (factor, f"log({factor})") or c["name"].startswith(f"{factor}[")
    ]
    return matches[0] if len(matches) == 1 else None


def evaluate(frame, family, adjustments, policy, rng, factor=None, interaction=None):
    """Evaluate one candidate (factor or interaction) with one model family."""
    studied = factor or interaction[0]
    reason = applicable(family, studied, interaction)
    label = f"{interaction[0]}:{interaction[1]}" if interaction else factor
    result = {"candidate": label, "family": family, "adjustments": list(adjustments)}
    if reason:
        return {**result, "status": "not_applicable", "reason": reason}
    base_terms, cand_terms = terms_for(adjustments, factor, interaction)
    model_factor = None if interaction else factor
    n, nonzero = len(frame), int(np.sum(frame.y > 0))
    result.update(
        {
            "observations": n,
            "nonzero_observations": nonzero,
            "waterbodies": len(set(frame.groups["waterbody"].tolist())),
        }
    )
    schemes = {}
    for scheme in SCHEMES:
        folds, why = folds_for(frame, scheme, policy)
        if why:
            schemes[scheme] = {"status": "not_available", "reason": why}
            continue
        fold_results = []
        for label_, train, test in folds:
            r = compare_fold(
                family, base_terms, cand_terms, frame, train, test, policy, model_factor
            )
            fold_results.append({"held_out": label_, **r})
        ok = [f for f in fold_results if f["status"] == "ok"]
        summary = {
            "status": "evaluated" if len(ok) == len(fold_results) else "fold_failures",
            "folds": fold_results,
        }
        if ok:
            base = [f["baseline_deviance"] for f in ok]
            cand = [f["candidate_deviance"] for f in ok]
            total_b, total_c = sum(base), sum(cand)
            summary.update(
                {
                    "baseline_deviance": total_b,
                    "candidate_deviance": total_c,
                    "relative_improvement": (total_b - total_c) / total_b if total_b > 0 else None,
                    "fold_win_fraction": sum(c < b for b, c in zip(base, cand, strict=True))
                    / len(ok),
                    "bootstrap_lower_relative_improvement": bootstrap_lower(base, cand, policy, rng)
                    if len(ok) >= 3
                    else None,
                }
            )
        schemes[scheme] = summary
    result["validation"] = schemes
    # Full-data estimate and leave-one-waterbody-out sign stability.
    try:
        full = models.make(family, cand_terms, policy, factor=model_factor).fit(frame)
        result["fit"] = full.describe()
        coef = primary_coefficient(full, label.split(":")[-1] if interaction else studied)
    except ModelError as error:
        result["fit"] = {"status": "failed", "reason": str(error)}
        coef = None
    result["primary_coefficient"] = coef
    if coef is not None and result["waterbodies"] >= 3:
        signs = []
        for _, train, _ in folds_for(frame, "waterbody", {**policy, "min_groups_per_scheme": 3})[0]:
            try:
                m = models.make(family, cand_terms, policy, factor=model_factor)
                m.fit(frame.subset(train))
                c = primary_coefficient(m, label.split(":")[-1] if interaction else studied)
                signs.append(np.sign(c["estimate"]) if c is not None else 0.0)
            except ModelError:
                signs.append(0.0)
        reference = np.sign(coef["estimate"])
        result["sign_stability"] = (
            float(np.mean([s == reference for s in signs])) if signs else None
        )
    else:
        result["sign_stability"] = None
    result["status"], result["gate"] = gate(result, family, policy)
    return result


def gate(result, family, policy):
    """Single-dataset evidence gate. Cross-source confirmation happens in ``confirm``."""
    checks = {}
    checks["min_observations"] = result["observations"] >= policy["min_observations"]
    checks["min_nonzero_observations"] = (
        result["nonzero_observations"] >= policy["min_nonzero_observations"]
    )
    validation = result["validation"]
    required = policy["required_schemes"]
    checks["required_schemes_available"] = all(
        validation[s].get("status") != "not_available" for s in required
    )
    if not (
        checks["min_observations"]
        and checks["min_nonzero_observations"]
        and checks["required_schemes_available"]
    ):
        return "insufficient_data", checks
    if result["fit"].get("status") == "failed" or any(
        validation[s]["status"] != "evaluated" for s in required
    ):
        return "not_identifiable", checks
    if any(
        validation[s]["relative_improvement"] is None or validation[s]["relative_improvement"] <= 0
        for s in required
    ):
        checks["held_out_improvement"] = False
        return "rejected", checks
    available = {k: v for k, v in validation.items() if v.get("status") != "not_available"}
    checks["all_schemes_estimable"] = all(v["status"] == "evaluated" for v in available.values())
    scored = {k: v for k, v in available.items() if v.get("relative_improvement") is not None}
    checks["held_out_improvement"] = all(
        v["relative_improvement"] >= policy["min_relative_improvement"] for v in scored.values()
    )
    checks["fold_win_fraction"] = all(
        v["fold_win_fraction"] >= policy["min_fold_win_fraction"] for v in scored.values()
    )
    # Group bootstrap needs at least three held-out groups; it is required on the
    # mandatory schemes, where the policy already demands enough groups.
    lows = [validation[s].get("bootstrap_lower_relative_improvement") for s in required]
    checks["bootstrap_lower_bound"] = all(
        lo is not None and lo > policy["bootstrap_lower_bound_above"] for lo in lows
    )
    coef = result.get("primary_coefficient")
    exportable = family in policy["exportable_families"]
    if exportable:
        checks["confidence_interval_excludes_zero"] = (
            bool(coef and (coef["ci_low"] > 0 or coef["ci_high"] < 0))
            or not policy["ci_must_exclude_zero"]
        )
        stability = result.get("sign_stability")
        checks["sign_stability"] = (
            stability is not None and stability >= policy["min_sign_stability"]
        )
    gaussian = result["fit"].get("gaussian") if isinstance(result.get("fit"), dict) else None
    if gaussian is not None:
        domain = result["fit"]["encoding"][f"gaussian({result['candidate']})"]
        low, high = gaussian["optimum_ci"]
        checks["optimum_interval_inside_domain"] = domain["min"] <= low and high <= domain["max"]
    if all(checks.values()):
        return "supported_single_source", checks
    return "experimental", checks


def confirm(results_by_dataset, study_groups, policy):
    """Promote a candidate to ``confirmed`` only when it passes in independent study groups."""
    passing = {}
    for dataset, items in results_by_dataset.items():
        for r in items:
            if r["status"] == "supported_single_source":
                passing.setdefault((r["candidate"], r["family"]), set()).add(study_groups[dataset])
    confirmed = {
        key
        for key, groups in passing.items()
        if len(groups) >= policy["min_independent_study_groups_for_confirmed"]
    }
    for items in results_by_dataset.values():
        for r in items:
            if (r["candidate"], r.get("family")) in confirmed and r["status"] == (
                "supported_single_source"
            ):
                r["status"] = "confirmed"
    return confirmed


def _scheme_summary(folds, policy, rng, base_key, cand_key):
    ok = [
        f
        for f in folds
        if f["status"] == "ok" and f.get(base_key) is not None and f.get(cand_key) is not None
    ]
    summary = {"status": "evaluated" if len(ok) == len(folds) else "fold_failures"}
    if ok:
        base = [f[base_key] for f in ok]
        cand = [f[cand_key] for f in ok]
        total_b, total_c = sum(base), sum(cand)
        summary.update(
            {
                "baseline_deviance": total_b,
                "candidate_deviance": total_c,
                "relative_improvement": (total_b - total_c) / total_b if total_b > 0 else None,
                "fold_win_fraction": sum(c < b for b, c in zip(base, cand, strict=True)) / len(ok),
                "bootstrap_lower_relative_improvement": bootstrap_lower(base, cand, policy, rng)
                if len(ok) >= 3
                else None,
            }
        )
    return summary


def full_model_factory(engine, random_effects, policy):
    """Model constructor for the full species model: penalised splines or backprop network."""
    if engine == "neural_additive":
        from .neural import NeuralAdditive, NeuralComponent

        return lambda parts: NeuralAdditive(
            [NeuralComponent(c.name, c.features) for c in parts], policy, random_effects
        )
    from .additive import AdditiveModel

    return lambda parts: AdditiveModel(parts, random_effects, policy)


def evaluate_full(frame, components, random_effects, policy, rng, engine="additive"):
    """Full additive model; each component is judged by dropping it from the full model.

    The baseline for a component is the full model without that component (same rows, same
    random effects), which is the customer's requirement 11 applied to a multi-factor model.
    """
    build = full_model_factory(engine, random_effects, policy)

    def fit_predict(parts, train, test):
        model = build(parts).fit(frame.subset(train))
        te = frame.subset(test)
        return poisson_deviance(te.y, model.predict(te)), model.extrapolated_rows(te)

    names = [c.name for c in components]
    schemes = {}
    for scheme in SCHEMES:
        folds, why = folds_for(frame, scheme, policy)
        if why:
            schemes[scheme] = {"status": "not_available", "reason": why}
            continue
        fold_rows = []
        for label, train, test in folds:
            row = {"held_out": label, "test_rows": len(test), "status": "ok"}
            try:
                row["full"], row["extrapolated_test_rows"] = fit_predict(components, train, test)
                row["effort_only"], _ = fit_predict([], train, test)
            except ModelError as error:
                fold_rows.append({**row, "status": "failed", "reason": str(error)})
                continue
            for name in names:
                try:
                    row[f"without:{name}"], _ = fit_predict(
                        [c for c in components if c.name != name], train, test
                    )
                except ModelError:
                    row[f"without:{name}"] = None
            fold_rows.append(row)
        schemes[scheme] = {"folds": fold_rows}
    n, nonzero = len(frame), int(np.sum(frame.y > 0))
    common = {
        "observations": n,
        "nonzero_observations": nonzero,
        "waterbodies": len(set(frame.groups["waterbody"].tolist())),
    }
    try:
        full = build(components).fit(frame)
        description = full.describe()
    except ModelError as error:
        description = {"status": "failed", "reason": str(error)}

    def validation_for(base_key, cand_key, with_folds=False):
        out = {}
        for scheme, data in schemes.items():
            if data.get("status") == "not_available":
                out[scheme] = data
            else:
                out[scheme] = _scheme_summary(data["folds"], policy, rng, base_key, cand_key)
                if with_folds:
                    out[scheme]["folds"] = data["folds"]
        return out

    family = "neural_full" if engine == "neural_additive" else "gamm_full"
    model_result = {
        "candidate": "full_model",
        "family": family,
        **common,
        "validation": validation_for("effort_only", "full", with_folds=True),
        "fit": description,
        "primary_coefficient": None,
        "sign_stability": None,
    }
    model_result["status"], model_result["gate"] = gate(model_result, family, policy)
    component_results = []
    for c in components:
        r = {
            "candidate": c.name,
            "family": family,
            "group": c.group,
            "kind": c.kind,
            "features": list(c.features),
            **common,
            "validation": validation_for(f"without:{c.name}", "full"),
            "fit": description.get("components", {}).get(c.name, description)
            if "components" in description
            else description,
            "primary_coefficient": None,
            "sign_stability": None,
        }
        r["status"], r["gate"] = gate(r, family, policy)
        component_results.append(r)
    return {"model": model_result, "components": component_results}
