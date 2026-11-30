"""Autonomous protocol regressions; no private source fixtures."""

import copy
import hashlib
import unittest

from tools.bite_research import casting_ayu_report_window as m
from tools.bite_research import japan_reports


def source():
    return {
        "report_id": "1",
        "source_fields": {"釣種": "鮎友釣り", "釣り場など": "清流川", "時間": "08:00-16:00"},
        "local_date": "2024-06-12",
        "reported_window_seconds": 28800,
        "source_field_conflicts": {},
        "companions_status": "not_reported",
        "catches": [
            {
                "source_taxon": "アユ",
                "source_count": "合計 24 匹",
                "source_size": "12 - 20 cm",
                "reported_total": 24,
                "reported_range": None,
            }
        ],
    }


class ProtocolTests(unittest.TestCase):
    def test_source_contract_does_not_need_first_person_or_literal_ending(self):
        q = m.qualify(source(), "休憩して場所移動。昨日は悪かったが今日は二日目。")
        self.assertTrue(q["protocol_ready"])
        self.assertEqual(q["source_quantity"], 24)
        self.assertFalse(q["natural_capture_count_verified"])
        self.assertEqual(q["actor_scope"], "source_report_outing_actor_or_party_unknown")
        self.assertEqual(q["companions_status"], "not_reported")
        self.assertEqual(q["reported_elapsed_seconds"], 28800)

    def test_pooled_days_block_but_keep_quantity(self):
        for text in ("二日間の釣行", "2日連続で釣行", "6月12日と13日の釣行"):
            q = m.qualify(source(), text)
            self.assertFalse(q["protocol_ready"])
            self.assertEqual(q["source_quantity"], 24)

    def test_party_decoys_inventory_no_subtraction_division(self):
        q = m.qualify(source(), "2人で合計込み24匹。オトリ込み24匹で終了。")
        self.assertTrue(q["protocol_ready"])
        self.assertTrue(q["strata"]["party_inclusive_tally_context"])
        self.assertTrue(q["strata"]["decoy_context"])
        self.assertEqual(q["source_quantity"], 24)

    def test_multiple_and_range_not_summed_or_midpoint(self):
        s = source()
        s["catches"].append(copy.deepcopy(s["catches"][0]))
        q = m.qualify(s, "")
        self.assertFalse(q["protocol_ready"])
        self.assertIsNone(q["source_quantity"])
        s = source()
        s["catches"][0].update(reported_total=None, reported_range=[0, 24])
        self.assertFalse(m.frame(s))

    def test_profile_season_juvenile_foul_separate(self):
        q = m.qualify(source(), "全てスレ掛かり")
        self.assertTrue(q["protocol_ready"])
        self.assertFalse(q["feeding_response_subset_ready"])
        s = source()
        s["local_date"] = "2024-01-12"
        self.assertFalse(
            m.qualify(s, "")["typical_river_growth_stage_herbivore_profile_applicable"]
        )
        s["source_fields"]["釣種"] = "稚鮎"
        self.assertFalse(m.qualify(s, "")["protocol_ready"])

    def test_conflicts_cancelled_calendar(self):
        for text in ("釣行中止", "釣果表は誤り"):
            self.assertFalse(m.qualify(source(), text)["protocol_ready"])
        s = source()
        s["local_date"] = None
        self.assertFalse(m.qualify(s, "")["protocol_ready"])

    def test_conservative_or_clusters_unknown_author_not_global_union(self):
        def row(k, author, place, day="2024-06-12"):
            return {
                "unit_key": k,
                "local_date": day,
                "context": {"author_hash": author, "source_location_label": place},
            }

        rows = [
            row("1", "A", "X"),
            row("2", "A", "Y"),
            row("3", "B", "Y"),
            row("4", None, "Z"),
            row("5", None, "Q"),
        ]
        c = m.conservative_clusters(rows)
        self.assertEqual(c["1"], c["3"])
        self.assertNotEqual(c["4"], c["5"])
        c = m.conservative_clusters(rows, [("4", "5")])
        self.assertEqual(c["4"], c["5"])

    def test_raw_identity_sha_calendar_quantity_guards(self):
        raw = (
            '<div class="result_detail"><a href="choka_detail.php?s=1&amp;no=1">x</a><p class="day">2024年6月12日</p><table class="location_table"><tr><th>釣行者</th><td>synthetic</td></tr><tr><th>釣種</th><td>アユ</td></tr><tr><th>釣り場など</th><td>清流川</td></tr><tr><th>時間</th><td>08:00-16:00</td></tr></table><table class="result_table"><tr><td>アユ</td><td>12 - 20 cm</td><td>合計 24 匹</td></tr></table><p class="text">休憩。</p>'
        ).encode()
        s = list(japan_reports.reports(raw.decode()))[0]
        r = {
            "unit_key": "1",
            "local_date": s["local_date"],
            "context": {
                "author_hash": s["author_hash"],
                "source_target_label": "アユ",
                "source_location_label": "清流川",
                "reported_window_seconds": s["reported_window_seconds"],
            },
            "outcomes": {"reported_catches": {"entries": s["catches"]}},
        }
        asset = {"sha256": hashlib.sha256(raw).hexdigest(), "bytes": len(raw)}
        m.checked_source(r, raw, asset)
        for field, value in (("local_date", "2024-06-13"), ("unit_key", "9")):
            bad = copy.deepcopy(r)
            bad[field] = value
            with self.assertRaises(ValueError):
                m.checked_source(bad, raw, asset)
        with self.assertRaises(ValueError):
            m.checked_source(r, raw + b" ", asset)
        bad = copy.deepcopy(r)
        bad["outcomes"]["reported_catches"]["entries"][0]["reported_total"] = 20
        with self.assertRaises(ValueError):
            m.checked_source(bad, raw, asset)


