"""Archive origin is not a fishing location; lake evidence is date-independent."""

import copy
import unittest

from tools.bite_research.japan_reports import reports
from tools.bite_research.retailer_geography_review import NAMESPACE, VERIFIED_SNAPSHOTS, apply


def legacy_casting():
    # The legacy parser assigns Japan even though this location text is unresolved.
    html = """<div class="result_detail">
    <a href="https://castingnet.jp/shop/choka_detail.php?s=47&amp;no=42">report</a>
    <p class="day">2026年11月25日(水)</p>
    <table class="result_table"><tr><th>ワカサギ</th><td>5cm</td><td>1匹</td></tr></table>
    <table class="location_table"><tr><th>釣り場など</th><td>Unreviewed place</td></tr>
    <tr><th>時間</th><td>7:00～8:00</td></tr></table></div>"""
    parsed = next(reports(html))
    return {
        "source_id": parsed["source_id"],
        "unit_key": parsed["report_id"],
        "country": parsed["country"],
        "region": parsed["region"],
        "waterbody_key": "JP:source-label:unchanged",
        "local_date": parsed["local_date"],
        "effort": None,
        "rate_ready": False,
        "context": {
            "source_fields": parsed["source_fields"],
            "source_url": parsed["source_url"],
            "raw_provenance": {"sha256": "original"},
        },
    }


