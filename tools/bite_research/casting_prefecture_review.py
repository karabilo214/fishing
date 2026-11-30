"""Source-bound JP country proof from full GSI prefecture names in fishing-place fields."""

from __future__ import annotations

import argparse
import copy
import html
import json
import re
import unicodedata
from collections import Counter
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

from .japan_reports import reports
from .kishinami_collector import sha
from .retailer_continuation import verified_asset, write_json

SNAPSHOT = Path(__file__).with_suffix(".json")
SOURCE_ID = "casting_staff_reports"
REFERENCE_SHA256 = "656ed18e8a7b4d003a5358942c1965bff087a909b44df13ec009f6a44c17a261"
REFERENCE_URL = "https://saigai.gsi.go.jp/jusho/download/index.html"
NAMESPACE = "reviewed_prefecture_country"
NEAR = re.compile(
    r"付近|周辺|近郊|近辺|近く|近傍|近海|沖合|界隈|周囲|(?:near|around|vicinity)\b", re.I
)
ROUTE = re.compile(r"から|経由|まで|出発|[→⇒⇔⇨~〜～]|\b(?:via|route|transit)\b", re.I)
FOREIGN_ROLE = re.compile(r"海外|国外|外国|他国|国境|渡航|王国|共和国|連邦|領土|領海")
UNCERTAIN = re.compile(r"[?？]|かも|たぶん|多分|不明|未定|ではない|以外|除く")
NON_LOCATION = re.compile(r"支店|本店|店舗|店内|営業所|勤務先|在住|出身|自宅|住所|ショップ")
MANUAL_CONTEXT = re.compile(r"[A-Za-z,、;；/／&＆・|｜]|と|及び|および|ならびに|または|又は")


def normalize(value):
    return re.sub(r"\s+", " ", unicodedata.normalize("NFKC", value)).strip()


def official_names(raw):
    """Read the 47 official full names, never derive them from retailer/store labels."""
    names = sorted(
        set(
            html.unescape(value.strip())
            for value in re.findall(r"<a\b[^>]*>(.*?)</a>", raw.decode("utf8"), re.S)
            if re.fullmatch(r"(?:北海道|東京都|京都府|大阪府|[一-龯]{2,3}県)", value.strip())
        )
    )
    if (
        len(names) != 47
        or sum(n.endswith("県") for n in names) != 43
        or not {"北海道", "東京都", "京都府", "大阪府"} <= set(names)
    ):
        raise ValueError("Official reference does not contain 47 full prefecture names")
    return names


def classify(place, names, *, field_conflict=False, manual_fields=frozenset()):
    """A conservative frozen-cohort check, not a worldwide geocoder."""
    if not place:
        return {"status": "unknown_missing_fishing_place", "prefectures": []}
    text = normalize(place)
    matched = sorted(name for name in names if name in text)
    if not matched:
        return {"status": "unknown_no_full_official_prefecture", "prefectures": []}
    if field_conflict:
        status = "unknown_conflicting_place_field"
    elif FOREIGN_ROLE.search(text):
        status = "unknown_foreign_or_multicountry_role"
    elif NEAR.search(text):
        status = "unknown_nearby_location_not_asserted"
    elif ROUTE.search(text):
        status = "unknown_route_or_range"
    elif UNCERTAIN.search(text):
        status = "unknown_uncertain_or_negated_place"
    elif NON_LOCATION.search(text) or any(
        re.search(re.escape(name) + r'[」』"\s]*(?:さん|様|氏|くん|君|ちゃん|店)', text)
        for name in matched
    ):
        status = "unknown_actor_store_or_address_role"
    elif not any(text.startswith(name) for name in matched) or MANUAL_CONTEXT.search(text):
        status = (
            "source_explicit_JP_prefecture"
            if sha(place.encode()) in manual_fields
            else "unknown_unreviewed_lexical_context"
        )
    else:
        status = "source_explicit_JP_prefecture"
    return {"status": status, "prefectures": matched}