class LoaderTests(unittest.TestCase):
    def test_pure_existing_overlay_and_changed_raw_rejected(self):
        import json
        import socket
        import tempfile
        from pathlib import Path
        from unittest.mock import patch

        raw = (
            '<div class="result_detail"><a href="choka_detail.php?s=1&amp;no=1">x</a><p class="day">2024年6月12日</p><table class="location_table"><tr><th>釣行者</th><td>synthetic</td></tr><tr><th>釣種</th><td>アユ</td></tr><tr><th>釣り場など</th><td>清流川</td></tr><tr><th>時間</th><td>08:00-16:00</td></tr></table><table class="result_table"><tr><td>アユ</td><td>12 - 20 cm</td><td>合計 24 匹</td></tr></table><p class="text">休憩。</p>'
        ).encode()
        s = list(japan_reports.reports(raw.decode()))[0]
        row = {
            "source_id": "casting_staff_reports",
            "unit_key": "1",
            "kind": "angling_report",
            "local_date": s["local_date"],
            "context": {
                "author_hash": s["author_hash"],
                "source_target_label": "アユ",
                "source_location_label": "清流川",
                "reported_window_seconds": s["reported_window_seconds"],
                "companions_status": s["companions_status"],
            },
            "outcomes": {"reported_catches": {"entries": s["catches"]}},
        }
        original = copy.deepcopy(row)
        with tempfile.TemporaryDirectory() as folder:
            root, data = Path(folder) / "repo", Path(folder) / "custom-data-name"
            public = root / "tools/bite_research"
            public.mkdir(parents=True)
            for p in (
                data / "japan-reports-20261130",
                data / "japan-target-applicability-20261130",
                data / "japan-scope-candidates-v2-20261130",
            ):
                p.mkdir(parents=True)
            sha = hashlib.sha256(raw).hexdigest()
            asset = {
                "path": "page.html",
                "sha256": sha,
                "bytes": len(raw),
                "url": "https://castingnet.jp/choka/search.php?fish=ayu",
            }
            (public / "japan_report_sources.json").write_text(json.dumps({"assets": [asset]}))
            (public / "japan_scope_batch7.json").write_text('{"reports": []}')
            (data / "japan-scope-candidates-v2-20261130/candidate-flags.json").write_text(
                json.dumps(
                    [
                        {
                            "report_id": "1",
                            "source_asset_path": "page.html",
                            "source_asset_sha256": sha,
                        }
                    ]
                )
            )
            page = data / "japan-reports-20261130/page.html"
            page.write_bytes(raw)
            (data / "japan-target-applicability-20261130/mie-ayu.html").write_bytes(
                b"synthetic ecology"
            )

            fixture_pins = {
                "catalogue": hashlib.sha256(
                    (public / "japan_report_sources.json").read_bytes()
                ).hexdigest(),
                "index": hashlib.sha256(
                    (data / "japan-scope-candidates-v2-20261130/candidate-flags.json").read_bytes()
                ).hexdigest(),
                "peer_review": hashlib.sha256(
                    (public / "japan_scope_batch7.json").read_bytes()
                ).hexdigest(),
            }

            def factory(*args, **kwargs):
                raise AssertionError("existing-only adapter must not create units")

            with (
                patch.object(m, "MIE_SHA", hashlib.sha256(b"synthetic ecology").hexdigest()),
                patch.object(m, "PINS", fixture_pins),
                patch.object(socket, "socket", side_effect=AssertionError("network forbidden")),
                patch.object(
                    Path, "write_bytes", side_effect=AssertionError("loader must not write")
                ),
                patch.object(
                    Path, "write_text", side_effect=AssertionError("loader must not write")
                ),
            ):
                overlays, audit, inventory = m.load_extension(factory, [row], root, data)
                self.assertEqual(audit["candidate_reports"], 1)
                self.assertEqual(overlays[0]["unit_key"], "1")
                self.assertTrue(
                    overlays[0]["context"]["casting_ayu_report_window"]["protocol_ready"]
                )
                self.assertNotIn("rate_ready", overlays[0])
                self.assertEqual(row, original)
                self.assertEqual(inventory[0]["bytes"], len(raw))
            page.write_bytes(raw + b"changed")
            with (
                patch.object(m, "MIE_SHA", hashlib.sha256(b"synthetic ecology").hexdigest()),
                patch.object(m, "PINS", fixture_pins),
            ):
                with self.assertRaises(ValueError):
                    m.load_extension(factory, [row], root, data)
