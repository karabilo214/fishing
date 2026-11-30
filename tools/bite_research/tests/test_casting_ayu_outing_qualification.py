"""Synthetic source-protocol qualification tests; no private fixtures."""

import copy
import unittest

from tools.bite_research import casting_ayu_outing_qualification as m


def row():
    components = [
        {
            "source_taxon": "アユ",
            "source_count": "合計 24 匹",
            "source_size": "12-20cm",
            "reported_total": 24,
            "reported_range": None,
        }
    ]
    q = {
        "protocol": m.PROTOCOL,
        "protocol_ready": True,
        "typical_river_growth_stage_herbivore_profile_applicable": True,
        "guard_flags": [],
        "strata": {
            "confirmed_foul_only": False,
            "decoy_context": True,
            "party_inclusive_tally_context": True,
            "competition_context": True,
        },
        "source_components": copy.deepcopy(components),
        "source_quantity": 24,
        "reported_elapsed_seconds": 3600,
        "source_report_id": "1",
        "source_asset_sha256": "a" * 64,
        "conservative_source_cluster_id": "b" * 64,
        "count_basis": "source_table_total_natural_personal_and_decoy_basis_unknown",
        "actor_scope": "source_report_outing_actor_or_party_unknown",
        "evidence_field_locators": {
            "quantity": "result_table Ayu single row 合計 point",
            "window": "location_table 時間",
        },
        "companions_status": "not_reported",
    }
    return {
        "source_id": "casting_staff_reports",
        "unit_key": "1",
        "kind": "angling_report",
        "rate_ready": False,
        "effort": None,
        "effort_unit": None,
        "local_date": "2024-06-12",
        "context": {
            "source_target_label": "アユ",
            "reported_window_seconds": 3600,
            "author_hash": None,
            "casting_ayu_report_window": q,
        },
        "outcomes": {"reported_catches": {"entries": components}},
    }


class QualificationTests(unittest.TestCase):
    def test_current_qualification_retires_only_stale_flag_preserving_history(self):
        r = row()
        r["flags"] = ["not_quota_qualified", "licence_unresolved"]
        out, _ = m.apply([r])
        self.assertEqual(out[0]["flags"], ["licence_unresolved"])
        self.assertEqual(
            out[0]["context"]["casting_ayu_prior_qualification_state"]["flags"]["value"],
            r["flags"],
        )
        again, _ = m.apply(out)
        self.assertEqual(again, out)
        r["context"]["casting_ayu_report_window"]["protocol_ready"] = False
        retained, _ = m.apply([r])
        self.assertEqual(retained, [r])

    def test_party_reported_quantity_and_window_kept_not_divided(self):
        r = row()
        original = copy.deepcopy(r)
        out, audit = m.apply([r])
        result = out[0]
        self.assertEqual(r, original)
        self.assertEqual(result["kind"], "angling_session")
        self.assertTrue(result["rate_ready"])
        self.assertEqual(result["effort"], 3600)
        self.assertEqual(result["effort_unit"], "source_reported_outing_window_seconds")
        endpoint = result["outcomes"]["reported_outing_quantity"]
        self.assertEqual(endpoint["count"], 24)
        self.assertEqual(endpoint["companions_status"], "not_reported")
        self.assertTrue(endpoint["strata"]["decoy_context"])
        self.assertEqual(result["outcomes"]["reported_catches"], r["outcomes"]["reported_catches"])
        self.assertEqual(
            result["context"]["casting_ayu_prior_qualification_state"]["kind"]["value"],
            "angling_report",
        )
        self.assertFalse(result["context"]["unconditional_binary_success_probability_supported"])
        self.assertEqual(audit["qualified_missing_author"], 1)

    def test_each_guard_or_profile_failure_retains_entire_nonready_record(self):
        for change in (
            {"protocol_ready": False},
            {"typical_river_growth_stage_herbivore_profile_applicable": False},
            {"guard_flags": ["pooled_multiple_outings"]},
            {"guard_flags": ["calendar_conflict"]},
            {"strata": {"confirmed_foul_only": True}},
        ):
            r = row()
            r["context"]["casting_ayu_report_window"].update(change)
            out, audit = m.apply([r])
            self.assertEqual(out, [r])
            self.assertEqual(audit["qualified_reported_outings"], 0)

    def test_binding_changes_rejected(self):
        for field, value in (
            ("source_quantity", 12),
            ("reported_elapsed_seconds", 7200),
            ("source_report_id", "2"),
            ("source_asset_sha256", "invalid"),
            ("conservative_source_cluster_id", "invalid"),
        ):
            r = row()
            r["context"]["casting_ayu_report_window"][field] = value
            with self.assertRaises(ValueError):
                m.apply([r])

    def test_no_range_midpoint_or_zero_natural_inference(self):
        for change in ({"reported_range": [0, 24]}, {"reported_total": 0}):
            r = row()
            r["outcomes"]["reported_catches"]["entries"][0].update(change)
            with self.assertRaises(ValueError):
                m.apply([r])

    def test_conservative_cluster_no_quantity_sum(self):
        a, b = row(), row()
        b["unit_key"] = "2"
        b["context"]["casting_ayu_report_window"]["source_report_id"] = "2"
        out, audit = m.apply([a, b])
        self.assertEqual(audit["qualified_reported_outings"], 2)
        self.assertEqual(audit["conservative_qualified_clusters"], 1)
        self.assertEqual(
            [r["outcomes"]["reported_outing_quantity"]["count"] for r in out], [24, 24]
        )
        self.assertFalse(
            out[0]["context"]["probable_shared_outing_cluster_is_proven_party_identity"]
        )

    def test_duplicate_source_id_rejected(self):
        with self.assertRaises(ValueError):
            m.apply([row(), row()])

    def test_unrelated_record_unchanged(self):
        r = row()
        r["source_id"] = "other"
        self.assertEqual(m.apply([r])[0], [r])

    def test_old_readiness_and_absence_preserved(self):
        r = row()
        del r["effort"]
        out, _ = m.apply([r])
        old = out[0]["context"]["casting_ayu_prior_qualification_state"]
        self.assertFalse(old["effort"]["present"])
        self.assertFalse(old["rate_ready"]["value"])

    def test_reapplication_preserves_original_prior_state(self):
        once, _ = m.apply([row()])
        twice, _ = m.apply(once)
        self.assertEqual(once, twice)

    def test_source_field_conflict_blocks_binding(self):
        r = row()
        r["context"]["source_field_conflicts"] = {"時間": ["08-09", "08-10"]}
        with self.assertRaises(ValueError):
            m.apply([r])
