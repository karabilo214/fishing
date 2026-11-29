"""Assessment coverage, provenance and explanations never imply calibrated certainty."""

import copy
import json
import unittest

from tools.bite_research.candidate_contract import assess
from tools.bite_research.candidate_sandbox import PIKE, build_pack
from tools.bite_research.tests.test_candidate_sandbox import registry


class CandidateContractTests(unittest.TestCase):
    def setUp(self):
        self.registry = registry()
        self.pack = build_pack(self.registry, "a" * 64)
        rule = self.pack["rules"][0]
        self.facts = {
            c["field"]: c["value"][0] if c["operator"] == "in" else c["value"]
            for c in rule["conditions"]
        }

    def test_missing_factor_is_not_zero_modifier_or_default_50(self):
        result = assess(self.pack, self.registry, self.facts, 5)
        self.assertEqual(result["status"], "insufficient_data")
        self.assertIsNone(result["index"])
        self.assertIsNone(result["preview_interval"])
        self.assertIsNone(result["assumptions"]["baseline"])
        self.assertEqual(result["data_coverage"]["missing_fields"], ["density_per_m2"])
        self.assertEqual(result["data_coverage"]["candidate_count"], 1)

    def test_available_factor_does_not_invent_missing_baseline(self):
        result = assess(self.pack, self.registry, {**self.facts, "density_per_m2": 10}, 5)
        self.assertEqual(result["status"], "factor_assessment_available")
        self.assertIsNotNone(result["factors"][0]["delta_interval"])
        self.assertIsNone(result["preview_interval"])
        self.assertIn("BASELINE_NOT_PROVIDED", result["reason_codes"])
        self.assertEqual(result["confidence"], {"status": "not_calibrated", "score": None})

    def test_explicit_preview_stays_inactive_and_preserves_provenance(self):
        result = assess(self.pack, self.registry, {**self.facts, "density_per_m2": 10}, 5, 50)
        self.assertGreater(result["preview_interval"][0], 50)
        self.assertFalse(result["eligible_for_index"])
        self.assertIsNone(result["index"])
        self.assertEqual(result["provenance"]["registry_sha256"], "a" * 64)
        self.assertEqual(result["factors"][0]["source_refs"][0]["report_sha256"], "0" * 64)

    def test_unknown_species_is_distinct_from_outside_scope(self):
        result = assess(
            self.pack,
            self.registry,
            {**self.facts, "species_id": "00000000-0000-0000-0000-000000000001"},
            5,
        )
        self.assertEqual(result["status"], "no_candidates")
        self.assertEqual(result["data_coverage"]["candidate_count"], 0)
        result = assess(self.pack, self.registry, {**self.facts, "country": "DE"}, 5)
        self.assertEqual(result["status"], "outside_scope")
        self.assertEqual(result["data_coverage"]["missing_count"], 0)

    def test_unreviewed_overlap_is_never_summed(self):
        rule = copy.deepcopy(self.pack["rules"][0])
        rule["id"] = "overlapping-research-candidate"
        self.pack["rules"].append(rule)
        entry = copy.deepcopy(self.registry["entries"][0])
        entry["id"] = rule["id"]
        self.registry["entries"].append(entry)
        result = assess(self.pack, self.registry, {**self.facts, "density_per_m2": 10}, 5, 50)
        self.assertEqual(result["status"], "unresolved_overlap")
        self.assertIsNone(result["preview_interval"])
        self.assertEqual(result["data_coverage"]["applicable_count"], 2)

    def test_extra_private_facts_are_not_echoed(self):
        facts = {
            **self.facts,
            "private_note": "private-example-marker",
            "latitude": 61.123,
            "longitude": 22.456,
        }
        result = assess(self.pack, self.registry, facts, 5)
        serialized = json.dumps(result)
        self.assertNotIn("private-example-marker", serialized)
        self.assertNotIn("latitude", serialized)
        self.assertNotIn("longitude", serialized)

    def test_invalid_assumptions_fail_even_without_candidates(self):
        facts = {"species_id": "00000000-0000-0000-0000-000000000001"}
        for gain, baseline in [(float("nan"), None), (0, None), (5, 101), (True, 50)]:
            with self.assertRaises(ValueError):
                assess(self.pack, self.registry, facts, gain, baseline)
        self.pack["rules"].append(copy.deepcopy(self.pack["rules"][0]))
        with self.assertRaisesRegex(ValueError, "Duplicate"):
            assess(self.pack, self.registry, {"species_id": PIKE}, 5)
