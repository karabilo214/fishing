import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.gunma_canonical import canonicalize, load_canonical, partial_river_labels
from tools.bite_research.gunma_partial_diary import parse_partial


class GunmaCanonicalTests(unittest.TestCase):
    def row(self, line):
        data = ("<h2>記録</h2><p>" + line + "</p>").encode()
        return parse_partial(data)[0], data

    def test_partial_zero_valid_conditional_not_weather(self):
        r, b = self.row("2回目:2023年6月中旬:0匹:約4時間(10時~14時)")
        c = canonicalize(r, {"sha256": "s", "url": "u"})
        self.assertTrue(c["masks"]["source_reported_personal_quantity_elapsed"])
        self.assertTrue(c["masks"]["source_reported_numeric_zero"])
        self.assertIsNone(c["local_date"])
        self.assertFalse(c["masks"]["day_weather_link_candidate"])
        self.assertIsNone(c["feeding_group"])
        self.assertFalse(c["quota_eligible"])

    def test_explicit_river_supports_typical_not_age(self):
        r, b = self.row("2回目:2023年6月中旬:1匹:4時間:神流川")
        rivers = partial_river_labels(b)
        c = canonicalize(r, {"sha256": "s", "url": "u"}, rivers[r["source_header_offset"]])
        self.assertEqual(c["feeding_group"], "herbivores")
        self.assertIsNone(c["country"])
        self.assertNotIn("age", c)

    def test_bycatch_components_not_added(self):
        r, b = self.row("5回目:2023年6月下旬:2匹(鮎2匹、オイカワ1匹、カワムツ1匹):6時間")
        c = canonicalize(r, {"sha256": "s", "url": "u"})
        self.assertEqual(c["reported_catch_count"], 2)
        self.assertEqual(len(c["caught_components"]), 3)

    def test_historical_not_2023_and_unknown_elapsed_retained(self):
        r, b = self.row("0回目:2015年8月中旬:1匹:約3時間(知識なしで挑戦)")
        c = canonicalize(r, {"sha256": "s", "url": "u"})
        self.assertEqual(c["reported_year"], 2015)
        self.assertEqual(c["reported_duration_seconds"], 10800)
        self.assertEqual(c["reported_catch_count"], 1)

    def test_external_root_verifies_biology_and_overlap(self):
        data = "<h2>鮎釣り記録まとめ</h2><p>1回目:2024年6月1日:0匹:2時間(10時~12時):神流川</p>".encode()
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "s.html").write_bytes(data)
            (root / "bio").write_bytes(b"official biology")

            def pin(name):
                b = (root / name).read_bytes()
                return {
                    "path": name,
                    "sha256": hashlib.sha256(b).hexdigest(),
                    "bytes": len(b),
                    "url": "u",
                    "kind": "exact",
                }

            registry = root / "registry.json"
            d = {"source_assets": [pin("s.html")], "biology_asset": pin("bio")}
            registry.write_text(json.dumps(d))
            self.assertEqual(len(load_canonical(root, registry)), 1)
            d["source_assets"] *= 2
            registry.write_text(json.dumps(d))
            with self.assertRaises(ValueError):
                load_canonical(root, registry)
            (root / "bio").write_bytes(b"tampered")
            with self.assertRaises(ValueError):
                load_canonical(root, registry)

    def test_travel_elapsed_and_negative_gauge_preserved(self):
        data = "<h2>記録</h2><p>37回目アユイング:2023年9月中旬:0匹:移動含め5時間(12時~17時):水位-0.4m:渡良瀬川</p>".encode()
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "s").write_bytes(data)
            asset = {
                "path": "s",
                "bytes": len(data),
                "sha256": hashlib.sha256(data).hexdigest(),
                "kind": "partial",
                "url": "u",
            }
            registry = root / "r.json"
            registry.write_text(json.dumps({"source_assets": [asset], "biology_asset": asset}))
            row = load_canonical(root, registry)[0]
            self.assertEqual(row["reported_duration_seconds"], 18000)
            self.assertTrue(row["declared_elapsed_includes_travel"])
            self.assertEqual(row["source_water_level_label"], "-0.4m")
            self.assertEqual(row["feeding_group"], "herbivores")

    def test_same_sequence_distinct_dates_not_deduplicated(self):
        r, b = self.row("1回目:2023年6月1日:1匹:2時間")
        s = dict(r, local_date="2023-06-02")
        self.assertNotEqual(
            canonicalize(r, {"sha256": "s", "url": "u"})["report_id"],
            canonicalize(s, {"sha256": "s", "url": "u"})["report_id"],
        )


if __name__ == "__main__":
    unittest.main()
