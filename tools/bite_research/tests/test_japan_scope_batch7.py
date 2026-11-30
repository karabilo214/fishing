"""Autonomous source replay and frozen source-hash selection regressions."""

import hashlib
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from tools.bite_research import japan_reports
from tools.bite_research.japan_scope import TARGETS
from tools.bite_research.japan_scope_batch2 import id_set_sha256
from tools.bite_research.japan_scope_batch6 import FEATURE_MASKS
from tools.bite_research.japan_scope_batch7 import review_batch, verify_queue_selection
from tools.bite_research.tests.test_japan_scope import document, item


class Batch7Tests(unittest.TestCase):
    def fixture(
        self,
        *,
        changes=None,
        duplicate=False,
        corrupt=False,
        raw_count="合計 5 匹",
        narrative="私の釣果は5匹。14時で終了。",
    ):
        text = document(count=raw_count, narrative=narrative)
        if duplicate:
            text = text.replace(
                "</table>",
                "</table>"
                + '<table class="result_table"><tr><th>ワカサギ</th><td>5 - 10 cm</td><td>合計 5 匹</td></tr></table>',
                1,
            )
        raw = text.encode()
        sha = hashlib.sha256(raw).hexdigest()
        row = item()
        source = list(japan_reports.reports(text))[0]
        row.update(
            source_asset_sha256=sha,
            local_date=source["local_date"],
            source_table_identical_row_occurrences=2 if duplicate else 1,
            window_alignment="declared_window_no_specific_conflict",
            reported_phase_facts=[],
            checked_peer_links=[],
            venue_context={"source_label": source["source_fields"]["釣り場など"]},
            bait_context={"source_label": None, "initial_live_decoy_count": None},
            capture_disposition={
                "status": "not_reported",
                "locators": [],
                "retained_count": None,
                "released_count": None,
                "held_count": None,
            },
            feature_masks={
                k: k
                in {
                    "target_taxon_declared",
                    "local_date_reported",
                    "reported_elapsed_window_present",
                }
                for k in FEATURE_MASKS
            },
        )
        row.update(changes or {})
        selection = {
            "selected_source_assets": [
                {
                    k: row[k]
                    for k in (
                        "report_id",
                        "profile_id",
                        "group_candidate",
                        "source_asset_path",
                        "source_asset_sha256",
                    )
                }
            ]
        }
        previous = {"reports": [{"report_id": "99"}]}
        review = {
            "reports": [row],
            "expected_report_count": 1,
            "previous_review_id_set_sha256": id_set_sha256(["99"]),
        }
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "page.html").write_bytes(b"changed" if corrupt else raw)
            return review_batch(
                root,
                review,
                previous,
                {"assets": [{"path": "page.html", "sha256": sha}]},
                json.loads(TARGETS.read_text()),
                selection,
            )

    def test_unknown_covariates_do_not_block_personal_elapsed(self):
        rows, audit = self.fixture()
        self.assertTrue(rows[0]["individual_closed_reported_interval_review_supported"])
        self.assertEqual(rows[0]["reported_elapsed_individual_catch_per_hour"], 0.625)
        self.assertFalse(rows[0]["feature_masks"]["oxygen_quantified"])
        self.assertEqual(audit["quota_added"], 0)

    def test_identical_duplicate_table_is_not_two_outcomes_or_double_count(self):
        rows, _ = self.fixture(duplicate=True)
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["individual_reported_count"], 5)
        self.assertEqual(rows[0]["source_table_identical_row_occurrences"], 2)

    def test_table_does_not_override_unknown_actor(self):
        rows, _ = self.fixture(
            changes={"catch_scope": "unresolved", "individual_reported_count": None}
        )
        self.assertFalse(rows[0]["individual_quantity_window_review_supported"])
        self.assertIsNone(rows[0]["reported_elapsed_individual_catch_per_hour"])

    def test_conflicting_phase_keeps_quantity_without_full_clock_rate(self):
        rows, _ = self.fixture(
            changes={
                "catch_scope": "individual_conflict",
                "temporal_scope": "multi_phase_window",
                "window_alignment": "participant_start_mismatch",
            }
        )
        self.assertEqual(rows[0]["individual_reported_count"], 5)
        self.assertFalse(rows[0]["individual_quantity_window_review_supported"])

    def test_source_hash_and_date_changes_rejected(self):
        for kwargs in ({"corrupt": True}, {"changes": {"local_date": "2000-01-01"}}):
            with self.subTest(kwargs=kwargs), self.assertRaises(ValueError):
                self.fixture(**kwargs)

    def test_unverified_locator_and_phase_and_disposition_rejected(self):
        cases = [
            {"narrative_locators": ["not in source"]},
            {"reported_phase_facts": [{"locator": "not reviewed"}]},
            {
                "capture_disposition": {
                    "status": "not_reported",
                    "locators": [],
                    "retained_count": 99,
                    "released_count": None,
                    "held_count": None,
                }
            },
        ]
        for changes in cases:
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                self.fixture(changes=changes)

    def test_net_active_effort_not_inferred(self):
        masks = {
            k: k
            in {
                "target_taxon_declared",
                "local_date_reported",
                "reported_elapsed_window_present",
                "net_active_rod_time_measured",
            }
            for k in FEATURE_MASKS
        }
        with self.assertRaises(ValueError):
            self.fixture(changes={"feature_masks": masks})

    def test_explicit_zero_is_preserved_without_imputing_missing_feature_zeros(self):
        rows, _ = self.fixture(
            raw_count="合計 0 匹",
            narrative="私は0匹で終了。",
            changes={
                "table_target_count": 0,
                "individual_reported_count": 0,
                "narrative_locators": ["私は0匹で終了"],
            },
        )
        self.assertEqual(rows[0]["reported_elapsed_individual_catch_per_hour"], 0)
        self.assertIsNone(rows[0]["capture_disposition"]["released_count"])

    def test_unverified_method_and_peer_link_are_rejected(self):
        for changes in (
            {"source_method_claim": {"label": "友釣り", "basis": "narrative_locator"}},
            {
                "checked_peer_links": [
                    {"report_id": "99", "kind": "mutual_companions_same_public_venue_day"}
                ]
            },
        ):
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                self.fixture(changes=changes)

    def test_frozen_selection_detects_changed_queue_and_order(self):
        queue = [
            {
                "report_id": str(i),
                "profile_id": "ayu",
                "group_candidate": "herbivores",
                "source_asset_path": f"{i}.html",
                "source_asset_sha256": hashlib.sha256(str(i).encode()).hexdigest(),
                "reported_window_seconds": 3600,
                "candidate_flags": [],
            }
            for i in range(4)
        ]
        raw = json.dumps(queue).encode()
        seed = "synthetic"
        ordered = sorted(
            queue,
            key=lambda r: hashlib.sha256(
                (seed + ":" + r["source_asset_sha256"] + ":" + r["report_id"]).encode()
            ).hexdigest(),
        )
        selected = [
            {
                k: r[k]
                for k in (
                    "report_id",
                    "profile_id",
                    "group_candidate",
                    "source_asset_path",
                    "source_asset_sha256",
                )
            }
            | {"selection_tier": 1}
            for r in ordered[:2]
        ]
        selection = {
            "queue_sha256": hashlib.sha256(raw).hexdigest(),
            "seed": seed,
            "excluded_gold_count": 1,
            "previous_review_id_set_sha256": id_set_sha256(["99"]),
            "selected_source_assets": selected,
        }
        with patch("tools.bite_research.japan_scope_batch7.QUOTAS", (("ayu", 2),)):
            self.assertEqual(verify_queue_selection(raw, selection, {"99"}), selected)
            with self.assertRaises(ValueError):
                verify_queue_selection(raw + b" ", selection, {"99"})
            selection["selected_source_assets"] = list(reversed(selected))
            with self.assertRaises(ValueError):
                verify_queue_selection(raw, selection, {"99"})


if __name__ == "__main__":
    unittest.main()
