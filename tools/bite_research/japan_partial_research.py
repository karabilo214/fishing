"""Prepare typed partial observations without training or qualifying new sessions.

One source report remains one row. Nested outcomes retain incompatible measurement
units and stages. Inputs are reviewed facts and separately SHA-checked metadata;
this module does not parse narratives, access SQLite, or infer natural captures.
"""

from __future__ import annotations

import copy
import hashlib
import json
import sqlite3
from collections import Counter
from pathlib import Path

from .japan_session_readiness import evidence_masks
from .retailer_geography_review import verified_lake

FEATURES = (
    "net_active_rod_time_measured",
    "numeric_bottom_depth_reported",
    "numeric_rig_depth_reported",
    "school_depth_reference_reported",
    "oxygen_quantified",
    "vegetation_quantified",
    "food_base_quantified",
    "transparency_quantified",
    "population_estimate_reported",
    "actual_retained_count_reported",
    "actual_released_count_reported",
    "weather_text_reported",
    "historical_weather_api_joined",
)


def _measurement(
    kind,
    value,
    actor,
    field,
    *,
    precision="exact_reported_point",
    basis=None,
    phase="source_reported_endpoint",
    unit="fish",
):
    if type(value) not in {int, float} or value < 0:
        raise ValueError("Invalid reviewed measurement")
    return {
        "response_kind": kind,
        "value": value,
        "unit": unit,
        "precision": precision,
        "actor_scope": actor,
        "count_basis": basis or kind,
        "phase": phase,
        "reviewed_fact_field": field,
        "lower_bound": None,
        "upper_bound": None,
    }


def responses(row):
    """Translate explicit reviewed fields; do not sum stages or subtract decoys."""
    result = []
    individual = row.get("individual_reported_count")
    natural = row.get("reported_natural_capture_count")
    special = row.get("outcome_measurement_kind")
    score = row.get("decoy_inclusive_personal_score")
    phase = row.get("temporal_scope") or "not_reviewed"
    if natural is not None:
        result.append(
            _measurement(
                "natural_capture",
                natural,
                "individual",
                "reported_natural_capture_count",
                phase=phase,
            )
        )
    elif individual is not None:
        kind = {
            "ending_livewell_inventory_excluding_decoys": "inventory",
            "accepted_weighing_tally": "tally",
        }.get(special, "source_reported_count")
        if score is not None and score == individual:
            kind = "decoy_inclusive"
        basis = (
            "conflicting_personal_claim"
            if row.get("catch_scope") == "individual_conflict"
            else kind
        )
        result.append(
            _measurement(
                kind,
                individual,
                "individual",
                "individual_reported_count",
                basis=basis,
                phase=phase,
            )
        )
    if score is not None and not any(r["response_kind"] == "decoy_inclusive" for r in result):
        result.append(
            _measurement(
                "decoy_inclusive",
                score,
                "individual",
                "decoy_inclusive_personal_score",
                phase=phase,
            )
        )
    for field, kind, actor, precision, unit in (
        ("party_reported_count", "party", "party", "exact_reported_point", "fish"),
        ("approximate_party_total", "party", "party", "approximate_point", "fish"),
        (
            "approximate_personal_count",
            "source_reported_count",
            "individual",
            "approximate_point",
            "fish",
        ),
        ("personal_reported_weight_kg", "weight", "individual", "exact_reported_point", "kg"),
    ):
        if row.get(field) is not None:
            result.append(
                _measurement(
                    kind, row[field], actor, field, precision=precision, unit=unit, phase=phase
                )
            )
    # Source-native totals/ranges are useful even when no participant owner is proven.
    # They are not additional sessions or a second outcome to sum with the narrative.
    if not result:
        if row.get("table_target_count") is not None:
            result.append(
                _measurement(
                    "source_reported_count",
                    row["table_target_count"],
                    "unknown",
                    "table_target_count",
                    basis="source_table_owner_unresolved",
                    phase=phase,
                )
            )
        for low, high in row.get("table_target_ranges", []):
            if low < 0 or high < low:
                raise ValueError("Invalid reported range")
            result.append(
                {
                    "response_kind": "source_reported_count",
                    "value": None,
                    "unit": "fish",
                    "precision": "reported_range",
                    "actor_scope": "unknown",
                    "count_basis": "source_table_range_owner_unresolved",
                    "phase": phase,
                    "reviewed_fact_field": "table_target_ranges",
                    "lower_bound": low,
                    "upper_bound": high,
                }
            )
    for field in (
        "reported_stage_counts",
        "current_day_natural_capture_stages",
        "explicit_narrative_capture_events",
        "zero_stage_evidence",
    ):
        for index, item in enumerate(row.get(field) or []):
            if item.get("count") is None:
                continue
            result.append(
                _measurement(
                    "stage",
                    item["count"],
                    "reviewed_stage_actor_not_rebound",
                    f"{field}[{index}].count",
                    phase=item.get("scope") or "stage_only",
                    basis=(
                        "reviewed_natural_capture_stage_not_whole_trip"
                        if field == "current_day_natural_capture_stages"
                        else "reviewed_stage_claim_not_whole_trip"
                    ),
                    unit="source_claim_count" if field == "zero_stage_evidence" else "fish",
                )
            )
    for field in ("partial_zero_count", "first_day_personal_count", "decoy_inclusive_stage_score"):
        if row.get(field) is not None:
            result.append(
                _measurement(
                    "stage",
                    row[field],
                    "reviewed_stage_actor_not_rebound",
                    field,
                    phase="stage_only",
                    basis=field,
                    unit="source_claim_count" if field == "partial_zero_count" else "fish",
                )
            )
    return result


