"""Offline budgets, UTC/JST windows, independent missing-variable masks and stop-on-error."""

import io
import json
import tempfile
import unittest
from datetime import date, datetime, timedelta
from pathlib import Path
from unittest.mock import patch

from tools.bite_research.cross_source_weather_pilot import BoundedEra5, local_day, plan, run


def fixture():
    item = dict(anchor_id="lake", local_date="2025-02-02")
    anchors = dict(
        anchors=[
            dict(
                anchor_id="lake",
                reference_lon_lat=[140, 37],
                within_waterbody_position_uncertainty_radius_m=5000,
                source=dict(sha256="official"),
                geometry=dict(sha256="geometry"),
            )
        ]
    )
    overlay = dict(
        weather_plan=dict(selected_pairs=[item]),
        reports=[
            dict(
                status="matched_waterbody_reference",
                anchor_id="lake",
                source_instances=[
                    dict(local_date="2025-02-02", date_status="source_fishing_date_field")
                ],
            )
        ],
    )
    return overlay, anchors, dict(requests=[])


def series(item):
    start = datetime.fromisoformat(item["start_utc"])
    return dict(
        provenance="fake",
        hours={
            (start + timedelta(hours=h)).isoformat(): dict(
                air_temperature=(280.0, "K"), surface_pressure=(100000.0, "Pa")
            )
            for h in range(24)
        },
    )


class PilotTests(unittest.TestCase):
    def test_jst_day_crosses_utc_dates_and_covers24hours(self):
        item = plan(*fixture())[0]
        self.assertEqual(item["start_utc"], "2025-02-01T15:00:00+00:00")
        self.assertEqual(item["end_utc_exclusive"], "2025-02-02T15:00:00+00:00")
        result = local_day(series(item), item)
        self.assertEqual(result["local_day_means"]["surface_pressure"]["value"], 100000)
        self.assertEqual(len(result["hourly_grid_context_utc"]), 24)

    def test_gap_only_blocks_that_variable_daily_mean(self):
        item = plan(*fixture())[0]
        data = series(item)
        data["hours"][next(iter(data["hours"]))].pop("surface_pressure")
        result = local_day(data, item)
        self.assertNotIn("surface_pressure", result["local_day_means"])
        self.assertIn("air_temperature", result["local_day_means"])
        self.assertEqual(result["missing_hours_by_variable"]["surface_pressure"], 1)

    def test_missing_timestamp_or_wrong_unit_never_filled(self):
        item = plan(*fixture())[0]
        data = series(item)
        data["hours"].pop(next(iter(data["hours"])))
        self.assertEqual(local_day(data, item)["local_day_means"], {})
        data = series(item)
        for value in data["hours"].values():
            value["surface_pressure"] = (1000, "hPa")
        self.assertNotIn("surface_pressure", local_day(data, item)["local_day_means"])

    def test_old_duplicate_and_oversize_plans_fail(self):
        overlay, anchors, old = fixture()
        old["requests"] = overlay["weather_plan"]["selected_pairs"]
        with self.assertRaises(ValueError):
            plan(overlay, anchors, old)
        overlay, anchors, old = fixture()
        overlay["weather_plan"]["selected_pairs"] *= 2
        with self.assertRaises(ValueError):
            plan(overlay, anchors, old)
        overlay["weather_plan"]["selected_pairs"] *= 11
        with self.assertRaises(ValueError):
            plan(overlay, anchors, old)

    def test_first_failure_stops_remaining_without_retry(self):
        class Provider:
            calls = 0

            def hourly(self, *args):
                self.calls += 1
                raise OSError("offline")

        provider = Provider()
        item = plan(*fixture())[0]
        result = run([item, item], provider)
        self.assertEqual(provider.calls, 1)
        self.assertEqual(result["completed"], 0)
        self.assertTrue(result["error"]["remaining_stopped"])

    def test_provider_converts_raw_hpa_celsius_and_caches_once(self):
        body = json.dumps(
            dict(
                hourly_units=dict(surface_pressure="hPa", temperature_2m="°C"),
                utc_offset_seconds=0,
                hourly=dict(
                    time=["2025-02-02T00:00"], surface_pressure=[1000], temperature_2m=[10]
                ),
            )
        ).encode()
        calls = []

        def opener(url, timeout):
            calls.append(url)
            return io.BytesIO(body)

        with tempfile.TemporaryDirectory() as tmp:
            provider = BoundedEra5(Path(tmp), opener)
            a = provider.hourly(37, 140, date(2025, 2, 1), date(2025, 2, 2))
            provider.hourly(37, 140, date(2025, 2, 1), date(2025, 2, 2))
            self.assertEqual(len(calls), 1)
            self.assertIn("models=era5", calls[0])
            self.assertEqual(a["hours"]["2025-02-02T00:00"]["surface_pressure"], (100000, "Pa"))
            self.assertAlmostEqual(a["hours"]["2025-02-02T00:00"]["air_temperature"][0], 283.15)

    def test_failed_attempt_persists_and_byte_limit_precedes_write(self):
        calls = []

        def opener(url, timeout):
            calls.append(url)
            return io.BytesIO(b" " * 20000)

        with (
            tempfile.TemporaryDirectory() as tmp,
            patch("tools.bite_research.cross_source_weather_pilot.MAX_BYTES", 10000),
        ):
            provider = BoundedEra5(Path(tmp), opener)
            with self.assertRaises(ValueError):
                provider.hourly(37, 140, date(2025, 2, 1), date(2025, 2, 2))
            with self.assertRaises(ValueError):
                BoundedEra5(Path(tmp), opener).hourly(37, 140, date(2025, 2, 1), date(2025, 2, 2))
            self.assertEqual(len(calls), 1)
            self.assertLess(sum(p.stat().st_size for p in Path(tmp).iterdir()), 10000)


if __name__ == "__main__":
    unittest.main()
