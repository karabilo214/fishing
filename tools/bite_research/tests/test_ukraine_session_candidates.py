"""Synthetic scope and privacy regressions; source prose is never a public fixture."""

import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.eurasia_new_sessions import posts
from tools.bite_research.ukraine_session_candidates import (
    build_queue,
    clean_body,
    evidence,
    scan_text,
)


class CandidateTests(unittest.TestCase):
    def scan(self, source):
        return scan_text(clean_body(source))

    def test_personal_count_and_window(self):
        r = self.scan("Я поймал 5 карасей. Ловил с 7:30 до 11:00.")
        self.assertEqual(r["counts"][0]["minimum"], 5)
        self.assertEqual(r["counts"][0]["actor_scope"], "author_explicit")
        self.assertEqual(r["windows"][0]["elapsed_seconds_candidate"], 12600)
        self.assertTrue(r["candidate_only"])
        self.assertEqual(r["quota_added"], 0)

    def test_party_total_never_divided(self):
        r = self.scan("Мы поймали 6 карасей на двоих.")
        self.assertEqual(r["counts"][0]["minimum"], 6)
        self.assertEqual(r["counts"][0]["actor_scope"], "party_explicit")
        self.assertEqual(len(r["counts"]), 1)

    def test_other_actor_not_overridden_by_narrator_earlier_in_clause(self):
        r = self.scan("Я рыбачил рядом, у друга 5 карасей.")
        self.assertEqual(r["counts"][0]["actor_scope"], "other_actor_or_comparison")

    def test_partial_stage_not_final_total(self):
        r = self.scan("До обеда я поймал 3 плотвы. Потом поймал 2 карася.")
        self.assertEqual(r["counts"][0]["timing_scope"], "partial_stage_candidate")
        self.assertNotIn("reported_total_count", r)

    def test_two_days_not_one_or_two_synthetic_sessions(self):
        r = self.scan("Вчера я поймал 3 карася. Сегодня я поймал 5 карасей.")
        self.assertTrue(r["features"]["multiple_days_or_comparison"])
        self.assertEqual(len(r["counts"]), 2)
        self.assertNotIn("sessions", r)

    def test_zero_catch_distinct_from_no_bites(self):
        r = self.scan("Я не поймал ни одной рыбы. Ни одной поклевки.")
        kinds = {item["kind"] for item in r["counts"]}
        self.assertIn("zero_catch_phrase_candidate", kinds)
        self.assertIn("zero_bites_phrase_candidate", kinds)
        self.assertNotIn("fish_count_candidate", kinds)

    def test_target_specific_absence_not_full_zero(self):
        r = self.scan("Щуку я не поймал, но поймал 2 окуня.")
        self.assertFalse(any(item["kind"] == "zero_catch_phrase_candidate" for item in r["counts"]))

    def test_caught_species_never_automatic_target(self):
        r = self.scan("Я поймал 3 карася.")
        self.assertEqual(r["target_candidates"], [])
        self.assertTrue(r["features"]["mixed_priority_mention"])

    def test_explicit_target_candidate_priority_without_scientific_taxon(self):
        r = self.scan("Я приехал ловить карася. Ловил с 7 до 11.")
        self.assertTrue(r["features"]["mixed_priority_target_phrase"])
        self.assertNotIn("target_taxa", r)

    def test_plans_are_not_current_catches(self):
        r = self.scan("Если я поймал бы 5 карасей. Планирую ловить карася.")
        self.assertEqual(r["counts"], [])
        self.assertFalse(r["features"]["mixed_priority_target_phrase"])

    def test_bait_purchase_not_catch(self):
        r = self.scan("Я купил 5 карасей на живца.")
        self.assertEqual(r["counts"][0]["kind"], "bait_or_purchase_quantity_candidate")

    def test_depth_mass_and_anglers_not_fish_or_clock_effort(self):
        r = self.scan("Глубина с 2 до 5 метров. Вес 3 кг. На берегу 7 рыбаков.")
        self.assertEqual(r["counts"], [])
        self.assertEqual(r["windows"], [])

    def test_hyphenated_clock_and_no_preposition(self):
        r = self.scan("Ловил с 7-30 до 11-00. Ещё окно 12:00-13:30.")
        self.assertEqual(
            [item["elapsed_seconds_candidate"] for item in r["windows"]], [12600, 5400]
        )

    def test_overnight_clock_does_not_invent_date(self):
        r = self.scan("Рыбачил с 20:00 до 06:00.")
        self.assertIsNone(r["windows"][0]["elapsed_seconds_candidate"])
        self.assertEqual(r["windows"][0]["scope"], "overnight_or_date_unresolved")
        self.assertNotIn("fishing_local_date", r)

    def test_quote_and_script_content_not_narrator_facts(self):
        r = self.scan(
            "<blockquote>Я поймал 99 карасей.</blockquote><script>Я поймал 88 карасей.</script>Я поймал 3 карася."
        )
        self.assertEqual([item["minimum"] for item in r["counts"]], [3])

    def test_no_names_places_or_source_text_in_output(self):
        r = self.scan("PRIVATEPERSON PRIVATEPLACE. Я поймал 3 карася.")
        value = json.dumps(r)
        self.assertNotIn("private", value.casefold())
        self.assertNotIn("поймал", value)
        self.assertNotIn("quote", value)

    def test_per_person_phrase_not_party_total_or_extra_sessions(self):
        r = self.scan("Мы поймали по 2 щуки.")
        self.assertEqual(r["counts"][0]["count_scope"], "per_person_phrase_candidate")
        self.assertEqual(r["counts"][0]["minimum"], 2)

    def test_positive_and_zero_claims_kept_for_scope_review(self):
        r = self.scan("Я до обеда ничего не поймал. Потом я поймал 2 карася. Ловил с 7 до 12.")
        self.assertTrue(r["features"]["positive_and_zero_claims_require_scope_review"])
        self.assertFalse(r["features"]["personal_quantity_window_candidate"])

    def test_range_and_approximation_not_averaged(self):
        r = self.scan("Я поймал 5-7 карасей. Потом я поймал около 4 плотвиц.")
        self.assertEqual((r["counts"][0]["minimum"], r["counts"][0]["maximum"]), (5, 7))
        self.assertEqual(r["counts"][1]["precision"], "approximate")

    def test_locators_reconstruct_only_normalized_source(self):
        text = clean_body("Я поймал 3 карася.")
        fact = scan_text(text)["counts"][0]
        locator = fact["evidence"]
        self.assertEqual(locator, evidence(text, locator["start"], locator["end"]))

    def test_verified_post_excluded_from_new_queue_and_gold_is_evaluated(self):
        def post(body, hour):
            return (
                '<div class="post"><div class="username">PRIVATE</div><div class="date">01.04.2017, '
                + hour
                + '</div><div class="posttext">'
                + body
                + "</div></div><hr />"
            )

        document = post("Я поймал 3 карася.", "10:00") + post("Я поймал 5 карасей.", "12:00")
        data = document.encode("cp1251")
        metadata = list(posts(document))
        asset = {
            "path": "fixture.html",
            "bytes": len(data),
            "sha256": hashlib.sha256(data).hexdigest(),
            "role": "forum_archive",
        }
        annotation = {
            "asset_path": "fixture.html",
            "post_ordinal": 0,
            "source_body_sha256": metadata[0]["source_body_sha256"],
            "catch_scope": "author",
            "reported_total_count": 3,
        }
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "fixture.html").write_bytes(data)
            queue, audit = build_queue(
                root,
                {"assets": [asset], "reviewed_reports": [annotation]},
                {"reviewed_reports": []},
            )
        self.assertEqual(audit["verified_posts_excluded"], 1)
        self.assertEqual(len(queue), 1)
        self.assertEqual(queue[0]["source_post_key"], metadata[1]["source_post_key"])
        self.assertNotIn(
            metadata[0]["source_post_key"], {item["source_post_key"] for item in queue}
        )


if __name__ == "__main__":
    unittest.main()
