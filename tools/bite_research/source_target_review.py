"""Resolve explicitly reviewed survey target codes without guessing from catches."""

from __future__ import annotations

import json
from collections import Counter
from pathlib import Path

NOAA_REVIEW = Path(__file__).with_name("noaa_target_review.json")


def apply_noaa_target_review(rows, archive_sha256, *, review_path=NOAA_REVIEW):
    review = json.loads(review_path.read_text())
    if archive_sha256 != review["source_archive_sha256"]:
        raise ValueError("Target identities are not reviewed for this NOAA archive")
    mappings = {m["source_code"]: m for m in review["mappings"]}
    if len(mappings) != len(review["mappings"]):
        raise ValueError("Conflicting reviewed source target codes")
    resolved = Counter()
    unresolved = Counter()
    conflicts = 0
    for row in rows:
        if row["source_id"] != review["source_id"]:
            continue
        context = row["context"]
        codes = context["source_target_codes"]
        labels = context["source_target_labels"]
        flags = set(row["flags"])
        if len(codes) != len(labels):
            flags.add("target_review_code_label_alignment_unresolved")
            row["flags"] = sorted(flags)
            conflicts += 1
            continue
        names = set()
        pending = set()
        for source_code, label in zip(codes, labels, strict=True):
            code = source_code.removeprefix("noaa_sp_code:")
            mapping = mappings.get(code)
            if mapping is None:
                pending.add(source_code)
                continue
            if label and label.strip().upper() != mapping["expected_source_label"]:
                flags.add("target_review_code_label_conflict")
                conflicts += 1
                pending.add(source_code)
                continue
            names.add(mapping["scientific_name"])
        # Intent only: a caught scup does not turn a different target into scup effort.
        row["target_taxa"] = sorted(set(row["target_taxa"]) | names)
        context["target_taxonomy_review"] = {
            "version": review["version"],
            "reviewed_scientific_names": sorted(names),
            "unreviewed_source_target_codes": sorted(pending),
        }
        row["flags"] = sorted(flags)
        resolved.update(names)
        unresolved.update(pending)
    return {
        "review_version": review["version"],
        "source_archive_sha256": archive_sha256,
        "interviews_by_reviewed_target": dict(sorted(resolved.items())),
        "interviews_by_unreviewed_target_code": dict(sorted(unresolved.items())),
        "code_label_conflicts_or_alignment_failures": conflicts,
        "meaning": "Taxonomic intent review only; does not change effort, outcomes or rate readiness.",
    }
