import unittest
from datetime import datetime, timedelta

from tools.bite_research.japan_weather_pilot import enrich, plan


class JapanWeatherPilotTests(unittest.TestCase):
    def payload(self):
        return {
            "anchors": [
                {
                    "anchor_id": str(i),
                    "reference_lon_lat": [139, 36],
                    "within_waterbody_position_uncertainty_radius_m": 3000,
                    "matched_reports": [
                        {
                            "report_id": "later",
                            "local_date": "2020-02-02",
                            "source_asset_sha256": "b",
                        },
                        {
                            "report_id": str(i),
                            "local_date": "2020-02-01",
                            "source_asset_sha256": "a",
                        },
                    ],
                }
                for i in range(4)
            ]
        }

    def provider(self, missing=False):
        class Provider:
            calls = []

            def hourly(self, lat, lon, start, end):
                self.calls.append((lat, lon, start, end))
                base = datetime(2020, 1, 31)
                values = {}
                for h in range(48):
                    stamp = base + timedelta(hours=h)
                    # The local day starts at 15:00 UTC, not midnight UTC.
                    value = 280 if 15 <= h < 39 else 999
                    values[stamp.isoformat(timespec="minutes")] = {
                        "air_temperature": (value, "K"),
                        "surface_pressure": (100000, "Pa"),
                    }
                if missing:
                    del values["2020-01-31T15:00"]
                return {"hours": values, "provenance": "test:sha"}

        return Provider()

    def test_japanese_local_day_crosses_utc_dates(self):
        requests = plan(self.payload())
        self.assertEqual(requests[0]["report_id"], "0")
        self.assertEqual(requests[0]["request_start"], "2020-01-31")
        self.assertEqual(requests[0]["request_end"], "2020-02-01")
        provider = self.provider()
        rows = enrich(requests, provider)
        self.assertEqual(len(provider.calls), 4)
        self.assertEqual(len(rows[0]["hourly_grid_context_utc"]), 24)
        self.assertEqual(rows[0]["local_day_means"]["air_temperature"]["value"], 280)
        self.assertFalse(rows[0]["water_temperature_known"])
        self.assertEqual(rows[0]["quota_added"], 0)

    def test_gap_does_not_create_full_day_average(self):
        row = enrich(plan(self.payload()), self.provider(missing=True))[0]
        self.assertEqual(len(row["hourly_grid_context_utc"]), 23)
        self.assertEqual(row["local_day_means"], {})

    def test_extra_reference_fails_before_any_request(self):
        requests = plan(self.payload())
        provider = self.provider()
        with self.assertRaises(ValueError):
            enrich(requests + requests[:1], provider)
        self.assertEqual(provider.calls, [])

    def test_duplicate_reference_rejected(self):
        payload = self.payload()
        payload["anchors"][1]["anchor_id"] = "0"
        with self.assertRaises(ValueError):
            plan(payload)

    def test_new_anchor_cannot_silently_expand_pilot(self):
        payload = self.payload()
        payload["anchors"].append(payload["anchors"][0])
        with self.assertRaises(ValueError):
            plan(payload)
