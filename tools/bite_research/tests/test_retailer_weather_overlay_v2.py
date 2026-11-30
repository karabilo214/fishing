"""Weather evidence must agree with each report's pinned geography before any mutation."""

import copy
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from tools.bite_research.cross_source_lake_matches import sha
from tools.bite_research.retailer_lake_overlay_v2 import SNAPSHOT_SHA256
from tools.bite_research.retailer_weather_overlay_v2 import attach_weather, stage_weather


def fixture():
    records = []
    proofs = []
    for n in range(108):
        evidence = dict(
            source_id="kishinami",
            report_id=str(n),
            source_asset_path="source" + str(n),
            source_asset_sha256="raw" + str(n),
            source_place_sha256="place",
            source_date_sha256="date",
        )
        ref = dict(
            snapshot_sha256=SNAPSHOT_SHA256,
            source_id="kishinami_target_reports",
            report_id=str(n),
            weather_eligible=True,
            date_status="source_fishing_date_field",
            source_reported_local_date="2020-01-01",
            recovered_independent_place_and_date=n < 4,
            anchor_id="lake",
            reference_lon_lat=[140, 37],
            position_uncertainty_radius_m=5000,
            official_source_sha256="gsi",
            geometry_sha256="geometry",
            country_code="JP",
            timezone="Asia/Tokyo",
            depth_context=None,
            angler_position_known=False,
            **{k: v for k, v in evidence.items() if k.startswith("source_") and k != "source_id"},
        )
        records.append(
            dict(
                source_id="kishinami_target_reports",
                unit_key=str(n),
                local_date=None if n < 4 else "2020-01-01",
                country=None,
                waterbody_key="unchanged",
                covariates={"measured": 1},
                rate_ready=False,
                context={"reviewed_lake_reference": ref},
            )
        )
        proofs.append(evidence)
    weather = dict(
        anchor_id="lake",
        local_date="2020-01-01",
        reference_lon_lat=[140, 37],
        uncertainty_radius_m=5000,
        official_anchor_sha256="gsi",
        geometry_sha256="geometry",
        source_evidence=proofs,
        timezone="Asia/Tokyo",
        model="ERA5",
        nominal_grid_degrees=0.25,
        local_day_means={},
    )
    return records, dict(plan_sha256="plan", records=[weather])


class WeatherOverlayTests(unittest.TestCase):
    def attach(self, records, manifest):
        with tempfile.TemporaryDirectory() as tmp:
            (Path(tmp) / "manifest.json").write_text(json.dumps(manifest))
            with (
                patch(
                    "tools.bite_research.retailer_weather_overlay_v2.load_cache",
                    return_value=manifest,
                ),
                patch(
                    "tools.bite_research.retailer_weather_overlay_v2.WEATHER_MANIFEST_SHA256",
                    sha((Path(tmp) / "manifest.json").read_bytes()),
                ),
            ):
                return attach_weather(records, tmp)

    def test_context_only_missing_partial_date_remains_none(self):
        records, manifest = fixture()
        before = copy.deepcopy(records)
        result = self.attach(records, manifest)
        self.assertEqual(result["attached_existing_reports"], 108)
        self.assertEqual(result["source_date_fallbacks_without_filling_top_date"], 4)
        for row in records:
            ctx = row["context"].pop("reviewed_lake_weather_v2")
            self.assertEqual(len(ctx["weather_day"]["source_evidence"]), 1)
            self.assertIsNone(ctx["depth_context"])
        self.assertEqual(records, before)

    def test_duplicate_missing_late_sha_date_and_calendar_failure_are_atomic(self):
        for mode in [
            "duplicate",
            "missing",
            "sha",
            "date",
            "calendar",
            "existing",
            "unknown_top_date",
        ]:
            records, manifest = fixture()
            if mode == "duplicate":
                records.append(copy.deepcopy(records[-1]))
            elif mode == "missing":
                records.pop()
            elif mode == "sha":
                records[-1]["context"]["reviewed_lake_reference"]["source_asset_sha256"] = "wrong"
            elif mode == "date":
                records[-1]["local_date"] = "2020-01-02"
            elif mode == "calendar":
                records[-1]["context"]["reviewed_lake_reference"]["weather_eligible"] = False
            elif mode == "existing":
                records[-1]["context"]["reviewed_lake_weather_v2"] = {}
            elif mode == "unknown_top_date":
                records[-1]["local_date"] = None
            before = copy.deepcopy(records)
            with self.subTest(mode=mode), self.assertRaises(ValueError):
                self.attach(records, manifest)
            self.assertEqual(records, before)

    def test_duplicate_evidence_and_wrong_place_or_date_hash_fail(self):
        for mode in ["duplicate_evidence", "place", "date_hash", "source_day", "anchor"]:
            records, manifest = fixture()
            if mode == "duplicate_evidence":
                manifest["records"][0]["source_evidence"].append(
                    copy.deepcopy(manifest["records"][0]["source_evidence"][0])
                )
            elif mode == "place":
                records[-1]["context"]["reviewed_lake_reference"]["source_place_sha256"] = "wrong"
            elif mode == "date_hash":
                records[-1]["context"]["reviewed_lake_reference"]["source_date_sha256"] = "wrong"
            elif mode == "source_day":
                records[-1]["context"]["reviewed_lake_reference"]["source_reported_local_date"] = (
                    "2020-01-02"
                )
            elif mode == "anchor":
                records[-1]["context"]["reviewed_lake_reference"]["anchor_id"] = "another"
            before = copy.deepcopy(records)
            with self.subTest(mode=mode), self.assertRaises(ValueError):
                stage_weather(records, manifest, "manifest-sha")
            self.assertEqual(records, before)


if __name__ == "__main__":
    unittest.main()
