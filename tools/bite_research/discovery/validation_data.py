"""Audited research responses and factor provenance for independent count validation."""

from __future__ import annotations

import json
import math
import re
import sqlite3
from collections import Counter, defaultdict
from datetime import UTC, date, datetime
from pathlib import Path

from . import datasets
from .environment import ASTRONOMY_PROVENANCE, day_length_seconds, moon_phase
from .features import FEATURES
from .group_training import CLUSTERS, convert, digest, noaa_names

GROUPS = (
    "piscivores",
    "benthic_invertebrate_feeders",
    "planktivores",
    "herbivores",
    "mixed_feeders",
)
# Codes are kept as source categories, never interpreted as fishing coordinates.
CATEGORICAL = {
    "boat",
    "bait",
    "noaa_fishing_mode",
    "noaa_gear",
    "reported_weather_label",
    "lure_size",
    "fluorescent_lure_position",
}
WATERBODY_SOURCES = {
    "turunen2026-pike-cpue",
    "turunen2022-perch-ice",
    "monk2017",
    "escanaba2021",
    "perch_fluorescence",
}


def finite(value):
    return type(value) in (float, int) and math.isfinite(value)


def waterbody(row):
    """Source study lake IDs are valid; states and unreviewed place-string hashes are not."""
    key = row["waterbody_key"]
    if row["source_id"] in WATERBODY_SOURCES and "unresolved" not in key:
        return key, "distinct_waterbody_in_source_study"
    ref = row["context"].get("reviewed_lake_reference", {})
    if (
        ref.get("anchor_id", "").startswith("JP:lake:")
        and ref.get("official_source_sha256")
        and ref.get("geometry_sha256")
    ):
        return ref["anchor_id"], "reviewed_official_lake_crosswalk"
    return None, "unresolved_waterbody"


