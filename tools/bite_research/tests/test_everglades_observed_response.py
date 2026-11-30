import copy
import unittest

from tools.bite_research.corpus_merge import unit
from tools.bite_research.everglades import units
from tools.bite_research.everglades_observed_response import response
from tools.bite_research.tests.test_everglades import row


def view(rows, profiles=None):
    record = list(units(rows, {}, unit, {}))[0]
    return response(rows, record, profiles or {"Mugil cephalus": "herbivores"})


class ResponseTests(unittest.TestCase):
    def test_caught_is_not_target_or_complete_guild(self):
        r = view([row(scientificName_catch="Mugil cephalus", individualCount="2")])
        self.assertEqual(r["directed_target_taxa"], [])
        self.assertIsNone(r["directed_target_group"])
        self.assertEqual(
            r["positive_observed_guild_lower_bounds"]["herbivores"]["reported_count_lower_bound"], 2
        )
        self.assertFalse(r["catch_frame_complete"])
        self.assertFalse(r["absent_guild_zero_imputation"])
        self.assertTrue(r["source_preference_unresolved"])

    def test_retained_released_once_and_unknown_taxa_preserved(self):
        r = view(
            [
                row(scientificName_catch="Mugil cephalus", individualCount="2"),
                row(
                    scientificName_catch="Mugil cephalus",
                    individualCount="1",
                    disposition="harvested",
                ),
                row(scientificName_catch="Unidentified species", individualCount="3"),
            ]
        )
        self.assertEqual(
            r["positive_observed_guild_lower_bounds"]["herbivores"]["reported_count_lower_bound"], 3
        )
        self.assertEqual(r["reported_effort"], 7200)
        self.assertEqual(r["unmapped_positive_taxa"], ["Unidentified species"])

    def test_explicit_no_fish_separate_nonfishing_and_missing(self):
        r = view([row(scientificName_catch="No fish caught", individualCount="0")])
        self.assertTrue(r["source_all_fish_no_catch"])
        self.assertTrue(r["source_response_effort_usable"])
        self.assertEqual(r["positive_observed_guild_lower_bounds"], {})
        r = view([row(scientificName_catch="Did not fish", individualCount="0", hoursFished="0")])
        self.assertTrue(r["non_fishing"])
        self.assertFalse(r["source_all_fish_no_catch"])
        self.assertFalse(r["source_response_effort_usable"])
        self.assertFalse(view([row(individualCount="NA")])["source_all_fish_no_catch"])

    def test_zero_species_row_not_no_catch_frame(self):
        self.assertFalse(view([row(individualCount="0")])["source_all_fish_no_catch"])

    def test_identity_and_input_preservation(self):
        raw = [row()]
        record = list(units(raw, {}, unit, {}))[0]
        old = copy.deepcopy(record)
        response(raw, record, {})
        self.assertEqual(record, old)
        record["unit_key"] = "wrong"
        with self.assertRaises(ValueError):
            response(raw, record, {})


if __name__ == "__main__":
    unittest.main()
