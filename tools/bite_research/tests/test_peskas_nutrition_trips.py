"""A real landing record is not an individual targeted angling session."""

import unittest

from tools.bite_research.peskas_nutrition_trips import normalize, source_day


def record(**changes):
    return {
        "landing_id": "PRIVATE-ID",
        "gear_type": "hand line",
        "trip_duration": 2,
        "n_fishers": 3,
        "weight": 10.5,
        "habitat": "Reef",
        "reporting_region": "Dili",
        "landing_date": 17532,
        "person_name": "PRIVATE",
        **changes,
    }


def factory(source, key, kind, region, waterbody, **values):
    return {
        "source_id": source,
        "unit_key": key,
        "kind": kind,
        "region": region,
        "waterbody_key": waterbody,
        **values,
    }


class PeskasTests(unittest.TestCase):
    def test_one_landing_is_one_report_not_party_size_many_sessions(self):
        rows = normalize([record()], factory)
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["context"]["source_number_of_fishers"], 3)
        self.assertEqual(rows[0]["effort"], 2)
        self.assertFalse(rows[0]["rate_ready"])

    def test_derived_weight_never_becomes_fish_count_or_target(self):
        row = normalize([record()], factory)[0]
        self.assertEqual(row["target_taxa"], [])
        self.assertNotIn("count", str(row["outcomes"]))
        self.assertEqual(row["context"]["source_derived_weight"], 10.5)

    def test_unknown_duration_not_zero_effort(self):
        row = normalize([record(trip_duration=float("nan"))], factory)[0]
        self.assertIsNone(row["effort"])

    def test_invalid_party_size_not_one_angler(self):
        row = normalize([record(n_fishers=0)], factory)[0]
        self.assertIn("positive_party_size_unavailable", row["flags"])

    def test_net_not_relabelled_natural_bite(self):
        row = normalize([record(gear_type="gill net")], factory)[0]
        self.assertFalse(row["context"]["handline_candidate"])

    def test_duplicate_landing_key_fails(self):
        with self.assertRaises(ValueError):
            normalize([record(), record()], factory)

    def test_personal_fields_never_exported(self):
        row = normalize([record()], factory)[0]
        self.assertNotIn("PRIVATE", str(row))

    def test_source_date_never_invented_from_fraction_or_invalid(self):
        self.assertEqual(source_day(17532), "2018-01-01")
        self.assertIsNone(source_day(17532.5))
        self.assertIsNone(source_day(None))


if __name__ == "__main__":
    unittest.main()
