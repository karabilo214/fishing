import copy
import unittest

from tools.bite_research.corpus_merge import apply_fishingsib_narrative_reviews, unit


def original():
    return unit(
        "fishingsib2026",
        "123",
        "angler_report",
        "Eurasia",
        "unknown",
        country="RU",
        context={
            "text_sha256": "text",
            "source_snapshots": ["asset"],
            "source_region": "declared region",
        },
    )


def review():
    return unit(
        "fishingsib2026",
        "123:manual_narrative_v1",
        "angling_report",
        "Unresolved",
        "unknown",
        outcomes={"reviewed_report_facts": {"total_count": 3}},
        context={
            "source_report_id": "123",
            "source_text_sha256": "text",
            "source_asset_sha256": "asset",
        },
        flags=["reviewed_partial_facts"],
    )


class FishingsibReviewMergeTests(unittest.TestCase):
    def test_review_attaches_to_original_without_another_report_or_promotion(self):
        rows = [original()]
        self.assertEqual(apply_fishingsib_narrative_reviews(rows, [review()]), 1)
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["unit_key"], "123")
        self.assertFalse(rows[0]["rate_ready"])
        self.assertEqual(rows[0]["target_taxa"], [])
        self.assertEqual(rows[0]["outcomes"]["reviewed_report_facts"]["total_count"], 3)

    def test_narrative_country_not_assessed_does_not_erase_declared_region(self):
        rows = [original()]
        apply_fishingsib_narrative_reviews(rows, [review()])
        self.assertEqual(rows[0]["country"], "RU")
        self.assertEqual(rows[0]["context"]["source_region"], "declared region")
        self.assertIn("preserve", rows[0]["context"]["manual_country_status"])

    def test_changed_source_or_unknown_report_fails_before_mutation(self):
        for field, value in (
            ("source_text_sha256", "wrong"),
            ("source_asset_sha256", "wrong"),
            ("source_report_id", "missing"),
        ):
            with self.subTest(field=field):
                rows = [original()]
                before = copy.deepcopy(rows)
                bad = review()
                bad["context"][field] = value
                with self.assertRaises(ValueError):
                    apply_fishingsib_narrative_reviews(rows, [bad])
                self.assertEqual(rows, before)

    def test_repeated_review_is_rejected_atomically(self):
        rows = [original()]
        before = copy.deepcopy(rows)
        with self.assertRaises(ValueError):
            apply_fishingsib_narrative_reviews(rows, [review(), review()])
        self.assertEqual(rows, before)
