"""Pinned firsthand Japanese target reports with personal and party catch separated."""

from __future__ import annotations

import copy
import hashlib
import json
import re
import unicodedata
from collections import Counter
from datetime import date
from html.parser import HTMLParser
from pathlib import Path

CATALOGUE = Path(__file__).with_name("plank_herb_new_sources_20261130.json")


class FieldParser(HTMLParser):
    """Read labelled result blocks; ignore images and unrelated page metadata."""

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.depth = 0
        self.capture_depth = None
        self.parts = []
        self.blocks = []

    def handle_starttag(self, tag, attrs):
        if tag == "div":
            self.depth += 1
            if "co_box_s" in dict(attrs).get("class", "").split() and self.capture_depth is None:
                self.capture_depth = self.depth
                self.parts = []
        if self.capture_depth is not None and tag == "br":
            self.parts.append(" ")

    def handle_endtag(self, tag):
        if tag == "div":
            if self.depth == self.capture_depth:
                self.blocks.append(re.sub(r"\s+", " ", "".join(self.parts)).strip())
                self.capture_depth = None
            self.depth -= 1

    def handle_data(self, data):
        if self.capture_depth is not None:
            self.parts.append(data)


def fields(document):
    parser = FieldParser()
    parser.feed(document.decode("utf8"))
    result = {}
    for block in parser.blocks:
        match = re.match(r"^(釣行日|場所|釣り人|釣種|釣果|タックル)\s*(.*)$", block)
        if match:
            if match[1] in result:
                raise ValueError("Repeated structured result label")
            result[match[1]] = match[2]
    return result


def sha(data):
    return hashlib.sha256(data).hexdigest()


def fishing_day(value):
    normalized = unicodedata.normalize("NFKC", value)
    match = re.match(r"(\d{4})年\s*(\d{1,2})月\s*(\d{1,2})日", normalized)
    if not match:
        return None
    return date(*map(int, match.groups())).isoformat()


def window(value):
    normalized = unicodedata.normalize("NFKC", value)
    match = re.search(r"(?<!\d)(\d{1,2}):(\d{2})\s*[~〜～–-]\s*(\d{1,2}):(\d{2})(?!\d)", normalized)
    if not match:
        return None
    h1, m1, h2, m2 = map(int, match.groups())
    if max(h1, h2) > 23 or max(m1, m2) > 59:
        raise ValueError("Invalid source clock")
    elapsed = ((h2 * 60 + m2) - (h1 * 60 + m1)) * 60
    if elapsed <= 0:
        raise ValueError("Overnight/zero window needs separate review")
    return {
        "start_clock": f"{h1:02}:{m1:02}",
        "end_clock": f"{h2:02}:{m2:02}",
        "seconds": elapsed,
        "scope": "reported_outing_clock_not_active_rod_hours",
    }


