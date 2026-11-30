"""Conservative source-weather units review; original columns never overwritten."""

from __future__ import annotations

import copy
import csv
import hashlib
import json
import math
from collections import Counter, defaultdict
from pathlib import Path

HERE = Path(__file__).resolve().parent
SOURCE_SHA = "24eb323285a19b6ecea2605f08ca2b56262f0cdb5376158d7d3a03c0ce218dcf"
ARTICLE_SHA = "aa58b3cf236c9b8fdd29ee8d2444beff2b1726a29a580a0068fd740c7d3c8de6"
# These labels directly correspond to the named metrics and units in the primary Methods.
CONVERSIONS = {
    "avg.air.temp": (
        "air_temperature",
        "K",
        lambda x: x + 273.15,
        "mean_hourly_air_temperature_aggregation_interval_not_verified",
    ),
    "avg.wind.speed": (
        "wind_speed",
        "m/s",
        lambda x: x,
        "mean_hourly_wind_speed_3m_not_10m_aggregation_interval_not_verified",
    ),
    "avg.sol.rad": (
        "solar_radiation",
        "W/m2",
        lambda x: x,
        "daily_open_fishing_hours_mean_not_24h_mean",
    ),
    "tot.precip": (
        "precipitation",
        "m",
        lambda x: x / 100,
        "total_hourly_precipitation_5min_accumulation_aggregation_interval_not_verified",
    ),
}
UNRESOLVED = {
    "baro": "published_signed_0800_1800_mb_trend_does_not_resolve_raw_nonnegative_encoding",
    "water": "water_temperature_metric_mentioned_but_column_unit_depth_site_and_sampling_time_unverified",
    "air.high": "column_unit_and_high_temperature_aggregation_unverified",
    "dir.peak.wind": "peak_column_name_not_verified_daily_resultant_vector_semantics",
    "lunar.dist": "distance_unit_unverified",
    "lunar.illum": "fraction_interpretation_not_verified_by_source_dictionary",
    "lunar.phase": "source_derived_category_retained_R_lunar_phase_paper_UTC_minus5_called_CST_inconsistency",
}


def number(value):
    if isinstance(value, bool):
        return None
    try:
        value = float(value)
    except (ValueError, TypeError):
        return None
    return value if math.isfinite(value) else None


def convert(row):
    covariates = {}
    candidates = {}
    for column, (name, unit, operation, temporal) in CONVERSIONS.items():
        value = number(row.get(column))
        if value is not None:
            converted = dict(
                value=operation(value),
                unit=unit,
                source_column=column,
                source_unit={
                    "avg.air.temp": "degC",
                    "avg.wind.speed": "m/s",
                    "avg.sol.rad": "W/m2",
                    "tot.precip": "cm",
                }[column],
                measurement_site="Noble_F_Lee_airport_about18km_from_lake",
                temporal_scope=temporal,
                mapping_basis="unambiguous_named_metric_in_primary_Methods_not_OSF_column_dictionary",
                aggregation_window_verified=False,
                article_sha256=ARTICLE_SHA,
                status="source_reported_context_not_fishing_point_measurement",
            )
            if column == "tot.precip":
                converted["status"] = "article_unit_candidate_column_mapping_requires_dictionary"
                candidates[name] = converted
            else:
                covariates[name] = converted
    return dict(
        source_columns=dict(row),
        candidate_covariates=candidates,
        reviewed_covariates=covariates,
        unresolved_columns={k: dict(raw=row.get(k), reason=v) for k, v in UNRESOLVED.items()},
        source_clock=dict(
            start=row.get("start"),
            end=row.get("end"),
            timezone_status="raw_local_clock_CST_vs_UTC_minus5_paper_discrepancy_not_resolved",
        ),
        unknown_factors_preserved=True,
        quota_added=0,
    )


def audit_rows(rows):
    output = {}
    for column in CONVERSIONS | UNRESOLVED:
        values = [number(r.get(column)) for r in rows]
        valid = [v for v in values if v is not None]
        perday = defaultdict(set)
        for r in rows:
            perday[r["date"]].add(r.get(column))
        output[column] = dict(
            present=sum(r.get(column) not in {None, ""} for r in rows),
            finite_numeric=len(valid),
            minimum=min(valid) if valid else None,
            maximum=max(valid) if valid else None,
            negative=sum(v < 0 for v in valid),
            zero=sum(v == 0 for v in valid),
            dates_with_multiple_distinct_values=sum(len(v) > 1 for v in perday.values()),
        )
    return dict(
        rows=len(rows),
        distinct_dates=len({r["date"] for r in rows}),
        factor_coverage=output,
        converted_metric_counts={
            name: sum(number(r.get(c)) is not None for r in rows)
            for c, (name, *_) in CONVERSIONS.items()
            if c != "tot.precip"
        },
        precipitation_encoding_audit={
            "positive_rows": sum((number(r.get("tot.precip")) or 0) > 0 for r in rows),
            "positive_rows_multiple_of_0_254": sum(
                (v := number(r.get("tot.precip"))) is not None
                and v > 0
                and abs(v / 0.254 - round(v / 0.254)) < 1e-6
                for r in rows
            ),
            "meaning": "Observed quantization is an encoding clue only, not proof of mm, cm or inches.",
        },
        candidate_metric_counts={
            "precipitation": sum(number(r.get("tot.precip")) is not None for r in rows)
        },
        source_bait_labels=dict(Counter(r["bait"] for r in rows)),
        source_guide_labels=dict(Counter(r["guide"] for r in rows)),
        source_lunar_labels=dict(Counter(r["lunar.phase"] for r in rows)),
        source_records_added=0,
        weather_requests=0,
        quota_added=0,
    )


