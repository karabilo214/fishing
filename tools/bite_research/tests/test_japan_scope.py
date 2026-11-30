"""Curated scope evidence verifies exact source boundaries without converting hints into sessions."""

import copy
import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.japan_scope import TARGETS, review_sources


def document(
    key="1",
    count="合計 5 匹",
    narrative="私の釣果は5匹。14時で終了。",
    target="ワカサギ",
    companion="なし",
):
    return f"""<div class="result_detail">
    <a href="https://castingnet.jp/shop/choka_detail.php?s=1&amp;no={key}">detail</a>
    <p class="day">2026年11月25日</p>
    <table class="result_table"><tr><th>{target}</th><td>5 - 10 cm</td><td>{count}</td></tr></table>
    <table class="location_table">
    <tr><th>釣行者</th><td>PRIVATE PERSON</td></tr>
    <tr><th>同行者</th><td>{companion}</td></tr>
    <tr><th>釣り場など</th><td>山中湖 PRIVATE DETAIL</td></tr>
    <tr><th>釣種</th><td>{target}</td></tr>
    <tr><th>時間</th><td>6:00～14:00</td></tr></table>
    <p class="clearfix text">{narrative}</p></div>"""


def item():
    return {
        "report_id": "1",
        "source_id": "casting_staff_reports",
        "source_url": "https://castingnet.jp/shop/choka_detail.php?s=1&no=1",
        "source_asset_path": "page.html",
        "source_asset_sha256": None,
        "profile_id": "wakasagi",
        "group_candidate": "planktivores",
        "source_time_label": "6:00～14:00",
        "reported_window_seconds": 28800,
        "table_target_count": 5,
        "table_target_ranges": [],
        "catch_scope": "individual",
        "temporal_scope": "explicit_ending",
        "individual_reported_count": 5,
        "party_reported_count": None,
        "explicit_party_size": None,
        "narrative_locators": ["私の釣果は5匹", "14時で終了"],
        "source_companion_marker": "なし",
        "source_public_waterbody_fragment": "山中湖",
        "meaning": "Reviewed individual final quantity and clock window; no full narrative retained.",
    }


class JapanScopeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.targets = json.loads(TARGETS.read_text())

    def run_fixture(self, raw=None, reviewed=None, *, corrupt=False):
        raw = (document() if raw is None else raw).encode()
        reviewed = item() if reviewed is None else reviewed
        asset = {
            "path": "page.html",
            "bytes": len(raw),
            "sha256": hashlib.sha256(raw).hexdigest(),
        }
        reviewed["source_asset_sha256"] = asset["sha256"]
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "page.html").write_bytes(raw if not corrupt else b"changed")
            return review_sources(root, {"reports": [reviewed]}, {"assets": [asset]}, self.targets)

    def test_verified_individual_elapsed_interval_is_visible_without_net_effort_or_quota(self):
        rows, audit = self.run_fixture()
        self.assertEqual(len(rows), 1)
        row = rows[0]
        self.assertTrue(row["individual_closed_reported_interval_review_supported"])
        self.assertEqual(row["reported_elapsed_individual_catch_per_hour"], 0.625)
        self.assertIn("not_net_active_rod_time", row["effort_basis"])
        self.assertEqual(row["quota_added"], 0)
        self.assertFalse(row["binary_trip_success_calibration"])
        self.assertNotIn("PRIVATE", json.dumps(rows))
        self.assertEqual(
            audit["groups"]["planktivores"]["individual_closed_reported_intervals_supported"], 1
        )

    def test_personal_range_outcome_is_recovered_once_without_midpoint_or_other_person(self):
        reviewed = item()
        reviewed.update(table_target_count=None, table_target_ranges=[[5, 6]])
        rows, audit = self.run_fixture(
            raw=document(count="5 - 6 匹", narrative="他の参加者6匹。私の釣果は5匹。14時で終了。"),
            reviewed=reviewed,
        )
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["individual_reported_count"], 5)
        self.assertTrue(rows[0]["personal_quantity_recovered_from_range"])
        self.assertIsNone(rows[0]["table_target_count"])
        self.assertEqual(
            audit["groups"]["planktivores"]["personal_quantities_recovered_from_ranges"], 1
        )

    def test_party_total_does_not_allocate_fish_or_person_hours(self):
        reviewed = item()
        reviewed.update(
            catch_scope="party",
            temporal_scope="reported_window_only",
            individual_reported_count=None,
            party_reported_count=20,
            explicit_party_size=2,
            table_target_count=20,
            narrative_locators=["二人で20匹"],
            source_companion_marker=None,
        )
        rows, _ = self.run_fixture(
            raw=document(
                count="合計 20 匹", narrative="二人で20匹。", companion="PRIVATE COMPANION"
            ),
            reviewed=reviewed,
        )
        self.assertIsNone(rows[0]["individual_reported_count"])
        self.assertIsNone(rows[0]["reported_elapsed_individual_catch_per_hour"])
        self.assertFalse(rows[0]["individual_quantity_window_review_supported"])

    def test_narrative_person_count_conflict_remains_unresolved(self):
        reviewed = item()
        reviewed.update(
            catch_scope="individual_conflict",
            individual_reported_count=3,
            narrative_locators=["私の釣果は3匹"],
        )
        rows, _ = self.run_fixture(raw=document(narrative="私の釣果は3匹。"), reviewed=reviewed)
        self.assertEqual(rows[0]["table_target_count"], 5)
        self.assertEqual(rows[0]["individual_reported_count"], 3)
        self.assertFalse(rows[0]["individual_quantity_window_review_supported"])
        self.assertIsNone(rows[0]["reported_elapsed_individual_catch_per_hour"])

    def test_mid_session_count_and_decoy_fee_are_not_automatic_full_trip_corrections(self):
        for scope, temporal, phrase in [
            ("individual_mid_session", "mid_session_number_only", "お昼の時点で私は3匹"),
            ("unresolved", "reported_window_only", "2500円(オトリ込み)"),
            ("unresolved", "reported_window_only", "仲間の一人です"),
            ("unresolved", "reported_window_only", "自分は1本半のタナ"),
        ]:
            with self.subTest(scope=scope, phrase=phrase):
                reviewed = item()
                reviewed.update(
                    catch_scope=scope,
                    temporal_scope=temporal,
                    individual_reported_count=None,
                    narrative_locators=[phrase],
                    source_companion_marker=None,
                )
                rows, _ = self.run_fixture(raw=document(narrative=phrase), reviewed=reviewed)
                self.assertEqual(rows[0]["table_target_count"], 5)
                self.assertFalse(rows[0]["individual_closed_reported_interval_review_supported"])
                self.assertIsNone(rows[0]["reported_elapsed_individual_catch_per_hour"])

    def test_evidence_does_not_leak_from_another_report_on_the_same_page(self):
        raw = document(narrative="No supporting statement.") + document(key="2")
        with self.assertRaisesRegex(ValueError, "locator"):
            self.run_fixture(raw=raw)

    def test_raw_checksum_and_explicit_solo_declaration_are_verified(self):
        with self.assertRaises(ValueError):
            self.run_fixture(corrupt=True)
        with self.assertRaisesRegex(ValueError, "solo marker"):
            self.run_fixture(raw=document(companion="PRIVATE COMPANION"))

    def test_changed_clock_target_or_source_quantity_fails(self):
        for key, value in [
            ("reported_window_seconds", 1),
            ("table_target_count", 999),
            ("profile_id", "ayu"),
            ("source_public_waterbody_fragment", "岩洞湖"),
        ]:
            reviewed = copy.deepcopy(item())
            reviewed[key] = value
            with self.subTest(field=key), self.assertRaises(ValueError):
                self.run_fixture(reviewed=reviewed)
