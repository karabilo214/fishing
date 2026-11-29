"""Raw net audits preserve zero catches and block incomplete or duplicate net coverage."""

import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from tools.bite_research.nors_corrections import fetch_samples, raw_summary


def net(number, species="Abborre", count="0"):
    return {
        "Vatten": "lake",
        "Datum": "2025-07-22",
        "B_P": "B",
        "Lokal": "whole lake",
        "Nätnummer": number,
        "Nätkod": "Bnord12",
        "Nätarea": "45",
        "Djupzon": "<3 m",
        "Art": species,
        "Antal": count,
        "Vikt": "0",
    }


class NorsCorrectionTests(unittest.TestCase):
    def test_explicit_zero_net_is_in_denominator(self):
        result = raw_summary([net("1", count="10"), net("2")], "lake", "2025-07-22")
        self.assertEqual(result["observed_bottom_nets"], 2)
        self.assertEqual(result["species"]["Abborre"]["simple_npue"], 5)

    def test_missing_species_row_is_not_invented_as_zero(self):
        result = raw_summary([net("1", count="10"), net("2", "Mört")], "lake", "2025-07-22")
        self.assertFalse(result["species"]["Abborre"]["observed_net_coverage_complete"])
        self.assertIsNone(result["species"]["Abborre"]["simple_npue"])

    def test_duplicate_rows_and_conflicting_metadata_are_rejected(self):
        for rows in [[net("1"), net("1")], [net("1"), {**net("1", "Mört"), "Nätarea": "63"}]]:
            with self.subTest(rows=rows), self.assertRaises(ValueError):
                raw_summary(rows, "lake", "2025-07-22")

    def test_other_dates_and_pelagic_nets_do_not_enter_bottom_effort(self):
        rows = [
            net("1", count="10"),
            {**net("2", count="100"), "B_P": "P"},
            {**net("3", count="100"), "Datum": "2024-07-22"},
        ]
        result = raw_summary(rows, "lake", "2025-07-22")
        self.assertEqual(result["observed_bottom_nets"], 1)
        self.assertEqual(result["species"]["Abborre"]["simple_npue"], 10)

    def test_changed_remote_sample_does_not_replace_existing_archive(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            archive = root / "orsjon-catches.csv"
            archive.write_bytes(b"previous archive")

            def changed(url, path, limit):
                path.write_bytes(b"changed remote version")

            with patch("tools.bite_research.nors_corrections.download", side_effect=changed):
                with self.assertRaisesRegex(ValueError, "version changed"):
                    fetch_samples(root)
            self.assertEqual(archive.read_bytes(), b"previous archive")
            self.assertFalse(list(root.glob("*.download")))
