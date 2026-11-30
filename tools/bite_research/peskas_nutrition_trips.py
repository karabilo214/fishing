"""Preserve the published Peskas landing cohort without inferring targets, zeros or rod effort."""

from __future__ import annotations

import hashlib
import math
import warnings
from collections import Counter
from datetime import date, timedelta
from pathlib import Path

SOURCE = "peskas_timor_nutrients_v14"
ASSETS = {
    "kobo_trips.rda": "bb68204178f74a3a6539fc78bf45ab218e7b98ff7f650793cbe9817aea1a1f22",
    "catch_data.rda": "553c854725192b3196fd09cc9b1dd31348ac61b8edcf3bc913ba52403149640c",
    "catch_groups.rda": "09a1650684c7d20344dd2818b418a8b0c3011b018386e281c42eeec7d739ec68",
}


def number(value):
    try:
        result = float(value)
    except (TypeError, ValueError):
        return None
    return result if math.isfinite(result) and result >= 0 else None


def source_day(value):
    """R Date stores days since1970; preserve landing date, never label fishing start."""
    value = number(value)
    if value is None or not value.is_integer():
        return None
    try:
        return (date(1970, 1, 1) + timedelta(days=value)).isoformat()
    except (OverflowError, ValueError):
        return None


def normalize(records, factory):
    seen = set()
    output = []
    for record in records:
        key = str(record["landing_id"])
        if key in seen or not key or key in {"None", "nan", "<NA>"}:
            raise ValueError("Missing or duplicated Peskas landing identifier")
        seen.add(key)
        gear = record["gear_type"]
        duration = number(record["trip_duration"])
        fishers = number(record["n_fishers"])
        weight = number(record["weight"])
        flags = [
            "small_scale_subsistence_commercial_not_recreational",
            "published_positive_nutrition_analysis_subset",
            "target_not_reported_not_inferred_from_catch",
            "source_weight_is_derived_response_not_count",
            "weight_and_effort_artifact_units_require_review",
            "trip_duration_not_measured_active_rod_effort",
            "landing_date_not_fishing_start",
            "party_not_individual_angler",
            "no_verified_zero_trip_frame",
            "not_quota_qualified",
        ]
        if not duration:
            flags.append("positive_trip_duration_unavailable")
        if not fishers:
            flags.append("positive_party_size_unavailable")
        if gear != "hand line":
            flags.append("not_handline_gear")
        context = {
            "gear_type": gear,
            "habitat": record["habitat"],
            "reporting_municipality": record["reporting_region"],
            "source_trip_duration": duration,
            "source_number_of_fishers": fishers,
            "source_derived_weight": weight,
            "duration_semantics": "Published trip duration; not active fishing time or per-person effort.",
            "weight_semantics": "Published derived weight; code uses kg but exact artifact derivation not reproduced.",
            "local_date_meaning": "Recorded landing date in source R Date; no trip-start clock.",
            "handline_candidate": gear == "hand line",
            "research_masks": {
                "handline_positive_weight_and_duration": (
                    gear == "hand line" and bool(duration) and bool(weight)
                ),
                "positive_outcomes_only": True,
                "zero_frame_unknown": True,
            },
        }
        output.append(
            factory(
                SOURCE,
                hashlib.sha256((SOURCE + ":" + key).encode()).hexdigest(),
                "fishing_landing_report",
                "Asia:Timor-Leste",
                "TL:source-municipality:" + record["reporting_region"],
                country="TL",
                local_date=source_day(record["landing_date"]),
                outcomes={"source-assemblage:derived_nutrition_weight": {"source_weight": weight}},
                target_taxa=[],
                effort=duration,
                effort_unit="source_trip_duration_scope_review_pending",
                rate_ready=False,
                flags=flags,
                context=context,
            )
        )
    return output


def load_batch(root: Path, factory):
    """Offline pinned files only; do not expand nested fish rows into independent sessions."""
    import rdata  # Optional existing research dependency; not needed for core fixture tests.

    root = Path(root)
    for name, expected in ASSETS.items():
        if hashlib.sha256((root / name).read_bytes()).hexdigest() != expected:
            raise ValueError("Pinned Peskas input checksum changed")
    with warnings.catch_warnings():
        warnings.simplefilter("ignore", UserWarning)
        frame = rdata.read_rda(root / "kobo_trips.rda")["kobo_trips"]
    rows = normalize(frame.to_dict("records"), factory)
    audit = {
        "source_landing_records": len(rows),
        "unique_landing_identifiers": len(rows),
        "handline_candidates": sum(r["context"]["handline_candidate"] for r in rows),
        "handline_positive_reported_duration": sum(
            r["context"]["handline_candidate"] and bool(r["effort"]) for r in rows
        ),
        "published_zero_derived_weight_records": sum(
            r["context"]["source_derived_weight"] == 0 for r in rows
        ),
        "gear_counts": dict(Counter(r["context"]["gear_type"] for r in rows)),
        "handline_habitats": dict(
            Counter(r["context"]["habitat"] for r in rows if r["context"]["handline_candidate"])
        ),
        "verified_zero_trip_frame": False,
        "quota_added": 0,
        "rate_ready_units": 0,
    }
    return rows, audit


def main(argv=None):
    """Quarantined screening CLI: print aggregate audit only; never write a corpus."""
    import argparse
    import json

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, required=True)
    args = parser.parse_args(argv)

    def screening_record(source, key, kind, region, waterbody, **values):
        return {"source_id": source, "kind": kind, **values}

    _, audit = load_batch(args.root, screening_record)
    print(json.dumps({"quarantined_screening_only": True, **audit}, sort_keys=True))


if __name__ == "__main__":
    main()
