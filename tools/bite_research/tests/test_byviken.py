"""Spatial design zeros and independent event counts must remain auditable."""

import copy
import hashlib
import io
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from tools.bite_research.byviken import capture_rows, fetch_archive, session_summary


def example():
    return (
        1,
        [[[1, 0], [0, 0]]],
        [[1, 1], [1, 1]],
        [[{"Temperature": 5, "TEAM": 0, "SEAL": 0}] * 2 for _ in range(2)],
        [{"Session": "1", "Detector": "1", "Occasion": "1", "Date": "2017-04-10"}],
    )


class ByvikenTests(unittest.TestCase):
    def test_zero_occasion_survives_without_invented_date_or_effort(self):
        rows = session_summary(*example())
        self.assertEqual([r["catch_count"] for r in rows], [1, 0])
        self.assertIsNone(rows[1]["date"])
        self.assertIsNone(rows[1]["effort_seconds"])
        self.assertEqual(rows[0]["protocol_person_effort_seconds"], 16 * 3600)
        self.assertEqual(rows[1]["protocol_person_effort_seconds"], 8 * 3600)
        self.assertEqual(rows[1]["zero_catch_active_cells"], 2)
        self.assertFalse(rows[1]["eligible_for_index"])

    def test_event_mismatch_or_inactive_capture_is_blocked(self):
        args = list(example())
        args[-1] = []
        with self.assertRaises(ValueError):
            session_summary(*args)
        args = list(example())
        args[2][0][0] = 0
        with self.assertRaises(ValueError):
            session_summary(*args)

    def test_covariates_must_not_be_silently_averaged(self):
        args = copy.deepcopy(list(example()))
        args[3][0][0] = {"Temperature": 8, "TEAM": 0, "SEAL": 0}
        with self.assertRaises(ValueError):
            session_summary(*args)

    def test_r_row_index_is_not_a_capture_column(self):
        text = '"Session" "ID" "Occasion" "Detector" "Sex" "Length" "Weight" "Spawn" "Date"\n'
        text += '"1" 1 521 1 47 "F" 63 1700 "OLEKT" "2017-04-10"\n'
        self.assertEqual(capture_rows(text)[0]["ID"], "521")
        with self.assertRaises(ValueError):
            capture_rows(text.replace('"1" 1 521', '"2" 1 521'))

    def test_download_is_pinned_and_cached(self):
        data = b"test archive"
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "source.zip"
            with (
                patch("tools.bite_research.byviken.SHA256", hashlib.sha256(data).hexdigest()),
                patch(
                    "tools.bite_research.byviken.urllib.request.urlopen",
                    return_value=io.BytesIO(data),
                ) as request,
            ):
                fetch_archive(path)
                fetch_archive(path)
                self.assertEqual(request.call_count, 1)
            self.assertFalse(path.with_suffix(".download").exists())

    def test_bad_download_is_not_cached(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "source.zip"
            with patch(
                "tools.bite_research.byviken.urllib.request.urlopen",
                return_value=io.BytesIO(b"bad"),
            ):
                with self.assertRaises(ValueError):
                    fetch_archive(path)
            self.assertFalse(path.exists())
