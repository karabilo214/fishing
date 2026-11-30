"""Attach reviewed country context to exact source river labels, never points."""

import copy
import hashlib
import json
from pathlib import Path

REVIEW = Path(__file__).with_name("ayu_country_review.json")


def attach(rows, data_root, review_path=None):
    review_path = Path(review_path or REVIEW)
    review = json.loads(review_path.read_text())
    asset = review["raw_asset"]
    raw = (Path(data_root) / review["raw_root"] / asset["path"]).read_bytes()
    if len(raw) != asset["bytes"] or hashlib.sha256(raw).hexdigest() != asset["sha256"]:
        raise ValueError("Country reference source pin changed")
    reference_sha = hashlib.sha256(review_path.read_bytes()).hexdigest()
    labels = set(review["exact_single_river_labels"])
    changes = []
    for row in rows:
        if row["source_id"] != review["source_id"]:
            continue
        context = row["context"]
        label = context.get("source_waterbody_label")
        if label not in labels or row["kind"] == "non_fishing_diary_entry":
            continue
        if row.get("country") not in (None, review["country"]) or row["region"] not in (
            "Unresolved",
            review["region"],
        ):
            raise ValueError("Existing geography conflicts with country review")
        evidence = {
            "review_sha256": reference_sha,
            "source_asset_sha256": asset["sha256"],
            "source_label": label,
            "resolution": "country_only_from_reviewed_river_name",
            "official_waterbody_identity_resolved": False,
            "coordinates_added": False,
        }
        if context.get("place_country_review") not in (None, evidence):
            raise ValueError("Existing country evidence conflicts")
        changes.append((row, evidence))
    for row, evidence in changes:
        row["country"] = review["country"]
        row["region"] = review["region"]
        row["context"]["country"] = review["country"]
        row["context"]["place_country_review"] = copy.deepcopy(evidence)
    return {
        "country_context_units": len(changes),
        "rate_ready_country_context_units": sum(row["rate_ready"] for row, _ in changes),
        "review_sha256": reference_sha,
        "coordinates_added": 0,
        "weather_requests": 0,
    }
