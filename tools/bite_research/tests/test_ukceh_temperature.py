"""Source protocol separation and frozen regional evaluation regressions."""

import copy
import hashlib
import io
import json
import tempfile
import unittest
import zipfile
from datetime import date, timedelta
from pathlib import Path
from unittest.mock import patch

from tools.bite_research.water_temperature.model import Forcing
from tools.bite_research.water_temperature.ukceh import (
    blob,
    collect,
    csv_from_zip,
    evaluate,
    observations,
)

ROOT = Path(__file__).resolve().parents[3]
PLAN = ROOT / "tools/bite_research/water_temperature/ukceh_2014_2018_protocol.json"
HEADER = "sdate,variable,value,sign (if <LOD),flag\n"


def archive(files):
    output = io.BytesIO()
    with zipfile.ZipFile(output, "w") as zipped:
        for name, content in files.items():
            zipped.writestr(name, content)
    return output.getvalue()


class UKCEHSourceTest(unittest.TestCase):
    def test_surface_protocols_separate_and_other_variables_never_become_temperature(self):
        data, audit = observations(
            HEADER + "15-Jun-14,TEMP,20,,1\n15-Jun-14,TEMP,23,,2\n15-Jun-14,OXYG,100,,1\n",
            [2014],
            ["06-15", "09-30"],
        )
        self.assertEqual(data, {"1": {"2014-06-15": 293.15}, "2": {"2014-06-15": 296.15}})
        self.assertEqual(audit["raw_temperature_rows"], 2)

    def test_missing_invalid_censored_and_unknown_flags_do_not_become_zero(self):
        text = (
            HEADER + "15-Jun-14,TEMP,,,1\n16-Jun-14,TEMP,NaN,,1\n"
            "17-Jun-14,TEMP,20,<,1\n18-Jun-14,TEMP,20,,0\n"
            "19-Jun-14,TEMP,-999,,1\n20-Jun-14,TEMP,0,,1\n"
            "14-Jun-14,TEMP,20,,1\n15-Jun-13,TEMP,20,,1\n"
        )
        data, audit = observations(text, [2014], ["06-15", "09-30"])
        self.assertEqual(data["1"], {"2014-06-20": 273.15})
        self.assertEqual(audit["invalid_temperature"], 2)
        self.assertEqual(audit["unknown_flag"], 1)
        self.assertEqual(audit["outside_fixed_window"], 2)
        self.assertEqual(audit["censored_temperature"], 1)

    def test_conflicting_duplicates_drop_whole_protocol_day(self):
        text = (
            HEADER + "15-Jun-14,TEMP,20,,1\n15-Jun-14,TEMP,21,,1\n"
            "15-Jun-14,TEMP,20,,1\n15-Jun-14,TEMP,22,,2\n"
        )
        data, audit = observations(text, [2014], ["06-15", "09-30"])
        self.assertEqual(data["1"], {})
        self.assertEqual(data["2"], {"2014-06-15": 295.15})
        self.assertEqual(audit["flag_1_conflicting_days"], 1)

    def test_schema_and_malformed_dates_rejected(self):
        with self.assertRaisesRegex(ValueError, "schema"):
            observations("date,temperature\n", [2014], ["06-15", "09-30"])
        with self.assertRaisesRegex(ValueError, "date"):
            observations(HEADER + "31-Jun-14,TEMP,20,,1\n", [2014], ["06-15", "09-30"])

    def test_unflagged_series_requires_reviewed_documentation_without_inventing_flag(self):
        text = "sdate,variable,value,sign (if <LOD)\n15-Jun-14,TEMP,20,\n"
        with self.assertRaisesRegex(ValueError, "sampling flag"):
            observations(text, [2014], ["06-15", "09-30"])
        water, audit = observations(text, [2014], ["06-15", "09-30"], documented_buoy_only=True)
        self.assertEqual(water["1"], {})
        self.assertEqual(water["documented_buoy"], {"2014-06-15": 293.15})
        self.assertEqual(audit["flag_documented_buoy_eligible_days"], 1)

    def test_archive_requires_one_data_csv_and_does_not_extract_paths(self):
        content = archive({"data/lake.csv": HEADER, "support/notes.txt": "metadata"})
        self.assertEqual(csv_from_zip(content), ("data/lake.csv", HEADER))
        for files in ({"../lake.csv": HEADER}, {"data/a.csv": HEADER, "data/b.csv": HEADER}):
            with self.subTest(files=files), self.assertRaises(ValueError):
                csv_from_zip(archive(files))

    def test_download_cache_hash_and_origin_checked(self):
        url = "https://data-package.ceh.ac.uk/data/test.zip"
        with tempfile.TemporaryDirectory() as directory:
            cache = Path(directory)
            key = hashlib.sha256(url.encode()).hexdigest()
            (cache / f"{key}.bin").write_bytes(b"changed")
            (cache / f"{key}.source.json").write_text(json.dumps({"sha256": "wrong"}))
            with self.assertRaisesRegex(ValueError, "Corrupt"):
                blob(cache, url)
            with self.assertRaisesRegex(ValueError, "origin"):
                blob(cache, "http://data-package.ceh.ac.uk/data/test.zip")


