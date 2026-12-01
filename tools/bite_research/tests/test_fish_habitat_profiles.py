"""Habitat flags are data, not invented local occurrence or activity weights."""

import unittest

from tools.bite_research.fish_habitat_profiles import profile


class HabitatProfileTests(unittest.TestCase):
    def test_marine_only_or_unknown_freshwater_species_are_not_admission_profiles(self):
        for value in [False, None]:
            self.assertIsNone(profile({"environment": {"freshwater": {"value": value}}}, []))

    def test_actual_habitat_flags_and_migration_are_retained(self):
        payload = {
            "environment": {"freshwater": {"value": True}, "marine": {"value": True}},
            "biological_traits": [
                {"source_field": "AnaCat", "source_value": "catadromous"},
            ],
        }
        value = profile(
            payload,
            [
                {"SpecCode": 785, "Lakes": -1, "Stream": -1, "HabitatsRef": 4887},
            ],
        )
        self.assertTrue(value["lakes"])
        self.assertTrue(value["streams"])
        self.assertEqual(value["migration"], ["catadromous"])

    def test_no_ecology_is_not_turned_into_positive_compatibility(self):
        value = profile({"environment": {"freshwater": {"value": True}}}, [])
        self.assertIsNone(value["lakes"])
        self.assertIsNone(value["streams"])
