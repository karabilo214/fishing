"""Contracts, gradients and leakage boundaries of the experimental hybrid core."""

import dataclasses
import unittest

import numpy as np
from tools.bite_research.discovery.hybrid.biology import (
    COMPONENTS,
    BiologicalEngine,
    correspondence,
)
from tools.bite_research.discovery.hybrid.conditions import ConditionFact, condition_snapshot
from tools.bite_research.discovery.hybrid.evidence import contrasts
from tools.bite_research.discovery.hybrid.models import (
    JointActivityNetwork,
    LearnedFusion,
    Vectorizer,
    activity_index_from_score,
)
from tools.bite_research.discovery.hybrid.pipeline import calibration_folds


def row(i, features=None, species="piscivore/Esox lucius"):
    return {
        "id": f"event{i}:fish",
        "species": species,
        "group": species.split("/")[0],
        "cluster": f"event{i}",
        "date": f"2026-01-{i + 1:02d}",
        "verified_waterbody": f"lake{i % 4}",
        "features": features if features is not None else {"water_temperature": 280.0 + i},
        "count": i,
        "effort": 1.0,
    }


class BiologicalFunctionTests(unittest.TestCase):
    def test_ten_components_and_unknown_are_explicit(self):
        assessment = BiologicalEngine().assess(row(0, {}))
        self.assertEqual(set(assessment["components"]), set(COMPONENTS))
        self.assertEqual(assessment["coverage"], 0)
        self.assertEqual(assessment["features"], {})
        self.assertTrue(all(v["value"] is None for v in assessment["components"].values()))

    def test_photo_vegetation_is_a_biological_input(self):
        present = BiologicalEngine().assess(row(0, {"vegetation_present": True}))
        absent = BiologicalEngine().assess(row(0, {"vegetation_present": False}))
        self.assertEqual(present["features"]["vegetation"], 1)
        self.assertEqual(absent["features"]["vegetation"], 0)
        self.assertNotIn("oxygen", present["features"])

    def test_temperature_descriptor_retains_its_source_meaning(self):
        result = BiologicalEngine().assess(row(0, {"water_temperature": 290.0}))
        self.assertAlmostEqual(
            result["features"]["temperature"], np.exp(-0.5 * ((290 - 289.65) / 1.5) ** 2)
        )
        self.assertIn(
            "not_universal_physiological_limit", result["components"]["temperature"]["scope"]
        )
        invalid = BiologicalEngine().assess(row(0, {"water_temperature": "unknown"}))
        self.assertIsNone(invalid["components"]["temperature"]["value"])

    def test_function_shapes_are_bounded(self):
        definitions = [
            ({"kind": "range", "preferred_range": [0, 2]}, 1.0, 1.0),
            ({"kind": "optimum", "optimum": 1, "width": 2}, 3.0, np.exp(-0.5)),
            ({"kind": "category", "preferred": ["slow"]}, "fast", 0.0),
            ({"kind": "food_overlap", "preferred": ["fish", "insects"]}, ["fish"], 0.5),
        ]
        for definition, value, expected in definitions:
            with self.subTest(definition=definition):
                result = correspondence(
                    {**definition, "field": "x", "source": "test"}, {"x": value}
                )
                self.assertAlmostEqual(result["value"], expected)

    def test_oxygen_consumption_is_not_concentration(self):
        definition = {
            "kind": "supply_demand",
            "fields": ["supply", "demand"],
            "source": "test",
            "supply_unit": "kg/s",
            "demand_unit": "kg/m3",
        }
        with self.assertRaises(ValueError):
            correspondence(definition, {"supply": 1.0, "demand": 2.0})
        definition["demand_unit"] = "kg/s"
        self.assertEqual(correspondence(definition, {"supply": 1.0, "demand": 2.0})["value"], 0.5)


