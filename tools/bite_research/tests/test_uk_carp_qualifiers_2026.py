"""Exact three-source replay and partial-roster handling use only temporary fixtures."""

import copy
import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.uk_carp_qualifiers_2026 import load, verify_replay


def sha(raw):
    return hashlib.sha256(raw).hexdigest()


class UKCarpQualifiersTests(unittest.TestCase):
    def fixture(self, root):
        documents = [
            "<p>48 hours</p><p>1. Fictional A &amp; Fictional B – 10lb 8oz</p><p>2. Fictional C &amp; Fictional D – 0lb 0oz</p>",
            "<p>48 hours</p><p>1. Fictional E &amp; Fictional F – 6lb 0oz</p>",
            "<p>48 hours</p><p>1. Fictional G &amp; Fictional H – 7lb 0oz</p>",
        ]
        urls = [
            "https://example.invalid/one",
            "https://example.invalid/two",
            "https://example.invalid/three",
        ]
        plan = {
            "maximum_html": 3,
            "maximum_actual_body_bytes": 300000,
            "maximum_per_body_bytes": 100000,
            "minimum_pause_seconds": 1,
            "urls": urls,
            "ancestor_pins": [],
        }
        pb = json.dumps(plan).encode()
        requests = []
        events = []
        salt = b"x" * 32
        for i, text in enumerate(documents):
            raw = text.encode()
            path = f"{i}.html"
            (root / path).write_bytes(raw)
            requests.append(
                {
                    "url": urls[i],
                    "response_url": urls[i],
                    "status": 200,
                    "content_type": "text/html",
                    "request_started_monotonic": i * 2.0,
                    "request_finished_monotonic": i * 2 + 0.25,
                    "path": path,
                    "bytes": len(raw),
                    "sha256": sha(raw),
                }
            )
            events.append(
                {
                    "event_id": str(i),
                    "source_asset_path": path,
                    "source_asset_sha256": sha(raw),
                    "source_url": urls[i],
                    "reviewed_published_rank_count": 2 if i == 0 else 1,
                    "declared_roster_size": None,
                    "source_declared_capacity": None if i == 0 else 2 + i,
                    "event_specific_declared_48h": False,
                    "locators": ["48 hours"],
                    "source_calendar_dates": ["2026-06-01", "2026-06-03"],
                    "source_conflicts": [],
                    "published_roster_scope": "complete_published_rank_sequence_including_zeros"
                    if i == 0
                    else "partial_published_leading_rank_sequence",
                }
            )
        ledger = {
            "plan_sha256": sha(pb),
            "terminal_status": "approved_three_url_queue_exhausted",
            "requests": requests,
            "actual_body_bytes": sum(len(t.encode()) for t in documents),
        }
        review = {
            "participant_salt_sha256": sha(salt),
            "plan_sha256": sha(pb),
            "ledger_sha256": sha((json.dumps(ledger, indent=2) + "\n").encode()),
            "events": events,
        }
        return pb, ledger, review, salt

    def test_full_source_replay_and_partials_are_separate_not_zeros(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            plan, ledger, review, salt = self.fixture(root)
            complete, partial, audit = load(
                root, root, salt, review=review, plan_bytes=plan, ledger=ledger
            )
            self.assertEqual(len(complete), 2)
            self.assertEqual(len(partial), 2)
            self.assertEqual(audit["explicit_zero_eligible_scores_not_zero_bites"], 1)
            self.assertEqual(audit["omitted_capacity_entries_not_assigned_zero"], 5)
            self.assertTrue(
                complete[0]["usable_source_conditional_team_event_weight_without_hour_inference"]
            )
            self.assertFalse(partial[0]["usable_in_complete_published_roster_event_model"])
            self.assertIsNone(complete[0]["exposure_protocol"]["actual_elapsed_seconds"])
            self.assertEqual(audit["quota_added"], 0)

    def test_hash_redirect_status_and_short_pause_fail(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            plan, ledger, _, _ = self.fixture(root)
            for field, value in [
                ("response_url", "https://example.invalid/redirect"),
                ("status", 403),
                ("sha256", "a" * 64),
            ]:
                changed = copy.deepcopy(ledger)
                changed["requests"][0][field] = value
                with self.subTest(field=field), self.assertRaises(ValueError):
                    verify_replay(plan, changed, root)
            changed = copy.deepcopy(ledger)
            changed["requests"][1]["request_started_monotonic"] = 0.8
            with self.assertRaises(ValueError):
                verify_replay(plan, changed, root)

    def test_queue_order_terminal_marker_or_byte_ledger_cannot_drift(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            plan, ledger, _, _ = self.fixture(root)
            variants = []
            changed = copy.deepcopy(ledger)
            changed["requests"].reverse()
            variants.append(changed)
            changed = copy.deepcopy(ledger)
            changed["terminal_status"] = "incomplete"
            variants.append(changed)
            changed = copy.deepcopy(ledger)
            changed["actual_body_bytes"] += 1
            variants.append(changed)
            for variant in variants:
                with self.assertRaises(ValueError):
                    verify_replay(plan, variant, root)

    def test_approved_budget_cannot_be_raised(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            pb, ledger, _, _ = self.fixture(root)
            plan = json.loads(pb)
            plan["maximum_actual_body_bytes"] = 1000000
            with self.assertRaises(ValueError):
                verify_replay(json.dumps(plan).encode(), ledger, root)

    def test_parent_source_ancestor_and_raw_mutations_fail(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            pb, ledger, _, _ = self.fixture(root)
            plan = json.loads(pb)
            (root / "old.html").write_bytes(b"old")
            plan["ancestor_pins"] = [{"path": "old.html", "sha256": sha(b"old")}]
            pb = json.dumps(plan).encode()
            ledger["plan_sha256"] = sha(pb)
            verify_replay(pb, ledger, root, root)
            (root / "old.html").write_bytes(b"changed")
            with self.assertRaises(ValueError):
                verify_replay(pb, ledger, root, root)
            (root / "0.html").write_bytes(b"changed")
            with self.assertRaises(ValueError):
                verify_replay(pb, ledger, root, root)


if __name__ == "__main__":
    unittest.main()
