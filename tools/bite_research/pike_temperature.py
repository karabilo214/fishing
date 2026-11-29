"""Test incremental temperature information beyond density on held-out pike lakes."""

import argparse
import json
import math
from pathlib import Path

if __package__:
    from .pike_baseline import BOUNDS, deviance, fit, predict, validate
    from .pike_survey import prepare
else:
    from pike_baseline import BOUNDS, deviance, fit, predict, validate
    from pike_survey import prepare


def minimize(function):
    left, right = BOUNDS
    for _ in range(55):
        a, b = left + (right - left) / 3, right - (right - left) / 3
        if function(a) < function(b):
            right = b
        else:
            left = a
    return (left + right) / 2


def fit_temperature(rows, effort):
    base = fit(rows, effort)
    temperatures = [r["water_temperature_k"] for r in rows]
    if any(
        isinstance(t, bool)
        or not isinstance(t, (int, float))
        or not math.isfinite(t)
        or not 271.15 <= t <= 313.15
        for t in temperatures
    ):
        raise ValueError("Missing or invalid water temperature")
    if min(temperatures) == max(temperatures):
        raise ValueError("No temperature variation")
    reference = sum(temperatures) / len(temperatures)
    x = [math.log(r["pike_density_per_m2"] / base["reference_density_per_m2"]) for r in rows]
    t = [(value - reference) / 10 for value in temperatures]
    # Exact collinearity cannot identify two independent contributions.
    xx, tt, xt = (
        sum(v * v for v in x),
        sum(v * v for v in t),
        sum(a * b for a, b in zip(x, t, strict=True)),
    )
    if xx * tt - xt * xt <= 1e-12 * xx * tt:
        raise ValueError("Density and temperature are collinear")
    catches = sum(r["catch_count"] for r in rows)

    def profile(beta, gamma):
        exposures = [
            r[effort] * math.exp(beta * a + gamma * b) for r, a, b in zip(rows, x, t, strict=True)
        ]
        rate = catches / sum(exposures)
        return sum(
            rate * e - r["catch_count"] * math.log(rate * e)
            for r, e in zip(rows, exposures, strict=True)
        ), rate

    def beta_for(gamma):
        return minimize(lambda beta: profile(beta, gamma)[0])

    gamma = minimize(lambda value: profile(beta_for(value), value)[0])
    beta = beta_for(gamma)
    return {
        **base,
        "density_exponent": beta,
        "temperature_per_10k": gamma,
        "reference_temperature_k": reference,
        "training_temperature_range_k": [min(temperatures), max(temperatures)],
        "rate_per_effort_unit": profile(beta, gamma)[1],
        "at_search_boundary": any(min(abs(v - b) for b in BOUNDS) < 1e-6 for v in (beta, gamma)),
    }


def temperature_prediction(model, row, effort):
    return predict(model, row, effort) * math.exp(
        model["temperature_per_10k"]
        * (row["water_temperature_k"] - model["reference_temperature_k"])
        / 10
    )


def evaluate(rows, effort):
    validate(rows, effort)
    lakes = sorted({r["lake"] for r in rows})
    if len(lakes) < 3:
        raise ValueError("At least three lakes required")
    folds = []
    for lake in lakes:
        train, test = [r for r in rows if r["lake"] != lake], [r for r in rows if r["lake"] == lake]
        base, extended = fit(train, effort), fit_temperature(train, effort)
        losses = {
            "density": sum(deviance(r["catch_count"], predict(base, r, effort)) for r in test),
            "density_temperature": sum(
                deviance(r["catch_count"], temperature_prediction(extended, r, effort))
                for r in test
            ),
        }
        folds.append(
            {
                "held_out_lake": lake,
                "training_lakes": sorted({r["lake"] for r in train}),
                "models": {"density": base, "density_temperature": extended},
                "held_out_deviance": losses,
            }
        )
    totals = {
        key: sum(f["held_out_deviance"][key] for f in folds)
        for key in ("density", "density_temperature")
    }
    gammas = [f["models"]["density_temperature"]["temperature_per_10k"] for f in folds]
    return {
        "effort_field": effort,
        "full_fit": fit_temperature(rows, effort),
        "folds": folds,
        "held_out_deviance": totals,
        "temperature_improves_held_out_loss": totals["density_temperature"] < totals["density"],
        "temperature_sensitivity_range": [min(gammas), max(gammas)],
        "lakes_improved": sum(
            f["held_out_deviance"]["density_temperature"] < f["held_out_deviance"]["density"]
            for f in folds
        ),
    }


def analyze(prepared):
    return {
        "format": "fishtactix.pike-temperature/v1",
        **{
            k: prepared[k]
            for k in ("dataset_doi", "source_sha256", "license", "attribution", "limitations")
        },
        "models": [
            evaluate(prepared["records"], effort) for effort in ("effort_seconds", "cast_count")
        ],
        "numerical_bounds": list(BOUNDS),
        "equation": "expected_catch = effort * rate * (density/reference_density)^beta * exp(gamma*(temperature_k-reference_temperature_k)/10)",
        "eligible_for_index": False,
        "index_delta": None,
        "interpretation": "Exploratory incremental test, not causal or externally validated. Sensitivity ranges are not confidence intervals. No universal zero temperature effect may be inferred.",
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("workbook", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    if args.workbook.resolve() == args.output.resolve():
        raise ValueError("Output cannot overwrite source")
    result = analyze(prepare(args.workbook))
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, ensure_ascii=False, indent=2, allow_nan=False) + "\n")
    print(
        json.dumps(
            [{k: v for k, v in m.items() if k != "folds"} for m in result["models"]], indent=2
        )
    )


if __name__ == "__main__":
    main()
