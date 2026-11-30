"""At most twenty ERA5 HTTP attempts; lake-day context separate from measured sessions."""

from __future__ import annotations

import hashlib
import json
import math
import urllib.request
from datetime import UTC, date, datetime, time, timedelta
from pathlib import Path
from urllib.parse import parse_qs, urlsplit
from zoneinfo import ZoneInfo

from .corpus_merge import ExplicitEra5

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
MAX_REQUESTS = 20
MAX_BYTES = 2_000_000
JST = ZoneInfo("Asia/Tokyo")


def sha(data):
    return hashlib.sha256(data).hexdigest()


def plan(overlay, anchors, previous):
    selected = overlay["weather_plan"]["selected_pairs"]
    if len(selected) > MAX_REQUESTS:
        raise ValueError("Point-date budget exceeded")
    indexed = {a["anchor_id"]: a for a in anchors["anchors"]}
    old = {(r["anchor_id"], r["local_date"]) for r in previous["requests"]}
    output = []
    seen = set()
    for item in selected:
        key = (item["anchor_id"], item["local_date"])
        if key in old or key in seen:
            raise ValueError("Repeated or previously fetched point-date")
        seen.add(key)
        anchor = indexed[key[0]]
        evidence = [
            dict(source_id=r.get("source_id"), report_id=r.get("report_id"), **e)
            for r in overlay["reports"]
            if r["status"] == "matched_waterbody_reference" and r["anchor_id"] == key[0]
            for e in r["source_instances"]
            if e["local_date"] == key[1] and e["date_status"] == "source_fishing_date_field"
        ]
        if not evidence:
            raise ValueError("Point-date lacks exact source-place/date evidence")
        start = datetime.combine(date.fromisoformat(key[1]), time(), JST).astimezone(UTC)
        end = start + timedelta(days=1)
        output.append(
            dict(
                **item,
                start_utc=start.isoformat(),
                end_utc_exclusive=end.isoformat(),
                request_start=start.date().isoformat(),
                request_end=(end - timedelta(seconds=1)).date().isoformat(),
                reference_lon_lat=anchor["reference_lon_lat"],
                uncertainty_radius_m=anchor["within_waterbody_position_uncertainty_radius_m"],
                source_evidence=evidence,
                official_anchor_sha256=anchor["source"]["sha256"],
                geometry_sha256=anchor["geometry"]["sha256"],
            )
        )
    return sorted(output, key=lambda r: (r["local_date"], r["anchor_id"]))


def local_day(series, item):
    start = datetime.fromisoformat(item["start_utc"])
    end = datetime.fromisoformat(item["end_utc_exclusive"])
    expected = {(start + timedelta(hours=h)).isoformat() for h in range(24)}
    hours = {}
    for stamp, values in series["hours"].items():
        moment = datetime.fromisoformat(stamp)
        if moment.tzinfo is None:
            moment = moment.replace(tzinfo=UTC)
        moment = moment.astimezone(UTC)
        if start <= moment < end:
            hours[moment.isoformat()] = values
    means = {}
    missing = {}
    for name, unit in [("air_temperature", "K"), ("surface_pressure", "Pa")]:
        valid = {
            stamp: v[name][0]
            for stamp, v in hours.items()
            if name in v
            and v[name][1] == unit
            and isinstance(v[name][0], (float, int))
            and math.isfinite(v[name][0])
        }
        missing[name] = len(expected - set(valid))
        if set(valid) == expected:
            means[name] = dict(value=sum(valid.values()) / 24, unit=unit, hours=24)
    return dict(
        **item,
        hourly_grid_context_utc=hours,
        local_day_means=means,
        missing_hours_by_variable=missing,
        provenance=series["provenance"],
        status="reconstructed_grid_context_not_site_measurement",
        model="ERA5",
        nominal_grid_degrees=0.25,
        timezone="Asia/Tokyo",
        temporal_scope="local_calendar_day_not_verified_actual_session_clock",
        spatial_role="public_waterbody_reference_not_angler_position",
        water_temperature_known=False,
        depth_at_fishing_point_known=False,
        quota_added=0,
    )


