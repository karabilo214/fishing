"""Export a reproducible experimental profile and shared PHP/Python fixtures."""

import argparse
import hashlib
import json
from dataclasses import asdict
from datetime import date
from pathlib import Path

from .model import Forcing, Parameters, advance
from .operational import predict
from .radiation import estimate_radiation


def export(pilot: Path, validation: Path, operational: Path, profile: Path, fixture: Path) -> None:
    report = json.loads(validation.read_bytes())
    runtime = json.loads(operational.read_bytes())
    if hashlib.sha256(pilot.read_bytes()).hexdigest() != report["input_sha256"]:
        raise ValueError("Pilot and validation do not match")
    if (
        runtime["input_sha256"] != report["input_sha256"]
        or runtime["parameters"] != report["parameters"]
    ):
        raise ValueError("Operational validation does not match the profile")
    output = {
        "schema": "surface-temperature-profile/v1",
        "experimental": True,
        "parameters": report["parameters"],
        "bias_correction_k": runtime["bias_correction_k"],
        "validation": runtime,
        "sources_sha256": {
            "pilot": report["input_sha256"],
            "validation": hashlib.sha256(validation.read_bytes()).hexdigest(),
            "operational": hashlib.sha256(operational.read_bytes()).hexdigest(),
        },
    }
    profile.parent.mkdir(parents=True, exist_ok=True)
    profile.write_text(json.dumps(output, ensure_ascii=False, indent=2, allow_nan=False) + "\n")
    parameters = Parameters(**report["parameters"])
    cases = []
    for initial, forcing in [
        (288.15, Forcing(293.15, 0.7, 3, 101325, 200, 330)),
        (298.15, Forcing(288.15, 0.4, 7, 95000, 100, 280)),
        (273.15, Forcing(260, 0.8, 4, 101325, 0, 200)),
    ]:
        cases.append(
            {
                "initial_k": initial,
                "forcing": asdict(forcing),
                "expected_k": advance(initial, forcing, parameters).temperature_k,
            }
        )
    weather = {}
    for day in range(1, 24):
        sw, lw = estimate_radiation(date(2025, 6, day), 61, 20, 16, 24, 0.7)
        weather[f"2025-06-{day:02}"] = Forcing(293.15, 0.7, 3, 101325, sw, lw)
    prediction = predict(weather, date(2025, 7, 1), parameters)
    fixture.write_text(
        json.dumps(
            {
                "profile_sha256": hashlib.sha256(profile.read_bytes()).hexdigest(),
                "step_cases": cases,
                "rolling": {
                    "target": "2025-07-01",
                    "weather": {key: asdict(value) for key, value in weather.items()},
                    "expected_k": runtime["energy_branch_weight"] * prediction["temperature_k"]
                    + (1 - runtime["energy_branch_weight"]) * prediction["air_state_k"]
                    + runtime["bias_correction_k"],
                },
            },
            indent=2,
            allow_nan=False,
        )
        + "\n"
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ["pilot", "validation", "operational", "profile", "fixture"]:
        parser.add_argument("--" + name, type=Path, required=True)
    args = parser.parse_args()
    export(args.pilot, args.validation, args.operational, args.profile, args.fixture)
