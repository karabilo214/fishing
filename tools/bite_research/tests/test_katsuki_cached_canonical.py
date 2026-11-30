import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.katsuki_cached_canonical import event_facts, load_batch, personal_fact
from tools.bite_research.katsuki_schema_pilot import parse_private
from tools.bite_research.tests.test_katsuki_session_bridge import factory

HEADER = ["日付", "河川", "場所", "時間", "釣果 匹数", "型 cm", "住所", "氏名", "状況／仕掛け"]


def html(year, rows):
    return (
        "<h1>"
        + str(year)
        + "あゆ情報</h1><table>"
        + "".join(
            "<tr>" + "".join("<td>" + x + "</td>" for x in row) + "</tr>" for row in [HEADER] + rows
        )
        + "</table>"
    ).encode("cp932")


class CanonicalTests(unittest.TestCase):
    def test_explicit_party_not_per_person_or_two_sessions(self):
        cells = [
            "8/16",
            "名張川",
            "",
            "8時30分～14時30分",
            "二人で 50匹",
            "",
            "",
            "PRIVATEPERSON氏",
            "",
        ]
        raw = html(2012, [cells])
        row = parse_private(raw, 2012, b"x" * 32)[0][0]
        fact = personal_fact(row, cells, 2012, {"sha256": "s"})
        self.assertEqual(fact["reported_count"], 50)
        self.assertEqual(fact["reported_party_size"], 2)
        self.assertEqual(fact["declared_elapsed_seconds"], 21600)
        self.assertTrue(fact["rate_ready"])
        self.assertNotIn("PRIVATE", str(fact))

    def test_two_stage_vectors_not_aggregate_or_two_outings(self):
        cells = [
            "6/12",
            "名張川",
            "",
            "10時～12時30分 14時～16時",
            "13匹 22匹",
            "",
            "",
            "PERSON氏",
            "",
        ]
        raw = html(2011, [cells])
        row = parse_private(raw, 2011, b"x" * 32)[0][0]
        fact = personal_fact(row, cells, 2011, {"sha256": "s"})
        self.assertEqual(fact["reported_count_components"], [13, 22])
        self.assertIsNone(fact["reported_count"])
        self.assertFalse(fact["rate_ready"])
        self.assertTrue(fact["stage_quantity_window_alignment_candidate"])

    def test_competition_final_not_added_to_total_or_trip(self):
        cells = [
            ["順位", "氏名", "決勝匹数", "決勝時間", "住所", "大会 総匹数", "大会時間"],
            ["優勝", "PRIVATEPERSON", "12", "13時～15時", "PRIVATEADDRESS", "40", "6時30分～15時"],
        ]
        raw = (
            "<h1>2007</h1><table>"
            + "".join("<tr>" + "".join("<td>" + x + "</td>" for x in r) + "</tr>" for r in cells)
            + "</table>"
        ).encode("cp932")
        result = event_facts(raw, 2007, {"sha256": "s"}, b"x" * 32)
        self.assertEqual(len(result), 1)
        self.assertEqual(result[0]["kind"], "competition_result")
        self.assertEqual(result[0]["source_reported_event_score"], 40)
        self.assertEqual(result[0]["source_reported_final_score"], 12)
        self.assertIsNone(result[0]["local_date"])
        self.assertFalse(result[0]["rate_ready"])
        self.assertNotIn("PRIVATE", str(result))

    def test_verified_external_cache_dedup_privacy_and_unknowns(self):
        cells = [
            "7/1",
            "名張川",
            "PRIVATEPOINT",
            "9時～12時",
            "12",
            "",
            "PRIVATEADDR",
            "PRIVATEPERSON氏",
            "PRIVATEPROSE",
        ]
        data = html(2010, [cells, cells])
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "report").write_bytes(data)
            bio = b"official primary"
            (root / "bio").write_bytes(bio)

            def pin(path, year=None):
                b = (root / path).read_bytes()
                out = {"path": path, "bytes": len(b), "sha256": hashlib.sha256(b).hexdigest()}
                if year:
                    out["year"] = year
                return out

            reg = root / "r.json"
            reg.write_text(
                json.dumps({"assets": [pin("report", 2010)], "biology_asset": pin("bio")})
            )
            rows, audit, inventory = load_batch(
                root, factory, actor_hmac_key=b"x" * 32, registry_path=reg
            )
            self.assertEqual(len(rows), 1)
            self.assertEqual(len(audit["duplicates_not_independent"]), 1)
            self.assertEqual(rows[0]["effort"], 10800)
            self.assertNotIn("PRIVATE", str(rows) + str(audit) + str(inventory))
            self.assertEqual(audit["quota_claimed"], 0)
            (root / "bio").write_bytes(b"tampered")
            with self.assertRaises(ValueError):
                load_batch(root, factory, actor_hmac_key=b"x" * 32, registry_path=reg)


if __name__ == "__main__":
    unittest.main()
