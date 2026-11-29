"""Screening must preserve zero lakes and distinguish unidentifiable from zero effects."""

import copy
import math
import unittest

from tools.bite_research.empirical_factor import fit, predict, screen


def observations():
    return [
        {"cluster": str(c), "value": v, "effort_seconds": 10, "catch_count": 10 * rate * 2**v}
        for c, rate in enumerate((1, 3, 0))
        for v in (0, 1, 2)
    ]


class EmpiricalFactorTests(unittest.TestCase):
    def test_known_within_cluster_effect_with_zero_lake(self):
        rows = observations()
        model = fit(rows, within=True)
        self.assertAlmostEqual(model["coefficient"], math.log(2), places=5)
        self.assertEqual(model["informative_clusters"], 2)
        self.assertEqual(model["zero_catch_clusters"], 1)
        for row in rows:
            self.assertAlmostEqual(predict(model, row), row["catch_count"], places=4)

    def test_constant_within_lake_is_not_zero_effect(self):
        rows = observations()
        for row in rows:
            row["value"] = int(row["cluster"])
        self.assertEqual(fit(rows, within=True)["status"], "not_identifiable")
        self.assertEqual(fit(rows)["status"], "fitted")

    def test_unseen_fixed_effect_cluster_is_rejected(self):
        model = fit(observations(), within=True)
        with self.assertRaises(ValueError):
            predict(model, {**observations()[0], "cluster": "new"})

    def test_entire_lake_excluded_from_normalization_and_fit(self):
        rows = observations()
        first = screen(rows)["held_out_folds"][0]["models"]
        modified = copy.deepcopy(rows)
        for row in modified:
            if row["cluster"] == "0":
                row["catch_count"] *= 3
                row["value"] += 2
        second = screen(modified)["held_out_folds"][0]["models"]
        self.assertEqual(first, second)
        self.assertNotIn("0", first["factor"]["training_clusters"])

    def test_unestimable_fold_is_not_a_zero_loss(self):
        rows = [
            {"cluster": c, "value": v, "effort_seconds": 10, "catch_count": 1}
            for c, v in [("a", 1), ("b", 1), ("c", 2)]
        ]
        report = screen(rows)
        self.assertIsNone(report["held_out_deviance"]["factor"])
        self.assertIsNotNone(report["held_out_deviance"]["effort_only"])
        self.assertFalse(report["all_holdouts_estimable"])

    def test_all_zero_training_has_explicit_unavailable_state(self):
        rows = observations()
        for row in rows:
            row["catch_count"] = 0
        self.assertEqual(fit(rows)["status"], "no_training_catches")
        report = screen(rows)
        self.assertIsNone(report["held_out_deviance"]["effort_only"])
        self.assertFalse(report["eligible_for_index"])

    def test_missing_effort_and_non_integer_count_are_rejected(self):
        for field, value in [
            ("effort_seconds", 0),
            ("effort_seconds", None),
            ("value", float("nan")),
            ("catch_count", 1.5),
            ("value", True),
        ]:
            rows = observations()
            rows[0][field] = value
            with self.assertRaises(ValueError):
                fit(rows)
