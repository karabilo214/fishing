"""Offline continuation-only lake queue; recover unrelated repeated labels independently."""

from __future__ import annotations

import json
import re
from collections import Counter
from pathlib import Path

from .bunbun_continuation import load_job_cache as load_bunbun
from .bunbun_targets import FIELD_LABELS, plain
from .cross_source_lake_matches import date_status, match_place, parse_date, sha
from .japan_waterbody_anchors import validate as validate_anchors
from .kishinami_partial_fields import recover
from .retailer_continuation import load_job_cache as load_kishinami

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
JOBS = [
    (
        "kishinami",
        "retailer-continuation-20261130-job1",
        "retailer_continuation_snapshot_20261130.json",
    ),
    (
        "kishinami",
        "retailer-continuation-20261130-job2",
        "retailer_continuation_job2_snapshot_20261130.json",
    ),
    (
        "kishinami",
        "retailer-continuation-20261130-job3",
        "retailer_continuation_job3_snapshot_20261130.json",
    ),
    ("bunbun", "bunbun-continuation-20261130-job1", "bunbun_continuation_snapshot_20261130.json"),
    (
        "bunbun",
        "bunbun-continuation-20261130-job2",
        "bunbun_continuation_job2_snapshot_20261130.json",
    ),
]


def identifier(source, url):
    pattern = (
        r"https://kishinami.jp/result/result-(\d+)/"
        if source == "kishinami"
        else r"https://bunbun-fishing.com/fishing/(\d+)/"
    )
    match = re.fullmatch(pattern, url)
    if not match:
        raise ValueError("Unexpected source card URL")
    return match[1]


def selection(root=ROOT):
    root = Path(root)
    selected = []
    pins = []
    seen = set()
    old = set()
    base_pins = []
    for source, folder in [
        ("kishinami", "kishinami-expansion-20261130"),
        ("bunbun", "bunbun-expansion-20261130"),
    ]:
        base = root / "research-data" / folder / "candidate-cards.json"
        base_pins.append(
            dict(source_id=source, path=str(base.relative_to(root)), sha256=sha(base.read_bytes()))
        )
        old.update((source, identifier(source, c["url"])) for c in json.loads(base.read_text()))
    for source, folder, manifest in JOBS:
        path = root / "research-data" / folder / "candidate-cards.json"
        cards = json.loads(path.read_text())
        manifest_path = root / "tools/bite_research" / manifest
        pins.append(
            dict(
                job=folder,
                manifest_path=str(manifest_path.relative_to(root)),
                manifest_sha256=sha(manifest_path.read_bytes()),
                candidate_export_sha256=sha(path.read_bytes()),
            )
        )
        for card in cards:
            key = (source, identifier(source, card["url"]))
            if key in seen or key in old:
                raise ValueError("Repeated continuation or v1 base report")
            seen.add(key)
            selected.append(
                dict(
                    source_id=source,
                    report_id=key[1],
                    job=folder,
                    source_url=card["url"],
                    source_asset_sha256=card["source_sha256"],
                )
            )
    if Counter(r["source_id"] for r in selected) != {"kishinami": 243, "bunbun": 144}:
        raise ValueError("Frozen continuation selection count changed")
    return dict(
        version="retailer-lake-v2-selection/1",
        method="all_243_new_Kishinami_and_144_new_Bunbun_continuation_cards_no_sampling",
        pins=pins,
        base_export_pins=base_pins,
        excluded_base_reports=len(old),
        selected=selected,
    )


def unique_fields(source, raw):
    if source == "kishinami":
        recovered = recover(raw)
        return (
            recovered["unique_source_fields"],
            recovered["label_occurrences"],
            recovered["repeated_labels"],
        )
    values = {}
    for match in re.finditer(
        r"<dt\b[^>]*>(.*?)</dt>\s*<dd\b[^>]*>(.*?)</dd>", raw.decode("utf8"), re.S
    ):
        label, value = plain(match[1]), plain(match[2])
        if label in FIELD_LABELS:
            values.setdefault(label, []).append(value)
    return (
        {k: v[0] for k, v in values.items() if len(v) == 1},
        {k: len(v) for k, v in values.items()},
        sorted(k for k, v in values.items() if len(v) > 1),
    )


def describe(source, raw, anchors):
    fields, occurrences, repeated = unique_fields(source, raw)
    place = fields.get("場所", "")
    source_date = fields.get("釣行日", "")
    spatial = match_place(place, anchors)
    if occurrences.get("場所", 0) > 1:
        spatial = dict(status="review_unknown", reason="repeated_fishing_place_field")
    temporal = date_status(source_date)
    if occurrences.get("釣行日", 0) > 1:
        temporal = "repeated_fishing_date_field"
    return dict(
        spatial_match=spatial,
        local_date=parse_date(source_date),
        date_status=temporal,
        source_place_sha256=sha(place.encode()) if "場所" in fields else None,
        source_date_sha256=sha(source_date.encode()) if "釣行日" in fields else None,
        source_field_locators=dict(place="場所", date="釣行日"),
        label_occurrences=occurrences,
        repeated_labels=repeated,
        recovered_independent_place_and_date=bool(
            repeated and "場所" in fields and "釣行日" in fields
        ),
        use_masks=dict(
            reviewed_lake_reference=spatial["status"] == "matched_waterbody_reference",
            calendar_day_weather=spatial["status"] == "matched_waterbody_reference"
            and temporal == "source_fishing_date_field",
            individual_session=False,
            independent_session_quota=False,
            product_export=False,
        ),
        quota_added=0,
    )


