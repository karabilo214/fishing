"""Offline regression tests; fixtures are synthetic, not research evidence."""

import csv
import hashlib
import io
import json
import sqlite3
import tempfile
import unittest
import urllib.error
import urllib.request
import zipfile
from pathlib import Path
from unittest.mock import MagicMock, patch

from tools.bite_research.collect import (
    Http,
    SafeRedirect,
    Store,
    collect_datasets,
    collect_noaa,
    dataset_record,
    export_jsonl,
    import_jsonl,
    noaa_records,
    number,
    public_url,
    publication_record,
    validate_claim,
    validate_finding,
    validate_observation,
    validate_predicate,
)


def archive(trips=None, catches=None):
    trips = (
        trips
        if trips is not None
        else [
            {
                "ID_CODE": "00010000000000000001",
                "HRSF": "2",
                "YEAR": "2024",
                "WAVE": "1",
                "MONTH": "01",
                "ST": "12",
                "CATCH": "1",
                "PRIM1": "00123",
                "WP_INT": "9",
            }
        ]
    )
    catches = (
        catches
        if catches is not None
        else [
            {
                "ID_CODE": "00010000000000000001",
                "SP_CODE": "00123",
                "TOT_CAT": "4.5",
                "COMMON": "Synthetic fish",
                "WP_CATCH": "12.5",
                "STRAT_ID": "s1",
                "PSU_ID": "p1",
            }
        ]
    )
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w") as result:
        for kind, rows, fields in [
            (
                "trip",
                trips,
                [
                    "ID_CODE",
                    "HRSF",
                    "YEAR",
                    "WAVE",
                    "MONTH",
                    "ST",
                    "CATCH",
                    "PRIM1",
                    "WP_INT",
                    "PRIM1_COMMON",
                    "GEAR",
                    "CELLTYPE",
                    "CNTRBTRS",
                    "SEP_FISH",
                ],
            ),
            (
                "catch",
                catches,
                ["ID_CODE", "SP_CODE", "TOT_CAT", "COMMON", "WP_CATCH", "STRAT_ID", "PSU_ID"],
            ),
        ]:
            stream = io.StringIO()
            writer = csv.DictWriter(stream, fieldnames=fields)
            writer.writeheader()
            writer.writerows(rows)
            result.writestr(kind + "_20241.csv", stream.getvalue())
    return buffer.getvalue()


def source(category="angler_diary"):
    return {
        "id": "test_source",
        "category": category,
        "url": "https://example.org/data",
        "rights": "permission",
    }


def observation(**changes):
    return {
        "observation_id": "trip-1-species-1",
        "trip_id": "trip-1",
        "species_id": "itis:123",
        "region": "EU:DE",
        "water_type": "freshwater",
        "date": "2024-01-01",
        "date_precision": "day",
        "effort_hours": 2,
        "effort_basis": "angler_hours",
        "catch_count": 0,
        "catch_basis": "all_caught",
        "conditions": {"water_temperature_c": 7},
        **changes,
    }


