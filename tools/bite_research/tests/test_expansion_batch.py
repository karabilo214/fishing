"""Keep incomplete reports, publication dates and censored events scientifically distinct."""

import unittest
from pathlib import Path
from unittest.mock import patch

from tools.bite_research import expansion_batch as batch
from tools.bite_research.corpus_merge import unit


def listing(fields="", body="A narrative", number="123"):
    return f'''<section class="card-shadow articleFS"><a class="author__block__name" href="/users/profile/99/">PERSONAL</a>
    <article class="articleFS__content" data-id="{number}"><a href="/tidings/view/{number}/"><h2>Report</h2></a>
    <span class="contentFS__header__category">Новосибирская область</span><div class="js-readmore">{body}</div></article>
    <div class="tidings-details">{fields}</div><div class="commentsFS__text">COMMENT CONTAMINATION</div></section>'''


def field(key, value):
    return f'<div class="tidings-details__item tidings-details__item--{key}"><div class="tidings-details__title">Label</div><div class="tidings-details__description">{value}</div></div>'


class ReportParserTests(unittest.TestCase):
    def test_main_fields_exclude_comments_and_author_profile(self):
        html = listing(
            field("date", "29.11.2026")
            + field("time", "С 10-00 до 16-00")
            + field("catch", "Сойдет!")
        )
        result, audit = batch.report_units([({"sha256": "abc"}, html)], unit)
        row = result[0]
        self.assertEqual(row["local_date"], "2026-11-29")
        self.assertEqual(row["context"]["reported_clock_window"]["window_seconds"], 21600)
        self.assertIsNone(row["effort"])
        self.assertEqual(row["outcomes"], {})
        self.assertFalse(row["rate_ready"])
        self.assertEqual(audit["distinct_report_ids"], 1)
        self.assertNotIn("PERSONAL", str(row))
        self.assertEqual(len(row["context"]["source_author_cluster"]), 24)
        self.assertNotIn("COMMENT CONTAMINATION", str(row))

    def test_missing_all_structured_fields_retains_report(self):
        rows, audit = batch.report_units([({"sha256": "abc"}, listing())], unit)
        self.assertEqual(len(rows), 1)
        self.assertIsNone(rows[0]["local_date"])
        self.assertEqual(audit["explicit_fishing_dates"], 0)

    def test_publication_date_is_not_fishing_date(self):
        html = '<meta property="article:published_time" content="2026-11-30">' + listing()
        self.assertIsNone(batch.report_units([({"sha256": "abc"}, html)], unit)[0][0]["local_date"])

    def test_overlapping_pages_do_not_duplicate_reports(self):
        html = listing(field("catch", "5 кг"))
        rows, audit = batch.report_units([({"sha256": "a"}, html), ({"sha256": "b"}, html)], unit)
        self.assertEqual(len(rows), 1)
        self.assertEqual(audit["duplicate_listing_entries"], 1)
        self.assertEqual(rows[0]["context"]["source_snapshots"], ["a", "b"])

    def test_conflicting_fields_remain_reviewable_without_fake_merge(self):
        rows, audit = batch.report_units(
            [
                ({"sha256": "a"}, listing(field("catch", "5 кг"))),
                ({"sha256": "b"}, listing(field("catch", "7 кг"))),
            ],
            unit,
        )
        self.assertEqual(len(rows), 1)
        self.assertEqual(audit["conflicting_listing_fields"], 1)
        self.assertEqual(rows[0]["context"]["alternate_fields"], [{"catch": "7 кг"}])
        self.assertIn("conflicting_snapshot_fields", rows[0]["flags"])

    def test_vague_or_overnight_clock_does_not_invent_exposure(self):
        self.assertIsNone(batch.clock_window("Световой день"))
        self.assertIsNone(batch.clock_window("с 22:00 до 04:00"))
        self.assertIsNone(batch.clock_window("с 10:90 до 12:00"))
        self.assertEqual(batch.clock_window("10:00-12:30")["window_seconds"], 9000)
        self.assertIsNone(batch.fishing_date("29.11.2026–30.11.2026"))


