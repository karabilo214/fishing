"""One-factor Poisson screening with effort, cluster holdouts and within-cluster checks."""

import math
from collections import defaultdict

if __package__:
    from .pike_temperature import minimize
else:
    from pike_temperature import minimize


def fit(rows, within=False, enabled=True):
    if not rows:
        raise ValueError("Empty training data")
    for row in rows:
        for key in ("value", "effort_seconds", "catch_count"):
            v = row[key]
            if isinstance(v, bool) or not isinstance(v, (float, int)) or not math.isfinite(v):
                raise ValueError("Missing or invalid factor observation")
        if (
            row["effort_seconds"] <= 0
            or row["catch_count"] < 0
            or not float(row["catch_count"]).is_integer()
        ):
            raise ValueError("Invalid effort or catch count")
        if not row["cluster"]:
            raise ValueError("Cluster identity required")
    groups = defaultdict(list)
    for i, row in enumerate(rows):
        groups[row["cluster"] if within else "pooled"].append(i)
    reference = sum(r["value"] for r in rows) / len(rows)
    x = [r["value"] - reference for r in rows]
    informative = 0
    for ids in groups.values():
        if sum(rows[i]["catch_count"] for i in ids) > 0 and max(x[i] for i in ids) > min(
            x[i] for i in ids
        ):
            informative += 1
    if sum(r["catch_count"] for r in rows) == 0:
        return {"status": "no_training_catches"}
    if enabled and not informative:
        return {"status": "not_identifiable", "informative_clusters": 0}

    def profile(beta):
        exposure = [r["effort_seconds"] * math.exp(beta * v) for r, v in zip(rows, x, strict=True)]
        rates = {
            key: sum(rows[i]["catch_count"] for i in ids) / sum(exposure[i] for i in ids)
            for key, ids in groups.items()
        }
        loss = 0.0
        for key, ids in groups.items():
            for i in ids:
                expected = rates[key] * exposure[i]
                loss += expected
                if rows[i]["catch_count"]:
                    loss -= rows[i]["catch_count"] * math.log(expected)
        return loss, rates

    beta = minimize(lambda b: profile(b)[0]) if enabled else 0.0
    return {
        "status": "fitted",
        "coefficient": beta,
        "reference_value": reference,
        "rates": profile(beta)[1],
        "within_cluster": within,
        "informative_clusters": informative,
        "zero_catch_clusters": sum(
            sum(rows[i]["catch_count"] for i in ids) == 0 for ids in groups.values()
        ),
        "training_clusters": sorted({r["cluster"] for r in rows}),
        "at_search_boundary": abs(abs(beta) - 4) < 1e-6,
    }


def predict(model, row):
    if model["status"] != "fitted":
        raise ValueError("Model is not fitted")
    key = row["cluster"] if model["within_cluster"] else "pooled"
    if key not in model["rates"]:
        raise ValueError("Unknown fixed-effect cluster")
    return (
        row["effort_seconds"]
        * model["rates"][key]
        * math.exp(model["coefficient"] * (row["value"] - model["reference_value"]))
    )


def screen(rows):
    clusters = sorted({r["cluster"] for r in rows})
    if len(clusters) < 3:
        raise ValueError("At least three clusters required")
    folds = []
    sensitivities = []
    for cluster in clusters:
        train = [r for r in rows if r["cluster"] != cluster]
        test = [r for r in rows if r["cluster"] == cluster]
        models = {"effort_only": fit(train, enabled=False), "factor": fit(train)}
        losses = {}
        for key, model in models.items():
            if model["status"] != "fitted":
                losses[key] = None
                continue
            loss = 0.0
            for row in test:
                expected = predict(model, row)
                y = row["catch_count"]
                loss += 2 * (expected if y == 0 else y * math.log(y / expected) - y + expected)
            losses[key] = loss
        folds.append({"held_out_cluster": cluster, "models": models, "held_out_deviance": losses})
        sensitivities.append({"excluded_cluster": cluster, "model": fit(train, within=True)})
    totals = {
        key: sum(f["held_out_deviance"][key] for f in folds)
        if all(f["held_out_deviance"][key] is not None for f in folds)
        else None
        for key in ("effort_only", "factor")
    }
    coefficients = [
        f["model"]["coefficient"] for f in sensitivities if f["model"]["status"] == "fitted"
    ]
    return {
        "within_cluster_fit": fit(rows, within=True),
        "pooled_fit": fit(rows),
        "held_out_deviance": totals,
        "held_out_folds": folds,
        "within_cluster_sensitivity": sensitivities,
        "within_cluster_exclusion_range": [min(coefficients), max(coefficients)]
        if coefficients
        else None,
        "all_holdouts_estimable": all(v is not None for v in totals.values()),
        "eligible_for_index": False,
    }
