"""Research previews must respect scope, unknowns and explicit uncertain strength."""

import copy
import unittest

from tools.bite_research.candidate_sandbox import PERCH, PIKE, build_pack, evaluate, scenarios
from tools.bite_research.knowledge import compile_reviewed


def registry():
    definitions = [
        (
            "pike-density-fi",
            PIKE,
            [
                (
                    "pike-baseline.json",
                    ["models", 0, "full_fit"],
                    {
                        "density_exponent": 0.5,
                        "reference_density_per_m2": 1,
                        "training_density_range_per_m2": [0.1, 10],
                    },
                ),
                (
                    "pike-baseline.json",
                    ["models", 0, "leave_one_lake_out_exponent_range"],
                    [0.4, 0.6],
                ),
                (
                    "pike-baseline.json",
                    ["models", 1, "leave_one_lake_out_exponent_range"],
                    [0.45, 0.7],
                ),
            ],
        ),
        (
            "perch-ice-time_midpoint",
            PERCH,
            [
                (
                    "perch-factor-screen.json",
                    ["all_observations", "factors", "time_midpoint", "within_cluster_fit"],
                    {"coefficient": -0.2, "reference_value": 3},
                ),
                (
                    "perch-factor-screen.json",
                    [
                        "all_observations",
                        "factors",
                        "time_midpoint",
                        "within_cluster_exclusion_range",
                    ],
                    [-0.3, -0.1],
                ),
                (
                    "perch-factor-screen.json",
                    [
                        "without_estimated_conditions",
                        "factors",
                        "time_midpoint",
                        "within_cluster_exclusion_range",
                    ],
                    [-0.4, -0.15],
                ),
            ],
        ),
        ("perch-autumn-food", PERCH, [("perch_study_notes.json", ["notes"], {})]),
    ]
    entries = []
    for identifier, species, refs in definitions:
        entries.append(
            {
                "id": identifier,
                "species_id": species,
                "disposition": "contextual_candidate",
                "direction": "decrease" if "time_" in identifier else "increase",
                "scope": {"country": "FI"},
                "limitations": ["Context only."],
                "next_requirement": "Review weight.",
                "eligible_for_index": False,
                "index_delta": None,
                "evidence": [{"artifact": a, "selector": s, "value": v} for a, s, v in refs],
            }
        )
    return {
        "format": "fishtactix.evidence-registry/v1",
        "version": "0.1.0",
        "eligible_for_index": False,
        "sources": {
            a: {"report_sha256": "0" * 64} for _, _, refs in definitions for a, _, _ in refs
        },
        "entries": entries,
    }


class SandboxTests(unittest.TestCase):
    def setUp(self):
        self.pack = build_pack(registry(), "a" * 64)

    def facts(self, rule):
        return {
            c["field"]: c["value"][0] if c["operator"] == "in" else c["value"]
            for c in rule["conditions"]
        }

    def test_pack_is_traceable_and_not_executable(self):
        self.assertEqual(self.pack["registry_sha256"], "a" * 64)
        self.assertEqual(len(self.pack["rules"]), 3)
        self.assertFalse(self.pack["eligible_for_index"])
        with self.assertRaisesRegex(ValueError, "checksum"):
            build_pack(registry(), "unknown")
        with self.assertRaisesRegex(ValueError, "Only knowledge-review"):
            compile_reviewed(self.pack, [], "0.1.0")

    def test_five_levels_are_not_substituted_for_density(self):
        rule = self.pack["rules"][0]
        facts = {**self.facts(rule), "population_level": 5}
        result = evaluate(rule, facts, 5, 50)
        self.assertEqual(result["status"], "missing_facts")
        self.assertIsNone(result["preview_interval"])
        self.assertIsNone(result["delta_interval"])

    def test_density_monotonicity_and_reference(self):
        rule = self.pack["rules"][0]
        results = [
            evaluate(rule, {**self.facts(rule), "density_per_m2": v}, 5, 50) for v in (0.1, 1, 10)
        ]
        self.assertLess(results[0]["delta_interval"][1], 0)
        self.assertEqual(results[1]["delta_interval"], [0, 0])
        self.assertGreater(results[2]["delta_interval"][0], 0)
        self.assertLessEqual(results[2]["delta_interval"][1], 5)

    def test_clock_bounds_and_direction(self):
        rule = self.pack["rules"][1]
        results = [
            evaluate(rule, {**self.facts(rule), "midpoint_local_minute": v}, 5, 50)
            for v in (540, 990, 991)
        ]
        self.assertGreater(results[0]["delta_interval"][0], 0)
        self.assertLess(results[1]["delta_interval"][1], 0)
        self.assertEqual(results[2]["status"], "out_of_scope")
        self.assertIsNone(results[2]["index"])
        self.assertEqual(
            evaluate(
                rule, {**self.facts(rule), "calendar_month": 6, "midpoint_local_minute": 600}, 5, 50
            )["status"],
            "out_of_scope",
        )

    def test_wrong_scope_dominates_unknown_factor(self):
        rule = self.pack["rules"][0]
        result = evaluate(rule, {**self.facts(rule), "country": "DE"}, 5, 50)
        self.assertEqual(result["status"], "out_of_scope")
        self.assertIn("density_per_m2", result["missing_fields"])

    def test_autumn_only_has_strength_interval_and_requires_true_fact(self):
        rule = self.pack["rules"][2]
        facts = self.facts(rule)
        self.assertEqual(evaluate(rule, facts, 5, 98)["delta_interval"], [0, 5])
        self.assertEqual(evaluate(rule, facts, 5, 98)["preview_interval"], [98, 100])
        for value, status in [
            (None, "missing_facts"),
            (False, "out_of_scope"),
            (1, "out_of_scope"),
        ]:
            self.assertEqual(
                evaluate(rule, {**facts, "food_limitation_confirmed": value}, 5, 50)["status"],
                status,
            )

    def test_invalid_gain_baseline_or_numeric_factor_is_rejected(self):
        rule = self.pack["rules"][0]
        facts = {**self.facts(rule), "density_per_m2": 1}
        for gain, baseline in [(True, 50), (0, 50), (5, 101), (float("nan"), 50)]:
            with self.assertRaises(ValueError):
                evaluate(rule, facts, gain, baseline)
        with self.assertRaises(ValueError):
            evaluate(rule, {**facts, "density_per_m2": True}, 5, 50)

    def test_non_candidate_cannot_enter_and_direction_changes_fail(self):
        modified = registry()
        modified["entries"][0]["disposition"] = "transfer_not_supported"
        with self.assertRaises(ValueError):
            build_pack(modified, "a" * 64)
        modified = copy.deepcopy(registry())
        modified["entries"][0]["evidence"][0]["value"]["density_exponent"] = -0.5
        with self.assertRaises(ValueError):
            build_pack(modified, "a" * 64)

    def test_sensitivity_matrix_never_activates_a_rule(self):
        cases = scenarios(self.pack)
        self.assertEqual(len(cases), 117)
        self.assertTrue(all(c["index"] is None and c["eligible_for_index"] is False for c in cases))
        self.assertTrue(
            all(
                c["preview_interval"] is None
                for c in cases
                if c["status"] != "applicable_in_sandbox"
            )
        )
