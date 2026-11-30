"""Baseline comparison, evidence gate, packages and reproducible runs."""

import copy
import json
import math
import tempfile
import unittest
from pathlib import Path

import numpy as np
from tools.bite_research.discovery import evaluation, experiment, package, synthetic
from tools.bite_research.discovery.datasets import content_hash
from tools.bite_research.discovery.features import build_frame

POLICY = json.loads((Path(__file__).resolve().parents[1] / "discovery" / "policy.json").read_text())
POLICY = {**POLICY, "bootstrap_replicates": 400}
GROUPS = {"synthetic-a": "ga", "synthetic-b": "gb"}


def rng():
    return np.random.Generator(np.random.PCG64(1))


def evaluate(feature, family="glm_poisson", **kwargs):
    f, _ = build_frame(synthetic.sessions(**kwargs), [feature], GROUPS)
    return evaluation.evaluate(f, family, [], POLICY, rng(), factor=feature)


class GateTest(unittest.TestCase):
    def test_planted_effect_passes_single_source_gate(self):
        r = evaluate("water_temperature", effect=0.2, per_waterbody=25)
        self.assertEqual(r["status"], "supported_single_source", r["gate"])
        wb = r["validation"]["waterbody"]
        self.assertGreater(wb["relative_improvement"], POLICY["min_relative_improvement"])
        self.assertEqual(r["sign_stability"], 1.0)

    def test_noise_factor_is_not_promoted(self):
        r = evaluate("snow_thickness", effect=0.2, per_waterbody=25)
        self.assertIn(r["status"], ("rejected", "experimental"))

    def test_baseline_and_candidate_use_identical_rows(self):
        r = evaluate("water_temperature")
        for fold in r["validation"]["waterbody"]["folds"]:
            self.assertEqual(fold["status"], "ok")
            self.assertIn("baseline_deviance", fold)
            self.assertIn("candidate_deviance", fold)

    def test_too_few_waterbodies_is_insufficient(self):
        r = evaluate("water_temperature", effect=0.2, waterbodies=3, per_waterbody=40)
        self.assertEqual(r["status"], "insufficient_data")
        self.assertFalse(r["gate"]["required_schemes_available"])

    def test_gam_with_categorical_factor_is_not_applicable(self):
        f, _ = build_frame(synthetic.sessions(), ["water_temperature"], GROUPS)
        f.values["daily_period"] = np.array(["a", "b"] * (len(f) // 2), dtype=object)
        r = evaluation.evaluate(f, "gam", [], POLICY, rng(), factor="daily_period")
        self.assertEqual(r["status"], "not_applicable")

    def test_confirmation_needs_independent_study_groups(self):
        a = evaluate("water_temperature", effect=0.2, per_waterbody=25)
        same_group = {"d1": [copy.deepcopy(a)], "d2": [copy.deepcopy(a)]}
        self.assertEqual(evaluation.confirm(same_group, {"d1": "g", "d2": "g"}, POLICY), set())
        self.assertEqual(same_group["d1"][0]["status"], "supported_single_source")
        independent = {"d1": [copy.deepcopy(a)], "d2": [copy.deepcopy(a)]}
        confirmed = evaluation.confirm(independent, {"d1": "g1", "d2": "g2"}, POLICY)
        self.assertEqual(confirmed, {("water_temperature", "glm_poisson")})
        self.assertEqual(independent["d1"][0]["status"], "confirmed")


def result_with(item, licence="CC BY 4.0"):
    return {
        "run_id": "r1",
        "experiment_id": "e",
        "result_sha256": "0" * 64,
        "policy_version": "1.0.0",
        "inputs": {"store_content_sha256": "1" * 64},
        "datasets": {"d1": {"citation": "c", "licence": licence}},
        "species": [
            {
                "scientific_name": "Esox lucius",
                "adjustments": [],
                "frames": {
                    "water_temperature": {
                        "domain": {
                            "countries": ["FI"],
                            "methods": ["rod_and_line"],
                            "months": [6],
                            "effort_unit": "seconds",
                            "waterbodies": 8,
                        },
                        "typical": {
                            "water_temperature": {
                                "value": 285.0,
                                "by_month": {"6": 286.0},
                                "basis": "median_of_evidence_sessions",
                            }
                        },
                    }
                },
                "datasets": {"d1": [item]},
            }
        ],
    }


class PackageTest(unittest.TestCase):
    def setUp(self):
        self.item = evaluate("water_temperature", effect=0.2, per_waterbody=25)
        self.item["frame"] = "water_temperature"

    def test_only_confirmed_functions_are_exported(self):
        built = package.build(result_with(self.item), POLICY, "0.1.0")
        self.assertEqual(built["functions"], [])
        self.assertEqual(built["experimental"][0]["status"], "supported_single_source")
        self.assertIsNone(built["index_mapping"])

    def test_confirmed_linear_function_carries_domain_and_interval(self):
        self.item["status"] = "confirmed"
        built = package.build(result_with(self.item), POLICY, "0.1.0")
        (fn,) = built["functions"]
        self.assertEqual(fn["shape"], "linear")
        self.assertEqual(fn["effect"], "rate_multiplier")
        low, high = fn["confidence_interval"]
        self.assertLess(low, fn["coefficient"])
        self.assertGreater(high, fn["coefficient"])
        self.assertEqual(fn["applicability"]["countries"], ["FI"])
        self.assertEqual(fn["typical"]["by_month"], {"6": 286.0})
        self.assertEqual(len(fn["applicability"]["factor_range"]), 2)

    def test_unresolved_licence_or_flexible_family_blocks_export(self):
        self.item["status"] = "confirmed"
        built = package.build(result_with(self.item, licence=None), POLICY, "0.1.0")
        self.assertEqual(built["functions"], [])
        self.assertEqual(built["experimental"][0]["export_blocker"], "licence_unresolved")
        cat = evaluate("water_temperature", family="catboost", effect=0.2, per_waterbody=25)
        cat.update(status="confirmed", frame="water_temperature")
        built = package.build(result_with(cat), POLICY, "0.1.0")
        self.assertEqual(built["experimental"][0]["export_blocker"], "family_not_exportable")

    def test_confirmed_gaussian_optimum_is_exported_with_parameters(self):
        item = evaluate(
            "water_temperature", family="symbolic", shape="optimum", effect=1.5, per_waterbody=40
        )
        self.assertEqual(item["fit"]["selected_shape"], "gaussian")
        self.assertTrue(item["gate"]["optimum_interval_inside_domain"])
        item.update(status="confirmed", frame="water_temperature")
        (fn,) = package.build(result_with(item), POLICY, "0.1.0")["functions"]
        self.assertEqual(fn["shape"], "gaussian")
        self.assertEqual(fn["formula"], package.FORMULAS["gaussian"])
        self.assertAlmostEqual(fn["reference"], fn["parameters"]["optimum"])
        self.assertAlmostEqual(fn["coefficient"], -1 / (2 * fn["parameters"]["sigma"] ** 2))
        at_optimum = package.evaluate_function(
            fn,
            {
                "country": "FI",
                "method": "rod_and_line",
                "month": 6,
                "water_temperature": fn["reference"],
            },
        )
        self.assertAlmostEqual(at_optimum["rate_multiplier"], 1.0)

    def test_version_must_be_semantic(self):
        with self.assertRaises(ValueError):
            package.build(result_with(self.item), POLICY, "latest")


SPEC = {
    "format": "fishtactix.discovery-experiment/v1",
    "id": "synthetic",
    "families": ["glm_poisson", "symbolic"],
    "species": [
        {
            "scientific_name": "Esox lucius",
            "datasets": ["synthetic-a"],
            "adjustments": [],
            "factors": ["water_temperature", "snow_thickness"],
        }
    ],
}


class ExperimentTest(unittest.TestCase):
    def setUp(self):
        self.obs = synthetic.sessions(effect=0.2, per_waterbody=25)
        self.manifest = {
            "content_sha256": content_hash(self.obs),
            "datasets": {"synthetic-a": {"study_group": "ga", "citation": "c", "licence": "CC0"}},
        }
        self.repo = Path(__file__).resolve().parents[3]

    def run_once(self):
        return experiment.run(
            SPEC, POLICY, None, self.repo, observations=self.obs, manifest=self.manifest
        )

    def test_same_inputs_give_same_result_and_versioned_storage(self):
        a, b = self.run_once(), self.run_once()
        self.assertEqual(a["run_id"], b["run_id"])
        self.assertEqual(a["result_sha256"], b["result_sha256"])
        self.assertEqual(a["summary"]["active_rules"], 0)
        with tempfile.TemporaryDirectory() as tmp:
            path, created = experiment.write_run(a, Path(tmp))
            self.assertTrue(created)
            _, created = experiment.write_run(b, Path(tmp))
            self.assertFalse(created)
            tampered = {**b, "result_sha256": "f" * 64}
            with self.assertRaises(ValueError):
                experiment.write_run(tampered, Path(tmp))
            index = json.loads((Path(tmp) / "index.json").read_text())
            self.assertEqual(len(index), 1)

    def test_policy_change_changes_run_id(self):
        a = self.run_once()
        b = experiment.run(
            SPEC,
            {**POLICY, "min_relative_improvement": 0.05},
            None,
            self.repo,
            observations=self.obs,
            manifest=self.manifest,
        )
        self.assertNotEqual(a["run_id"], b["run_id"])

    def test_spec_validation(self):
        bad = copy.deepcopy(SPEC)
        bad["families"] = ["neural_net"]
        with self.assertRaises(ValueError):
            experiment.validate_spec(bad)
        bad = copy.deepcopy(SPEC)
        bad["species"][0]["adjustments"] = ["water_temperature"]
        with self.assertRaises(ValueError):
            experiment.validate_spec(bad)


class ActivityAssessmentTest(unittest.TestCase):
    def function(self, **overrides):
        f = {
            "id": "esox-lucius:water_temperature:glm_poisson",
            "scientific_name": "Esox lucius",
            "factor": {"name": "water_temperature", "unit": "K", "group": "temperature"},
            "shape": "linear",
            "coefficient": 0.1,
            "confidence_interval": [0.05, 0.15],
            "reference": 285.0,
            "typical": {"value": 285.0, "by_month": {"6": 287.0}, "basis": "median"},
            "applicability": {
                "factor_range": [275.0, 295.0],
                "countries": ["FI"],
                "methods": ["rod_and_line"],
                "months": [6, 8],
            },
        }
        f.update(overrides)
        return f

    def facts(self, **overrides):
        return {
            "country": "FI",
            "method": "rod_and_line",
            "month": 6,
            "water_temperature": 287.0,
            **overrides,
        }

    def test_typical_conditions_give_fifty(self):
        r = package.activity_assessment([self.function()], "Esox lucius", self.facts())
        self.assertEqual(r["status"], "computed")
        self.assertAlmostEqual(r["index"], 50.0)
        self.assertEqual(r["completeness"], 1.0)

    def test_month_without_own_typical_uses_overall_value(self):
        r = package.activity_assessment(
            [self.function()], "Esox lucius", self.facts(month=8, water_temperature=285.0)
        )
        self.assertAlmostEqual(r["index"], 50.0)

    def test_better_conditions_raise_and_interval_brackets(self):
        r = package.activity_assessment(
            [self.function()], "Esox lucius", self.facts(water_temperature=294.0)
        )
        self.assertAlmostEqual(r["rate_ratio"], math.exp(0.7))
        low, high = r["index_interval"]
        self.assertLess(low, r["index"])
        self.assertGreater(high, r["index"])

    def test_unknown_factor_lowers_completeness_not_the_index(self):
        second = self.function(
            id="esox-lucius:pike_density:glm_poisson",
            factor={"name": "pike_density", "unit": "1/m2", "group": "population"},
        )
        r = package.activity_assessment(
            [self.function(), second], "Esox lucius", self.facts(water_temperature=294.0)
        )
        self.assertEqual(r["completeness"], 0.5)
        by_id = {c["function_id"]: c for c in r["contributions"]}
        self.assertEqual(by_id["esox-lucius:pike_density:glm_poisson"]["status"], "missing_facts")
        self.assertAlmostEqual(r["rate_ratio"], math.exp(0.7))

    def test_no_model_or_no_applicable_factor_gives_no_index(self):
        self.assertEqual(
            package.activity_assessment([], "Esox lucius", self.facts())["status"], "no_model"
        )
        r = package.activity_assessment([self.function()], "Esox lucius", self.facts(country="SE"))
        self.assertEqual((r["status"], r["index"]), ("insufficient_data", None))


if __name__ == "__main__":
    unittest.main()