class ConditionSnapshotTests(unittest.TestCase):
    def fact(self, **kwargs):
        return ConditionFact(
            **{
                "field": "vegetation_present",
                "value": True,
                "unit": None,
                "source_id": "private-photo-recognizer",
                "source_kind": "photo",
                "observed_at": "2026-12-01T10:00:00+00:00",
                "valid_at": "2026-12-01T10:00:00+00:00",
                "reliability": 0.8,
                "scope": "visible_shore",
                **kwargs,
            }
        )

    def test_photo_and_api_share_snapshot_with_lineage(self):
        photo = self.fact()
        api = self.fact(
            field="water_temperature",
            value=290.0,
            unit="K",
            source_id="hydro",
            source_kind="hydro_api",
            scope="measurement_station",
        )
        snapshot = condition_snapshot([photo, api])
        self.assertEqual(snapshot["known_fields"], 2)
        self.assertEqual(snapshot["features"]["water_temperature"], 290)
        self.assertEqual(snapshot["provenance"]["vegetation_present"]["reliability"], 0.8)

    def test_invalid_physical_photo_and_private_position_rejected(self):
        for field in ("water_temperature", "fish_density", "fishing_depth_m", "latitude"):
            with self.subTest(field=field), self.assertRaises(ValueError):
                self.fact(field=field, value=290.0, unit="K")
        with self.assertRaises(ValueError):
            self.fact(field="latitude", source_kind="phone")

    def test_mapped_depth_is_not_point_measurement(self):
        with self.assertRaises(ValueError):
            self.fact(field="fishing_depth_m", value=3.0, unit="m", source_kind="depth_map")
        with self.assertRaises(ValueError):
            self.fact(field="water_temperature", value=17.0, unit="C", source_kind="hydro_api")

    def test_duplicates_and_different_forecast_instants_rejected(self):
        photo = self.fact()
        with self.assertRaises(ValueError):
            condition_snapshot([photo, photo])
        with self.assertRaises(ValueError):
            condition_snapshot([photo, dataclasses.replace(photo, valid_at="2026-12-01T11:00:00Z")])

    def test_overlap_is_one_feature_not_two_votes(self):
        first = self.fact()
        second = self.fact(source_id="manual", source_kind="manual", reliability=0.9, value=False)
        snapshot = condition_snapshot([first, second])
        self.assertEqual(snapshot["known_fields"], 1)
        self.assertIs(snapshot["features"]["vegetation_present"], False)
        self.assertEqual(
            snapshot["provenance"]["vegetation_present"]["alternative_source_ids"],
            [first.source_id],
        )


