"""Reproduce the frozen cross-language river examples from an exported profile."""

import argparse
import hashlib
import json
import math
from datetime import date, timedelta
from pathlib import Path

from .river import features, raw_prediction


def export(profile_path: Path, fixture_path: Path) -> None:
    raw = profile_path.read_bytes()
    profile = json.loads(raw)
    cases = []
    for target, latitude in [("2025-07-01", 61.0), ("2024-03-10", -33.9), ("2025-10-14", 45.2)]:
        day = date.fromisoformat(target)
        weather = {}
        for i in range(4, 31):
            mean = 283.15 + 7 * math.sin(i / 8)
            weather[(day - timedelta(days=i)).isoformat()] = [
                mean,
                mean - 4,
                mean + 5,
                0.5 + i / 100,
                2 + i / 20,
                100000 + i * 10.0,
            ]
        signals = features(weather, day, latitude)
        if signals is None:
            raise ValueError("Incomplete fixture forcing")
        cases.append(
            dict(
                target=target,
                latitude=latitude,
                weather=weather,
                features=signals,
                expected_k=raw_prediction(profile["parameters"], signals) + 273.15,
            )
        )
    fixture_path.write_text(
        json.dumps(dict(profile_sha256=hashlib.sha256(raw).hexdigest(), cases=cases), indent=2)
        + "\n"
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--profile", type=Path, required=True)
    parser.add_argument("--fixture", type=Path, required=True)
    args = parser.parse_args()
    export(args.profile, args.fixture)