def factors(row):
    """Return known values and provenance. Unknowns stay absent, never source zeros."""
    ctx = row["context"]
    out, provenance, rejected = {}, {}, Counter()

    def put(name, value, evidence):
        if value is not None and (name in CATEGORICAL or finite(value)):
            out[name] = str(value) if name in CATEGORICAL else float(value)
            provenance[name] = evidence

    if row.get("local_date"):
        day = date.fromisoformat(row["local_date"])
        phase = 2 * math.pi * (day.timetuple().tm_yday - 1) / 365.25
        put("season_sin", math.sin(phase), "derived_from_source_calendar_date")
        put("season_cos", math.cos(phase), "derived_from_source_calendar_date")
        noon = datetime(day.year, day.month, day.day, 12, tzinfo=UTC)
        put(
            "moon_illuminated_fraction",
            moon_phase(noon)["illuminated_fraction"],
            ASTRONOMY_PROVENANCE + "; calendar-day noon UTC approximation, not session moon",
        )
    for name, value in ctx.get("covariates", {}).items():
        feature = FEATURES.get(name)
        if not feature or value.get("unit") != feature.unit:
            rejected["unknown_feature_or_unit"] += 1
            continue
        if value.get("status") not in feature.allowed_statuses:
            rejected["disallowed_covariate_status"] += 1
            continue
        if "under review" in value.get("provenance", ""):
            rejected["semantic_mapping_under_review"] += 1
            continue
        if name not in CATEGORICAL and not finite(value.get("value")):
            rejected["nonfinite_covariate"] += 1
            continue
        put(name, value.get("value"), value.get("provenance"))
    for name, field in (
        ("noaa_fishing_mode", "source_fishing_mode_code"),
        ("noaa_gear", "source_gear_code"),
    ):
        raw = ctx.get(field)
        if row["source_id"].startswith("noaa_mrip") and raw not in (None, "", "0", "9", "99"):
            put(
                name,
                raw,
                f"source interview {field}; source code category, not mapped lake habitat",
            )
    review = ctx.get("escanaba_source_covariates_review", {})
    put("bait", review.get("source_columns", {}).get("bait"), "source CSV bait label")
    # Unverified measurement windows/column units cannot become fishing conditions.
    rejected["escanaba_aggregation_or_unit_unverified"] += (
        len(review.get("reviewed_covariates", {}))
        + len(review.get("candidate_covariates", {}))
        + len(review.get("unresolved_columns", {}))
    )
    put(
        "reported_weather_label",
        ctx.get("source_reported_weather"),
        "literal source-reported weather label, untranslated",
    )
    if row["source_id"] == "casting_staff_reports":
        put(
            "reported_weather_label",
            ctx.get("source_fields", {}).get("天気"),
            "literal source weather field, untranslated",
        )
    for name in ("lure_size", "fluorescent_lure_position"):
        put(name, ctx.get(name), "source experimental round")
    if row["source_id"] == "perch_fluorescence":
        cloud = ctx.get("cloud_cover_percent")
        if finite(cloud) and 0 <= cloud <= 100:
            put(
                "cloud_cover",
                cloud / 100,
                "source experimental round cloud percentage converted to fraction",
            )
    # A reviewed lake/day grid remains a day grid; never a fishing-point measurement.
    weather = ctx.get("reviewed_lake_weather_v2", {}).get("weather_day", {})
    geo = ctx.get("reviewed_lake_reference", {})
    if weather.get("local_date") == row.get("local_date") and weather.get("model") == "ERA5":
        for name, value in weather.get("local_day_means", {}).items():
            if value.get("hours") == 24 and name in {"air_temperature", "surface_pressure"}:
                put(
                    "lake_day_" + name,
                    value["value"],
                    "ERA5 full local calendar day at reviewed lake reference; not actual session conditions",
                )
    reference = ctx.get("reference_location", {})
    lat = reference.get("latitude")
    if not finite(lat) and geo.get("reference_lon_lat"):
        lat = geo["reference_lon_lat"][1]
    if row.get("local_date") and finite(lat):
        put(
            "day_length",
            day_length_seconds(date.fromisoformat(row["local_date"]), lat),
            ASTRONOMY_PROVENANCE + "; reviewed waterbody reference",
        )
    put(
        "session_midpoint",
        ctx.get("verified_original_session_midpoint"),
        "original analytical source start/end clocks, matched by source identity and input SHA",
    )
    depth = ctx.get("waterbody_context", {}).get("mean_depth", {})
    if depth.get("unit") == "m" and depth.get("status") == "published_historical_waterbody_mean":
        put(
            "historical_waterbody_mean_depth",
            depth.get("value"),
            str(depth.get("source")) + "; historical lake mean, never fishing-point depth",
        )
    clocks = ctx.get("reported_clock_windows", [])
    if len(clocks) == 1:
        try:
            start = sum(
                int(v) * m for v, m in zip(clocks[0]["start"].split(":"), (60, 1), strict=True)
            )
            end = sum(int(v) * m for v, m in zip(clocks[0]["end"].split(":"), (60, 1), strict=True))
            if 0 <= start < end <= 1440:
                put(
                    "session_midpoint",
                    (start + end) / 2,
                    "single source-reported local interval; no UTC inferred",
                )
        except (ValueError, KeyError):
            rejected["invalid_source_clock"] += 1
    intervals = ctx.get("clock_intervals", [])
    if len(intervals) == 1:
        interval = intervals[0]
        start, end = interval.get("start_seconds_local"), interval.get("end_seconds_local")
        if finite(start) and finite(end) and 0 <= start < end <= 86400:
            put(
                "session_midpoint",
                (start + end) / 120,
                "one source-declared local clock interval; active rod time unknown",
            )
    review = ctx.get("scope_review", {})
    if review.get("individual_closed_reported_interval_review_supported"):
        label = review.get("source_time_label", "")
        match = re.fullmatch(
            r"\s*(\d{1,2})[:：](\d{2})\s*[～〜~－–—-]\s*(\d{1,2})[:：](\d{2})\s*", label
        )
        if match:
            hour1, minute1, hour2, minute2 = map(int, match.groups())
            start, end = hour1 * 60 + minute1, hour2 * 60 + minute2
            if (
                minute1 < 60
                and minute2 < 60
                and 0 <= start < end <= 1440
                and (end - start) * 60 == review.get("reported_window_seconds")
            ):
                put(
                    "session_midpoint",
                    (start + end) / 2,
                    "manually reviewed closed interval with literal start/end matching declared window",
                )
    # End clocks lost by an older corpus adapter are not invented from duration.
    return out, provenance, dict(rejected)


def partial_response(row):
    """Only manually reviewed personal quantities aligned with explicitly ended windows."""
    ctx = row["context"]
    review = ctx.get("scope_review", {})
    target = ctx.get("target_preparation", {})
    if row["source_id"] != "casting_staff_reports" or not review.get(
        "individual_closed_reported_interval_review_supported"
    ):
        return None
    count, effort = review.get("individual_reported_count"), review.get("reported_window_seconds")
    name, group = target.get("scientific_name_candidate"), target.get("group_candidate")
    if (
        review.get("catch_scope") != "individual"
        or review.get("temporal_scope") != "explicit_ending"
        or review.get("window_alignment") != "declared_window_no_specific_conflict"
        or not finite(count)
        or count < 0
        or count != int(count)
        or not finite(effort)
        or effort <= 0
        or not name
        or group not in GROUPS
        or not target.get("evidence_urls")
        or not row.get("local_date")
    ):
        return None
    cluster = next((ctx[k] for k in CLUSTERS if ctx.get(k)), row["unit_key"])
    return {
        "id": f"{row['source_id']}:{row['unit_key']}:{name}",
        "cluster": f"{row['source_id']}:{cluster}",
        "source": row["source_id"],
        "cohort": "casting_personal_closed_interval/reported_window_hours",
        "species": f"{group}/{name}",
        "group": group,
        "date": row["local_date"],
        "waterbody": row["waterbody_key"],
        "count": count,
        "effort": effort / 3600,
    }


