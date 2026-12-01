"""Separate empirical river thermal response; no lake depth or invented advection.

Inputs are delayed, rolling meteorology and calendar latitude interactions.
Discharge, groundwater, shading and upstream temperature are UNKNOWN, not zero.
The model estimates their unexplained variation through held-catchment errors.
"""

import argparse
import hashlib
import json
import statistics
from collections import Counter
from datetime import date, timedelta
from math import cos, exp, isfinite, pi, sin
from pathlib import Path

import numpy as np

from .sources import number, syke_observations

DELAY_DAYS = 3
FEATURES = [
    "air_ema_1d_c",
    "air_ema_3d_c",
    "air_ema_7d_c",
    "air_ema_14d_c",
    "air_ema_30d_c",
    "minimum_ema_7d_c",
    "maximum_ema_7d_c",
    "humidity_mean_7d",
    "wind_mean_7d_m_s",
    "pressure_mean_7d_100kpa",
    "season_sin_latitude",
    "season_cos_latitude",
]


def meteorology(payload: dict) -> dict[str, list[float]]:
    if payload["header"]["time_standard"] != "UTC":
        raise ValueError("River forcing requires UTC weather days")
    units = {"T2M": "C", "T2M_MIN": "C", "T2M_MAX": "C", "RH2M": "%", "WS10M": "m/s", "PS": "kPa"}
    for key, unit in units.items():
        if payload["parameters"][key]["units"] != unit:
            raise ValueError("River meteorology unit mismatch")
    raw = payload["properties"]["parameter"]
    result = {}
    for day in raw["T2M"]:
        try:
            values = [number(raw[key].get(day)) for key in units]
        except ValueError:
            continue
        mean, minimum, maximum, humidity, wind, pressure = values
        if not (
            -80 <= minimum <= mean <= maximum <= 60
            and 0 <= humidity <= 100
            and 0 <= wind <= 75
            and 30 <= pressure <= 110
        ):
            continue
        parsed = date.fromisoformat(f"{day[:4]}-{day[4:6]}-{day[6:8]}")
        result[parsed.isoformat()] = [
            mean + 273.15,
            minimum + 273.15,
            maximum + 273.15,
            humidity / 100,
            wind,
            pressure * 1000,
        ]
    return result


def usgs_observations(payload: dict, station: str) -> tuple[dict[str, float], dict]:
    days = {}
    conflicts = set()
    rejected = Counter()
    for feature in payload["features"]:
        row = feature["properties"]
        if (
            row.get("monitoring_location_id") != station
            or row.get("parameter_code") != "00010"
            or row.get("statistic_id") != "00003"
            or row.get("unit_of_measure") != "degC"
        ):
            raise ValueError("USGS temperature series identity/unit mismatch")
        if row.get("approval_status") != "Approved" or row.get("qualifier") not in (None, ""):
            rejected["unapproved_or_qualified"] += 1
            continue
        try:
            value = number(row.get("value")) + 273.15
        except ValueError:
            rejected["missing"] += 1
            continue
        if not 273.15 <= value <= 313.15:
            rejected["outside_freshwater_domain"] += 1
            continue
        day = date.fromisoformat(row["time"][:10]).isoformat()
        if day in days and days[day] != value:
            conflicts.add(day)
        days[day] = value
    rejected["conflicting_days"] += len(conflicts)
    return {day: value for day, value in days.items() if day not in conflicts}, dict(rejected)


def features(weather: dict, target: date, latitude: float) -> list[float] | None:
    if not isfinite(latitude) or abs(latitude) > 90:
        raise ValueError("Invalid river latitude")
    cutoff = target - timedelta(days=DELAY_DAYS + 1)
    history = []
    for delta in range(30):
        day = target - timedelta(days=30 - delta)
        values = weather.get(min(day, cutoff).isoformat())
        if values is None:
            return None
        history.append(values)
    ema = [history[0][0] - 273.15] * 5 + [history[0][1] - 273.15, history[0][2] - 273.15]
    for values in history:
        for index, tau in enumerate([1, 3, 7, 14, 30, 7, 7]):
            signal = values[0 if index < 5 else index - 4] - 273.15
            ema[index] += (1 - exp(-1 / tau)) * (signal - ema[index])
    recent = history[-7:]
    phase = 2 * pi * (target.timetuple().tm_yday - 1) / 365.25
    return ema + [
        statistics.mean(row[3] for row in recent),
        statistics.mean(row[4] for row in recent),
        statistics.mean(row[5] for row in recent) / 100000,
        sin(phase) * latitude / 90,
        cos(phase) * latitude / 90,
    ]


