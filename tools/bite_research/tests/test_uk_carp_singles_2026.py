"""Singles source grain, zeros, roster scope and frozen-budget guards are autonomous."""

import copy
import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.uk_carp_singles_2026 import parse_event, verify_replay

SALT = b"x" * 32


def document(label="Synthetic Alpha", second="0lb 0oz"):
    return (
        "<title>Singles qualifier</title><p>48 HOURS</p><p>1. "
        + label
        + " – 10lb 8oz</p><p>2. Synthetic Beta – "
        + second
        + "</p>"
    )


def event(**changes):
    value = {
        "event_id": "synthetic",
        "reviewed_published_rank_count": 2,
        "locators": ["48 HOURS"],
        "published_roster_scope": "published_rank_sequence_including_zero_scores",
        "source_conflicts": [],
        "source_calendar_dates": ["2026-10-23", "2026-10-25"],
        "source_capacity_claim": 28,
        "source_capacity_unit": "people",
        "source_url": "https://example.invalid/source",
        "source_asset_sha256": "a" * 64,
    }
    value.update(changes)
    return value


class UKCarpSinglesTests(unittest.TestCase):
    def test_singles_and_declared48h_are_not_rodhours_or_pair_units(self):
        rows = parse_event(document(), event(), SALT)
        self.assertEqual(len(rows), 2)
        self.assertTrue(rows[0]["usable_source_conditional_single_event_of_declared48h_weight"])
        self.assertEqual(rows[0]["actor_scope"], "source_declared_single_angler")
        self.assertIsNone(rows[0]["exposure_protocol"]["actual_elapsed_seconds"])
        self.assertIsNone(rows[0]["outcome"]["fish_count"])
        self.assertEqual(rows[0]["quota_added"], 0)

    def test_explicit_zero_is_score_and_capacity_does_not_create_missing_zeros(self):
        rows = parse_event(document(), event(), SALT)
        self.assertEqual(len(rows), 2)
        self.assertTrue(rows[1]["outcome"]["explicit_zero_eligible_weight"])
        self.assertEqual(rows[0]["source_capacity_claim"], 28)
        self.assertTrue(rows[0]["capacity_is_not_observed_entrant_roster"])

    def test_pair_like_label_is_one_ambiguous_row_not_two_people(self):
        rows = parse_event(document(label="Synthetic Alpha & Synthetic Gamma"), event(), SALT)
        self.assertEqual(len(rows), 2)
        self.assertEqual(rows[0]["actor_scope"], "ambiguous_pair_like_label_in_singles_event")
        self.assertFalse(rows[0]["usable_source_conditional_single_event_of_declared48h_weight"])
        self.assertTrue(rows[0]["source_conflicts"])

    def test_partial_publication_keeps_weight_without_full_roster_mask(self):
        row = parse_event(
            document(),
            event(published_roster_scope="positive_only_leading_scores_roster_unresolved"),
            SALT,
        )[0]
        self.assertTrue(row["usable_source_conditional_single_event_of_declared48h_weight"])
        self.assertFalse(row["usable_in_complete_published_single_roster_view"])
        self.assertGreater(row["outcome"]["mass_kg"], 0)

    def test_1lb_current_threshold_conflict_is_not_corrected(self):
        row = parse_event(document().replace("10lb 8oz", "1lb 0oz"), event(), SALT)[0]
        self.assertEqual(row["outcome"]["source_pounds"], 1)
        self.assertTrue(
            any(c.startswith("positive_weight_at_or_below") for c in row["source_conflicts"])
        )
        self.assertIsNone(row["protocol"]["feeding_group"])

    def test_dnw_bad_ounces_missing_format_or_wrong_title_fail(self):
        cases = [
            document(second="DNW"),
            document(second="0lb 16oz"),
            document().replace("48 HOURS", "unknown format"),
            document().replace("Singles qualifier", "Pairs qualifier"),
        ]
        for text in cases:
            with self.subTest(text=text), self.assertRaises(ValueError):
                parse_event(text, event(), SALT)

    def test_private_name_is_not_exported(self):
        output = json.dumps(parse_event(document(), event(), SALT))
        self.assertNotIn("Synthetic Alpha", output)
        self.assertNotIn("Synthetic Beta", output)

    def test_frozen_eight_url_budget_pacing_and_sha_replay(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            raw = document().encode()
            urls = [f"https://example.invalid/{i}" for i in range(8)]
            requests = []
            for i, url in enumerate(urls):
                path = f"{i}.html"
                (root / path).write_bytes(raw)
                requests.append(
                    {
                        "url": url,
                        "response_url": url,
                        "status": 200,
                        "content_type": "text/html",
                        "request_started_monotonic": i * 2.0,
                        "request_finished_monotonic": i * 2.0 + 0.25,
                        "path": path,
                        "bytes": len(raw),
                        "sha256": hashlib.sha256(raw).hexdigest(),
                    }
                )
            plan = {
                "maximum_html": 8,
                "maximum_actual_body_bytes": 320000,
                "maximum_per_body_bytes": 40000,
                "minimum_post_response_pause_seconds": 1,
                "urls": urls,
                "ancestor_pins": [],
            }
            pb = json.dumps(plan).encode()
            ledger = {
                "plan_sha256": hashlib.sha256(pb).hexdigest(),
                "terminal_status": "approved_eight_url_queue_exhausted",
                "requests": requests,
                "actual_body_bytes": len(raw) * 8,
            }
            self.assertEqual(len(verify_replay(pb, ledger, root)), 8)
            for key, value in [
                ("status", 403),
                ("response_url", "https://example.invalid/redirect"),
                ("sha256", "b" * 64),
            ]:
                changed = copy.deepcopy(ledger)
                changed["requests"][0][key] = value
                with self.subTest(key=key), self.assertRaises(ValueError):
                    verify_replay(pb, changed, root)
            changed = copy.deepcopy(ledger)
            changed["requests"][1]["request_started_monotonic"] = 0.7
            with self.assertRaises(ValueError):
                verify_replay(pb, changed, root)
            plan["maximum_per_body_bytes"] = 500000
            with self.assertRaises(ValueError):
                verify_replay(json.dumps(plan).encode(), ledger, root)


if __name__ == "__main__":
    unittest.main()
