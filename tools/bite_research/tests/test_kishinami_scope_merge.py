import copy
import unittest

from tools.bite_research.corpus_merge import apply_kishinami_scope_reviews, unit


class KishinamiScopeMergeTests(unittest.TestCase):
    def fixture(self):
        row = unit(
            "kishinami_target_reports",
            "1",
            "angling_report",
            "Unresolved",
            "unknown",
            context={"candidate_preparation": {"source_sha256": "raw"}},
        )
        review = {
            "report_id": "1",
            "source_asset": {"sha256": "raw"},
            "count_scope": "unknown_multiple_named_anglers",
            "source_quantity": 32,
        }
        return row, review

    def test_scope_overlay_never_adds_a_session_or_divides_quantity(self):
        row, review = self.fixture()
        rows = [row]
        self.assertEqual(apply_kishinami_scope_reviews(rows, [review]), 1)
        self.assertEqual(len(rows), 1)
        self.assertEqual(row["context"]["scope_review"]["source_quantity"], 32)
        self.assertFalse(row["rate_ready"])
        self.assertEqual(row["target_taxa"], [])
        self.assertIsNone(row["country"])

    def test_bad_source_sha_fails_without_mutation(self):
        row, review = self.fixture()
        before = copy.deepcopy(row)
        review["source_asset"]["sha256"] = "wrong"
        with self.assertRaises(ValueError):
            apply_kishinami_scope_reviews([row], [review])
        self.assertEqual(row, before)

    def test_repeated_or_missing_source_report_fails_atomically(self):
        for mode in ("repeated", "missing"):
            with self.subTest(mode=mode):
                row, review = self.fixture()
                before = copy.deepcopy(row)
                if mode == "missing":
                    review["report_id"] = "absent"
                with self.assertRaises(ValueError):
                    apply_kishinami_scope_reviews(
                        [row], [review, review] if mode == "repeated" else [review]
                    )
                self.assertEqual(row, before)
