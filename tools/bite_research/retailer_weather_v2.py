"""Independent bounded historic lake-day ERA5 job, with persistent no-retry resume."""

from __future__ import annotations

import json
import time
import urllib.request
from datetime import UTC, date, datetime, timedelta
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

from .corpus_merge import ExplicitEra5
from .cross_source_weather_pilot import BoundedEra5, local_day, sha
from .japan_weather_pilot import JST
from .retailer_lake_overlay_v2 import SNAPSHOT_SHA256, recompute

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
MAX_PAIRS = 96
MAX_HTTP = 100
MAX_CACHE_BYTES = 2_000_000
AS_OF = date(2026, 11, 30)
OLD_PILOTS = ["japan-weather-pilot-20261130", "cross-source-weather-pilot-20261130"]


def plan(reviews, anchors, old_pairs, as_of=AS_OF, permitted=None):
    indexed = {a["anchor_id"]: a for a in anchors["anchors"]}
    groups = {}
    for r in reviews:
        if not r["use_masks"]["calendar_day_weather"]:
            continue
        day = date.fromisoformat(r["local_date"])
        if day >= as_of - timedelta(days=10):
            continue
        key = (r["spatial_match"]["anchor_id"], day.isoformat())
        if key in old_pairs:
            continue
        groups.setdefault(key, []).append(
            dict(
                source_id=r["source_id"],
                report_id=r["report_id"],
                source_asset_path=r["source_asset_path"],
                source_asset_sha256=r["source_asset_sha256"],
                source_place_sha256=r["source_place_sha256"],
                source_date_sha256=r["source_date_sha256"],
            )
        )
    # The new-v2 set excludes the older v1 geographic pair frame, not just prior requests.
    if permitted is None:
        snapshot = json.loads((HERE / "retailer_lake_matches_v2.json").read_text())
        permitted = {
            (p["anchor_id"], p["local_date"])
            for p in snapshot["additional_weather_candidate_pairs"]
        }
    keys = sorted(set(groups) & permitted, key=lambda p: (p[1], p[0]))
    if len(keys) > MAX_PAIRS:
        raise ValueError("New-v2 pair budget exceeded")
    output = []
    for anchor_id, day in keys:
        anchor = indexed[anchor_id]
        start = datetime.combine(date.fromisoformat(day), datetime.min.time(), JST).astimezone(UTC)
        end = start + timedelta(days=1)
        output.append(
            dict(
                anchor_id=anchor_id,
                local_date=day,
                start_utc=start.isoformat(),
                end_utc_exclusive=end.isoformat(),
                request_start=start.date().isoformat(),
                request_end=(end - timedelta(seconds=1)).date().isoformat(),
                reference_lon_lat=anchor["reference_lon_lat"],
                uncertainty_radius_m=anchor["within_waterbody_position_uncertainty_radius_m"],
                official_anchor_sha256=anchor["source"]["sha256"],
                geometry_sha256=anchor["geometry"]["sha256"],
                source_evidence=groups[(anchor_id, day)],
            )
        )
    return output


def validate_body(envelope):
    BoundedEra5._checked(envelope)
    body = envelope["body"]
    if (
        body.get("timezone") not in {"GMT", "UTC"}
        or body.get("hourly_units", {}).get("time") != "iso8601"
    ):
        raise ValueError("Unexpected ERA5 timezone or timestamp unit")
    hourly = body.get("hourly", {})
    stamps = hourly.get("time", [])
    if len(stamps) != len(set(stamps)):
        raise ValueError("Duplicate hourly timestamp")
    if any(len(hourly.get(k, [])) != len(stamps) for k in ["surface_pressure", "temperature_2m"]):
        raise ValueError("Hourly values do not align with timestamps")
    return envelope


