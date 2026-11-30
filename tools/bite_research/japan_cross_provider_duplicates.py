"""Exact cross-provider metadata coincidences; candidates never prove duplicate trips."""

from __future__ import annotations

import hashlib
import itertools
import json
import math
import re
import sqlite3
import unicodedata
from collections import Counter, defaultdict
from pathlib import Path

SOURCES = {
    "ayu_personal_annual_diary",
    "gunma_personal_ayu",
    "katsuki_ayu_cached",
    "casting_staff_reports",
}


def place(value):
    """Only typographic normalization; no aliases, suffix removal or geography inference."""
    return re.sub(r"\s+", "", unicodedata.normalize("NFKC", value or ""))


def scalar(value):
    return value if type(value) in (int, float) and math.isfinite(value) else None


def clocks(context, source):
    result = []
    for v in context.get("clock_intervals", []) + context.get("reported_clock_windows", []):
        if "start_seconds_local" in v and "end_seconds_local" in v:
            start, end = v["start_seconds_local"], v["end_seconds_local"]
        elif "start" in v and "end" in v:

            def seconds(s):
                m = re.fullmatch(r"(\d{1,2}):(\d{2})", s)
                return 3600 * int(m[1]) + 60 * int(m[2]) if m else None

            start, end = seconds(v["start"]), seconds(v["end"])
        else:
            continue
        if start is not None and end is not None:
            result.append((start, end))
    if source == "casting_staff_reports":
        text = unicodedata.normalize("NFKC", context.get("source_fields", {}).get("時間", ""))
        found = re.fullmatch(r"\s*(\d{1,2}):(\d{2})\s*[-~〜～]\s*(\d{1,2}):(\d{2})\s*", text)
        if found:
            a, b, c, d = map(int, found.groups())
            result = [(a * 3600 + b * 60, c * 3600 + d * 60)]
    return tuple(result)


def metadata(row):
    source, ctx = row["source_id"], row["context"]
    if source not in SOURCES:
        return None
    if source == "casting_staff_reports":
        q = ctx.get("casting_ayu_report_window", {})
        if (
            ctx.get("source_target_label") not in {"アユ", "鮎", "鮎友釣り", "アユ友釣り"}
            or not ctx.get("reported_fishing_outing_session")
            or ctx.get("qualification_protocol")
            != "casting_ayu_source_reported_outing_quantity_per_declared_window_v1"
        ):
            return None
        location, quantity, elapsed = (
            ctx.get("source_location_label"),
            q.get("source_quantity"),
            q.get("reported_elapsed_seconds"),
        )
        target_entries = [
            v
            for v in row["outcomes"]["reported_catches"]["entries"]
            if place(v["source_taxon"]) in {"アユ", "鮎"}
        ]
        if (
            len(target_entries) != 1
            or target_entries[0]["reported_range"] is not None
            or target_entries[0]["reported_total"] != quantity
        ):
            raise ValueError("Qualified Casting Ayu quantity binding changed")
        asset = q.get("source_asset_sha256")
    elif source == "ayu_personal_annual_diary":
        location, quantity, elapsed = (
            ctx.get("source_waterbody_label"),
            ctx.get("source_reported_quantity"),
            ctx.get("reported_elapsed_seconds"),
        )
        asset = ctx.get("source_asset_sha256")
    elif source == "gunma_personal_ayu":
        location, quantity, elapsed = (
            ctx.get("source_waterbody_label"),
            ctx.get("reported_catch_count"),
            ctx.get("reported_duration_seconds"),
        )
        asset = ctx.get("source_sha256")
    else:
        location, quantity, elapsed = (
            ctx.get("source_river_label"),
            ctx.get("reported_count"),
            ctx.get("declared_elapsed_seconds"),
        )
        asset = ctx.get("source_sha256")
    if source == "katsuki_ayu_cached" and ctx.get("approximate_reported_count"):
        quantity = None
    return {
        "source_id": source,
        "unit_key": row["unit_key"],
        "date": row.get("local_date"),
        "place": place(location),
        "quantity": scalar(quantity),
        "elapsed": scalar(elapsed),
        "clocks": clocks(ctx, source),
        "source_sha256": asset,
        "quantity_basis": ctx.get(
            "quantity_basis", ctx.get("casting_ayu_report_window", {}).get("count_basis")
        ),
        "rate_ready": row.get("rate_ready", False),
    }


