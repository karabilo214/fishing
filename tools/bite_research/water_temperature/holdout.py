"""Evaluate a frozen lake profile on a later season, without fitting anything.

The protocol and profile hashes are persisted before downloading new outcomes.
Source responses remain in the ignored research-data directory.
"""

import argparse
import hashlib
import json
import statistics
from pathlib import Path

from .collect import fetch
from .model import Parameters
from .operational import rows
from .sources import POWER, SYKE


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def protocol(seed: Path, profile: Path, year: int) -> dict:
    model = json.loads(profile.read_bytes())
    pilot = json.loads(seed.read_bytes())
    if model["schema"] != "surface-temperature-profile/v1":
        raise ValueError("Unsupported frozen profile")
    if (
        model["validation"]["mode"] != "rolling-30d-cold-start-7d-fao56/v2"
        or model["validation"]["air_memory_days"] != 4
    ):
        raise ValueError("Unsupported operational mode")
    if digest(seed) != model["sources_sha256"]["pilot"]:
        raise ValueError("Seed does not match frozen profile")
    if year <= 2025 or year > 9998:
        raise ValueError("Holdout must follow the 2023-2025 development seasons")
    stations = sorted(pilot["stations"], key=lambda lake: (lake["lat"], lake["lake"]))
    if not stations or len({lake["lake"] for lake in stations}) != len(stations):
        raise ValueError("Duplicate holdout lakes")
    return {
        "schema": "surface-temperature-holdout-protocol/v1",
        "year": year,
        "profile_sha256": digest(profile),
        "seed_sha256": digest(seed),
        "profile": model,
        "stations": [
            {
                **{key: lake[key] for key in ("station", "lake", "name", "lat", "lon")},
                "development_role": "training" if index % 2 == 0 else "test",
            }
            for index, lake in enumerate(stations)
        ],
        "scope": "Temporal holdout on existing Finnish lakes, June 15 to September 30",
        "limitations": [
            "Not a new geography or pond validation",
            "Historical weather with assumed seven-day persistence, not archived forecasts",
            "SYKE reporting dates; observation time, depth and uncertainty unknown",
            "Sequential observations are dependent; no independent-day confidence claim",
        ],
    }


def collect(output: Path, plan: dict) -> dict:
    output.mkdir(parents=True, exist_ok=True)
    protocol_path = output / "protocol.json"
    encoded = json.dumps(plan, ensure_ascii=False, indent=2, allow_nan=False) + "\n"
    if protocol_path.exists() and protocol_path.read_text() != encoded:
        raise ValueError("Existing holdout protocol differs; use a new output directory")
    protocol_path.write_text(encoded)
    cache = output / "sources"
    cache.mkdir(exist_ok=True)
    stations = []
    year = plan["year"]
    for index, station in enumerate(plan["stations"]):
        print(f"{index + 1}/{len(plan['stations'])}: SYKE {station['station']}", flush=True)
        water = fetch(
            cache,
            SYKE + "LampoPintavesi",
            {
                "$filter": f"Paikka_Id eq {station['station']} and Aika ge datetime'{year}-06-15T00:00:00' "
                f"and Aika lt datetime'{year}-10-01T00:00:00'",
                "$orderby": "Aika asc",
                "$top": "1000",
            },
        )
        if water.get("odata.nextLink"):
            raise ValueError("Holdout observation response was truncated")
        weather = fetch(
            cache,
            POWER,
            {
                "parameters": "T2M,T2M_MIN,T2M_MAX,RH2M,WS10M,PS",
                "community": "RE",
                "latitude": round(station["lat"], 4),
                "longitude": round(station["lon"], 4),
                "start": f"{year}0516",
                "end": f"{year}0922",
                "format": "JSON",
                "time-standard": "UTC",
            },
        )
        stations.append({**station, "water": water, "weather": weather})
    pilot = {
        "schema": "water-temperature-holdout/v1",
        "stations": stations,
        "protocol_sha256": digest(protocol_path),
    }
    (output / "pilot.json").write_text(json.dumps(pilot, ensure_ascii=False, indent=2) + "\n")
    return pilot


def evaluate(pilot: dict, plan: dict) -> dict:
    if [
        {key: lake[key] for key in station}
        for lake, station in zip(pilot["stations"], plan["stations"], strict=True)
    ] != plan["stations"]:
        raise ValueError("Holdout station selection differs from protocol")
    profile = plan["profile"]
    results, failures = rows(pilot["stations"], plan["year"], Parameters(**profile["parameters"]))
    return score_frozen_rows(results, failures, plan)


def score_frozen_rows(results: list[dict], failures: dict, plan: dict) -> dict:
    """Score already predicted rows without fitting or assuming an observation source."""
    profile = plan["profile"]
    validation = profile["validation"]
    alpha = validation["energy_branch_weight"]
    bias = profile["bias_correction_k"]
    radius = validation["empirical_radius_k"]
    failures = dict(failures)
    # Match the application's rejection of a corrected value outside open water.
    accepted = []
    for row in results:
        corrected = alpha * row["raw_model_k"] + (1 - alpha) * row["air_state_k"] + bias
        if 273.15 <= corrected <= 313.15:
            accepted.append(row)
        else:
            reason = "outside_open_water_domain"
            failures[reason] = failures.get(reason, 0) + 1
    results = accepted

    def metrics(selected):
        if not selected:
            return {
                "rows": 0,
                "mae_k": None,
                "rmse_k": None,
                "observed_interval_coverage": None,
                "baseline_mae_k": None,
            }
        errors = [
            alpha * row["raw_model_k"] + (1 - alpha) * row["air_state_k"] + bias - row["observed_k"]
            for row in selected
        ]
        return {
            "rows": len(selected),
            "mae_k": statistics.mean(abs(error) for error in errors),
            "rmse_k": statistics.mean(error**2 for error in errors) ** 0.5,
            "observed_interval_coverage": statistics.mean(abs(error) <= radius for error in errors),
            "baseline_mae_k": statistics.mean(
                abs(
                    row["air_state_k"]
                    + validation["baseline_air_memory_bias_k"]
                    - row["observed_k"]
                )
                for row in selected
            ),
        }

    return {
        "schema": "surface-temperature-holdout-report/v1",
        "year": plan["year"],
        "profile_sha256": plan["profile_sha256"],
        "parameters_refitted": False,
        "scope": plan["scope"],
        "limitations": plan["limitations"],
        "empirical_radius_k": radius,
        "metrics": metrics(results),
        "selected_lakes": len(plan["stations"]),
        "evaluated_lakes": len({row["lake"] for row in results}),
        "development_groups": {
            role: metrics(
                [
                    row
                    for row in results
                    if row["lake"]
                    in {
                        station["lake"]
                        for station in plan["stations"]
                        if station["development_role"] == role
                    }
                ]
            )
            for role in sorted({station["development_role"] for station in plan["stations"]})
        },
        "failures": failures,
        "lakes": [
            {**station, **metrics([row for row in results if row["lake"] == station["lake"]])}
            for station in plan["stations"]
        ],
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seed", type=Path, required=True)
    parser.add_argument("--profile", type=Path, required=True)
    parser.add_argument("--year", type=int, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    plan = protocol(args.seed, args.profile, args.year)
    pilot = collect(args.output, plan)
    report = evaluate(pilot, plan)
    report["protocol_sha256"] = digest(args.output / "protocol.json")
    report["input_sha256"] = digest(args.output / "pilot.json")
    (args.output / "report.json").write_text(
        json.dumps(report, ensure_ascii=False, indent=2, allow_nan=False) + "\n"
    )
    print(json.dumps(report["metrics"], indent=2))
