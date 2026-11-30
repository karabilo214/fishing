"""MRIP readiness checks retain partial observations and reject fabricated individual zeros."""

import csv
import hashlib
import io
import json
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest.mock import patch

from tools.bite_research.corpus_merge import unit
from tools.bite_research.noaa_sessions import audit_rows, load_batch, normalize, prepare


def trip(**changes):
    return {
        "id_code": "1123420240114001",
        "year": "2024",
        "month": "1",
        "wave": "1",
        "st": "12",
        "hrsf": "2.5",
        "celltype": "1",
        "add_hrs": "",
        "catch": "1",
        "sep_fish": "8",
        "cntrbtrs": "1",
        "gear": "1",
        "mode_fx": "7",
        "prim1": "123",
        "prim1_common": "Target species",
        "prim2": "124",
        "prim2_common": "",
        "party": "4",
        "prt_code": "1123420240114001",
        "leader": "1123420240114001",
        "intsite": "10",
        "psu_id": "PRIVATE ASSIGNMENT",
        "strat_id": "PRIVATE STRATUM",
        "var_id": "PRIVATE VARIANCE",
        "zip": "PRIVATE HOME",
        "age": "PRIVATE AGE",
        "sex": "PRIVATE SEX",
        "wp_int": "20",
        **changes,
    }


def catch(**changes):
    return {
        "id_code": "1123420240114001",
        "sp_code": "125",
        "common": "Caught species",
        "tot_cat": "2.5",
        "claim_unadj": "4",
        "harvest_unadj": "0",
        "release_unadj": "1",
        "wp_catch": "25",
        **changes,
    }


def archive(waves):
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w") as result:
        for wave, (trips, catches) in waves.items():
            for kind, records, required in (
                ("trip", trips, ["id_code", "year", "month", "wave", "st", "hrsf"]),
                ("catch", catches, ["id_code", "sp_code", "tot_cat"]),
            ):
                out = io.StringIO()
                fields = list(dict.fromkeys(required + [key for row in records for key in row]))
                writer = csv.DictWriter(out, fieldnames=fields)
                writer.writeheader()
                writer.writerows(records)
                result.writestr(f"{kind}_2024{wave}.csv", out.getvalue())
    return buffer.getvalue()


def rows(trips=None, catches=None):
    return normalize(
        [trip()] if trips is None else trips,
        [catch()] if catches is None else catches,
        unit,
        year=2024,
        wave=1,
    )[0]


