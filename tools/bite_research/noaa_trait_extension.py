"""Offline three-trait extension of frozen 2022/2023 NOAA interview cohorts."""

from __future__ import annotations

import copy
import hashlib
import json
from pathlib import Path

from . import noaa_historical_pilot, noaa_sessions

ROOT = Path(__file__).resolve().parents[2]
REVIEW = Path(__file__).with_suffix(".json")
TARGETS = {
    "noaa_sp_code:8850030302": ("ATLANTIC MACKEREL", "Scomber scombrus"),
    "noaa_sp_code:8836010101": ("STRIPED MULLET", "Mugil cephalus"),
    "noaa_sp_code:8836010102": ("WHITE MULLET", "Mugil curema"),
}


def identity(row):
    return row["source_id"], row["unit_key"]


def target_names(row):
    context = row["context"]
    pairs = zip(context["source_target_codes"], context["source_target_labels"], strict=True)
    names = set()
    for code, label in pairs:
        if code in TARGETS:
            if label != TARGETS[code][0]:
                raise ValueError("Exact target code/label conflict")
            names.add(TARGETS[code][1])
    return sorted(names)


def checked_pins(review, repo_root, data_root):
    for pin in review["pins"]:
        relative = Path(pin["path"])
        if relative.is_absolute() or ".." in relative.parts:
            raise ValueError("Unsafe pin path")
        if relative.parts[0] == "research-data":
            resolved = data_root.joinpath(*relative.parts[1:])
        else:
            resolved = repo_root / relative
        if hashlib.sha256(resolved.read_bytes()).hexdigest() != pin["sha256"]:
            raise ValueError("Trait evidence SHA changed")


def summarize(rows):
    result = {}
    for code, (label, _name) in TARGETS.items():
        selected = [r for r in rows if code in r["context"]["source_target_codes"]]
        ready = [r for r in selected if r["rate_ready"]]
        result[code] = {
            "label": label,
            "raw_interviews": len(selected),
            "ready_interviews": len(ready),
            "ready_party_clusters": len(
                {
                    r["context"]["party_cluster_hash"]
                    for r in ready
                    if r["context"]["party_cluster_hash"]
                }
            ),
            "ready_whole_interview_zeros": sum(
                r["context"]["individual_unadjusted_total"] == 0 for r in ready
            ),
        }
    ready = [r for r in rows if r["rate_ready"]]
    return {
        "targets": result,
        "union_interviews": len(rows),
        "union_ready_interviews": len(ready),
        "union_ready_party_clusters": len(
            {
                r["context"]["party_cluster_hash"]
                for r in ready
                if r["context"]["party_cluster_hash"]
            }
        ),
    }


def split_extension(rows, existing_records):
    """Return fresh rows and taxonomy-only overlays; never mutate caller records."""
    existing = {}
    for row in existing_records:
        key = identity(row)
        if key in existing:
            raise ValueError("Duplicate destination identity")
        existing[key] = row
    seen = set()
    additions, overlays = [], []
    for row in rows:
        key = identity(row)
        if key in seen:
            raise ValueError("Duplicate source identity")
        seen.add(key)
        names = target_names(row)
        if not names:
            continue
        proof = {
            "version": 1,
            "reviewed_taxa": names,
            "scope": "typical_profile_not_observed_individual_diet",
            "life_stage": "unknown",
        }
        if key in existing:
            overlays.append(
                {"source_id": key[0], "unit_key": key[1], "target_taxa": names, "review": proof}
            )
        else:
            addition = copy.deepcopy(row)
            addition["target_taxa"] = sorted(set(addition.get("target_taxa", [])) | set(names))
            addition["context"]["noaa_trait_extension_review"] = proof
            additions.append(addition)
    return additions, overlays


def apply_overlays(records, overlays):
    """Atomic taxonomy union, preserving catch/effort/date/geo and other context."""
    destinations = {}
    for row in records:
        key = identity(row)
        if key in destinations:
            raise ValueError("Duplicate destination identity")
        destinations[key] = row
    pending = []
    seen = set()
    for overlay in overlays:
        key = identity(overlay)
        if key in seen:
            raise ValueError("Duplicate overlay identity")
        seen.add(key)
        if key not in destinations:
            raise ValueError("Missing overlay destination")
        row = destinations[key]
        names = overlay["target_taxa"]
        if not isinstance(names, list) or not set(names) <= {v[1] for v in TARGETS.values()}:
            raise ValueError("Unreviewed overlay taxa")
        if set(names) != set(target_names(row)):
            raise ValueError("Destination target evidence changed")
        if not isinstance(row.get("target_taxa"), list) or not isinstance(row.get("context"), dict):
            raise ValueError("Invalid destination shape")
        if "noaa_trait_extension_review" in row["context"]:
            raise ValueError("Existing trait review cannot be overwritten")
        pending.append(
            (row, sorted(set(row["target_taxa"]) | set(names)), copy.deepcopy(overlay["review"]))
        )
    for row, names, proof in pending:
        row["target_taxa"] = names
        row["context"]["noaa_trait_extension_review"] = proof
    return {"attached": len(pending)}


def load_extension(root, factory, existing_records=None, *, repo_root=ROOT, data_root=None):
    """Return (additions, overlays, audit); reuse assets, no new inventory entries."""
    root, repo_root = Path(root), Path(repo_root)
    data_root = Path(data_root) if data_root is not None else root.parent
    review = json.loads(REVIEW.read_text())
    checked_pins(review, repo_root, data_root)
    manifest = json.loads((root / "manifest.json").read_text())
    assets = manifest["archives"]
    if (
        manifest.get("status") != "complete"
        or len(assets) != 2
        or {a["year"] for a in assets} != {2022, 2023}
    ):
        raise ValueError("Incomplete historical source manifest")
    payloads = []
    for asset in assets:
        if asset["sha256"] != noaa_historical_pilot.ARCHIVE_PINS.get(asset["year"]):
            raise ValueError("Unreviewed archive")
        path = Path(asset["path"])
        if path.name != str(path):
            raise ValueError("Unsafe archive path")
        data = (root / path).read_bytes()
        noaa_sessions.verify(data, asset)
        noaa_historical_pilot.checked_archive(data, asset["year"])
        payloads.append((asset["year"], data))
    rows, old, by_year = [], [], {}
    for year, payload in payloads:

        def actual_factory(_source, *args, actual_year=year, **kwargs):
            return factory(f"noaa_mrip{actual_year}", *args, **kwargs)

        batch, _ = noaa_sessions.prepare(payload, actual_factory, year=year)
        old_candidates = [
            row
            for row in batch
            if set(row["context"]["source_target_codes"]) & noaa_historical_pilot.TARGETS.keys()
        ]
        old.extend(noaa_historical_pilot.reviewed_candidates(copy.deepcopy(old_candidates)))
        selected = [row for row in batch if target_names(row)]
        rows.extend(selected)
        by_year[str(year)] = summarize(selected)
    if len(old) != 216:
        raise ValueError("Frozen old cohort count changed")
    additions, overlays = split_extension(
        rows, old if existing_records is None else existing_records
    )
    audit = {
        "years": by_year,
        "combined": summarize(rows),
        "frozen_old_interviews": len(old),
        "additions": len(additions),
        "taxonomy_overlays": len(overlays),
        "reused_archive_assets": assets,
        "new_inventory_entries": 0,
        "new_download_bytes": 0,
        "quota_added": 0,
    }
    return additions, overlays, audit
