"""Recent MRIP provenance masks and network-budget guards."""

import copy
import io
import json
import tempfile
import unittest
import urllib.error
from pathlib import Path
from unittest.mock import Mock, patch

from tools.bite_research import noaa_recent_pilot as p
from tools.bite_research.corpus_merge import unit


def source_trip(**changes):
    return {
        "id_code": "1123420250114001",
        "year": "2025",
        "wave": "1",
        "month": "1",
        "st": "12",
        "hrsf": "2.5",
        "celltype": "1",
        "add_hrs": "",
        "catch": "1",
        "sep_fish": "8",
        "cntrbtrs": "1",
        "gear": "1",
        "mode_fx": "7",
        "prim1": "8777020105",
        "prim1_common": "CHANNEL CATFISH",
        "prim2": "",
        "prim2_common": "",
        "prt_code": "1123420250114001",
        "imp_rec": "0",
        **changes,
    }


def source_catch(**changes):
    return {
        "id_code": "1123420250114001",
        "sp_code": "8777020105",
        "common": "CHANNEL CATFISH",
        "tot_cat": "1",
        "claim_unadj": "0",
        "harvest_unadj": "1",
        "release_unadj": "0",
        "imp_rec": "0",
        **changes,
    }


def normalized(t=None, c=None):
    return p.normalize_partition(
        [t or source_trip()], [c or source_catch()], unit, year=2025, wave=1
    )[0][0]


