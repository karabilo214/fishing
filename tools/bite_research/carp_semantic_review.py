"""Join reviewed source-specific semantics without mutating frozen header facts."""

import copy
import json
from pathlib import Path


def apply(records, review_path=None):
    review = json.loads(
        Path(
            review_path or Path(__file__).with_name("carp_semantic_review_20261130.json")
        ).read_text()
    )
    lookup = {(r["source_id"], r["report_id"]): r for r in review["records"]}
    output = copy.deepcopy(records)
    for row in output:
        evidence = lookup.get((row.get("source_id"), row.get("report_id")))
        if evidence is None:
            continue
        if row.get("source_sha256") != evidence["source_sha256"]:
            raise ValueError("Semantic review source SHA mismatch")
        context = row.setdefault("context", {})
        if "carp_semantic_review" in context:
            raise ValueError("Semantic review already attached")
        context["carp_semantic_review"] = copy.deepcopy(evidence)
    return output
