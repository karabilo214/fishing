"""Attach country-only primary river references without changing fishing semantics."""

import copy
import json
from pathlib import Path


def attach_review(records, review_path=None):
    review = json.loads(
        Path(
            review_path or Path(__file__).with_name("katsuki_country_review_20261201.json")
        ).read_text()
    )
    result = copy.deepcopy(records)
    source_pins = {a["sha256"] for a in review["canonical_source_assets"]}
    for row in result:
        if row.get("source_id") != "katsuki_ayu_cached":
            continue
        context = row.get("context", {})
        label = row.get("source_river_label", context.get("source_river_label"))
        evidence = review["reviewed_exact_labels"].get(label)
        if evidence is None:
            continue
        source_sha = row.get("source_sha256", context.get("source_sha256"))
        if source_sha not in source_pins:
            raise ValueError("Country review source pin mismatch")
        if row.get("country") not in (None, "JP"):
            raise ValueError("Explicit non-JP country conflicts with primary river reference")
        if row.get("region") not in (None, "Unresolved", "Eurasia"):
            raise ValueError("Explicit region conflicts with primary river reference")
        context = row.setdefault("context", {})
        if "katsuki_country_reference" in context:
            raise ValueError("Country reference already attached")
        context["katsuki_country_reference"] = {
            **copy.deepcopy(evidence),
            "source_river_label": label,
            "country": "JP",
            "region": "Eurasia",
            "spatial_role": "river_name_reference_not_angler_position",
            "official_waterbody_id": None,
            "country_source": "Exact reported river label plus primary Japanese domestic river reference; no home/shop address.",
        }
        row["country"] = "JP"
        row["region"] = "Eurasia"
    return result
