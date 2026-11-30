"""Verify small primary-report scope reviews; lexical hints never promote whole datasets."""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import unicodedata
from collections import Counter
from pathlib import Path

from . import japan_reports
from .japan_preparation import GROUPS, review_index
from .session_corpus import verify, write_json

REVIEW = Path(__file__).with_name("japan_scope_review.json")
TARGETS = Path(__file__).with_name("japan_target_review.json")
SOLO_MARKERS = {
    "なし",
    "無し",
    "無",
    "ナシ",
    "ひとり",
    "一人",
    "1人",
    "単独",
    "単独釣行",
    "ソロ",
    "ソロ釣行",
}
SCOPES = {
    "individual",
    "individual_conflict",
    "individual_mid_session",
    "individual_setting",
    "party",
    "party_approximate",
    "unresolved",
    "unresolved_ayu_count_basis",
}
TEMPORAL_SCOPES = {
    "explicit_ending",
    "reported_window_only",
    "mid_session_number_only",
    "multi_phase_window",
    "bounded_interval_result",
}


def normalized(value):
    return " ".join(unicodedata.normalize("NFKC", value or "").split())


def blocks(document, report_id):
    """Keep narrative boundaries at the identified report, never at the whole results page."""
    pattern = r"choka_detail\.php\?s=\d+&(?:amp;)?no=" + re.escape(report_id) + r"\b"
    return [
        block
        for block in document.split('<div class="result_detail">')[1:]
        if re.search(pattern, block)
    ]


def field_values(block, name):
    values = []
    for table in re.findall(r'<table[^>]*class="location_table"[^>]*>(.*?)</table>', block, re.S):
        for row in re.findall(r"<tr\b[^>]*>(.*?)</tr>", table, re.S):
            cells = [
                japan_reports.plain(c)
                for c in re.findall(r"<t[hd]\b[^>]*>(.*?)</t[hd]>", row, re.S)
            ]
            if len(cells) == 2 and cells[0] == name:
                values.append(normalized(cells[1]))
    return sorted(set(values))


