"""Meaning-based regressions are synthetic and never depend on private raw reports."""

import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.japan_scope import TARGETS
from tools.bite_research.japan_scope_candidates import detect as frozen_detect
from tools.bite_research.japan_scope_candidates_v2 import detect, scan
from tools.bite_research.tests.test_japan_scope import document


class JapanScopeCandidatesV2Tests(unittest.TestCase):
    def source(self):
        return {
            "report_id": "synthetic",
            "local_date": "2026-11-25",
            "source_fields": {"釣種": "アユ"},
            "reported_window_seconds": 28800,
            "companions_status": "not_reported",
        }

    def guarded(self, text, reason, count):
        result = detect([text], self.source())
        self.assertFalse(result["explicit_personal_quantity_candidate"])
        self.assertIn(reason, result["v2_scope_guard_reasons"])
        self.assertTrue(any(e.get("count") == count for e in result["evidence"]))
        self.assertEqual(result["quota_added"], 0)

    def test_losing_margin_is_not_personal_catch(self):
        self.guarded("私は1匹差で敗北です。", "difference_not_catch_total", 1)

    def test_approximate_personal_count_is_retained_without_exact_claim(self):
        self.guarded("自分は10匹程。終了。", "approximate_or_bounded_quantity", 10)

    def test_rate_comparison_does_not_become_trip_total(self):
        self.guarded("他の人は時速17匹!私は13匹!", "rate_context_not_trip_total", 13)

    def test_first_day_in_multiday_post_is_not_whole_trip_quantity(self):
        self.guarded(
            "14日~17日の遠征。初日に移動。ここで自分は4匹確保。2日目はゼロ。最終日も終了。",
            "multiday_or_day_stage_not_single_session",
            4,
        )

    def test_second_location_quantity_is_retained_as_partial(self):
        self.guarded(
            "二か所で釣り。橋では案内を受け自分は3匹。", "location_or_move_stage_not_trip_total", 3
        )

    def test_initial_first_fish_does_not_survive_after_margin_is_guarded(self):
        result = detect(
            ["朝イチに同行者が1匹。ほどなく私も1匹。その後追加して私は1匹差で敗北。"], self.source()
        )
        self.assertFalse(result["explicit_personal_quantity_candidate"])
        self.assertTrue(any(e.get("count") == 1 for e in result["evidence"]))

    def test_explicit_final_total_after_rate_or_moves_stays_eligible(self):
        for text in [
            "時速17匹!最終釣果、私の釣果は50匹。終了。",
            "二か所で釣り。橋で移動後、合計私は20匹。終了。",
        ]:
            with self.subTest(text=text):
                self.assertTrue(
                    detect([text], self.source())["explicit_personal_quantity_candidate"]
                )

    def test_prior_first_fish_stage_does_not_poison_later_result_sentence(self):
        result = detect(["最初の一匹は苦戦。同行者94匹!自分は43匹。"], self.source())
        self.assertTrue(result["explicit_personal_quantity_candidate"])

    def test_single_second_day_report_is_not_automatically_multiday(self):
        result = detect(["二日目の釣り。私の釣果は3匹。終了。"], self.source())
        self.assertTrue(result["explicit_personal_quantity_candidate"])

    def test_approximate_count_with_spacing_is_still_retained(self):
        result = detect(["私の釣果は10 匹程。"], self.source())
        self.assertFalse(result["explicit_personal_quantity_candidate"])
        self.assertEqual(result["evidence"][0]["count"], 10)

    def test_frozen_result_and_all_numeric_facts_are_preserved(self):
        text = ["自分は10匹程。終了。"]
        old = frozen_detect(text, self.source())
        result = detect(text, self.source())
        self.assertTrue(result["explicit_personal_quantity_candidate_v1"])
        self.assertEqual(len(result["evidence"]), len(old["evidence"]))
        self.assertEqual(
            [e.get("count") for e in result["evidence"]], [e.get("count") for e in old["evidence"]]
        )

    def test_rules_are_not_report_id_specific(self):
        first = detect(["私は1匹差で敗北。"], self.source())
        second_source = self.source()
        second_source["report_id"] = "another-id"
        second = detect(["私は1匹差で敗北。"], second_source)
        first.pop("report_id")
        second.pop("report_id")
        self.assertEqual(first, second)

    def test_mixed_target_context_is_reviewable_without_claiming_actor(self):
        profile = {"id": "carp", "group_candidate": "mixed_feeders"}
        source = self.source()
        source["source_fields"] = {"釣種": "コイ"}
        result = detect(["終了。"], source, profile)
        self.assertTrue(result["mixed_explicit_target_context_review_candidate"])
        self.assertFalse(result["explicit_personal_quantity_candidate"])
        self.assertFalse(result["verified_scope"])
        self.assertEqual(result["quota_added"], 0)
        unknown = detect(["終了。"], self.source())
        self.assertFalse(unknown["mixed_explicit_target_context_review_candidate"])
        self.assertIsNone(unknown["group_candidate"])

    def test_partial_evidence_does_not_export_names_or_contacts(self):
        result = detect(["PRIVATE PERSON 000-0000-0000。私は1匹差で敗北。"], self.source())
        self.assertNotIn("PRIVATE", str(result))
        self.assertNotIn("000-0000", str(result))

    def test_scan_evaluates_gold_at_its_pinned_instance(self):
        raw_a = document(narrative="私の釣果は10匹程。終了。").encode()
        raw_b = document(narrative="私の釣果は5匹。終了。").encode()
        assets = [
            {"path": name, "bytes": len(raw), "sha256": hashlib.sha256(raw).hexdigest()}
            for name, raw in [("a.html", raw_a), ("b.html", raw_b)]
        ]
        gold = [
            {
                "report_id": "1",
                "source_asset_path": "b.html",
                "source_asset_sha256": assets[1]["sha256"],
                "catch_scope": "individual",
                "individual_reported_count": 5,
                "temporal_scope": "explicit_ending",
                "reported_window_seconds": 28800,
            }
        ]
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "a.html").write_bytes(raw_a)
            (root / "b.html").write_bytes(raw_b)
            rows, _, audit = scan(root, {"assets": assets}, {"profiles": []}, gold)
            self.assertFalse(rows[0]["explicit_personal_quantity_candidate"])
            self.assertEqual(rows[0]["pinned_source_instances"], 2)
            self.assertTrue(rows[0]["multiple_source_block_variants"])
            self.assertEqual(
                audit["development_comparison_not_held_out_accuracy"]["v2"]["aggregate"][
                    "explicit_personal_quantity"
                ]["true_positive"],
                1,
            )
            gold[0]["source_asset_sha256"] = "changed"
            with self.assertRaises(ValueError):
                scan(root, {"assets": assets}, {"profiles": []}, gold)

    def test_scan_adds_known_mixed_context_candidates_and_excludes_gold(self):
        raw = document(target="コイ", narrative="終了。", companion="").encode()
        asset = {
            "path": "fixture.html",
            "bytes": len(raw),
            "sha256": hashlib.sha256(raw).hexdigest(),
        }
        targets = json.loads(TARGETS.read_text())
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / asset["path"]).write_bytes(raw)
            rows, shortlist, audit = scan(root, {"assets": [asset]}, targets, [])
            self.assertEqual(len(shortlist), 1)
            self.assertEqual(shortlist[0]["group_candidate"], "mixed_feeders")
            self.assertFalse(rows[0]["verified_scope"])
            gold = [
                {
                    "report_id": "1",
                    "source_asset_path": asset["path"],
                    "source_asset_sha256": asset["sha256"],
                    "catch_scope": "unresolved",
                    "individual_reported_count": None,
                }
            ]
            _, shortlist, audit = scan(root, {"assets": [asset]}, targets, gold)
            self.assertEqual(shortlist, [])
            self.assertEqual(audit["excluded_reviewed_ids"], 1)
            self.assertEqual(audit["overlap_new_queue_with_gold"], 0)
            (root / asset["path"]).write_bytes(b"changed")
            with self.assertRaises(ValueError):
                scan(root, {"assets": [asset]}, targets, gold)


if __name__ == "__main__":
    unittest.main()
