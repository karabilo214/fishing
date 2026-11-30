"""Machine-readable packages of confirmed functions for the Laravel prediction engine.

Only ``confirmed`` candidates from exportable families with an engine-supported shape enter
``functions``. Everything else is listed under ``experimental`` with its status and failed
checks; the engine never evaluates those entries.
"""

from __future__ import annotations

import math
import re

from .features import FEATURES

PACKAGE_FORMAT = "fishtactix.discovery-package/v1"
FORMULAS = {
    "linear": "exp(coefficient * (x - reference))",
    "log": "exp(coefficient * (ln(x) - reference))",
    # Gaussian optimum K(x) = exp(-(x - x_opt)^2 / (2 sigma^2)):
    # coefficient = -1 / (2 sigma^2), reference = x_opt.
    "gaussian": "exp(coefficient * (x - reference)^2)",
}
_SEMVER = re.compile(r"^\d+\.\d+\.\d+$")


def _slug(text):
    return re.sub(r"[^a-z0-9]+", "-", text.lower()).strip("-")


def entry_id(species, item):
    adjusted = "+".join(species["adjustments"])
    condition = f"|{adjusted}" if adjusted else ""
    return (
        f"{_slug(species['scientific_name'])}:{item['candidate']}{condition}:"
        f"{item.get('family', 'all')}"
    )


def _function(species, dataset, item, frame_meta, result, policy):
    fit = item["fit"]
    shape = fit.get("selected_shape", "linear")
    coef = item["primary_coefficient"]
    factor = item["candidate"]
    encoding = fit["encoding"]
    state = next(v for k, v in encoding.items() if k == f"{shape}({factor})")
    gaussian = fit.get("gaussian") if shape == "gaussian" else None
    reference = {"log": state.get("log_center"), "gaussian": (gaussian or {}).get("optimum")}.get(
        shape, state["center"]
    )
    return {
        "id": entry_id(species, item),
        "status": "confirmed",
        "scientific_name": species["scientific_name"],
        "factor": {
            "name": factor,
            "unit": FEATURES[factor].unit,
            "group": FEATURES[factor].family,
        },
        "model_family": item["family"],
        "shape": shape,
        "link": "log",
        "effect": "rate_multiplier",
        "formula": FORMULAS[shape],
        "coefficient": coef["estimate"],
        "confidence_interval": [coef["ci_low"], coef["ci_high"]],
        "ci_level": policy["ci_level"],
        "reference": reference,
        "typical": frame_meta["typical"][factor],
        "conditional_on": species["adjustments"],
        "parameters": gaussian,
        "applicability": {
            "factor_range": [state["min"], state["max"]],
            **frame_meta["domain"],
        },
        "validation": {
            k: {
                m: v.get(m)
                for m in (
                    "relative_improvement",
                    "fold_win_fraction",
                    "bootstrap_lower_relative_improvement",
                )
            }
            for k, v in item["validation"].items()
            if v.get("status") == "evaluated"
        },
        "evidence": {
            "datasets": [dataset],
            "citation": result["datasets"][dataset]["citation"],
            "licence": result["datasets"][dataset]["licence"],
        },
    }


def build(result, policy, version):
    if not _SEMVER.match(version):
        raise ValueError("Package version must be semantic (MAJOR.MINOR.PATCH)")
    functions, experimental = [], []
    for species in result["species"]:
        for dataset, items in species["datasets"].items():
            for item in items:
                if item.get("status") in (None, "not_applicable"):
                    continue
                reason = None
                if item["status"] == "confirmed":
                    shape = item["fit"].get("selected_shape", "linear")
                    if item["family"] not in policy["exportable_families"]:
                        reason = "family_not_exportable"
                    elif shape not in policy["engine_supported_shapes"]:
                        reason = "shape_not_supported_by_engine"
                    elif item["primary_coefficient"] is None:
                        reason = "no_single_coefficient"
                    elif result["datasets"][dataset]["licence"] is None:
                        reason = "licence_unresolved"
                    else:
                        frame_meta = species["frames"][item["frame"]]
                        functions.append(
                            _function(species, dataset, item, frame_meta, result, policy)
                        )
                        continue
                experimental.append(
                    {
                        "id": entry_id(species, item),
                        "dataset": dataset,
                        "status": item["status"]
                        if item["status"] != "confirmed"
                        else "experimental",
                        "export_blocker": reason,
                        "failed_checks": sorted(
                            k for k, v in item.get("gate", {}).items() if not v
                        ),
                    }
                )
    return {
        "format": PACKAGE_FORMAT,
        "package_version": version,
        "source_run": {
            "run_id": result["run_id"],
            "experiment_id": result["experiment_id"],
            "result_sha256": result["result_sha256"],
            "policy_version": result["policy_version"],
            **result["inputs"],
        },
        "index_mapping": None,
        "note": "Functions are rate multipliers relative to the reference value. The activity "
        "index scale (ADR-0013) applies to mu / mu_typical of the full model, not to a single "
        "function.",
        "functions": sorted(functions, key=lambda f: f["id"]),
        "experimental": sorted(experimental, key=lambda e: (e["id"], e["dataset"])),
    }