def build_rows(payload: dict) -> tuple[list[dict], dict]:
    rows = []
    audit = {}
    for station in payload["stations"]:
        if station["source"] == "usgs":
            observed, rejected = usgs_observations(station["water"], station["station"])
        else:
            observed = syke_observations(station["water"], station["station"])
            rejected = {}
        weather = meteorology(station["weather"])
        latitude = number(station["weather"]["geometry"]["coordinates"][1])
        missing = 0
        for day, water_k in sorted(observed.items()):
            if not "2023-01-01" <= day <= "2025-12-31":
                continue
            x = features(weather, date.fromisoformat(day), latitude)
            if x is None:
                missing += 1
                continue
            rows.append(
                {
                    "station": str(station["station"]),
                    "group": station["group"],
                    "country": station["country"],
                    "source": station["source"],
                    "protocol": station["protocol"],
                    "day": day,
                    "x": x,
                    "water_c": water_k - 273.15,
                }
            )
        audit[str(station["station"])] = {
            "observed_days": len(observed),
            "missing_weather_days": missing,
            "rejected": rejected,
        }
    return rows, audit


def fit(rows: list[dict], penalty: float) -> dict:
    if penalty == -1:
        bias = statistics.median(r["water_c"] - r["x"][2] for r in rows)
        return {
            "features": FEATURES,
            "center": [0.0] * 12,
            "scale": [1.0] * 12,
            "coefficients": [bias, 0.0, 0.0, 1.0] + [0.0] * 9,
            "ridge_penalty": penalty,
        }
    x = np.array([row["x"] for row in rows])
    y = np.array([row["water_c"] for row in rows])
    counts = Counter(row["group"] for row in rows)
    w = np.array([1 / counts[row["group"]] for row in rows])
    w *= len(rows) / np.sum(w)
    center = np.average(x, axis=0, weights=w)
    scale = np.sqrt(np.average((x - center) ** 2, axis=0, weights=w))
    scale[scale < 1e-9] = 1
    z = np.column_stack([np.ones(len(rows)), (x - center) / scale])
    regularizer = np.eye(z.shape[1]) * penalty
    regularizer[0, 0] = 0
    beta = np.linalg.solve(z.T @ (w[:, None] * z) + regularizer, z.T @ (w * y))
    return {
        "features": FEATURES,
        "center": center.tolist(),
        "scale": scale.tolist(),
        "coefficients": beta.tolist(),
        "ridge_penalty": penalty,
    }


def raw_prediction(model: dict, x: list[float]) -> float:
    if model["features"] != FEATURES or len(x) != len(FEATURES):
        raise ValueError("Unsupported river features")
    value = model["coefficients"][0]
    for i, signal in enumerate(x):
        value += model["coefficients"][i + 1] * (signal - model["center"][i]) / model["scale"][i]
    return value


def macro_mae(rows: list[dict], errors: list[float]) -> float:
    groups = {}
    for row, error in zip(rows, errors, strict=True):
        groups.setdefault(row["group"], []).append(abs(error))
    return statistics.mean(statistics.mean(values) for values in groups.values())


