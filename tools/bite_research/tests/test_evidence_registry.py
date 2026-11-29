"""Evidence is revision-bound and cannot become an executable index release."""

import copy
import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.evidence_registry import build, validate
from tools.bite_research.knowledge import compile_reviewed


def plan(checksum):
    return {
        "format": "fishtactix.evidence-registry-plan/v1",
        "version": "0.1.0",
        "artifacts": {"study.json": checksum},
        "entries": [
            {
                "id": "sample",
                "species_id": "43f63685-68c0-5df2-9a77-e56d42d82765",
                "scientific_name": "Esox lucius",
                "factor": "density",
                "outcome": "angling_catch_rate",
                "direction": "increase",
                "disposition": "contextual_candidate",
                "scope": {"country": "FI"},
                "conclusion": "Contextual association.",
                "limitations": ["Limited to source lakes."],
                "next_requirement": "Review scale mapping.",
                "evidence": [{"artifact": "study.json", "selector": ["metrics", 0, "coefficient"]}],
            }
        ],
    }


class EvidenceRegistryTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.source = self.root / "study.json"
        self.source.write_text(
            json.dumps({"dataset_doi": "example", "metrics": [{"coefficient": 0.5}]})
        )
        self.plan = plan(hashlib.sha256(self.source.read_bytes()).hexdigest())

    def tearDown(self):
        self.tmp.cleanup()

    def bundle(self):
        return build(self.plan, self.root, self.root / "unused.json")

    def test_deterministic_compact_metric_keeps_provenance(self):
        before = self.source.read_bytes()
        first = self.bundle()
        self.assertEqual(first, self.bundle())
        self.assertEqual(self.source.read_bytes(), before)
        self.assertEqual(first["entries"][0]["evidence"][0]["value"], 0.5)
        self.assertEqual(len(first["plan_sha256"]), 64)
        self.assertIsNone(first["entries"][0]["index_delta"])

    def test_report_change_requires_new_review(self):
        self.source.write_text('{"metrics":[{"coefficient":1.0}]}')
        with self.assertRaisesRegex(ValueError, "review required"):
            self.bundle()

    def test_selector_must_exist(self):
        self.plan["entries"][0]["evidence"][0]["selector"] = ["missing"]
        with self.assertRaisesRegex(ValueError, "selector"):
            self.bundle()

    def test_duplicates_and_missing_scope_are_rejected(self):
        bundle = self.bundle()
        duplicate = copy.deepcopy(bundle)
        duplicate["entries"] *= 2
        with self.assertRaisesRegex(ValueError, "Duplicate"):
            validate(duplicate)
        bundle["entries"][0]["scope"] = {}
        with self.assertRaisesRegex(ValueError, "Scope"):
            validate(bundle)

    def test_activation_and_numeric_delta_are_rejected(self):
        for field, value in [("index_delta", 5), ("eligible_for_index", True)]:
            bundle = self.bundle()
            bundle["entries"][0][field] = value
            with self.assertRaisesRegex(ValueError, "index deltas"):
                validate(bundle)
        bundle = self.bundle()
        bundle["eligible_for_index"] = True
        with self.assertRaisesRegex(ValueError, "activate"):
            validate(bundle)

    def test_index_compiler_rejects_research_registry_format(self):
        with self.assertRaisesRegex(ValueError, "Only knowledge-review"):
            compile_reviewed(self.bundle(), [], "0.1.0")

    def test_unsafe_source_names_and_unknown_provenance_are_rejected(self):
        self.plan["artifacts"] = {"../study.json": "0" * 64}
        with self.assertRaisesRegex(ValueError, "Unsafe"):
            self.bundle()
        self.plan = plan(hashlib.sha256(self.source.read_bytes()).hexdigest())
        self.plan["entries"][0]["evidence"][0]["artifact"] = "unknown.json"
        with self.assertRaises(ValueError):
            self.bundle()
