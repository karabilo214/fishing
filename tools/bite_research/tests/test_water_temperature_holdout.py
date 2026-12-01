"""Frozen season evaluation must never refit against new outcomes."""

import copy
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from tools.bite_research.water_temperature.holdout import collect, digest, evaluate, protocol

ROOT = Path(__file__).resolve().parents[3]
PROFILE = ROOT / "backend/resources/data/water_temperature.json"


class HoldoutTest(unittest.TestCase):
    def setUp(self):
        self.station = {
            "station": 1,
            "lake": "lake-1",
            "name": "Lake",
            "lat": 61,
            "lon": 25,
            "development_role": "training",
        }
        self.plan = {
            "year": 2026,
            "profile": json.loads(PROFILE.read_bytes()),
            "profile_sha256": digest(PROFILE),
            "stations": [self.station],
            "scope": "test",
            "limitations": [],
        }
        self.pilot = {"stations": [self.station]}

    def test_frozen_bias_interval_and_baseline_are_not_fitted(self):
        original = copy.deepcopy(self.plan)
        row = {"lake": "lake-1", "raw_model_k": 290, "air_state_k": 280, "observed_k": 295}
        with patch("tools.bite_research.water_temperature.holdout.rows", return_value=([row], {})):
            report = evaluate(self.pilot, self.plan)
        self.assertEqual(self.plan, original)
        self.assertFalse(report["parameters_refitted"])
        self.assertAlmostEqual(report["metrics"]["mae_k"], 5.7142469996749412)
        self.assertEqual(report["metrics"]["observed_interval_coverage"], 0)
        self.assertAlmostEqual(report["metrics"]["baseline_mae_k"], 13.199570836755129)

    def test_empty_lake_and_failures_are_retained(self):
        with patch(
            "tools.bite_research.water_temperature.holdout.rows",
            return_value=([], {"missing_forcing": 4}),
        ):
            report = evaluate(self.pilot, self.plan)
        self.assertIsNone(report["metrics"]["mae_k"])
        self.assertEqual(report["lakes"][0]["rows"], 0)
        self.assertEqual(report["failures"], {"missing_forcing": 4})

    def test_corrected_temperature_rejected_like_application(self):
        row = {"lake": "lake-1", "raw_model_k": 273.2, "air_state_k": 280, "observed_k": 274}
        with patch("tools.bite_research.water_temperature.holdout.rows", return_value=([row], {})):
            report = evaluate(self.pilot, self.plan)
        self.assertEqual(report["metrics"]["rows"], 0)
        self.assertEqual(report["failures"], {"outside_open_water_domain": 1})

    def test_station_substitution_rejected_before_evaluation(self):
        for stations in ([], [{**self.station, "lake": "replacement"}]):
            with self.subTest(stations=stations), self.assertRaises(ValueError):
                evaluate({"stations": stations}, self.plan)

    def test_protocol_rejects_training_years_and_unpinned_seed(self):
        with tempfile.TemporaryDirectory() as directory:
            seed = Path(directory) / "seed.json"
            seed.write_text(json.dumps({"stations": [self.station]}))
            profile = Path(directory) / "profile.json"
            model = copy.deepcopy(self.plan["profile"])
            model["sources_sha256"]["pilot"] = digest(seed)
            profile.write_text(json.dumps(model))
            with self.assertRaisesRegex(ValueError, "follow"):
                protocol(seed, profile, 2025)
            self.assertEqual(protocol(seed, profile, 2026)["stations"][0], self.station)
            seed.write_text(json.dumps({"stations": []}))
            with self.assertRaisesRegex(ValueError, "Seed"):
                protocol(seed, profile, 2026)

    def test_protocol_written_before_outcomes_and_pagination_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)

            def fake_fetch(*args):
                self.assertTrue((root / "protocol.json").exists())
                return {"value": [], "odata.nextLink": "more"}

            with patch(
                "tools.bite_research.water_temperature.holdout.fetch", side_effect=fake_fetch
            ):
                with self.assertRaisesRegex(ValueError, "truncated"):
                    collect(root, self.plan)
            with self.assertRaisesRegex(ValueError, "differs"):
                collect(root, {**self.plan, "year": 2027})