class HistoricEra5(ExplicitEra5):
    def __init__(self, cache, allowed_urls, opener=urllib.request.urlopen, sleeper=time.sleep):
        super().__init__(Path(cache), opener)
        self.cache.mkdir(parents=True, exist_ok=True)
        self.allowed = {sha(u.encode()) for u in allowed_urls}
        self.sleeper = sleeper
        if len(self.allowed) > MAX_PAIRS:
            raise ValueError("Allowed URL set exceeds pair budget")
        self.ledger = self.cache / "attempts.json"
        self.attempts = json.loads(self.ledger.read_text()) if self.ledger.exists() else []
        if (
            len(self.attempts) != len(set(self.attempts))
            or len(self.attempts) > MAX_HTTP
            or set(self.attempts) - self.allowed
        ):
            raise ValueError("Attempt ledger is invalid")

    def _fetch(self, url):
        parts = urlsplit(url)
        params = parse_qs(parts.query)
        key = sha(url.encode())
        if (
            parts.scheme != "https"
            or parts.netloc != "archive-api.open-meteo.com"
            or params.get("models") != ["era5"]
            or params.get("timezone") != ["UTC"]
            or key not in self.allowed
        ):
            raise ValueError("URL outside frozen ERA5 plan")
        path = self.cache / (key + ".json")
        raw_path = self.cache / (key + ".raw.json")
        if path.exists():
            envelope = json.loads(path.read_text())
            if (
                envelope.get("url") != url
                or not raw_path.exists()
                or sha(raw_path.read_bytes()) != envelope["sha256"]
                or json.loads(raw_path.read_bytes()) != envelope["body"]
            ):
                raise ValueError("Raw/envelope weather cache provenance differs")
            return validate_body(envelope)
        if key in self.attempts or len(self.attempts) >= MAX_HTTP:
            raise ValueError("Attempt already consumed; no retry")
        used = sum(p.stat().st_size for p in self.cache.iterdir() if p.is_file())
        remaining = MAX_CACHE_BYTES - used
        if remaining < 8192:
            raise ValueError("Cache budget exhausted")
        self.sleeper(1.0)
        self.attempts.append(key)
        self.ledger.write_text(json.dumps(self.attempts) + "\n")
        with self.opener(url, timeout=60) as response:
            raw = response.read(min(remaining, 250000) + 1)
        if len(raw) > remaining or len(raw) > 250000:
            raise ValueError("Response exceeds bounded byte limit")
        envelope = dict(
            url=url,
            sha256=sha(raw),
            fetched_at=datetime.now(UTC).isoformat(timespec="seconds"),
            body=json.loads(raw),
        )
        encoded = json.dumps(envelope, sort_keys=True).encode()
        used = sum(p.stat().st_size for p in self.cache.iterdir() if p.is_file())
        if used + len(raw) + len(encoded) > MAX_CACHE_BYTES:
            raise ValueError("Raw+envelope cache exceeds limit")
        raw_path.write_bytes(raw)
        path.write_bytes(encoded)
        return validate_body(envelope)


def existing_pairs(data_root):
    pairs = set()
    pins = []
    probe = ExplicitEra5(Path("unused-readonly-cache"))
    for folder in OLD_PILOTS:
        path = (
            Path(data_root)
            / folder
            / ("pilot.json" if folder.startswith("japan-") else "manifest.json")
        )
        raw = path.read_bytes()
        payload = json.loads(raw)
        pins.append(dict(path=str(path), sha256=sha(raw)))
        urls = {}
        for r in payload["requests"]:
            key = (r["anchor_id"], r["local_date"])
            pairs.add(key)
            lon, lat = r["reference_lon_lat"]
            url = probe._request_url(
                lat,
                lon,
                date.fromisoformat(r["request_start"]),
                date.fromisoformat(r["request_end"]),
                "hourly",
            )
            urls[url] = key
        for p in (path.parent / "cache").glob("*.json"):
            pins.append(dict(path=str(p), sha256=sha(p.read_bytes())))
            if p.name == "attempts.json" or p.name.endswith(".raw.json"):
                continue
            envelope = json.loads(p.read_text())
            if envelope["url"] not in urls:
                raise ValueError("Prior cache URL has no known lake-day identity")
            pairs.add(urls[envelope["url"]])
    return pairs, pins


def enrich(requests, provider):
    if len(requests) > MAX_PAIRS:
        raise ValueError("Pair budget exceeded")
    records = []
    error = None
    for item in requests:
        try:
            lon, lat = item["reference_lon_lat"]
            series = provider.hourly(
                lat,
                lon,
                date.fromisoformat(item["request_start"]),
                date.fromisoformat(item["request_end"]),
            )
            records.append(local_day(series, item))
            if len(records) % 10 == 0:
                print(
                    json.dumps(dict(processed=len(records), http_attempts=len(provider.attempts))),
                    flush=True,
                )
        except Exception as exc:
            error = dict(
                type=type(exc).__name__,
                http_status=getattr(exc, "code", None),
                anchor_id=item["anchor_id"],
                local_date=item["local_date"],
                remaining_stopped=True,
            )
            break
    return dict(
        records=records,
        error=error,
        planned=len(requests),
        completed=len(records),
        http_attempts=len(provider.attempts),
        complete_24h_days=sum(len(r["local_day_means"]) == 2 for r in records),
        partial_days=sum(len(r["local_day_means"]) < 2 for r in records),
    )


