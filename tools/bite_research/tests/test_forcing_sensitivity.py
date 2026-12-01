"""Counterfactual forcing availability, paired membership and frozen corrections."""

import copy
import json
import tempfile
import unittest
from datetime import date, timedelta
from pathlib import Path
from unittest.mock import patch

from tools.bite_research.water_temperature.forcing_sensitivity import (
    collect,
    evaluate,
    paired_metrics,
    sites,
)
from tools.bite_research.water_temperature.model import Forcing, Parameters
from tools.bite_research.water_temperature.operational import predict

ROOT = Path(__file__).resolve().parents[3]
PLAN = ROOT / "tools/bite_research/water_temperature/forcing_sensitivity_protocol.json"


class AvailabilityTest(unittest.TestCase):
    def setUp(self):
        self.target = date(2026, 7, 1)
        self.weather = {
            (self.target - timedelta(days=i)).isoformat(): Forcing(293.15, 0.7, 3, 101325, 200, 330)
            for i in range(1, 31)
        }

    def test_default_still_exactly_matches_seven_day_contract(self):
        self.assertEqual(
            predict(self.weather, self.target, Parameters()),
            predict(self.weather, self.target, Parameters(), delay_days=7),
        )

    def test_zero_delay_requires_previous_day_but_never_reads_target_or_future(self):
        expected = predict(self.weather, self.target, Parameters(), delay_days=0)
        self.weather[self.target.isoformat()] = Forcing(320, 0.1, 20, 90000, 900, 100)
        self.assertEqual(expected, predict(self.weather, self.target, Parameters(), delay_days=0))
        self.assertEqual(expected["forcing_forecast"], "historical_forcing_only")
        self.assertEqual(expected["weather_last_date"], "2026-06-30")
        del self.weather["2026-06-30"]
        self.assertEqual(
            predict(self.weather, self.target, Parameters(), delay_days=0)["reason"],
            "missing_forcing",
        )
        self.assertIsNotNone(predict(self.weather, self.target, Parameters())["temperature_k"])

    def test_invalid_delay_rejected(self):
        for delay in [-1, 30, True, 1.0, "0"]:
            with self.subTest(delay=delay), self.assertRaises(ValueError):
                predict(self.weather, self.target, Parameters(), delay_days=delay)


class SensitivityTest(unittest.TestCase):
    def setUp(self):
        self.plan = json.loads(PLAN.read_bytes())
        self.plan["cohorts"] = [{"id": "test"}]
        self.site = {
            "id": "lake",
            "name": "Lake",
            "lake_group": "lake",
            "weather": {},
            "years": [2026],
            "water": {f"2026-06-{day}": 293.15 for day in [15, 16, 17]},
        }
        self.pilot = {"cohorts": [{"id": "test", "sites": [self.site]}]}

    def test_pairing_retains_unmatched_valid_days_and_fails_without_optimistic_error(self):
        def prediction(weather, target, parameters, *, delay_days):
            if (target.day, delay_days) in [(16, 7), (17, 0)]:
                return {"reason": "missing_forcing", "temperature_k": None}
            return {
                "reason": None,
                "temperature_k": 290 if delay_days == 7 else 291,
                "air_state_k": 280 if delay_days == 7 else 281,
            }

        original = copy.deepcopy(self.plan)
        with (
            patch(
                "tools.bite_research.water_temperature.forcing_sensitivity.power_forcings",
                return_value={},
            ),
            patch(
                "tools.bite_research.water_temperature.forcing_sensitivity.predict",
                side_effect=prediction,
            ),
        ):
            report = evaluate(self.pilot, self.plan)
        result = report["cohorts"][0]
        self.assertEqual(result["paired_days"], 1)
        self.assertEqual(result["eligible_days"], 3)
        self.assertEqual(result["sites"][0]["valid_days"], {"7": 2, "0": 2})
        self.assertEqual(
            result["sites"][0]["failures"],
            {"7": {"missing_forcing": 1}, "0": {"missing_forcing": 1}},
        )
        self.assertAlmostEqual(result["model_mae_change_k"], -1)
        self.assertAlmostEqual(result["model_mae_k"]["7"], 3.864246999674918)
        self.assertEqual(original, self.plan)
        self.assertFalse(report["parameters_refitted"])
        self.assertFalse(report["operational_accuracy_validated"])

    def test_physical_rejection_and_empty_site_preserved(self):
        self.site["water"] = {"2026-06-15": 274}
        prediction = {"reason": None, "temperature_k": 273.2, "air_state_k": 280}
        with (
            patch(
                "tools.bite_research.water_temperature.forcing_sensitivity.power_forcings",
                return_value={},
            ),
            patch(
                "tools.bite_research.water_temperature.forcing_sensitivity.predict",
                return_value=prediction,
            ),
        ):
            result = evaluate(self.pilot, self.plan)["cohorts"][0]
        self.assertEqual(result["paired_days"], 0)
        self.assertIsNone(result["model_mae_k"])
        self.assertEqual(result["sites"][0]["failures"]["0"], {"outside_open_water_domain": 1})
        self.assertEqual(paired_metrics([], 3)["paired_days"], 0)

    def test_syke_selection_uses_original_test_fold_and_keeps_empty_lake(self):
        stations = [
            {"lake": i, "station": i, "lat": i, "lon": 25, "name": str(i), "water": {"value": []}}
            for i in [3, 2, 1, 0]
        ]
        selected = sites(
            {"selection": "original_test_lakes", "source": "syke", "year": 2025},
            {"stations": stations},
            ["06-15", "09-30"],
        )
        self.assertEqual([site["id"] for site in selected], ["1", "3"])
        self.assertEqual(selected[0]["water"], {})

    def test_ukceh_shore_excluded_and_documented_buoy_preserved(self):
        station = {
            "lake": "id",
            "lat": 54,
            "lon": -3,
            "name": "Windermere",
            "lake_group": "windermere",
            "water": {"1": {}, "2": {"2014-06-15": 300}, "documented_buoy": {"2014-06-16": 290}},
        }
        result = sites(
            {"selection": "all", "source": "ukceh"}, {"stations": [station]}, ["06-15", "09-30"]
        )
        self.assertEqual(result[0]["water"], {"2014-06-16": 290})

    def test_profile_and_seed_hash_checked_before_network(self):
        plan = json.loads(PLAN.read_bytes())
        with tempfile.TemporaryDirectory() as directory:
            seed = Path(directory) / "seed.json"
            seed.write_text("{}")
            plan["cohorts"] = [{"path": str(seed), "sha256": "wrong"}]
            for key in ("profile_sha256", "cohorts"):
                bad = copy.deepcopy(plan)
                if key == "profile_sha256":
                    bad[key] = "wrong"
                else:
                    bad[key][0]["sha256"] = "wrong"
                with (
                    self.subTest(key=key),
                    patch(
                        "tools.bite_research.water_temperature.forcing_sensitivity.fetch"
                    ) as fetch,
                    self.assertRaises(ValueError),
                ):
                    collect(bad, Path(directory))
                fetch.assert_not_called()