def load_batch(raw_root, factory, catalogue_path=CATALOGUE):
    catalogue = json.loads(catalogue_path.read_text())
    assets = catalogue["assets"]
    if sum(a["bytes"] for a in assets) > catalogue["download_budget_bytes"]:
        raise ValueError("Bounded pilot budget exceeded")
    documents = {}
    for asset in assets + [catalogue["annotations"]]:
        path = Path(asset["path"])
        if path.is_absolute() or ".." in path.parts:
            raise ValueError("Unsafe pinned path")
        data = (raw_root / path).read_bytes()
        if len(data) != asset["bytes"] or sha(data) != asset["sha256"]:
            raise ValueError("Pinned source/annotation mismatch")
        documents[asset["path"]] = data
    annotations = json.loads(documents[catalogue["annotations"]["path"]])
    indexed = {a["path"]: a for a in assets}
    rows = []
    seen = set()
    for review in annotations:
        asset = indexed[review["asset_path"]]
        if review["report_id"] in seen:
            raise ValueError("Same report cannot produce new independent trips")
        seen.add(review["report_id"])
        source = fields(documents[review["asset_path"]])
        if (
            sha(json.dumps(source, sort_keys=True, ensure_ascii=False).encode())
            != review["structured_fields_sha256"]
        ):
            raise ValueError("Reviewed fields changed")
        day = fishing_day(source["釣行日"])
        if day != review["fishing_date"] or window(source["釣行日"]) != review["reported_window"]:
            raise ValueError("Pinned date/window review differs")
        target = catalogue["target_profiles"][review["target_profile"]]
        if not any(label in source.get("釣種", "") for label in target["source_labels"]):
            raise ValueError("Caught fish must not silently become a target")
        count = review.get("personal_target_count")
        if count is not None and (
            isinstance(count, bool) or not isinstance(count, int) or count < 0
        ):
            raise ValueError("Invalid personal catch count")
        if count is not None and not re.search(
            r"(?<!\d)" + str(count) + r"匹", unicodedata.normalize("NFKC", source["釣果"])
        ):
            raise ValueError("Personal catch count not found in source outcome field")
        source_author_hash = sha(("kishinami-reported-angler:" + source.get("釣り人", "")).encode())
        clock = review["reported_window"]
        masks = {
            "explicit_target_profile": True,
            "personal_target_point_count": count is not None,
            "personal_target_zero": count == 0,
            "reported_outing_clock": clock is not None,
            "personal_target_count_clock_association": count is not None and clock is not None,
            "individual_active_rod_hour_cpue": False,
            "product_export": False,
            "independent_session_quota": False,
        }
        context = {
            "source_url": asset["url"],
            "source_asset_path": asset["path"],
            "source_asset_sha256": asset["sha256"],
            "structured_fields_sha256": review["structured_fields_sha256"],
            "review_id": review["report_id"],
            "source_report_cluster": review["report_id"],
            "reported_angler_field_cluster": source_author_hash,
            "angler_cluster_meaning": "hashed_reported_field_not_verified_global_person",
            "source_primary_target_labels": [
                label for label in target["source_labels"] if label in source["釣種"]
            ],
            "reported_window": clock,
            "active_effort_seconds": None,
            "conditional_target_profile": copy.deepcopy(target),
            "reviewed_facts": copy.deepcopy(review),
            "use_masks": masks,
            "outcome_scope": "personal"
            if count is not None
            else "party_or_multiple_personal_components",
            "shared_outing_cluster": review["report_id"],
            "fishing_method": review["method"],
            "rights_status": "licence_unresolved_facts_only_research_quarantine_no_product_export",
        }
        rows.append(
            factory(
                "kishinami_target_reports",
                review["report_id"],
                "angling_report",
                "Eurasia",
                review["waterbody_key"],
                country="JP",
                local_date=day,
                outcomes={
                    "personal_target_count": count,
                    "additional_reported_outcomes": copy.deepcopy(review.get("other_outcomes", [])),
                },
                target_taxa=[target["taxon"]],
                rate_ready=False,
                flags=[
                    "self_selected_staff_report",
                    "source_licence_unresolved",
                    "reported_clock_not_active_effort",
                ]
                + review.get("flags", []),
                context=context,
            )
        )
    groups = {}
    for group in ("planktivores", "herbivores"):
        members = [r for r in rows if r["context"]["conditional_target_profile"]["group"] == group]
        groups[group] = {
            "reports": len(members),
            "personal_count_reports": sum(
                r["outcomes"]["personal_target_count"] is not None for r in members
            ),
            "personal_count_clock_reports": sum(
                r["context"]["use_masks"]["personal_target_count_clock_association"]
                for r in members
            ),
            "personal_zero_reports": sum(
                r["outcomes"]["personal_target_count"] == 0 for r in members
            ),
        }
    audit = {
        "reports": len(rows),
        "groups": groups,
        "source_assets": len(assets),
        "source_bytes": sum(a["bytes"] for a in assets),
        "download_budget_bytes": catalogue["download_budget_bytes"],
        "independent_quota_added": 0,
        "annotation_sha256": catalogue["annotations"]["sha256"],
        "method_reports": dict(Counter(r["context"]["fishing_method"] for r in rows)),
        "note": "Personal outcomes within report/boat clusters remain linked; no ranges or party totals split into synthetic sessions. Ayu captures can reflect territorial response, not food intake.",
    }
    return rows, audit, copy.deepcopy(assets)
