"""Atomically join pinned lake-day weather to existing, independently verified report refs."""

from __future__ import annotations

import copy
import json
from pathlib import Path

from .cross_source_lake_matches import sha
from .cross_source_lake_overlay import SOURCE_IDS
from .retailer_lake_overlay_v2 import SNAPSHOT_SHA256 as GEO_SNAPSHOT_SHA256
from .retailer_weather_v2 import load_cache

NAMESPACE = "reviewed_lake_weather_v2"
WEATHER_MANIFEST_SHA256 = "2a29dbdc15b117e9f40edf699dd95b9a46730db3a0c16323c2d49b8c1f0b8841"


def stage_weather(records, manifest, manifest_sha256):
    index = {}
    for row in records:
        if row.get("source_id") in SOURCE_IDS.values():
            key = (row["source_id"], row["unit_key"])
            if key in index:
                raise ValueError("Duplicate weather destination report")
            index[key] = row
    seen = set()
    staged = []
    fallbacks = 0
    for day in manifest["records"]:
        for evidence in day["source_evidence"]:
            source = SOURCE_IDS.get(evidence["source_id"])
            key = (source, evidence["report_id"])
            if source is None or key in seen or key not in index:
                raise ValueError("Missing or duplicate weather source/destination join")
            seen.add(key)
            row = index[key]
            context = row.get("context")
            if not isinstance(context, dict) or NAMESPACE in context:
                raise ValueError("Existing weather review cannot be overwritten")
            ref = context.get("reviewed_lake_reference")
            if not isinstance(ref, dict) or ref.get("snapshot_sha256") != GEO_SNAPSHOT_SHA256:
                raise ValueError("Weather requires verified v2 source geography")
            if (
                ref.get("weather_eligible") is not True
                or ref.get("date_status") != "source_fishing_date_field"
            ):
                raise ValueError("Source calendar is not eligible for day weather")
            if ref.get("source_id") != source or ref.get("report_id") != evidence["report_id"]:
                raise ValueError("Geographic source identity differs")
            for field in [
                "source_asset_path",
                "source_asset_sha256",
                "source_place_sha256",
                "source_date_sha256",
            ]:
                if ref.get(field) != evidence[field]:
                    raise ValueError("Weather/source/geographic evidence SHA or field join differs")
            if ref.get("source_reported_local_date") != day["local_date"]:
                raise ValueError("Weather day differs from reviewed source day")
            if row.get("local_date") is None:
                if ref.get("recovered_independent_place_and_date") is not True:
                    raise ValueError("Missing top date requires separately recovered source date")
                fallbacks += 1
            elif row["local_date"] != day["local_date"]:
                raise ValueError("Top-level date conflicts with weather source date")
            equalities = {
                "anchor_id": "anchor_id",
                "reference_lon_lat": "reference_lon_lat",
                "position_uncertainty_radius_m": "uncertainty_radius_m",
                "official_source_sha256": "official_anchor_sha256",
                "geometry_sha256": "geometry_sha256",
            }
            if any(ref.get(k) != day[v] for k, v in equalities.items()):
                raise ValueError("Weather lake anchor differs from geographic review")
            if (
                ref.get("country_code") != "JP"
                or ref.get("timezone") != "Asia/Tokyo"
                or ref.get("depth_context") is not None
                or ref.get("angler_position_known") is not False
            ):
                raise ValueError("Reference geography scope is not proven")
            if (
                day["timezone"] != "Asia/Tokyo"
                or day["model"] != "ERA5"
                or day["nominal_grid_degrees"] != 0.25
            ):
                raise ValueError("Unexpected weather reconstruction scope")
            weather = copy.deepcopy(day)
            weather["source_evidence"] = [copy.deepcopy(evidence)]
            overlay = dict(
                source_weather_manifest_sha256=manifest_sha256,
                source_weather_plan_sha256=manifest["plan_sha256"],
                weather_day=weather,
                spatial_role="lake_reference_not_angler_position",
                depth_context=None,
                actual_session_clock_verified=False,
                active_covariates_changed=False,
                quota_added=0,
            )
            staged.append((row, {**context, NAMESPACE: overlay}))
    return staged, fallbacks


def attach_weather(records, job):
    """Require all 108 exact joins before adding any context; never fill top-level dates."""
    job = Path(job)
    manifest = load_cache(job, expected_manifest_sha256=WEATHER_MANIFEST_SHA256)
    raw_manifest = (job / "manifest.json").read_bytes()
    if sha(raw_manifest) != WEATHER_MANIFEST_SHA256 or json.loads(raw_manifest) != manifest:
        raise ValueError("Manifest changed during read-only validation")
    staged, fallbacks = stage_weather(records, manifest, sha(raw_manifest))
    if len(staged) != 108:
        raise ValueError("Expected all 108 frozen source report weather joins")
    for row, context in staged:
        row["context"] = context
    return dict(
        attached_existing_reports=len(staged),
        source_weather_days=len(manifest["records"]),
        source_date_fallbacks_without_filling_top_date=fallbacks,
        actual_session_clocks_inferred=0,
        active_covariates_changed=False,
        existing_dates_changed=False,
        quota_added=0,
        new_network_requests=0,
    )
