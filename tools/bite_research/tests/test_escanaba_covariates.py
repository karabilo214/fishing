"""No pressure scale, water units, local timestamps or zero fills guessed from values."""

import copy
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from tools.bite_research.escanaba_covariates import attach_reviewed_context, audit_rows, convert


class CovariatesTests(unittest.TestCase):
    def test_only_primary_named_units_converted_and_raw_preserved(self):
        raw = {
            "avg.air.temp": "10",
            "avg.wind.speed": "3",
            "avg.sol.rad": "200",
            "tot.precip": "2",
            "baro": "106",
            "water": "5.56",
            "air.high": "8.89",
            "start": "15:30",
            "end": "21:00",
        }
        result = convert(raw)
        c = result["reviewed_covariates"]
        self.assertAlmostEqual(c["air_temperature"]["value"], 283.15)
        self.assertEqual(result["candidate_covariates"]["precipitation"]["value"], 0.02)
        self.assertEqual(c["wind_speed"]["unit"], "m/s")
        self.assertEqual(result["source_columns"], raw)
        self.assertNotIn("surface_pressure", c)
        self.assertNotIn("water_temperature", c)
        self.assertNotIn("air_high", c)
        self.assertEqual(result["unresolved_columns"]["baro"]["raw"], "106")

    def test_missing_invalid_and_nonfinite_not_zero_filled(self):
        for value in ["", None, "NA", "NaN", "inf"]:
            self.assertEqual(convert({"avg.air.temp": value})["reviewed_covariates"], {})
        self.assertEqual(
            convert({"tot.precip": "0"})["candidate_covariates"]["precipitation"]["value"], 0
        )

    def test_wind_height_and_temporal_context_not_relabelled_era5(self):
        result = convert({"avg.wind.speed": "1", "avg.sol.rad": "2"})["reviewed_covariates"]
        self.assertIn("3m_not_10m", result["wind_speed"]["temporal_scope"])
        self.assertIn("not_24h", result["solar_radiation"]["temporal_scope"])
        self.assertFalse(result["wind_speed"]["aggregation_window_verified"])

    def test_barometric_audit_retains_signed_encoding_discrepancy(self):
        rows = [
            dict(date="1/1/03", baro="0", bait="live", guide="no", **{"lunar.phase": "New"}),
            dict(date="1/1/03", baro="224", bait="art", guide="yes", **{"lunar.phase": "New"}),
        ]
        a = audit_rows(rows)["factor_coverage"]["baro"]
        self.assertEqual(a["negative"], 0)
        self.assertEqual(a["zero"], 1)
        self.assertEqual(a["dates_with_multiple_distinct_values"], 1)


class AttachmentTests(unittest.TestCase):
    def fixture(self):
        records = [
            dict(
                source_id="escanaba2021",
                unit_key=k,
                context={"source_weather": {"baro": "106"}},
                covariates={"measured": 1},
                rate_ready=True,
                flags=["unchanged"],
            )
            for k in ("a", "b")
        ]
        overlays = [
            dict(
                source_unit_sha256=k,
                source_columns={str(n): str(n) for n in range(35)},
                reviewed_covariates={},
                candidate_covariates={},
            )
            for k in ("a", "b")
        ]
        audit = dict(converted_metric_counts={}, candidate_metric_counts={})
        return records, overlays, audit

    def test_success_is_context_only_and_other_sources_untouched(self):
        records, overlays, audit = self.fixture()
        other = dict(source_id="other", unit_key="a", context={})
        records.append(other)
        before = copy.deepcopy(records)
        with patch(
            "tools.bite_research.escanaba_covariates.load_review", return_value=(overlays, audit)
        ):
            result = attach_reviewed_context(records, "ignored", "ignored")
        self.assertEqual(result["attached_existing_units"], 2)
        for row, old in zip(records, before, strict=True):
            if row["source_id"] == "escanaba2021":
                added = row["context"].pop("escanaba_source_covariates_review")
                self.assertEqual(len(added["source_columns"]), 35)
                self.assertIsNot(added["source_columns"], overlays[0]["source_columns"])
            self.assertEqual(row, old)

    def test_missing_duplicate_extra_and_existing_context_fail_atomically(self):
        for case in ("missing", "duplicate", "extra", "existing"):
            records, overlays, audit = self.fixture()
            if case == "missing":
                records.pop()
            if case == "duplicate":
                records[1]["unit_key"] = "a"
            if case == "extra":
                records.append(dict(source_id="escanaba2021", unit_key="c", context={}))
            if case == "existing":
                records[-1]["context"]["escanaba_source_covariates_review"] = {}
            before = copy.deepcopy(records)
            with patch(
                "tools.bite_research.escanaba_covariates.load_review",
                return_value=(overlays, audit),
            ):
                with self.assertRaises(ValueError):
                    attach_reviewed_context(records, "ignored", "ignored")
            self.assertEqual(records, before)

    def test_duplicate_source_overlay_and_incomplete_raw_shape_fail_atomically(self):
        for case in ("duplicate", "columns"):
            records, overlays, audit = self.fixture()
            if case == "duplicate":
                overlays[1]["source_unit_sha256"] = "a"
            else:
                overlays[-1]["source_columns"].pop("34")
            before = copy.deepcopy(records)
            with patch(
                "tools.bite_research.escanaba_covariates.load_review",
                return_value=(overlays, audit),
            ):
                with self.assertRaises(ValueError):
                    attach_reviewed_context(records, "ignored", "ignored")
            self.assertEqual(records, before)

    def test_input_sha_failure_never_mutates_destination(self):
        records, _, _ = self.fixture()
        before = copy.deepcopy(records)
        with tempfile.TemporaryDirectory() as tmp:
            p = Path(tmp) / "changed.csv"
            p.write_text("invalid")
            with self.assertRaises(ValueError):
                attach_reviewed_context(records, p, p)
        self.assertEqual(records, before)


if __name__ == "__main__":
    unittest.main()
