"""Preserve survey semantics, PDF overlap and incomplete creel observations."""

import csv
import io
import tempfile
import unittest
import zipfile
from pathlib import Path

from tools.bite_research.corpus_merge import unit
from tools.bite_research.field_surveys import german_units, oldman_units


def creel(index=1, count="1", hours="2", complete="Y", species="WSCT", fish="3"):
    return f" {index} 2018-06-18 {count} {hours} {complete} PRIVATE RESIDENCE {species} {fish}\n"


class CreelTests(unittest.TestCase):
    def test_partial_and_na_rows_retained_without_zero_or_personal_data(self):
        rows = list(
            oldman_units("Appendix 2.\n" + creel(complete="N", species="NA", fish="NA"), unit)
        )
        self.assertEqual(len(rows), 1)
        row = rows[0]
        self.assertEqual(row["outcomes"], {})
        self.assertIsNone(row["effort"])
        self.assertFalse(row["rate_ready"])
        self.assertIn("incomplete_trip", row["flags"])
        self.assertNotIn("PRIVATE", str(row))
        self.assertEqual(row["context"]["reported_trip_hours"], 2)

    def test_saa_row_is_not_a_new_angler_or_imputed_effort(self):
        text = "Appendix 3.\n" + creel() + creel(2, "SAA", "NA", "NA", "BLTR", "1")
        rows = list(oldman_units(text, unit))
        self.assertEqual(len(rows), 2)
        self.assertIsNone(rows[1]["context"]["reported_trip_hours"])
        self.assertIn("species_continuation_link_unresolved", rows[1]["flags"])

    def test_duplicate_page_overlap_is_deduplicated_with_provenance(self):
        text = "Appendix 2.\n" + creel() + "\fAppendix 2. cont.\n" + creel()
        rows = list(oldman_units(text, unit))
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["context"]["pdf_pages"], [1, 2])

    def test_conflicting_duplicate_is_rejected(self):
        with self.assertRaisesRegex(ValueError, "Conflicting"):
            list(
                oldman_units("Appendix 2.\n" + creel() + "\fAppendix 2.\n" + creel(fish="4"), unit)
            )

    def test_same_row_number_in_another_reach_is_distinct(self):
        rows = list(oldman_units("Appendix 2.\n" + creel() + "\fAppendix 3.\n" + creel(), unit))
        self.assertEqual(len(rows), 2)
        self.assertNotEqual(rows[0]["waterbody_key"], rows[1]["waterbody_key"])

    def test_malformed_table_row_fails_instead_of_silent_loss(self):
        with self.assertRaisesRegex(ValueError, "Unparsed"):
            list(oldman_units("Appendix 2.\n 1 2018-06-18 BROKEN", unit))


class PopulationTests(unittest.TestCase):
    def archive(self, path, *, count="0", latitude="invalid", measurements=True):
        row = {
            "id": "o1",
            "individualCount": count,
            "decimalLatitude": latitude,
            "decimalLongitude": "10",
            "locationID": "site1",
            "eventDate": "2008-08-21",
            "scientificName": "Rutilus rutilus (Linnaeus, 1758)",
            "eventID": "occurrence-event1",
            "occurrenceStatus": "present",
            "habitat": "river",
            "samplingProtocol": "electrofishing",
            "locality": "Station",
            "geodeticDatum": "WGS84",
        }

        def table(rows, names):
            output = io.StringIO()
            writer = csv.DictWriter(output, names, delimiter="\t")
            writer.writeheader()
            writer.writerows(rows)
            return output.getvalue()

        with zipfile.ZipFile(path, "w") as z:
            z.writestr("occurrence.txt", table([row], list(row)))
            m = {
                "id": "o1",
                "measurementType": "sampling length",
                "measurementValue": "100",
                "measurementUnit": "m",
            }
            z.writestr("measurementorfacts.txt", table([m] if measurements else [], list(m)))

    def test_publisher_zero_and_status_contradiction_are_explicit(self):
        with tempfile.TemporaryDirectory() as tmp:
            p = Path(tmp) / "fixture.zip"
            self.archive(p)
            row = list(german_units(p, unit))[0]
        self.assertEqual(next(iter(row["outcomes"].values()))["survey_count"], 0)
        self.assertIn("publisher_completed_zero_not_direct_absence", row["flags"])
        self.assertFalse(row["rate_ready"])
        self.assertIsNone(row["effort"])
        self.assertIsNone(row["context"]["source_coordinates"]["latitude"])
        self.assertEqual(row["context"]["measurements"][0]["measurementUnit"], "m")

    def test_missing_count_and_effort_do_not_discard_observation(self):
        with tempfile.TemporaryDirectory() as tmp:
            p = Path(tmp) / "fixture.zip"
            self.archive(p, count="", measurements=False)
            row = list(german_units(p, unit))[0]
        self.assertIsNone(next(iter(row["outcomes"].values()))["survey_count"])
        self.assertEqual(row["context"]["measurements"], [])

    def test_negative_population_count_is_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            p = Path(tmp) / "fixture.zip"
            self.archive(p, count="-1")
            with self.assertRaisesRegex(ValueError, "Invalid population"):
                list(german_units(p, unit))
