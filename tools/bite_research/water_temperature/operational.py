"""Rolling cold-start and delayed-forcing mode used by the application candidate.

Only weather available before the target day is used. Missing recent weather is
an explicitly named persistence forecast of the heat flux inputs, not data from
the future. Validation must use exactly this mode before exporting its errors.

The default seven-day delay preserves the application contract. A zero-day
delay is a research counterfactual using retrospective history; it does not
assert that those values had been published before the target date.
"""

import argparse
import hashlib
import json
import statistics
from datetime import date, timedelta
from math import ceil, exp
from pathlib import Path

from .model import Parameters, advance
from .sources import power_forcings, syke_observations

HISTORY_DAYS = 30
DELAY_DAYS = 7


def predict(
    weather: dict, target: date, parameters: Parameters, *, delay_days: int = DELAY_DAYS
) -> dict:
    if (
        isinstance(delay_days, bool)
        or not isinstance(delay_days, int)
        or not 0 <= delay_days < HISTORY_DAYS
    ):
        raise ValueError("Invalid historical forcing delay")
    start = target - timedelta(days=HISTORY_DAYS)
    last_available = target - timedelta(days=delay_days + 1)
    state = 283.15
    air_state = 283.15
    for delta in range(HISTORY_DAYS):
        day = start + timedelta(days=delta)
        source_day = min(day, last_available).isoformat()
        forcing = weather.get(source_day)
        if forcing is None:
            return {"temperature_k": None, "reason": "missing_forcing", "day": source_day}
        result = advance(state, forcing, parameters)
        if result.temperature_k is None:
            return {"temperature_k": None, "reason": result.reason, "day": day.isoformat()}
        state = result.temperature_k
        air_state += (1 - exp(-1 / 4)) * (forcing.air_temperature_k - air_state)
    return {
        "temperature_k": state,
        "air_state_k": air_state,
        "reason": None,
        "weather_last_date": last_available.isoformat(),
        "forcing_forecast": f"persistence_{delay_days}_days"
        if delay_days
        else "historical_forcing_only",
        "initial_temperature_k": 283.15,
        "initial_date": start.isoformat(),
    }


def rows(lakes: list[dict], year: int, parameters: Parameters) -> tuple[list[dict], dict]:
    result = []
    failures = {}
    for lake in lakes:
        weather = power_forcings(lake["weather"], estimate_radiation=True)
        water = syke_observations(lake["water"], lake["station"])
        for day, observed in sorted(water.items()):
            if not f"{year}-06-15" <= day <= f"{year}-09-30":
                continue
            prediction = predict(weather, date.fromisoformat(day), parameters)
            if prediction["temperature_k"] is None:
                reason = prediction["reason"]
                failures[reason] = failures.get(reason, 0) + 1
                continue
            result.append(
                {
                    "day": day,
                    "lake": lake["lake"],
                    "observed_k": observed,
                    "raw_model_k": prediction["temperature_k"],
                    "air_state_k": prediction["air_state_k"],
                }
            )
    return result, failures


def validate(lakes: list[dict], parameters: Parameters) -> dict:
    ordered = sorted(lakes, key=lambda lake: (lake["lat"], lake["lake"]))
    train, train_failures = rows(ordered[::2], 2023, parameters)
    calibration, calibration_failures = rows(ordered[::2], 2024, parameters)
    test, test_failures = rows(ordered[1::2], 2025, parameters)
    if min(len(train), len(calibration), len(test)) < 100:
        raise ValueError("Insufficient rolling operational validation")

    def blended(row, alpha):
        return alpha * row["raw_model_k"] + (1 - alpha) * row["air_state_k"]

    candidates = []
    for alpha in [i / 20 for i in range(21)]:
        bias = statistics.median(row["observed_k"] - blended(row, alpha) for row in train)
        mae = statistics.mean(abs(blended(row, alpha) + bias - row["observed_k"]) for row in train)
        candidates.append((mae, alpha, bias))
    _, alpha, bias = min(candidates)
    errors = sorted(abs(blended(row, alpha) + bias - row["observed_k"]) for row in calibration)
    radius = errors[min(len(errors) - 1, ceil((len(errors) + 1) * 0.9) - 1)]
    test_errors = [blended(row, alpha) + bias - row["observed_k"] for row in test]
    baseline_bias = statistics.median(row["observed_k"] - row["air_state_k"] for row in train)
    baseline_mae = statistics.mean(
        abs(row["air_state_k"] + baseline_bias - row["observed_k"]) for row in test
    )
    return {
        "mode": "rolling-30d-cold-start-7d-fao56/v2",
        "radiation_method": "fao56_from_daily_weather",
        "training_rows": len(train),
        "calibration_rows": len(calibration),
        "test_rows": len(test),
        "test_lakes": len({row["lake"] for row in test}),
        "failures": {
            "train": train_failures,
            "calibration": calibration_failures,
            "test": test_failures,
        },
        "bias_correction_k": bias,
        "energy_branch_weight": alpha,
        "air_memory_days": 4,
        "empirical_radius_k": radius,
        "mae_k": statistics.mean(abs(error) for error in test_errors),
        "baseline_air_memory_bias_k": baseline_bias,
        "baseline_air_memory_mae_k": baseline_mae,
        "rmse_k": statistics.mean(error**2 for error in test_errors) ** 0.5,
        "observed_interval_coverage": statistics.mean(
            abs(error) <= radius for error in test_errors
        ),
        "validation_scope": "Finnish lake surface, June 15 to September 30",
        "small_pond_accuracy_validated": False,
        "winter_accuracy_validated": False,
        "forecast_weather_inputs_are_assumed_persistent": True,
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", type=Path, required=True)
    parser.add_argument("--validation", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    raw = args.input.read_bytes()
    pilot = json.loads(raw)
    report = json.loads(args.validation.read_bytes())
    if report["input_sha256"] != hashlib.sha256(raw).hexdigest():
        raise ValueError("Pilot and validation do not match")
    result = validate(pilot["stations"], Parameters(**report["parameters"]))
    result["input_sha256"] = report["input_sha256"]
    result["parameters"] = report["parameters"]
    args.output.write_text(json.dumps(result, ensure_ascii=False, indent=2, allow_nan=False) + "\n")
    print(json.dumps(result, ensure_ascii=False, indent=2))
