import copy
import json
import unittest
from pathlib import Path

from tools.bite_research.carp_semantic_review import apply


class SemanticTests(unittest.TestCase):
    def setUp(self):
        self.review = json.loads(
            (Path(__file__).parents[1] / "carp_semantic_review_20261130.json").read_text()
        )
        self.rows = [
            {k: r[k] for k in ("source_id", "report_id", "source_sha256")}
            for r in self.review["records"]
        ]

    def test_atomic_conflict_and_original_untouched(self):
        self.rows[-1]["source_sha256"] = "wrong"
        old = copy.deepcopy(self.rows)
        with self.assertRaises(ValueError):
            apply(self.rows)
        self.assertEqual(self.rows, old)

    def test_no_duplicate_overlay(self):
        with self.assertRaises(ValueError):
            apply(apply(self.rows))

    def test_exact_and_lowerbounds_distinct(self):
        r = [x["context"]["carp_semantic_review"] for x in apply(self.rows)]
        self.assertEqual(len(r), 14)
        self.assertEqual(sum(x["principal_landed_carp_exact"] is not None for x in r), 3)
        self.assertEqual(sum(x["principal_landed_carp_exact"] == 0 for x in r), 1)
        self.assertEqual(r[0]["principal_landed_carp_exact"], 8)
        self.assertEqual(r[0]["companion_landed_components"][0]["count"], 3)
        self.assertEqual(r[5]["target_labels"], ["鯉", "ソウギョ"])
        self.assertIsNone(r[5]["principal_landed_carp_exact"])
        self.assertTrue(all(x["quota_eligible"] is False for x in r))

    def test_unrelated_record_unchanged(self):
        self.assertEqual(apply([{"source_id": "other"}]), [{"source_id": "other"}])


if __name__ == "__main__":
    unittest.main()
