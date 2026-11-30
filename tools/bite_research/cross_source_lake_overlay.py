"""Reverify frozen source joins before adding a context-only public lake reference."""

from __future__ import annotations

import copy
import json
import re
from pathlib import Path

from .bunbun_targets import fields as bunbun_fields
from .cross_source_lake_matches import date_status, match_place, parse_date, sha
from .japan_reports import reports
from .japan_waterbody_anchors import validate as validate_anchors
from .kishinami_targets import fields as kishinami_fields

SNAPSHOT_SHA256 = "12ee14b13800f955315a405a5c0d49cc6a39f855c0605b64675bff023a1de50f"
SOURCE_IDS = {
    "casting": "casting_staff_reports",
    "kishinami": "kishinami_target_reports",
    "bunbun": "bunbun_target_reports",
}
NAMESPACE = "reviewed_lake_reference"
SOURCE_MANIFEST_SHA256 = {
    "japan_report_sources.json": "d36eb1e6317cabe3e66106711a1aaf8bdd28a6f25d5299107ec233c79c11ff39",
    "kishinami_candidate_snapshot_20261130.json": "db8bd0a177f9b373721126539677895caae48c41c7b111b21cf6a090eb28b95a",
    "plank_herb_new_sources_20261130.json": "7f48c85b9a478d265a58940dcdfc9dca0c3b3f8c6532c2dd8f765fca45c119d2",
    "bunbun_candidate_snapshot_20261130.json": "dca1791054a9a774f43581494a1ea932df7e849f6fac8424413e557d152eabc3",
    "retailer_target_pilot_20261130.json": "cffe7aae6e09e8d6ae523430a82d0875dbbc7c7477b96af124c367f73670291d",
}


def raw_path(data_root, recorded):
    path = Path(recorded)
    if (
        path.is_absolute()
        or ".." in path.parts
        or not path.parts
        or path.parts[0] != "research-data"
    ):
        raise ValueError("Unsafe recorded source data path")
    return Path(data_root).joinpath(*path.parts[1:])


def checked_join(raw, source, identifier, evidence, anchors, expected):
    if sha(raw) != evidence["source_asset_sha256"]:
        raise ValueError("Source asset SHA changed")
    if source == "casting":
        matches = [r for r in reports(raw.decode("utf8")) if r["report_id"] == identifier]
        if len(matches) != 1:
            raise ValueError("Source report identity missing or duplicated")
        row = matches[0]
        place = row["source_fields"].get("釣り場など", "")
        day = row["local_date"]
        label = "釣り場など"
        date_sha = sha((day or "").encode())
        temporal = "source_fishing_date_field" if day else "date_missing_or_unparsed"
    elif source in {"kishinami", "bunbun"}:
        fields = (kishinami_fields if source == "kishinami" else bunbun_fields)(raw)
        # The card identity is proven by its trusted source URL in the inventory below.
        place = fields.get("場所", "")
        label = "場所"
        source_date = fields.get("釣行日") or ""
        day = parse_date(source_date)
        date_sha = sha(source_date.encode())
        temporal = date_status(source_date)
    else:
        raise ValueError("Unexpected source alias")
    if (
        evidence["source_fishing_place_field"] != label
        or sha(place.encode()) != evidence["source_field_sha256"]
    ):
        raise ValueError("Source fishing-place field changed")
    if (
        day != evidence["local_date"]
        or date_sha != evidence["source_date_sha256"]
        or temporal != evidence["date_status"]
    ):
        raise ValueError("Source date meaning or value changed")
    if temporal != "source_fishing_date_field":
        raise ValueError("Calendar-conflicting or unknown date cannot be enriched")
    actual = match_place(place, anchors)
    for key, value in actual.items():
        if expected.get(key) != value:
            raise ValueError("Lake reference differs from rechecked source field")
    if actual["status"] != "matched_waterbody_reference":
        raise ValueError("Source is no longer an exact lake match")
    return day


def source_inventory(repo_root):
    """Trust source IDs only where the pinned source URL declares this exact card/report."""
    folder = Path(repo_root) / "tools/bite_research"
    out = {}
    manifests = [
        ("casting", "japan_report_sources.json", "japan-reports-20261130", "assets"),
        (
            "kishinami",
            "kishinami_candidate_snapshot_20261130.json",
            "kishinami-expansion-20261130",
            "source_assets",
        ),
        ("kishinami", "plank_herb_new_sources_20261130.json", "plank-herb-new-20261130", "assets"),
        (
            "bunbun",
            "bunbun_candidate_snapshot_20261130.json",
            "bunbun-expansion-20261130",
            "source_assets",
        ),
        ("bunbun", "retailer_target_pilot_20261130.json", "bunbun-pilot-20261130", "bunbun_pilot"),
    ]
    for source, name, root, key in manifests:
        raw = (folder / name).read_bytes()
        if sha(raw) != SOURCE_MANIFEST_SHA256[name]:
            raise ValueError("Source URL inventory changed")
        payload = json.loads(raw)
        assets = payload[key]
        if key == "bunbun_pilot":
            assets = assets["assets"]
        for a in assets:
            path = "research-data/" + root + "/" + a["path"]
            out[(source, path, a["sha256"])] = a["url"]
    return out


