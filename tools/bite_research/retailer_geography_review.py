"""Atomic record-only geography correction; retailer origin is not trip country."""

from __future__ import annotations

from collections import Counter

CASTING = "casting_staff_reports"
SOURCES = {CASTING, "kishinami_target_reports", "bunbun_target_reports"}
NAMESPACE = "retailer_geography_review"
VERIFIED_SNAPSHOTS = frozenset(
    {
        "12ee14b13800f955315a405a5c0d49cc6a39f855c0605b64675bff023a1de50f",
        "274bf4f27f003c945ab0569546c91855f3b9f641ef4199db35d87c758cf2079c",
    }
)


def verified_lake(reference):
    """Trust only the exact context contract produced by reviewed lake overlays."""
    return isinstance(reference, dict) and (
        isinstance(reference.get("snapshot_sha256"), str)
        and reference.get("snapshot_sha256") in VERIFIED_SNAPSHOTS
        and reference.get("country_code") == "JP"
        and reference.get("spatial_role") == "lake_reference_not_angler_position"
    )


def apply(records):
    """Stage all conflicts before mutating country/region and a separate context note.

    No source I/O, reverse geocoding or inference from coordinates/date is performed.
    Existing precise positions, lake contexts, fields, dates, effort and quota stay intact.
    Kishinami/Bunbun manual seed countries without a verified lake context are untouched.
    """
    pending, counts = [], Counter()
    for row in records:
        source = row.get("source_id")
        if source not in SOURCES:
            continue
        context = row.get("context", {})
        if not isinstance(context, dict):
            raise ValueError("Retailer context must preserve its source provenance dictionary")
        reference = context.get("reviewed_lake_reference")
        country = row.get("country")
        if verified_lake(reference):
            if country not in (None, "JP"):
                raise ValueError("Explicit non-JP fishing country conflicts with reviewed JP lake")
            new_country, region = "JP", "Eurasia"
            review = {
                "status": "verified_lake_country",
                "country_code": "JP",
                "basis": "reviewed_lake_reference",
                "snapshot_sha256": reference["snapshot_sha256"],
                "spatial_role": "lake_reference_not_angler_position",
                "country_evidence_independent_of_calendar_date": True,
                "calendar_date_conflict_resolved": False,
                "angler_position_inferred": False,
            }
            if source == CASTING:
                review["archive_origin"] = archive_origin()
        elif source == CASTING and country in (None, "JP"):
            new_country, region = None, "Unresolved"
            review = {
                "status": "unresolved_fishing_country_archive_origin_only",
                "country_code": None,
                "basis": "site_archive_does_not_establish_trip_geography",
                "archive_origin": archive_origin(),
                "angler_position_inferred": False,
            }
        else:
            # Explicit foreign countries and unreviewed manual seed countries survive.
            continue
        if NAMESPACE in context and context[NAMESPACE] != review:
            raise ValueError("Existing retailer geography review cannot be overwritten")
        counts[review["status"]] += 1
        counts[source + ":" + review["status"]] += 1
        if country != new_country:
            counts["country_fields_changed"] += 1
        if row.get("region") != region:
            counts["region_fields_changed"] += 1
        if country != new_country or row.get("region") != region or NAMESPACE not in context:
            pending.append((row, new_country, region, {**context, NAMESPACE: review}))
    for row, country, region, context in pending:
        row["country"], row["region"], row["context"] = country, region, context
    return {
        "records_changed": len(pending),
        "country_fields_changed": counts["country_fields_changed"],
        "region_fields_changed": counts["region_fields_changed"],
        "verified_lake_country_records": counts["verified_lake_country"],
        "masked_archive_only_casting_records": counts[
            "unresolved_fishing_country_archive_origin_only"
        ],
        "by_source_and_status": {key: counts[key] for key in sorted(counts) if ":" in key},
        "source_records_added": 0,
        "positions_changed": False,
        "dates_or_effort_changed": False,
        "quota_added": 0,
    }


def archive_origin():
    """Publisher geography remains provenance, never fishing-country evidence."""
    return {
        "country_code": "JP",
        "region": "Eurasia",
        "role": "archive_origin_not_fishing_country",
        "not_fishing_country": True,
    }
