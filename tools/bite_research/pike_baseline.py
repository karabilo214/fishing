"""Exploratory density/effort baseline, evaluated on entirely held-out lakes."""

import argparse
import json
import math
from pathlib import Path

if __package__:
    from .pike_survey import prepare
else:
    from pike_survey import prepare


BOUNDS = (-4.0, 4.0)


def validate(rows, effort):
    if not rows:
        raise ValueError("No observations")
    for row in rows:
        for key in (effort, "pike_density_per_m2", "catch_count"):
            value = row[key]
            if isinstance(value, bool) or not isinstance(value, (int, float)):
                raise ValueError("Non-numeric observation")
            if not math.isfinite(value) or value < 0:
                raise ValueError("Invalid observation")
        if row[effort] == 0 or row["pike_density_per_m2"] == 0:
            raise ValueError("Effort and density must be positive")
        if not float(row["catch_count"]).is_integer():
            raise ValueError("Catch count must be an integer")
        if not row["lake"]:
            raise ValueError("Lake identity required")


def fit(rows, effort, density=True):
    validate(rows, effort)
    catches = sum(r["catch_count"] for r in rows)
    if catches == 0:
        raise ValueError("No catches in training set; finite rate cannot be fitted")
    reference = math.exp(sum(math.log(r["pike_density_per_m2"]) for r in rows) / len(rows))
    x = [math.log(r["pike_density_per_m2"] / reference) for r in rows]
    if density and max(x) == min(x):
        raise ValueError("No density variation in training data")

    def profile(beta):
        exposures = [r[effort] * math.exp(beta * value) for r, value in zip(rows, x, strict=True)]
        rate = catches / sum(exposures)
        loss = sum(
            rate * exposure - r["catch_count"] * math.log(rate * exposure)
            for r, exposure in zip(rows, exposures, strict=True)
        )
        return loss, rate

    left, right = BOUNDS
    if density:
        # Convex profile likelihood; bounded deterministic numerical search.
        for _ in range(100):
            a, b = left + (right - left) / 3, right - (right - left) / 3
            if profile(a)[0] < profile(b)[0]:
                right = b
            else:
                left = a
        beta = (left + right) / 2
    else:
        beta = 0.0
    return {
        "density_exponent": beta,
        "rate_per_effort_unit": profile(beta)[1],
        "reference_density_per_m2": reference,
        "training_density_range_per_m2": [
            min(r["pike_density_per_m2"] for r in rows),
            max(r["pike_density_per_m2"] for r in rows),
        ],
        "at_search_boundary": density and min(abs(beta - b) for b in BOUNDS) < 1e-6,
    }


def predict(model, row, effort):
    return (
        row[effort]
        * model["rate_per_effort_unit"]
        * (row["pike_density_per_m2"] / model["reference_density_per_m2"])
        ** model["density_exponent"]
    )


def deviance(observed, expected):
    return 2 * (
        expected
        if observed == 0
        else observed * math.log(observed / expected) - observed + expected
    )


def evaluate(rows, effort):
    validate(rows, effort)
    lakes = sorted({r["lake"] for r in rows})
    if len(lakes) < 3:
        raise ValueError("At least three lakes required for held-out evaluation")
    folds = []
    for lake in lakes:
        train = [r for r in rows if r["lake"] != lake]
        test = [r for r in rows if r["lake"] == lake]
        models = {"effort_only": fit(train, effort, False), "density": fit(train, effort)}
        losses = {
            key: sum(deviance(r["catch_count"], predict(model, r, effort)) for r in test)
            for key, model in models.items()
        }
        folds.append(
            {
                "held_out_lake": lake,
                "training_lakes": sorted({r["lake"] for r in train}),
                "test_rows": len(test),
                "models": models,
                "held_out_deviance": losses,
            }
        )
    totals = {
        key: sum(f["held_out_deviance"][key] for f in folds) for key in ("effort_only", "density")
    }
    betas = [f["models"]["density"]["density_exponent"] for f in folds]
    return {
        "effort_field": effort,
        "full_fit": fit(rows, effort),
        "folds": folds,
        "held_out_deviance": totals,
        "density_improves_held_out_loss": totals["density"] < totals["effort_only"],
        "leave_one_lake_out_exponent_range": [min(betas), max(betas)],
        "lakes_improved": sum(
            f["held_out_deviance"]["density"] < f["held_out_deviance"]["effort_only"] for f in folds
        ),
    }


def analyze(prepared):
    rows = prepared["records"]
    return {
        "format": "fishtactix.pike-baseline/v1",
        "dataset_doi": prepared["dataset_doi"],
        "source_sha256": prepared["source_sha256"],
        "license": prepared["license"],
        "attribution": prepared["attribution"],
        "observations": len(rows),
        "lakes": len({r["lake"] for r in rows}),
        "models": [evaluate(rows, effort) for effort in ("effort_seconds", "cast_count")],
        "model_equation": "expected_catch = effort * rate * (density / reference_density)^beta",
        "numerical_exponent_bounds": list(BOUNDS),
        "eligible_for_index": False,
        "index_delta": None,
        "limitations": prepared["limitations"]
        + [
            "Exploratory Poisson mean model; no causal claim or probability calibration.",
            "Lake-held-out splits do not eliminate shared-angler or site-selection effects.",
            "Known density is a study input, not inferred from the same catches by this model.",
            "Time and cast offsets are alternative models, never summed as effort.",
            "Leave-one-lake-out range is sensitivity, not a confidence interval.",
            "Small Finnish lake subset cannot establish universal species or population weights.",
            "No 0-100 mapping, weather weights or fishing-pressure penalties are fitted.",
        ],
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
            [
                {
                    k: m[k]
                    for k in (
                        "effort_field",
                        "full_fit",
                        "held_out_deviance",
                        "leave_one_lake_out_exponent_range",
                        "lakes_improved",
                    )
                }
                for m in result["models"]
            ],
            indent=2,
        )
    )


if __name__ == "__main__":
    main()
