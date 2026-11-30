"""NPS survey identities, boat effort, QA flags and non-fishing sentinels remain explicit."""

import unittest

from tools.bite_research.corpus_merge import unit
from tools.bite_research.everglades import source_flags, units


def row(**values):
    return {
        "interviewLocation": "Ramp",
        "eventDate": "2024-04-15",
        "interviewNumber": "1",
        "numPeople": "3",
        "hoursFished": "2",
        "areaFished": "1A",
        "interviewTime": "15",
        "hoursTrip": "3",
        "fishingPartyComposition": "1",
        "scientificName_pref": "Unidentified species",
        "scientificName_catch": "Cynoscion nebulosus",
        "individualCount": "2",
        "disposition": "released",
        **values,
    }


def run(rows, flags=None):
    audit = {}
    records = list(units(rows, flags or {}, unit, audit))
    return records, audit


class EvergladesTests(unittest.TestCase):
    def test_species_and_fates_in_one_survey_do_not_multiply_effort(self):
        records, audit = run([row(), row(disposition="harvested", individualCount="1")])
        self.assertEqual(len(records), 1)
        self.assertEqual(records[0]["effort"], 7200)
        self.assertEqual(records[0]["effort_unit"], "boat_seconds")
        self.assertEqual(records[0]["outcomes"]["Cynoscion nebulosus"]["count"], 3)
        self.assertEqual(audit["source_catch_rows"], 2)
        self.assertEqual(audit["source_survey_key_groups"], 1)

    def test_no_fish_and_did_not_fish_are_different_units(self):
        records, audit = run(
            [
                row(scientificName_catch="No fish caught", individualCount="0"),
                row(
                    interviewNumber="2",
                    scientificName_catch="Did not fish",
                    individualCount="0",
                    hoursFished="0",
                ),
            ]
        )
        self.assertTrue(records[0]["rate_ready"])
        self.assertEqual(records[1]["kind"], "non_fishing_survey")
        self.assertFalse(records[1]["rate_ready"])
        self.assertEqual(audit["rate_ready_zero_boat_surveys"], 1)

    def test_source_identity_conflict_is_retained_but_not_rate_ready(self):
        records, audit = run([row(), row(hoursFished="4")])
        self.assertEqual(len(records), 1)
        self.assertFalse(records[0]["rate_ready"])
        self.assertEqual(audit["conflicting_survey_groups"], 1)
        self.assertEqual(
            records[0]["context"]["source_trip_context_conflicts"]["hoursFished"], ["2", "4"]
        )

    def test_irrelevant_source_covariate_flag_does_not_remove_catch_effort(self):
        flags = source_flags(
            [{**row(), "flagDescription": "Party composition should be 0; 1; 2; 3; or 4"}]
        )
        records, _ = run([row()], flags)
        self.assertTrue(records[0]["rate_ready"])
        self.assertEqual(len(records[0]["context"]["source_quality_flags"]), 1)

    def test_effort_or_unknown_source_flags_block_rate_without_losing_record(self):
        for description in ("Hours fishing should be <= trip hours", "Unknown new source flag"):
            flags = source_flags([{**row(), "flagDescription": description}])
            records, _ = run([row()], flags)
            self.assertEqual(len(records), 1)
            self.assertFalse(records[0]["rate_ready"])

    def test_positive_no_fish_sentinel_count_cannot_be_rate_ready(self):
        records, _ = run([row(scientificName_catch="No fish caught", individualCount="5")])
        self.assertFalse(records[0]["rate_ready"])
        self.assertIn("no_fish_sentinel_conflicts_with_catches", records[0]["flags"])

    def test_invalid_count_and_date_stay_unknown_not_ready(self):
        records, _ = run([row(individualCount="NA", eventDate="unknown")])
        self.assertFalse(records[0]["rate_ready"])
        self.assertIsNone(records[0]["local_date"])
        self.assertIsNone(
            records[0]["outcomes"]["source-assemblage:all_reported_organisms"]["count"]
        )

    def test_noncontiguous_source_keys_and_orphan_flags_fail(self):
        with self.assertRaisesRegex(ValueError, "not contiguous"):
            run([row(), row(interviewNumber="2"), row()])
        flags = source_flags(
            [{**row(interviewNumber="absent"), "flagDescription": "Check interview time"}]
        )
        with self.assertRaisesRegex(ValueError, "no source survey key"):
            run([row()], flags)

    def test_non_fish_taxon_and_private_fields_are_not_misrepresented(self):
        records, _ = run(
            [
                row(
                    scientificName_catch="Callinectes sapidus",
                    anglerResidence="PRIVATE",
                    interviewer="PRIVATE",
                )
            ]
        )
        self.assertIn("Callinectes sapidus", records[0]["outcomes"])
        self.assertNotIn("PRIVATE", str(records))
        self.assertEqual(records[0]["target_taxa"], [])