def review_sources(root, review, catalogue, target_review):
    assets = {a["path"]: a for a in catalogue["assets"]}
    aliases = review_index(target_review)
    documents, output, seen = {}, [], set()
    for item in review["reports"]:
        key, path = item["report_id"], item["source_asset_path"]
        if item["catch_scope"] not in SCOPES or item["temporal_scope"] not in TEMPORAL_SCOPES:
            raise ValueError("Unknown reviewed catch or temporal scope")
        for field in ("individual_reported_count", "party_reported_count", "explicit_party_size"):
            number = item[field]
            if number is not None and (type(number) is not int or number < 0):
                raise ValueError("Invalid reviewed count")
        if key in seen:
            raise ValueError("Duplicate reviewed Japanese source report")
        seen.add(key)
        asset = assets.get(path)
        if asset is None or asset["sha256"] != item["source_asset_sha256"]:
            raise ValueError("Scope review does not match the pinned source asset")
        if path not in documents:
            raw = (root / path).read_bytes()
            verify(raw, asset)
            documents[path] = raw.decode("utf-8")
        found = blocks(documents[path], key)
        if len(found) != 1:
            raise ValueError("Ambiguous or missing reviewed source report")
        block = found[0]
        records = list(japan_reports.reports('<div class="result_detail">' + block))
        if len(records) != 1 or records[0]["report_id"] != key:
            raise ValueError("Source report identity changed")
        source = records[0]
        if source["source_url"] != item["source_url"]:
            raise ValueError("Scope review URL does not match source report")
        if normalized(source["source_fields"].get("時間")) != normalized(item["source_time_label"]):
            raise ValueError("Scope review clock label changed")
        if source["reported_window_seconds"] != item["reported_window_seconds"]:
            raise ValueError("Scope review duration changed")
        profile = aliases.get(normalized(source["source_fields"].get("釣種")))
        if profile is None or profile["id"] != item["profile_id"]:
            raise ValueError("Reviewed target is not explicitly declared by source")
        if profile["group_candidate"] != item["group_candidate"]:
            raise ValueError("Reviewed feeding candidate changed")
        catch_aliases = {normalized(v) for v in profile["catch_aliases"]}
        matching = [c for c in source["catches"] if normalized(c["source_taxon"]) in catch_aliases]
        if len(matching) != 1:
            raise ValueError("Reviewed target catch is ambiguous")
        if matching[0]["reported_total"] != item["table_target_count"]:
            raise ValueError("Reviewed target table count changed")
        ranges = [c["reported_range"] for c in matching if c["reported_range"] is not None]
        if ranges != item["table_target_ranges"]:
            raise ValueError("Reviewed target table range changed")
        narrative = normalized(
            " ".join(
                japan_reports.plain(p)
                for p in re.findall(
                    r'<p\b[^>]*class="[^"]*\btext\b[^"]*"[^>]*>(.*?)</p>', block, re.S
                )
            )
        )
        for fragment in item["narrative_locators"]:
            if not fragment or len(fragment) > 45 or normalized(fragment) not in narrative:
                raise ValueError("Reviewed numeric/scope locator is absent from its report")
        marker = item["source_companion_marker"]
        if marker is not None:
            if normalized(marker) not in SOLO_MARKERS:
                raise ValueError("Unreviewed companion marker")
            if field_values(block, "同行者") != [normalized(marker)]:
                raise ValueError("Explicit solo marker changed or conflicts")
        waterbody = item.get("source_public_waterbody_fragment")
        if waterbody and not any(
            normalized(waterbody) in value for value in field_values(block, "釣り場など")
        ):
            raise ValueError("Public waterbody fragment absent from source location field")
        individual = item["individual_reported_count"]
        table = item["table_target_count"]
        aligned = individual is not None and (
            individual == table or any(low <= individual <= high for low, high in ranges)
        )
        individual_window = (
            item["catch_scope"] == "individual"
            and aligned
            and bool(item["reported_window_seconds"])
        )
        closed = individual_window and item["temporal_scope"] == "explicit_ending"
        bounded = individual_window and item["temporal_scope"] == "bounded_interval_result"
        output.append(
            {
                **item,
                "local_date": source["local_date"],
                "individual_quantity_window_review_supported": individual_window,
                "individual_closed_reported_interval_review_supported": closed,
                "individual_bounded_interval_result_review_supported": bounded,
                "personal_quantity_recovered_from_range": individual_window and table is None,
                "reported_elapsed_individual_catch_per_hour": (
                    individual * 3600 / item["reported_window_seconds"]
                    if closed or bounded
                    else None
                ),
                "effort_basis": "reported_elapsed_clock_window_not_net_active_rod_time",
                "binary_trip_success_calibration": False,
                "quota_added": 0,
            }
        )
    groups = {}
    for group in GROUPS:
        selected = [r for r in output if r["group_candidate"] == group]
        groups[group] = {
            "reviewed_reports": len(selected),
            "individual_quantity_window_supported": sum(
                r["individual_quantity_window_review_supported"] for r in selected
            ),
            "individual_closed_reported_intervals_supported": sum(
                r["individual_closed_reported_interval_review_supported"] for r in selected
            ),
            "individual_bounded_interval_results_supported": sum(
                r["individual_bounded_interval_result_review_supported"] for r in selected
            ),
            "personal_quantities_recovered_from_ranges": sum(
                r["personal_quantity_recovered_from_range"] for r in selected
            ),
            "scope_statuses": dict(Counter(r["catch_scope"] for r in selected)),
            "quota_added": 0,
        }
    return output, {
        "format": "fishtactix.japan-scope-audit/v1",
        "reviewed_reports": len(output),
        "groups": groups,
        "source_assets_verified": len(documents),
        "distinct_explicit_public_waterbody_or_fishery_fragments": len(
            {r.get("source_public_waterbody_fragment") for r in output} - {None}
        ),
        "all_narrative_locators_verified": True,
        "quota_added": 0,
        "meaning": "Purposive source review supports selected individual quantities and elapsed "
        "intervals, not net active effort, population-wide success probabilities or automatic quotas.",
    }


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=Path("research-data/japan-reports-20261130"))
    parser.add_argument("--out", type=Path, default=Path("research-data/japan-scope-20261130"))
    args = parser.parse_args(argv)
    review_bytes = REVIEW.read_bytes()
    catalogue_bytes = japan_reports.CATALOGUE.read_bytes()
    target_bytes = TARGETS.read_bytes()
    rows, audit = review_sources(
        args.data, json.loads(review_bytes), json.loads(catalogue_bytes), json.loads(target_bytes)
    )
    audit["scope_review_sha256"] = hashlib.sha256(review_bytes).hexdigest()
    audit["source_catalogue_sha256"] = hashlib.sha256(catalogue_bytes).hexdigest()
    audit["target_review_sha256"] = hashlib.sha256(target_bytes).hexdigest()
    write_json(args.out / "reviewed-records.json", rows)
    write_json(args.out / "audit.json", audit)
    print(json.dumps(audit, ensure_ascii=False))


if __name__ == "__main__":
    main()