def _split_clusters(keys, metadata, strong_links):
    parent = {key: key for key in keys}

    def find(key):
        parent.setdefault(key, key)
        if parent[key] != key:
            parent[key] = find(parent[key])
        return parent[key]

    for link in strong_links:
        if link.get("relation") not in {"checked_same_party", "checked_duplicate_report"}:
            raise ValueError("Only explicitly checked strong links may define split clusters")
        a, b = link["source_keys"]
        if a == b or not link.get("evidence_reference"):
            raise ValueError("Strong link requires two identities and evidence reference")
        for key in (a, b):
            if (
                key not in metadata
                or link["source_asset_sha256_by_key"].get(key)
                != metadata[key]["source_asset_sha256"]
            ):
                raise ValueError("Strong-link source provenance differs")
        root_a, root_b = find(a), find(b)
        parent[max(root_a, root_b)] = min(root_a, root_b)
    return {key: "checked-links:" + hashlib.sha256(find(key).encode()).hexdigest() for key in keys}


def verified_geo_context(source, corpus_record):
    """Copy only a reviewed public lake reference bound to the checked source."""
    reference = corpus_record.get("context", {}).get("reviewed_lake_reference")
    if not verified_lake(reference):
        return None
    instances = reference.get("source_instances") or [
        {
            "source_asset_sha256": reference.get("source_asset_sha256"),
            "local_date": reference.get("source_reported_local_date"),
            "source_field_sha256": reference.get("source_place_sha256"),
            "source_date_sha256": reference.get("source_date_sha256"),
        }
    ]
    if not any(
        item.get("source_asset_sha256") == source["source_asset_sha256"]
        and item.get("local_date") == source["local_date"]
        and item.get("source_field_sha256") == source["source_place_sha256"]
        and item.get("source_date_sha256")
        == hashlib.sha256(source["local_date"].encode()).hexdigest()
        for item in instances
    ):
        raise ValueError("Verified lake reference does not bind to source place/date")
    if (
        reference.get("angler_position_known") is not False
        or reference.get("depth_context") is not None
    ):
        raise ValueError("Unexpected angler position or depth in public lake reference")
    point = reference.get("reference_lon_lat")
    if (
        not isinstance(point, list)
        or len(point) != 2
        or not all(type(v) in {int, float} for v in point)
        or not -180 <= point[0] <= 180
        or not -90 <= point[1] <= 90
        or reference.get("position_uncertainty_radius_m", 0) <= 0
    ):
        raise ValueError("Invalid reviewed lake reference coordinates")
    fields = (
        "anchor_id",
        "reference_lon_lat",
        "position_uncertainty_radius_m",
        "spatial_role",
        "country_code",
        "timezone",
        "snapshot_sha256",
        "official_source_sha256",
        "geometry_sha256",
        "licence",
        "geometry_licence",
    )
    return {
        **{field: reference.get(field) for field in fields},
        "angler_position_known": False,
        "depth_context": None,
        "not_joined_to_hourly_weather": True,
    }


