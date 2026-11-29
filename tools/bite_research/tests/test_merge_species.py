"""Regression tests for authorized enrichment and permanent exclusion from merged output."""

import json
import sqlite3
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.collect import Store
from tools.bite_research.merge_species import build_catalog, merge_records


def record(provider="col", name="Scardinius erythrophthalmus", identifier="1", extinct=None):
    return {
        "provider": provider,
        "provider_version": "317005" if provider == "col" else "26.06",
        "taxon_id": provider + ":" + identifier,
        "scientific_name": name,
        "query_name": name,
        "taxonomic_status": "accepted" if provider == "col" else "not_verified",
        "classification": {"family": "Cyprinidae"},
        "extinct": extinct,
        "environment": {"freshwater": True, "marine": None},
        "common_names": [],
        "biological_traits": [],
    }


class MergeTests(unittest.TestCase):
    def test_permission_is_required_and_mixed_releases_are_rejected(self):
        with self.assertRaises(ValueError):
            merge_records([record()], [record("fishbase")], "")
        other = {**record(identifier="2"), "provider_version": "different"}
        with self.assertRaises(ValueError):
            merge_records([record(), other], [record("fishbase")], "owner-confirmed")

    def test_invalid_extinction_flags_cannot_be_treated_as_unknown(self):
        for invalid in ("true", "false", 0, 1):
            with self.assertRaises(ValueError):
                merge_records([record(extinct=invalid)], [record("fishbase")], "owner-confirmed")

    def test_extinct_taxa_are_removed_from_both_sides_and_cannot_return_as_unmatched(self):
        base = [record(extinct=True), record(name="Esox lucius", identifier="2")]
        merged, report = merge_records(base, [record("fishbase")], "owner-confirmed")
        self.assertEqual([r["scientific_name"] for r in merged], ["Esox lucius"])
        self.assertEqual(report["statistics"]["excluded_extinct_foundation"], 1)
        self.assertEqual(report["statistics"]["excluded_extinct_fishbase"], 1)
        self.assertEqual(report["unmatched_fishbase"], [])
        self.assertIsNone(merged[0]["extinct"])
        self.assertEqual(merged[0]["extinction_status"], "unknown")

    def test_fishbase_extinct_evidence_overrides_extant_foundation(self):
        merged, report = merge_records(
            [record(extinct=False)], [record("fishbase", extinct=True)], "owner-confirmed"
        )
        self.assertEqual(merged, [])
        self.assertEqual(report["statistics"]["excluded_extinct_foundation"], 1)

    def test_enrichment_retains_units_references_and_field_provenance_without_index_weights(self):
        base = record(extinct=False)
        base["common_names"] = [{"name": "rudd", "language": "eng"}]
        fb = record("fishbase")
        fb["common_names"] = [{"name": "Rudd", "language": "en"}]
        fb["biological_traits"] = [
            {
                "source_field": "DepthRangeShallow",
                "source_value": 0,
                "reference_id": 123,
                "unit": None,
            }
        ]
        fb["environment"]["marine"] = False
        first, report = merge_records([base], [fb], "owner-confirmed")
        second, _ = merge_records([base], [fb], "owner-confirmed")
        item = first[0]
        self.assertEqual(first, second)
        self.assertFalse(item["eligible_for_index"])
        self.assertEqual(item["classification_source_id"], base["taxon_id"])
        self.assertEqual(len(item["common_names"]), 1)
        self.assertEqual(len(item["common_names"][0]["source_ids"]), 2)
        self.assertEqual(item["biological_traits"][0]["source_id"], fb["taxon_id"])
        self.assertIsNone(item["biological_traits"][0]["unit"])
        self.assertEqual(item["biological_traits"][0]["source_value"], 0)
        self.assertEqual(item["biological_traits"][0]["reference_id"], 123)
        self.assertEqual(item["environment"]["marine"]["value"], False)
        self.assertEqual(report["statistics"]["matched_fishbase_records"], 1)

    def test_conflicts_keep_both_values_and_ambiguous_or_unmatched_names_are_not_guessed(self):
        base = record()
        fb = record("fishbase")
        fb["environment"]["freshwater"] = False
        merged, _ = merge_records([base], [fb], "owner-confirmed")
        self.assertEqual(merged[0]["conflicts"], ["environment.freshwater"])
        self.assertIsNone(merged[0]["environment"]["freshwater"]["value"])
        second = record("fishbase", identifier="2")
        extra = record("fishbase", name="Scardinius other", identifier="3")
        merged, report = merge_records([base], [fb, second, extra], "owner-confirmed")
        self.assertEqual(len(merged[0]["source_records"]), 1)
        self.assertEqual(report["statistics"]["unmatched_fishbase_records"], 3)
        self.assertEqual(report["statistics"]["ambiguous_names"], 1)

    def test_atomic_output_preserves_inputs_and_has_database_extinction_constraints(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            base = Store(root / "base.sqlite")
            fb = Store(root / "fb.sqlite")
            source = {
                "id": "source",
                "category": "scientific_publication",
                "url": "https://example.org",
                "rights": "permission",
            }
            try:
                base.replace_asset(source, source["url"], b"base", [("species", "1", record())])
                fb.replace_asset(
                    source, source["url"], b"fb", [("species", "1", record("fishbase"))]
                )
                output = root / "merged.sqlite"
                report = build_catalog(base, fb.path, output, "owner-confirmed")
                self.assertEqual(report["statistics"]["species"], 1)
                with sqlite3.connect(output) as connection:
                    self.assertEqual(
                        connection.execute("SELECT COUNT(*) FROM species").fetchone()[0], 1
                    )
                    with self.assertRaises(sqlite3.IntegrityError):
                        connection.execute("UPDATE species SET extinct=1")
                    with self.assertRaises(sqlite3.IntegrityError):
                        connection.execute(
                            "UPDATE species SET payload=?", (json.dumps({"extinct": True}),)
                        )
                original = output.read_bytes()
                with self.assertRaises(ValueError):
                    build_catalog(base, fb.path, output, "")
                self.assertEqual(output.read_bytes(), original)
                with self.assertRaises(ValueError):
                    build_catalog(base, fb.path, base.path, "owner-confirmed")
                self.assertEqual(base.db.execute("SELECT COUNT(*) FROM records").fetchone()[0], 1)
            finally:
                base.close()
                fb.close()