def evaluate_function(function, facts):
    """Reference evaluation of one exported function; mirrors the Laravel engine exactly.

    Returns a rate multiplier relative to the reference value only inside the validated
    domain. Unknown facts and out-of-domain values produce no number.
    """
    domain = function["applicability"]
    factor = function["factor"]["name"]
    missing = [f for f in ("country", "method", "month", factor) if facts.get(f) is None]
    outside = []
    if facts.get("country") is not None and facts["country"] not in domain["countries"]:
        outside.append("country")
    if facts.get("method") is not None and facts["method"] not in domain["methods"]:
        outside.append("method")
    if facts.get("month") is not None and facts["month"] not in domain["months"]:
        outside.append("month")
    value = facts.get(factor)
    low, high = domain["factor_range"]
    if value is not None and not low <= value <= high:
        outside.append(factor)
    empty = {"rate_multiplier": None, "rate_multiplier_interval": None, "index": None}
    if missing:
        return {
            "status": "missing_facts",
            **empty,
            "missing_fields": missing,
            "out_of_domain_fields": outside,
        }
    if outside:
        return {
            "status": "out_of_domain",
            **empty,
            "missing_fields": [],
            "out_of_domain_fields": outside,
        }
    z = (math.log(value) if function["shape"] == "log" else value) - function["reference"]
    if function["shape"] == "gaussian":
        z = z * z
    lo, hi = function["confidence_interval"]
    bounds = sorted([math.exp(lo * z), math.exp(hi * z)])
    return {
        "status": "applicable",
        "rate_multiplier": math.exp(function["coefficient"] * z),
        "rate_multiplier_interval": bounds,
        "index": None,
        "missing_fields": [],
        "out_of_domain_fields": [],
    }


ACTIVITY_INDEX_MIN = 10.0
ACTIVITY_INDEX_MAX = 85.0


def activity_index(ratio):
    """Bite activity index (ADR-0013): 100 * r / (1 + r), r = mu / mu_typical, shown in [10, 85].

    Typical conditions give 50. The index describes activity, not a catch probability.
    Mirrors ``ActivityIndexScale`` on the backend.
    """
    if isinstance(ratio, bool) or not math.isfinite(ratio) or ratio <= 0:
        raise ValueError("Positive finite rate ratio required")
    return max(ACTIVITY_INDEX_MIN, min(ACTIVITY_INDEX_MAX, 100.0 * ratio / (1.0 + ratio)))


def _log_multiplier(function, value, coefficient):
    z = (math.log(value) if function["shape"] == "log" else value) - function["reference"]
    if function["shape"] == "gaussian":
        z = z * z
    return coefficient * z


def typical_value(function, month):
    typical = function["typical"]
    return typical["by_month"].get(str(month), typical["value"])


def activity_assessment(functions, scientific_name, facts):
    """Bite activity index for one species from confirmed functions (ADR-0013).

    r = mu / mu_typ is the product over applicable functions of the multiplier at the facts
    divided by the multiplier at the typical value for the month. Unknown or out-of-domain
    factors contribute no deviation and lower completeness; with no applicable function the
    index is not computed. The interval adds per-function coefficient bounds (conservative).
    Mirrors ``BiteIndexCalculator`` on the backend.
    """
    own = sorted(
        (f for f in functions if f["scientific_name"] == scientific_name), key=lambda f: f["id"]
    )
    if not own:
        return {
            "status": "no_model",
            "index": None,
            "index_interval": None,
            "rate_ratio": None,
            "completeness": None,
            "contributions": [],
        }
    log_r, low, high, contributions = 0.0, 0.0, 0.0, []
    for f in own:
        result = evaluate_function(f, facts)
        entry = {
            "function_id": f["id"],
            "status": result["status"],
            "rate_ratio": None,
            "missing_fields": result["missing_fields"],
            "out_of_domain_fields": result["out_of_domain_fields"],
        }
        if result["status"] == "applicable":
            x = facts[f["factor"]["name"]]
            typical = typical_value(f, facts["month"])
            delta = _log_multiplier(f, x, 1.0) - _log_multiplier(f, typical, 1.0)
            log_r += f["coefficient"] * delta
            bounds = sorted(c * delta for c in f["confidence_interval"])
            low += bounds[0]
            high += bounds[1]
            entry["rate_ratio"] = math.exp(f["coefficient"] * delta)
        contributions.append(entry)
    applicable = sum(c["status"] == "applicable" for c in contributions)
    completeness = applicable / len(own)
    if not applicable:
        return {
            "status": "insufficient_data",
            "index": None,
            "index_interval": None,
            "rate_ratio": None,
            "completeness": completeness,
            "contributions": contributions,
        }
    return {
        "status": "computed",
        "index": activity_index(math.exp(log_r)),
        "index_interval": [activity_index(math.exp(low)), activity_index(math.exp(high))],
        "rate_ratio": math.exp(log_r),
        "completeness": completeness,
        "contributions": contributions,
    }