def _file_sha(path):
    digest = hashlib.sha256()
    with Path(path).open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def read_corpus_snapshot(path, keys):
    """Read a checkpointed stable SQLite snapshot; never mutate the corpus."""
    path = Path(path).resolve()
    if Path(str(path) + "-wal").exists() and Path(str(path) + "-wal").stat().st_size:
        raise ValueError("A checkpointed stable corpus is required, not an active WAL")
    initial = path.stat()
    before = _file_sha(path)
    db = sqlite3.connect(path.as_uri() + "?mode=ro", uri=True)
    try:
        db.execute("PRAGMA query_only=ON")
        version = db.execute("PRAGMA data_version").fetchone()[0]
        db.execute("BEGIN")
        inventory = db.execute(
            "SELECT payload FROM metadata WHERE key=?", ("inventory",)
        ).fetchone()
        if inventory is None:
            raise ValueError("Corpus inventory missing")
        records = {}
        for key in keys:
            source_id, report_id = key.split(":", 1)
            found = db.execute(
                "SELECT payload FROM units WHERE source_id=? AND unit_key=?", (source_id, report_id)
            ).fetchone()
            if found is None:
                raise ValueError("Reviewed source report missing from corpus")
            record = json.loads(found[0])
            if record["source_id"] != source_id or record["unit_key"] != report_id:
                raise ValueError("Corpus payload identity differs from indexed key")
            records[key] = record
        db.rollback()
        if db.execute("PRAGMA data_version").fetchone()[0] != version:
            raise ValueError("Corpus changed during read transaction")
    finally:
        db.close()
    final = path.stat()
    after = _file_sha(path)
    if (initial.st_ino, initial.st_size, initial.st_mtime_ns) != (
        final.st_ino,
        final.st_size,
        final.st_mtime_ns,
    ) or before != after:
        raise ValueError("Corpus snapshot changed during export")
    return records, {
        "corpus_snapshot_sha256": before,
        "corpus_bytes": initial.st_size,
        "corpus_inventory_payload_sha256": hashlib.sha256(inventory[0].encode()).hexdigest(),
        "readonly_transaction": True,
        "snapshot_before_after_equal": True,
    }


