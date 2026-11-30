"""Facts-only bounded Bunbun web pilot; goals require manual narrative review."""

from __future__ import annotations

import copy
import hashlib
import html
import json
import re
from datetime import date
from pathlib import Path

CATALOGUE = Path(__file__).with_name("retailer_target_pilot_20261130.json")
FIELD_LABELS = {"魚種", "サイズ", "数", "釣り方", "場所", "天候", "スタッフ", "店舗", "釣行日"}


def sha(data):
    return hashlib.sha256(data).hexdigest()


def plain(value):
    return re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", " ", value))).strip()


def fields(document):
    result = {}
    for match in re.finditer(
        r"<dt\b[^>]*>(.*?)</dt>\s*<dd\b[^>]*>(.*?)</dd>", document.decode("utf8"), re.S
    ):
        label, value = plain(match[1]), plain(match[2])
        if label in FIELD_LABELS:
            if label in result:
                raise ValueError("Duplicate structured field")
            result[label] = value
    return result


def load_batch(raw_root, factory, catalogue_path=CATALOGUE):
    catalogue = json.loads(catalogue_path.read_text())
    source = catalogue["bunbun_pilot"]
    assets = source["assets"]
    if len(assets) > 10 or sum(a["bytes"] for a in assets) > 2_000_000:
        raise ValueError("Pilot HTML/byte limit exceeded")
    documents = {}
    for asset in assets + [source["annotations"]]:
        path = Path(asset["path"])
        if path.is_absolute() or ".." in path.parts:
            raise ValueError("Unsafe pinned source path")
        data = (raw_root / path).read_bytes()
        if len(data) != asset["bytes"] or sha(data) != asset["sha256"]:
            raise ValueError("Source/review SHA mismatch")
        documents[asset["path"]] = data
    reviews = json.loads(documents[source["annotations"]["path"]])
    indexed = {a["path"]: a for a in assets}
    output = []
    seen = set()
    for review in reviews:
        if review["report_id"] in seen:
            raise ValueError("Duplicate report")
        seen.add(review["report_id"])
        asset = indexed[review["asset_path"]]
        data = fields(documents[asset["path"]])
        if (
            sha(json.dumps(data, sort_keys=True, ensure_ascii=False).encode())
            != review["source_fields_sha256"]
        ):
            raise ValueError("Manual review no longer matches fields")
        day = date.fromisoformat(data["釣行日"].replace(".", "-")).isoformat()
        if day != review["fishing_date"]:
            raise ValueError("Fishing date differs from reviewed primary field")
        count = review["personal_catch_count"]
        if isinstance(count, bool) or not isinstance(count, int) or count < 0:
            raise ValueError("Invalid reviewed personal catch")
        if not re.search(r"(?<!\d)" + str(count) + r"\s*[匹枚尾]", data["数"]):
            raise ValueError("Reviewed count absent from source count field")
        goal = review.get("explicit_target_label")
        if goal and not review.get("explicit_target_basis"):
            raise ValueError("Species/catch field alone cannot establish target intention")
        profile = source["reviewed_profiles"].get(goal)
        exact = review.get("whole_reported_window_seconds") is not None
        masks = {
            "personal_catch_quantity": True,
            "explicit_target_profile": profile is not None,
            "whole_reported_count_time_association": bool(profile and exact),
            "rental_duration_description": "boat_rental_duration_seconds" in review,
            "partial_stage_zero_description": any(
                s.get("landed_count") == 0 for s in review.get("partial_stages", [])
            ),
            "whole_personal_catch_zero": count == 0,
            "individual_active_person_hour_cpue": False,
            "independent_session_quota": False,
            "product_export": False,
        }
        output.append(
            factory(
                "bunbun_target_reports",
                review["report_id"],
                "angling_report",
                "Eurasia",
                review["waterbody_key"],
                country="JP",
                local_date=day,
                rate_ready=False,
                target_taxa=[profile["taxon"]] if profile else [],
                outcomes={
                    "personal_catch_count": count,
                    "partial_stages": copy.deepcopy(review.get("partial_stages", [])),
                },
                flags=["self_selected_staff_report", "source_licence_unresolved_factual_quarantine"]
                + review.get("flags", []),
                context={
                    "source_url": asset["url"],
                    "source_asset_sha256": asset["sha256"],
                    "source_fields_sha256": review["source_fields_sha256"],
                    "source_report_cluster": review["report_id"],
                    "shared_outing_cluster": review["shared_outing_cluster"],
                    "reported_staff_cluster": sha(
                        ("bunbun-staff:" + data.get("スタッフ", "")).encode()
                    ),
                    "source_primary_target_labels": [goal] if goal else [],
                    "conditional_target_profile": copy.deepcopy(profile),
                    "reviewed_facts": copy.deepcopy(review),
                    "use_masks": masks,
                    "rights_status": "facts_only_private_research_quarantine_no_product_export",
                },
            )
        )
    audit = {
        "reports": len(output),
        "distinct_reported_outing_clusters": len(
            {r["context"]["shared_outing_cluster"] for r in output}
        ),
        "source_html": len(assets),
        "source_bytes": sum(a["bytes"] for a in assets),
        "personal_count_reports": len(output),
        "whole_count_time_reports": sum(
            r["context"]["use_masks"]["whole_reported_count_time_association"] for r in output
        ),
        "partial_stage_zero_reports": sum(
            r["context"]["use_masks"]["partial_stage_zero_description"] for r in output
        ),
        "whole_catch_zero_reports": sum(
            r["context"]["use_masks"]["whole_personal_catch_zero"] for r in output
        ),
        "quota_added": 0,
        "product_export": False,
    }
    return output, audit, copy.deepcopy(assets)
