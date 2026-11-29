"""Year controls must not leak held-out outcomes or absorb unidentified effects."""

import copy
import math
import unittest

from tools.bite_research.byviken_temperature import EFFORT, evaluate, fit, predict


def observations():
    return [
        {
            "year": 2017 + y,
            "occasion": 1 + 2 * t + team,
            "water_temperature_k": 273.15 + 10 * t,
            "team_source_code": team,
            EFFORT: 10,
            "catch_count": 10 * (y + 1) * 2**t * 3**team,
        }
        for y in range(3)
        for t in (0, 1)
        for team in (0, 1)
    ]


class ByvikenTemperatureTests(unittest.TestCase):
    def test_year_and_team_control_recover_known_effects(self):
        rows = observations()
        model = fit(rows, year_adjusted=True)
        self.assertAlmostEqual(model["temperature_per_10k"], math.log(2), places=4)
        self.assertAlmostEqual(model["team_log_rate_ratio"], math.log(3), places=4)
        for row in rows:
            self.assertAlmostEqual(predict(model, row), row["catch_count"], places=3)
        self.assertFalse(model["at_search_boundary"])

    def test_unseen_year_intercept_cannot_be_inferred(self):
        rows = observations()
        model = fit(rows, year_adjusted=True)
        with self.assertRaises(ValueError):
            predict(model, {**rows[0], "year": 2030})
        self.assertGreater(predict(fit(rows), {**rows[0], "year": 2030}), 0)

    def test_held_out_year_cannot_affect_its_training_fit(self):
        rows = observations()
        first = evaluate(rows)["held_out_folds"][0]["models"]
        modified = copy.deepcopy(rows)
        for row in modified:
            if row["year"] == 2017:
                row["catch_count"] *= 3
                row["water_temperature_k"] += 2
        second = evaluate(modified)["held_out_folds"][0]["models"]
        self.assertEqual(first, second)
        for model in first.values():
            self.assertNotIn(2017, model["training_years"])

    def test_only_between_year_temperature_variation_is_not_identifiable(self):
        rows = observations()
        for row in rows:
            row["water_temperature_k"] = 273.15 + row["year"] - 2017
        with self.assertRaises(ValueError):
            fit(rows, year_adjusted=True)

    def test_zero_catches_remain_and_missing_effort_fails(self):
        rows = observations()
        rows[0]["catch_count"] = 0
        self.assertGreater(predict(fit(rows, year_adjusted=True), rows[0]), 0)
        for value in (None, 0, True, float("nan")):
            rows[0][EFFORT] = value
            with self.assertRaises(ValueError):
                fit(rows)
