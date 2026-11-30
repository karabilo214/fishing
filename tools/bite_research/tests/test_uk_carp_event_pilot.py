"""Source-conditional team-event formats must not become measured actual rod-hours."""

import unittest

from tools.bite_research.uk_carp_event_pilot import load, pair_hash, parse_event

SALT = b"x" * 32


def event(**changes):
    value = {
        "event_id": "synthetic2026",
        "reviewed_published_rank_count": 2,
        "declared_roster_size": 2,
        "event_specific_declared_48h": True,
        "locators": ["48 hours"],
        "source_calendar_dates": ["2026-09-18", "2026-09-20"],
        "source_conflicts": [],
        "source_url": "https://example.invalid/published-event",
        "source_asset_sha256": "a" * 64,
    }
    value.update(changes)
    return value


def document(first="10lb 8oz", second="0lb 0oz", same_pair=False):
    return (
        "<p>Pairs event,48 hours</p><p>1. Synthetic Alpha &amp; Synthetic Beta – "
        + first
        + "</p><p>2. "
        + (
            "Synthetic Alpha &amp; Synthetic Beta"
            if same_pair
            else "Synthetic Gamma &amp; Synthetic Delta"
        )
        + " – "
        + second
        + "</p>"
    )


class UKCarpEventPilotTests(unittest.TestCase):
    def test_pair_event_format_is_one_unit_not_members_or_days(self):
        rows = parse_event(document(), event(), SALT)
        self.assertEqual(len(rows), 2)
        self.assertTrue(rows[0]["usable_source_conditional_team_event_declared48h_weight"])
        self.assertEqual(rows[0]["exposure_protocol"]["reported_format_hours"], 48)
        self.assertIsNone(rows[0]["exposure_protocol"]["actual_elapsed_seconds"])
        self.assertIsNone(rows[0]["exposure_protocol"]["net_active_rod_seconds"])
        self.assertIsNone(rows[0]["outcome"]["fish_count"])
        self.assertEqual(rows[0]["quota_added"], 0)
        self.assertAlmostEqual(rows[0]["outcome"]["mass_kg"], 4.762719885)

    def test_explicit_zero_is_eligible_score_not_no_fish_or_bites(self):
        row = parse_event(document(), event(), SALT)[1]
        self.assertTrue(row["outcome"]["explicit_zero_eligible_weight"])
        self.assertEqual(row["outcome"]["mass_kg"], 0)
        self.assertIn("not_no_bites", row["outcome"]["zero_meaning"])

    def test_nominal_rule48h_does_not_claim_event_specific48h(self):
        row = parse_event(document(), event(event_specific_declared_48h=False), SALT)[0]
        self.assertFalse(row["usable_source_conditional_team_event_declared48h_weight"])
        self.assertEqual(
            row["exposure_protocol"]["basis"],
            "general_rules_nominal48h_event_exception_or_duration_unknown",
        )
        self.assertGreater(row["outcome"]["mass_kg"], 0)

    def test_below_current_minimum_source_score_is_preserved_with_conflict(self):
        row = parse_event(document(first="1lb 0oz"), event(), SALT)[0]
        self.assertEqual(row["outcome"]["source_pounds"], 1)
        self.assertTrue(row["source_conflicts"])
        self.assertIsNone(row["eligible_species_protocol"]["feeding_group"])

    def test_dnw_missing_rank_or_bad_ounces_not_silently_zero(self):
        for text in [
            document(second="DNW"),
            document(first="10lb 16oz"),
            document().replace("2.", "3."),
        ]:
            with self.subTest(text=text), self.assertRaises(ValueError):
                parse_event(text, event(), SALT)

    def test_same_reported_pair_cannot_be_expanded_twice(self):
        with self.assertRaises(ValueError):
            parse_event(document(same_pair=True), event(), SALT)
        self.assertEqual(
            pair_hash("Synthetic Alpha & Synthetic Beta", SALT),
            pair_hash("Synthetic Beta & Synthetic Alpha", SALT),
        )

    def test_claimed_declared48h_or_roster_must_be_in_source(self):
        with self.assertRaises(ValueError):
            parse_event(document().replace("48 hours", "unknown hours"), event(), SALT)
        with self.assertRaises(ValueError):
            parse_event(document(), event(declared_roster_size=3), SALT)
        rows = parse_event(document(), event(declared_roster_size=None), SALT)
        self.assertIsNone(rows[0]["closure_evidence"]["declared_roster_size"])

    def test_metadata_budget_cannot_be_raised_by_sidecar(self):
        from pathlib import Path

        review = {"assets": [{"bytes": 500001}], "metadata_bytes_downloaded": 500001}
        with self.assertRaisesRegex(ValueError, "budget"):
            load(Path("."), Path("."), SALT, review)

    def test_private_names_not_exported(self):
        import json

        output = json.dumps(parse_event(document(), event(), SALT))
        self.assertNotIn("Synthetic Alpha", output)
        self.assertNotIn("Synthetic Beta", output)
        self.assertEqual(len(pair_hash("Synthetic Alpha & Synthetic Beta", SALT)), 64)


if __name__ == "__main__":
    unittest.main()