class EmpiricalActivityTests(unittest.TestCase):
    def test_boolean_categorical_sets_and_missing_are_distinct(self):
        rows = [
            row(0, {"vegetation_present": True, "current_class": "slow", "food": ["fish"]}),
            row(1, {"vegetation_present": False, "current_class": "fast", "food": []}),
        ]
        vectorizer = Vectorizer(rows)
        encoded = vectorizer.transform(rows + [row(2, {})])
        self.assertTrue(np.isfinite(encoded).all())
        self.assertFalse(np.array_equal(encoded[0], encoded[1]))
        self.assertFalse(np.array_equal(encoded[1], encoded[2]))
        self.assertEqual(vectorizer.observed_fraction([row(2, {})])[0], 0)
        model = JointActivityNetwork(epochs=2).fit(rows, [0, 4])
        self.assertTrue(np.isnan(model.predict([row(2, {})])[0]))

    def test_zero_weight_evidence_does_not_change_training(self):
        rows = [row(i) for i in range(6)]
        labels = np.array([0, 1, 2, 3, 4, 4.0])
        first = JointActivityNetwork(epochs=15).fit(rows, labels)
        second = JointActivityNetwork(epochs=15).fit(
            rows + [row(8, {"foreign": 1e6})], np.append(labels, 0), np.array([1.0] * 6 + [0.0])
        )
        for key in first.p:
            np.testing.assert_allclose(first.p[key], second.p[key], atol=1e-12)

    def test_saved_weights_and_encoder_repeat_inference_exactly(self):
        import tempfile
        from pathlib import Path
        from types import SimpleNamespace

        from tools.bite_research.discovery.hybrid.run import save_model, verify_saved_neural

        rows = [row(i) for i in range(6)]
        neural = JointActivityNetwork(epochs=5).fit(rows, [0, 1, 2, 3, 4, 4])
        model = SimpleNamespace(
            neural_model=neural,
            biological_model=SimpleNamespace(names=[], coef=None),
            fusion=None,
            describe=lambda: {},
        )
        inference = [{k: v for k, v in r.items() if k not in {"count", "effort"}} for r in rows]
        with tempfile.TemporaryDirectory() as folder:
            save_model(model, Path(folder), "test")
            self.assertTrue(verify_saved_neural(model, Path(folder), "test", inference))

    def test_dense_layers_learn_interactions(self):
        rows = [row(i, {"x": float(i % 2), "y": float((i // 2) % 2)}) for i in range(16)]
        labels = np.array([4.0 if r["features"]["x"] != r["features"]["y"] else 0 for r in rows])
        model = JointActivityNetwork(seed=7, epochs=500).fit(rows, labels)
        self.assertLess(np.mean(abs(model.predict(rows) - labels)), 0.2)

    def test_gradients_include_graded_positive_only_and_weak_negative(self):
        rows = [row(i) for i in range(3)]
        rows[2]["signal_kind"] = "unreported_species"
        y = np.array([2.0, np.nan, np.nan])
        weights = np.array([0.5, 0.4, 0.1])
        model = JointActivityNetwork(epochs=0).fit(rows, y, weights)
        x = model.vectorizer.transform(rows)
        analytic = model.gradients(x, y, weights, rows)

        def loss():
            prediction = model.forward(x)[2]
            return (
                weights[0] * (prediction[0] - 2) ** 2
                - weights[1] * np.log(prediction[1] / 4)
                - weights[2] * np.log1p(-prediction[2] / 4)
            )

        for key, parameter in model.p.items():
            for index in np.ndindex(parameter.shape):
                original = parameter[index]
                parameter[index] = original + 1e-5
                plus = loss()
                parameter[index] = original - 1e-5
                minus = loss()
                parameter[index] = original
                self.assertAlmostEqual(analytic[key][index], (plus - minus) / 2e-5, places=6)

    def test_unreported_species_is_not_fabricated_zero(self):
        rows = [row(0), row(1, species="other/Perca fluviatilis")]
        weak = contrasts(rows)
        self.assertEqual(len(weak), 2)
        for item in weak:
            self.assertNotIn("count", item)
            self.assertNotIn("effort", item)
            self.assertIsNone(item["observed_quantity"])
            self.assertEqual(item["signal_kind"], "unreported_species")


class FusionTests(unittest.TestCase):
    def test_duplicate_signal_does_not_force_agreement_bonus(self):
        branch = np.linspace(0.3, 3.7, 40)
        fusion = LearnedFusion().fit(branch, branch, np.ones(40), np.ones(40) * 100, branch)
        result = fusion.predict(
            [3.0, np.nan, 1.0, np.nan], [3.0, 2.0, np.nan, np.nan], np.ones(4), np.ones(4) * 100
        )
        self.assertLess(abs(result[0] - 3), 0.1)
        self.assertEqual(result[1], 2)
        self.assertEqual(result[2], 1)
        self.assertTrue(np.isnan(result[3]))

    def test_index_is_relative_bounded_and_unknown_is_not_fifty(self):
        self.assertEqual(activity_index_from_score(2, 2), 50)
        self.assertEqual(activity_index_from_score(4, 2), 85)
        self.assertEqual(activity_index_from_score(0, 2), 10)
        self.assertIsNone(activity_index_from_score(np.nan, 2))

    def test_folds_separate_whole_waterbodies_and_clusters(self):
        rows = [row(i) for i in range(24)]
        for fit, val in calibration_folds(rows, "unseen_waterbody"):
            self.assertFalse(
                {rows[i]["verified_waterbody"] for i in fit}
                & {rows[i]["verified_waterbody"] for i in val}
            )
            self.assertFalse({rows[i]["cluster"] for i in fit} & {rows[i]["cluster"] for i in val})
        for fit, val in calibration_folds(rows, "future_time"):
            self.assertLess(max(rows[i]["date"] for i in fit), min(rows[i]["date"] for i in val))


if __name__ == "__main__":
    unittest.main()