def audit_rows(rows, checked_cross_source_links=()):
    """Return public aggregate and private source-key references, never actor comparisons."""
    data = [m for r in rows if (m := metadata(r)) is not None]
    identifiers = [(r["source_id"], r["unit_key"]) for r in data]
    if len(set(identifiers)) != len(identifiers):
        raise ValueError("Repeated source record in audit")
    groups = defaultdict(list)
    for r in data:
        if r["date"] and r["place"] and r["quantity"] is not None:
            groups[r["date"], r["place"], r["quantity"]].append(r)
    private = []
    counts = Counter()
    for group in groups.values():
        for a, b in itertools.combinations(group, 2):
            if a["source_id"] == b["source_id"]:
                continue
            elapsed_match = (
                a["elapsed"] is not None
                and b["elapsed"] is not None
                and a["elapsed"] == b["elapsed"]
            )
            clock_match = bool(a["clocks"] and b["clocks"] and a["clocks"] == b["clocks"])
            shared_raw = bool(a["source_sha256"] and a["source_sha256"] == b["source_sha256"])
            pair = "|".join(sorted([a["source_id"], b["source_id"]]))
            counts[pair] += 1
            private.append(
                {
                    "source_keys": [
                        [a["source_id"], a["unit_key"]],
                        [b["source_id"], b["unit_key"]],
                    ],
                    "source_sha256": [a["source_sha256"], b["source_sha256"]],
                    "date_place_quantity_coincidence": True,
                    "declared_elapsed_equal": elapsed_match,
                    "reported_clocks_equal": clock_match,
                    "both_elapsed_known": a["elapsed"] is not None and b["elapsed"] is not None,
                    "both_clocks_known": bool(a["clocks"] and b["clocks"]),
                    "shared_raw_body_sha256": shared_raw,
                    "duplicate_proven": False,
                }
            )
    date_place = defaultdict(list)
    for r in data:
        if r["date"] and r["place"]:
            date_place[r["date"], r["place"]].append(r)
    quantity_disagreements = []
    for group in date_place.values():
        for a, b in itertools.combinations(group, 2):
            if a["source_id"] != b["source_id"] and (
                a["quantity"] is None or b["quantity"] is None or a["quantity"] != b["quantity"]
            ):
                quantity_disagreements.append(
                    {
                        "source_keys": [
                            [a["source_id"], a["unit_key"]],
                            [b["source_id"], b["unit_key"]],
                        ],
                        "source_sha256": [a["source_sha256"], b["source_sha256"]],
                        "reported_points": [a["quantity"], b["quantity"]],
                        "quantity_bases": [a["quantity_basis"], b["quantity_basis"]],
                        "reported_elapsed": [a["elapsed"], b["elapsed"]],
                        "reported_clocks": [a["clocks"], b["clocks"]],
                        "exact_date_place_only_not_identity_or_full_tuple_match": True,
                    }
                )
    raw_groups = defaultdict(list)
    for row in data:
        if row["source_sha256"]:
            raw_groups[row["source_sha256"]].append(row)
    shared_bodies = [
        {
            "source_keys": [[r["source_id"], r["unit_key"]] for r in group],
            "source_sha256": sha,
            "shared_raw_body_does_not_prove_duplicate_outing": True,
        }
        for sha, group in raw_groups.items()
        if len({r["source_id"] for r in group}) > 1
    ]
    available = set(identifiers)
    links = []
    for a, b in checked_cross_source_links:
        a, b = tuple(a), tuple(b)
        if a in available and b in available and a[0] != b[0]:
            links.append(
                {
                    "source_keys": [list(a), list(b)],
                    "basis": "externally_checked_cross_source_same_outing_link",
                    "not_inferred_from_actor_hash": True,
                }
            )
    by_source = {source: [r for r in data if r["source_id"] == source] for source in SOURCES}
    pair_coverage = {}
    for a, b in itertools.combinations(sorted(SOURCES), 2):
        left, right = by_source[a], by_source[b]
        pair_coverage[a + "|" + b] = {
            "exact_normalized_place_labels_in_common": len(
                {r["place"] for r in left if r["place"]} & {r["place"] for r in right if r["place"]}
            ),
            "reported_calendar_dates_in_common": len(
                {r["date"] for r in left if r["date"]} & {r["date"] for r in right if r["date"]}
            ),
            "date_exact_place_pairs_in_common": len(
                {(r["date"], r["place"]) for r in left if r["date"] and r["place"]}
                & {(r["date"], r["place"]) for r in right if r["date"] and r["place"]}
            ),
        }
    public = {
        "source_pair_coverage_not_duplicate_candidates": pair_coverage,
        "source_unit_counts": dict(Counter(r["source_id"] for r in data)),
        "rate_ready_source_unit_counts": dict(
            Counter(r["source_id"] for r in data if r["rate_ready"])
        ),
        "complete_date_place_point_rows": sum(len(g) for g in groups.values()),
        "cross_provider_date_place_quantity_pairs": len(private),
        "provider_pair_counts": dict(counts),
        "pairs_also_equal_reported_elapsed": sum(r["declared_elapsed_equal"] for r in private),
        "pairs_also_equal_reported_clocks": sum(r["reported_clocks_equal"] for r in private),
        "pairs_with_shared_raw_body_sha256": sum(r["shared_raw_body_sha256"] for r in private),
        "checked_cross_source_links": len(links),
        "cross_provider_shared_raw_body_groups": len(shared_bodies),
        "date_exact_place_quantity_disagreement_or_missing_pairs": len(quantity_disagreements),
        "actor_hashes_compared": False,
        "source_unit_counts_are_not_ecological_replicates": True,
        "coincidences_are_not_duplicate_proof": True,
        "absence_is_not_independence_proof": True,
        "quantities_may_have_different_decoy_party_basis": True,
        "http_calls": 0,
        "quota_changes": 0,
    }
    return public, {
        "metadata_coincidences": private,
        "externally_checked_links": links,
        "shared_raw_body_groups": shared_bodies,
        "date_place_only_quantity_disagreement_or_missing": quantity_disagreements,
    }


