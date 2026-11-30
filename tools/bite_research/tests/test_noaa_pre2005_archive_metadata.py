import hashlib
import io
import json
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest.mock import Mock, patch

from tools.bite_research import noaa_pre2005_archive_metadata as metadata


class MetadataTests(unittest.TestCase):
    def test_only_literal_most_recent_older_combined_link(self):
        index = b'<a href="ps_2010_2014_csv.zip">x</a><a href="ps_2000_2004_csv.zip">x</a><a href="ps_2005_2009_csv.zip">x</a>'
        with patch.object(metadata, "INDEX_SHA", hashlib.sha256(index).hexdigest()):
            selected = metadata.published_next(index)
            self.assertEqual(selected["literal_href"], "ps_2000_2004_csv.zip")
            self.assertEqual(selected["end_year"], 2004)
            with self.assertRaises(ValueError):
                metadata.published_next(index + b"changed")

    def test_directory_sizes_are_proposal_facts_not_download_authorization(self):
        buffer = io.BytesIO()
        with zipfile.ZipFile(buffer, "w") as archive:
            archive.writestr("trip_20101.csv", b"columns\n")
        data = buffer.getvalue()
        result = metadata.inspect_directory(data, len(data))
        self.assertEqual(result["member_count"], 1)
        self.assertEqual(result["unpacked_bytes"], 8)
        with self.assertRaises(ValueError):
            metadata.inspect_directory(b"notZIP", 8)

    def test_server_ignores_range_never_overreads_or_downloads_archive(self):
        head = io.BytesIO()
        head.status = 200
        head.headers = {"Content-Length": "100000", "Accept-Ranges": "bytes"}
        response = io.BytesIO(b"x" * 100000)
        response.status = 200
        response.headers = {}
        opener = Mock()
        opener.open.side_effect = [head, response]
        with (
            tempfile.TemporaryDirectory() as tmp,
            patch.object(
                metadata,
                "published_next",
                return_value={
                    "url": "https://apps-st.fisheries.noaa.gov/x",
                    "start_year": 2010,
                    "end_year": 2014,
                },
            ),
            patch.object(metadata.urllib.request, "build_opener", return_value=opener),
            patch.object(metadata.time, "sleep"),
        ):
            root = Path(tmp)
            index = root / "research-data/noaa-historical-pilot-20261130/index.html"
            index.parent.mkdir(parents=True)
            index.write_bytes(b"index")
            job = root / "job"
            with self.assertRaises(ValueError):
                metadata.inspect(root, job)
            ledger = json.loads((job / "ledger.json").read_text())
            self.assertEqual(ledger["metadata_body_bytes"], metadata.SUFFIX_CAP)
            self.assertEqual(ledger["archive_GETs"], 0)
            self.assertEqual(opener.open.call_count, 2)
            with self.assertRaises(ValueError):
                metadata.inspect(root, job)
            self.assertEqual(opener.open.call_count, 2)