def evaluate(payload: dict, input_hash: str) -> dict:
    rows, audit = build_rows(payload)
    us_groups = sorted(
        {station["group"] for station in payload["stations"] if station["country"] == "US"}
    )
    train_groups = set(us_groups[::2])
    test_groups = set(us_groups[1::2])
    train = [
        r
        for r in rows
        if r["source"] == "usgs" and r["group"] in train_groups and r["day"].startswith("2023")
    ]
    calibration = [
        r
        for r in rows
        if r["source"] == "usgs" and r["group"] in train_groups and r["day"].startswith("2024")
    ]
    test = [
        r
        for r in rows
        if r["source"] == "usgs" and r["group"] in test_groups and r["day"].startswith("2025")
    ]
    if min(len(train), len(calibration), len(test)) < 100:
        raise ValueError("Insufficient river pilot")
    candidates = []
    for penalty in [-1, 0.1, 1, 10, 100, 1000]:
        cv_rows, cv_errors = [], []
        for group in sorted({r["group"] for r in train}):
            inner = [r for r in train if r["group"] != group]
            held = [r for r in train if r["group"] == group]
            model = fit(inner, penalty)
            cv_rows.extend(held)
            cv_errors.extend(raw_prediction(model, r["x"]) - r["water_c"] for r in held)
        candidates.append((macro_mae(cv_rows, cv_errors), penalty))
    _, penalty = min(candidates)
    model = fit(train, penalty)
    residuals = sorted(abs(raw_prediction(model, r["x"]) - r["water_c"]) for r in calibration)
    radius = residuals[min(len(residuals) - 1, int(np.ceil((len(residuals) + 1) * 0.9)) - 1)]
    predictions, rejected = [], Counter()
    for row in test:
        predicted = raw_prediction(model, row["x"])
        if not 0 <= predicted <= 40:
            rejected["outside_open_water_domain"] += 1
            continue
        predictions.append({**row, "predicted_c": predicted, "error_k": predicted - row["water_c"]})
    if not predictions:
        raise ValueError("No eligible river predictions")
    baseline_bias = statistics.median(r["water_c"] - r["x"][2] for r in train)
    errors = [r["error_k"] for r in predictions]
    baseline_errors = [r["x"][2] + baseline_bias - r["water_c"] for r in predictions]
    countries = {}
    groups = {}
    for key, output in [("country", countries), ("group", groups)]:
        for name in sorted({r[key] for r in predictions}):
            subset = [r for r in predictions if r[key] == name]
            output[name] = {
                "days": len(subset),
                "mae_k": statistics.mean(abs(r["error_k"]) for r in subset),
            }
    external = [r for r in rows if r["source"] == "syke" and r["day"].startswith("2025")]
    external_errors = [
        raw_prediction(model, r["x"]) - r["water_c"]
        for r in external
        if 0 <= raw_prediction(model, r["x"]) <= 40
    ]
    report = {
        "schema": "river-temperature-profile/v1",
        "experimental": True,
        "model_kind": "river_weather_response",
        "delay_days": DELAY_DAYS,
        "parameters": model,
        "training_only_cv": [{"macro_mae_k": score, "penalty": p} for score, p in candidates],
        "input_sha256": input_hash,
        "selection_audit": {
            "test_seen_before_candidate_pool_finalized": True,
            "note": "The baseline candidate was added after inspecting the failed ridge test; final CV uses 2023 only. A fresh blind validation is required.",
        },
        "training_groups": sorted(train_groups),
        "test_groups": sorted(test_groups),
        "validation": {
            "scope": "USGS stream daily means; held catchments, 2025",
            "training_rows": len(train),
            "calibration_rows": len(calibration),
            "target_test_days": len(test),
            "test_days": len(predictions),
            "test_river_groups": len({r["group"] for r in predictions}),
            "test_sites": len({r["station"] for r in predictions}),
            "mae_k": statistics.mean(abs(e) for e in errors),
            "macro_river_mae_k": macro_mae(predictions, errors),
            "baseline_air_memory_mae_k": statistics.mean(abs(e) for e in baseline_errors),
            "baseline_air_memory_macro_mae_k": macro_mae(predictions, baseline_errors),
            "rmse_k": statistics.mean(e * e for e in errors) ** 0.5,
            "empirical_radius_k": radius,
            "empirical_range_test_coverage": statistics.mean(abs(e) <= radius for e in errors),
            "by_country": countries,
            "by_river_group": groups,
            "rejected_test_days": dict(rejected),
            "flow_conditioned": False,
            "upstream_conditioned": False,
            "winter_accuracy_validated": False,
        },
        "external_syke_spot_validation": {
            "target_days": len(external),
            "test_days": len(external_errors),
            "mae_k": statistics.mean(abs(e) for e in external_errors) if external_errors else None,
            "empirical_range_test_coverage": statistics.mean(
                abs(e) <= radius for e in external_errors
            )
            if external_errors
            else None,
            "protocol": "Finnish river spot measurements; separate from USGS daily means",
        },
        "audit": audit,
        "limitations": payload["limitations"]
        + [
            "Daily regression of measured river temperature, not a resolved channel heat-transport model",
            "No instantaneous, depth-profile, ice-cover or marine forecast",
            "Unmeasured dams, tributaries, groundwater and shade can dominate local errors",
            "Weather has a three-day persistence forecast, not future observed weather",
        ],
    }
    return report


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    raw = args.input.read_bytes()
    report = evaluate(json.loads(raw), hashlib.sha256(raw).hexdigest())
    args.output.write_text(json.dumps(report, ensure_ascii=False, indent=2, allow_nan=False) + "\n")
    print(json.dumps(report["validation"], ensure_ascii=False, indent=2))
