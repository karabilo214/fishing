import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.gunma_ayu_diary import clock_intervals, load_pilot, parse_gunma_summary


def fixture(rows):
    return ("<h2>鮎釣り記録まとめ</h2>" + "".join("<p>" + r + "</p>" for r in rows)).encode()


class GunmaDiaryTests(unittest.TestCase):
    def test_explicit_zero_and_minutes(self):
        r = parse_gunma_summary(
            fixture(["109回目:2024年10月17日:0匹20分(13時~13時20分):水位1.44m:利根川"])
        )[0]
        self.assertEqual(r["reported_catch_count"], 0)
        self.assertEqual(r["reported_duration_seconds"], 1200)
        self.assertTrue(r["use_masks"]["explicit_reported_zero"])
        self.assertFalse(r["quota_eligible"])
        self.assertIsNone(r["country"])

    def test_missing_factors_do_not_drop(self):
        r = parse_gunma_summary(fixture(["1回目:2024年6月1日:記録なし"]))[0]
        self.assertIsNone(r["reported_catch_count"])
        self.assertFalse(r["use_masks"]["explicit_reported_zero"])
        self.assertEqual(r["local_date"], "2024-06-01")

    def test_count_adjacent_duration_and_disagreement(self):
        r = parse_gunma_summary(
            fixture(["58回目:2024年7月2日:0匹2.5時間(10時30分~14時):水位0.27.m:利根川"])
        )[0]
        self.assertEqual(r["duration_clock_difference_seconds"], 3600)
        self.assertEqual(r["source_water_level_label"], "0.27.m")
        self.assertNotIn("depth", r)

    def test_repeated_sequence_distinct_dates(self):
        r = parse_gunma_summary(fixture(["66回目:2024年7月17日:1匹", "66回目:2024年7月18日:0匹"]))
        self.assertEqual(len(r), 2)
        self.assertNotEqual(r[0]["local_date"], r[1]["local_date"])

    def test_invalid_date_retained(self):
        r = parse_gunma_summary(fixture(["1回目:2024年2月31日:2匹"]))[0]
        self.assertIsNone(r["local_date"])
        self.assertEqual(r["reported_catch_count"], 2)

    def test_no_footer_prose_export_or_fabrication(self):
        r = parse_gunma_summary(
            fixture(["1回目:2024年6月1日:記録なし"]) + b"<p>PRIVATE NAME 999 hours</p>"
        )[0]
        self.assertNotIn("PRIVATE", str(r))
        self.assertIsNone(r["reported_fishing_hours"])

    def test_wrong_document_rejected(self):
        self.assertEqual(parse_gunma_summary(b"<p>1:2024</p>"), [])

    def test_external_root_pin_verification(self):
        data = fixture(["1回目:2024年6月1日:0匹1時間(6時~7時)"])
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "sample.html").write_bytes(data)
            registry = root / "registry.json"
            registry.write_text(
                json.dumps(
                    {
                        "report_asset": {
                            "path": "sample.html",
                            "bytes": len(data),
                            "sha256": hashlib.sha256(data).hexdigest(),
                        }
                    }
                )
            )
            self.assertEqual(len(load_pilot(root, registry)), 1)
            (root / "sample.html").write_bytes(data + b"x")
            with self.assertRaises(ValueError):
                load_pilot(root, registry)

    def test_clock_not_overnight_or_summed(self):
        r = clock_intervals("23時~1時;6時~8時", japanese=True)
        self.assertEqual(len(r), 2)
        self.assertIsNone(r[0]["elapsed_seconds"])
        self.assertEqual(r[1]["elapsed_seconds"], 7200)


if __name__ == "__main__":
    unittest.main()
