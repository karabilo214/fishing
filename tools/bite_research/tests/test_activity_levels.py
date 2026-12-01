"""Observed activity levels, ordinal gradients and held-out activity-score invariants."""

import copy
import io
import unittest

import numpy as np
from tools.bite_research.discovery.activity_levels_report import render
from tools.bite_research.discovery.activity_levels_run import isotonic_fit, round_level
from tools.bite_research.discovery.activity_validation import (
    activity_scores,
    matched_key,
    pair_statistics,
    summarize,
    typical_conditions,
)
from tools.bite_research.discovery.neural import _Network
from tools.bite_research.discovery.ordinal_activity import (
    ActivityTargets,
    OrdinalActivityModel,
    classify,
    cuts,
    level_metrics,
    ordinal_prediction,
)
from tools.bite_research.discovery.validation_model import MaskedCountModel


def row(i=0, **kwargs):
    return {
        "id": str(i),
        "cluster": str(i),
        "cohort": "source/hours",
        "group": "piscivores",
        "species": "piscivores/Test fish",
        "date": "2020-01-01",
        "count": i % 5,
        "effort": 1.0,
        "verified_waterbody": f"lake{i % 3}",
        "waterbody": f"lake{i % 3}",
        "angler": None,
        "features": {"water_temperature": 280.0 + i},
        **kwargs,
    }


POLICY = {
    "seed": 7,
    "neural": {
        "hidden": 3,
        "seeds": 3,
        "max_epochs": 8,
        "patience": 3,
        "weight_decay": 0.001,
        "embedding_decay": 0.01,
        "learning_rate": 0.01,
    },
}


class ActivityTargetTests(unittest.TestCase):
    def test_tied_outcomes_do_not_get_artificial_classes(self):
        thresholds = cuts([0] * 8 + [1, 2])
        self.assertEqual(thresholds, [0.0, 0.0, 0.0, 0.0])
        self.assertEqual(classify(0.0, thresholds), 0)
        self.assertEqual(classify(1.0, thresholds), 4)
        self.assertIn(round_level(2.0, thresholds), (0, 4))

    def test_identical_training_outcomes_have_no_five_level_target(self):
        self.assertIsNone(cuts([1, 1, 1]))
        targets = ActivityTargets([row(i, count=1) for i in range(5)])
        self.assertIsNone(targets.label(row(30)))

    def test_thresholds_are_training_only_and_species_specific(self):
        train = [row(i, count=i) for i in range(10)] + [
            row(i, species="piscivores/Other fish", count=i * 100) for i in range(10)
        ]
        targets = ActivityTargets(train)
        before = copy.deepcopy(targets.describe())
        self.assertNotEqual(
            targets.thresholds["piscivores/Test fish"], targets.thresholds["piscivores/Other fish"]
        )
        targets.label(row(99, count=100000))
        self.assertEqual(targets.describe(), before)

    def test_effort_is_used_without_mixing_protocols(self):
        train = [row(1, count=10, effort=1), row(2, count=10, effort=10)]
        targets = ActivityTargets(train)
        self.assertGreater(targets.label(train[0]), targets.label(train[1]))
        with self.assertRaisesRegex(ValueError, "protocols"):
            ActivityTargets(train + [row(3, cohort="source/event")])

    def test_level_error_is_not_fish_quantity_error(self):
        metric = level_metrics([0, 2, 4], [1, 2, 2])
        self.assertEqual(metric["mean_absolute_level_error"], 1.0)
        self.assertEqual(metric["exact_level_fraction"], 1 / 3)
        self.assertEqual(metric["within_one_level_fraction"], 2 / 3)
        self.assertEqual(metric["confusion_actual_rows_predicted_columns"][4][2], 1)

    def test_median_baseline_is_fair_for_absolute_level_error(self):
        targets = ActivityTargets([row(i, count=i) for i in range(10)])
        counts = targets.training_counts["piscivores/Test fish"]
        baseline = targets.median_baseline("piscivores/Test fish")

        def error(value):
            return sum(n * abs(value - label) for label, n in counts.items())

        self.assertEqual(error(baseline), min(error(value) for value in counts))

    def test_report_targets_activity_levels(self):
        from pathlib import Path

        text = render({"runs": []}, Path("."))
        self.assertIn("Проверка пяти уровней активности", text)
        self.assertIn("расстояние между уровнями", text)
        self.assertNotIn("actual_count", text)

    def test_monotone_frozen_readout(self):
        mapping = isotonic_fit([0, 1, 2], [4, 0, 3])
        self.assertTrue(np.all(np.diff(mapping["level_score"]) >= 0))
        self.assertEqual(isotonic_fit([1, 1], [0, 4])["level_score"], [2.0])


