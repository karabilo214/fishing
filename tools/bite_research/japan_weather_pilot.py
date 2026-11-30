"""Bounded ERA5 context for four verified Japanese lake references, not fishing positions."""

from __future__ import annotations

import argparse
import hashlib
import json
from datetime import UTC, date, datetime, time, timedelta
from pathlib import Path
from zoneinfo import ZoneInfo

from .corpus_merge import ExplicitEra5
from .japan_waterbody_anchors import validate

HERE = Path(__file__).resolve().parent
JST = ZoneInfo("Asia/Tokyo")


def plan(payload):
    """Select one explicitly dated report per reviewed lake; never expand the request budget."""
    if len(payload["anchors"]) != 4:
        raise ValueError("Pilot requires exactly four reviewed anchors")
    output, ids = [], set()
    for anchor in payload["anchors"]:
        if anchor["anchor_id"] in ids:
            raise ValueError("Duplicate weather reference")
        ids.add(anchor["anchor_id"])
        report = min(
            anchor["matched_reports"], key=lambda row: (row["local_date"], row["report_id"])
        )
        day = date.fromisoformat(report["local_date"])
        start = datetime.combine(day, time(), JST).astimezone(UTC)
        end = start + timedelta(days=1)
        output.append(
            {
                "anchor_id": anchor["anchor_id"],
                "report_id": report["report_id"],
                "local_date": day.isoformat(),
                "timezone": "Asia/Tokyo",
                "start_utc": start.isoformat(),
                "end_utc_exclusive": end.isoformat(),
                "request_start": start.date().isoformat(),
                "request_end": (end - timedelta(seconds=1)).date().isoformat(),
                "reference_lon_lat": anchor["reference_lon_lat"],
                "position_uncertainty_radius_m": anchor[
                    "within_waterbody_position_uncertainty_radius_m"
                ],
                "source_asset_sha256": report["source_asset_sha256"],
            }
        )
    return output


def enrich(requests, provider):
    """Preserve hourly gaps and units; aggregate only a complete Japanese local day."""
    if len(requests) != 4 or len({r["anchor_id"] for r in requests}) != 4:
        raise ValueError("Pilot permits four distinct lake requests")
    results = []
    for item in requests:
        lon, lat = item["reference_lon_lat"]
        series = provider.hourly(
            lat,
            lon,
            date.fromisoformat(item["request_start"]),
            date.fromisoformat(item["request_end"]),
        )
        start = datetime.fromisoformat(item["start_utc"])
        end = datetime.fromisoformat(item["end_utc_exclusive"])
        hours = {}
        for stamp, values in series["hours"].items():
            moment = datetime.fromisoformat(stamp)
            if moment.tzinfo is None:
                moment = moment.replace(tzinfo=UTC)
            if start <= moment < end:
                hours[moment.astimezone(UTC).isoformat()] = values
        means = {}
        expected = {(start + timedelta(hours=h)).isoformat() for h in range(24)}
        for name, unit in (("air_temperature", "K"), ("surface_pressure", "Pa")):
            values = [v[name][0] for v in hours.values() if name in v and v[name][1] == unit]
            if set(hours) == expected and len(values) == 24:
                means[name] = {"value": sum(values) / 24, "unit": unit, "hours": 24}
        results.append(
            {
                **item,
                "hourly_grid_context_utc": hours,
                "local_day_means": means,
                "provenance": series["provenance"],
                "status": "reconstructed_grid_context_not_site_measurement",
                "temporal_scope": "Japanese local calendar day, not active fishing interval",
                "spatial_scope": "public_lake_reference_not_angler_position",
                "model": "ERA5",
                "nominal_grid_degrees": 0.25,
                "water_temperature_known": False,
                "depth_at_fishing_point_known": False,
                "quota_added": 0,
            }
        )
    return results


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=Path("research-data"))
    parser.add_argument(
        "--fetch", action="store_true", help="Allow at most four cached API requests"
    )
    args = parser.parse_args(argv)
    source = HERE / "japan_waterbody_anchors.json"
    payload = json.loads(source.read_text())
    validate(HERE.parents[1], payload, data_root=args.data)
    requests = plan(payload)
    root = args.data / "japan-weather-pilot-20261130"
    root.mkdir(parents=True, exist_ok=True)
    output = {
        "anchor_review_sha256": hashlib.sha256(source.read_bytes()).hexdigest(),
        "requests": requests,
        "maximum_requests": 4,
        "provider_documentation": "https://open-meteo.com/en/docs/historical-weather-api",
    }
    if args.fetch:
        output["records"] = enrich(requests, ExplicitEra5(root / "cache"))
    (root / "pilot.json").write_text(json.dumps(output, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps({"planned": len(requests), "enriched": len(output.get("records", []))}))


if __name__ == "__main__":
    main()
