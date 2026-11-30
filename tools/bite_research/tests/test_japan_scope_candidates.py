"""Candidate extraction is deterministic, privacy-safe and never automatic verification."""

import hashlib
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

from tools.bite_research.japan_scope_candidates import detect, evaluate, scan
from tools.bite_research.tests.test_japan_scope import document


class JapanScopeCandidatesTests(unittest.TestCase):
    def source(self, **changes):
        return {
            "report_id": "fixture",
            "local_date": "2026-11-25",
            "source_fields": {"釣種": "ワカサギ"},
            "reported_window_seconds": 28800,
            "companions_status": "not_reported",
            **changes,
        }

    def test_explicit_personal_quantity_and_ending_are_candidates_only(self):
        result = detect(["私の釣果は95匹。14時で終了。"], self.source())
        self.assertTrue(result["explicit_personal_quantity_candidate"])
        self.assertTrue(result["personal_quantity_with_clock_and_ending_candidate"])
        self.assertEqual(result["evidence"][0]["count"], 95)
        self.assertFalse(result["verified_scope"])
        self.assertEqual(result["quota_added"], 0)

    def test_thousands_separator_is_not_truncated_to_zero(self):
        result = detect(["私の釣果は1,000匹。終了。"], self.source())
        self.assertEqual(result["evidence"][0]["count"], 1000)
        self.assertEqual(result["evidence"][0]["numeric_locator"], "1,000匹")

    def test_table_quantity_does_not_prove_actor(self):
        source = self.source(catches=[{"reported_total": 100}])
        result = detect(["同行者が100匹。終了。"], source)
        self.assertFalse(result["explicit_personal_quantity_candidate"])
        self.assertFalse(result["personal_quantity_with_clock_and_ending_candidate"])

    def test_interim_and_decoy_counts_are_not_full_personal_quantity_flags(self):
        for narrative in ["午前中は私は6匹。午後に再開し終了。", "私は込み17匹。終了。"]:
            with self.subTest(narrative=narrative):
                result = detect([narrative], self.source())
                self.assertFalse(result["explicit_personal_quantity_candidate"])
                self.assertTrue(any(e.get("count") in {6, 17} for e in result["evidence"]))
        result = detect(["私は込み17匹。終了。"], self.source())
        self.assertEqual(result["evidence"][0]["count"], 17)
        self.assertIn("inclusive_decoy_measurement_cue", result["candidate_flags"])

    def test_goals_and_previous_or_hypothetical_zeros_stay_distinct(self):
        result = detect(
            ["私は目標200匹。昨日はボウズ。朝はボウズを覚悟しました。昼までゼロ。"], self.source()
        )
        self.assertFalse(result["explicit_personal_quantity_candidate"])
        zeros = [e for e in result["evidence"] if e["rule"] == "zero_phrase"]
        self.assertTrue(zeros[0]["noncurrent_or_hypothetical_context"])
        self.assertTrue(zeros[1]["noncurrent_or_hypothetical_context"])
        self.assertFalse(zeros[2]["noncurrent_or_hypothetical_context"])
        self.assertTrue(zeros[2]["partial_stage_context"])

    def test_ending_clock_and_break_cues_do_not_claim_window_alignment(self):
        result = detect(["休憩後に再開。16時半に納竿。"], self.source())
        clock = next(
            e for e in result["evidence"] if e["rule"] == "ending_clock_text_not_window_alignment"
        )
        self.assertEqual((clock["hour_literal"], clock["minute_literal"]), (16, 30))
        self.assertIn("break_restart_or_move_cue", result["candidate_flags"])
        self.assertFalse(result["trip_completeness_verified"])

    def test_missing_companions_and_future_solo_do_not_prove_solo(self):
        result = detect(["次回は単独釣行の予定。"], self.source())
        self.assertNotIn("current_solo_narrative_candidate", result["candidate_flags"])
        self.assertNotIn(
            "explicit_none_companion_field_not_whole_trip_proof", result["candidate_flags"]
        )

    def test_minimal_locators_do_not_export_names_contacts_or_full_prose(self):
        result = detect(["PRIVATE PERSON TEL 000-0000-0000。私の釣果は5匹。"], self.source())
        self.assertNotIn("PRIVATE", str(result))
        self.assertNotIn("000-0000", str(result))
        self.assertNotIn("私の釣果", str(result))

    def test_unknown_target_is_not_inferred_from_catch_and_not_exported_as_free_text(self):
        result = detect(
            ["私の釣果は5匹。"],
            self.source(
                source_fields={"釣種": "PRIVATE TARGET TEXT"},
                catches=[{"source_taxon": "ワカサギ"}],
            ),
        )
        self.assertIsNone(result["profile_id"])
        self.assertIsNone(result["group_candidate"])
        self.assertIsNone(result["source_target_label"])
        self.assertTrue(result["source_target_label_present"])
        self.assertNotIn("PRIVATE", str(result))

    def test_report_id_does_not_change_rules_or_ranking(self):
        first = detect(["私の釣果は5匹。終了。"], self.source())
        second = detect(["私の釣果は5匹。終了。"], self.source(report_id="different"))
        first.pop("report_id")
        second.pop("report_id")
        self.assertEqual(first, second)

    def test_actor_unresolved_ending_is_evaluated_separately(self):
        candidate = detect(["20匹で終了。"], self.source())
        gold = [
            {
                "report_id": "fixture",
                "catch_scope": "unresolved",
                "individual_reported_count": None,
                "actor_resolution_basis": "unresolved",
                "temporal_scope": "explicit_ending",
            }
        ]
        audit = evaluate([candidate], gold)
        self.assertEqual(
            audit["aggregate"]["actor_unresolved_quantity_at_ending"]["false_positive"], 1
        )
        self.assertEqual(audit["aggregate"]["explicit_personal_quantity"]["predicted_positive"], 0)
        self.assertIsNone(audit["zero_precision_estimate"])

    def test_scan_verifies_hashes_and_deduplicates_source_instances(self):
        raw = document(narrative="私の釣果は5匹。終了。").encode()
        assets = [
            {"path": name, "bytes": len(raw), "sha256": hashlib.sha256(raw).hexdigest()}
            for name in ["a.html", "b.html"]
        ]
        with TemporaryDirectory() as directory:
            root = Path(directory)
            for asset in assets:
                (root / asset["path"]).write_bytes(raw)
            # Empty reviewed target catalogue needs the actual schema; infer no taxa from catches.
            targets = {"profiles": []}
            rows, shortlist, audit = scan(root, {"assets": assets}, targets, [])
            self.assertEqual(len(rows), 1)
            self.assertEqual(rows[0]["pinned_source_instances"], 2)
            self.assertEqual(shortlist, [])
            self.assertEqual(audit["quota_added"], 0)
            (root / "b.html").write_bytes(b"changed")
            with self.assertRaises(ValueError):
                scan(root, {"assets": assets}, targets, [])

    def test_gold_evaluation_uses_reviewed_instance_not_first_duplicate(self):
        first = document(narrative="私の釣果は5匹。終了。").encode()
        second = document(narrative="私の釣果は6匹。終了。").encode()
        assets = [
            {"path": name, "bytes": len(raw), "sha256": hashlib.sha256(raw).hexdigest()}
            for name, raw in [("a.html", first), ("b.html", second)]
        ]
        gold = [
            {
                "report_id": "1",
                "source_asset_path": "b.html",
                "source_asset_sha256": assets[1]["sha256"],
                "catch_scope": "individual",
                "individual_reported_count": 6,
                "temporal_scope": "explicit_ending",
                "reported_window_seconds": 28800,
                "actor_resolution_basis": "explicit",
            }
        ]
        with TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "a.html").write_bytes(first)
            (root / "b.html").write_bytes(second)
            rows, _, audit = scan(root, {"assets": assets}, {"profiles": []}, gold)
            self.assertEqual(rows[0]["evidence"][0]["count"], 5)
            self.assertEqual(
                audit["gold_review"]["aggregate"]["explicit_personal_quantity"]["true_positive"], 1
            )
            self.assertEqual(audit["gold_flags_different_from_canonical_instance"], 1)
            gold[0]["source_asset_sha256"] = "changed"
            with self.assertRaises(ValueError):
                scan(root, {"assets": assets}, {"profiles": []}, gold)

    def test_missing_gold_report_is_an_error(self):
        with self.assertRaises(ValueError):
            evaluate([], [{"report_id": "missing"}])


if __name__ == "__main__":
    unittest.main()