def attach(records, repo_root, data_root=None):
    """Attach all 1,021 frozen lake matches; validate every job before mutating records.

    Coordinates, country and timezone are scoped to the new context. Existing
    positions, geography, covariates, dates, waterbody keys and quotas are untouched.
    """
    repo_root = Path(repo_root)
    data_root = Path(data_root) if data_root is not None else repo_root / "research-data"
    path = repo_root / "tools/bite_research/cross_source_lake_matches.json"
    raw = path.read_bytes()
    if sha(raw) != SNAPSHOT_SHA256:
        raise ValueError("Public lake-match snapshot changed")
    snapshot = json.loads(raw)
    anchor_path = repo_root / "tools/bite_research/japan_waterbody_anchors.json"
    raw_anchors = anchor_path.read_bytes()
    if sha(raw_anchors) != snapshot["anchors_sha256"]:
        raise ValueError("Lake-anchor snapshot changed")
    payload = json.loads(raw_anchors)
    validate_anchors(repo_root, payload, data_root=data_root)
    anchors = payload["anchors"]
    terms = raw_path(
        data_root, "research-data/japan-waterbody-review-20261130/gsi-terms.html"
    ).read_bytes()
    if any(sha(terms) != a["source"]["licence_asset_sha256"] for a in anchors):
        raise ValueError("Official GSI terms source changed")
    by_anchor = {a["anchor_id"]: a for a in anchors}
    inventory = source_inventory(repo_root)
    index = {}
    for row in records:
        if row.get("source_id") in SOURCE_IDS.values():
            key = (row["source_id"], row["unit_key"])
            if key in index:
                raise ValueError("Duplicate destination report identity")
            index[key] = row
    matches = [r for r in snapshot["reports"] if r["status"] == "matched_waterbody_reference"]
    if len(matches) != snapshot["audit"]["by_status"]["matched_waterbody_reference"]:
        raise ValueError("Frozen match count differs from audit")
    seen = set()
    cache = {}
    staged = []
    for match in matches:
        source = match["source_id"]
        identifier = match["report_id"]
        key = (SOURCE_IDS[source], identifier)
        if key in seen or key not in index:
            raise ValueError("Missing or duplicate destination lake report")
        seen.add(key)
        row = index[key]
        context = row.get("context")
        if not isinstance(context, dict) or NAMESPACE in context:
            raise ValueError("Existing lake review cannot be overwritten")
        anchor = by_anchor[match["anchor_id"]]
        if not match["source_instances"]:
            raise ValueError("Lake match lacks source evidence")
        for evidence in match["source_instances"]:
            path = evidence["source_asset_path"]
            identity = (source, path, evidence["source_asset_sha256"])
            url = inventory.get(identity)
            if url is None:
                raise ValueError("Source evidence missing from original inventory")
            if source != "casting":
                pattern = r"/result/result-(\d+)/" if source == "kishinami" else r"/fishing/(\d+)/"
                card = re.search(pattern, url)
                if card is None or card[1] != identifier:
                    raise ValueError("Card URL does not identify reviewed report")
            if path not in cache:
                cache[path] = raw_path(data_root, path).read_bytes()
            day = checked_join(cache[path], source, identifier, evidence, anchors, match)
            if row.get("local_date") is not None and row["local_date"] != day:
                raise ValueError("Destination date conflicts with source date")
        ref = dict(
            anchor_id=anchor["anchor_id"],
            reference_lon_lat=copy.deepcopy(anchor["reference_lon_lat"]),
            position_uncertainty_radius_m=anchor["within_waterbody_position_uncertainty_radius_m"],
            spatial_role="lake_reference_not_angler_position",
            country_code="JP",
            timezone="Asia/Tokyo",
            depth_context=None,
            angler_position_known=False,
            source_instances=copy.deepcopy(match["source_instances"]),
            snapshot_sha256=SNAPSHOT_SHA256,
            anchors_sha256=snapshot["anchors_sha256"],
            official_source_sha256=anchor["source"]["sha256"],
            geometry_sha256=anchor["geometry"]["sha256"],
            licence=anchor["source"]["licence"],
            geometry_licence=anchor["geometry"]["licence"],
        )
        staged.append((row, {**context, NAMESPACE: ref}))
    for row, context in staged:
        row["context"] = context
    return dict(
        attached_existing_reports=len(staged),
        source_assets_verified=len(cache),
        active_covariates_changed=False,
        existing_positions_changed=False,
        source_records_added=0,
        quota_added=0,
    )
