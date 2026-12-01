"""Training evidence is distinct from source facts; unreported taxa are weak contrasts."""

from collections import defaultdict

import numpy as np
from scipy.optimize import minimize_scalar

from ..ordinal_activity import ActivityTargets


def contrasts(rows):
    """Retain all observed rows; add no fabricated catch count or fishing duration."""
    species = sorted({r["species"] for r in rows})
    events = defaultdict(list)
    for row in rows:
        events[row["id"].rsplit(":", 1)[0]].append(row)
    result = []
    for event, members in events.items():
        observed = {r["species"] for r in members}
        for name in species:
            if name not in observed:
                row = {k: v for k, v in members[0].items() if k not in {"count", "effort"}}
                row.update(
                    id=event + ":weak:" + name,
                    species=name,
                    group=name.split("/", 1)[0],
                    signal_kind="unreported_species",
                    observed_quantity=None,
                )
                result.append(row)
    return result


def select_weak_strength(train, targets, validation, model_factory):
    """Choose a weaker contrast loss weight by observed inner-validation activity, never test."""
    targets = ActivityTargets(train)
    train = [r for r in train if targets.label(r) is not None]
    validation = [r for r in validation if targets.label(r) is not None]
    weak = contrasts(train)
    if not weak or not validation:
        return {"value": None, "status": "no_weak_contrasts_or_validation", "trials": []}
    y = np.array([targets.label(r) for r in train] + [np.nan] * len(weak))
    truth = np.array([targets.label(r) for r in validation])
    trials = []

    def objective(alpha):
        weights = np.array([1.0] * len(train) + [float(alpha)] * len(weak))
        model = model_factory().fit(train + weak, y, weights)
        loss = float(np.mean((model.predict(validation) - truth) ** 2))
        trials.append({"weight": float(alpha), "inner_level_mse": loss})
        return loss

    objective(0.0)
    fitted = minimize_scalar(
        objective, bounds=(0.0, 1.0), method="bounded", options={"maxiter": 6, "xatol": 0.03}
    )
    best = min(trials, key=lambda item: item["inner_level_mse"])
    return {
        "value": best["weight"],
        "status": "selected_on_inner_validation",
        "trials": trials,
        "optimizer_terminated": bool(fitted.success),
        "meaning": "Relative loss strength, not observed zero or model confidence.",
    }