class OccurrenceTests(unittest.TestCase):
    def test_missing_coordinates_or_temperature_do_not_drop_presence(self):
        raw = {
            "Year": "2014",
            "Month": "9",
            "Day": "11",
            "Species name (FishBase)": "Esox lucius",
            "Common name": "pike",
            "Location": "Lake",
            "Latitude": "NA",
            "Longitude": "NA",
            "Weight (lbs)": "NA",
            "Length (in)": "NA",
            "Surface Temp": "high 60s to low 70s",
            "Source": "CT Fishing Report",
        }
        row = batch.occurrence_units([raw], unit)[0]
        self.assertTrue(row["outcomes"]["Esox lucius"]["presence"])
        self.assertNotIn("count", row["outcomes"]["Esox lucius"])
        self.assertIsNone(row["local_date"])
        self.assertEqual(row["context"]["source_date"], "2014-09-11")
        self.assertIsNone(row["context"]["source_coordinates"]["latitude"])
        self.assertEqual(row["context"]["raw_measures"]["Surface Temp"], "high 60s to low 70s")

    def test_non_fish_occurrence_is_not_counted_as_fish(self):
        raw = {
            "Year": "2014",
            "Month": "9",
            "Day": "11",
            "Species name (FishBase)": "Callinectes sapidus",
            "Common name": "blue crab",
            "Location": "Sound",
            "Latitude": "41",
            "Longitude": "-72",
            "Weight (lbs)": "NA",
            "Length (in)": "NA",
            "Surface Temp": "NA",
            "Source": "CT Fishing Report",
        }
        self.assertEqual(batch.occurrence_units([raw], unit)[0]["kind"], "non_fish_presence")

    def test_optional_reader_missing_is_explicit(self):
        with patch.dict("sys.modules", {"xlrd": None}):
            rows, audit = batch.bait_trial_units(Path("/unused"), unit)
        self.assertEqual(rows, [])
        self.assertEqual(audit["status"], "optional_legacy_excel_reader_missing")


class BaitTrialTests(unittest.TestCase):
    def test_unbitten_trial_is_censored_and_not_a_catchless_fishing_trip(self):
        from types import SimpleNamespace

        data = [
            [
                "Species",
                "Event",
                "Density (number)",
                "LT (s)",
                "Day",
                "Distance (m)",
                "PCA1",
                "PCA2",
            ],
            ["Chromis Chromis", 0, 2, 30, 1, 100, 0.2, -0.1],
            ["Serranus scriba", 1, 1, 10, 1, 100, 0.2, -0.1],
        ]
        sheet = SimpleNamespace(nrows=len(data), row_values=lambda i: data[i])
        reader = SimpleNamespace(
            open_workbook=lambda path: SimpleNamespace(sheet_by_name=lambda name: sheet)
        )
        with patch.dict("sys.modules", {"xlrd": reader}):
            rows, audit = batch.bait_trial_units(Path("/unused"), unit)
        self.assertTrue(rows[0]["outcomes"]["Chromis chromis"]["right_censored"])
        self.assertFalse(rows[1]["outcomes"]["Serranus scriba"]["right_censored"])
        self.assertIsNone(rows[0]["local_date"])
        self.assertIsNone(rows[0]["effort"])
        self.assertNotIn("count", rows[0]["outcomes"]["Chromis chromis"])
        self.assertEqual(audit["events"], 1)


class TaxonomyTests(unittest.TestCase):
    def test_missing_or_ambiguous_taxon_never_gets_guessed_identifier(self):
        import sqlite3
        import tempfile

        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "species.sqlite"
            with sqlite3.connect(path) as db:
                db.execute("CREATE TABLE species (id TEXT, scientific_name TEXT)")
                db.executemany(
                    "INSERT INTO species VALUES (?,?)",
                    [("1", "Esox lucius"), ("2", "Ambiguous fish"), ("3", "Ambiguous fish")],
                )
            rows = [
                unit(
                    "test",
                    str(i),
                    "presence",
                    "Eurasia",
                    "lake",
                    outcomes={name: {"presence": True}},
                )
                for i, name in enumerate(("Esox lucius", "Ambiguous fish", "misspelled taxon"))
            ]
            audit = batch.attach_catalogue_ids(rows, path)
        self.assertEqual(audit["matched_names"], 1)
        self.assertEqual(rows[0]["context"]["taxon_mapping"]["Esox lucius"]["species_id"], "1")
        self.assertIsNone(rows[1]["context"]["taxon_mapping"]["Ambiguous fish"]["species_id"])
        self.assertIsNone(rows[2]["context"]["taxon_mapping"]["misspelled taxon"]["species_id"])
        self.assertIn("misspelled taxon", rows[2]["outcomes"])
