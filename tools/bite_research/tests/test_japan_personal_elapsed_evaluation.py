"""Heldout metric denominators and source/protocol guards use synthetic inputs."""

import copy
import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.japan_personal_elapsed_evaluation import (
    metrics,
    replay,
    verify_selection,
    wilson,
)
from tools.bite_research.tests.test_japan_scope import document


def truth():
    return {
        "report_id": "1",
        "source_asset_sha256": "a" * 64,
        "actor": "individual",
        "personal_count": 5,
        "precision": "exact_point",
        "endpoint": "explicit_ending",
        "reported_elapsed_seconds": 28800,
        "clock_alignment": "no_specific_conflict",
        "response_kind": "source_reported_count",
        "tuple_supported": True,
    }


def prediction(propose=True, count=5):
    return {
        "report_id": "1",
        "reported_elapsed_seconds": 28800,
        "facts": [{"tuple_candidate": propose, "count": count, "precision": "exact_point"}],
    }


class PersonalElapsedEvaluationTests(unittest.TestCase):
    def test_zero_proposals_do_not_mean_perfect_precision(self):
        result = metrics([prediction(False)], [truth()])
        self.assertIsNone(result["tuple_precision"])
        self.assertIsNone(result["tuple_precision_wilson95"])
        self.assertEqual(result["coverage_of_manually_supported"], 0)
        self.assertEqual(result["source_counts"]["supported_but_not_proposed"], 1)
        self.assertEqual(wilson(0, 7)[0], 0)

    def test_exact_semantic_tuple_components_are_separate(self):
        result = metrics([prediction()], [truth()])
        self.assertEqual(result["tuple_precision"], 1)
        result = metrics([prediction(count=6)], [truth()])
        self.assertEqual(result["tuple_precision"], 0)
        self.assertEqual(result["exact_errors"][0]["failed_components"], ["count"])
        self.assertEqual(result["component_agreements_among_proposed"]["actor"], 1)

    def test_multiple_quantities_do_not_become_two_sessions(self):
        p = prediction()
        p["facts"].append(copy.deepcopy(p["facts"][0]))
        result = metrics([p], [truth()])
        self.assertEqual(result["source_counts"]["proposed_sources"], 1)
        self.assertEqual(result["tuple_precision"], 0)

    def test_reordered_hash_sample_and_changed_queue_are_detected(self):
        queue = []
        for profile, n in [("ayu", 24), ("wakasagi", 12), ("herabuna", 12)]:
            queue += [
                {
                    "report_id": profile + str(i),
                    "profile_id": profile,
                    "group_candidate": profile,
                    "source_asset_path": str(i) + ".html",
                    "source_asset_sha256": hashlib.sha256((profile + str(i)).encode()).hexdigest(),
                    "reported_window_seconds": 3600,
                }
                for i in range(n)
            ]
        raw = json.dumps(queue).encode()
        protocol = {
            "seed": "synthetic",
            "queue_sha256": hashlib.sha256(raw).hexdigest(),
            "availability_clock_present_before_review": {"ayu": 24, "wakasagi": 12, "herabuna": 12},
        }
        selected = []
        for profile in ("ayu", "wakasagi", "herabuna"):
            ordered = sorted(
                [r for r in queue if r["profile_id"] == profile],
                key=lambda r: hashlib.sha256(
                    ("synthetic:" + r["source_asset_sha256"] + ":" + r["report_id"]).encode()
                ).hexdigest(),
            )
            selected += [
                {k: v for k, v in r.items() if k != "reported_window_seconds"} for r in ordered
            ]
        protocol["selected_sources"] = selected
        self.assertEqual(verify_selection(raw, protocol, set()), selected)
        with self.assertRaises(ValueError):
            verify_selection(raw + b" ", protocol, set())
        protocol["selected_sources"] = list(reversed(selected))
        with self.assertRaises(ValueError):
            verify_selection(raw, protocol, set())

    def test_replay_checks_code_source_date_and_source_locators(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "module.py").write_text("synthetic pinned module marker")
            old = json.dumps({"reports": [{"report_id": "99"}]}).encode()
            (root / "old.json").write_bytes(old)
            raw = document().encode()
            (root / "page.html").write_bytes(raw)
            selected = {
                "report_id": "1",
                "profile_id": "wakasagi",
                "source_asset_path": "page.html",
                "source_asset_sha256": hashlib.sha256(raw).hexdigest(),
            }
            protocol = {
                "module_path": "module.py",
                "module_sha256": hashlib.sha256((root / "module.py").read_bytes()).hexdigest(),
                "development_gold_pins": [
                    {"path": "old.json", "sha256": hashlib.sha256(old).hexdigest()}
                ],
                "excluded_review_id_set_sha256": hashlib.sha256(b'["99"]').hexdigest(),
                "development_reports": 1,
                "selected_sources": [selected],
                "heldout_count": 1,
            }
            human = (
                truth()
                | selected
                | {
                    "locators": ["私の釣果は5匹", "14時で終了"],
                    "local_date": "2026-11-25",
                    "source_clock": "6:00～14:00",
                    "target_label": "ワカサギ",
                }
            )
            review = {"rows": [human]}
            predictions, audit = replay(root, root, protocol, review)
            self.assertEqual(len(predictions), 1)
            self.assertEqual(audit["source_counts"]["reviewed"], 1)
            human["locators"] = ["absent locator"]
            with self.assertRaises(ValueError):
                replay(root, root, protocol, review)
            human["locators"] = ["私の釣果は5匹"]
            human["local_date"] = "2000-01-01"
            with self.assertRaises(ValueError):
                replay(root, root, protocol, review)
            (root / "module.py").write_text("changed")
            with self.assertRaises(ValueError):
                replay(root, root, protocol, review)


if __name__ == "__main__":
    unittest.main()
