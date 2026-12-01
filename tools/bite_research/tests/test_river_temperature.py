"""River source identity, leakage boundaries and independent runtime parity."""

import hashlib
import json
import unittest
from datetime import date, timedelta
from pathlib import Path

from tools.bite_research.water_temperature.river import (
    FEATURES,
    features,
    raw_prediction,
    usgs_observations,
)

ROOT = Path(__file__).resolve().parents[3]
PROFILE = ROOT / "backend/resources/data/river_water_temperature.json"
FIXTURE = ROOT / "backend/tests/Fixtures/river-temperature-model.json"


class RiverTemperatureTests(unittest.TestCase):
    def test_profile_and_python_php_fixture_are_pinned(self):
        profile = json.loads(PROFILE.read_text())
        fixture = json.loads(FIXTURE.read_text())
        self.assertEqual(
            hashlib.sha256(PROFILE.read_bytes()).hexdigest(), fixture["profile_sha256"]
        )
        for case in fixture["cases"]:
            x = features(case["weather"], date.fromisoformat(case["target"]), case["latitude"])
            for actual, expected in zip(x, case["features"], strict=True):
                self.assertAlmostEqual(actual, expected, places=10)
            self.assertAlmostEqual(
                raw_prediction(profile["parameters"], x) + 273.15, case["expected_k"], places=10
            )
        self.assertFalse(set(profile["training_groups"]) & set(profile["test_groups"]))
        self.assertEqual(len(FEATURES), 12)
        chosen = min(profile["training_only_cv"], key=lambda row: row["macro_mae_k"])
        self.assertEqual(chosen["penalty"], profile["parameters"]["ridge_penalty"])

    def test_missing_weather_and_future_weather_cannot_improve_prediction(self):
        target = date(2025, 7, 1)
        weather = {
            (target - timedelta(days=i)).isoformat(): [293.15, 289.15, 297.15, 0.7, 3.0, 101325.0]
            for i in range(1, 31)
        }
        expected = features(weather, target, 61.0)
        for i in range(1, 4):
            weather[(target - timedelta(days=i)).isoformat()] = [
                310.0,
                309.0,
                311.0,
                0.1,
                2.0,
                95000.0,
            ]
        self.assertEqual(features(weather, target, 61.0), expected)
        del weather["2025-06-10"]
        self.assertIsNone(features(weather, target, 61.0))

    def test_only_approved_matching_daily_stream_measurements_are_targets(self):
        row = {
            "monitoring_location_id": "USGS-X",
            "parameter_code": "00010",
            "statistic_id": "00003",
            "unit_of_measure": "degC",
            "approval_status": "Approved",
            "qualifier": None,
            "time": "2025-07-01",
            "value": "20",
        }
        payload = {"features": [{"properties": row}, {"properties": {**row, "value": "21"}}]}
        result, audit = usgs_observations(payload, "USGS-X")
        self.assertEqual(result, {})
        self.assertEqual(audit["conflicting_days"], 1)
        payload["features"] = [{"properties": {**row, "approval_status": "Provisional"}}]
        self.assertEqual(usgs_observations(payload, "USGS-X")[0], {})
        payload["features"] = [{"properties": {**row, "unit_of_measure": "K"}}]
        with self.assertRaises(ValueError):
            usgs_observations(payload, "USGS-X")
