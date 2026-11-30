"""Atomic context-only joins after complete offline continuation-cache recomputation."""

from __future__ import annotations

import copy
import json
from pathlib import Path

from .bunbun_continuation import safe_card as bunbun_card
from .cross_source_lake_matches import sha
from .cross_source_lake_overlay import NAMESPACE, SOURCE_IDS
from .japan_waterbody_anchors import validate as validate_anchors
from .retailer_continuation import safe_card as kishinami_card
from .retailer_lake_matches_v2 import describe, identifier

SNAPSHOT_SHA256 = "274bf4f27f003c945ab0569546c91855f3b9f641ef4199db35d87c758cf2079c"
SELECTION_SHA256 = "ad9b9a880e9bddba017722ea618f90870b2870c09cc10adee85f0915f71a1a96"


def resolve(root, data_root, recorded):
    path = Path(recorded)
    if path.is_absolute() or ".." in path.parts or not path.parts:
        raise ValueError("Unsafe source pin path")
    if path.parts[0] == "research-data":
        return data_root.joinpath(*path.parts[1:])
    if path.parts[:2] == ("tools", "bite_research"):
        return root / path
    raise ValueError("Unexpected pinned path scope")


def checked(root, data_root, recorded, expected):
    raw = resolve(root, data_root, recorded).read_bytes()
    if sha(raw) != expected:
        raise ValueError("Pinned metadata or source bytes changed")
    return raw


def recompute(root, data_root):
    """Use existing safe-card and independent-field parsers with remapped read-only pins.

    Mirrors load_job_cache validation while resolving *all* research-data ancestors
    against data_root, without global patches, cwd changes, writes or symlinks.
    """
    raw = checked(
        root, data_root, "tools/bite_research/retailer_lake_matches_v2.json", SNAPSHOT_SHA256
    )
    snapshot = json.loads(raw)
    chosen = json.loads(
        checked(
            root,
            data_root,
            "tools/bite_research/retailer_lake_matches_v2_selection.json",
            SELECTION_SHA256,
        )
    )
    if chosen != snapshot["selection"]:
        raise ValueError("V2 selection differs from snapshot")
    checked(
        root,
        data_root,
        "tools/bite_research/cross_source_lake_matches.json",
        snapshot["v1_snapshot_sha256"],
    )
    checked(
        root,
        data_root,
        "tools/bite_research/cross_source_lake_matches.py",
        snapshot["v1_matcher_sha256"],
    )
    anchors = json.loads(
        checked(
            root,
            data_root,
            "tools/bite_research/japan_waterbody_anchors.json",
            snapshot["anchors_sha256"],
        )
    )
    validate_anchors(root, anchors, data_root=data_root)
    terms = (data_root / "japan-waterbody-review-20261130/gsi-terms.html").read_bytes()
    if any(sha(terms) != a["source"]["licence_asset_sha256"] for a in anchors["anchors"]):
        raise ValueError("GSI terms changed")
    for pin in chosen["base_export_pins"]:
        checked(root, data_root, pin["path"], pin["sha256"])
    expected = {(r["source_id"], r["report_id"]): r for r in snapshot["reports"]}
    if len(expected) != len(snapshot["reports"]):
        raise ValueError("Duplicate frozen report identity")
    selected = {(r["source_id"], r["report_id"]): r for r in chosen["selected"]}
    if len(selected) != len(chosen["selected"]) or set(selected) != set(expected):
        raise ValueError("Frozen selection incomplete or duplicated")
    found = {}
    asset_count = 0
    for pin in chosen["pins"]:
        folder = pin["job"]
        base = data_root / folder
        manifest = json.loads(
            checked(root, data_root, pin["manifest_path"], pin["manifest_sha256"])
        )
        for output in manifest["private_outputs"].values():
            checked(root, data_root, output["path"], output["sha256"])
        plan_raw = checked(
            root,
            data_root,
            manifest["lineage"]["continuation_plan"],
            manifest["lineage"]["continuation_plan_sha256"],
        )
        plan = json.loads(plan_raw)
        for ancestor in plan["ancestor_pins"]:
            checked(root, data_root, ancestor["path"], ancestor["sha256"])
        if "input_plan" in plan:
            checked(root, data_root, plan["input_plan"], plan["input_plan_sha256"])
        state = json.loads((base / "collector-state.json").read_text())
        if state["continuation_plan_sha256"] != sha(plan_raw):
            raise ValueError("State/plan changed")
        cards_raw = checked(
            root,
            data_root,
            "research-data/" + folder + "/candidate-cards.json",
            pin["candidate_export_sha256"],
        )
        source = (
            "kishinami"
            if manifest["source_id"] == "kishinami_targets"
            else "bunbun"
            if manifest["source_id"] == "bunbun_targets"
            else None
        )
        if source is None:
            raise ValueError("Unexpected continuation source")
        categories = {
            r["url"]: r["category" if source == "kishinami" else "discovered_category"]
            for r in plan["queue"]
        }
        public_assets = {a["url"]: a for a in manifest["source_assets"]}
        if public_assets != state["assets"]:
            raise ValueError("Public asset inventory differs from cache state")
        raw_by_url = {}
        for url, asset in state["assets"].items():
            path = Path(asset["path"])
            if path.is_absolute() or ".." in path.parts:
                raise ValueError("Unsafe cached asset path")
            body = (base / path).read_bytes()
            if sha(body) != asset["sha256"] or len(body) != asset["bytes"]:
                raise ValueError("Cached raw asset changed")
            raw_by_url[url] = body
            asset_count += 1
        cards = []
        for url, stored in state["cards"].items():
            body = raw_by_url[url]
            card = (kishinami_card if source == "kishinami" else bunbun_card)(body, url)
            if source == "kishinami":
                card.update(
                    discovered_group=categories[url],
                    ancestor_plan_sha256=state["continuation_plan_sha256"],
                )
            else:
                card.update(
                    discovered_category=categories[url],
                    discovered_categories=[categories[url]],
                    reused_seed_snapshot=False,
                )
            if card != stored:
                raise ValueError("Recomputed card differs from cache state")
            cards.append(card)
            key = (source, identifier(source, url))
            selection = selected[key]
            asset = state["assets"][url]
            row = dict(
                **selection,
                source_asset_path="research-data/" + folder + "/" + asset["path"],
                **describe(source, body, anchors["anchors"]),
            )
            if row != expected[key] or key in found:
                raise ValueError("Recomputed geography differs from frozen v2 row")
            found[key] = row
        if cards != json.loads(cards_raw):
            raise ValueError("Candidate export differs from recomputation")
        audit = json.loads((base / "candidate-audit.json").read_text())
        if audit["new_html"] != state["new_html"] or audit["new_bytes"] != state["new_bytes"]:
            raise ValueError("Cache counters differ")
    if set(found) != set(expected):
        raise ValueError("Not every selected v2 card was recovered")
    return list(found.values()), anchors, asset_count