class NormalizationTests(unittest.TestCase):
    def test_rudd_examples_keep_combined_context_and_approximate_season(self):
        path = Path(__file__).parents[1] / "examples" / "rudd-hypotheses.jsonl"
        rows = [validate_claim(json.loads(line))[2] for line in path.read_text().splitlines()]
        self.assertEqual(len(rows), 6)
        morning = rows[0]["when"]["all"][0]
        self.assertEqual(morning["value"], ["05:00", "10:00"])
        self.assertEqual(morning["clock"], "waterbody_local")
        self.assertEqual(rows[0]["when"]["all"][3]["value"]["end"], {"month": 6, "part": "middle"})
        self.assertEqual(rows[4]["effects"][0], {"target": "depth_m", "direction": "increase"})
        for row in rows:
            self.assertFalse(row["eligible_for_index"])
            self.assertIsNone(row["index_delta"])
            self.assertIsNone(row["effect_strength"])

    def test_claims_reject_score_injection_and_promotion_of_examples(self):
        path = Path(__file__).parents[1] / "examples" / "rudd-hypotheses.jsonl"
        row = json.loads(path.read_text().splitlines()[0])
        for changes in (
            {"index_delta": 15},
            {"evidence_status": "study_result"},
            {"author": "PRIVATE"},
        ):
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                validate_claim({**row, **changes})

    def test_predicates_reject_ambiguous_time_numeric_ranges_and_executable_content(self):
        for node in (
            {"field": "local_time", "operator": "between", "value": ["05:00", "10:00"]},
            {"field": "depth_m", "operator": "between", "value": [2, 1]},
            {"field": "depth_m", "operator": "eval", "value": "1+2"},
            {"all": []},
        ):
            with self.subTest(node=node), self.assertRaises(ValueError):
                validate_predicate(node)

    def test_dataset_discovery_is_not_an_observation_download(self):
        kind, _, row = dataset_record(
            {
                "doi": "10.123/test",
                "titles": [{"title": "Dataset"}],
                "creators": [{"name": "PRIVATE"}],
                "descriptions": [{"description": "FULL TEXT"}],
            }
        )
        self.assertEqual(kind, "dataset")
        self.assertFalse(row["observations_downloaded"])
        self.assertNotIn("PRIVATE", json.dumps(row))
        self.assertNotIn("FULL TEXT", json.dumps(row))

    def test_noaa_preserves_codes_design_adjusted_catch_and_partial_date(self):
        _, _, row = list(noaa_records(archive(), 2024))[0]
        self.assertEqual(row["species_id"], "noaa_sp_code:00123")
        self.assertEqual(row["effort_hours"], 2)
        self.assertEqual(row["catch_count"], 4.5)
        self.assertEqual(row["date"], "2024-01")
        self.assertEqual(row["date_precision"], "month")
        self.assertEqual(row["survey_design"]["wp_catch"], "12.5")
        self.assertEqual(row["conditions"], {})
        self.assertNotIn("cpue", row)
        self.assertNotIn("ID_CODE", json.dumps(row))
        self.assertNotIn("00010000000000000001", json.dumps(row))

    def test_missing_catch_row_does_not_prove_zero_total_from_available_catch_flag(self):
        # CATCH describes available fish, not all released/discarded catch.
        for reported, expected in [("1", None), ("2", None), ("3", None)]:
            data = archive(
                trips=[
                    {
                        "ID_CODE": "1",
                        "HRSF": "1",
                        "YEAR": "2024",
                        "WAVE": "1",
                        "MONTH": "01",
                        "ST": "12",
                        "CATCH": reported,
                    }
                ],
                catches=[],
            )
            row = list(noaa_records(data, 2024))[0][2]
            self.assertEqual(row["catch_count"], expected)
            self.assertIsNone(row["species_id"])
            self.assertIn("catch_record_missing", row["quality_flags"])

    def test_noaa_decodes_interview_date_without_exporting_interviewer_or_trip_start(self):
        trip = {
            "ID_CODE": "11234" + "20240131" + "001",
            "HRSF": "1",
            "YEAR": "2024",
            "WAVE": "1",
            "MONTH": "01",
            "ST": "12",
            "PRIM1": "00123",
            "PRIM1_COMMON": "TARGET FISH",
            "GEAR": "1",
            "CELLTYPE": "1",
        }
        # Published identifier is 1 + 4 + 8 + 3 = 16 characters.
        row = list(noaa_records(archive(trips=[trip], catches=[]), 2024))[0][2]
        self.assertEqual(row["interview_date"], "2024-01-31")
        self.assertEqual(row["date"], "2024-01")
        self.assertEqual(row["target_species_labels"], ["TARGET FISH"])
        self.assertEqual(row["gear_code"], "1")
        self.assertEqual(row["trip_completion_cell_code"], "1")
        self.assertNotIn(trip["ID_CODE"], json.dumps(row))
        trip["MONTH"] = "02"
        row = list(noaa_records(archive(trips=[trip], catches=[]), 2024))[0][2]
        self.assertIsNone(row["interview_date"])
        self.assertIn("interview_date_partition_mismatch", row["quality_flags"])

    def test_synthetic_effort_only_records_are_not_observations(self):
        data = archive(
            trips=[
                {
                    "ID_CODE": "1",
                    "HRSF": "",
                    "YEAR": "2024",
                    "WAVE": "1",
                    "MONTH": "99",
                    "ST": "12",
                }
            ],
            catches=[],
        )
        self.assertEqual(list(noaa_records(data, 2024)), [])

    def test_noaa_shared_catch_keeps_outcome_and_allocation_warning(self):
        trip = {
            "ID_CODE": "00010000000000000001",
            "HRSF": "2",
            "YEAR": "2024",
            "WAVE": "1",
            "MONTH": "01",
            "ST": "12",
            "CATCH": "3",
            "CNTRBTRS": "88",
            "SEP_FISH": "2",
        }
        row = list(noaa_records(archive(trips=[trip]), 2024))[0][2]
        self.assertEqual(row["catch_count"], 4.5)
        self.assertEqual(row["catch_allocation"]["contributors_source_code"], "88")
        self.assertIn("available_catch_on_another_interview_form", row["quality_flags"])
        self.assertIn("group_catch_not_separable", row["quality_flags"])

    def test_noaa_missing_link_and_schema_drift_fail(self):
        with self.assertRaisesRegex(ValueError, "matching trip"):
            list(noaa_records(archive(trips=[]), 2024))
        with self.assertRaisesRegex(ValueError, "No matching"):
            list(noaa_records(archive(), 2023))

    def test_invalid_numbers_are_never_imputed(self):
        self.assertIsNone(number("."))
        self.assertEqual(number("0"), 0)
        for value in (float("nan"), float("inf"), True, -1):
            with self.subTest(value=value), self.assertRaises(ValueError):
                number(value, minimum=0)

    def test_no_raw_text_personal_fields_or_coordinates_are_accepted(self):
        for field in ("raw_text", "author", "latitude", "longitude", "user_id", "email"):
            with self.subTest(field=field), self.assertRaises(ValueError):
                validate_observation(observation(**{field: "not-persisted"}))

    def test_missing_measurements_stay_missing_and_zero_catch_stays_zero(self):
        record = validate_observation(observation(effort_hours=None, catch_count=None))[2]
        self.assertIsNone(record["effort_hours"])
        self.assertIsNone(record["catch_count"])
        self.assertIn("catch_missing", record["quality_flags"])
        zero = validate_observation(observation())[2]
        self.assertEqual(zero["catch_count"], 0)
        self.assertNotIn("catch_missing", zero["quality_flags"])

    def test_dates_conditions_and_dimension_codes_are_validated(self):
        for changes in (
            {"date": "2024-02-30"},
            {"species_id": {"name": "fish"}},
            {"conditions": {"moon_illumination": 2}},
            {"date_precision": "hour"},
        ):
            with self.subTest(changes=changes), self.assertRaises((ValueError, TypeError)):
                validate_observation(observation(**changes))
        row = validate_observation(observation(date=None, date_precision="unknown"))[2]
        self.assertIn("date_missing", row["quality_flags"])

    def test_publication_metadata_excludes_abstracts_and_people(self):
        _, key, row = publication_record(
            {
                "DOI": "10.123/TEST",
                "title": ["Test title"],
                "author": [{"family": "PRIVATE"}],
                "abstract": "FULL TEXT",
            }
        )
        self.assertEqual(key, "10.123/test")
        self.assertFalse(row["findings_extracted"])
        self.assertNotIn("PRIVATE", json.dumps(row))
        self.assertNotIn("FULL TEXT", json.dumps(row))

    def test_biological_proxy_is_separate_from_catch_and_has_no_index_weight(self):
        row = validate_finding(
            {
                "finding_id": "f1",
                "species_id": "itis:123",
                "region": "EU:DE",
                "factor": "water_temperature_c",
                "direction": "positive",
                "outcome": "feeding_activity",
                "effect_measure": "direction_only",
                "source_locator": "https://doi.org/10.123/test",
            }
        )[2]
        self.assertEqual(row["outcome"], "feeding_activity")
        self.assertIsNone(row["effect_estimate"])
        self.assertNotIn("index_delta", row)


class StorageTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.path = Path(self.directory.name)
        self.store = Store(self.path / "data.sqlite")

    def tearDown(self):
        self.store.close()
        self.directory.cleanup()

    def test_repeat_import_is_idempotent_and_revision_replaces_removed_rows(self):
        records = [("observation", "1", {"species_id": "x"}), ("observation", "2", {})]
        self.store.replace_asset(source(), "https://example.org/file", b"v1", records)
        self.store.replace_asset(source(), "https://example.org/file", b"v1", records)
        self.assertEqual(self.store.db.execute("SELECT COUNT(*) FROM records").fetchone()[0], 2)
        self.store.replace_asset(source(), "https://example.org/file", b"v2", records[:1])
        self.assertEqual(self.store.db.execute("SELECT COUNT(*) FROM records").fetchone()[0], 1)

    def test_invalid_batch_rolls_back_deletion_and_metadata(self):
        self.store.replace_asset(
            source(), "https://example.org/file", b"v1", [("observation", "1", {})]
        )
        with self.assertRaises(sqlite3.IntegrityError):
            self.store.replace_asset(
                source(),
                "https://example.org/file",
                b"v2",
                [
                    ("observation", "1", {}),
                    ("observation", "1", {}),
                ],
            )
        self.assertEqual(self.store.db.execute("SELECT COUNT(*) FROM records").fetchone()[0], 1)
        self.assertEqual(
            self.store.db.execute("SELECT sha256 FROM assets").fetchone()[0],
            hashlib.sha256(b"v1").hexdigest(),
        )

    def test_user_research_requires_consent_and_documented_rights(self):
        for manifest in (source("fishtactix"), {**source(), "rights": ""}):
            with self.assertRaises(ValueError):
                self.store.replace_asset(manifest, "local:test", b"", [])
        manifest = {**source("fishtactix"), "rights": "consented", "research_consent": True}
        self.assertEqual(self.store.replace_asset(manifest, "local:test", b"", []), 0)

    def test_jsonl_import_and_export_retain_provenance_and_review_status(self):
        (self.path / "source.json").write_text(json.dumps(source()))
        (self.path / "input.jsonl").write_text(json.dumps(observation()) + "\n")
        count = import_jsonl(
            self.store, self.path / "source.json", self.path / "input.jsonl", "observation"
        )
        self.assertEqual(count, 1)
        export_jsonl(self.store, self.path / "export.jsonl", "observation")
        record = json.loads((self.path / "export.jsonl").read_text())
        self.assertEqual(record["review_status"], "requires_review")
        self.assertEqual(record["provenance"]["source"]["category"], "angler_diary")
        self.assertEqual(len(record["provenance"]["sha256"]), 64)
        self.assertNotIn(str(self.path), json.dumps(record))
        with self.assertRaises(ValueError):
            export_jsonl(self.store, self.store.path, "observation")

    def test_official_directory_selects_the_requested_year(self):
        class FakeHttp:
            def get(self, url, max_bytes=None):
                if url.endswith("CSV/"):
                    return b'<a href="ps_2024_csv.zip">data</a>'
                return archive()

        self.assertEqual(collect_noaa(self.store, FakeHttp(), 2024), 1)
        self.assertEqual(collect_noaa(self.store, FakeHttp(), 2024), 1)
        self.assertEqual(self.store.summary()["dimensions"]["known_distinct_trips"], 1)

    def test_dataset_search_is_paginated_bounded_and_deduplicated(self):
        class FakeHttp:
            def __init__(self):
                self.calls = 0

            def get(self, url, max_bytes=None):
                self.calls += 1
                item = {"attributes": {"doi": "10.123/test", "titles": [{"title": "Test"}]}}
                return json.dumps({"data": [item]}).encode()

        http = FakeHttp()
        count = collect_datasets(self.store, http, ["angling"], [], 1, 2)
        self.assertEqual(http.calls, 2)
        self.assertEqual(count, 1)
        self.assertEqual(self.store.db.execute("SELECT COUNT(*) FROM records").fetchone()[0], 1)

    def test_bad_second_jsonl_record_does_not_import_the_first(self):
        (self.path / "source.json").write_text(json.dumps(source()))
        (self.path / "input.jsonl").write_text(
            json.dumps(observation()) + "\n" + '{"author":"PRIVATE"}\n'
        )
        with self.assertRaises(ValueError):
            import_jsonl(
                self.store, self.path / "source.json", self.path / "input.jsonl", "observation"
            )
        self.assertEqual(self.store.db.execute("SELECT COUNT(*) FROM records").fetchone()[0], 0)


