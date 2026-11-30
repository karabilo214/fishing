"""Historical allocation and zero regression cases."""

import unittest

from tools.bite_research.pacific_mrfss_pilot import available_counts, masks, number


class PilotTests(unittest.TestCase):
    def trip(self, **changes):
        return {
            "CATCH": "2",
            "CNTRBTRS": "1",
            "F_BY_P": "8",
            "NUM_TYP4": "0",
            "NUM_TYP2": "0",
            "NUM_TYP3": "0",
            "GEAR": "1",
            "HRSF": "2.5",
            **changes,
        }

    def test_repeated_measurements_not_summed(self):
        self.assertEqual(available_counts([{"SP_CODE": "a", "FSHINSP": "4"}] * 4), {"a": 4})
        self.assertEqual(
            available_counts([{"SP_CODE": "a", "FSHINSP": "4"}, {"SP_CODE": "a", "FSHINSP": "3"}]),
            {"a": None},
        )

    def test_unavailable_positive_is_not_zero(self):
        result = masks(self.trip(NUM_TYP2="1"), [{"NUM_FISH": "2"}], [])
        self.assertTrue(result["positive_catch_evidence"])
        self.assertFalse(result["zero_candidate_pending_1995_protocol"])

    def test_group_and_another_form_not_individual_zero(self):
        for changes in ({"CATCH": "3"}, {"CNTRBTRS": "2"}, {"NUM_TYP4": "1"}, {"CATCH": ""}):
            with self.subTest(changes=changes):
                self.assertFalse(
                    masks(self.trip(**changes), [], [])["zero_candidate_pending_1995_protocol"]
                )

    def test_missing_linked_rows_not_zero(self):
        self.assertFalse(
            masks(self.trip(NUM_TYP2="1"), [], [])["zero_candidate_pending_1995_protocol"]
        )

    def test_partial_facts_survive_protocol_pending(self):
        result = masks(self.trip(), [], [])
        self.assertTrue(result["elapsed_effort_valid"])
        self.assertTrue(result["zero_candidate_pending_1995_protocol"])
        self.assertFalse(result["whole_zero_confirmed"])
        self.assertFalse(masks(self.trip(GEAR="8"), [], [])["hook_line_code_candidate"])
        for value in ("nan", "", "inf"):
            self.assertIsNone(number(value))

    def test_large_fish_count_and_effort_sentinel_are_separate(self):
        self.assertEqual(number("120"), 120)
        self.assertFalse(masks(self.trip(HRSF="99.8"), [], [])["elapsed_effort_valid"])

    def test_archive_duplicate_and_orphan_regressions(self):
        import csv
        import hashlib
        import io
        import tempfile
        from pathlib import Path
        from zipfile import ZipFile

        from tools.bite_research.pacific_mrfss_pilot import audit_archive

        trip = {
            **self.trip(),
            "ID_CODE": "synthetic",
            "PRIM1": "8835510201",
            "PRIM2": "",
            "ST": "6",
            "ADD_HRS": "",
        }
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "sample.zip"

            def write(rows):
                with ZipFile(path, "w") as archive:
                    for name, values in rows.items():
                        text = io.StringIO()
                        writer = csv.DictWriter(text, fieldnames=list(values[0]))
                        writer.writeheader()
                        writer.writerows(values)
                        archive.writestr(name, text.getvalue())
                return hashlib.sha256(path.read_bytes()).hexdigest()

            digest = write(
                {
                    "I1_19952.csv": [trip, trip],
                    "I6_19952.csv": [{"ID_CODE": "orphan", "PRT_CODE": "missing"}],
                }
            )
            result = audit_archive(path, digest)
            self.assertEqual(result["exact_duplicate_I1_rows_excluded"], 1)
            self.assertEqual(result["orphan_linked_rows_quarantined"], {"I6": 1})
            self.assertEqual(result["candidate_opaleye"]["interviews"], 1)
            with self.assertRaisesRegex(ValueError, "SHA mismatch"):
                audit_archive(path, "0" * 64)
            digest = write({"I1_19952.csv": [trip, {**trip, "HRSF": "4"}]})
            with self.assertRaisesRegex(ValueError, "Conflicting duplicate"):
                audit_archive(path, digest)
