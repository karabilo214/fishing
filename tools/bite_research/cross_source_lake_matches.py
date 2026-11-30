"""Offline exact lake-name crosswalk from fishing-place fields; never angler coordinates."""

from __future__ import annotations

import hashlib
import json
import re
import unicodedata
from collections import Counter
from datetime import date
from pathlib import Path

from .bunbun_targets import fields as bunbun_fields
from .japan_reports import reports
from .japan_waterbody_anchors import validate as validate_anchors
from .kishinami_targets import fields as kishinami_fields
from .session_corpus import verify

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
PREFECTURES = {"Yamanashi": "山梨県", "Fukushima": "福島県", "Nagano": "長野県"}
PREF_NAMES = (
    "北海道 青森県 岩手県 宮城県 秋田県 山形県 福島県 茨城県 栃木県 群馬県 埼玉県 千葉県 東京都 神奈川県 新潟県 富山県 石川県 福井県 山梨県 長野県 岐阜県 静岡県 愛知県 三重県 滋賀県 京都府 大阪府 兵庫県 奈良県 和歌山県 鳥取県 島根県 岡山県 広島県 山口県 徳島県 香川県 愛媛県 高知県 福岡県 佐賀県 長崎県 熊本県 大分県 宮崎県 鹿児島県 沖縄県"
).split()
NEAR = re.compile(
    r"周辺|付近|近辺|近く|上流|下流|流入|流出|近郊|周遊|near|upstream|downstream", re.I
)
MULTI = re.compile(r"[、,/／→⇒]|複数|[二2](?:ヶ|か|箇)所|及び|および")


def sha(value):
    return hashlib.sha256(value).hexdigest()


def match_place(value, anchors):
    text = unicodedata.normalize("NFKC", value or "").strip()
    candidates = [a for a in anchors if any(alias in text for alias in a["aliases"])]
    if not text:
        return dict(status="unknown", reason="fishing_place_missing")
    if not candidates:
        return dict(status="unknown", reason="no_exact_reviewed_alias")
    if len(candidates) != 1 or MULTI.search(text):
        return dict(status="review_unknown", reason="multiple_venues_or_separator")
    if NEAR.search(text):
        return dict(status="review_unknown", reason="near_or_upstream_location")
    anchor = candidates[0]
    remainder = text
    for alias in anchor["aliases"]:
        remainder = remainder.replace(alias, "")
    if re.search(r"[一-龯ァ-ヶ]{1,12}(?:湖|川|沼|池|ダム)", remainder):
        return dict(status="review_unknown", reason="other_waterbody_in_same_field")
    prefectures = {p for p in PREF_NAMES if p in text}
    expected = PREFECTURES[anchor["prefecture"]]
    if prefectures and prefectures != {expected}:
        return dict(status="review_unknown", reason="prefecture_conflict")
    return dict(
        status="matched_waterbody_reference",
        anchor_id=anchor["anchor_id"],
        country_code="JP",
        prefecture_explicit=bool(prefectures),
        reference_lon_lat=anchor["reference_lon_lat"],
        uncertainty_radius_m=anchor["within_waterbody_position_uncertainty_radius_m"],
        spatial_role="public_waterbody_reference_not_angler_position",
        depth_context=None,
        official_source_sha256=anchor["source"]["sha256"],
        geometry_sha256=anchor["geometry"]["sha256"],
    )


def parse_date(value):
    if not value:
        return None
    text = unicodedata.normalize("NFKC", value)
    m = re.match(r"(\d{4})[年./-](\d{1,2})[月./-](\d{1,2})(?:日|\b)", text)
    if not m:
        return None
    try:
        return date(*map(int, m.groups())).isoformat()
    except ValueError:
        return None


def date_status(value):
    day = parse_date(value)
    if not day:
        return "date_missing_or_unparsed"
    text = unicodedata.normalize("NFKC", value)
    weekday = re.search(r"\(\s*([月火水木金土日])\s*\)", text)
    if weekday and "月火水木金土日"[date.fromisoformat(day).weekday()] != weekday[1]:
        return "calendar_weekday_conflict"
    if len(re.findall(r"\d{4}年|\d{1,2}月", text)) > 2:
        return "multiple_source_dates_need_review"
    return "source_fishing_date_field"