class TransportTests(unittest.TestCase):
    def test_urls_reject_credentials_and_unsafe_schemes(self):
        for url in ("file:///tmp/private", "http://example.org", "https://user:secret@example.org"):
            with self.subTest(url=url), self.assertRaises(ValueError):
                public_url(url)

    def test_cross_host_and_credential_redirects_are_rejected(self):
        request = urllib.request.Request("https://example.org/data")
        for url in ("https://other.example/data", "https://user:secret@example.org/data"):
            with self.subTest(url=url), self.assertRaises(ValueError):
                SafeRedirect().redirect_request(request, None, 302, "Found", {}, url)

    @patch("tools.bite_research.collect.time.sleep")
    def test_retryable_errors_are_retried_and_size_is_bounded(self, sleep):
        http = Http()
        response = MagicMock()
        response.__enter__.return_value.read.return_value = b"ok"
        http.opener = MagicMock()
        http.opener.open.side_effect = [
            urllib.error.HTTPError("https://example.org", 429, "limit", {"Retry-After": "2"}, None),
            response,
        ]
        self.assertEqual(http.get("https://example.org"), b"ok")
        self.assertEqual(http.opener.open.call_count, 2)
        http.opener.open.side_effect = None
        http.opener.open.return_value = response
        with self.assertRaisesRegex(ValueError, "size limit"):
            http.get("https://example.org", max_bytes=1)


if __name__ == "__main__":
    unittest.main()
