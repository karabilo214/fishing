"""Synthetic semantic and source span checks; no private corpus dependencies."""

import unittest

from tools.bite_research.japan_personal_elapsed_candidates import extract
from tools.bite_research.japan_scope import normalized


def run(text, **changes):
    source = {
        "report_id": "synthetic",
        "local_date": "2026-06-01",
        "source_fields": {"時間": "8:00～16:00", "釣種": "アユ"},
        "reported_window_seconds": 28800,
        "companions_status": "not_reported",
    }
    source.update(changes)
    return extract([text], source, "a" * 64)


class PersonalElapsedTests(unittest.TestCase):
    def test_explicit_personal_ended_tuple_with_spans(self):
        text = "自分が1匹で終了。"
        output = run(text)
        fact = output["facts"][0]
        self.assertTrue(fact["tuple_candidate"])
        for field, expected in [("actor", "自分"), ("quantity", "1匹"), ("endpoint", "終了")]:
            a, b = fact["source_evidence"][field]
            self.assertEqual(normalized(text)[a:b], expected)
        self.assertFalse(output["rate_ready"])

    def test_source_elapsed_is_not_net_effort(self):
        output = run("私の最終釣果は12匹。")
        self.assertEqual(output["reported_elapsed_seconds"], 28800)
        self.assertEqual(output["tuple_candidates"], 1)
        self.assertIn("not_net_active", output["elapsed_unit"])

    def test_unknown_actor_table_is_not_promoted(self):
        self.assertEqual(run("12匹で終了。")["tuple_candidates"], 0)

    def test_explicit_solo_plus_ending(self):
        self.assertEqual(
            run("12匹で終了。", companions_status="explicit_none")["tuple_candidates"], 1
        )

    def test_companion_count_not_owned_by_nearby_first_person(self):
        output = run("僕は難しかった。友人さんは50匹で終了。")
        self.assertFalse(any(f["tuple_candidate"] for f in output["facts"]))

    def test_approximate_difference_rate_and_stage_are_retained(self):
        for text in [
            "私の最終釣果は約10匹。",
            "私が10匹差で終了。",
            "私は1時間で10匹で終了。",
            "私は午前中10匹で終了。",
        ]:
            output = run(text)
            self.assertTrue(output["facts"])
            self.assertFalse(any(f["tuple_candidate"] for f in output["facts"]))

    def test_decoy_party_multiday_and_correction_need_review(self):
        for text in [
            "自分はおとり込みで16匹で終了。",
            "私の釣果は2人で16匹で終了。",
            "初日。私の最終釣果は16匹。",
            "私の最終釣果は195匹。1匹混入。",
        ]:
            self.assertEqual(run(text)["tuple_candidates"], 0)

    def test_break_or_move_is_partial_not_discarded(self):
        output = run("昼食後再開。自分が5匹で終了。")
        self.assertEqual(len(output["facts"]), 1)
        self.assertEqual(output["tuple_candidates"], 1)
        self.assertIn(
            "reported_elapsed_includes_possible_break_or_move",
            output["facts"][0]["context_warnings"],
        )

    def test_explicit_zero_and_commas_and_japanese_unit_number(self):
        for text, n in [
            ("私は0匹で終了。", 0),
            ("私の最終釣果は1,634匹。", 1634),
            ("私は一匹で終了。", 1),
        ]:
            output = run(text)
            self.assertEqual(output["facts"][0]["count"], n)
            self.assertEqual(output["tuple_candidates"], 1)

    def test_explicit_ending_clock_conflict_blocks_tuple_not_quantity(self):
        output = run("私は5匹。14時で終了。私の最終釣果は5匹。")
        self.assertTrue(output["facts"])
        self.assertEqual(output["tuple_candidates"], 0)

    def test_missing_clock_keeps_outcome_without_candidate(self):
        output = run("私は0匹で終了。", reported_window_seconds=None)
        self.assertEqual(output["facts"][0]["count"], 0)
        self.assertEqual(output["tuple_candidates"], 0)


if __name__ == "__main__":
    unittest.main()
