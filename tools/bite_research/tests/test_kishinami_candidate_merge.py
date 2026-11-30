import hashlib
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from tools.bite_research.corpus_merge import kishinami_candidate_units, retailer_candidate_units


class KishinamiCandidateMergeTests(unittest.TestCase):
    def setup_snapshot(self, root, *, conflict=False):
        cards = [
            {"report_id": "reviewed"},
            {
                "report_id": "new",
                "source_calendar_weekday_conflict": conflict,
                "fishing_date": "2020-01-01",
                "quantity_components": [{"min": 4, "max": 4}],
            },
        ]
        payload = json.dumps(cards).encode()
        (root / "candidate-cards.json").write_bytes(payload)
        assets = [{"path": "page.html", "bytes": 1, "sha256": "a" * 64}]
        snapshot = root / "snapshot.json"
        snapshot.write_text(
            json.dumps(
                {
                    "source_id": "kishinami_target_reports",
                    "source_assets": assets,
                    "private_outputs": {
                        "candidate_cards_sha256": hashlib.sha256(payload).hexdigest()
                    },
                }
            )
        )
        return cards, assets, snapshot

    def test_continuation_snapshot_checks_outputs_and_preserves_prior_reports(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            cards, assets, snapshot = self.setup_snapshot(root)
            payload = json.loads(snapshot.read_text())
            payload["format"] = "retailer-continuation-candidate-snapshot-v1"
            payload["source_id"] = "kishinami_targets"
            payload["private_outputs"] = {
                "candidate-cards.json": {
                    "sha256": hashlib.sha256(
                        (root / "candidate-cards.json").read_bytes()
                    ).hexdigest()
                }
            }
            snapshot.write_text(json.dumps(payload))

            def loader(root, seed_root):
                return cards, {}, assets

            rows, _, _ = retailer_candidate_units(
                root,
                root,
                [{"unit_key": "reviewed"}],
                snapshot,
                loader,
                "kishinami_target_reports",
            )
            self.assertEqual([row["unit_key"] for row in rows], ["new"])
            self.assertIsNone(rows[0]["country"])
            self.assertFalse(rows[0]["rate_ready"])
            (root / "candidate-cards.json").write_text("[]")
            with self.assertRaisesRegex(ValueError, "Continuation output changed"):
                retailer_candidate_units(
                    root, root, [], snapshot, loader, "kishinami_target_reports"
                )

    def test_bunbun_continuation_has_distinct_source_binding(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            cards, assets, snapshot = self.setup_snapshot(root)
            payload = json.loads(snapshot.read_text())
            payload["format"] = "bunbun-continuation-candidate-snapshot-v1"
            payload["source_id"] = "bunbun_targets"
            payload["private_outputs"] = {
                "candidate-cards.json": {
                    "sha256": hashlib.sha256(
                        (root / "candidate-cards.json").read_bytes()
                    ).hexdigest()
                }
            }
            snapshot.write_text(json.dumps(payload))

            def loader(root, seed_root):
                return cards, {}, assets

            rows, _, _ = retailer_candidate_units(
                root, root, [{"unit_key": "reviewed"}], snapshot, loader, "bunbun_target_reports"
            )
            self.assertEqual([row["unit_key"] for row in rows], ["new"])
            self.assertIsNone(rows[0]["country"])
            self.assertFalse(rows[0]["rate_ready"])
            with self.assertRaisesRegex(ValueError, "source identity mismatch"):
                retailer_candidate_units(
                    root, root, [], snapshot, loader, "kishinami_target_reports"
                )

    def test_ambiguous_card_keeps_url_identity_without_inventing_facts(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            cards, assets, snapshot = self.setup_snapshot(root)
            cards[1] = {
                "url": "https://kishinami.jp/result/result-5077/",
                "parse_status": "ambiguous_structured_fields_manual_review_required",
            }
            payload = json.dumps(cards).encode()
            (root / "candidate-cards.json").write_bytes(payload)
            data = json.loads(snapshot.read_text())
            data["private_outputs"]["candidate_cards_sha256"] = hashlib.sha256(payload).hexdigest()
            snapshot.write_text(json.dumps(data))

            def loader(root, seed_root):
                return cards, {}, assets

            rows, _, _ = retailer_candidate_units(
                root, root, [{"unit_key": "reviewed"}], snapshot, loader, "kishinami_target_reports"
            )
            self.assertEqual(rows[0]["unit_key"], "5077")
            self.assertIsNone(rows[0]["local_date"])
            self.assertEqual(rows[0]["outcomes"]["unreviewed_quantity_components"], [])
            self.assertFalse(rows[0]["rate_ready"])

    def test_reviewed_seed_is_preserved_and_candidate_not_promoted(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            cards, assets, snapshot = self.setup_snapshot(root)
            with patch(
                "tools.bite_research.corpus_merge.load_candidate_cache",
                return_value=(cards, {}, assets),
            ):
                rows, audit, inventory = kishinami_candidate_units(
                    root, root, [{"unit_key": "reviewed"}], snapshot
                )
            self.assertEqual([r["unit_key"] for r in rows], ["new"])
            self.assertFalse(rows[0]["rate_ready"])
            self.assertEqual(rows[0]["target_taxa"], [])
            self.assertEqual(rows[0]["kind"], "angling_report")
            self.assertEqual(audit["preserved_reviewed_seed_reports"], 1)
            self.assertEqual(inventory, assets)

    def test_source_archive_country_does_not_establish_fishing_country(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            cards, assets, snapshot = self.setup_snapshot(root)
            with patch(
                "tools.bite_research.corpus_merge.load_candidate_cache",
                return_value=(cards, {}, assets),
            ):
                rows, _, _ = kishinami_candidate_units(
                    root, root, [{"unit_key": "reviewed"}], snapshot
                )
            self.assertIsNone(rows[0]["country"])
            self.assertEqual(rows[0]["region"], "Unresolved")

    def test_weekday_conflict_keeps_source_date_without_resolving_fishing_day(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            cards, assets, snapshot = self.setup_snapshot(root, conflict=True)
            with patch(
                "tools.bite_research.corpus_merge.load_candidate_cache",
                return_value=(cards, {}, assets),
            ):
                rows, _, _ = kishinami_candidate_units(
                    root, root, [{"unit_key": "reviewed"}], snapshot
                )
            self.assertIsNone(rows[0]["local_date"])
            self.assertEqual(
                rows[0]["context"]["candidate_preparation"]["fishing_date"], "2020-01-01"
            )

    def test_changed_private_annotations_fail_before_reading_sources(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            _, _, snapshot = self.setup_snapshot(root)
            (root / "candidate-cards.json").write_text("[]")
            with patch("tools.bite_research.corpus_merge.load_candidate_cache") as loader:
                with self.assertRaisesRegex(ValueError, "snapshot changed"):
                    kishinami_candidate_units(root, root, [], snapshot)
                loader.assert_not_called()

    def test_inventory_or_recomputed_facts_mismatch_is_rejected(self):
        for mode in ("inventory", "facts"):
            with self.subTest(mode=mode), tempfile.TemporaryDirectory() as folder:
                root = Path(folder)
                cards, assets, snapshot = self.setup_snapshot(root)
                if mode == "facts":
                    cards[1]["quantity_components"] = []
                else:
                    assets = []
                with patch(
                    "tools.bite_research.corpus_merge.load_candidate_cache",
                    return_value=(cards, {}, assets),
                ):
                    with self.assertRaises(ValueError):
                        kishinami_candidate_units(root, root, [], snapshot)
