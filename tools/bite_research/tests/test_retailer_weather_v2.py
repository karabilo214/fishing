"""Bounded historic weather planning, durable attempts and original raw-response pins."""

import io
import json
import tempfile
import unittest
from datetime import date
from pathlib import Path
from unittest.mock import patch

from tools.bite_research.retailer_weather_v2 import (
    HistoricEra5,
    enrich,
    load_cache,
    plan,
    sha,
    validate_body,
)


def body(**changes):
    return dict(
        hourly_units=dict(time="iso8601", surface_pressure="hPa", temperature_2m="°C"),
        timezone="GMT",
        utc_offset_seconds=0,
        hourly=dict(time=["2020-01-01T00:00"], surface_pressure=[1000], temperature_2m=[10]),
        **changes,
    )


def request_url():
    from tools.bite_research.corpus_merge import ExplicitEra5

    return ExplicitEra5(Path("/unused"))._request_url(
        37, 140, date(2020, 1, 1), date(2020, 1, 2), "hourly"
    )


class WeatherV2Tests(unittest.TestCase):
    def test_plan_filters_old_recent_conflicting_and_deduplicates(self):
        anchors = dict(
            anchors=[
                dict(
                    anchor_id="lake",
                    reference_lon_lat=[140, 37],
                    within_waterbody_position_uncertainty_radius_m=5000,
                    source=dict(sha256="gsi"),
                    geometry=dict(sha256="geometry"),
                )
            ]
        )

        def r(day, eligible=True):
            return dict(
                source_id="kishinami",
                report_id=day,
                local_date=day,
                use_masks=dict(calendar_day_weather=eligible),
                spatial_match=dict(anchor_id="lake"),
                source_asset_path="asset",
                source_asset_sha256="raw",
                source_place_sha256="place",
                source_date_sha256="date",
            )

        reviews = [
            r("2020-01-01"),
            r("2020-01-01"),
            r("2020-01-02"),
            r("2026-11-20"),
            r("2020-01-03", False),
        ]
        actual = plan(
            reviews,
            anchors,
            {("lake", "2020-01-02")},
            permitted={("lake", r["local_date"]) for r in reviews},
        )
        self.assertEqual(len(actual), 1)
        self.assertEqual(actual[0]["start_utc"], "2019-12-31T15:00:00+00:00")
        self.assertEqual(len(actual[0]["source_evidence"]), 2)

    def test_97_allowed_urls_fail_before_http(self):
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaises(ValueError):
                HistoricEra5(Path(tmp), ["url" + str(n) for n in range(97)])

    def test_sequential_pause_units_raw_pin_and_resume_without_http(self):
        raw = json.dumps(body()).encode()
        calls = []
        sleeps = []
        url = request_url()

        def opener(u, timeout):
            calls.append(u)
            return io.BytesIO(raw)

        with tempfile.TemporaryDirectory() as tmp:
            provider = HistoricEra5(Path(tmp), [url], opener, sleeps.append)
            first = provider._fetch(url)
            HistoricEra5(Path(tmp), [url], opener, sleeps.append)._fetch(url)
            self.assertEqual(calls, [url])
            self.assertEqual(sleeps, [1.0])
            self.assertEqual(first["sha256"], sha(raw))
            (Path(tmp) / (sha(url.encode()) + ".raw.json")).write_bytes(b"corrupt")
            with self.assertRaises(ValueError):
                provider._fetch(url)
            self.assertEqual(len(calls), 1)

    def test_http429_consumes_attempt_and_stops_remaining(self):
        from urllib.error import HTTPError

        url = request_url()
        calls = []

        def opener(u, timeout):
            calls.append(u)
            raise HTTPError(u, 429, "rate limited", None, None)

        with tempfile.TemporaryDirectory() as tmp:
            provider = HistoricEra5(Path(tmp), [url], opener, lambda _: None)
            item = dict(
                reference_lon_lat=[140, 37],
                request_start="2020-01-01",
                request_end="2020-01-02",
                anchor_id="lake",
                local_date="2020-01-02",
            )
            result = enrich([item, item], provider)
            self.assertEqual(result["error"]["http_status"], 429)
            self.assertEqual(len(calls), 1)
            with self.assertRaises(ValueError):
                HistoricEra5(Path(tmp), [url], opener, lambda _: None)._fetch(url)
            self.assertEqual(len(calls), 1)

    def test_budget_exceeded_before_writing_response(self):
        url = request_url()
        with (
            tempfile.TemporaryDirectory() as tmp,
            patch("tools.bite_research.retailer_weather_v2.MAX_CACHE_BYTES", 10000),
        ):
            provider = HistoricEra5(
                Path(tmp), [url], lambda *a, **k: io.BytesIO(b" " * 15000), lambda _: None
            )
            with self.assertRaises(ValueError):
                provider._fetch(url)
            self.assertLess(sum(p.stat().st_size for p in Path(tmp).iterdir()), 10000)

    def test_invalid_timezone_units_or_duplicate_hours_rejected(self):
        for mode in ["timezone", "units", "duplicates"]:
            data = body()
            if mode == "timezone":
                data["timezone"] = "Asia/Tokyo"
            if mode == "units":
                data["hourly_units"]["surface_pressure"] = "Pa"
            if mode == "duplicates":
                data["hourly"]["time"] *= 2
                data["hourly"]["temperature_2m"] *= 2
                data["hourly"]["surface_pressure"] *= 2
            with self.assertRaises(ValueError):
                validate_body(dict(body=data))

    def test_readonly_loader_checks_cache_and_plan_hash(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "cache").mkdir()
            (root / "plan.json").write_bytes(b"plan")
            (root / "cache/a.json").write_bytes(b"raw")
            manifest = dict(
                cache_assets=[dict(path="a.json", bytes=3, sha256=sha(b"raw"))],
                plan_sha256=sha(b"plan"),
            )
            (root / "manifest.json").write_text(json.dumps(manifest))
            self.assertEqual(
                load_cache(
                    root, expected_manifest_sha256=sha((root / "manifest.json").read_bytes())
                ),
                manifest,
            )
            (root / "cache/a.json").write_bytes(b"bad")
            with self.assertRaises(ValueError):
                load_cache(
                    root, expected_manifest_sha256=sha((root / "manifest.json").read_bytes())
                )


if __name__ == "__main__":
    unittest.main()