def ctx_angler(row):
    if row["source_id"] in {"turunen2026-pike-cpue", "turunen2022-perch-ice"}:
        value = row["context"].get("clusters", {}).get("angler")
        return f"{row['source_id']}:{value}" if value else None
    return None


def responses(row, profiles, names):
    converted, reason = convert(row, profiles, names)
    if not converted and row["source_id"] == "turunen2022-perch-ice":
        # Keep the measured species dataset without inventing its ontogenetic diet group.
        diagnostic = {
            **profiles,
            "Perca fluviatilis": {"status": "reviewed_typical_profile", "group": "unassigned_diet"},
        }
        converted, reason = convert(row, diagnostic, names)
    if not converted and (partial := partial_response(row)):
        converted, reason = [partial], "eligible_reviewed_partial_interval"
    if not converted:
        return [], reason
    values, provenance, rejected = factors(row)
    lake, basis = waterbody(row)
    for item in converted:
        item.update(
            features=values,
            feature_provenance=provenance,
            rejected_features=rejected,
            verified_waterbody=lake,
            waterbody_basis=basis,
            response_scope="published_quantity_not_verified_natural_catch"
            if "source_reported" in item["cohort"] or "casting_personal" in item["cohort"]
            else "source_species_count",
            zero_scope="reported_quantity_zero"
            if "source_reported" in item["cohort"]
            else "source_target_count_zero",
            flags=row["flags"],
            angler=ctx_angler(row),
        )
        # A fixed study day/site is shared by multiple species responses.
        if row["source_id"] == "monk2017":
            item["cluster"] = f"monk2017:{row['unit_key']}"
        if row["source_id"] == "turunen2022-perch-ice":
            item["response_scope"] = "measured_perch_count_diet_group_unassigned"
    return converted, reason


def verify_inventory(data, assets):
    seen = Counter()
    for asset in assets:
        relative = Path(asset["root"]) / asset["path"]
        if relative.is_absolute() or ".." in relative.parts:
            raise ValueError("Unsafe inventory path")
        path = Path(data) / relative
        if (
            not path.is_file()
            or path.stat().st_size != asset["bytes"]
            or digest(path) != asset["sha256"]
        ):
            raise ValueError("Source asset size or SHA differs from registered inventory")
        seen[asset["sha256"]] += 1
    return {
        "inventory_entries": len(assets),
        "verified_inventory_entries": len(assets),
        "unique_content_hashes": len(seen),
        "repeated_content_inventory_entries": sum(n - 1 for n in seen.values()),
        "checksum_mismatches": 0,
    }