def stage(records, reviews, anchors):
    """Validate the complete destination join and stage new contexts without mutating."""
    index = {}
    for row in records:
        if row.get("source_id") in SOURCE_IDS.values():
            key = (row["source_id"], row["unit_key"])
            if key in index:
                raise ValueError("Duplicate destination report")
            index[key] = row
    anchor_index = {a["anchor_id"]: a for a in anchors["anchors"]}
    seen = set()
    staged = []
    for review in reviews:
        if not review["use_masks"]["reviewed_lake_reference"]:
            continue
        key = (SOURCE_IDS[review["source_id"]], review["report_id"])
        if key in seen or key not in index:
            raise ValueError("Missing or duplicate v2 destination")
        seen.add(key)
        row = index[key]
        context = row.get("context")
        if not isinstance(context, dict) or NAMESPACE in context:
            raise ValueError("Existing lake reference cannot be overwritten")
        if row.get("local_date") is not None and row["local_date"] != review["local_date"]:
            raise ValueError("Destination/source date differs")
        anchor = anchor_index[review["spatial_match"]["anchor_id"]]
        reference = dict(
            anchor_id=anchor["anchor_id"],
            reference_lon_lat=copy.deepcopy(anchor["reference_lon_lat"]),
            position_uncertainty_radius_m=anchor["within_waterbody_position_uncertainty_radius_m"],
            spatial_role="lake_reference_not_angler_position",
            country_code="JP",
            timezone="Asia/Tokyo",
            depth_context=None,
            angler_position_known=False,
            weather_eligible=review["use_masks"]["calendar_day_weather"],
            date_status=review["date_status"],
            source_reported_local_date=review["local_date"],
            source_id=row["source_id"],
            report_id=review["report_id"],
            source_asset_path=review["source_asset_path"],
            source_asset_sha256=review["source_asset_sha256"],
            source_place_sha256=review["source_place_sha256"],
            source_date_sha256=review["source_date_sha256"],
            source_field_locators=copy.deepcopy(review["source_field_locators"]),
            recovered_independent_place_and_date=review["recovered_independent_place_and_date"],
            snapshot_sha256=SNAPSHOT_SHA256,
            official_source_sha256=anchor["source"]["sha256"],
            geometry_sha256=anchor["geometry"]["sha256"],
            licence=anchor["source"].get("licence"),
            geometry_licence=anchor["geometry"].get("licence"),
        )
        staged.append((row, {**context, NAMESPACE: reference}))
    return staged


def attach(records, root, data_root=None):
    root = Path(root)
    data_root = Path(data_root) if data_root is not None else root / "research-data"
    reviews, anchors, assets = recompute(root, data_root)
    staged = stage(records, reviews, anchors)
    if len(staged) != 124:
        raise ValueError("Expected all 124 frozen v2 spatial references")
    for row, context in staged:
        row["context"] = context
    return dict(
        attached_existing_reports=len(staged),
        verified_source_cards=len(reviews),
        partial_recoveries_verified=sum(r["recovered_independent_place_and_date"] for r in reviews),
        verified_raw_assets=assets,
        weather_eligible_reports=sum(c[NAMESPACE]["weather_eligible"] for _, c in staged),
        matched_recovered_fields=sum(
            c[NAMESPACE]["recovered_independent_place_and_date"] for _, c in staged
        ),
        active_covariates_changed=False,
        existing_dates_changed=False,
        quota_added=0,
        new_network_requests=0,
    )
