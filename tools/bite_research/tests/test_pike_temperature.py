"""Temperature contributions require independent variation and lake-held-out checks."""

import math
import unittest

from tools.bite_research.pike_temperature import evaluate, fit_temperature, temperature_prediction


def observations():
    return [
        {
            "lake": str(i),
            "pike_density_per_m2": d,
            "effort_seconds": 10,
            "catch_count": 10 * d * 2**t,
            "water_temperature_k": 273.15 + 10 * t,
        }
        for i, d in enumerate((1, 2, 4))
        for t in (0, 1)
    ]


class TemperatureTests(unittest.TestCase):
    def test_known_two_factor_response(self):
        rows = observations()
        model = fit_temperature(rows, "effort_seconds")
        self.assertAlmostEqual(model["density_exponent"], 1, places=4)
        self.assertAlmostEqual(model["temperature_per_10k"], math.log(2), places=4)
        self.assertFalse(model["at_search_boundary"])
        for row in rows:
            self.assertAlmostEqual(
                temperature_prediction(model, row, "effort_seconds"), row["catch_count"], places=3
            )

    def test_constant_and_missing_temperature_are_blocked(self):
        for value in (280, None, True, float("nan")):
            rows = observations()
            for row in rows:
                row["water_temperature_k"] = value
            with self.assertRaises(ValueError):
                fit_temperature(rows, "effort_seconds")

    def test_collinear_contributions_are_blocked(self):
        rows = observations()
        for row in rows:
            row["water_temperature_k"] = 273.15 + math.log(row["pike_density_per_m2"])
        with self.assertRaises(ValueError):
            fit_temperature(rows, "effort_seconds")

    def test_held_out_lake_excluded_from_fit_and_reference(self):
        rows = observations()
        report = evaluate(rows, "effort_seconds")
        for fold in report["folds"]:
            self.assertNotIn(fold["held_out_lake"], fold["training_lakes"])
        first = report["folds"][0]["models"]
        for row in rows:
            if row["lake"] == "0":
                row["catch_count"] = 1000
                row["water_temperature_k"] = 300
        again = evaluate(rows, "effort_seconds")["folds"][0]["models"]
        self.assertEqual(first, again)