def read_snapshot(path):
    """One read transaction; reject unstable file identity instead of rebuilding/retrying."""
    path = Path(path)
    for suffix in ("-wal", "-journal"):
        sidecar = Path(str(path) + suffix)
        if sidecar.exists() and sidecar.stat().st_size:
            raise ValueError("Active SQLite journal/WAL; wait for stable snapshot")
    before = path.stat()
    sha = hashlib.sha256(path.read_bytes()).hexdigest()
    db = sqlite3.connect("file:" + str(path) + "?mode=ro", uri=True)
    try:
        db.execute("PRAGMA query_only=ON")
        db.execute("BEGIN")
        version = db.execute("PRAGMA data_version").fetchone()[0]
        rows = [
            json.loads(r[0])
            for r in db.execute(
                "select payload from units where source_id in (?,?,?,?) order by source_id,unit_key",
                tuple(sorted(SOURCES)),
            )
        ]
        if db.execute("PRAGMA data_version").fetchone()[0] != version:
            raise ValueError("SQLite snapshot changed")
        db.rollback()
    finally:
        db.close()
    after = path.stat()
    for suffix in ("-wal", "-journal"):
        sidecar = Path(str(path) + suffix)
        if sidecar.exists() and sidecar.stat().st_size:
            raise ValueError("SQLite journal/WAL appeared during audit")
    if (before.st_ino, before.st_size, before.st_mtime_ns) != (
        after.st_ino,
        after.st_size,
        after.st_mtime_ns,
    ) or hashlib.sha256(path.read_bytes()).hexdigest() != sha:
        raise ValueError("Corpus changed during audit; wait for stable snapshot")
    return rows, {
        "sqlite_sha256": sha,
        "file_bytes": before.st_size,
        "immutable_before_after_verified": True,
        "sqlite_query_only_read_transaction": True,
    }
