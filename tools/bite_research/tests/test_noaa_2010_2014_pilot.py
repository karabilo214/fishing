import hashlib
import io
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import Mock, patch

from tools.bite_research import noaa_2010_2014_pilot as pilot


def setup(root, *, pin_changed=False):
    folder = root / "tools/bite_research"
    folder.mkdir(parents=True)
    (folder / "feeding_profiles.json").write_text('{"profiles":[]}')
    (folder / "noaa_target_review.json").write_text('{"mappings":[]}')
    receipt = root / "metadata.json"
    receipt.write_text(
        json.dumps(
            {
                "status": "metadata_complete_NO_ARCHIVE_DOWNLOAD_AUTHORIZED",
                "head": {"compressed_bytes": pilot.EXPECTED_BYTES},
                "directory": {"safe": True, "member_count": 1, "unpacked_bytes": 7},
                "metadata_body_bytes": 10,
                "suffix_sha256": "sha",
            }
        )
    )
    witness = root / "witness"
    witness.write_bytes(b"changed" if pin_changed else b"fixed")
    plan = {
        "url": pilot.URL,
        "targets": {c: {} for c in pilot.TARGET_CODES},
        "pins": [{"path": "witness", "sha256": hashlib.sha256(b"fixed").hexdigest()}],
        "metadata_ledger_path": "metadata.json",
        "semantic_profile_pins": [],
        "semantic_mapping_pins": [],
    }
    path = root / "plan.json"
    path.write_text(json.dumps(plan))
    return path


class CollectorTests(unittest.TestCase):
    def test_late_changed_pin_prevents_any_request(self):
        with (
            tempfile.TemporaryDirectory() as tmp,
            patch.object(pilot.urllib.request, "build_opener") as opener,
        ):
            root = Path(tmp)
            plan = setup(root, pin_changed=True)
            with self.assertRaises(ValueError):
                pilot.collect(root, root / "job", plan)
            opener.assert_not_called()
            self.assertFalse((root / "job/ledger.json").exists())

    def test_changed_get_header_stops_without_body_read_or_retry(self):
        response = io.BytesIO(b"neverread")
        response.status = 200
        response.headers = {"Content-Length": "123"}
        opener = Mock()
        opener.open.return_value = response
        with (
            tempfile.TemporaryDirectory() as tmp,
            patch.object(pilot.urllib.request, "build_opener", return_value=opener),
            patch.object(pilot.time, "sleep"),
        ):
            root = Path(tmp)
            plan = setup(root)
            with self.assertRaises(ValueError):
                pilot.collect(root, root / "job", plan)
            ledger = json.loads((root / "job/ledger.json").read_text())
            self.assertEqual(ledger["archive_body_bytes"], 0)
            self.assertEqual(ledger["archive_get_attempts"], 1)
            self.assertEqual(opener.open.call_count, 1)
            with self.assertRaises(ValueError):
                pilot.collect(root, root / "job", plan)
            self.assertEqual(opener.open.call_count, 1)
