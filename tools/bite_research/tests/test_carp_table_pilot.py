import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.carp_table_pilot import load_batch, parse_header


class HeaderTests(unittest.TestCase):
    def test_external_cache_tampering_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data = b"<meta charset=utf-8>"
            (root / "a.html").write_bytes(data)
            reg = root / "r.json"
            reg.write_text(
                json.dumps(
                    {
                        "assets": [
                            {
                                "status": 200,
                                "path": "a.html",
                                "bytes": len(data),
                                "sha256": hashlib.sha256(data).hexdigest(),
                                "url": "u",
                            }
                        ],
                        "selection": {"selected": [{"url": "u", "year": 2005, "href": "x"}]},
                    }
                )
            )
            self.assertEqual(len(load_batch(root, reg)), 1)
            (root / "a.html").write_bytes(b"x")
            with self.assertRaises(ValueError):
                load_batch(root, reg)

    def test_whole_multiday_not_active_effort(self):
        data = "<meta charset=utf-8><table><tr><td>釣行日時</td><td>5月31日17時~6月1日19時</td></tr></table>".encode()
        r = parse_header(data, 2014, "2014/not-date-evidence.html")
        self.assertEqual(r["explicit_calendar_dates"], ["2014-05-31", "2014-06-01"])
        self.assertIsNone(r["reported_duration_seconds"])
        self.assertIsNone(r["reported_catch_count"])
        self.assertIsNone(r["explicit_landed_zero"])

    def test_no_clock_from_field_name(self):
        data = "<meta charset=utf-8><table><tr><td>釣行日時</td><td>4月28日~4月29日</td></tr></table>".encode()
        self.assertFalse(parse_header(data, 2019, "x")["use_masks"]["source_time_header"])

    def test_prose_and_other_labels_not_exported(self):
        data = "<meta charset=utf-8><p>PRIVATE NAME</p><table><tr><td>時間</td><td>天気</td></tr></table>".encode()
        r = parse_header(data, 2014, "x")
        self.assertEqual(r["source_header_fields"], {})
        self.assertNotIn("PRIVATE", str(r))

    def test_ambiguous_pm_preserved_not_corrected(self):
        data = "<meta charset=utf-8><table><tr><td>釣行日</td><td>7月8日 午後9時~午後5時まで</td></tr></table>".encode()
        r = parse_header(data, 2007, "x")
        self.assertIn("午後9時", r["source_header_fields"]["釣行日"])
        self.assertEqual(len(r["explicit_calendar_dates"]), 1)
        self.assertIsNone(r["reported_duration_seconds"])


if __name__ == "__main__":
    unittest.main()
