"""Protect session units, missing observations and overlap handling in corpus audits."""

import hashlib
import tempfile
import unittest
from datetime import datetime
from pathlib import Path
from unittest.mock import patch

from tools.bite_research.session_corpus import (
    escanaba_audit,
    fetch_asset,
    monk_audit,
    symons_audit,
    union_seconds,
    verify,
)


def effort(rod="Left", start="10:00", end="12:00", end_date="01.08.2015"):
    return {
        "Fisher": "anonymous-1",
        "Site": "2",
        "Begin.Date": "01.08.2015",
        "Begin.Time": start,
        "End.Date": end_date,
        "End.Time": end,
        "Rod": rod,
    }


def capture(species="carp", when="2015-08-01 11:00:00", fate="landed"):
    return {
        "Fisher": "anonymous-1",
        "Site": "2",
        "Capture Time": when,
        "Species Captured": species,
        "Landed or Lost": fate,
    }


def trip(party="1", target="walleye", wae="0", musky="0"):
    return {
        "date": "8/1/03",
        "party": party,
        "start": "10:00",
        "end": "12:00",
        "effort": "4",
        "target": target,
        "wae": wae,
        "musky": musky,
    }


class MonkCorpusTest(unittest.TestCase):
    def test_two_rods_do_not_double_person_time_or_catches(self):
        result = monk_audit([effort(), effort("Right")], [capture()])
        (row,) = result["records"]
        self.assertEqual(row["rod_effort_seconds"], 14400)
        self.assertEqual(row["person_presence_seconds"], 7200)
        self.assertEqual(row["landed"]["Cyprinus carpio"], 1)
        self.assertEqual(row["landed"]["Tinca tinca"], 0)
        self.assertEqual(result["candidate_daily_sessions"], 1)
        self.assertEqual(result["candidate_species_outcome_rows"], 8)

    def test_midnight_partition_conserves_effort_and_assigns_catch_date(self):
        result = monk_audit(
            [effort(start="23:00", end="01:00", end_date="02.08.2015")],
            [capture(when="2015-08-02 00:30:00")],
        )
        self.assertEqual(len(result["records"]), 2)
        self.assertEqual(sum(r["rod_effort_seconds"] for r in result["records"]), 7200)
        self.assertEqual(result["records"][0]["landed"]["Cyprinus carpio"], 0)
        self.assertEqual(result["records"][1]["landed"]["Cyprinus carpio"], 1)

    def test_unknown_time_or_taxon_never_becomes_a_false_zero(self):
        for row in [capture(when="NA"), capture(species="small fish")]:
            with self.subTest(row=row):
                self.assertEqual(monk_audit([effort()], [row])["records"], [])

    def test_outside_effort_catch_quarantines_the_day(self):
        result = monk_audit([effort()], [capture(when="2015-08-01 14:00:00")])
        self.assertEqual(result["records"], [])
        self.assertEqual(result["join_status"]["outside_effort"], 1)

    def test_lost_fish_are_not_counted_as_landed(self):
        (row,) = monk_audit([effort()], [capture(fate="Lost")])["records"]
        self.assertEqual(row["landed"]["Cyprinus carpio"], 0)
        self.assertEqual(row["lost"]["Cyprinus carpio"], 1)

    def test_duplicate_or_overlapping_same_rod_quarantines_affected_day(self):
        for second in [effort(), effort(start="11:00", end="13:00")]:
            with self.subTest(second=second):
                result = monk_audit([effort(), second], [])
                self.assertEqual(result["records"], [])
                self.assertGreater(result["overlapping_rod_pairs"], 0)

    def test_union_does_not_sum_overlapping_intervals(self):
        a, b, c = (datetime(2020, 1, 1, h) for h in [10, 11, 12])
        self.assertEqual(union_seconds([(a, c), (b, c)]), 7200)


class EscanabaCorpusTest(unittest.TestCase):
    def test_overlapping_files_never_add_boat_trips(self):
        rows = [trip(), trip("2", "musky", musky="1")]
        result = escanaba_audit(rows, {"walleye": [rows[0]]})
        self.assertEqual(result["unique_boat_trips"], 2)
        self.assertEqual(result["species"]["Sander vitreus"]["exclusively_targeted_zeros"], 1)
        self.assertEqual(result["overlapping_views"]["walleye"]["keys_in_canonical"], 1)

    def test_duplicate_trip_and_invalid_effort_are_refused(self):
        with self.assertRaisesRegex(ValueError, "Duplicate"):
            escanaba_audit([trip(), trip()], {})
        row = trip()
        row["effort"] = "0"
        with self.assertRaisesRegex(ValueError, "Nonpositive"):
            escanaba_audit([row], {})

    def test_changed_cached_bytes_are_refused(self):
        with self.assertRaisesRegex(ValueError, "changed"):
            verify(b"changed", {"bytes": 1, "sha256": "0" * 64, "path": "fixture.csv"})


class CorpusProvenanceTest(unittest.TestCase):
    def test_verified_cache_uses_no_network_and_corruption_is_not_replaced(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "fixture.csv"
            path.write_bytes(b"data")
            asset = {"path": path.name, "bytes": 4, "sha256": hashlib.sha256(b"data").hexdigest()}
            with patch("tools.bite_research.session_corpus._get") as get:
                self.assertFalse(fetch_asset(Path(tmp), asset))
                path.write_bytes(b"oops")
                with self.assertRaises(ValueError):
                    fetch_asset(Path(tmp), asset)
                get.assert_not_called()

    def test_repeated_fish_cpue_is_not_counted_as_separate_lake_sessions(self):
        result = symons_audit(
            [
                {"LakeID": "1", "Species": "Brooktrout", "CPUEfperh": "2"},
                {"LakeID": "1", "Species": "Brooktrout", "CPUEfperh": "2"},
                {"LakeID": "2", "Species": "Rainbow", "CPUEfperh": "3"},
            ]
        )
        self.assertEqual(result["sampled_fish_rows"], 3)
        self.assertEqual(result["lake_ids"], 2)
        self.assertEqual(result["unique_lake_cpue_values"]["1"], [2.0])