def load_review(path, article_path):
    path = Path(path)
    article_path = Path(article_path)
    if hashlib.sha256(path.read_bytes()).hexdigest() != SOURCE_SHA:
        raise ValueError("Source cohort SHA changed")
    if hashlib.sha256(article_path.read_bytes()).hexdigest() != ARTICLE_SHA:
        raise ValueError("Primary methods SHA changed")
    with path.open(newline="") as f:
        rows = list(csv.DictReader(f))
    output = []
    for row in rows:
        key = hashlib.sha256(
            json.dumps(
                [row[k] for k in ("date", "party", "start", "end")],
                sort_keys=True,
                ensure_ascii=False,
                allow_nan=False,
            ).encode()
        ).hexdigest()
        output.append(dict(source_id="escanaba2021", source_unit_sha256=key, **convert(row)))
    return output, audit_rows(rows)


def attach_reviewed_context(records, csv_path, article_path):
    """Validate the entire source join before atomically adding a context-only overlay.

    ``records`` may contain other sources, but must contain every Escanaba unit
    exactly once. Neither active covariates, source weather nor readiness is changed.
    """
    overlays, source_audit = load_review(csv_path, article_path)
    indexed = {}
    for overlay in overlays:
        key = overlay["source_unit_sha256"]
        if key in indexed:
            raise ValueError("Duplicate reviewed source unit")
        if len(overlay["source_columns"]) != 35:
            raise ValueError("Expected all 35 original source columns")
        indexed[key] = overlay
    selected = [r for r in records if r.get("source_id") == "escanaba2021"]
    keys = [r.get("unit_key") for r in selected]
    if len(set(keys)) != len(keys) or set(keys) != set(indexed):
        raise ValueError("Escanaba context join must be unique and complete")
    namespace = "escanaba_source_covariates_review"
    staged = []
    for row in selected:
        context = row.get("context")
        if not isinstance(context, dict) or namespace in context:
            raise ValueError("Escanaba context cannot overwrite an existing review")
        overlay = copy.deepcopy(indexed[row["unit_key"]])
        overlay["source_csv_sha256"] = SOURCE_SHA
        overlay["primary_methods_sha256"] = ARTICLE_SHA
        updated = dict(context)
        updated[namespace] = overlay
        staged.append((row, updated))
    # All source, key, shape and destination checks have completed before mutation.
    for row, context in staged:
        row["context"] = context
    return dict(
        attached_existing_units=len(staged),
        raw_columns_per_unit=35,
        source_csv_sha256=SOURCE_SHA,
        primary_methods_sha256=ARTICLE_SHA,
        reviewed_metric_counts=source_audit["converted_metric_counts"],
        candidate_metric_counts=source_audit["candidate_metric_counts"],
        active_covariates_changed=False,
        readiness_changed=False,
        source_records_added=0,
        quota_added=0,
    )


if __name__ == "__main__":
    root = HERE.parents[1]
    raw = root / "research-data/escanaba-covariates-20261130"
    records, audit = load_review(
        root / "research-data/session-expansion/escanaba2021/incidental.csv", raw / "article.html"
    )
    (raw / "reviewed-context.json").write_text(json.dumps(records, ensure_ascii=False) + "\n")
    review = dict(
        version="escanaba-covariates/1",
        source_sha256=SOURCE_SHA,
        article_sha256=ARTICLE_SHA,
        source_url="https://osf.io/download/x6fb4/",
        article_url="https://journals.plos.org/plosone/article?id=10.1371/journal.pone.0257882",
        article_licence="CC BY",
        attribution="Shaw SL, Renik KM, Sass GG (2021), PLoS ONE 16(9):e0257882, doi:10.1371/journal.pone.0257882.",
        dataset_licence="unresolved_unchanged",
        product_export=False,
        primary_metadata_attempt=dict(
            url="https://api.osf.io/v2/nodes/kecb2/files/osfstorage/",
            http_status=401,
            retried=False,
        ),
        converted_columns=[c for c in CONVERSIONS if c != "tot.precip"],
        candidate_columns={
            "tot.precip": "article_cm_but_0.254_quantization_and_no_dictionary_column_mapping_not_verified"
        },
        unresolved_columns=UNRESOLVED,
        audit=audit,
        interpretation=[
            "No new trips, model fitting or coefficients.",
            "Do not assign source weather to actual angler point or measured water depth.",
            "Raw baro is not absolute pressure and cannot be assigned Pa or a signed change scale from this evidence.",
            "Mean air and wind values vary within source dates; no unverified daily averaging is imposed.",
            "Article prose defines metric units; an OSF column dictionary/code mapping remains unavailable.",
        ],
    )
    (HERE / "escanaba_covariates_review.json").write_text(
        json.dumps(review, ensure_ascii=False, indent=2) + "\n"
    )
    print(json.dumps(audit))
