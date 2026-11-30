"""Protect partial observations and distinct directed session counts."""

import tempfile
import unittest
import zipfile
from pathlib import Path

from tools.bite_research.group_corpus import (
    capabilities,
    group_coverage,
    mosley_audit,
    xlsx_nonempty_rows,
)


class GroupCorpusTests(unittest.TestCase):
    def test_missing_oxygen_does_not_discard_rate_record(self):
        row = {
            "effort_seconds": 60,
            "catch_count": 0,
            "protocol_reviewed": True,
            "factors": {"oxygen": None, "hour": 8},
        }
        result = capabilities(row)
        self.assertTrue(result["retain"])
        self.assertTrue(result["rate_candidate"])
        self.assertEqual(result["available_factors"], ["hour"])

    def test_missing_effort_retains_auxiliary_observation(self):
        self.assertEqual(capabilities({"catch_count": 2})["retain"], True)
        self.assertFalse(capabilities({"catch_count": 2})["rate_candidate"])

    def test_group_counts_deduplicate_original_trip(self):
        row = {
            "study_id": "one",
            "session_id": "trip",
            "effort_seconds": 60,
            "catch_count": 0,
            "protocol_reviewed": True,
            "guild_reviewed": True,
            "target_groups": ["piscivores", "piscivores"],
        }
        counts = group_coverage([row, row], ["piscivores"])
        self.assertEqual(counts["piscivores"]["reviewed_rate_sessions"], 1)
        row["target_groups"] = []
        self.assertEqual(
            group_coverage([row], ["piscivores"])["piscivores"]["reviewed_rate_sessions"], 0
        )

    def test_gear_and_conflicting_effort_do_not_inflate_sessions(self):
        base = {
            "sampleID": "a",
            "gear": "AN",
            "useCPUE": "yes",
            "effortUnits": "angler_hours",
            "effort": "1",
            "lakeID": "lake",
            "dateSample": "2022-06-01",
        }
        rows = [
            base,
            dict(base, sampleID="b", effortUnits="trap_hours"),
            dict(base, sampleID="c", gear="FN"),
        ]
        result = mosley_audit(rows, [{"sampleID": "a", "otu": "largemouth_bass"}])
        self.assertEqual(result["angling_frames"], 2)
        self.assertEqual(result["frames_with_consistent_effort_and_source_cpue_flag"], 1)
        self.assertEqual(result["angling_frames_without_recorded_capture"], 1)
        self.assertTrue(all(not r["protocol_reviewed"] for r in result["records"]))

    def test_orphan_capture_fails_instead_of_guessing_trip(self):
        with self.assertRaises(ValueError):
            mosley_audit([], [{"sampleID": "missing", "otu": "bass"}])

    def test_formatted_empty_excel_rows_are_not_observations(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "test.xlsx"
            xml = '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData><row><c r="A1"><v>1</v></c></row><row><c r="A2" s="1"/></row></sheetData></worksheet>'
            with zipfile.ZipFile(path, "w") as archive:
                archive.writestr("xl/worksheets/sheet1.xml", xml)
            self.assertEqual(list(xlsx_nonempty_rows(path, "sheet1")), [{"A1": "1"}])
