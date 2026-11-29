"""Ice observations retain zeros, real elapsed minutes and measurement provenance."""

import hashlib
import io
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from tools.bite_research.perch_ice import clock_interval, fetch, normalize


def row():
    return {
        "A": "12.4.",
        "B": "10.40-14.07",
        "C": "Aitalampi",
        "D": "Fisher1",
        "E": "0",
        "F": "0",
        "H": "2",
        "I": "40",
        "J": "26.3",
        "K": "984.8",
        "L": "20.8",
        "M": "105",
    }


class PerchIceTests(unittest.TestCase):
    def test_clock_not_decimal_hours(self):
        self.assertEqual(clock_interval("10.40-14.07"), (640, 847))
        self.assertEqual(normalize(row(), 2)["effort_seconds"], 207 * 60)
        for value in ("14.07-10.40", "25.00-26.00", "10.70-14.00", "10:40-14:07"):
            with self.assertRaises(ValueError):
                clock_interval(value)

    def test_zero_and_units_are_preserved(self):
        result = normalize(row(), 2)
        self.assertEqual(result["catch_count"], 0)
        self.assertEqual(result["local_date"], "2021-04-12")
        self.assertAlmostEqual(result["oxygen_saturation_fraction"], 0.208)
        self.assertAlmostEqual(result["snow_thickness_m"], 0.02)
        self.assertAlmostEqual(result["ice_thickness_m"], 0.4)
        self.assertIsNone(result["timezone"])
        self.assertIsNone(result["population_level"])

    def test_proxy_conditions_do_not_become_measured_winter_values(self):
        for lake in ("Kangas-Piilo", "Pieni-Piilo"):
            result = normalize({**row(), "C": lake}, 3)
            self.assertEqual(result["oxygen_status"], "estimated_from_summer_regression")
            self.assertEqual(result["secchi_status"], "measured_summer_2020")
        self.assertEqual(normalize(row(), 2)["oxygen_status"], "measured_winter_bottom")

    def test_missing_fractional_negative_catches_are_not_zero(self):
        for value in ("", "nan", "-1", "1.5"):
            with self.assertRaises(ValueError):
                normalize({**row(), "E": value}, 2)
        with self.assertRaises(ValueError):
            normalize({**row(), "F": "20"}, 2)

    def test_identical_anglers_get_stable_source_scoped_clusters(self):
        first = normalize(row(), 2)
        second = normalize(row(), 3)
        self.assertEqual(first["angler_cluster"], second["angler_cluster"])
        self.assertNotEqual(
            first["angler_cluster"], normalize({**row(), "D": "Fisher2"}, 4)["angler_cluster"]
        )

    def test_fetch_checks_sha_and_reuses_cache(self):
        data = b"workbook"
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "source.xlsx"
            with (
                patch("tools.bite_research.perch_ice.SHA256", hashlib.sha256(data).hexdigest()),
                patch(
                    "tools.bite_research.perch_ice.urllib.request.urlopen",
                    return_value=io.BytesIO(data),
                ) as request,
            ):
                fetch(path)
                fetch(path)
                self.assertEqual(request.call_count, 1)

    def test_changed_download_is_not_persisted(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "source.xlsx"
            with patch(
                "tools.bite_research.perch_ice.urllib.request.urlopen",
                return_value=io.BytesIO(b"bad"),
            ):
                with self.assertRaises(ValueError):
                    fetch(path)
            self.assertFalse(path.exists())
