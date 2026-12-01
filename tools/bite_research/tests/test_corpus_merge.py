"""Regression checks for source identities, partial data and research enrichment."""

import json
import sqlite3
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from tools.bite_research import corpus_merge as corpus
from tools.bite_research.discovery.schema import Observation


class CorpusMergeTests(unittest.TestCase):
    def test_existing_source_start_and_end_clocks_are_preserved(self):
        observation = Observation(
            source_id="test",
            source_key="row:1",
            evidence_kind="angling_session",
            scientific_name="Esox lucius",
            country="FI",
            waterbody_key="lake",
            method="rod_and_line",
            local_date="2020-01-01",
            local_start_minute=600,
            local_end_minute=720,
            catch_count=1,
            effort=7200.0,
            effort_unit="seconds",
            effort_basis="row_measured",
        )
        source = {"test": {"rows": [observation], "input_sha256": "source_sha"}}
        with patch.object(corpus.datasets, "load_catalogue", return_value=(source, [])):
            records, _, _ = corpus.existing_units(Path("/unused"))
        self.assertEqual(records[0]["context"]["clock_start_minute"], 600)
        self.assertEqual(records[0]["context"]["clock_end_minute"], 720)

    def test_missing_waterbody_keeps_record_without_inventing_shared_location(self):
        first = corpus.unit("diary", "one", "non_fishing_diary_entry", "Unresolved", None)
        second = corpus.unit("diary", "two", "angling_report", "Unresolved", None)
        self.assertEqual(first["waterbody_key"], "unresolved:diary:one")
        self.assertNotEqual(first["waterbody_key"], second["waterbody_key"])
        with tempfile.TemporaryDirectory() as directory:
            corpus.write_store(Path(directory) / "corpus.sqlite", [first, second], [])

    def test_same_source_identity_deduplicates_but_conflict_fails(self):
        row = corpus.unit("one", "trip", "angling_session", "Eurasia", "lake")
        self.assertEqual(len(corpus.deduplicate([row, row.copy()])), 1)
        with self.assertRaises(ValueError):
            corpus.deduplicate([row, dict(row, effort=12)])

    def test_identical_joint_report_fish_remain_distinct(self):
        rows = [
            corpus.unit(
                "one",
                f"row:{i}",
                "reported_fish",
                "Eurasia",
                "lake",
                outcomes={"Esox lucius": {"count": 1, "mass_kg": 1}},
            )
            for i in (2, 3)
        ]
        self.assertEqual(len(corpus.deduplicate(rows)), 2)

    def test_missing_weight_retains_a_reported_fish(self):
        raw = {
            "SpeciesName": "northern pike",
            "Lake_ID": "1",
            "Weight": "NA",
            "Year": "2020",
            "Fate": "Released",
            "Report": "Individual",
        }
        with patch.object(corpus, "csv_file", return_value=[raw]):
            row = list(corpus.ifiske_units(Path("/unused")))[0]
        self.assertEqual(row["outcomes"]["Esox lucius"]["count"], 1)
        self.assertIsNone(row["outcomes"]["Esox lucius"]["mass_kg"])

    def test_missing_angler_count_retains_unreviewed_mosley_record(self):
        sample = {
            "sampleID": "outside",
            "lakeID": "JO",
            "dateSample": "2022-06-01",
            "nAnglers": "NA",
            "effort": "1",
            "effortUnits": "angler_hours",
        }
        prepared = {"records": [{"session_id": "outside", "review_flags": [], "catch_counts": {}}]}
        with (
            patch.object(corpus, "csv_file", side_effect=[[sample], []]),
            patch.object(corpus.group_corpus, "mosley_audit", return_value=prepared),
        ):
            records = corpus.reviewed_mosley_units(Path("/unused"))
        self.assertEqual(len(records), 1)
        self.assertIsNone(records[0]["context"]["anglers"])
        self.assertFalse(records[0]["rate_ready"])

    def test_mosley_effort_uses_published_number_of_anglers(self):
        sample = {
            "sampleID": "a",
            "lakeID": "PE",
            "dateSample": "2022-06-01",
            "nAnglers": "2",
            "effort": "2",
            "effortUnits": "angler_hours",
            "dateTimeSet": "2022-06-01 10:00:00",
            "dateTimeSample": "2022-06-01 12:00:00",
        }
        prepared = {"records": [{"session_id": "a", "review_flags": [], "catch_counts": {}}]}
        with (
            patch.object(corpus, "csv_file", side_effect=[[sample], []]),
            patch.object(corpus.group_corpus, "mosley_audit", return_value=prepared),
        ):
            record = corpus.reviewed_mosley_units(Path("/unused"))[0]
        self.assertEqual(record["effort"], 14400)
        self.assertEqual(record["outcomes"]["Micropterus nigricans"]["count"], 0)
        self.assertIn("design_discrepancy_unresolved", record["flags"])

    def test_verified_positive_party_events_count_once_without_turning_scores_into_hours(self):
        from tools.bite_research.uk_carp_weight_event_qualification import PROTOCOL

        record = corpus.unit(
            "uk_carp_promotions_pilot",
            "entry",
            "competition_team",
            "Eurasia",
            "venue",
            target_group_override="mixed_feeders",
            effort=1,
            effort_unit="source_reported_pair_event",
            rate_ready=True,
            outcomes={"eligible_competition_weight": {"mass_kg": 4.5, "count": None}},
            context={
                "qualification_protocol": PROTOCOL,
                "verified_party_event_session": True,
                "party_session_cluster_hash": "one-event-one-party",
                "weight_event_qualification": {
                    "broad_sourceconditional_weight_event_mask": True,
                    "source_positive_weight": True,
                    "source_completed_event_supported": True,
                    "numerator_denominator_aligned_E1": True,
                    "reviewed_common_carp_scope_bound": True,
                },
            },
        )
        duplicate = dict(record, unit_key="same-party-repeated-source-entry")
        invalid = dict(record, unit_key="unqualified", context={})
        zero = dict(record, unit_key="unknown-attendance-zero", rate_ready=False)
        rows = [record, duplicate, invalid, zero]
        result = corpus.summarise(rows, {"profiles": []}, ["mixed_feeders"])["groups"][
            "mixed_feeders"
        ]
        self.assertEqual(result["worldwide_quota_session_units"], 1)
        self.assertEqual(
            result["worldwide_quota_session_units_by_effort_unit"],
            {"source_reported_pair_event": 1},
        )
        self.assertFalse(corpus.qualified_party_event(dict(record, effort=48)))
        self.assertFalse(corpus.qualified_party_event(dict(record, effort_unit="hours")))
        for mass in [0, -1, float("nan"), True]:
            changed = dict(record, outcomes={"eligible_competition_weight": {"mass_kg": mass}})
            self.assertFalse(corpus.qualified_party_event(changed))
        self.assertEqual(record["kind"], "competition_team")
        self.assertEqual(record["effort_unit"], "source_reported_pair_event")
        self.assertIsNone(record["outcomes"]["eligible_competition_weight"]["count"])

    def test_capture_rows_and_daily_units_do_not_fill_session_quota(self):
        profile = {
            "profiles": [
                {
                    "scientific_name": "pike",
                    "group": "piscivores",
                    "status": "reviewed_typical_profile",
                }
            ]
        }
        base = corpus.unit(
            "one", "1", "reported_fish", "Eurasia", "lake", outcomes={"pike": {"count": 1}}
        )
        day = dict(
            base, unit_key="2", kind="angler_site_day", target_taxa=["pike"], rate_ready=True
        )
        us_trip = dict(day, unit_key="3", kind="angling_session", region="North America")
        group = corpus.summarise([base, day, us_trip], profile, ["piscivores"])["groups"][
            "piscivores"
        ]
        self.assertEqual(group["reported_fish_typical_profile"], 1)
        self.assertEqual(group["Eurasia:derived_day_units"], 1)
        self.assertEqual(group["eurasia_remaining"], 3000)

    def test_shared_party_interviews_count_once_for_independent_session_quota(self):
        profiles = {
            "profiles": [
                {
                    "scientific_name": "Stenotomus chrysops",
                    "group": "benthic_invertebrate_feeders",
                    "status": "reviewed_typical_profile",
                }
            ]
        }
        rows = [
            corpus.unit(
                "noaa_mrip2024",
                key,
                "angling_session",
                "North America",
                "US:unresolved",
                target_taxa=["Stenotomus chrysops"],
                rate_ready=True,
                context={"party_cluster_hash": cluster},
            )
            for key, cluster in [("one", "party"), ("two", "party"), ("unknown", None)]
        ]
        group = corpus.summarise(rows, profiles, ["benthic_invertebrate_feeders"])["groups"][
            "benthic_invertebrate_feeders"
        ]
        self.assertEqual(group["North America:rate_ready_units"], 3)
        self.assertEqual(group["North America:quota_session_units"], 1)
        self.assertEqual(group["North America:independence_unresolved_units"], 1)
        self.assertEqual(group["eurasia_remaining"], 3000)
        self.assertEqual(group["worldwide_quota_session_units"], 1)
        self.assertEqual(group["worldwide_rate_ready_units"], 3)
        self.assertEqual(group["worldwide_remaining"], 2999)

    def test_historical_noaa_missing_party_does_not_become_independent_session(self):
        profiles = {
            "profiles": [
                {
                    "scientific_name": "Clupea harengus",
                    "group": "planktivores",
                    "status": "reviewed_typical_profile",
                }
            ]
        }
        for year in (2020, 2021, 2022, 2023, 2024, 2025):
            with self.subTest(year=year):
                record = corpus.unit(
                    f"noaa_mrip{year}",
                    "trip",
                    "angling_session",
                    "North America",
                    "US:unresolved",
                    target_taxa=["Clupea harengus"],
                    rate_ready=True,
                    context={"party_cluster_hash": None},
                )
                group = corpus.summarise([record], profiles, ["planktivores"])["groups"][
                    "planktivores"
                ]
                self.assertEqual(group["worldwide_rate_ready_units"], 1)
                self.assertEqual(group["worldwide_quota_session_units"], 0)
                self.assertEqual(group["North America:independence_unresolved_units"], 1)

    def test_one_ukrainian_post_cannot_be_reimported_under_a_different_review_id(self):
        rows = [
            corpus.unit(
                "fishing_kyiv_archive_pilot",
                key,
                "angling_report",
                "Eurasia",
                "UA:unknown",
                context={"source_post_key": "same-original-post"},
            )
            for key in ["first-review", "second-review"]
        ]
        with self.assertRaises(ValueError):
            corpus.deduplicate(rows)

    def test_reviewed_shared_outings_keep_reports_and_connect_dependencies(self):
        rows = [
            corpus.unit(
                "casting_staff_reports",
                key,
                "angling_report",
                "Eurasia",
                "lake",
                outcomes={"reported": 5},
            )
            for key in ["one", "two", "three", "unrelated"]
        ]
        scopes = [
            {"report_id": "one", "probable_shared_outing_with_prior_report_ids": ["two"]},
            {"report_id": "two", "probable_shared_outing_with_prior_report_ids": ["three"]},
        ]
        self.assertEqual(corpus.apply_probable_shared_outing_clusters(rows, scopes), 1)
        clusters = {r["context"]["probable_shared_outing_cluster_hash"] for r in rows[:3]}
        self.assertEqual(len(clusters), 1)
        self.assertNotIn("probable_shared_outing_cluster_hash", rows[-1]["context"])
        self.assertEqual(len(rows), 4)
        self.assertTrue(all(r["outcomes"] == {"reported": 5} for r in rows))
        with self.assertRaises(ValueError):
            corpus.apply_probable_shared_outing_clusters(
                rows,
                [{"report_id": "absent", "probable_shared_outing_with_prior_report_ids": ["one"]}],
            )

    def test_unknown_time_or_coordinate_cannot_supply_hourly_or_point_depth(self):
        row = corpus.unit(
            "one", "trip", "angling_session", "Eurasia", "anonymous", local_date="2022-06-01"
        )
        self.assertFalse(corpus.enrichment_readiness(row)["daily_weather_context"])
        row["context"]["reference_location"] = {"latitude": 46, "longitude": -89}
        ready = corpus.enrichment_readiness(row)
        self.assertTrue(ready["daily_weather_context"])
        self.assertFalse(ready["hourly_weather"])
        self.assertFalse(ready["depth_at_fishing_point"])

    def test_population_context_does_not_expand_the_bounded_angling_weather_pilot(self):
        row = corpus.unit(
            "nies",
            "survey",
            "population_survey",
            "Eurasia",
            "lake",
            local_date="2005-04-28",
            context={"reference_location": {"latitude": 35.98, "longitude": 140.36}},
        )
        self.assertTrue(corpus.enrichment_readiness(row)["daily_weather_context"])
        with tempfile.TemporaryDirectory() as directory:
            with patch.object(corpus.ExplicitEra5, "daily") as fetch:
                self.assertEqual(corpus.enrich_weather([row], Path(directory)), 0)
                fetch.assert_not_called()

    def test_anchor_preserves_measurements_and_cannot_supply_point_depth(self):
        row = corpus.unit(
            "one",
            "trip",
            "angling_session",
            "Eurasia",
            "lake",
            context={"covariates": {"depth": {"value": 1.5}}},
        )
        anchor = {
            "source_id": "one",
            "waterbody_key": "lake",
            "match_basis": "reviewed",
            "reference_location": {"latitude": 61, "longitude": 25},
            "waterbody_context": {"mean_depth": {"value": 3}},
        }
        self.assertEqual(corpus.apply_anchors([row], [anchor]), 1)
        self.assertEqual(row["context"]["covariates"]["depth"]["value"], 1.5)
        self.assertFalse(corpus.enrichment_readiness(row)["depth_at_fishing_point"])
        with self.assertRaises(ValueError):
            corpus.apply_anchors([row], [anchor])

    def test_complete_canonical_escanaba_trips_allow_partial_rate_models(self):
        raw = {
            "date": "6/1/03",
            "party": "anonymous",
            "start": "10:00",
            "end": "12:00",
            "wae": "0",
            "musky": "1",
            "effort": "4",
            "target": "walleye musky",
        }
        with (
            patch.object(corpus, "csv_file", return_value=[raw]),
            patch.object(corpus.session_corpus, "escanaba_audit"),
        ):
            row = corpus.escanaba_units(Path("/unused"))[0]
        self.assertTrue(row["rate_ready"])
        self.assertEqual(row["effort"], 14400)
        self.assertEqual(row["target_taxa"], ["Sander vitreus", "Esox masquinongy"])
        self.assertIn("licence_unresolved", row["flags"])
        self.assertNotIn("design_discrepancy_unresolved", row["flags"])

    def test_ukrainian_protocol_retains_scored_outcome_without_inventing_effort(self):
        protocol = {
            "tournament": {
                "status": "FINISHED",
                "slug": "sample",
                "regulations": {"scoringFormat": "TOTAL_WEIGHT"},
            },
            "summary": {"fishCount": 1},
            "teams": [
                {
                    "team": {"id": "a", "name": "PERSONAL", "status": "ACTIVE"},
                    "fishCount": 1,
                    "totalWeight": "2.5",
                    "sector": {"code": "2"},
                    "fish": [
                        {
                            "id": "fish-a",
                            "weight": "2.5",
                            "species": {"code": "CARP"},
                            "weighedAt": "2026-11-14T12:00:00Z",
                            "weighedBy": {"name": "PERSONAL"},
                        }
                    ],
                }
            ],
        }
        row = corpus.livefish_units(protocol)[0]
        self.assertEqual(row["outcomes"]["scored_fish"]["recorded_count"], 1)
        self.assertNotIn("count", row["outcomes"]["scored_fish"])
        self.assertIsNone(row["effort"])
        self.assertFalse(row["rate_ready"])
        self.assertNotIn("PERSONAL", json.dumps(row))
        self.assertEqual(row["context"]["weighed_fish"][0]["time_meaning"], "weighing_not_capture")

    def test_incomplete_protocol_cannot_create_false_zeroes(self):
        protocol = {
            "tournament": {"status": "FINISHED"},
            "summary": {"fishCount": 2},
            "teams": [{"team": {"id": "a"}, "fishCount": 2, "fish": []}],
        }
        with self.assertRaises(ValueError):
            corpus.livefish_units(protocol)

    def test_russian_experiment_keeps_net_controls_and_depth_ranges_separate(self):
        table = {
            "columns": [
                "date",
                "bay",
                "hours",
                "depth_min_m",
                "depth_max_m",
                "net_length_m",
                "net_count",
                "one_hook_count",
                "three_hook_count",
                "six_to_ten_hook_count",
            ],
            "rows": [["1997-09-15", "Kievka", 6, 1.6, 2.0, 40, 18, 7, 6, 7]],
            "locator": "Table 1",
        }
        rows = corpus.primorye_units(table)
        self.assertEqual(len(rows), 4)
        self.assertEqual(sum(r["kind"] == "population_survey" for r in rows), 1)
        self.assertEqual(rows[0]["effort"], 6 * 3600 * 40)
        self.assertEqual(rows[1]["effort"], 6 * 3600)
        self.assertEqual(rows[3]["context"]["hook_count_range"], [6, 10])
        self.assertEqual(len({r["context"]["event_key"] for r in rows}), 1)
        self.assertTrue(all(r["context"]["source_depth_range_m"] == [1.6, 2.0] for r in rows))
        self.assertTrue(all(not r["rate_ready"] for r in rows))

    def test_weather_model_is_explicit_era5(self):
        from datetime import date

        url = corpus.ExplicitEra5(Path("/unused"))._request_url(
            46, -89, date(2022, 6, 1), date(2022, 6, 2)
        )
        self.assertIn("models=era5", url)

    def test_store_rebuild_is_idempotent_and_keeps_source_inventory(self):
        rows = [corpus.unit("one", "trip", "angling_session", "Eurasia", "lake")]
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "corpus.sqlite"
            corpus.write_store(path, rows, [{"sha256": "abc"}])
            corpus.write_store(path, rows, [{"sha256": "abc"}])
            with sqlite3.connect(path) as db:
                self.assertEqual(db.execute("SELECT count(*) FROM units").fetchone()[0], 1)
                self.assertEqual(
                    json.loads(db.execute("SELECT payload FROM metadata").fetchone()[0]),
                    [{"sha256": "abc"}],
                )
