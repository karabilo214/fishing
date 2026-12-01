"""Admission data keeps exact source identity and separates scope from local evidence."""

import json
import unittest
from pathlib import Path

from tools.geodata.fish_geography import eligible

ROOT = Path(__file__).resolve().parents[3]


class GeographicListsTests(unittest.TestCase):
    def test_only_present_freshwater_populations_enter_country_lists(self):
        row = {"CurrentPresence": "present", "Status": "native", "Freshwater": 1}
        self.assertTrue(eligible(row))
        self.assertTrue(eligible({**row, "Status": "introduced"}))
        for key, value in [
            ("CurrentPresence", "possible"),
            ("CurrentPresence", "absent"),
            ("Status", "questionable"),
            ("Status", "extirpated"),
            ("Status", "not established"),
            ("Freshwater", 0),
        ]:
            self.assertFalse(eligible({**row, key: value}), (key, value))

    def test_source_table_retains_uncertainty_and_historical_absence(self):
        reviewed = json.loads((ROOT / "tools/geodata/fish_geography_rivers.json").read_text())
        exported = json.loads((ROOT / "backend/resources/data/fish_geography.json").read_text())
        self.assertEqual(len(exported["countries"]), 232)
        self.assertIn("Esox lucius", exported["countries"]["UA"]["species"])
        river = next(r for r in exported["rivers"] if r["id"] == "ua-inhulets")
        self.assertEqual(len(river["species"]), 30)
        labels = json.loads((ROOT / "mobile/assets/models/fish_names.json").read_text())["names"]
        self.assertTrue(all(labels.get(name, {}).get("ru") for name in river["species"]))
        self.assertIn("Leuciscus aspius", river["species"])
        self.assertEqual(river["species"]["Leuciscus aspius"]["reported_name"], "Aspius aspius")
        for name in [
            "Cottus gobio",
            "Sander volgensis",
            "Atherina",
            "Petroleuciscus borysthenicus",
            "Eudontomyzon mariae",
            "Carassius carassius",
        ]:
            self.assertNotIn(name, river["species"])
        self.assertTrue(any(r.get("uncertain_identification") for r in reviewed["rows"]))
        self.assertEqual(river["source"]["observation_year"], 2020)