def index_sources(workspace, catalogue_path):
    catalogue = json.loads(catalogue_path.read_bytes())
    index = {}
    for asset in catalogue["assets"]:
        descriptor = {**asset, "path": "research-data/japan-reports-20261130/" + asset["path"]}
        raw = verified_asset(workspace, descriptor).read_bytes()
        for record in reports(raw.decode("utf8")):
            key = record["report_id"]
            fields = record["source_fields"]
            place = fields.get("釣り場など")
            field_sha = sha(json.dumps(fields, sort_keys=True, ensure_ascii=False).encode())
            if key not in index:
                index[key] = {
                    "report_id": key,
                    "source_url": record["source_url"],
                    "place": place,
                    "source_fields": fields,
                    "source_fields_sha256": field_sha,
                    "source_place_sha256": sha(place.encode()) if place else None,
                    "field_conflict": bool(record["source_field_conflicts"].get("釣り場など")),
                    "source_instances": [],
                }
            elif index[key]["source_fields_sha256"] != field_sha:
                raise ValueError("Conflicting source fishing-place instance")
            index[key]["source_instances"].append(
                {
                    "source_asset_path": descriptor["path"],
                    "source_asset_sha256": asset["sha256"],
                    "source_asset_bytes": asset["bytes"],
                }
            )
    return index, len(catalogue["assets"]), sum(a["bytes"] for a in catalogue["assets"])


def derive(index, names, manual_fields):
    proof, statuses = [], Counter()
    for key in sorted(index):
        record = index[key]
        result = classify(
            record["place"],
            names,
            field_conflict=record["field_conflict"],
            manual_fields=manual_fields,
        )
        statuses[result["status"]] += 1
        if result["status"] == "source_explicit_JP_prefecture":
            proof.append(
                {
                    "source_id": SOURCE_ID,
                    "report_id": key,
                    "source_url": record["source_url"],
                    "source_field": "釣り場など",
                    "source_fields_sha256": record["source_fields_sha256"],
                    "source_place_sha256": record["source_place_sha256"],
                    "source_instances": record["source_instances"],
                    "full_official_prefecture_names": result["prefectures"],
                    "country_code": "JP",
                    "official_reference_sha256": REFERENCE_SHA256,
                    "official_reference_url": REFERENCE_URL,
                    "spatial_role": "source_prefecture_not_angler_position",
                    "manual_lexical_context_reviewed": record["source_place_sha256"]
                    in manual_fields,
                }
            )
    return proof, dict(statuses)


def load_review(workspace=Path("."), *, snapshot_path=SNAPSHOT):
    """Reverify the official reference and every cached source page before the overlay."""
    snapshot = json.loads(snapshot_path.read_bytes())
    source_path = workspace / snapshot["source_catalogue"]["path"]
    if sha(source_path.read_bytes()) != snapshot["source_catalogue"]["sha256"]:
        raise ValueError("Casting source catalogue changed")
    parser_path = Path(__file__).with_name("japan_reports.py")
    if sha(parser_path.read_bytes()) != snapshot["source_parser_sha256"]:
        raise ValueError("Frozen Casting field parser changed")
    reference_data = None
    for asset in snapshot["reference_assets"]:
        data = verified_asset(workspace, asset).read_bytes()
        if asset["role"] == "official_47_prefecture_names":
            reference_data = data
    if reference_data is None:
        raise ValueError("Official prefecture reference missing")
    if sha(reference_data) != REFERENCE_SHA256:
        raise ValueError("Official full-name reference SHA changed")
    names = official_names(reference_data)
    if names != snapshot["official_full_prefecture_names"]:
        raise ValueError("Full prefecture-name list changed")
    index, count, byte_count = index_sources(workspace, source_path)
    if len(index) != 8922:
        raise ValueError("Frozen cohort must have 8,922 source reports")
    manual = frozenset(r["source_place_sha256"] for r in snapshot["manual_lexical_reviews"])
    current, statuses = derive(index, names, manual)
    if current != snapshot["proofs"] or statuses != snapshot["audit"]["classification_statuses"]:
        raise ValueError("Source-bound prefecture adjudication changed")
    return (
        current,
        {
            "source_reports_verified": len(index),
            "source_assets_verified": count,
            "source_bytes_verified": byte_count,
            "field_country_proofs": len(current),
            "classification_statuses": statuses,
            "new_network_requests": 0,
            "quota_added": 0,
        },
        snapshot["reference_assets"],
    )