class NoaaSessionTests(unittest.TestCase):
    def test_species_rows_join_once_with_individual_unadjusted_catch_and_respondent_hours(self):
        result = rows(
            catches=[catch(), catch(sp_code="126", tot_cat="2", claim_unadj="0", release_unadj="2")]
        )
        self.assertEqual(len(result), 1)
        row = result[0]
        self.assertEqual(row["source_id"], "noaa_mrip2024")
        self.assertEqual(row["kind"], "angling_session")
        self.assertTrue(row["rate_ready"])
        self.assertEqual(row["effort"], 2.5)
        self.assertEqual(row["context"]["individual_unadjusted_total"], 7)
        self.assertEqual(row["outcomes"]["noaa_sp_code:125"]["source_adjusted_count"], 2.5)
        self.assertEqual(row["outcomes"]["noaa_sp_code:125"]["count"], 5)
        self.assertEqual(row["context"]["source_boat_party_size"], 4)
        self.assertEqual(
            row["context"]["source_target_codes"], ["noaa_sp_code:123", "noaa_sp_code:124"]
        )
        self.assertEqual(row["context"]["source_target_labels"], ["Target species", None])
        self.assertEqual(row["target_taxa"], [])
        self.assertEqual(row["local_date"], "2024-01-14")
        self.assertNotIn("PRIVATE", json.dumps(row))
        self.assertNotIn(trip()["id_code"], json.dumps(row))
        self.assertEqual(row["context"]["survey_design"]["interview_weight"], 20)
        self.assertEqual(row["outcomes"]["noaa_sp_code:125"]["catch_weight"], 25)

    def test_other_form_zero_does_not_become_individual_blank_trip(self):
        row = rows(
            trips=[trip(catch="3", cntrbtrs="0")],
            catches=[catch(sp_code="", common="", tot_cat="0", claim_unadj="0", release_unadj="0")],
        )[0]
        self.assertFalse(row["rate_ready"])
        self.assertEqual(row["kind"], "creel_interview")
        self.assertIsNone(row["context"]["individual_unadjusted_total"])
        self.assertEqual(row["context"]["source_reported_unadjusted_total"], 0)
        self.assertTrue(row["context"]["explicit_unspecified_zero_record"])
        self.assertIsNone(row["outcomes"]["unspecified"]["count"])
        self.assertIn("available_catch_on_another_interview_form", row["flags"])
        self.assertEqual(audit_rows([row], 0)["rate_ready_individual_zero_sessions"], 0)
        self.assertEqual(audit_rows([row], 0)["explicit_unspecified_zero_on_other_form"], 1)

    def test_source_explicit_zero_is_retained_when_individual_scope_is_confirmed(self):
        row = rows(
            trips=[trip(catch="2", cntrbtrs="88")],
            catches=[catch(sp_code="", common="", tot_cat="0", claim_unadj="0", release_unadj="0")],
        )[0]
        self.assertTrue(row["rate_ready"])
        self.assertEqual(row["context"]["individual_unadjusted_total"], 0)
        self.assertEqual(row["outcomes"]["unspecified"]["count"], 0)
        self.assertEqual(audit_rows([row], 0)["rate_ready_individual_zero_sessions"], 1)
        self.assertEqual(row["context"]["source_available_catch_contributors_code"], "88")

    def test_boat_zero_placeholders_do_not_require_populated_catch_estimation_cell(self):
        zero = catch(sp_code="", common="", tot_cat="0", claim_unadj="0", release_unadj="0")
        for mode in ("5", "7"):
            with self.subTest(mode=mode):
                row = rows(trips=[trip(catch="2", celltype="", mode_fx=mode)], catches=[zero])[0]
                self.assertTrue(row["rate_ready"])
                self.assertEqual(row["context"]["individual_unadjusted_total"], 0)
                self.assertEqual(
                    row["context"]["completion_basis"], "completed_boat_access_intercept_protocol"
                )
        headboat = rows(trips=[trip(catch="2", celltype="", mode_fx="4")], catches=[zero])[0]
        self.assertFalse(headboat["rate_ready"])
        self.assertEqual(headboat["context"]["completion_basis"], "trip_completion_unknown")
        incomplete = rows(
            trips=[trip(catch="2", celltype="", mode_fx="7", add_hrs="1")], catches=[zero]
        )[0]
        self.assertFalse(incomplete["rate_ready"])

    def test_missing_species_record_is_unknown_even_for_no_available_fish(self):
        row = rows(trips=[trip(catch="2")], catches=[])[0]
        self.assertEqual(row["outcomes"], {})
        self.assertIsNone(row["context"]["individual_unadjusted_total"])
        self.assertFalse(row["rate_ready"])
        self.assertIn("catch_record_missing_not_verified_zero", row["flags"])

    def test_group_catch_is_not_divided_by_contributors_or_party_size(self):
        row = rows(trips=[trip(sep_fish="2", cntrbtrs="2")])[0]
        self.assertEqual(row["context"]["source_reported_unadjusted_total"], 5)
        self.assertIsNone(row["context"]["individual_unadjusted_total"])
        self.assertIsNone(row["outcomes"]["noaa_sp_code:125"]["count"])
        self.assertFalse(row["rate_ready"])
        self.assertEqual(row["effort"], 2.5)

    def test_individual_interviews_share_party_cluster_without_becoming_one_person(self):
        second = "1123420240114002"
        prepared = rows(
            trips=[trip(), trip(id_code=second)], catches=[catch(), catch(id_code=second)]
        )
        audit = audit_rows(prepared, 0)
        self.assertEqual(audit["rate_ready_individual_sessions"], 2)
        self.assertEqual(audit["identified_party_clusters"], 1)
        self.assertEqual(audit["rate_ready_identified_party_clusters"], 1)
        target = next(t for t in audit["targets"] if t["source_code"] == "noaa_sp_code:123")
        self.assertEqual(target["rate_ready_sessions"], 2)
        self.assertEqual(target["rate_ready_identified_party_clusters"], 1)
        self.assertEqual(prepared[0]["unit_key"], prepared[1]["context"]["party_cluster_hash"])
        self.assertNotIn(trip()["prt_code"], json.dumps(prepared))

    def test_expected_hours_do_not_complete_or_lengthen_an_interview(self):
        row = rows(trips=[trip(celltype="2", mode_fx="3", add_hrs="3")])[0]
        self.assertEqual(row["effort"], 2.5)
        self.assertEqual(row["context"]["expected_additional_hours"], 3)
        self.assertFalse(row["rate_ready"])
        self.assertIn("incomplete_reported_additional_hours", row["flags"])
        shore = rows(trips=[trip(celltype="", mode_fx="3", add_hrs="0")])[0]
        self.assertTrue(shore["rate_ready"])
        self.assertEqual(shore["context"]["completion_basis"], "shore_no_additional_hours_reported")
        unknown = rows(trips=[trip(celltype="", mode_fx="3", add_hrs="")])[0]
        self.assertFalse(unknown["rate_ready"])

    def test_conflicting_completion_non_hook_gear_and_imputation_do_not_qualify(self):
        for t, c, flag in [
            (trip(add_hrs="1"), catch(), "trip_completion_source_conflict"),
            (trip(gear="3"), catch(), "hook_and_line_not_confirmed"),
            (trip(), catch(imp_rec="1"), "imputed_interview"),
        ]:
            with self.subTest(flag=flag):
                row = rows(trips=[t], catches=[c])[0]
                self.assertIn(flag, row["flags"])
                self.assertFalse(row["rate_ready"])
                self.assertEqual(row["outcomes"]["noaa_sp_code:125"]["source_unadjusted_count"], 5)

    def test_absent_day_does_not_discard_catch_exposure_and_hawaii_is_oceania(self):
        identifier = "PRIVATE INVALID ID"
        row = rows(trips=[trip(id_code=identifier, st="15")], catches=[catch(id_code=identifier)])[
            0
        ]
        self.assertIsNone(row["local_date"])
        self.assertTrue(row["rate_ready"])
        self.assertEqual(row["region"], "Oceania")
        self.assertIn("interview_date_unreadable_or_partition_mismatch", row["flags"])
        self.assertNotIn(identifier, json.dumps(row))

    def test_invalid_effort_or_unadjusted_components_preserve_partial_records(self):
        for t, c in [
            (trip(hrsf="NaN"), catch()),
            (trip(), catch(release_unadj="")),
            (trip(), catch(claim_unadj="1.5")),
        ]:
            with self.subTest(trip=t["hrsf"], catch=c["claim_unadj"]):
                row = rows(trips=[t], catches=[c])[0]
                self.assertFalse(row["rate_ready"])
                self.assertEqual(len(row["outcomes"]), 1)
                json.dumps(row, allow_nan=False)

    def test_duplicate_keys_and_orphans_fail_instead_of_multiplying_units(self):
        for trips, catches in [
            ([trip(), trip()], [catch()]),
            ([trip()], [catch(), catch()]),
            ([trip()], [catch(id_code="orphan")]),
        ]:
            with self.assertRaises(ValueError):
                rows(trips, catches)

    def test_synthetic_effort_rows_are_excluded_from_the_observed_interview_frame(self):
        data = archive({1: ([trip(), trip(id_code="synthetic", month="99")], [catch()])})
        prepared, excluded = prepare(data, unit, year=2024)
        self.assertEqual(len(prepared), 1)
        self.assertEqual(excluded, 1)
        self.assertEqual(audit_rows(prepared, excluded)["source_catch_rows"], 1)

    def test_repeat_interview_across_wave_tables_fails(self):
        data = archive({1: ([trip()], [catch()]), 2: ([trip(wave="2")], [catch()])})
        with self.assertRaisesRegex(ValueError, "across time partitions"):
            prepare(data, unit, year=2024)

    def test_loader_checks_archive_and_binary_documentation_and_returns_cohort_hash(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data = archive({1: ([trip()], [catch()])})
            assets = []
            for name, payload in [("ps_2024_csv.zip", data), ("variables.xls", b"binary workbook")]:
                (root / name).write_bytes(payload)
                assets.append(
                    {
                        "path": name,
                        "bytes": len(payload),
                        "sha256": hashlib.sha256(payload).hexdigest(),
                    }
                )
            manifest = root / "manifest.json"
            manifest.write_text(
                json.dumps({"assets": assets, "year": 2024, "download_budget_bytes": 100000})
            )
            with patch("tools.bite_research.noaa_sessions.CATALOGUE", manifest):
                prepared, audit, pinned = load_batch(root, unit)
                self.assertEqual(len(prepared), 1)
                self.assertEqual(audit["archive_sha256"], hashlib.sha256(data).hexdigest())
                self.assertEqual(audit["quota_added"], 0)
                self.assertTrue(all(a["source"] == "noaa_mrip2024" for a in pinned))
                self.assertTrue(all(a["license"] == "US-public-domain" for a in pinned))
                (root / "variables.xls").write_bytes(b"changed")
                with self.assertRaises(ValueError):
                    load_batch(root, unit)