class UKCEHEvaluationTest(unittest.TestCase):
    def setUp(self):
        self.plan = json.loads(PLAN.read_bytes())
        self.plan["datasets"] = self.plan["datasets"][:1]
        self.station = {
            **self.plan["datasets"][0],
            "lake": self.plan["datasets"][0]["id"],
            "development_role": "external",
            "lat": 54.6,
            "lon": -3.2,
            "water": {"1": {"2014-06-15": 293.15}, "2": {}},
            "weather": {},
            "audit": {},
            "archive_sha256": "a" * 64,
            "csv_member": "data/lake.csv",
            "citation": {},
        }
        self.pilot = {"stations": [self.station]}
        self.weather = {
            (date(2014, 5, 16) + timedelta(days=i)).isoformat(): Forcing(
                293.15, 0.7, 3, 101325, 200, 330
            )
            for i in range(23)
        }

    def test_real_prediction_uses_only_historical_weather_and_keeps_empty_shore(self):
        original = copy.deepcopy(self.plan)
        with patch(
            "tools.bite_research.water_temperature.ukceh.power_forcings", return_value=self.weather
        ):
            report = evaluate(self.pilot, self.plan)
        self.assertEqual(original, self.plan)
        self.assertFalse(report["parameters_refitted"])
        self.assertEqual(report["protocols"]["buoy_primary"]["metrics"]["rows"], 1)
        self.assertIsNone(report["protocols"]["shore_secondary"]["metrics"]["mae_k"])
        self.assertEqual(report["protocols"]["buoy_primary"]["selected_lake_groups"], 1)

    def test_missing_weather_is_failure_not_zero_error(self):
        with patch("tools.bite_research.water_temperature.ukceh.power_forcings", return_value={}):
            report = evaluate(self.pilot, self.plan)
        primary = report["protocols"]["buoy_primary"]
        self.assertEqual(primary["failures"], {"missing_forcing": 1})
        self.assertIsNone(primary["metrics"]["mae_k"])

    def test_replacement_or_out_of_protocol_date_rejected(self):
        with self.assertRaises(ValueError):
            evaluate({"stations": []}, self.plan)
        self.station["water"]["1"] = {"2020-06-15": 293.15}
        with (
            patch("tools.bite_research.water_temperature.ukceh.power_forcings", return_value={}),
            self.assertRaisesRegex(ValueError, "outside protocol"),
        ):
            evaluate(self.pilot, self.plan)

    def test_collection_records_protocol_before_loading_and_checks_licence(self):
        identifier = self.station["id"]
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory)

            def metadata(*args):
                self.assertTrue((output / "protocol.json").exists())
                return {"id": identifier, "licences": [{"uri": "unreviewed"}]}

            with (
                patch("tools.bite_research.water_temperature.ukceh.fetch", side_effect=metadata),
                self.assertRaisesRegex(ValueError, "licence"),
            ):
                collect(output, self.plan)
            with self.assertRaisesRegex(ValueError, "protocol differs"):
                collect(output, {**self.plan, "scope": "changed"})
