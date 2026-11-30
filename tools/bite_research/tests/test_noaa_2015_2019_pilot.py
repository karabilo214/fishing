import io
import json
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest.mock import Mock, patch

from tools.bite_research import noaa_2015_2019_pilot as pilot


def zipped(name="trip_20151.csv", content=b"header\n"):
    data = io.BytesIO()
    with zipfile.ZipFile(data, "w") as archive:
        archive.writestr(name, content)
    return data.getvalue()


class DirectoryTests(unittest.TestCase):
    def test_valid_directory_reports_unpacked_without_extracting(self):
        data = zipped()
        result = pilot.central_directory(data, len(data))
        self.assertTrue(result["safe"])
        self.assertEqual(result["member_count"], 1)
        self.assertEqual(result["members"][0]["name"], "trip_20151.csv")
        self.assertEqual(result["unpacked_bytes"], 7)

    def test_member_and_unpacked_caps(self):
        data = zipped()
        for field, value in [("MEMBER_CAP", 0), ("UNPACKED_CAP", 0), ("COMPRESSED_CAP", 0)]:
            with patch.object(pilot, field, value):
                with self.assertRaises(ValueError):
                    pilot.central_directory(data, len(data))

    def test_unsafe_name_and_missing_or_truncated_directory(self):
        for data in [zipped("../escape.csv"), b"notazip", zipped()[:-1]]:
            with self.assertRaises(ValueError):
                pilot.central_directory(data, len(data))
        data = zipped("trip_20151.csv", b"a" * 70000)
        # Large local data does not block small central-directory metadata in a suffix.
        self.assertTrue(pilot.central_directory(data[-pilot.SUFFIX_CAP :], len(data))["safe"])

    def test_range_ignored_reads_at_most_cap_and_never_retries(self):
        response = io.BytesIO(b"x" * 100000)
        response.status = 200
        response.headers = {}
        opener = Mock()
        opener.open.return_value = response
        with (
            tempfile.TemporaryDirectory() as tmp,
            patch.object(pilot.urllib.request, "build_opener", return_value=opener),
            patch.object(pilot.time, "sleep"),
        ):
            with self.assertRaises(ValueError):
                pilot.probe(tmp)
            ledger = json.loads((Path(tmp) / "ledger.json").read_text())
            self.assertEqual(ledger["metadata_body_bytes"], pilot.SUFFIX_CAP)
            self.assertEqual(ledger["archive_get_attempts"], 0)
            self.assertEqual(opener.open.call_count, 1)
            with self.assertRaises(ValueError):
                pilot.probe(tmp)
            self.assertEqual(opener.open.call_count, 1)