def prepare_records(
    reviewed_rows, applicability, metadata, *, strong_links=(), corpus_records=None
):
    """Return one JSON-safe row per canonical source key plus public aggregate audit.

    Metadata keys are source_id:report_id, with pinned source SHA, date, anonymous
    author hash, source clock and source location fingerprint. No legacy country
    or coordinates are copied. A verified geo adapter can be added separately.
    """
    app_rows = applicability.get("source_records", [])
    app = {r["source_id"] + ":" + r["report_id"]: r for r in app_rows}
    if len(app) != len(app_rows):
        raise ValueError("Duplicate applicability source identity")
    keys = [r["source_id"] + ":" + r["report_id"] for r in reviewed_rows]
    if len(keys) != len(set(keys)):
        raise ValueError("One source report must remain one exported row")
    clusters = _split_clusters(keys, metadata, strong_links)
    output = []
    for key, row in zip(keys, reviewed_rows, strict=True):
        source = metadata[key]
        if (
            not source.get("source_metadata_verified")
            or source["source_asset_sha256"] != row["source_asset_sha256"]
        ):
            raise ValueError("Verified pinned source metadata required")
        if row.get("local_date") not in {None, source["local_date"]}:
            raise ValueError("Source date differs from reviewed date")
        profile = app.get(key)
        if profile and (
            profile["source_asset_sha256"] != source["source_asset_sha256"]
            or profile["local_date"] != source["local_date"]
            or profile["group_candidate"] != row.get("group_candidate")
            or profile.get("profile_id") != row.get("profile_id")
        ):
            raise ValueError("Applicability review does not match pinned observation")
        masks = evidence_masks(row)
        typed = responses(row)
        personal = [
            r
            for r in typed
            if r["actor_scope"] == "individual"
            and r["unit"] == "fish"
            and r["response_kind"] not in {"stage", "decoy_inclusive"}
            and r["precision"] == "exact_reported_point"
        ]
        quantity_clock = bool(masks["existing_personal_quantity_clock_mask"] and personal)
        feature_masks = row.get("feature_masks", {})
        disposition = row.get("capture_disposition") or {}
        output.append(
            {
                **(
                    {"reviewed_phase_facts": copy.deepcopy(row["reported_phase_facts"])}
                    if "reported_phase_facts" in row
                    else {}
                ),
                "source_key": key,
                "source_id": row["source_id"],
                "report_id": row["report_id"],
                "source_asset_sha256": source["source_asset_sha256"],
                "local_date": source["local_date"],
                "author_pseudonym_hash": source.get("author_hash"),
                "source_location_fingerprint": source.get("source_location_fingerprint"),
                "split_cluster_key": clusters[key],
                "checked_peer_links": [
                    {
                        field: link[field]
                        for field in (
                            "source_keys",
                            "relation",
                            "source_asset_sha256_by_key",
                            "evidence_reference",
                        )
                    }
                    for link in strong_links
                    if key in link["source_keys"]
                ],
                "split_cluster_meaning": "Only supplied checked links are joined; singleton does not prove independence.",
                "group_candidate": row.get("group_candidate"),
                "profile_id": row.get("profile_id"),
                "primary_profile_applicability": None
                if profile is None
                else {
                    "typical_guild_profile_applicable_without_individual_stomach_sample": profile[
                        "typical_guild_profile_applicable_without_individual_stomach_sample"
                    ],
                    "constraints": profile["constraints"],
                    "habitat_evidence": profile.get("habitat_evidence"),
                    "explicit_tomozuri_in_source_target_label": profile.get(
                        "explicit_tomozuri_in_source_target_label"
                    ),
                    "post_river_recruitment_feeding_profile_applicable": profile.get(
                        "post_river_recruitment_feeding_profile_applicable"
                    ),
                    "method_is_not_inferred_from_generic_target": True,
                    "source_date_season_context": source["local_date"],
                    "individual_diet_observed": False,
                },
                "responses": typed,
                "capture_context": {
                    **{
                        field: row.get(field)
                        for field in (
                            "source_initial_decoy_purchase_count",
                            "unresolved_decoy_difference_not_subtracted",
                            "source_size_rejected_capture_count",
                            "source_competition_score_including_decoys",
                            "bites_reported_despite_zero_landed",
                            "no_bites_claim_not_equated_to_zero_catch",
                            "source_no_response_subinterval_hours",
                            "source_nonfishing_subinterval_hours_approx",
                            "target_hookup_absence_hours_reported",
                            "initial_first_capture_delay_more_than_seconds",
                            "approximate_reported_active_seconds",
                            "approximate_storm_shelter_seconds",
                        )
                    },
                    "bait_status": (row.get("bait_context") or {}).get("status"),
                    "initial_live_decoy_count": (row.get("bait_context") or {}).get(
                        "initial_live_decoy_count"
                    ),
                },
                "source_reported_table": {
                    "count": row.get("table_target_count"),
                    "ranges": row.get("table_target_ranges", []),
                    "not_an_additional_response_to_sum": True,
                },
                "exposure": {
                    "protocol": "reported_elapsed_not_net_active_rod_time",
                    "reported_elapsed_seconds": row.get("reviewed_elapsed_window_seconds")
                    or row.get("reported_window_seconds"),
                    "source_reported_elapsed_seconds": row.get("reported_window_seconds"),
                    "basis": row.get("reviewed_exposure_basis") or "source_reported_clock",
                    "net_active_rod_seconds": None,
                    "actor_alignment_blocked": masks["participant_clock_alignment_blocked"],
                    "temporal_scope": row.get("temporal_scope"),
                    "split_intervals": (row.get("split_clock_recovery") or {}).get(
                        "intervals_local_minutes"
                    ),
                    "gap_seconds_not_subtracted_implicitly": True,
                },
                "view_response_indices": {
                    "personal_count_clock": [
                        index
                        for index, response in enumerate(typed)
                        if quantity_clock and response in personal
                    ],
                    "personal_weight": [
                        index
                        for index, response in enumerate(typed)
                        if response["response_kind"] == "weight"
                    ],
                    "stage": [
                        index
                        for index, response in enumerate(typed)
                        if response["response_kind"] == "stage"
                    ],
                    "mask_requires_response_kind_precision_and_basis_stratum": True,
                },
                "view_masks": {
                    "personal_count_clock": quantity_clock,
                    "personal_closed_count_clock": quantity_clock
                    and masks["existing_closed_personal_quantity_clock_mask"],
                    "personal_bounded_count_clock": quantity_clock
                    and masks["existing_bounded_personal_quantity_clock_mask"],
                    "personal_weight": any(r["response_kind"] == "weight" for r in typed),
                    "any_stage": any(r["response_kind"] == "stage" for r in typed),
                    "party_outcome": any(r["response_kind"] == "party" for r in typed),
                },
                "nullable_feature_presence": {name: feature_masks.get(name) for name in FEATURES},
                "features": {
                    "oxygen": None,
                    "vegetation": None,
                    "food_base": None,
                    "transparency": None,
                    "population": None,
                    "source_reported_depth_claims": [
                        {k: v for k, v in claim.items() if k != "locator"}
                        for claim in row.get("reported_environmental_claims", [])
                    ],
                },
                "capture_disposition": {
                    "status": disposition.get("status", "not_reviewed"),
                    **{
                        field: disposition.get(field)
                        for field in ("retained_count", "released_count", "held_count")
                    },
                },
                "verified_geo_context": verified_geo_context(
                    source, (corpus_records or {}).get(key, {})
                ),
                "quota_added": 0,
            }
        )
    counts = Counter(r["response_kind"] for row in output for r in row["responses"])
    audit = {
        "format": "fishtactix.japan-typed-partial-research-audit/v1",
        "source_report_rows": len(output),
        "by_candidate_group": {
            group: {
                "report_rows": sum((r["group_candidate"] or "unmapped") == group for r in output),
                "primary_applicability_rows": sum(
                    (r["group_candidate"] or "unmapped") == group
                    and r["primary_profile_applicability"] is not None
                    for r in output
                ),
                "view_masks": dict(
                    Counter(
                        mask
                        for row in output
                        if (row["group_candidate"] or "unmapped") == group
                        for mask, value in row["view_masks"].items()
                        if value
                    )
                ),
            }
            for group in (
                "piscivores",
                "benthic_invertebrate_feeders",
                "planktivores",
                "herbivores",
                "mixed_feeders",
                "unmapped",
            )
        },
        "unique_source_keys": len(set(keys)),
        "response_measurements_not_sessions": sum(counts.values()),
        "source_phase_fact_items_not_session_units": sum(
            len(row.get("reviewed_phase_facts", [])) for row in output
        ),
        "response_kinds": dict(counts),
        "count_clock_rows_by_response_kind_not_poolable": dict(
            Counter(
                row["responses"][index]["response_kind"]
                for row in output
                for index in row["view_response_indices"]["personal_count_clock"]
            )
        ),
        "view_masks": dict(
            Counter(k for r in output for k, value in r["view_masks"].items() if value)
        ),
        "primary_applicability_rows": sum(
            r["primary_profile_applicability"] is not None for r in output
        ),
        "split_clusters_from_checked_links_only": len({r["split_cluster_key"] for r in output}),
        "checked_strong_links": len(strong_links),
        "verified_public_lake_context_rows": sum(
            r["verified_geo_context"] is not None for r in output
        ),
        "rules": [
            "No incompatible responses are pooled; source report identity is never expanded.",
            "Feature absence/unknown is not a zero physical value and does not discard a row.",
            "Reported elapsed is an exposure protocol, not measured net active effort.",
            "No generic rate-ready or strict-quota flag is generated.",
            "No legacy country JP or unverified geographic coordinates are copied.",
            "Source-selected reports do not establish unconditional trip/bite probability.",
        ],
        "model_calls": 0,
        "weights_changed": False,
        "quota_added": 0,
        "verified_sessions_created": 0,
    }
    return output, audit


def write_export(path, records, audit_path, audit):
    """Write private JSONL and a source-prose-free aggregate audit to explicit paths."""
    path, audit_path = Path(path), Path(audit_path)
    path.parent.mkdir(parents=True, exist_ok=True)
    audit_path.parent.mkdir(parents=True, exist_ok=True)
    payload = "".join(
        json.dumps(row, ensure_ascii=False, allow_nan=False) + "\n" for row in records
    )
    path.write_text(payload)
    path.chmod(0o600)
    audit_path.write_text(json.dumps(audit, ensure_ascii=False, indent=2, allow_nan=False) + "\n")
