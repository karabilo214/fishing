"""Source report totals/windows do not imply per-angler natural catch or range midpoints."""

import copy
import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from tools.bite_research import japan_reports
from tools.bite_research.casting_report_schema_audit import (
    coverage,
    in_frame,
    review_sample,
    verify_selection,
)
from tools.bite_research.tests.test_japan_scope import document


def component(total=5, range_value=None, size="5 - 10 cm"):
    return {
        "source_taxon": "アユ",
        "source_size": size,
        "source_count": "合計 5 匹" if range_value is None else "2 - 7 匹",
        "reported_total": total,
        "reported_range": range_value,
    }


def meta(key="1", target="アユ", entries=None, location="Synthetic川"):
    return {
        "report_id": key,
        "target": target,
        "location": location,
        "window": 28800,
        "ayu_entries": entries if entries is not None else [component()],
    }


class CastingReportSchemaTests(unittest.TestCase):
    def test_explicit_intent_not_caught_species_and_juveniles_not_forced_herb(self):
        records = [
            meta(target="トラウト"),
            meta("2", target="稚鮎"),
            meta("3", location="川崎市の池"),
        ]
        self.assertFalse(in_frame(records[0]))
        self.assertFalse(in_frame(records[1]))
        result = coverage(records)
        self.assertEqual(
            result["explicit_juvenile_or_small_ayu_target_reports_not_forced_herbivore"], 1
        )
        self.assertTrue(
            result["habitat_and_biological_adult_not_inferred_from_metadata_word_alone"]
        )
        self.assertEqual(result["quota_added"], 0)

    def test_ranges_remain_ranges_not_points_or_midpoints(self):
        records = [meta(entries=[component(None, [2, 7])])]
        before = copy.deepcopy(records)
        result = coverage(records)
        self.assertEqual(result["ayu_range_entries_kept_separate"], 1)
        self.assertEqual(result["river_word_exact_point_window_frame"], 0)
        self.assertEqual(records, before)

    def test_multiple_same_number_rows_different_sizes_not_summed_or_deduplicated(self):
        records = [meta(entries=[component(9, size="18 - 22 cm"), component(9, size="16 - 20 cm")])]
        result = coverage(records)
        self.assertEqual(result["multiple_ayu_table_entries_in_frame"], 1)
        self.assertEqual(result["single_ayu_table_entry_in_frame"], 0)
        self.assertEqual(result["ayu_exact_point_entries"], 2)
        self.assertFalse(result["multiple_entry_diagnostics"][0]["quantity_summed_or_deduplicated"])

    def fixture(
        self,
        *,
        supported=True,
        multi=False,
        changes=None,
        narrative="River conditions were reported.",
    ):
        text = document(target="アユ", companion="", narrative=narrative).replace(
            "山中湖", "Synthetic川"
        )
        if multi:
            text = text.replace(
                "</table>",
                '</table><table class="result_table"><tr><th>アユ</th><td>12 - 20 cm</td><td>合計 2 匹</td></tr></table>',
                1,
            )
        raw = text.encode()
        source = list(japan_reports.reports(text))[0]
        digest = hashlib.sha256(raw).hexdigest()
        selected = {
            "report_id": "1",
            "source_target_label": "アユ",
            "source_asset_path": "page.html",
            "source_asset_sha256": digest,
        }
        human = {
            "report_id": "1",
            "explicit_source_target_label": "アユ",
            "source_quantity_components": source["catches"],
            "reported_window_seconds": 28800,
            "source_time_label": "6:00～14:00",
            "local_date": "2026-11-25",
            "source_waterbody_fragment": "Synthetic川",
            "locators": [],
            "companions_status": source["companions_status"],
            "report_quantity_declared_window_supported": supported,
            "response_kind": "source_reported_target_quantity",
        }
        human.update(changes or {})
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "page.html").write_bytes(raw)
            return review_sample(
                root,
                {"selected_sources": [selected]},
                {"reports": [human]},
                {"assets": [{"path": "page.html", "sha256": digest}]},
            )

    def test_report_quantity_window_survives_no_personal_or_ending_phrase(self):
        rows, audit = self.fixture()
        self.assertEqual(rows[0]["source_reported_quantity"], 5)
        self.assertEqual(rows[0]["reported_window_seconds"], 28800)
        self.assertFalse(rows[0]["per_angler_or_natural_capture_CPUE_supported"])
        self.assertTrue(rows[0]["companions_not_reported_is_not_solo"])
        self.assertEqual(audit["single_source_quantity_declared_window_supported"], 1)
        self.assertNotIn("PRIVATE PERSON", json.dumps(rows))

    def test_multi_outing_components_keep_record_without_one_window_or_new_sessions(self):
        rows, _ = self.fixture(
            multi=True, supported=False, narrative="Two source outings are described."
        )
        self.assertEqual(len(rows), 1)
        self.assertEqual(len(rows[0]["source_quantity_components"]), 2)
        self.assertIsNone(rows[0]["source_reported_quantity"])
        self.assertFalse(rows[0]["count_inferred_by_subtracting_decoys_or_summing_days"])
        with self.assertRaises(ValueError):
            self.fixture(multi=True, supported=True)

    def test_source_target_clock_and_locator_changes_fail(self):
        for changes in [
            {"explicit_source_target_label": "鮎"},
            {"reported_window_seconds": 3600},
            {"locators": ["absent source phrase"]},
        ]:
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                self.fixture(changes=changes)

    def test_party_decoy_context_retains_raw_point_without_dividing_or_subtracting(self):
        rows, _ = self.fixture(
            narrative="2人で合計込み5匹で終了。",
            changes={
                "locators": ["2人で合計込み5匹で終了"],
                "response_kind": "source_reported_party_inclusive_tally_live_decoy_context",
            },
        )
        self.assertEqual(rows[0]["source_reported_quantity"], 5)
        self.assertFalse(rows[0]["count_inferred_by_subtracting_decoys_or_summing_days"])
        self.assertFalse(rows[0]["per_angler_or_natural_capture_CPUE_supported"])

    def test_source_hash_selection_excludes_old_ids_and_detects_order_changes(self):
        metadata = [meta(str(i)) for i in range(14)]
        index = {
            r["report_id"]: {
                "source_asset_path": r["report_id"] + ".html",
                "source_asset_sha256": hashlib.sha256(r["report_id"].encode()).hexdigest(),
            }
            for r in metadata
        }
        previous = {"0"}
        seed = "synthetic"
        eligible = metadata[1:]
        chosen = sorted(
            eligible,
            key=lambda r: hashlib.sha256(
                (
                    seed + ":" + index[r["report_id"]]["source_asset_sha256"] + ":" + r["report_id"]
                ).encode()
            ).hexdigest(),
        )[:12]
        selection = {
            "seed": seed,
            "excluded_previous_review_count": 1,
            "excluded_id_set_sha256": hashlib.sha256(b'["0"]').hexdigest(),
            "frame_count": 14,
            "frame_unreviewed_count": 13,
            "selected_sources": [
                {
                    "report_id": r["report_id"],
                    "source_target_label": r["target"],
                    **index[r["report_id"]],
                }
                for r in chosen
            ],
        }
        self.assertEqual(len(verify_selection(metadata, index, selection, previous)), 12)
        selection["selected_sources"].reverse()
        with self.assertRaises(ValueError):
            verify_selection(metadata, index, selection, previous)


if __name__ == "__main__":
    unittest.main()
