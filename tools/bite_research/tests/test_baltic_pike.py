"""Independent surveys retain source effort, strata and missing denominators."""

import tempfile
import unittest
from pathlib import Path

from tools.bite_research.baltic_pike import (
    load_pinned,
    normalize_angling,
    normalize_net,
    paired_comparisons,
    summarize,
)


def angling():
    return {
        "Area_Name": "Grabow",
        "Site": "MPA",
        "Date": 18599,
        "Captured_Pike_No": 0,
        "All_Bites": 0,
        "Attacks": 0,
        "Follower": 0,
        "MPA_Comparison": "Random_Angling",
        "n_anglers": 2,
        "Sum_Effort_h": 3,
        "Boat_Captain": "private source name",
    }


def net():
    return {
        "Area_Name": "Grabow",
        "Site": "OA",
        "Date": 19088,
        "Gear": "S",
        "Net_Type": "Pike_Gillnets",
        "Net_ID": "net-1",
        "Session_Hours": 15,
        "Net_Length": 100,
        "Captured_Pike_No": 0,
    }


class BalticPikeTests(unittest.TestCase):
    def test_zero_denominators_are_unknown_ratios_not_zero(self):
        record = normalize_angling(angling())
        self.assertEqual(record["captures"], 0)
        self.assertIsNone(record["attack_fraction"])
        self.assertIsNone(record["landing_fraction"])
        self.assertEqual(record["source_effort_seconds"], 10800)
        self.assertNotIn("private source name", record.values())
        self.assertEqual(record["local_date"], "2020-12-03")
        self.assertIsNone(record["timezone"])

    def test_attacks_keep_caught_and_unsuccessful_fish_distinct(self):
        row = {**angling(), "Captured_Pike_No": 1, "All_Bites": 2, "Attacks": 3, "Follower": 1}
        record = normalize_angling(row)
        self.assertEqual(record["attack_fraction"], 0.75)
        self.assertAlmostEqual(record["landing_fraction"], 1 / 3)
        with self.assertRaises(ValueError):
            normalize_angling({**row, "Attacks": 4})

    def test_net_effort_multiplies_each_nets_length_by_its_own_duration(self):
        first = normalize_net(net())
        second = normalize_net({**net(), "Net_Length": 40, "Session_Hours": 10})
        groups = summarize([first, second], "net")
        self.assertEqual(groups[0]["effort"], (100 * 15 + 40 * 10) * 3600)
        self.assertEqual(groups[0]["zero_capture_rows"], 2)

    def test_nonrandom_sampling_and_net_types_are_not_pooled(self):
        first = normalize_angling(angling())
        second = normalize_angling({**angling(), "MPA_Comparison": "Nonrandom_Angling"})
        self.assertEqual(len(summarize([first, second], "angling")), 2)
        self.assertEqual(
            len(
                summarize(
                    [normalize_net(net()), normalize_net({**net(), "Net_Type": "Bait_Gillnets"})],
                    "net",
                )
            ),
            2,
        )

    def test_invalid_effort_missing_count_and_unknown_scope_are_rejected(self):
        for field, value in [
            ("Sum_Effort_h", 0),
            ("Captured_Pike_No", None),
            ("Attacks", 0.5),
            ("Site", "unknown"),
            ("Date", 1.5),
            ("Sum_Effort_h", float("nan")),
        ]:
            with self.subTest(field=field), self.assertRaises(ValueError):
                normalize_angling({**angling(), field: value})

    def test_pair_ratio_with_zero_open_catch_stays_unknown(self):
        rows = [
            normalize_net(net()),
            normalize_net({**net(), "Site": "MPA", "Captured_Pike_No": 2}),
        ]
        result = paired_comparisons(summarize(rows, "net"))
        self.assertIsNone(result[0]["protected_to_open_rate_ratio"])
        with self.assertRaisesRegex(ValueError, "Incomplete"):
            paired_comparisons(summarize(rows[:1], "net"))

    def test_checksum_is_checked_before_optional_reader_import(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "Data_Length.rds"
            path.write_bytes(b"changed source")
            with self.assertRaisesRegex(ValueError, "Unreviewed source"):
                load_pinned(path)
