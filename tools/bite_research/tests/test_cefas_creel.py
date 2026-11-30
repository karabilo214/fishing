"""Intercept completions and absent catch records must not fabricate complete zero trips."""

import csv
import hashlib
import io
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from tools.bite_research.cefas_creel import load_batch, normalize
from tools.bite_research.corpus_merge import unit


def interview(key="I1", **changes):
    return {
        "fldInterviewID": key,
        "fldVisitID": "V1",
        "fldHoursStillToFish": "2",
        "fldHoursFished": "1.5",
        "fldInterviewStatus": "Completed",
        "fldNumberOfAnglers": "0",
        "fldFishingMethod": "1",
        "fldPrimaryTargetSpecies": "MACKEREL",
        "fldSecondaryTargetSpecies": "NULL",
        "fldTypeOfFishing": "1",
        "fldPartOfCompetition": "0",
        "fldObservedCatch": "0",
        "fldUnObservedCatch": "1",
        "fldICESDivision": "IVc",
        "fldPostcode": "PRIVATE POSTCODE",
        "fldOtherInformation": "PRIVATE NARRATIVE",
        **changes,
    }


def visit(**changes):
    return {
        "fldVisitID": "V1",
        "fldDateArrived": "02/06/2012",
        "fldWindDirection": "South West",
        "fldSeaState": "03-Apr",
        "fldHighTide": "1800",
        "fldLatitudeDegrees": "PRIVATE POSITION",
        **changes,
    }


def catch(**changes):
    return {
        "fldInterviewID": "I1",
        "fldOriginalCatchID": "C1",
        "fldSpeciesName": "DAB",
        "fldNumberOfFish": "2",
        "fldFateOfFIsh": "Released (too small)",
        "fldLengthCM": "NULL",
        "fldFishPresent": "0",
        **changes,
    }


class CefasCreelTests(unittest.TestCase):
    def test_loader_verifies_binary_documentation_without_reading_it_as_a_table(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            assets = []
            tables = {
                "interviews.csv": interview(),
                "visits.csv": visit(),
                "catch.csv": catch(),
            }
            for name in [*tables, "report.pdf"]:
                if name in tables:
                    stream = io.StringIO()
                    writer = csv.DictWriter(stream, fieldnames=list(tables[name]))
                    writer.writeheader()
                    writer.writerow(tables[name])
                    data = stream.getvalue().encode("cp1252")
                else:
                    data = b"%PDF-1.7\x00\xff"
                (root / name).write_bytes(data)
                assets.append(
                    {"path": name, "bytes": len(data), "sha256": hashlib.sha256(data).hexdigest()}
                )
            manifest = root / "catalogue.json"
            manifest.write_text(
                json.dumps(
                    {
                        "assets": assets,
                        "download_budget_bytes": 10000,
                        "rights_status": "test",
                        "license": "OGL-UK-3.0",
                        "attribution": "Test",
                    }
                )
            )
            with patch("tools.bite_research.cefas_creel.CATALOGUE", manifest):
                rows, audit, pinned = load_batch(root, unit)
                self.assertEqual(len(rows), 1)
                self.assertEqual(audit["quota_added"], 0)
                self.assertEqual(len(pinned), 4)
                (root / "report.pdf").write_bytes(b"changed")
                with self.assertRaises(ValueError):
                    load_batch(root, unit)

    def test_keeps_catch_and_intent_separate_and_does_not_add_expected_hours(self):
        row = normalize([interview()], [visit()], [catch()], unit)[0]
        self.assertEqual(row["local_date"], "2012-06-02")
        self.assertEqual(row["effort"], 1.5)
        self.assertIn("fishing_in_progress", row["flags"])
        self.assertIn("zero_angler_field_not_verified_party_size", row["flags"])
        self.assertEqual(row["context"]["source_primary_target_label"], "MACKEREL")
        self.assertEqual(row["outcomes"]["reported_catches"]["entries"][0]["reported_count"], 2)
        self.assertEqual(row["target_taxa"], [])
        self.assertFalse(row["rate_ready"])
        self.assertEqual(row["kind"], "creel_interview")
        self.assertNotIn("PRIVATE", json.dumps(row))

    def test_missing_catch_is_unknown_and_refusal_is_not_a_session(self):
        rows = normalize(
            [interview(), interview("I2", fldInterviewStatus="Refused")], [visit()], [], unit
        )
        self.assertEqual(len(rows), 2)
        self.assertEqual(rows[1]["kind"], "survey_nonresponse")
        for row in rows:
            self.assertEqual(row["outcomes"]["reported_catches"]["entries"], [])
            self.assertIn("catch_table_absent_not_verified_zero", row["flags"])

    def test_bad_fields_limit_individual_checks_without_dropping_interview(self):
        row = normalize(
            [interview(fldHoursFished="NaN", fldHoursStillToFish="NULL")],
            [visit(fldDateArrived="31/02/2012")],
            [catch(fldNumberOfFish="1.5")],
            unit,
        )[0]
        self.assertIsNone(row["local_date"])
        self.assertIsNone(row["effort"])
        self.assertIsNone(row["outcomes"]["reported_catches"]["entries"][0]["reported_count"])
        self.assertEqual(row["context"]["visit_sea_state_source"], "03-Apr")
        self.assertIn("sea_state_source_encoding_unresolved", row["flags"])
        self.assertIn("source_visit_date_invalid", row["flags"])

    def test_valid_2013_follow_up_date_is_kept_outside_nominal_project_year(self):
        row = normalize([interview()], [visit(fldDateArrived="02/01/2013")], [], unit)[0]
        self.assertEqual(row["local_date"], "2013-01-02")
        self.assertIn("source_visit_outside_nominal_2012_period", row["flags"])
        self.assertNotIn("source_visit_date_invalid", row["flags"])

    def test_repeated_catch_identity_is_flagged_and_not_mistaken_for_extra_sessions(self):
        rows = normalize([interview()], [visit()], [catch(), catch(fldLengthCM="12")], unit)
        self.assertEqual(len(rows), 1)
        self.assertEqual(len(rows[0]["outcomes"]["reported_catches"]["entries"]), 2)
        self.assertIn("repeated_source_catch_key_requires_review", rows[0]["flags"])

    def test_orphans_and_duplicate_primary_keys_fail(self):
        for interviews, visits, catches in [
            ([interview(), interview()], [visit()], []),
            ([interview()], [visit(), visit()], []),
            ([interview()], [], []),
            ([interview()], [visit()], [catch(fldInterviewID="missing")]),
        ]:
            with self.subTest(interviews=len(interviews), visits=len(visits)):
                with self.assertRaises(ValueError):
                    normalize(interviews, visits, catches, unit)
