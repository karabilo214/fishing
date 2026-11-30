"""Wire caps and source encoding guards before annual rollout."""

import io
import unittest

from tools.bite_research.ayu_personal_annual import bounded_read, decode_source


class Response(io.BytesIO):
    def __init__(self, value, headers=None):
        super().__init__(value)
        self.headers = headers or {}


class AnnualTests(unittest.TestCase):
    def test_strict_shiftjis_and_utf8_meta(self):
        for encoding, declared in [("cp932", "Shift_JIS"), ("utf-8", "UTF-8")]:
            text = '<meta charset="' + declared + '">鮎釣果'
            decoded, info = decode_source(text.encode(encoding))
            self.assertIn("鮎釣果", decoded)
            self.assertEqual(info["basis"], "HTMLmeta")
        with self.assertRaises(UnicodeDecodeError):
            decode_source(b'<meta charset="UTF-8">\xff')
        with self.assertRaisesRegex(ValueError, "charset"):
            decode_source(b"no metadata")

    def test_budget_no_plus_one_wire_overread(self):
        response = Response(b"x" * 100010)
        with self.assertRaisesRegex(ValueError, "Cap reached"):
            bounded_read(response, 0)
        self.assertEqual(response.tell(), 100000)
        response = Response(b"x" * 100)
        with self.assertRaises(ValueError):
            bounded_read(response, 1499950)
        self.assertEqual(response.tell(), 50)
        self.assertEqual(bounded_read(Response(b"abc"), 0), b"abc")
        self.assertEqual(
            len(bounded_read(Response(b"x" * 100000, {"Content-Length": "100000"}), 0)), 100000
        )


def annual_table(rows, year=2020, legacy=False):
    headers = (
        ["", "釣行日", "釣行河川", "漁協・ポイント", "備考", "釣果", "時間", "サイズ", "天気"]
        if legacy
        else ["", "釣行日", "釣行河川", "備考", "釣果", "時間", "天気", "サイズ", "水位"]
    )
    return (
        '<meta charset="UTF-8"><title>'
        + str(year)
        + "年釣行記録</title><table><tr>"
        + "".join("<th>" + x + "</th>" for x in headers)
        + "</tr>"
        + rows
        + "</table>"
    ).encode()


class AnnualParserTests(unittest.TestCase):
    def test_legacy_explicit_zero_and_source_duration(self):
        from tools.bite_research.ayu_personal_annual import parse_annual

        cells = [
            "1",
            "06月21日(日)",
            "河川",
            "private location not exported",
            "",
            "０匹",
            "実釣5.5時間",
            "",
            "晴",
        ]
        body = annual_table(
            "<tr>" + "".join("<td>" + x + "</td>" for x in cells) + "</tr>", legacy=True
        )
        rows, audit = parse_annual(body, 2020)
        self.assertEqual(rows[0]["source_reported_quantity"], 0)
        self.assertEqual(rows[0]["reported_elapsed_seconds"], 19800)
        self.assertTrue(rows[0]["research_reported_count_elapsed"])
        self.assertIsNone(rows[0]["active_rod_seconds"])
        self.assertNotIn("private location", str(rows))
        self.assertEqual(audit["source_printed_zeros"], 1)

    def test_rowspan_river_and_same_day_segments_not_multiplied(self):
        from tools.bite_research.ayu_personal_annual import consolidate_days, parse_annual

        html = '<tr><td>1</td><td>06月21日(日)</td><td rowspan="2">river</td><td></td><td>15匹</td><td>12:00～17:00</td><td></td><td></td><td></td></tr><tr><td>1</td><td>06月21日(日)</td><td>大会</td><td>3匹</td><td>3時間</td><td></td><td></td><td></td></tr>'
        rows, _ = parse_annual(annual_table(html), 2020)
        self.assertEqual([r["source_waterbody_label"] for r in rows], ["river", "river"])
        units = consolidate_days(rows)
        self.assertEqual(len(units), 1)
        self.assertEqual(len(units[0]["segments"]), 2)
        self.assertIsNone(units[0]["source_reported_quantity"])
        self.assertIsNone(units[0]["reported_elapsed_seconds"])

    def test_unknown_schema_and_year_do_not_turn_into_zero_or_lose_facts(self):
        from tools.bite_research.ayu_personal_annual import parse_annual

        html = "<tr><td>1</td><td>06月21日(日)</td><td>river</td><td></td><td>4匹</td><td>5時間</td><td></td><td></td><td></td></tr>"
        rows, _ = parse_annual(annual_table(html, year=2018), 2020)
        self.assertIsNone(rows[0]["local_date"])
        self.assertEqual(rows[0]["source_reported_quantity"], 4)
        self.assertTrue(rows[0]["research_reported_count_elapsed"])
        rows, audit = parse_annual(annual_table("<tr><td>1</td><td>unknown</td></tr>"), 2020)
        self.assertEqual(rows, [])
        self.assertEqual(len(audit["unknown_schema_rows"]), 1)

    def test_competition_duration_not_summed_and_bad_time_not_repaired(self):
        from tools.bite_research.ayu_personal_annual import declared_duration

        self.assertIsNone(declared_duration("予選2時間半 | 決勝2時間"))
        self.assertIsNone(declared_duration("2時間x2試合"))
        self.assertIsNone(declared_duration("約5時間"))
        self.assertEqual(declared_duration("合計3時間半"), 12600)

    def test_loader_all_pins_before_return_and_no_job_reset(self):
        import hashlib
        import json
        import tempfile
        from pathlib import Path

        from tools.bite_research.ayu_personal_annual import collect, load_rollout

        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            assets = []
            html = "<tr><td>1</td><td>06月21日(日)</td><td>river</td><td></td><td>4匹</td><td>5時間</td><td></td><td></td><td></td></tr>"
            for year in range(2000, 2026):
                payload = annual_table(html, year=year)
                path = f"annual{year}.html"
                (root / path).write_bytes(payload)
                assets.append(
                    {
                        "url": f"https://source.example/{year}",
                        "path": path,
                        "year": year,
                        "bytes": len(payload),
                        "sha256": hashlib.sha256(payload).hexdigest(),
                        "content_type": "text/html",
                        "reused": False,
                    }
                )
            ledger = {
                "status": "complete",
                "new_get_attempts": 26,
                "new_body_bytes": sum(x["bytes"] for x in assets),
                "assets": assets,
            }
            ledger_bytes = json.dumps(ledger).encode()
            (root / "ledger.json").write_bytes(ledger_bytes)
            review = {
                "ledger_sha256": hashlib.sha256(ledger_bytes).hexdigest(),
                "year_reviews": {},
                "expected_source_rows": 26,
                "expected_outing_days": 26,
            }
            review_path = root / "review.json"
            review_path.write_text(json.dumps(review))
            rows, _, _ = load_rollout(root, review_path)
            self.assertEqual(len(rows), 26)
            last = root / assets[-1]["path"]
            last.write_bytes(b"changed")
            with self.assertRaisesRegex(ValueError, "asset changed"):
                load_rollout(root, review_path)
            last.unlink()
            with self.assertRaises(FileNotFoundError):
                load_rollout(root, review_path)
            with self.assertRaisesRegex(ValueError, "not reset"):
                collect(root, review_path)