class GeographyTests(unittest.TestCase):
    def test_legacy_parser_jp_origin_cannot_establish_fishing_country(self):
        row = legacy_casting()
        self.assertEqual(row["country"], "JP")
        original = copy.deepcopy(row)
        apply([row])
        self.assertIsNone(row["country"])
        self.assertEqual(row["region"], "Unresolved")
        self.assertEqual(row["context"]["source_fields"], original["context"]["source_fields"])
        self.assertEqual(row["context"]["raw_provenance"], original["context"]["raw_provenance"])

    def test_archive_origin_is_preserved_separately_and_not_fishing_country(self):
        row = legacy_casting()
        apply([row])
        origin = row["context"][NAMESPACE]["archive_origin"]
        self.assertEqual(origin["country_code"], "JP")
        self.assertEqual(origin["role"], "archive_origin_not_fishing_country")
        self.assertTrue(origin["not_fishing_country"])
        self.assertIsNone(row["country"])
        self.assertEqual(row["waterbody_key"], "JP:source-label:unchanged")

    def lake(self, snapshot=None, **extra):
        return {
            "snapshot_sha256": snapshot or sorted(VERIFIED_SNAPSHOTS)[0],
            "country_code": "JP",
            "spatial_role": "lake_reference_not_angler_position",
            **extra,
        }

    def test_both_verified_snapshots_for_all_three_sources(self):
        for source in (
            "casting_staff_reports",
            "kishinami_target_reports",
            "bunbun_target_reports",
        ):
            for snapshot in VERIFIED_SNAPSHOTS:
                with self.subTest(source=source, snapshot=snapshot):
                    row = legacy_casting()
                    row.update(source_id=source, country=None, region="Unresolved")
                    row["context"]["reviewed_lake_reference"] = self.lake(snapshot)
                    audit = apply([row])
                    self.assertEqual(row["country"], "JP")
                    self.assertEqual(row["region"], "Eurasia")
                    self.assertEqual(row["context"][NAMESPACE]["snapshot_sha256"], snapshot)
                    self.assertEqual(audit["verified_lake_country_records"], 1)
                    self.assertEqual(audit["quota_added"], 0)

    def test_country_confirmation_does_not_resolve_weekday_or_weather_date(self):
        row = legacy_casting()
        reference = self.lake(
            date_status="calendar_weekday_conflict",
            weather_eligible=False,
            source_reported_local_date="2025-01-31",
        )
        row["context"]["reviewed_lake_reference"] = reference
        original_date = row["local_date"]
        apply([row])
        self.assertEqual(row["country"], "JP")
        self.assertEqual(row["local_date"], original_date)
        self.assertIs(row["context"]["reviewed_lake_reference"], reference)
        self.assertFalse(reference["weather_eligible"])
        self.assertTrue(row["context"][NAMESPACE]["country_evidence_independent_of_calendar_date"])
        self.assertFalse(row["context"][NAMESPACE]["calendar_date_conflict_resolved"])

    def test_manual_kishinami_and_bunbun_seed_countries_without_proof_untouched(self):
        for source in ("kishinami_target_reports", "bunbun_target_reports"):
            for country in ("JP", None, "US"):
                with self.subTest(source=source, country=country):
                    row = legacy_casting()
                    row.update(source_id=source, country=country)
                    before = copy.deepcopy(row)
                    self.assertEqual(apply([row])["records_changed"], 0)
                    self.assertEqual(row, before)

    def test_explicit_non_jp_conflict_is_atomic_for_entire_batch(self):
        rows = [legacy_casting(), legacy_casting()]
        rows[1].update(source_id="bunbun_target_reports", country="US", region="North America")
        rows[1]["context"]["reviewed_lake_reference"] = self.lake()
        before = copy.deepcopy(rows)
        with self.assertRaisesRegex(ValueError, "non-JP"):
            apply(rows)
        self.assertEqual(rows, before)

    def test_explicit_foreign_casting_country_without_jp_proof_is_unchanged(self):
        row = legacy_casting()
        row.update(country="NZ", region="Oceania")
        before = copy.deepcopy(row)
        self.assertEqual(apply([row])["records_changed"], 0)
        self.assertEqual(row, before)

    def test_only_exact_snapshot_country_role_contract_confirms_country(self):
        invalid = [
            self.lake(snapshot="12ee"),
            self.lake(snapshot="f" * 64),
            self.lake(country_code="US"),
            self.lake(spatial_role="angler_position"),
            {
                "snapshot_sha256": [],
                "country_code": "JP",
                "spatial_role": "lake_reference_not_angler_position",
            },
            None,
        ]
        for reference in invalid:
            with self.subTest(reference=reference):
                row = legacy_casting()
                row["context"]["reviewed_lake_reference"] = copy.deepcopy(reference)
                apply([row])
                self.assertIsNone(row["country"])
                self.assertEqual(row["context"]["reviewed_lake_reference"], reference)

    def test_other_sources_untouched_even_with_conflicting_lake_context(self):
        row = legacy_casting()
        row.update(source_id="another_provider", country="US")
        row["context"]["reviewed_lake_reference"] = self.lake()
        before = copy.deepcopy(row)
        apply([row])
        self.assertEqual(row, before)

    def test_positions_depth_dates_effort_and_quota_do_not_change(self):
        row = legacy_casting()
        row.update(
            position={"lat": 1, "lon": 2},
            depth=12,
            effort=4,
            effort_unit="rod_hours",
            quota_eligible=False,
            rate_ready=False,
        )
        precise = {"latitude": 3, "longitude": 4, "source": "existing"}
        row["context"]["precise_position"] = precise
        row["context"]["date_conflict"] = True
        before = copy.deepcopy(row)
        apply([row])
        self.assertIs(row["context"]["precise_position"], precise)
        for key, value in before.items():
            if key not in ("country", "region", "context"):
                self.assertEqual(row[key], value)
        for key, value in before["context"].items():
            self.assertEqual(row["context"][key], value)
        self.assertFalse(
            {"latitude", "longitude", "depth", "depth_context", "reference_lon_lat"}
            & set(row["context"][NAMESPACE])
        )

    def test_existing_different_geography_context_cannot_be_overwritten(self):
        rows = [legacy_casting(), legacy_casting()]
        rows[1]["context"][NAMESPACE] = {"status": "another_review"}
        before = copy.deepcopy(rows)
        with self.assertRaisesRegex(ValueError, "cannot be overwritten"):
            apply(rows)
        self.assertEqual(rows, before)

    def test_idempotent_after_masking_and_after_verification(self):
        rows = [legacy_casting(), legacy_casting()]
        rows[1]["context"]["reviewed_lake_reference"] = self.lake()
        apply(rows)
        before = copy.deepcopy(rows)
        audit = apply(rows)
        self.assertEqual(rows, before)
        self.assertEqual(audit["records_changed"], 0)
        self.assertEqual(audit["country_fields_changed"], 0)
        self.assertEqual(audit["region_fields_changed"], 0)

    def test_bad_later_context_cannot_partially_mask_earlier_row(self):
        rows = [legacy_casting(), legacy_casting()]
        rows[1]["context"] = None
        before = copy.deepcopy(rows)
        with self.assertRaisesRegex(ValueError, "provenance dictionary"):
            apply(rows)
        self.assertEqual(rows, before)


if __name__ == "__main__":
    unittest.main()
