"""Forward open-water hindcasts, tuned without held-out lake observations.

No later water observation is assimilated into a trajectory. NASA daily forcing
is a historical reconstruction, so this is NOT a real-time forecast backtest.
"""

import argparse
import hashlib
import json
import statistics
from dataclasses import asdict
from datetime import date, timedelta
from itertools import product
from math import ceil, cos, pi, sin
from pathlib import Path

import numpy as np

from .model import VERSION, Parameters, advance
from .sources import power_forcings, syke_observations


def trajectory(
    lake: dict,
    year: int,
    parameters: Parameters,
    tau: float = 7.0,
    *,
    cold_start: bool = False,
) -> list[dict]:
    water = syke_observations(lake["water"], lake["station"])
    weather = power_forcings(lake["weather"])
    # Only the initial water observation is allowed as input. This is an anchored
    # hindcast: it does not validate cold starts for unmonitored ponds.
    start = next(
        (
            d
            for d in sorted(water)
            if f"{year}-05-15" <= d <= f"{year}-06-15" and water[d] >= 283.15
        ),
        None,
    )
    if cold_start:
        start = f"{year}-06-01"
    if start is None:
        return []
    day = date.fromisoformat(start)
    temperature = 283.15 if cold_start else water[start]
    persistence = temperature
    lagged_air = temperature
    rows = []
    while day < date(year, 9, 30):
        forcing = weather.get(day.isoformat())
        if forcing is None:
            break  # never silently bridge gaps or restart from a later target
        step = advance(temperature, forcing, parameters)
        if step.temperature_k is None:
            break
        temperature = step.temperature_k
        lagged_air += (1 - np.exp(-1 / tau)) * (forcing.air_temperature_k - lagged_air)
        day += timedelta(days=1)
        observed = water.get(day.isoformat())
        if observed is not None and (not cold_start or day >= date(year, 6, 15)):
            rows.append(
                {
                    "lake": lake["lake"],
                    "station": lake["station"],
                    "day": day.isoformat(),
                    "lead_days": (day - date.fromisoformat(start)).days,
                    "observed_k": observed,
                    "model_k": temperature,
                    "persistence_k": persistence,
                    "air_lag_k": float(lagged_air),
                    "air_k": forcing.air_temperature_k,
                    "latitude": lake["lat"],
                }
            )
    return rows


def macro_mae(rows: list[dict], field: str) -> float:
    groups = {}
    for row in rows:
        groups.setdefault(row["lake"], []).append(abs(row[field] - row["observed_k"]))
    return statistics.mean(statistics.mean(errors) for errors in groups.values())


def seasonal_features(row: dict) -> list[float]:
    phase = 2 * pi * date.fromisoformat(row["day"]).timetuple().tm_yday / 365.25
    return [1, sin(phase), cos(phase), row["latitude"] - 62]