def inventories(root):
    manifests = [
        ("casting", "japan_report_sources.json", "japan-reports-20261130", None),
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
    for source, name, folder, key in manifests:
        manifest = json.loads((HERE / name).read_text())
        assets = manifest["assets"] if key is None else manifest[key]
        if key == "bunbun_pilot":
            assets = assets["assets"]
        for asset in assets:
            if source == "kishinami" and not re.search(r"/result/result-\d+/", asset["url"]):
                continue
            if source == "bunbun" and not re.search(r"/fishing/\d+/", asset["url"]):
                continue
            yield source, root / "research-data" / folder, asset


def scan(root=ROOT):
    root = Path(root)
    payload = json.loads((HERE / "japan_waterbody_anchors.json").read_text())
    anchor_audit = validate_anchors(root, payload)
    anchors = payload["anchors"]
    records = {}
    assets_seen = set()
    for source, folder, asset in inventories(root):
        path = Path(asset["path"])
        if path.is_absolute() or ".." in path.parts:
            raise ValueError("Unsafe source asset path")
        raw = (folder / path).read_bytes()
        verify(raw, asset)
        assets_seen.add((source, asset["sha256"]))
        if source == "casting":
            extracted = [
                (
                    r["report_id"],
                    r["source_fields"].get("釣り場など", ""),
                    r["local_date"],
                    "釣り場など",
                    "source_fishing_date_field" if r["local_date"] else "date_missing_or_unparsed",
                    sha((r["local_date"] or "").encode()),
                )
                for r in reports(raw.decode())
            ]
        else:
            fields = (kishinami_fields if source == "kishinami" else bunbun_fields)(raw)
            identifier = re.search(r"(?:result-|fishing/)(\d+)", asset["url"])[1]
            extracted = [
                (
                    identifier,
                    fields.get("場所", ""),
                    parse_date(fields.get("釣行日")),
                    "場所",
                    date_status(fields.get("釣行日") or ""),
                    sha((fields.get("釣行日") or "").encode()),
                )
            ]
        for identifier, place, day, label, temporal_status, date_sha in extracted:
            key = (source, identifier)
            field_sha = sha(place.encode())
            result = match_place(place, anchors)
            evidence = dict(
                source_asset_path=str((folder / path).relative_to(root)),
                source_asset_sha256=asset["sha256"],
                source_fishing_place_field=label,
                source_field_sha256=field_sha,
                local_date=day,
                source_date_sha256=date_sha,
                date_status=temporal_status,
            )
            signature = (field_sha, day, temporal_status)
            if key in records:
                row = records[key]
                if signature not in row["_signatures"]:
                    row["status"] = "review_unknown"
                    row["reason"] = "conflicting_cached_place_or_date_versions"
                    row.pop("anchor_id", None)
                    row.pop("country_code", None)
                    row.pop("reference_lon_lat", None)
                if signature not in row["_signatures"]:
                    row["_signatures"].append(signature)
                row["source_instances"].append(evidence)
            else:
                records[key] = dict(
                    source_id=source,
                    report_id=identifier,
                    **result,
                    source_instances=[evidence],
                    _signatures=[signature],
                )
    rows = list(records.values())
    for r in rows:
        r.pop("_signatures", None)
    matched = [r for r in rows if r["status"] == "matched_waterbody_reference"]
    pairs = sorted(
        {
            (r["anchor_id"], e["local_date"])
            for r in matched
            for e in r["source_instances"]
            if e["local_date"] and e["date_status"] == "source_fishing_date_field"
        },
        key=lambda p: (p[1], p[0]),
        reverse=True,
    )
    prior_path = root / "research-data/japan-weather-pilot-20261130/pilot.json"
    prior = json.loads(prior_path.read_text()) if prior_path.exists() else {}
    prior_pairs = {(r["anchor_id"], r["local_date"]) for r in prior.get("requests", [])}
    planned_pairs = [p for p in pairs if p not in prior_pairs]
    audit = dict(
        verified_distinct_source_assets=len(assets_seen),
        unique_source_reports=len(rows),
        by_source=dict(Counter(r["source_id"] for r in rows)),
        by_status=dict(Counter(r["status"] for r in rows)),
        blockers=dict(Counter(r.get("reason") for r in rows if r.get("reason"))),
        matched_by_source=dict(Counter(r["source_id"] for r in matched)),
        matched_by_anchor=dict(Counter(r["anchor_id"] for r in matched)),
        matched_dated_reports=sum(
            any(e["local_date"] for e in r["source_instances"]) for r in matched
        ),
        unique_anchor_date_pairs=len(pairs),
        matched_date_status=dict(
            Counter(e["date_status"] for r in matched for e in r["source_instances"])
        ),
        anchor_validation=anchor_audit,
        weather_calls=0,
        quota_added=0,
    )
    return dict(
        version="cross-source-lake-matches/1",
        anchors_sha256=sha((HERE / "japan_waterbody_anchors.json").read_bytes()),
        audit=audit,
        reports=rows,
        weather_plan=dict(
            status="proposed_only_no_requests",
            pilot_max_point_dates=20,
            selected_pairs=[dict(anchor_id=a, local_date=d) for a, d in planned_pairs[:20]],
            existing_pilot_pairs_omitted=len(set(pairs) & prior_pairs),
            existing_pilot_sha256=sha(prior_path.read_bytes()) if prior_path.exists() else None,
            deduplication="one reference point/local date across all report sources",
            timezone="Asia/Tokyo_for_verified_JP_anchor_only",
            limitations=[
                "Reference weather is lake-level context, not angler microclimate.",
                "No fishing start inferred from publication or date field.",
                "No point depth or angler position inferred.",
                "Current source licences remain quarantined; matching adds no sampling independence.",
            ],
        ),
    )


if __name__ == "__main__":
    result = scan()
    private = ROOT / "research-data/cross-source-lake-matches-20261130"
    private.mkdir(exist_ok=True)
    encoded = json.dumps(result, ensure_ascii=False, indent=2) + "\n"
    (private / "results.json").write_text(encoded)
    public = dict(result)
    public["reports"] = [r for r in result["reports"] if r["status"] != "unknown"]
    public["omitted_unknown_policy"] = (
        "Unmatched reports remain unchanged in source corpora; missing overlay means unknown, never exclusion or zero. Full reproducible offline scan retains all reports."
    )
    public["complete_private_results_sha256"] = sha(encoded.encode())
    public["complete_private_results_path"] = (
        "research-data/cross-source-lake-matches-20261130/results.json"
    )
    (HERE / "cross_source_lake_matches.json").write_text(
        json.dumps(public, ensure_ascii=False, indent=2) + "\n"
    )
    print(json.dumps(result["audit"]))
