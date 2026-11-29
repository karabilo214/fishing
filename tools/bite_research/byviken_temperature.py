"""Explore spring pike temperature associations with team, year and effort controls."""

import argparse
import json
import math
from collections import defaultdict
from pathlib import Path

if __package__:
    from .byviken import audit
    from .pike_baseline import deviance
    from .pike_temperature import minimize
else:
    from byviken import audit
    from pike_baseline import deviance
    from pike_temperature import minimize


EFFORT = "protocol_person_effort_seconds"


def fit(rows, *, temperature=True, year_adjusted=False):
    if not rows:
        raise ValueError("Empty training data")
    for r in rows:
        for key in (EFFORT, "catch_count", "water_temperature_k", "team_source_code", "year"):
            v = r[key]
            if isinstance(v, bool) or not isinstance(v, (float, int)) or not math.isfinite(v):
                raise ValueError("Missing or invalid model input")
        if r[EFFORT] <= 0 or r["catch_count"] < 0 or not float(r["catch_count"]).is_integer():
            raise ValueError("Invalid effort or catch count")
        if not 271.15 <= r["water_temperature_k"] <= 313.15 or r["team_source_code"] not in (0, 1):
            raise ValueError("Invalid temperature or team")
    reference = sum(r["water_temperature_k"] for r in rows) / len(rows)
    x = [(r["water_temperature_k"] - reference) / 10 for r in rows]
    team = [r["team_source_code"] for r in rows]
    groups = defaultdict(list)
    for i, r in enumerate(rows):
        groups[str(r["year"]) if year_adjusted else "pooled"].append(i)
    if any(sum(rows[i]["catch_count"] for i in ids) == 0 for ids in groups.values()):
        raise ValueError("Zero-catch training stratum cannot identify finite intercept")
    # Identify variation after removing each fitted intercept, including year effects.
    centered_x, centered_team = [], []
    for ids in groups.values():
        mx, mt = sum(x[i] for i in ids) / len(ids), sum(team[i] for i in ids) / len(ids)
        centered_x.extend(x[i] - mx for i in ids)
        centered_team.extend(team[i] - mt for i in ids)
    xx = sum(v * v for v in centered_x)
    tt = sum(v * v for v in centered_team)
    xt = sum(a * b for a, b in zip(centered_x, centered_team, strict=True))
    if tt == 0 or (temperature and (xx == 0 or xx * tt - xt * xt <= 1e-12 * xx * tt)):
        raise ValueError("Temperature/team effects are not identifiable after controls")

    def profile(gamma, team_effect):
        exposures = [
            r[EFFORT] * math.exp(gamma * a + team_effect * b)
            for r, a, b in zip(rows, x, team, strict=True)
        ]
        rates = {
            key: sum(rows[i]["catch_count"] for i in ids) / sum(exposures[i] for i in ids)
            for key, ids in groups.items()
        }
        loss = sum(
            rates[key] * exposures[i] - rows[i]["catch_count"] * math.log(rates[key] * exposures[i])
            for key, ids in groups.items()
            for i in ids
        )
        return loss, rates

    def team_for(gamma):
        return minimize(lambda value: profile(gamma, value)[0])

    gamma = minimize(lambda g: profile(g, team_for(g))[0]) if temperature else 0.0
    team_effect = team_for(gamma)
    return {
        "temperature_per_10k": gamma,
        "team_log_rate_ratio": team_effect,
        "reference_temperature_k": reference,
        "stratum_rates": profile(gamma, team_effect)[1],
        "year_adjusted": year_adjusted,
        "training_years": sorted({r["year"] for r in rows}),
        "at_search_boundary": any(abs(abs(v) - 4) < 1e-6 for v in (gamma, team_effect)),
    }


def predict(model, row):
    key = str(row["year"]) if model["year_adjusted"] else "pooled"
    if key not in model["stratum_rates"]:
        raise ValueError("Cannot predict an unseen year with a fitted year intercept")
    return (
        row[EFFORT]
        * model["stratum_rates"][key]
        * math.exp(
            model["temperature_per_10k"]
            * (row["water_temperature_k"] - model["reference_temperature_k"])
            / 10
            + model["team_log_rate_ratio"] * row["team_source_code"]
        )
    )


def evaluate(rows):
    years = sorted({r["year"] for r in rows})
    if len(years) < 3:
        raise ValueError("At least three years required")
    folds = []
    adjusted = []
    for year in years:
        train, test = [r for r in rows if r["year"] != year], [r for r in rows if r["year"] == year]
        models = {"team": fit(train, temperature=False), "team_temperature": fit(train)}
        losses = {
            key: sum(deviance(r["catch_count"], predict(model, r)) for r in test)
            for key, model in models.items()
        }
        folds.append({"held_out_year": year, "models": models, "held_out_deviance": losses})
        adjusted.append({"excluded_year": year, "model": fit(train, year_adjusted=True)})
    gammas = [f["model"]["temperature_per_10k"] for f in adjusted]
    totals = {
        key: sum(f["held_out_deviance"][key] for f in folds) for key in ("team", "team_temperature")
    }
    return {
        "observations": len(rows),
        "full_year_adjusted_fit": fit(rows, year_adjusted=True),
        "full_transferable_fit": fit(rows),
        "held_out_deviance": totals,
        "temperature_improves_transfer": totals["team_temperature"] < totals["team"],
        "years_improved": sum(
            f["held_out_deviance"]["team_temperature"] < f["held_out_deviance"]["team"]
            for f in folds
        ),
        "year_adjusted_exclusion_range": [min(gammas), max(gammas)],
        "held_out_folds": folds,
        "year_adjusted_sensitivity": adjusted,
    }


def analyze(prepared):
    rows = prepared["records"]
    return {
        "format": "fishtactix.byviken-temperature/v1",
        **{k: prepared[k] for k in ("dataset_doi", "source_sha256", "license", "attribution")},
        "effort_field": EFFORT,
        "all_occasions": evaluate(rows),
        "without_first_extended_occasion": evaluate(
            [r for r in rows if not (r["year"] == 2017 and r["occasion"] == 1)]
        ),
        "eligible_for_index": False,
        "index_delta": None,
        "limitations": prepared["limitations"]
        + [
            "Exploratory Poisson occasion counts, not individual spatial capture probabilities.",
            "Held-out years use pooled training intercepts; year-fixed effects are sensitivity only.",
            "Fixed-effect intercepts for a held-out year cannot be estimated from its outcomes.",
            "Year adjustment cannot separate year from seal presence, or spawning stage from temperature.",
            "No causal temperature effect or year-round transferable rule is established.",
            "Coefficient search bounds [-4,4] are numerical, not biological constraints.",
            "Exclusion ranges are sensitivity, not confidence intervals.",
        ],
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    if args.archive.resolve() == args.output.resolve():
        raise ValueError("Output cannot overwrite source")
    result = analyze(audit(args.archive))
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, ensure_ascii=False, indent=2, allow_nan=False) + "\n")
    print(
        json.dumps(
            {
                key: {
                    k: v
                    for k, v in result[key].items()
                    if k not in ("held_out_folds", "year_adjusted_sensitivity")
                }
                for key in ("all_occasions", "without_first_extended_occasion")
            },
            indent=2,
        )
    )


if __name__ == "__main__":
    main()