def evaluate(payload: dict) -> dict:
    lakes = sorted(payload["stations"], key=lambda row: (row["lat"], row["lake"]))
    if len({lake["lake"] for lake in lakes}) != len(lakes):
        raise ValueError("Lake identity overlaps")
    train_lakes = lakes[::2]
    heldout_lakes = lakes[1::2]
    candidates = []
    for depth, coefficient in product([0.5, 1, 2, 4, 8], [0.0008, 0.0013, 0.002]):
        parameters = Parameters(depth, coefficient)
        rows = [row for lake in train_lakes for row in trajectory(lake, 2023, parameters)]
        if len(rows) < 100 or len({row["lake"] for row in rows}) < 2:
            continue
        candidates.append((macro_mae(rows, "model_k"), parameters, rows))
    if not candidates:
        raise ValueError("Insufficient independent training lakes")
    _, parameters, train = min(candidates, key=lambda candidate: candidate[0])
    # A source/model bias correction learned exclusively on training observations.
    offset = statistics.median(row["observed_k"] - row["model_k"] for row in train)
    lag_candidates = []
    for tau in [1, 2, 4, 7, 14, 28]:
        rows = [row for lake in train_lakes for row in trajectory(lake, 2023, parameters, tau)]
        air_offset = statistics.median(row["observed_k"] - row["air_lag_k"] for row in rows)
        for row in rows:
            row["air_lag_corrected_k"] = row["air_lag_k"] + air_offset
        lag_candidates.append((macro_mae(rows, "air_lag_corrected_k"), tau, air_offset))
    _, tau, air_offset = min(lag_candidates)
    seasonal_weights = np.linalg.lstsq(
        np.array([seasonal_features(row) for row in train]),
        np.array([row["observed_k"] for row in train]),
        rcond=None,
    )[0]
    calibration = [
        row
        for lake in train_lakes
        for row in trajectory(lake, 2024, parameters, tau)
        if row["day"] <= "2024-07-15"
    ]
    if len(calibration) < 30:
        raise ValueError("Insufficient interval calibration observations")
    errors = sorted(abs(row["model_k"] + offset - row["observed_k"]) for row in calibration)
    # Split-conformal order statistic. Repeated lake days are dependent: this
    # gives an empirical radius, NOT a claim of 90% coverage on new waterbodies.
    radius = errors[min(len(errors) - 1, ceil((len(errors) + 1) * 0.9) - 1)]
    test = [row for lake in heldout_lakes for row in trajectory(lake, 2025, parameters, tau)]
    if len(test) < 100 or len({row["lake"] for row in test}) < 2:
        raise ValueError("Insufficient held-out observations")
    for row in test:
        row["raw_model_k"] = row["model_k"]
        row["model_k"] += offset
        row["air_lag_corrected_k"] = row["air_lag_k"] + air_offset
        row["seasonal_k"] = float(np.dot(seasonal_features(row), seasonal_weights))
    metrics = {}
    for field in [
        "model_k",
        "persistence_k",
        "air_lag_k",
        "air_lag_corrected_k",
        "air_k",
        "seasonal_k",
    ]:
        errors = [row[field] - row["observed_k"] for row in test]
        metrics[field] = {
            "mae_k": statistics.mean(abs(error) for error in errors),
            "lake_macro_mae_k": macro_mae(test, field),
            "bias_k": statistics.mean(errors),
            "rmse_k": statistics.mean(error**2 for error in errors) ** 0.5,
        }
    cold_test = [
        row
        for lake in heldout_lakes
        for row in trajectory(lake, 2025, parameters, tau, cold_start=True)
    ]
    for row in cold_test:
        row["model_k"] += offset
    target_days = sum(
        sum(
            "2025-06-15" <= day <= "2025-09-30"
            for day in syke_observations(lake["water"], lake["station"])
        )
        for lake in heldout_lakes
    )
    return {
        "schema": "water-temperature-validation/v1",
        "model_version": VERSION,
        "parameters": asdict(parameters),
        "training_bias_correction_k": offset,
        "baseline_air_lag_days": tau,
        "baseline_air_bias_correction_k": air_offset,
        "training_lakes": [lake["lake"] for lake in train_lakes],
        "heldout_lakes": [lake["lake"] for lake in heldout_lakes],
        "training_rows": len(train),
        "calibration_rows": len(calibration),
        "test_rows": len(test),
        "test_lakes_with_predictions": len({row["lake"] for row in test}),
        "cold_start": {
            "initial_temperature_k": 283.15,
            "initial_date": "2025-06-01",
            "scoring_starts": "2025-06-15",
            "initial_water_observation_used": False,
            "target_days_with_water_observations": target_days,
            "predicted_days": len(cold_test),
            "test_lakes_with_predictions": len({row["lake"] for row in cold_test}),
            "mae_k": statistics.mean(abs(row["model_k"] - row["observed_k"]) for row in cold_test)
            if cold_test
            else None,
            "lake_macro_mae_k": macro_mae(cold_test, "model_k") if cold_test else None,
            "open_water_initialization_is_assumed": True,
        },
        "metrics": metrics,
        "interval": {
            "kind": "empirical_absolute_residual_radius",
            "nominal_fraction": 0.9,
            "radius_k": radius,
            "observed_test_coverage": statistics.mean(
                abs(row["model_k"] - row["observed_k"]) <= radius for row in test
            ),
            "calibrated_for_unmonitored_ponds": False,
        },
        "production_ready": False,
        "limitations": payload["limitations"]
        + [
            "Main hindcast anchored by one water observation; separate cold-start sensitivity test",
            "Daily observation time unknown; previous UTC day forcing is an approximation",
            "No automatic recovery after missing forcing or freezing",
            "Effective depth fitted globally; not a measurement of a particular lake",
            "No index-accuracy validation; no production activation",
        ],
        "predictions": test,
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    raw = args.input.read_bytes()
    report = evaluate(json.loads(raw))
    report["input_sha256"] = hashlib.sha256(raw).hexdigest()
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(report, ensure_ascii=False, indent=2, allow_nan=False) + "\n")
    print(
        json.dumps(
            {k: v for k, v in report.items() if k != "predictions"}, ensure_ascii=False, indent=2
        )
    )
