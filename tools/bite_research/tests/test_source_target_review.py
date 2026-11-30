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

    def test_new_mixed_profiles_require_exact_targets_not_bycatch_or_unknown_catfish(self):
        profiles = json.loads(NOAA_REVIEW.with_name("feeding_profiles.json").read_text())[
            "profiles"
        ]
        for code, label, name in [
            ("8777020102", "BLUE CATFISH", "Ictalurus furcatus"),
            ("8835430201", "PINFISH", "Lagodon rhomboides"),
        ]:
            with self.subTest(code=code):
                record = row(
                    [code], [label], effort=2, rate_ready=True, outcomes={"reported_catch": 0}
                )
                before = copy.deepcopy(record)
                apply_noaa_target_review([record], self.sha)
                self.assertEqual(record["target_taxa"], [name])
                self.assertEqual(record["effort"], before["effort"])
                self.assertEqual(record["outcomes"], before["outcomes"])
                profile = next(p for p in profiles if p["scientific_name"] == name)
                self.assertEqual(profile["group"], "mixed_feeders")
                self.assertEqual(profile["status"], "reviewed_typical_profile")
                self.assertNotIn("life_stage", record["context"])
        record = row([], [], outcomes={"Ictalurus furcatus": {"count": 2}})
        apply_noaa_target_review([record], self.sha)
        self.assertEqual(record["target_taxa"], [])

    def test_exact_striped_bass_adds_diversity_without_assigning_hybrids_or_fish_age(self):
        record = row(
            ["8835020102"],
            ["STRIPED BASS"],
            effort=2,
            rate_ready=True,
            outcomes={"reported_catch": 0},
        )
        apply_noaa_target_review([record], self.sha)
        self.assertEqual(record["target_taxa"], ["Morone saxatilis"])
        self.assertEqual(record["effort"], 2)
        self.assertEqual(record["outcomes"], {"reported_catch": 0})
        self.assertNotIn("life_stage", record["context"])
        profiles = json.loads(NOAA_REVIEW.with_name("feeding_profiles.json").read_text())[
            "profiles"
        ]
        profile = next(p for p in profiles if p["scientific_name"] == "Morone saxatilis")
        self.assertEqual(profile["group"], "piscivores")
        hybrid = row(["8835020103"], ["HYBRID STRIPED BASS"])
        apply_noaa_target_review([hybrid], self.sha)
        self.assertEqual(hybrid["target_taxa"], [])
        bycatch = row([], [], outcomes={"Morone saxatilis": {"count": 5}})
        apply_noaa_target_review([bycatch], self.sha)
        self.assertEqual(bycatch["target_taxa"], [])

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

    def test_exact_atlantic_herring_target_keeps_zero_and_uses_plankton_profile(self):
        record = row(
            ["noaa_sp_code:8747010201"],
            ["ATLANTIC HERRING"],
            effort=7200,
            rate_ready=True,
            outcomes={"reported_catch": 0},
        )
        apply_noaa_target_review([record], self.sha)
        self.assertEqual(record["target_taxa"], ["Clupea harengus"])
        self.assertEqual(record["outcomes"], {"reported_catch": 0})
        self.assertEqual(record["effort"], 7200)
        profiles = json.loads(NOAA_REVIEW.with_name("feeding_profiles.json").read_text())[
            "profiles"
        ]
        found = [p for p in profiles if p["scientific_name"] == "Clupea harengus"]
        self.assertEqual(len(found), 1)
        self.assertEqual(found[0]["group"], "planktivores")
        self.assertEqual(found[0]["status"], "reviewed_typical_profile")

    def test_exact_channel_and_carp_targets_use_reviewed_mixed_profiles(self):
        cases = [
            ("8777020105", "CHANNEL CATFISH", "Ictalurus punctatus"),
            ("8776010101", "COMMON CARP", "Cyprinus carpio"),
        ]
        profiles = json.loads(NOAA_REVIEW.with_name("feeding_profiles.json").read_text())[
            "profiles"
        ]
        for code, label, name in cases:
            with self.subTest(code=code):
                record = row(
                    [code], [label], effort=3600, rate_ready=True, outcomes={"reported_catch": 0}
                )
                apply_noaa_target_review([record], self.sha)
                self.assertEqual(record["target_taxa"], [name])
                self.assertEqual(record["effort"], 3600)
                self.assertEqual(record["outcomes"], {"reported_catch": 0})
                profile = next(p for p in profiles if p["scientific_name"] == name)
                self.assertEqual(profile["group"], "mixed_feeders")
                self.assertEqual(profile["status"], "reviewed_typical_profile")

    def test_other_catfish_and_carp_bycatch_do_not_resolve_target(self):
        records = [
            row(["8777020104"], ["BLUE CATFISH"]),
            row(["unknown"], ["UNIDENTIFIED CATFISH"]),
            row(["unknown"], ["ANYTHING"], outcomes={"Cyprinus carpio": 3}),
        ]
        apply_noaa_target_review(records, self.sha)
        self.assertTrue(all(r["target_taxa"] == [] for r in records))

    def test_exact_surgeonfish_targets_are_typical_herbivores_without_stage_inference(self):
        profiles = json.loads(NOAA_REVIEW.with_name("feeding_profiles.json").read_text())[
            "profiles"
        ]
        cases = [
            ("8849010108", "EYESTRIPED SURGEONFISH", "Acanthurus dussumieri"),
            ("8849010118", "CONVICT TANG", "Acanthurus triostegus"),
        ]
        for code, label, name in cases:
            with self.subTest(code=code):
                record = row(
                    [code], [label], effort=3600, rate_ready=True, outcomes={"reported_catch": 0}
                )
                apply_noaa_target_review([record], self.sha)
                self.assertEqual(record["target_taxa"], [name])
                profile = next(p for p in profiles if p["scientific_name"] == name)
                self.assertEqual(profile["group"], "herbivores")
                self.assertEqual(profile["status"], "reviewed_typical_profile")
                self.assertNotIn("life_stage", record["context"])
                self.assertEqual(record["outcomes"], {"reported_catch": 0})
        generic = row(["8849010000"], ["SURGEONFISH FAMILY"])
        apply_noaa_target_review([generic], self.sha)
        self.assertEqual(generic["target_taxa"], [])

    def test_mackerel_and_mullet_typical_profiles_are_not_exclusive_diet_claims(self):
        cases = [
            ("8850030302", "ATLANTIC MACKEREL", "Scomber scombrus", "planktivores"),
            ("8836010101", "STRIPED MULLET", "Mugil cephalus", "herbivores"),
            ("8836010102", "WHITE MULLET", "Mugil curema", "herbivores"),
        ]
        profiles = json.loads(NOAA_REVIEW.with_name("feeding_profiles.json").read_text())[
            "profiles"
        ]
        for code, label, name, group in cases:
            with self.subTest(code=code):
                record = row(
                    [code], [label], effort=2, rate_ready=True, outcomes={"reported_catch": 0}
                )
                apply_noaa_target_review([record], self.sha)
                self.assertEqual(record["target_taxa"], [name])
                self.assertEqual(record["effort"], 2)
                self.assertEqual(record["outcomes"], {"reported_catch": 0})
                profile = next(p for p in profiles if p["scientific_name"] == name)
                self.assertEqual(profile["group"], group)
                self.assertEqual(profile["status"], "reviewed_typical_profile")
                self.assertNotIn("life_stage", record["context"])
        generic = row(["8836010000"], ["MULLET FAMILY"], outcomes={"Mugil cephalus": 2})
        apply_noaa_target_review([generic], self.sha)
        self.assertEqual(generic["target_taxa"], [])

    def test_herring_family_and_incidental_herring_do_not_resolve_target(self):
        family = row(["noaa_sp_code:8747010000"], ["HERRING FAMILY"])
        incidental = row(["unknown"], ["ANYTHING"], outcomes={"Clupea harengus": 5})
        apply_noaa_target_review([family, incidental], self.sha)
        self.assertEqual(family["target_taxa"], [])
        self.assertEqual(incidental["target_taxa"], [])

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