def apply(records, proofs):
    """Apply after generic geography masking, validating all original field joins first.

    The old archive-origin note stays provenance; this separate context records the
    subsequently confirmed source-explicit country. No point/prefecture geometry is added.
    """
    destinations = {}
    for row in records:
        if row.get("source_id") == SOURCE_ID:
            key = row["unit_key"]
            if key in destinations:
                raise ValueError("Duplicate Casting destination identity")
            destinations[key] = row
    staged, seen, changes = [], set(), 0
    for proof in proofs:
        if (
            proof.get("source_field") != "釣り場など"
            or not proof.get("full_official_prefecture_names")
            or proof.get("country_code") != "JP"
            or proof.get("spatial_role") != ("source_prefecture_not_angler_position")
            or proof.get("official_reference_sha256") != REFERENCE_SHA256
        ):
            raise ValueError("Prefecture proof country/reference contract is invalid")
        instances = proof.get("source_instances", [])
        if not instances or any(
            not isinstance(item, dict)
            or not isinstance(item.get("source_asset_sha256"), str)
            or re.fullmatch(r"[0-9a-f]{64}", item["source_asset_sha256"]) is None
            or not item.get("source_asset_path")
            for item in instances
        ):
            raise ValueError("Country proof lacks SHA-bound original source instances")
        key = proof["report_id"]
        if proof["source_id"] != SOURCE_ID or key in seen or key not in destinations:
            raise ValueError("Country proof identity missing or duplicate")
        seen.add(key)
        row = destinations[key]
        context = row.get("context", {})
        if not isinstance(context, dict):
            raise ValueError("Destination context must preserve its source fields")
        source_fields = context.get("source_fields", {})
        place = source_fields.get("釣り場など")
        if (
            not place
            or sha(place.encode()) != proof["source_place_sha256"]
            or sha(json.dumps(source_fields, sort_keys=True, ensure_ascii=False).encode())
            != proof["source_fields_sha256"]
        ):
            raise ValueError("Country proof does not match original source place/fields")
        if context.get("source_url") != proof["source_url"] or parse_qs(
            urlsplit(context.get("source_url", "")).query
        ).get("no") != [key]:
            raise ValueError("Destination source URL does not identify reviewed report")
        if row.get("country") not in (None, "JP"):
            raise ValueError("Explicit non-JP country conflicts with source JP prefecture")
        review = {
            **copy.deepcopy(proof),
            "status": "verified_source_explicit_country",
            "country_evidence_independent_of_calendar_date": True,
            "angler_position_inferred": False,
            "quota_added": 0,
        }
        if NAMESPACE in context and context[NAMESPACE] != review:
            raise ValueError("Existing prefecture-country context cannot be overwritten")
        if row.get("country") != "JP":
            changes += 1
        if row.get("country") != "JP" or row.get("region") != "Eurasia" or NAMESPACE not in context:
            staged.append((row, {**context, NAMESPACE: review}))
    for row, context in staged:
        row.update(country="JP", region="Eurasia", context=context)
    return {
        "country_records_confirmed": len(proofs),
        "records_changed": len(staged),
        "country_fields_changed": changes,
        "source_records_added": 0,
        "positions_changed": False,
        "dates_or_effort_changed": False,
        "quota_added": 0,
    }


def attach(records, workspace=Path(".")):
    proofs, audit, _ = load_review(workspace)
    return {**audit, **apply(records, proofs)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--workspace", type=Path, default=Path("."))
    args = parser.parse_args()
    _, audit, _ = load_review(args.workspace)
    out = args.workspace / "research-data/casting-prefecture-review-20261130"
    write_json(out / "audit-verified.json", audit)
    print(json.dumps(audit, indent=2))


if __name__ == "__main__":
    main()