class BoundedEra5(ExplicitEra5):
    """Use the existing request construction/unit conversion with a persistent no-retry ledger."""

    def __init__(self, cache, opener=urllib.request.urlopen):
        super().__init__(Path(cache), opener)
        self.cache.mkdir(parents=True, exist_ok=True)
        self.ledger = self.cache / "attempts.json"
        self.attempts = json.loads(self.ledger.read_text()) if self.ledger.exists() else []

    def _fetch(self, url):
        parsed = urlsplit(url)
        params = parse_qs(parsed.query)
        if (
            parsed.scheme != "https"
            or parsed.netloc != "archive-api.open-meteo.com"
            or params.get("models") != ["era5"]
            or params.get("timezone") != ["UTC"]
        ):
            raise ValueError("Only explicit ERA5 archive UTC requests permitted")
        key = sha(url.encode())
        path = self.cache / (key + ".json")
        if path.exists():
            envelope = json.loads(path.read_text())
            raw = self.cache / (key + ".raw.json")
            if not raw.exists() or sha(raw.read_bytes()) != envelope["sha256"]:
                raise ValueError("Raw weather cache provenance changed")
            return self._checked(envelope)
        if key in self.attempts or len(self.attempts) >= MAX_REQUESTS:
            raise ValueError("Attempt already used or HTTP budget exhausted")
        used = sum(p.stat().st_size for p in self.cache.iterdir() if p.is_file())
        remaining = MAX_BYTES - used
        if remaining < 8192:
            raise ValueError("Cache byte budget exhausted")
        self.attempts.append(key)
        self.ledger.write_text(json.dumps(self.attempts) + "\n")
        with self.opener(url, timeout=60) as response:
            body = response.read(remaining + 1)
        if len(body) > remaining:
            raise ValueError("Response exceeds remaining byte budget")
        envelope = dict(
            url=url,
            sha256=sha(body),
            fetched_at=datetime.now(UTC).isoformat(timespec="seconds"),
            body=json.loads(body),
        )
        encoded = json.dumps(envelope, sort_keys=True).encode()
        used = sum(p.stat().st_size for p in self.cache.iterdir() if p.is_file())
        if used + len(body) + len(encoded) > MAX_BYTES:
            raise ValueError("Raw and envelope cache byte budget exceeded")
        (self.cache / (key + ".raw.json")).write_bytes(body)
        path.write_bytes(encoded)
        return self._checked(envelope)

    @staticmethod
    def _checked(envelope):
        units = envelope["body"].get("hourly_units", {})
        if (
            units.get("surface_pressure") != "hPa"
            or units.get("temperature_2m") != "°C"
            or envelope["body"].get("utc_offset_seconds") != 0
        ):
            raise ValueError("Unexpected archive hourly units or UTC offset")
        return envelope


def run(requests, provider):
    if len(requests) > MAX_REQUESTS:
        raise ValueError("Point-date budget exceeded")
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
        except Exception as exc:
            error = dict(
                type=type(exc).__name__,
                http_status=getattr(exc, "code", None),
                failed_anchor_id=item["anchor_id"],
                failed_local_date=item["local_date"],
                remaining_stopped=True,
            )
            break
    return dict(
        records=records, error=error, completed=len(records), planned=len(requests), quota_added=0
    )


def main(fetch=False):
    overlay_path = HERE / "cross_source_lake_matches.json"
    anchors_path = HERE / "japan_waterbody_anchors.json"
    previous_path = ROOT / "research-data/japan-weather-pilot-20261130/pilot.json"
    overlay = json.loads(overlay_path.read_text())
    anchors = json.loads(anchors_path.read_text())
    previous = json.loads(previous_path.read_text())
    if sha(anchors_path.read_bytes()) != overlay["anchors_sha256"]:
        raise ValueError("Anchor review changed")
    requests = plan(overlay, anchors, previous)
    root = ROOT / "research-data/cross-source-weather-pilot-20261130"
    root.mkdir(exist_ok=True)
    manifest = dict(
        version="cross-source-weather-pilot/1",
        overlay_sha256=sha(overlay_path.read_bytes()),
        anchors_sha256=sha(anchors_path.read_bytes()),
        previous_pilot_sha256=sha(previous_path.read_bytes()),
        requests=requests,
        planned=len(requests),
        maximum_http_attempts=MAX_REQUESTS,
        maximum_new_cache_bytes=MAX_BYTES,
        provider_documentation="https://open-meteo.com/en/docs/historical-weather-api",
        licence="CC BY 4.0",
        attribution="Weather data by Open-Meteo; ERA5 reanalysis by ECMWF/Copernicus Climate Change Service (C3S).",
        product_export=False,
    )
    if fetch:
        provider = BoundedEra5(root / "cache")
        manifest.update(run(requests, provider))
        manifest["http_attempts"] = len(provider.attempts)
        manifest["cache_assets"] = [
            dict(path=p.name, bytes=p.stat().st_size, sha256=sha(p.read_bytes()))
            for p in sorted(provider.cache.iterdir())
            if p.is_file()
        ]
        manifest["new_cache_bytes"] = sum(a["bytes"] for a in manifest["cache_assets"])
    if not fetch and (root / "manifest.json").exists():
        existing = json.loads((root / "manifest.json").read_text())
        if "records" in existing:
            manifest = existing
    if "records" in manifest:
        manifest["complete_24h_both_variable_days"] = sum(
            len(r["local_day_means"]) == 2 for r in manifest["records"]
        )
        manifest["partial_or_missing_variable_days"] = sum(
            len(r["local_day_means"]) < 2 for r in manifest["records"]
        )
    (root / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n")
    public = {k: v for k, v in manifest.items() if k not in {"records", "requests"}}
    public["private_manifest_path"] = str((root / "manifest.json").relative_to(ROOT))
    public["private_manifest_sha256"] = sha((root / "manifest.json").read_bytes())
    (HERE / "cross_source_weather_pilot.json").write_text(
        json.dumps(public, ensure_ascii=False, indent=2) + "\n"
    )
    print(
        json.dumps(
            {
                k: manifest.get(k)
                for k in ["planned", "completed", "http_attempts", "new_cache_bytes", "error"]
            }
        )
    )


if __name__ == "__main__":
    import sys

    main(fetch="--fetch" in sys.argv)
