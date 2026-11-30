"""Failure guards around manually reviewed narrative and structured context."""

import unittest
from unittest.mock import patch

from tools.bite_research.fishingsib_narrative_review import digest_fields, validate


class ReviewTests(unittest.TestCase):
    def fixture(self, **facts):
        return dict(
            report_id="1",
            text_sha256="body",
            structured_fields_sha256=digest_fields({"time": "09-12"}),
            facts=dict(scope="author", **facts),
        )

    def run_review(self, review, body="body", fields=None):
        with (
            patch(
                "tools.bite_research.fishingsib_narrative_review.narratives",
                return_value={"1": {"text_sha256": body}},
            ),
            patch(
                "tools.bite_research.fishingsib_narrative_review.parse_reports",
                return_value=[dict(report_id="1", fields=fields or {"time": "09-12"})],
            ),
        ):
            return validate("ignored", review)

    def test_body_and_structured_mutations_fail(self):
        with self.assertRaises(ValueError):
            self.run_review(self.fixture(), body="changed")
        with self.assertRaises(ValueError):
            self.run_review(self.fixture(), fields={"time": "10-12"})

    def test_partial_and_retained_numbers_do_not_become_total(self):
        facts = self.run_review(
            self.fixture(
                retained_count=8,
                stages=[dict(count=3)],
                catches=[dict(source_label="сорога", count=None)],
            )
        )
        self.assertNotIn("total_count", facts)
        self.assertNotIn("scientific_taxon", facts["catches"][0])

    def test_whole_zero_conflict_fails(self):
        with self.assertRaises(ValueError):
            self.run_review(self.fixture(total_count=0, catches=[dict(count=1)]))

    def test_actor_unknown_remains_unknown(self):
        review = self.fixture()
        review["facts"]["scope"] = "unknown"
        self.assertEqual(self.run_review(review)["scope"], "unknown")


if __name__ == "__main__":
    unittest.main()