class OrdinalGradientTests(unittest.TestCase):
    def test_ordinal_backprop_matches_numerical_gradient(self):
        rng = np.random.default_rng(71)
        network = _Network(1, 3, {"species": 2}, rng, 0.0)
        x = rng.normal(size=(6, 1, 2))
        e = {"species": np.eye(2)[[0, 1, 0, 1, 0, 1]]}
        mask = np.array([[1.0], [0.0], [1.0], [1.0], [0.0], [1.0]])
        y = np.array([0.0, 1.0, 2.0, 3.0, 4.0, 1.0])
        settings = POLICY["neural"]
        eta, _, cache = network.forward(x, e, np.zeros(6), mask)
        gradients = OrdinalActivityModel.gradient(network, y, eta, cache, settings)

        def loss():
            value = ordinal_prediction(network.forward(x, e, np.zeros(6), mask)[0])
            penalty = settings["weight_decay"] * sum(
                float(np.sum(network.p[k] ** 2)) for k in ("W1", "W2", "W3")
            )
            penalty += settings["embedding_decay"] * float(np.sum(network.p["E:species"] ** 2))
            return float(np.mean((value - y) ** 2)) + penalty

        eps = 1e-6
        for key in network.p:
            for index in np.ndindex(network.p[key].shape):
                old = network.p[key][index]
                network.p[key][index] = old + eps
                a = loss()
                network.p[key][index] = old - eps
                b = loss()
                network.p[key][index] = old
                self.assertAlmostEqual(gradients[key][index], (a - b) / (2 * eps), places=6)

    def test_ordinal_prediction_does_not_require_catch_or_effort(self):
        train, validation = [row(i) for i in range(10)], [row(i) for i in range(10, 15)]
        targets = ActivityTargets(train + validation)
        model = (
            OrdinalActivityModel(POLICY)
            .fit(train, validation, targets)
            .refit(train + validation, targets)
        )
        test = row(3)
        expected = model.predict([test])
        del test["count"]
        del test["effort"]
        np.testing.assert_array_equal(expected, model.predict([test]))
        self.assertTrue(0 <= expected[0] <= 4)

    def test_saved_ordinal_model_keeps_activity_output(self):
        train, val = [row(i) for i in range(10)], [row(i) for i in range(10, 15)]
        targets = ActivityTargets(train + val)
        model = OrdinalActivityModel(POLICY).fit(train, val, targets).refit(train + val, targets)
        buffer = io.BytesIO()
        np.savez_compressed(
            buffer,
            **{
                f"seed{i}/{key}": value
                for i, net in enumerate(model.members)
                for key, value in net.p.items()
            },
        )
        buffer.seek(0)
        with np.load(buffer, allow_pickle=False) as archive:
            restored = OrdinalActivityModel.restore(model.describe(), archive)
        inference = [{k: v for k, v in row(5).items() if k not in {"count", "effort"}}]
        np.testing.assert_array_equal(model.predict(inference), restored.predict(inference))


class RelativeActivityTests(unittest.TestCase):
    def test_reference_never_reads_test_outcomes(self):
        train = [row(i) for i in range(8)]
        reference, _ = typical_conditions(train, "piscivores/Test fish", "01")
        self.assertEqual(reference["water_temperature"], 283.5)
        self.assertEqual(
            typical_conditions(train, "piscivores/Test fish", "02")[1]["water_temperature"][
                "basis"
            ],
            "outer_training_species_overall",
        )

    def model(self):
        train, validation = [row(i) for i in range(10)], [row(i) for i in range(10, 15)]
        return MaskedCountModel(POLICY).fit(train, validation).refit(
            train + validation
        ), train + validation

    def test_activity_cancels_effort_and_nuisance_levels(self):
        model, train = self.model()
        a = row(5, count=0, effort=1.0)
        b = row(5, count=10000, effort=100.0, angler="another", verified_waterbody="new_lake")
        left, right = activity_scores(model, train, [a, b])
        self.assertAlmostEqual(left["log_relative_activity"], right["log_relative_activity"])

    def test_no_applicable_factor_does_not_become_fifty(self):
        model, train = self.model()
        self.assertIsNone(activity_scores(model, train, [row(5, features={})])[0]["activity_index"])
        self.assertIsNone(
            activity_scores(model, train, [row(5, features={"water_temperature": 10000.0})])[0][
                "activity_index"
            ]
        )

    def test_month_species_place_method_and_known_angler_are_controlled(self):
        original = row(5)
        for field, value in (
            ("species", "other"),
            ("date", "2020-02-01"),
            ("verified_waterbody", "other"),
            ("angler", "other"),
        ):
            self.assertNotEqual(matched_key(original), matched_key({**original, field: value}))
        self.assertNotEqual(
            matched_key(original), matched_key({**original, "features": {"bait": "live"}})
        )

    def test_order_and_ties(self):
        rows = [{"proxy": i, "log_relative_activity": i, "cluster": str(i)} for i in range(3)]
        self.assertEqual(pair_statistics(rows)["rank_agreement"], 1.0)
        for r in rows:
            r["log_relative_activity"] *= -1
        self.assertEqual(pair_statistics(rows)["rank_agreement"], 0.0)
        for r in rows:
            r["log_relative_activity"] = 0.0
        self.assertEqual(pair_statistics(rows)["rank_agreement"], 0.5)
        self.assertIsNone(pair_statistics([{**r, "proxy": 0.0} for r in rows]))

    def test_same_outing_does_not_create_independent_pairs(self):
        rows = [{"proxy": i, "log_relative_activity": i, "cluster": "same"} for i in range(3)]
        self.assertIsNone(pair_statistics(rows))

    def test_spatial_interval_requires_multiple_places(self):
        rows = [
            {
                "proxy": i,
                "log_relative_activity": i,
                "activity_index": 50.0,
                "seed_log_relative_activity": [float(i)] * 3,
                "cluster": str(i),
                "block": "b",
                "place": "p",
                "reference": {},
                "used": [],
                "omitted": {},
            }
            for i in range(3)
        ]
        result = summarize(rows, 20, 7)
        self.assertIsNone(result["rank_agreement_ci95"])
        self.assertEqual(result["places_with_comparable_pairs"], 1)


if __name__ == "__main__":
    unittest.main()
