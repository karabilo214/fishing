import copy
import hashlib
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from tools.bite_research import noaa_mixed_extension as ext
from tools.bite_research.tests.test_noaa_unmapped_target_frequency import archive, trip

TARGETS = json.loads(ext.REVIEW.read_text())["targets"]


def candidate():
    t = trip(prim1="8835430201", prim1_common="PINFISH", prim2="8835430101", prim2_common="SCUP")
    return ext.prepare_archive(archive([t]), 2025, TARGETS)[0]


class ExtensionTests(unittest.TestCase):
    def test_exact_target_only_and_proper_source_year(self):
        row = candidate()
        self.assertEqual(row["source_id"], "noaa_mrip2025")
        self.assertEqual(row["target_taxa"], ["Lagodon rhomboides"])
        self.assertTrue(row["rate_ready"])
        self.assertIsNone(row["target_group_override"])
        self.assertEqual(
            ext.prepare_archive(
                archive([trip(prim1="", prim1_common="", prim2="", prim2_common="")]), 2025, TARGETS
            ),
            [],
        )
        with self.assertRaises(ValueError):
            ext.prepare_archive(
                archive([trip(prim1="8835430201", prim1_common="UNKNOWN ALIAS", prim2="")]),
                2025,
                TARGETS,
            )

    def test_borrowed_year_and_imputed_partial_preserved_not_ready(self):
        for t in [
            trip("1123420240114001", prim1="8835430201", prim1_common="PINFISH", prim2=""),
            trip(prim1="8835430201", prim1_common="PINFISH", prim2="", imp_rec="1"),
        ]:
            rows = ext.prepare_archive(archive([t]), 2025, TARGETS)
            self.assertEqual(len(rows), 1)
            self.assertFalse(rows[0]["rate_ready"])
            self.assertIn("historical_observed_provenance_unresolved_or_imputed", rows[0]["flags"])

    def test_overlay_union_only_taxonomy_context_never_response_or_geography(self):
        new = candidate()
        old = copy.deepcopy(new)
        old["target_taxa"] = ["Stenotomus chrysops"]
        old["context"].pop(ext.CONTEXT_FIELD)
        old["context"]["existing_unknown_context"] = {"sentinel": True}
        before = copy.deepcopy(old)
        additions, overlays = ext.split_candidates([new], [old], TARGETS)
        self.assertEqual(additions, [])
        self.assertEqual(old, before)
        self.assertEqual(ext.apply_overlays([old], overlays), 1)
        self.assertEqual(old["target_taxa"], ["Lagodon rhomboides", "Stenotomus chrysops"])
        for field in [
            "outcomes",
            "effort",
            "effort_unit",
            "local_date",
            "country",
            "region",
            "waterbody_key",
            "rate_ready",
            "flags",
        ]:
            self.assertEqual(old[field], before[field])
        for key, value in before["context"].items():
            self.assertEqual(old["context"][key], value)
        self.assertEqual(ext.split_candidates([new], [old], TARGETS), ([], []))

    def test_late_conflict_and_duplicate_or_missing_destination_atomic(self):
        one = candidate()
        two = copy.deepcopy(one)
        two["unit_key"] = "different"
        existing = copy.deepcopy([one, two])
        for r in existing:
            r["target_taxa"] = []
            r["context"].pop(ext.CONTEXT_FIELD)
        _, overlays = ext.split_candidates([one, two], existing, TARGETS)
        before = copy.deepcopy(existing)
        bad = copy.deepcopy(overlays)
        bad[1]["expected_target_taxa"] = ["stale"]
        for values in [bad, [overlays[0], overlays[0]], [{**overlays[0], "unit_key": "missing"}]]:
            with self.assertRaises(ValueError):
                ext.apply_overlays(existing, values)
            self.assertEqual(existing, before)
        existing[1]["context"]["source_target_labels"][0] = "changed"
        changed = copy.deepcopy(existing)
        with self.assertRaises(ValueError):
            ext.apply_overlays(existing, overlays)
        self.assertEqual(existing, changed)

    def test_unreviewed_taxon_or_source_label_cannot_sneak_into_overlay(self):
        new = candidate()
        old = copy.deepcopy(new)
        old["target_taxa"] = []
        old["context"].pop(ext.CONTEXT_FIELD)
        _, overlays = ext.split_candidates([new], [old], TARGETS)
        overlays[0]["target_taxa_additions"].append("unreviewed species")
        before = copy.deepcopy(old)
        with self.assertRaises(ValueError):
            ext.apply_overlays([old], overlays)
        self.assertEqual(old, before)

    def test_custom_data_root_all_pins_verified_before_factory(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "repo"
            data = Path(tmp) / "separate-cache"
            root.mkdir()
            data.mkdir()
            readme = b"protocol witness"
            (data / "noaa-20261130").mkdir()
            (data / "noaa-20261130/readme.pdf").write_bytes(readme)
            review = {
                "pins": [
                    {
                        "path": "research-data/noaa-20261130/readme.pdf",
                        "sha256": hashlib.sha256(readme).hexdigest(),
                    }
                ],
                "archives": [],
            }
            for year in range(2020, 2026):
                content = str(year).encode()
                name = f"ps_{year}_csv.zip"
                (data / name).write_bytes(content)
                review["archives"].append(
                    {
                        "path": "research-data/" + name,
                        "year": year,
                        "bytes": len(content),
                        "sha256": hashlib.sha256(content).hexdigest(),
                    }
                )
            with patch.object(ext.recent, "READ_ME_SHA", hashlib.sha256(readme).hexdigest()):
                ext.verify_inputs(root, data, review)
                (data / "ps_2025_csv.zip").write_bytes(b"changed")
                with self.assertRaises(ValueError):
                    ext.verify_inputs(root, data, review)
                review["targets"] = TARGETS
                review["expected_by_target"] = []
                manifest = root / "review.json"
                manifest.write_text(json.dumps(review))
                calls = []
                with self.assertRaises(ValueError):
                    ext.load_extension(
                        lambda *a, **k: calls.append(a),
                        [],
                        root=root,
                        data_root=data,
                        review_path=manifest,
                    )
                self.assertEqual(calls, [])

    def test_duplicate_existing_identity_rejected(self):
        new = candidate()
        with self.assertRaises(ValueError):
            ext.split_candidates([new], [new, new], TARGETS)
