import copy
import json
import shutil
import tempfile
import unittest
from pathlib import Path

from tools.bite_research.ayu_diary_canonical import PROTOCOL, REVIEW, convert, load_batch

ROOT = Path(__file__).resolve().parents[3]


def factory(source, key, kind, region, waterbody, **values):
    return dict(
        source_id=source, unit_key=key, kind=kind, region=region, waterbody_key=waterbody, **values
    )


def sample(**updates):
    row = dict(
        unit_key="hash",
        local_date="2024-05-12",
        source_ordinal=1,
        actor_scope="personal",
        actor_scope_basis="single-author annual ledger",
        source_reported_quantity=0,
        source_printed_zero=True,
        reported_clock_windows=[dict(start="09:00", end="12:00", reported_window_seconds=10800)],
        source_waterbody_label="根尾川",
        source_common_target_label="アユ",
        context={"author_cluster_sha256": "owner", "site_day_cluster_sha256": "day"},
    )
    row.update(updates)
    return row


def prepare(row):
    return convert(row, factory, source_asset_sha256="raw", bio_review_sha256="primary")


class TypedProtocolTests(unittest.TestCase):
    def test_zero_source_quantity_not_natural_zero(self):
        source = sample()
        before = copy.deepcopy(source)
        row = prepare(source)
        self.assertEqual(source, before)
        self.assertEqual(row["kind"], "angling_session")
        self.assertTrue(row["rate_ready"])
        self.assertEqual(row["effort"], 10800)
        self.assertEqual(row["effort_unit"], "source_reported_elapsed_seconds")
        self.assertEqual(row["context"]["rate_ready_protocol"], PROTOCOL)
        self.assertEqual(row["outcomes"]["reported_catches"]["reported_total_count"], 0)
        self.assertIsNone(row["outcomes"]["reported_catches"]["landed_natural_count"])
        self.assertFalse(row["context"]["whole_natural_zero_confirmed"])

    def test_river_biology_does_not_invent_geography_or_bait_ingestion(self):
        row = prepare(sample())
        self.assertEqual(row["target_group_override"], "herbivores")
        self.assertEqual(row["region"], "Unresolved")
        self.assertIsNone(row["country"])
        self.assertIsNone(row["context"]["coordinates"])
        self.assertIsNone(row["context"]["timezone"])
        self.assertTrue(row["context"]["source_archive_country_is_not_fishing_country"])
        self.assertIsNone(prepare(sample(source_waterbody_label="湖"))["target_group_override"])
        self.assertIsNone(prepare(sample(source_waterbody_label=None))["target_group_override"])

    def test_competition_segments_unknown_do_not_become_personal_rate(self):
        for kwargs in (
            {"competition_context": True},
            {"segments": [sample()]},
            {"source_reported_quantity": None},
            {"reported_clock_windows": [{}, {}]},
        ):
            row = prepare(sample(**kwargs))
            self.assertEqual(row["kind"], "angling_report")
            self.assertFalse(row["rate_ready"])
            self.assertIsNone(row["effort"])
        self.assertIsNone(
            prepare(sample(source_reported_quantity=None))["outcomes"]["reported_catches"][
                "reported_total_count"
            ]
        )

    def test_nonfishing_nozero_and_november_not_excluded(self):
        row = prepare(sample(source_ordinal=0, local_date="2011-05-08"))
        self.assertEqual(row["kind"], "non_fishing_diary_entry")
        self.assertEqual(row["outcomes"], {})
        self.assertEqual(row["target_taxa"], [])
        november = prepare(sample(local_date="2011-11-05"))
        self.assertTrue(november["rate_ready"])
        self.assertEqual(november["target_group_override"], "herbivores")
        self.assertIn("outside_main_archive_season_spawning_stage_unknown", november["flags"])

    def test_calendar_only_blocks_weather_and_single_duration_is_valid(self):
        row = prepare(
            sample(
                calendar_conflict=True,
                reported_clock_windows=[],
                source_declared_duration_seconds=3600,
            )
        )
        self.assertTrue(row["rate_ready"])
        self.assertFalse(row["context"]["weather_date_eligible"])
        self.assertEqual(row["effort"], 3600)


@unittest.skipUnless(
    (ROOT / "research-data/ayu-personal-annual-rollout-20261130/ledger.json").exists(),
    "Ignored pinned research cache absent",
)
class PinnedCacheTests(unittest.TestCase):
    def test_custom_data_root_all_pins_and_late_bad_asset_before_factory(self):
        review = json.loads(REVIEW.read_text())
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "custom_data"
            for a in review["source_assets"] + review["biology_assets"]:
                dst = target / a["path"]
                dst.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(ROOT / "research-data" / a["path"], dst)
            rows, audit, inventory = load_batch(ROOT, factory, data_root=target)
            self.assertEqual(len(rows), 990)
            self.assertEqual(
                audit["typed_kinds"],
                {"angling_session": 856, "angling_report": 129, "non_fishing_diary_entry": 5},
            )
            self.assertEqual(audit["rate_ready_river_typical_herb_context"], 856)
            self.assertEqual(len({a["sha256"] for a in inventory}), 31)
            self.assertTrue(all(r["country"] is None for r in rows))
            last = target / review["source_assets"][-1]["path"]
            original = last.read_bytes()
            last.write_bytes(original + b"changed")
            calls = []
            with self.assertRaises(ValueError):
                load_batch(ROOT, lambda *args, **kwargs: calls.append(args), data_root=target)
            self.assertEqual(calls, [])
            last.unlink()
            with self.assertRaises(FileNotFoundError):
                load_batch(ROOT, lambda *args, **kwargs: calls.append(args), data_root=target)
            self.assertEqual(calls, [])