class RecentTests(unittest.TestCase):
    def test_explicit_observed_zero_is_ready(self):
        row = normalized()
        self.assertTrue(row["rate_ready"])
        self.assertEqual(row["source_id"], "noaa_mrip2025")
        self.assertEqual(row["target_taxa"], ["Ictalurus punctatus"])

    def test_unknown_blank_sentinel_nonzero_not_ready(self):
        for value in ["", ".", "NA", "2", "88", "unknown", None]:
            with self.subTest(value=value):
                row = normalized(source_trip(imp_rec=value))
                self.assertFalse(row["rate_ready"])
                self.assertEqual(
                    row["outcomes"]["noaa_sp_code:8777020105"]["source_unadjusted_count"], 1
                )

    def test_missing_column_not_zero(self):
        trip = source_trip()
        del trip["imp_rec"]
        self.assertEqual(
            normalized(trip)["context"]["strict_observed_review"]["trip_imp_rec_status"],
            "unknown_absent_column",
        )
        self.assertFalse(normalized(trip)["rate_ready"])

    def test_borrowed_original_year_never_current_date(self):
        identifier = "1123420180114001"
        row = normalized(
            source_trip(id_code=identifier, imp_rec="1"),
            source_catch(id_code=identifier, imp_rec="1"),
        )
        self.assertFalse(row["rate_ready"])
        self.assertIsNone(row["local_date"])
        self.assertEqual(
            row["context"]["strict_observed_review"]["original_collection_year_from_id"], 2018
        )

    def test_observed_flag_wrong_identifier_year_not_ready(self):
        identifier = "1123420180114001"
        row = normalized(source_trip(id_code=identifier), source_catch(id_code=identifier))
        self.assertFalse(row["rate_ready"])
        self.assertIsNone(row["local_date"])

    def test_catch_imputation_and_unknown_preserved(self):
        for value in ["1", "", ".", "2"]:
            self.assertFalse(normalized(c=source_catch(imp_rec=value))["rate_ready"])

    def test_missing_completion_protocol_not_assumed(self):
        trip = source_trip()
        del trip["celltype"]
        self.assertFalse(normalized(trip)["rate_ready"])

    def test_only_target_not_caught_species(self):
        trip = source_trip(prim1="unknown", prim1_common="UNKNOWN")
        rows, _ = p.normalize_partition([trip], [source_catch()], unit, year=2025, wave=1)
        self.assertEqual(rows, [])

    def test_source_input_readonly(self):
        trip, catch = source_trip(), source_catch()
        before = copy.deepcopy((trip, catch))
        normalized(trip, catch)
        self.assertEqual((trip, catch), before)

    def test_verified_original_year_rule_keeps_raw_missing_status(self):
        trip, catch = source_trip(imp_rec=""), source_catch()
        del catch["imp_rec"]
        row = p.normalize_partition(
            [trip], [catch], unit, year=2025, wave=1, source_rule_sha=p.READ_ME_SHA
        )[0][0]
        self.assertTrue(row["rate_ready"])
        review = row["context"]["strict_observed_review"]
        self.assertEqual(review["trip_imp_rec_status"], "unknown_blank")
        self.assertEqual(review["catch_imp_rec_statuses"], ["unknown_absent_column"])
        self.assertEqual(review["provenance_basis"], "verified_NOAA_original_id_year_rule")
        self.assertNotIn("imp_rec", review["blocking_missing_protocol_fields"])

    def test_original_year_rule_never_resolves_explicit_imputed_or_unknown_other(self):
        for value in ["1", "2", "88", "NA"]:
            row = p.normalize_partition(
                [source_trip(imp_rec=value)],
                [source_catch()],
                unit,
                year=2025,
                wave=1,
                source_rule_sha=p.READ_ME_SHA,
            )[0][0]
            self.assertFalse(row["rate_ready"])

    def test_unverified_original_year_rule_not_accepted(self):
        row = p.normalize_partition(
            [source_trip(imp_rec="")],
            [source_catch()],
            unit,
            year=2025,
            wave=1,
            source_rule_sha="unverified",
        )[0][0]
        self.assertFalse(row["rate_ready"])

    def test_party_key_includes_year(self):
        self.assertNotEqual(
            p.noaa_sessions.interview_link("1123420250114001", 2025, 1),
            p.noaa_sessions.interview_link("1123420250114001", 2021, 1),
        )

    def test_stream_never_reads_over_cap(self):
        source = io.BytesIO(b"123456789")
        output = io.BytesIO()
        charged = []
        self.assertEqual(p.stream_body(source, output, 5, charged.append), 5)
        self.assertEqual(source.tell(), 5)
        self.assertEqual(sum(charged), 5)
        self.assertEqual(output.getvalue(), b"12345")

    def test_policy403_halts_before_archives(self):
        opener = Mock()
        opener.open.side_effect = urllib.error.HTTPError(
            "https://apps-st.fisheries.noaa.gov/robots.txt", 403, "Denied", {}, None
        )
        with tempfile.TemporaryDirectory() as directory, patch.object(p.time, "sleep"):
            with self.assertRaises(urllib.error.HTTPError):
                p.collect(directory, opener=opener)
            state = json.loads((Path(directory) / "state.json").read_text())
            self.assertEqual(state["archive_gets"], 0)
            self.assertEqual(state["http_status"], 403)
            with self.assertRaises(p.HaltCollection):
                p.collect(directory, opener=opener)
            self.assertEqual(opener.open.call_count, 1)

    def test_complete_resume_no_network(self):
        with tempfile.TemporaryDirectory() as directory:
            (Path(directory) / "state.json").write_text(
                json.dumps({"status": "complete", "archives": []})
            )
            with patch("urllib.request.build_opener", side_effect=AssertionError("network")):
                self.assertEqual(p.collect(directory)["status"], "complete")

    def test_three_new_exact_targets_share_observed_mask(self):
        cases = [
            ("8850030302", "ATLANTIC MACKEREL", "Scomber scombrus"),
            ("8836010101", "STRIPED MULLET", "Mugil cephalus"),
            ("8836010102", "WHITE MULLET", "Mugil curema"),
        ]
        for code, label, name in cases:
            with self.subTest(code=code):
                trip = source_trip(prim1=code, prim1_common=label)
                observed = p.normalize_partition([trip], [source_catch()], unit, year=2025, wave=1)[
                    0
                ][0]
                self.assertEqual(observed["target_taxa"], [name])
                self.assertTrue(observed["rate_ready"])
                trip["imp_rec"] = "1"
                imputed = p.normalize_partition(
                    [trip], [source_catch()], unit, year=2025, wave=1, source_rule_sha=p.READ_ME_SHA
                )[0][0]
                self.assertFalse(imputed["rate_ready"])

    def test_new_target_code_label_conflict_not_resolved(self):
        with self.assertRaisesRegex(ValueError, "exact target code/label conflict"):
            p.normalize_partition(
                [source_trip(prim1="8836010101", prim1_common="MULLET FAMILY")],
                [source_catch()],
                unit,
                year=2025,
                wave=1,
            )

    def test_eight_targets_do_not_mutate_frozen_five_mapping(self):
        from tools.bite_research import noaa_recent_five_target_baseline as baseline

        self.assertEqual(len(baseline.TARGETS), 5)
        self.assertEqual(len(p.TARGETS), 8)
        self.assertNotIn("noaa_sp_code:8850030302", baseline.TARGETS)

    def test_external_metadata_folder_is_used_and_hash_checked(self):
        with tempfile.TemporaryDirectory() as directory:
            external = Path(directory) / "metadata"
            external.mkdir()
            (external / "readme.pdf").write_bytes(b"unverified external document")
            with self.assertRaisesRegex(ValueError, "Original-year provenance source pin mismatch"):
                p.prepare_archive(
                    b"not reached before metadata verification", unit, 2025, metadata_root=external
                )
            self.assertEqual(p.resolve_readme(metadata_root=external), external / "readme.pdf")

    def test_custom_data_root_load_uses_external_metadata(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory) / "data"
            root.mkdir()
            docs = Path(directory) / "docs"
            docs.mkdir()
            (docs / "readme.pdf").write_bytes(b"invalid source document")
            assets = []
            for year in p.YEARS:
                name = f"ps_{year}_csv.zip"
                body = b"placeholder archive"
                (root / name).write_bytes(body)
                assets.append(
                    {
                        "year": year,
                        "path": name,
                        "url": p.ROOT_URL + name,
                        "bytes": len(body),
                        "sha256": p.sha(body),
                    }
                )
            state = {"status": "complete", "archives": assets}
            (root / "state.json").write_text(json.dumps(state))
            snapshot = {
                "state_sha256": p.sha((root / "state.json").read_bytes()),
                "adapter_sha256": p.sha(Path(p.__file__).read_bytes()),
                "normalizer_sha256": p.sha(Path(p.noaa_sessions.__file__).read_bytes()),
                "archives": assets,
            }
            snapshot_path = Path(directory) / "snapshot.json"
            snapshot_path.write_text(json.dumps(snapshot))
            with self.assertRaisesRegex(ValueError, "Original-year provenance source pin mismatch"):
                p.load_batch(root, unit, snapshot_path=snapshot_path, metadata_root=docs)

    def test_metadata_path_options_are_exclusive(self):
        with self.assertRaises(ValueError):
            p.resolve_readme("explicit.pdf", "metadata")

    def test_redirect_not_followed(self):
        self.assertIsNone(
            p.NoRedirect().redirect_request(None, None, 302, "", {}, "https://example.com/login")
        )