def load(data):
    data = Path(data)
    path = data / "pooled-corpus/corpus.sqlite"
    audit_path = data / "pooled-corpus/audit.json"
    for suffix in ("-wal", "-journal"):
        sidecar = Path(str(path) + suffix)
        if sidecar.exists() and sidecar.stat().st_size:
            raise ValueError("Active corpus journal")
    pins = {"corpus": digest(path), "audit": digest(audit_path)}
    profile_path = Path(__file__).parents[1] / "feeding_profiles.json"
    profiles = {p["scientific_name"]: p for p in json.loads(profile_path.read_text())["profiles"]}
    names = noaa_names()
    original, missing_original = datasets.load_catalogue(data)
    original_index = {
        (source, o.source_key): (o, item["input_sha256"])
        for source, item in original.items()
        for o in item["rows"]
    }
    clock_joins = 0
    eligibility, source_stats, kinds = Counter(), defaultdict(Counter), Counter()
    cohorts, issues, covariate_rejections = defaultdict(list), Counter(), Counter()
    source_seen, response_seen, physical_clusters = set(), set(), defaultdict(set)
    with sqlite3.connect(f"file:{path.resolve()}?mode=ro", uri=True) as db:
        db.execute("PRAGMA query_only=ON")
        db.execute("BEGIN")
        inventory = json.loads(
            db.execute("SELECT payload FROM metadata WHERE key='inventory'").fetchone()[0]
        )
        verified_assets = verify_inventory(data, inventory)
        for (payload,) in db.execute("SELECT payload FROM units ORDER BY source_id, unit_key"):
            row = json.loads(payload)
            key = (row["source_id"], row["unit_key"])
            if key in source_seen:
                raise ValueError("Duplicate canonical source identity")
            source_seen.add(key)
            kinds[row["kind"]] += 1
            if row["rate_ready"] and (not finite(row["effort"]) or row["effort"] <= 0):
                issues["invalid_ready_effort"] += 1
            if row["source_id"].startswith("noaa_mrip") and row["rate_ready"]:
                ctx = row["context"]
                if (
                    ctx.get("explicit_unspecified_zero_record")
                    and ctx.get("individual_unadjusted_total") != 0
                ):
                    issues["noaa_zero_marker_without_zero_total"] += 1
            if key in original_index:
                observation, input_sha = original_index[key]
                if row["context"].get("input_sha256") != input_sha:
                    raise ValueError("Original analytical source input SHA differs")
                if (
                    observation.local_start_minute is not None
                    and observation.local_end_minute is not None
                ):
                    if (
                        observation.local_date != row["local_date"]
                        or observation.effort != row["effort"]
                    ):
                        raise ValueError("Original source date/exposure differs")
                    row["context"]["verified_original_session_midpoint"] = (
                        observation.local_start_minute + observation.local_end_minute
                    ) / 2
                    clock_joins += 1
            rows, reason = responses(row, profiles, names)
            eligibility[reason] += 1
            source_stats[row["source_id"]][reason] += 1
            for item in rows:
                if item["id"] in response_seen:
                    raise ValueError("Duplicate source-species response")
                response_seen.add(item["id"])
                physical_clusters[item["cluster"]].add(key)
                covariate_rejections.update(item["rejected_features"])
                cohorts[item["cohort"]].append(item)
    if pins != {"corpus": digest(path), "audit": digest(audit_path)}:
        raise ValueError("Corpus changed during analytical export")
    recorded = json.loads(audit_path.read_text())
    if dict(kinds) != recorded["units_by_kind"]:
        raise ValueError("Inventory unit counts differ from corpus")
    coverage = {}
    for cohort, rows in cohorts.items():
        coverage[cohort] = {
            "response_rows": len(rows),
            "source_units": len({r["id"].rsplit(":", 1)[0] for r in rows}),
            "clusters": len({r["cluster"] for r in rows}),
            "groups": dict(Counter(r["group"] for r in rows)),
            "verified_waterbodies": len(
                {r["verified_waterbody"] for r in rows if r["verified_waterbody"]}
            ),
            "rows_without_verified_waterbody": sum(r["verified_waterbody"] is None for r in rows),
            "zero_response_rows": sum(r["count"] == 0 for r in rows),
            "factors": dict(Counter(k for r in rows for k in r["features"])),
            "feature_provenance": {
                k: sorted({r["feature_provenance"][k] for r in rows if k in r["features"]})
                for k in sorted({k for r in rows for k in r["features"]})
            },
            "flags": dict(Counter(f for r in rows for f in r["flags"])),
        }
    return cohorts, {
        "snapshot_sha256": pins,
        "source_assets": verified_assets,
        "profiles_sha256": digest(profile_path),
        "scanned_units": len(source_seen),
        "inventory_counts_agree": True,
        "original_source_clock_joins": clock_joins,
        "missing_original_sources": missing_original,
        "original_source_sha256": {
            source: item["input_sha256"] for source, item in original.items()
        },
        "duplicate_source_identities": 0,
        "duplicate_source_species_responses": 0,
        "source_eligibility": {s: dict(v) for s, v in source_stats.items()},
        "eligibility": dict(eligibility),
        "issues": dict(issues),
        "covariate_rejections": dict(covariate_rejections),
        "coverage": coverage,
        "clusters_containing_multiple_source_units": sum(
            len(v) > 1 for v in physical_clusters.values()
        ),
        "response_rows_by_group": dict(
            Counter(r["group"] for rows in cohorts.values() for r in rows)
        ),
        "limitations": [
            "Exact identity deduplication only; equal catches are never assumed duplicates.",
            "Physical independence across repeat anglers is not established.",
            "Partial published quantities, full counts and exposure protocols remain separate.",
            "Unknown waterbody labels, states and sampling districts are never promoted to lakes.",
            "Species with conditional life-stage diet remain unassigned rather than guessed.",
            "Absent target count rows do not become zeros; no incomplete catch frame is silently completed.",
        ],
    }
