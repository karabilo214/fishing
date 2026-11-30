import copy
import json
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.kotarou_annual import REVIEW, canonical, load_batch, parse, review_pilot

ROOT = Path(__file__).resolve().parents[3]
HEADER = ["回数", "日付", "河川", "釣果", "延釣果", "実時間", "延時間", "釣行記", "大会", ""]


def html(rows, year=2024):
    return (
        '<meta charset="UTF-8"><h2>あゆ友釣り釣果一覧'
        + str(year)
        + "</h2><table>"
        + "".join(
            "<tr>" + "".join("<td>" + str(c) + "</td>" for c in row) + "</tr>"
            for row in [HEADER] + rows
        )
        + "</table>"
    ).encode()


def factory(source, key, kind, region, waterbody, **values):
    return dict(
        source_id=source, unit_key=key, kind=kind, region=region, waterbody_key=waterbody, **values
    )


class AnnualTests(unittest.TestCase):
    def test_unknown_count_not_cumulative_or_zero(self):
        rows, _ = parse(html([[1, "6/1", "川", "", "100", "3", "9", "", "", ""]]))
        self.assertIsNone(rows[0]["source_reported_quantity"])
        self.assertFalse(rows[0]["source_printed_zero"])
        self.assertFalse(rows[0]["rate_ready"])

    def test_printed_zero_source_elapsed_and_no_mutation(self):
        rows, _ = parse(html([[1, "6/1", "川", "0", "100", "3", "9", "", "", ""]]))
        source = rows[0]
        before = copy.deepcopy(source)
        row = canonical(source, factory)
        self.assertEqual(source, before)
        self.assertTrue(row["rate_ready"])
        self.assertEqual(row["effort"], 3)
        self.assertEqual(row["effort_unit"], "source_declared_elapsed_hours")
        self.assertEqual(row["outcomes"]["reported_catches"]["reported_total_count"], 0)
        self.assertIsNone(row["outcomes"]["reported_catches"]["landed_natural_count"])
        self.assertIsNone(row["country"])
        self.assertIsNone(row["context"]["timezone"])

    def test_multi_river_one_day_not_summed_and_comp_score_separate(self):
        rows, audit = parse(
            html(
                [
                    [1, "6/1", "川A", "1", "1", "2.5", "2.5", "", "JC", ""],
                    ["", "", "川B", "2", "3", "2", "4.5", "", "", ""],
                ]
            )
        )
        self.assertEqual(len(rows), 1)
        self.assertEqual(len(rows[0]["segments"]), 2)
        self.assertIsNone(rows[0]["source_reported_quantity"])
        self.assertIsNone(rows[0]["source_declared_elapsed_hours"])
        self.assertFalse(rows[0]["rate_ready"])
        self.assertEqual(audit["source_rows_count_sum_audit_only"], 3)
        self.assertEqual(audit["competition_days"], 1)

    def test_unknown_schema_bad_calendar_and_orphan_continuation(self):
        for data in [
            html([[1, "2/30", "川", "1", "1", "2", "2", "", "", ""]]),
            html([["", "", "川", "1", "1", "2", "2", "", "", ""]]),
            html([[1, "6/1", "川", "1", "1", "2", "2", "", "", ""]], 2023),
            '<meta charset="utf-8"><h2>釣果一覧2024</h2><table></table>'.encode(),
        ]:
            with self.assertRaises(ValueError):
                parse(data)

    def test_duplicate_day_incompatible_ordinals_and_invalid_hours(self):
        with self.assertRaises(ValueError):
            parse(
                html(
                    [
                        [1, "6/1", "川", "1", "1", "2", "2", "", "", ""],
                        [2, "6/1", "川", "1", "2", "2", "4", "", "", ""],
                    ]
                )
            )
        for hours in ["", "NaN", "-1", "Infinity"]:
            rows, _ = parse(html([[1, "6/1", "川", "1", "1", hours, "2", "", "", ""]]))
            self.assertFalse(rows[0]["rate_ready"])

    @unittest.skipUnless(
        (ROOT / "research-data/ayu-two-table-pilot-20261130/kotarou-annual.html").exists(),
        "Ignored cache absent",
    )
    def test_real_pilot_and_late_bad_pin_before_factory(self):
        data = ROOT / "research-data/ayu-two-table-pilot-20261130"
        records, audit = review_pilot(data)
        self.assertEqual(len(records), 25)
        self.assertEqual(audit["ordinary_reported_count_elapsed_days"], 20)
        self.assertEqual(audit["source_rows_count_sum_audit_only"], 698)
        self.assertEqual(audit["source_rows_hours_sum_audit_only"], 145)
        self.assertEqual(audit["printed_zero_source_rows"], 2)
        self.assertEqual(audit["ordinary_printed_zero_days"], 0)
        self.assertEqual(audit["corpus_admitted_units"], 0)
        calls = []
        with self.assertRaises(PermissionError):
            load_batch(data, lambda *a, **k: calls.append(a))
        self.assertEqual(calls, [])
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp)
            original = (data / "kotarou-annual.html").read_bytes()
            (path / "livedoor-rules.html").write_bytes((data / "livedoor-rules.html").read_bytes())
            (path / "kotarou-annual.html").write_bytes(original + b"changed")
            calls = []
            with self.assertRaises(ValueError):
                review_pilot(path)
            self.assertEqual(calls, [])
        self.assertEqual(json.loads(REVIEW.read_text())["expected_counts"]["author_day_units"], 25)
