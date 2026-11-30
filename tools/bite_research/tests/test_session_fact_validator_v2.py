"""Synthetic precision, per-quantity actor binding and lexical numeric regressions."""

import unittest

from tools.bite_research.session_fact_extractor import validate as validate_v1
from tools.bite_research.session_fact_validator_v2 import (
    compare_development,
    count_values,
    validate,
    validate_batch,
)


def fact(evidence, count, **changes):
    return {
        "kind": "catch_count",
        "scope": "personal",
        "count_basis": "personal_capture",
        "timing_scope": "unknown",
        "minimum": count,
        "maximum": count,
        "evidence": evidence,
        **changes,
    }


class SessionFactValidatorV2Tests(unittest.TestCase):
    def test_approximate_point_has_no_invented_exact_bounds(self):
        source = "自分は10匹程。"
        result = validate({"facts": [fact(source, 10)]}, source)
        self.assertEqual(len(result["facts"]), 1)
        self.assertIsNone(result["facts"][0]["minimum"])
        self.assertIsNone(result["facts"][0]["maximum"])
        self.assertEqual(result["facts"][0]["measurement"]["point"], 10)

    def test_nearby_first_person_does_not_own_companion_quantity(self):
        source = "僕が10匹釣った時には、すでに50匹。"
        result = validate({"facts": [fact(source, 50)]}, source)
        self.assertEqual(result["facts"][0]["scope"], "unknown")

    def test_thousands_separator_is_grounded_as_one_count(self):
        source = "私は1,634匹。"
        result = validate({"facts": [fact(source, 1634)]}, source)
        self.assertEqual(len(result["facts"]), 1)
        self.assertEqual(result["facts"][0]["minimum"], 1634)

    def test_japanese_one_is_grounded_only_as_explicit_fish_counter(self):
        source = "僕は最初の一匹を釣りました。"
        result = validate(
            {
                "facts": [
                    fact(source, 1, count_basis="intermediate_count", timing_scope="partial_stage")
                ]
            },
            source,
        )
        self.assertEqual(len(result["facts"]), 1)
        self.assertEqual(result["facts"][0]["minimum"], 1)

    def test_explicit_capture_verb_is_count_grounding_not_a_loss(self):
        source = "私は1キャッチ1バラシ。"
        result = validate({"facts": [fact(source, 1)]}, source)
        self.assertEqual(len(result["facts"]), 1)
        self.assertEqual(result["facts"][0]["minimum"], 1)

    def test_consecutive_hits_are_preserved_separately_from_caught_fish(self):
        source = "自分に2連発。"
        result = validate({"facts": [fact(source, 2)]}, source)
        self.assertEqual(len(result["facts"]), 1)
        self.assertEqual(result["facts"][0]["measurement"]["kind"], "consecutive_hit_events")
        self.assertIsNone(result["facts"][0]["minimum"])

    def test_soft_comma_with_one_quantity_and_unchanged_self_subject(self):
        source = "私は竿を持ち替え、新べら18枚で終了。"
        result = validate({"facts": [fact(source, 18, timing_scope="explicit_ending")]}, source)
        self.assertEqual(result["facts"][0]["scope"], "personal")

    def test_suffix_decoy_inclusion_is_separate_from_natural_catch(self):
        source = "私は17匹(オトリ込み)で終了。"
        result = validate(
            {"facts": [fact(source, 17, count_basis="decoy_inclusive_score")]}, source
        )
        self.assertEqual(result["facts"][0]["measurement"]["kind"], "decoy_inclusive_score")
        self.assertIsNone(result["facts"][0]["minimum"])

    def test_decoy_basis_requires_source_confirmation(self):
        source = "私は17匹。"
        result = validate(
            {"facts": [fact(source, 17, count_basis="decoy_inclusive_score")]}, source
        )
        self.assertEqual(result["facts"][0]["count_basis"], "unknown")

    def test_japanese_one_does_not_mean_margin_bundle_or_rate_catch(self):
        self.assertEqual(count_values("一匹"), {1})
        for text in ["一匹差", "一束", "時速一匹", "一時間", "1バラシ", "2連発", "-1匹"]:
            with self.subTest(text=text):
                self.assertEqual(count_values(text), set())
        rate = validate({"facts": [fact("私は時速一匹。", 1)]}, "私は時速一匹。")
        self.assertEqual(rate["facts"][0]["measurement"]["kind"], "rate")
        self.assertIsNone(rate["facts"][0]["minimum"])
        self.assertFalse(rate["facts"][0]["whole_catch_candidate"])
        self.assertEqual(validate({"facts": [fact("私は一束。", 1)]}, "私は一束。")["facts"], [])

    def test_margin_is_a_separate_measurement(self):
        source = "私は1匹差で敗北。"
        output = validate({"facts": [fact(source, 1)]}, source)["facts"][0]
        self.assertEqual(output["measurement"]["kind"], "difference")
        self.assertEqual(output["measurement"]["point"], 1)
        self.assertIsNone(output["minimum"])
        self.assertNotEqual(output["count_basis"], "personal_capture")

    def test_global_solo_or_self_marker_cannot_restore_local_actor(self):
        for source in ["私は釣りに行った。18枚で終了。", "次はソロ釣行予定。18枚で終了。"]:
            with self.subTest(source=source):
                output = validate({"facts": [fact("18枚で終了。", 18)]}, source)["facts"][0]
                self.assertEqual(output["scope"], "unknown")
                self.assertEqual(output["minimum"], 18)

    def test_each_quantity_owns_its_clause_and_role(self):
        source = "私は351匹、[ENTITY_A]は471匹。"
        own = validate({"facts": [fact(source, 351)]}, source)["facts"][0]
        other = validate({"facts": [fact(source, 471)]}, source)["facts"][0]
        self.assertEqual(own["scope"], "personal")
        self.assertEqual(other["scope"], "unknown")
        child = "私の子供は20枚。"
        self.assertEqual(
            validate({"facts": [fact(child, 20)]}, child)["facts"][0]["scope"], "unknown"
        )
        party = "私と友人で10匹。"
        self.assertEqual(
            validate({"facts": [fact(party, 10)]}, party)["facts"][0]["scope"], "unknown"
        )

    def test_clipped_quote_cannot_hide_approximation(self):
        source = "私の釣果は10匹程。"
        output = validate({"facts": [fact("私の釣果は10匹", 10)]}, source)["facts"][0]
        self.assertEqual(output["measurement"]["kind"], "approximate_point")
        self.assertIsNone(output["minimum"])

    def test_repeated_quote_with_incompatible_context_stays_ambiguous(self):
        source = "私の釣果は10匹程。私の釣果は10匹。"
        output = validate({"facts": [fact("私の釣果は10匹", 10)]}, source)["facts"][0]
        self.assertEqual(output["measurement"]["kind"], "ambiguous_quantity_context")
        self.assertFalse(output["whole_catch_candidate"])

    def test_open_bound_and_unknown_decoy_purchase_do_not_invent_values(self):
        source = "40匹以上。"
        output = validate({"facts": [fact(source, 40, maximum=None)]}, source)["facts"][0]
        self.assertEqual((output["minimum"], output["maximum"]), (40, None))
        self.assertEqual(output["measurement"]["kind"], "lower_bound")
        source = "おとり鮎を買い。"
        proposal = fact(source, None, kind="decoy_count", count_basis="live_decoys")
        output = validate({"facts": [proposal]}, source)["facts"][0]
        self.assertEqual(output["measurement"]["kind"], "unquantified_decoy_presence")
        self.assertIsNone(output["measurement"]["point"])
        self.assertEqual(validate({"facts": [fact(source, 2)]}, source)["facts"], [])

    def test_bare_inclusive_score_has_no_automatic_decoy_subtraction(self):
        source = "私は込み17匹。"
        output = validate(
            {"facts": [fact(source, 17, count_basis="decoy_inclusive_score")]}, source
        )["facts"][0]
        self.assertEqual(output["measurement"]["kind"], "inclusive_score_unresolved_basis")
        self.assertEqual(output["measurement"]["point"], 17)
        self.assertIsNone(output["minimum"])
        self.assertNotEqual(output["count_basis"], "personal_capture")

    def test_range_endpoint_is_not_exact_personal_result(self):
        source = "8 - 18匹。"
        output = validate({"facts": [fact(source, 8)]}, source)["facts"][0]
        self.assertEqual(output["measurement"]["kind"], "range_endpoint_only")
        self.assertIsNone(output["minimum"])
        full = validate(
            {"facts": [fact(source, 8, maximum=18, scope="unknown", count_basis="table_reported")]},
            source,
        )["facts"][0]
        self.assertEqual((full["minimum"], full["maximum"]), (8, 18))

    def test_non_fish_unit_and_invalid_number_are_not_grounded_as_counts(self):
        for text, number in [("私は18尺。", 18), ("私は46kg。", 46), ("私は1,63匹。", 163)]:
            with self.subTest(text=text):
                self.assertEqual(validate({"facts": [fact(text, number)]}, text)["facts"], [])
        source = "私は5匹。"
        self.assertEqual(validate({"facts": [fact(source, True)]}, source)["facts"], [])
        self.assertEqual(validate({"facts": [fact("別の引用", 5)]}, source)["facts"], [])

    def test_partial_stage_cannot_be_whole_catch(self):
        source = "私は午前中3匹。"
        output = validate(
            {
                "facts": [
                    fact(source, 3, count_basis="intermediate_count", timing_scope="partial_stage")
                ]
            },
            source,
        )["facts"][0]
        self.assertEqual(output["measurement"]["kind"], "partial_stage_count")
        self.assertFalse(output["whole_catch_candidate"])

    def test_batch_identity_and_source_grounding_remain_atomic(self):
        sources = [{"source_id": "a", "text": "私は8匹。"}, {"source_id": "b", "text": "私は9匹。"}]
        result = {
            "sources": [
                {"source_id": "a", "facts": [fact("私は9匹。", 9)]},
                {"source_id": "b", "facts": [fact("私は9匹。", 9)]},
            ]
        }
        output = validate_batch(result, sources)
        self.assertEqual(output["sources"][0]["facts"], [])
        self.assertEqual(len(output["sources"][1]["facts"]), 1)
        self.assertFalse(output["verified_session_created"])
        with self.assertRaises(ValueError):
            validate_batch({"sources": result["sources"][:1]}, sources)
        with self.assertRaises(ValueError):
            validate_batch({"sources": [result["sources"][0], result["sources"][0]]}, sources)

    def test_morning_ending_is_a_stage_even_if_model_says_final(self):
        source = "私は午前中3匹で終了。午後に再開。"
        output = validate(
            {"facts": [fact("私は午前中3匹で終了。", 3, timing_scope="explicit_ending")]}, source
        )["facts"][0]
        self.assertEqual(output["measurement"]["kind"], "partial_stage_count")
        self.assertFalse(output["whole_catch_candidate"])

    def test_earlier_subtotal_does_not_change_later_explicit_personal_total(self):
        source = "午後は4匹・・・私の釣果は7匹。"
        output = validate({"facts": [fact("私の釣果は7匹。", 7)]}, source)["facts"][0]
        self.assertEqual(output["measurement"]["kind"], "exact_count")
        self.assertEqual(output["count_basis"], "personal_capture")

    def test_development_audit_does_not_call_numeric_recovery_an_actor_upgrade(self):
        source = "私は1,634匹。"
        proposal = fact(source, 1634)
        raw = [{"source_id": "s", "facts": [proposal]}]
        old = [{"source_id": "s", **validate_v1({"facts": [proposal]}, source)}]
        new = [{"source_id": "s", **validate({"facts": [proposal]}, source)}]
        _, audit = compare_development(
            raw, old, new, {"s": source}, {"s": {"human_reviewed_personal_exact_count": 1634}}
        )
        self.assertEqual(audit["scope_unknown_to_personal_upgrades"], [])
        self.assertEqual(audit["v1_sources_with_personal_exact_gold_match"], 0)
        self.assertEqual(audit["v2_sources_with_personal_exact_gold_match"], 1)

    def test_development_audit_preserves_previously_unknown_actor(self):
        source, quote = "私は釣りに行った。18匹で終了。", "18匹で終了。"
        proposal = fact(quote, 18)
        raw = [{"source_id": "s", "facts": [proposal]}]
        old = [{"source_id": "s", **validate_v1({"facts": [proposal]}, source)}]
        new = [{"source_id": "s", **validate({"facts": [proposal]}, source)}]
        _, audit = compare_development(
            raw, old, new, {"s": source}, {"s": {"human_reviewed_personal_exact_count": 18}}
        )
        self.assertEqual(len(audit["manually_matching_but_actor_uncertain_totals_kept_unknown"]), 1)
        self.assertEqual(audit["scope_unknown_to_personal_upgrades"], [])


if __name__ == "__main__":
    unittest.main()
