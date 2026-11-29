"""An empirical candidate must handle zeros and exclude the whole held-out lake."""

import copy
import unittest

from tools.bite_research.pike_baseline import deviance, evaluate, fit, predict


def observations():
    return [
        {
            "lake": str(i),
            "pike_density_per_m2": density,
            "effort_seconds": 10,
            "cast_count": 20,
            "catch_count": 10 * density,
        }
        for i, density in enumerate((1, 2, 4, 8))
    ]


class BaselineTests(unittest.TestCase):
    def test_known_density_response_is_recovered(self):
        rows = observations()
        model = fit(rows, "effort_seconds")
        self.assertAlmostEqual(model["density_exponent"], 1, places=5)
        for row in rows:
            self.assertAlmostEqual(
                predict(model, row, "effort_seconds"), row["catch_count"], places=4
            )

    def test_effort_scaling_changes_units_not_predictions(self):
        rows = observations()
        scaled = copy.deepcopy(rows)
        for row in scaled:
            row["effort_seconds"] *= 3600
        first, second = fit(rows, "effort_seconds"), fit(scaled, "effort_seconds")
        self.assertAlmostEqual(
            predict(first, rows[0], "effort_seconds"),
            predict(second, scaled[0], "effort_seconds"),
            places=4,
        )

    def test_whole_lake_is_held_out(self):
        rows = observations() * 2
        result = evaluate(rows, "effort_seconds")
        self.assertEqual(len(result["folds"]), 4)
        for fold in result["folds"]:
            self.assertNotIn(fold["held_out_lake"], fold["training_lakes"])
            self.assertEqual(fold["test_rows"], 2)
        self.assertTrue(result["density_improves_held_out_loss"])

    def test_held_out_catches_cannot_change_its_fitted_model(self):
        rows = observations()
        first = evaluate(rows, "effort_seconds")["folds"][0]["models"]
        rows[0]["catch_count"] = 1000
        second = evaluate(rows, "effort_seconds")["folds"][0]["models"]
        self.assertEqual(first, second)

    def test_zero_catches_are_observed_not_removed(self):
        rows = observations()
        rows[0]["catch_count"] = 0
        model = fit(rows, "effort_seconds", False)
        self.assertAlmostEqual(model["rate_per_effort_unit"], 3.5)
        self.assertEqual(deviance(0, 2), 4)
        self.assertEqual(deviance(2, 2), 0)

    def test_bad_inputs_and_unidentifiable_models_fail(self):
        for value in (None, True, float("nan"), -1, 0):
            rows = observations()
            rows[0]["effort_seconds"] = value
            with self.assertRaises(ValueError):
                fit(rows, "effort_seconds")
        rows = observations()
        for row in rows:
            row["catch_count"] = 0
        with self.assertRaises(ValueError):
            fit(rows, "effort_seconds")
        with self.assertRaises(ValueError):
            fit([observations()[0]] * 3, "effort_seconds")
