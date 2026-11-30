"""Taxonomy review is archive-bound and never substitutes caught species for target intent."""

import copy
import json
import unittest

from tools.bite_research.corpus_merge import unit
from tools.bite_research.source_target_review import NOAA_REVIEW, apply_noaa_target_review


def row(codes, labels, **values):
    return unit(
        "noaa_mrip2024",
        "example-interview",
        "angling_session",
        "North America",
        "US:unresolved",
        context={"source_target_codes": codes, "source_target_labels": labels},
        **values,
    )


class SourceTargetReviewTests(unittest.TestCase):
    def setUp(self):
        self.sha = json.loads(NOAA_REVIEW.read_text())["source_archive_sha256"]

    def test_explicit_codes_resolve_once_without_changing_effort_or_outcomes(self):
        record = row(
            ["noaa_sp_code:8835430101", "noaa_sp_code:8835430101"],
            ["SCUP", None],
            effort=2.5,
            rate_ready=True,
            outcomes={"reported_catch": 0},
        )
        audit = apply_noaa_target_review([record], self.sha)
        self.assertEqual(record["target_taxa"], ["Stenotomus chrysops"])
        self.assertEqual(audit["interviews_by_reviewed_target"], {"Stenotomus chrysops": 1})
        self.assertEqual(record["effort"], 2.5)
        self.assertTrue(record["rate_ready"])
        self.assertEqual(record["outcomes"], {"reported_catch": 0})
        self.assertEqual(apply_noaa_target_review([record], self.sha), audit)

    def test_bycatch_does_not_resolve_unknown_target(self):
        record = row(["unknown"], ["PORGY FAMILY"], outcomes={"Stenotomus chrysops": 12})
        audit = apply_noaa_target_review([record], self.sha)
        self.assertEqual(record["target_taxa"], [])
        self.assertEqual(audit["interviews_by_unreviewed_target_code"], {"unknown": 1})
        self.assertFalse(record["rate_ready"])

    def test_label_conflict_and_bad_alignment_keep_observation_without_forcing_taxonomy(self):
        conflict = row(["8835430101"], ["TAUTOG"])
        unaligned = row(["8839010101"], [])
        audit = apply_noaa_target_review([conflict, unaligned], self.sha)
        self.assertEqual(audit["code_label_conflicts_or_alignment_failures"], 2)
        self.assertTrue(all(r["target_taxa"] == [] for r in [conflict, unaligned]))
        self.assertIn("target_review_code_label_conflict", conflict["flags"])
        self.assertIn("target_review_code_label_alignment_unresolved", unaligned["flags"])

    def test_wrong_archive_fails_before_mutation_and_other_sources_are_untouched(self):
        record = row(["8839010101"], ["TAUTOG"])
        original = copy.deepcopy(record)
        with self.assertRaises(ValueError):
            apply_noaa_target_review([record], "different")
        self.assertEqual(record, original)
        record["source_id"] = "other"
        original = copy.deepcopy(record)
        apply_noaa_target_review([record], self.sha)
        self.assertEqual(record, original)