def scan(root=ROOT, *, selected=None):
    root = Path(root)
    selected = selected or selection(root)
    if selected != selection(root):
        raise ValueError("Frozen v2 selection or source pins changed")
    anchor_path = root / "tools/bite_research/japan_waterbody_anchors.json"
    anchors = json.loads(anchor_path.read_text())
    validate_anchors(root, anchors)
    expected = {(r["source_id"], r["report_id"]): r for r in selected["selected"]}
    output = []
    seen = set()
    for source, folder, _ in JOBS:
        base = root / "research-data" / folder
        cards, _, assets = (load_kishinami if source == "kishinami" else load_bunbun)(base)
        by_url = {a["url"]: a for a in assets}
        for card in cards:
            identity = (source, identifier(source, card["url"]))
            pin = expected[identity]
            if identity in seen:
                raise ValueError("Repeated v2 report identity")
            seen.add(identity)
            asset = by_url[card["url"]]
            path = Path(asset["path"])
            if path.is_absolute() or ".." in path.parts:
                raise ValueError("Unsafe pinned source path")
            raw = (base / path).read_bytes()
            if sha(raw) != pin["source_asset_sha256"] or sha(raw) != asset["sha256"]:
                raise ValueError("Continuation raw source SHA differs")
            output.append(
                dict(
                    **pin,
                    source_asset_path=str((base / path).relative_to(root)),
                    **describe(source, raw, anchors["anchors"]),
                )
            )
    if seen != set(expected):
        raise ValueError("Incomplete verified v2 source selection")
    matched = [r for r in output if r["use_masks"]["reviewed_lake_reference"]]
    pairs = {
        (r["spatial_match"]["anchor_id"], r["local_date"])
        for r in matched
        if r["use_masks"]["calendar_day_weather"]
    }
    v1_path = root / "tools/bite_research/cross_source_lake_matches.json"
    v1_raw = v1_path.read_bytes()
    if sha(v1_raw) != "12ee14b13800f955315a405a5c0d49cc6a39f855c0605b64675bff023a1de50f":
        raise ValueError("Frozen v1 geographic snapshot changed")
    v1 = json.loads(v1_raw)
    old_pairs = {
        (r["anchor_id"], e["local_date"])
        for r in v1["reports"]
        if r["status"] == "matched_waterbody_reference"
        for e in r["source_instances"]
        if e["date_status"] == "source_fishing_date_field"
    }
    audit = dict(
        verified_cards=len(output),
        by_source=dict(Counter(r["source_id"] for r in output)),
        by_spatial_status=dict(Counter(r["spatial_match"]["status"] for r in output)),
        blockers=dict(
            Counter(
                r["spatial_match"].get("reason") for r in output if r["spatial_match"].get("reason")
            )
        ),
        matched_by_source=dict(Counter(r["source_id"] for r in matched)),
        matched_by_anchor=dict(Counter(r["spatial_match"]["anchor_id"] for r in matched)),
        date_status=dict(Counter(r["date_status"] for r in output)),
        unique_weather_eligible_anchor_date_pairs=len(pairs),
        weather_eligible_reports=sum(r["use_masks"]["calendar_day_weather"] for r in matched),
        matched_date_status=dict(Counter(r["date_status"] for r in matched)),
        weather_pair_overlap_with_v1=len(pairs & old_pairs),
        additional_unique_anchor_date_pairs=len(pairs - old_pairs),
        recovered_independent_place_date=sum(
            r["recovered_independent_place_and_date"] for r in output
        ),
        matched_recovered_independent_place_date=sum(
            r["recovered_independent_place_and_date"] for r in matched
        ),
        new_network_requests=0,
        quota_added=0,
    )
    return dict(
        version="retailer-lake-matches-v2/1",
        anchors_sha256=sha(anchor_path.read_bytes()),
        v1_matcher_sha256=sha((HERE / "cross_source_lake_matches.py").read_bytes()),
        selection=selected,
        v1_snapshot_sha256=sha(v1_raw),
        additional_weather_candidate_pairs=[
            dict(anchor_id=a, local_date=d) for a, d in sorted(pairs - old_pairs)
        ],
        audit=audit,
        reports=output,
        interpretation=[
            "Continuation reports remain existing candidate units, never new quota.",
            "A repeated catch/actor label cannot invalidate a uniquely stated fishing place/date.",
            "Repeated place or date and calendar conflicts remain separately unknown; no date guessed.",
            "Four reviewed GSI/HydroLAKES anchors supply lake references, not angler points or depth.",
            "No weather requests; v1 snapshots and helper pins unchanged.",
        ],
    )


if __name__ == "__main__":
    selection_path = HERE / "retailer_lake_matches_v2_selection.json"
    if selection_path.exists():
        chosen = json.loads(selection_path.read_text())
        if chosen != selection():
            raise ValueError("Existing frozen v2 selection changed")
    else:
        chosen = selection()
        selection_path.write_text(json.dumps(chosen, ensure_ascii=False, indent=2) + "\n")
    result = scan(selected=chosen)
    (HERE / "retailer_lake_matches_v2.json").write_text(
        json.dumps(result, ensure_ascii=False, indent=2) + "\n"
    )
    print(json.dumps(result["audit"]))
