"""Trip UUIDs, occurrence measurements and uncertain catch fields retain their meaning."""

import copy
import unittest

from tools.bite_research.belgium import units
from tools.bite_research.corpus_merge import unit

REPORT = "14812ea5-d595-4224-8eee-000b4c0520e3"


def fixture(zones=1, protocol="Boat angling", count="2"):
    events, occurrences, measurements = [], [], []
    for zone in range(zones):
        event = REPORT + f"_51.{zone}"
        occurrence = event + "_taxon_Retained"
        events.append(
            {
                "id": event,
                "eventID": event,
                "samplingProtocol": protocol,
                "eventDate": "2018-01-30T00:00:00",
                "country": "Belgium",
                "locality": f"zone {zone}",
                "decimalLatitude": "51.2",
                "decimalLongitude": "2.9",
                "coordinateUncertaintyInMeters": "30000",
            }
        )
        occurrences.append(
            {
                "id": event,
                "eventID": event,
                "occurrenceID": occurrence,
                "individualCount": count,
                "occurrenceStatus": "present",
                "scientificName": "Gadus morhua",
                "scientificNameID": "urn:taxon:cod",
            }
        )
        for kind, value, measure_unit, key in [
            ("SamplingEffortInMinutes", "240", "minutes", ""),
            ("BaitType", "Living bait", "not applicable", ""),
            ("catchCategory", "Retained", "not applicable", occurrence),
            ("individualCount", count, "dimensionless", occurrence),
            ("weight", "1.2", "kilograms", occurrence),
            ("length", "42", "centimetres", occurrence),
        ]:
            measurements.append(
                {
                    "id": event,
                    "occurrenceID": key,
                    "measurementType": kind,
                    "measurementValue": value,
                    "measurementUnit": measure_unit,
                }
            )
    return events, occurrences, measurements


class BelgiumTests(unittest.TestCase):
    def test_zones_do_not_multiply_catch_effort_or_sessions(self):
        rows, audit = units(*fixture(2), unit)
        self.assertEqual(len(rows), 1)
        row = rows[0]
        self.assertEqual(row["effort"], 14400)
        self.assertEqual(row["effort_unit"], "reported_trip_seconds")
        self.assertTrue(row["rate_ready"])
        self.assertEqual(row["target_taxa"], [])
        self.assertEqual(row["outcomes"]["source-taxon:Gadus morhua"]["count"], 2)
        self.assertEqual(row["outcomes"]["source-taxon:Gadus morhua"]["harvested_count"], 2)
        self.assertEqual(len(row["context"]["source_catch_details"]), 1)
        self.assertEqual(row["context"]["source_catch_details"][0]["length_m"], 0.42)
        self.assertNotIn("reference_location", row["context"])
        self.assertEqual(audit["multizone_report_clusters"], 1)
        self.assertEqual(audit["quota_added"], 0)

    def test_conflicting_zone_catches_are_retained_without_arbitrary_summing(self):
        events, occurrences, measures = fixture(2)
        occurrences[1]["individualCount"] = "3"
        for m in measures:
            if m["id"] == events[1]["id"] and m["measurementType"] == "individualCount":
                m["measurementValue"] = "3"
        rows, audit = units(events, occurrences, measures, unit)
        self.assertFalse(rows[0]["rate_ready"])
        self.assertIsNone(rows[0]["effort"])
        self.assertIsNone(rows[0]["local_date"])
        self.assertEqual(len(rows[0]["context"]["conflicting_zone_catch_versions"]), 2)
        self.assertEqual(audit["conflicting_report_clusters"], 1)

    def test_nets_and_shrimp_methods_are_not_rod_angling_sessions(self):
        rows, audit = units(*fixture(protocol="Trawling boat"), unit)
        self.assertEqual(rows[0]["kind"], "non_angling_recreational_report")
        self.assertFalse(rows[0]["rate_ready"])
        self.assertEqual(audit["angling_reports"], 0)

    def test_missing_count_keeps_mass_and_does_not_become_zero(self):
        rows, _ = units(*fixture(count=""), unit)
        outcome = rows[0]["outcomes"]["source-taxon:Gadus morhua"]
        self.assertIsNone(outcome["count"])
        self.assertEqual(outcome["reported_mass_kg"], 1.2)
        self.assertFalse(rows[0]["rate_ready"])

    def test_count_core_extension_disagreement_and_duplicate_measurement_fail(self):
        events, occurrences, measures = fixture()
        bad = copy.deepcopy(measures)
        next(m for m in bad if m["measurementType"] == "individualCount")["measurementValue"] = "9"
        with self.assertRaises(ValueError):
            units(events, occurrences, bad, unit)
        bad = copy.deepcopy(measures)
        bad.append({**bad[0], "measurementValue": "1"})
        with self.assertRaises(ValueError):
            units(events, occurrences, bad, unit)

    def test_orphan_links_and_duplicate_occurrence_ids_fail(self):
        events, occurrences, measures = fixture()
        for changed in (
            [{**measures[0], "id": "missing"}],
            [{**measures[0], "occurrenceID": "missing"}],
        ):
            with self.assertRaises(ValueError):
                units(events, occurrences, changed, unit)
        with self.assertRaises(ValueError):
            units(events, occurrences + occurrences, measures, unit)

    def test_effort_units_and_unknown_measurements_require_review(self):
        events, occurrences, measures = fixture()
        bad = copy.deepcopy(measures)
        bad[0]["measurementUnit"] = "hours"
        rows, _ = units(events, occurrences, bad, unit)
        self.assertIsNone(rows[0]["effort"])
        self.assertFalse(rows[0]["rate_ready"])
        bad = copy.deepcopy(measures)
        bad.append({**bad[0], "measurementType": "Unexpected"})
        rows, _ = units(events, occurrences, bad, unit)
        self.assertFalse(rows[0]["rate_ready"])

    def test_release_categories_are_separate_from_retained(self):
        events, occurrences, measures = fixture()
        next(m for m in measures if m["measurementType"] == "catchCategory")["measurementValue"] = (
            "Released – undersized"
        )
        rows, _ = units(events, occurrences, measures, unit)
        outcome = rows[0]["outcomes"]["source-taxon:Gadus morhua"]
        self.assertEqual(outcome["released_count"], 2)
        self.assertEqual(outcome["harvested_count"], 0)


if __name__ == "__main__":
    unittest.main()