def load_cache(job, *, expected_manifest_sha256=None):
    """Read-only result API: verify every cached byte before returning reconstructed days."""
    job = Path(job)
    raw_manifest = (job / "manifest.json").read_bytes()
    if expected_manifest_sha256 is None:
        expected_manifest_sha256 = json.loads((HERE / "retailer_weather_v2.json").read_text())[
            "private_manifest_sha256"
        ]
    if sha(raw_manifest) != expected_manifest_sha256:
        raise ValueError("Public weather manifest pin changed")
    manifest = json.loads(raw_manifest)
    for a in manifest["cache_assets"]:
        path = Path(a["path"])
        if path.is_absolute() or ".." in path.parts:
            raise ValueError("Unsafe cache asset")
        raw = (job / "cache" / path).read_bytes()
        if len(raw) != a["bytes"] or sha(raw) != a["sha256"]:
            raise ValueError("Weather cache asset changed")
    if sha((job / "plan.json").read_bytes()) != manifest["plan_sha256"]:
        raise ValueError("Frozen weather plan changed")
    return manifest


def main(fetch=False):
    data = ROOT / "research-data"
    job = data / "retailer-weather-v2-20261130"
    job.mkdir(exist_ok=True)
    reviews, anchors, _ = recompute(ROOT, data)
    old, pins = existing_pairs(data)
    requests = plan(reviews, anchors, old)
    plan_payload = dict(
        snapshot_sha256=SNAPSHOT_SHA256,
        as_of=AS_OF.isoformat(),
        strict_date_before=(AS_OF - timedelta(days=10)).isoformat(),
        previous_readonly_pins=pins,
        requests=requests,
    )
    encoded = json.dumps(plan_payload, ensure_ascii=False, sort_keys=True).encode()
    plan_path = job / "plan.json"
    if plan_path.exists() and plan_path.read_bytes() != encoded:
        raise ValueError("Existing weather job plan changed")
    if not plan_path.exists():
        plan_path.write_bytes(encoded)
    manifest = dict(
        version="retailer-weather-v2/1",
        plan_sha256=sha(encoded),
        maximum_new_cache_bytes=MAX_CACHE_BYTES,
        maximum_http_attempts=MAX_HTTP,
        maximum_pairs=MAX_PAIRS,
        minimum_seconds_between_requests=1,
        old_ledgers_modified=False,
        quota_added=0,
        licence="CC BY 4.0",
        attribution="Open-Meteo historical API; ERA5 reanalysis by ECMWF/Copernicus C3S.",
        product_export=False,
        model="ERA5",
        nominal_grid_degrees=0.25,
        context_scope="reconstructed_JST_calendar_day_at_lake_reference_not_angler_point_or_session_clock",
        source_clock_verified=False,
        water_temperature_known=False,
        depth_context=None,
    )
    if fetch:
        stopped = job / "stopped.json"
        if stopped.exists():
            raise ValueError("Stopped job may not issue further requests")
        probe = ExplicitEra5(job / "cache")
        urls = [
            probe._request_url(
                r["reference_lon_lat"][1],
                r["reference_lon_lat"][0],
                date.fromisoformat(r["request_start"]),
                date.fromisoformat(r["request_end"]),
                "hourly",
            )
            for r in requests
        ]
        provider = HistoricEra5(job / "cache", urls)
        manifest.update(enrich(requests, provider))
        if manifest["error"]:
            stopped.write_text(json.dumps(manifest["error"]) + "\n")
        for previous_pin in pins:
            if sha(Path(previous_pin["path"]).read_bytes()) != previous_pin["sha256"]:
                raise ValueError("An older pilot cache changed during this job")
        manifest["previous_cache_pins_unchanged"] = True
        manifest["cache_assets"] = [
            dict(path=p.name, bytes=p.stat().st_size, sha256=sha(p.read_bytes()))
            for p in sorted(provider.cache.iterdir())
            if p.is_file()
        ]
        manifest["new_cache_bytes"] = sum(a["bytes"] for a in manifest["cache_assets"])
        (job / "manifest.json").write_text(
            json.dumps(manifest, ensure_ascii=False, indent=2) + "\n"
        )
        public = {k: v for k, v in manifest.items() if k != "records"}
        public["private_manifest_path"] = str((job / "manifest.json").relative_to(ROOT))
        public["private_manifest_sha256"] = sha((job / "manifest.json").read_bytes())
        (HERE / "retailer_weather_v2.json").write_text(
            json.dumps(public, ensure_ascii=False, indent=2) + "\n"
        )
    print(
        json.dumps(
            dict(
                planned=len(requests),
                completed=manifest.get("completed"),
                http_attempts=manifest.get("http_attempts"),
                new_cache_bytes=manifest.get("new_cache_bytes"),
                error=manifest.get("error"),
            )
        ),
        flush=True,
    )


if __name__ == "__main__":
    import sys

    main(fetch="--fetch" in sys.argv)
