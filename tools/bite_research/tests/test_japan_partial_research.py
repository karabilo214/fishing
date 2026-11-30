"""Typed export contract tests use only synthetic source facts."""

import hashlib
import json
import sqlite3
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from tools.bite_research.japan_partial_research import (
    prepare_records,
    read_corpus_snapshot,
    responses,
    verified_geo_context,
    write_export,
)


class PartialResearchTest(unittest.TestCase):
    def row(self, report_id="a", **extra):
        return {
            "source_id": "fixture",
            "report_id": report_id,
            "source_asset_sha256": "sha",
            "local_date": "2020-07-01",
            "group_candidate": "herbivores",
            "profile_id": "ayu",
            "catch_scope": "individual",
            "individual_reported_count": 0,
            "table_target_count": 0,
            "reported_window_seconds": 3600,
            "temporal_scope": "bounded_interval_result",
            "individual_quantity_window_review_supported": True,
            "individual_bounded_interval_result_review_supported": True,
            **extra,
        }

    def metadata(self, ids=("a",)):
        return {
            "fixture:" + key: {
                "source_metadata_verified": True,
                "source_asset_sha256": "sha",
                "local_date": "2020-07-01",
                "author_hash": "anonymous",
                "source_location_fingerprint": "same-context",
                "legacy_country": "JP",
                "coordinates": [1, 2],
                "private_name": "DO_NOT_COPY",
            }
            for key in ids
        }

    def prepare(self, row=None, app=None):
        return prepare_records([row or self.row()], app or {}, self.metadata())

    def test_zero_kept_once_and_missing_features_nullable(self):
        rows, audit = self.prepare()
        self.assertEqual(1, len(rows))
        self.assertEqual(0, rows[0]["responses"][0]["value"])
        self.assertEqual("source_reported_count", rows[0]["responses"][0]["response_kind"])
        self.assertTrue(rows[0]["view_masks"]["personal_bounded_count_clock"])
        self.assertIsNone(rows[0]["features"]["oxygen"])
        self.assertIsNone(rows[0]["nullable_feature_presence"]["oxygen_quantified"])
        self.assertIsNone(rows[0]["verified_geo_context"])
        self.assertNotIn("DO_NOT_COPY", json.dumps(rows))
        self.assertNotIn("legacy_country", json.dumps(rows))
        self.assertEqual(0, audit["verified_sessions_created"])

    def test_reviewed_phase_facts_are_retained_without_rebinding_units_or_whole_zero(self):
        facts = [
            {"kind": "personal_stage_zero", "count": 0, "unit": "target_fish", "locator": "stage"},
            {"kind": "break_clock", "start": "12:00", "end": "13:30", "locator": "break"},
            {
                "kind": "approximate_last_hour_weight_kg",
                "value": 2.5,
                "unit": "kg",
                "locator": "late",
            },
        ]
        row = self.row(
            individual_reported_count=4, table_target_count=4, reported_phase_facts=facts
        )
        output, audit = self.prepare(row)
        self.assertEqual(output[0]["reviewed_phase_facts"], facts)
        self.assertEqual(len(output[0]["responses"]), 1)
        self.assertEqual(output[0]["responses"][0]["value"], 4)
        self.assertEqual(audit["source_phase_fact_items_not_session_units"], 3)
        output[0]["reviewed_phase_facts"][0]["count"] = 99
        self.assertEqual(facts[0]["count"], 0)
        legacy, _ = self.prepare()
        self.assertNotIn("reviewed_phase_facts", legacy[0])

    def test_natural_only_explicit_no_decoy_subtraction(self):
        result = responses(
            self.row(
                individual_reported_count=8,
                table_target_count=10,
                source_initial_decoy_purchase_count=2,
            )
        )
        self.assertEqual("source_reported_count", result[0]["response_kind"])
        natural = responses(
            self.row(
                individual_reported_count=8,
                reported_natural_capture_count=8,
                decoy_inclusive_personal_score=10,
            )
        )
        self.assertEqual(
            ["natural_capture", "decoy_inclusive"], [r["response_kind"] for r in natural]
        )
        self.assertEqual([8, 10], [r["value"] for r in natural])

    def test_approximation_not_bounds_or_exact_table(self):
        result = responses(
            self.row(
                individual_reported_count=None, table_target_count=10, approximate_personal_count=10
            )
        )
        self.assertEqual(1, len(result))
        self.assertEqual("approximate_point", result[0]["precision"])
        self.assertIsNone(result[0]["lower_bound"])
        rows, _ = self.prepare(
            self.row(individual_reported_count=None, approximate_personal_count=10)
        )
        self.assertFalse(rows[0]["view_masks"]["personal_count_clock"])

    def test_inventory_tally_weight_and_party_distinct(self):
        for kind, expected in (
            ("ending_livewell_inventory_excluding_decoys", "inventory"),
            ("accepted_weighing_tally", "tally"),
        ):
            self.assertEqual(
                expected, responses(self.row(outcome_measurement_kind=kind))[0]["response_kind"]
            )
        result = responses(
            self.row(
                individual_reported_count=None,
                personal_reported_weight_kg=21,
                party_reported_count=25,
            )
        )
        self.assertEqual(["party", "weight"], [r["response_kind"] for r in result])
        self.assertEqual(["fish", "kg"], [r["unit"] for r in result])

    def test_stages_not_summed_or_expanded(self):
        row = self.row(
            reported_stage_counts=[{"count": 3}, {"count": 20}],
            zero_stage_evidence=[{"count": 0, "scope": "initial_no_response"}],
        )
        rows, audit = self.prepare(row)
        self.assertEqual(1, audit["source_report_rows"])
        self.assertEqual(4, len(rows[0]["responses"]))
        self.assertEqual("source_claim_count", rows[0]["responses"][-1]["unit"])
        self.assertTrue(rows[0]["view_masks"]["any_stage"])

    def test_bad_actor_clock_not_rate_flag(self):
        rows, _ = self.prepare(self.row(window_alignment="participant_start_mismatch"))
        self.assertFalse(rows[0]["view_masks"]["personal_count_clock"])
        self.assertEqual(3600, rows[0]["exposure"]["reported_elapsed_seconds"])
        self.assertIsNone(rows[0]["exposure"]["net_active_rod_seconds"])
        self.assertFalse(any("ready" in k for k in rows[0]["view_masks"]))

    def test_context_not_duplicate_only_checked_links_cluster(self):
        rows = [self.row("a"), self.row("b")]
        output, _ = prepare_records(rows, {}, self.metadata(("a", "b")))
        self.assertNotEqual(output[0]["split_cluster_key"], output[1]["split_cluster_key"])
        link = {
            "source_keys": ["fixture:a", "fixture:b"],
            "relation": "checked_same_party",
            "source_asset_sha256_by_key": {"fixture:a": "sha", "fixture:b": "sha"},
            "evidence_reference": "synthetic-review#pair",
            "private_name": "DO_NOT_COPY",
        }
        output, _ = prepare_records(rows, {}, self.metadata(("a", "b")), strong_links=[link])
        self.assertEqual(output[0]["split_cluster_key"], output[1]["split_cluster_key"])
        self.assertNotIn("DO_NOT_COPY", json.dumps(output))
        link["relation"] = "same_waterbody_day"
        with self.assertRaises(ValueError):
            prepare_records(rows, {}, self.metadata(("a", "b")), strong_links=[link])

    def test_changed_link_sha_rejected(self):
        link = {
            "source_keys": ["fixture:a", "fixture:b"],
            "relation": "checked_same_party",
            "source_asset_sha256_by_key": {"fixture:a": "changed", "fixture:b": "sha"},
            "evidence_reference": "fixture",
        }
        with self.assertRaises(ValueError):
            prepare_records(
                [self.row("a"), self.row("b")], {}, self.metadata(("a", "b")), strong_links=[link]
            )

    def test_duplicates_or_unverified_metadata_rejected(self):
        with self.assertRaises(ValueError):
            prepare_records([self.row(), self.row()], {}, self.metadata())
        metadata = self.metadata()
        metadata["fixture:a"]["source_metadata_verified"] = False
        with self.assertRaises(ValueError):
            prepare_records([self.row()], {}, metadata)

    def test_profile_constraints_preserved_and_sha_checked(self):
        app = {
            "source_records": [
                {
                    "source_id": "fixture",
                    "report_id": "a",
                    "source_asset_sha256": "sha",
                    "local_date": "2020-07-01",
                    "group_candidate": "herbivores",
                    "profile_id": "ayu",
                    "typical_guild_profile_applicable_without_individual_stomach_sample": True,
                    "constraints": ["Territorial response is not bait ingestion"],
                }
            ]
        }
        rows, _ = self.prepare(app=app)
        self.assertEqual(
            app["source_records"][0]["constraints"],
            rows[0]["primary_profile_applicability"]["constraints"],
        )
        app["source_records"][0]["source_asset_sha256"] = "changed"
        with self.assertRaises(ValueError):
            self.prepare(app=app)

    def test_ranges_and_write_jsonl_no_session_expansion(self):
        rows, audit = self.prepare(
            self.row(
                individual_reported_count=None,
                table_target_count=None,
                table_target_ranges=[[2, 8]],
            )
        )
        self.assertEqual("reported_range", rows[0]["responses"][0]["precision"])
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "private.jsonl"
            a = Path(folder) / "audit.json"
            write_export(path, rows, a, audit)
            self.assertEqual(1, len(path.read_text().splitlines()))
            self.assertEqual(1, json.loads(a.read_text())["source_report_rows"])

    def test_geo_requires_reviewed_snapshot_and_source_place_date(self):
        from tools.bite_research.retailer_geography_review import VERIFIED_SNAPSHOTS

        source = {
            "source_asset_sha256": "sha",
            "local_date": "2020-07-01",
            "source_place_sha256": "place",
        }
        reference = {
            "snapshot_sha256": sorted(VERIFIED_SNAPSHOTS)[0],
            "country_code": "JP",
            "spatial_role": "lake_reference_not_angler_position",
            "angler_position_known": False,
            "depth_context": None,
            "reference_lon_lat": [138, 35],
            "position_uncertainty_radius_m": 3000,
            "source_instances": [
                {
                    "source_asset_sha256": "sha",
                    "local_date": "2020-07-01",
                    "source_field_sha256": "place",
                    "source_date_sha256": hashlib.sha256(b"2020-07-01").hexdigest(),
                }
            ],
        }
        record = {"country": "JP", "context": {"reviewed_lake_reference": reference}}
        self.assertEqual([138, 35], verified_geo_context(source, record)["reference_lon_lat"])
        reference["source_instances"][0]["source_field_sha256"] = "wrong"
        with self.assertRaises(ValueError):
            verified_geo_context(source, record)
        reference["snapshot_sha256"] = "not-reviewed"
        self.assertIsNone(verified_geo_context(source, record))
        self.assertIsNone(verified_geo_context(source, {"country": "JP"}))

    def test_readonly_snapshot_guard_and_no_database_changes(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "corpus.sqlite"
            with sqlite3.connect(path) as db:
                db.execute("CREATE TABLE metadata (key TEXT PRIMARY KEY,payload TEXT)")
                db.execute("CREATE TABLE units (source_id TEXT,unit_key TEXT,payload TEXT)")
                db.execute("INSERT INTO metadata VALUES (?,?)", ("inventory", "[]"))
                db.execute(
                    "INSERT INTO units VALUES (?,?,?)",
                    ("fixture", "a", json.dumps({"source_id": "fixture", "unit_key": "a"})),
                )
            before = path.read_bytes()
            rows, audit = read_corpus_snapshot(path, ["fixture:a"])
            self.assertEqual("a", rows["fixture:a"]["unit_key"])
            self.assertTrue(audit["readonly_transaction"])
            self.assertEqual(before, path.read_bytes())
            with patch(
                "tools.bite_research.japan_partial_research._file_sha",
                side_effect=["first", "changed"],
            ):
                with self.assertRaisesRegex(ValueError, "snapshot changed"):
                    read_corpus_snapshot(path, ["fixture:a"])
            with self.assertRaisesRegex(ValueError, "missing"):
                read_corpus_snapshot(path, ["fixture:missing"])


if __name__ == "__main__":
    unittest.main()
