"""Load a bounded facts-only pilot of directed grass/bigheaded carp reports."""

from __future__ import annotations

import copy
import hashlib
import html
import json
import re
from collections import Counter
from datetime import date
from pathlib import Path

CATALOGUE = Path(__file__).with_name("ru_ua_herb_plank_candidates.json")


def plain(document):
    text = document.decode("utf8")
    text = re.sub(r"<(script|style)\b.*?</\1>", "", text, flags=re.S | re.I)
    return re.sub(r"\s+", " ", html.unescape(re.sub("<[^>]+>", " ", text)))


def fragment(document, locator):
    if locator.startswith("photo_report:"):
        parts = re.split(r"Фотоотчёт №(\d+)", plain(document))
        chunks = {int(parts[i]): parts[i + 1] for i in range(1, len(parts), 2)}
        return chunks[int(locator.split(":")[1])]
    if locator.startswith("message:"):
        message_id = locator.split(":")[1]
        if f'id="{message_id}"' not in document.decode("utf8"):
            raise ValueError("Pinned message locator missing")
    return plain(document)


def validate_facts(facts):
    for field in (
        "target_landed_count",
        "target_count_lower_bound",
        "target_lost_count",
        "target_bite_count",
        "caught_count",
        "lost_count",
        "reported_party_size",
        "reported_rod_count",
        "target_rod_count",
        "reported_window_seconds",
    ):
        value = facts.get(field)
        if value is not None and (
            isinstance(value, bool) or not isinstance(value, int) or value < 0
        ):
            raise ValueError("Invalid reviewed count/window")
    if facts.get("reported_window_seconds") == 0:
        raise ValueError("Zero clock window")
    if facts.get("local_date"):
        date.fromisoformat(facts["local_date"])
        if not facts.get("date_basis"):
            raise ValueError("Fishing date needs an explicit basis")
    for field in ("target_single_fish_masses_kg", "target_single_fish_mass_range_kg"):
        if field in facts and any(
            isinstance(v, bool) or not isinstance(v, (int, float)) or v <= 0 for v in facts[field]
        ):
            raise ValueError("Invalid mass facts")


def load_batch(raw_root, factory, catalogue_path=CATALOGUE):
    catalogue = json.loads(catalogue_path.read_text())
    documents = {}
    assets = catalogue["assets"]
    if sum(a["bytes"] for a in assets) > catalogue["download_budget_bytes"]:
        raise ValueError("Pilot budget exceeded")
    for asset in assets:
        path = Path(asset["path"])
        if path.is_absolute() or ".." in path.parts:
            raise ValueError("Unsafe asset path")
        data = (raw_root / path).read_bytes()
        if len(data) != asset["bytes"] or hashlib.sha256(data).hexdigest() != asset["sha256"]:
            raise ValueError("Pinned source asset mismatch")
        documents[asset["path"]] = data
    indexed = {a["path"]: a for a in assets}
    annotation = catalogue["reviewed_reports_asset"]
    annotation_path = Path(annotation["path"])
    if annotation_path.is_absolute() or ".." in annotation_path.parts:
        raise ValueError("Unsafe annotation path")
    annotation_data = (raw_root / annotation_path).read_bytes()
    if (
        len(annotation_data) != annotation["bytes"]
        or hashlib.sha256(annotation_data).hexdigest() != annotation["sha256"]
    ):
        raise ValueError("Pinned facts annotation mismatch")
    reviews = json.loads(annotation_data)
    records = []
    identities = set()
    for review in reviews:
        identity = (review["asset_path"], review["locator"])
        if identity in identities:
            raise ValueError("Repeated source report")
        identities.add(identity)
        asset = indexed[review["asset_path"]]
        if review["source_asset_sha256"] != asset["sha256"] or review["source_url"] != asset["url"]:
            raise ValueError("Review origin differs from pinned asset")
        body = fragment(documents[review["asset_path"]], review["locator"])
        if hashlib.sha256(body.encode()).hexdigest() != review["source_reviewed_fragment_sha256"]:
            raise ValueError("Reviewed fragment mismatch")
        facts = copy.deepcopy(review["facts"])
        validate_facts(facts)
        target_profile = catalogue["feeding_profiles"].get(facts.get("target_profile"))
        if target_profile and not review["explicit_target_labels"]:
            raise ValueError("Catch is not an explicit target")
        if facts.get("target_profile") == "grass_carp" and not any(
            label in {"белый амур", "білий амур"} for label in review["explicit_target_labels"]
        ):
            raise ValueError("Unqualified amur cannot establish grass carp")
        source = (
            "gidroplankton_target_pilot"
            if review["locator"].startswith("photo_report:")
            else (
                "rybalka_target_pilot"
                if review["locator"].startswith("message:")
                else "nameste_target_pilot"
            )
        )
        context = {
            "review_id": review["review_id"],
            "source_url": review["source_url"],
            "source_asset_path": review["asset_path"],
            "source_asset_sha256": asset["sha256"],
            "source_fragment_sha256": review["source_reviewed_fragment_sha256"],
            "source_locator": review["locator"],
            "source_primary_target_labels": copy.deepcopy(review["explicit_target_labels"]),
            "catch_scope": review["catch_scope"],
            "reviewed_facts": facts,
            "conditional_target_profile": copy.deepcopy(target_profile),
            "conditional_caught_profile": copy.deepcopy(
                catalogue["feeding_profiles"].get(facts.get("caught_profile"))
            ),
            "reported_window_seconds": facts.get("reported_window_seconds"),
            "rights_status": review["rights_status"],
        }
        records.append(
            factory(
                source,
                review["locator"],
                "angling_report",
                "Eurasia",
                f"{facts.get('country', 'unresolved')}:unresolved:{review['review_id']}",
                country=facts.get("country"),
                local_date=facts.get("local_date"),
                outcomes={"reviewed_report_facts": facts},
                target_taxa=["Ctenopharyngodon idella"]
                if facts.get("target_profile") == "grass_carp"
                else [],
                rate_ready=False,
                flags=[
                    "factual_research_quarantine_no_product_export",
                    "self_selected_report_sampling_frame_unknown",
                    "individual_active_effort_not_established",
                ]
                + facts.get("flags", []),
                context=context,
            )
        )
    audit = {
        "reports": len(records),
        "source_assets": len(assets),
        "source_bytes": sum(a["bytes"] for a in assets),
        "download_budget_bytes": catalogue["download_budget_bytes"],
        "explicit_target_reports_by_group": dict(
            Counter(
                r["context"]["conditional_target_profile"]["feeding_group"]
                for r in records
                if r["context"]["conditional_target_profile"]
            )
        ),
        "explicit_target_exact_count_reports": sum(
            r["context"]["conditional_target_profile"] is not None
            and r["context"]["reviewed_facts"].get("target_landed_count") is not None
            for r in records
        ),
        "explicit_target_exact_count_clock_window_reports": sum(
            r["context"]["conditional_target_profile"] is not None
            and r["context"]["reviewed_facts"].get("target_landed_count") is not None
            and r["context"]["reported_window_seconds"] is not None
            for r in records
        ),
        "fishing_date_reports": sum(r["local_date"] is not None for r in records),
        "reported_clock_or_duration_windows": sum(
            r["context"]["reported_window_seconds"] is not None for r in records
        ),
        "independent_quota_added": 0,
        "rights_status": catalogue["rights_status"],
        "unit_note": "Report submissions, not fish counts or synthetic individual/day sessions; partial zeros and dates remain separate.",
    }
    return records, audit, copy.deepcopy(assets)
