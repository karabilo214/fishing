"""Append-only exact-target extension of six pinned MRIP cohorts, offline only."""

from __future__ import annotations

import copy
import hashlib
import io
import json
import re
import zipfile
from collections import Counter, defaultdict
from pathlib import Path

from . import noaa_recent_pilot as recent
from . import noaa_sessions as sessions
from .noaa_unmapped_target_frequency import observed_provenance

ROOT = Path(__file__).resolve().parents[2]
REVIEW = Path(__file__).with_suffix(".json")
CONTEXT_FIELD = "noaa_mixed_exact_target_extension_20261130"
EXACT_TARGETS = {
    "noaa_sp_code:8777020102": ("BLUE CATFISH", "Ictalurus furcatus"),
    "noaa_sp_code:8835430201": ("PINFISH", "Lagodon rhomboides"),
}


def identity(row):
    return row["source_id"], row["unit_key"]


def checked_targets(context, targets):
    selected = {}
    for code, label in zip(
        context["source_target_codes"], context["source_target_labels"], strict=True
    ):
        if code not in targets:
            continue
        target = targets[code]
        if label != target["source_label"]:
            raise ValueError("Exact reviewed target code/label conflict")
        selected[code] = target["scientific_name"]
    return selected


def draft_factory(source, key, kind, region, waterbody, **values):
    return {
        "source_id": source,
        "unit_key": str(key),
        "kind": kind,
        "region": region,
        "waterbody_key": waterbody,
        "target_taxa": [],
        "target_group_override": None,
        **values,
    }


def prepare_archive(payload, year, targets):
    result = []
    seen = set()
    with zipfile.ZipFile(io.BytesIO(payload)) as archive:
        if sum(i.file_size for i in archive.infolist()) > sessions.UNPACKED_LIMIT:
            raise ValueError("Unpacked archive exceeds bound")
        members = {}
        for name in archive.namelist():
            match = re.fullmatch(
                r"(trip|catch)_" + str(year) + r"([1-6])\.csv", Path(name).name.lower()
            )
            if match:
                key = (match[1], int(match[2]))
                if key in members:
                    raise ValueError("Duplicate wave partition")
                members[key] = name
        waves = sorted({wave for _, wave in members})
        if not waves:
            raise ValueError("Archive year partitions absent")
        for wave in waves:
            if not all((kind, wave) in members for kind in ["trip", "catch"]):
                raise ValueError("Incomplete wave")
            trips = []
            for t in sessions.csv_rows(archive, members["trip", wave], recent.CORE_FIELDS):
                pairs = [
                    (
                        "noaa_sp_code:" + str(t.get(k, "")).strip(),
                        sessions.text(t.get(k + "_common")),
                    )
                    for k in ["prim1", "prim2"]
                    if sessions.text(t.get(k))
                ]
                selected = checked_targets(
                    {
                        "source_target_codes": [c for c, _ in pairs],
                        "source_target_labels": [label for _, label in pairs],
                    },
                    targets,
                )
                if selected:
                    trips.append(t)
            ids = {t["id_code"] for t in trips}
            catches = [
                c
                for c in sessions.csv_rows(
                    archive, members["catch", wave], {"id_code", "sp_code", "tot_cat"}
                )
                if c["id_code"] in ids
            ]
            raw = {sessions.hashed(f"noaa_mrip|{year}|{wave}|{t['id_code']}"): t for t in trips}
            statuses = defaultdict(set)
            for c in catches:
                statuses[c["id_code"]].add(recent.imp_status(c.get("imp_rec"), "imp_rec" in c))

            def actual_factory(_source, *args, **kwargs):
                return draft_factory(f"noaa_mrip{year}", *args, **kwargs)

            normalized, _ = sessions.normalize(trips, catches, actual_factory, year=year, wave=wave)
            for row in normalized:
                if identity(row) in seen:
                    raise ValueError("Repeated targeted interview")
                seen.add(identity(row))
                t = raw[row["unit_key"]]
                qualified = observed_provenance(t, statuses[t["id_code"]], row, year)
                original_ready = row["rate_ready"]
                row["rate_ready"] = original_ready and qualified
                if not qualified:
                    row["flags"] = sorted(
                        set(row["flags"]) | {"historical_observed_provenance_unresolved_or_imputed"}
                    )
                selected = checked_targets(row["context"], targets)
                row["target_taxa"] = sorted(set(selected.values()))
                row["context"][CONTEXT_FIELD] = {
                    "source_year": year,
                    "exact_reviewed_targets": selected,
                    "candidate_typical_group": "mixed_feeders",
                    "typical_profile_not_measured_individual_diet": True,
                    "size_stage_and_food_availability": "unknown unless separately observed; not a readiness veto",
                    "strict_observed_qualified": qualified,
                    "protocol_ready_before_original_year_mask": original_ready,
                    "source_original_collection_year": recent.original_year(t["id_code"]),
                    "source_trip_imp_status": recent.imp_status(t.get("imp_rec"), "imp_rec" in t),
                    "source_catch_imp_statuses": sorted(statuses[t["id_code"]]),
                    "limits": "Marine/brackish survey frame; no freshwater transfer, source interview day is not fishing start. Unknown age is not assumed adult or juvenile. No individual diet claimed.",
                }
                result.append(row)
    return result


def verify_inputs(root, data_root, review):
    allpins = review["pins"] + review["archives"]
    paths = set()
    for pin in allpins:
        path = Path(pin["path"])
        if path.is_absolute() or ".." in path.parts:
            raise ValueError("Unsafe evidence path")
        if str(path) in paths:
            raise ValueError("Repeated evidence path")
        paths.add(str(path))
        file = (
            data_root.joinpath(*path.parts[1:]) if path.parts[0] == "research-data" else root / path
        )
        payload = file.read_bytes()
        if hashlib.sha256(payload).hexdigest() != pin["sha256"]:
            raise ValueError("Pinned input changed")
        if "bytes" in pin and len(payload) != pin["bytes"]:
            raise ValueError("Archive size changed")
    if (
        len(review["archives"]) != 6
        or len({a["year"] for a in review["archives"]}) != 6
        or len({a["sha256"] for a in review["archives"]}) != 6
    ):
        raise ValueError("Incomplete or duplicate six-year archive selection")
    if (
        hashlib.sha256((data_root / "noaa-20261130/readme.pdf").read_bytes()).hexdigest()
        != recent.READ_ME_SHA
    ):
        raise ValueError("Original-year protocol pin mismatch")


def summarize(rows, targets):
    by_target = {code: Counter() for code in targets}
    target_parties = defaultdict(set)
    union_parties = set()
    for row in rows:
        selected = checked_targets(row["context"], targets)
        party = row["context"]["party_cluster_hash"]
        for code in selected:
            by_target[code]["raw_target_interviews"] += 1
            by_target[code]["strict_ready_observed_interviews"] += row["rate_ready"]
            if row["rate_ready"] and party:
                target_parties[code].add(party)
        if row["rate_ready"] and party:
            union_parties.add(party)
    return {
        "candidate_interviews": len(rows),
        "strict_ready_observed_interviews": sum(r["rate_ready"] for r in rows),
        "strict_ready_observed_party_clusters": len(union_parties),
        "candidate_by_year": dict(
            Counter(r["context"][CONTEXT_FIELD]["source_year"] for r in rows)
        ),
        "strict_ready_by_year": dict(
            Counter(r["context"][CONTEXT_FIELD]["source_year"] for r in rows if r["rate_ready"])
        ),
        "by_target": [
            {
                "source_code": code,
                "source_label": targets[code]["source_label"],
                **dict(by_target[code]),
                "strict_ready_observed_party_clusters": len(target_parties[code]),
            }
            for code in targets
        ],
        "all_partial_nonready_preserved": sum(not r["rate_ready"] for r in rows),
    }


def split_candidates(rows, existing_records, targets):
    existing = {}
    for row in existing_records:
        if identity(row) in existing:
            raise ValueError("Existing corpus has duplicate identity")
        existing[identity(row)] = row
    additions = []
    overlays = []
    for candidate in rows:
        old = existing.get(identity(candidate))
        if old is None:
            additions.append(candidate)
            continue
        selected = checked_targets(old["context"], targets)
        if selected != candidate["context"][CONTEXT_FIELD]["exact_reviewed_targets"]:
            raise ValueError("Existing source target declarations do not match pinned interview")
        review = candidate["context"][CONTEXT_FIELD]
        prior = old["context"].get(CONTEXT_FIELD)
        if prior is not None and prior != review:
            raise ValueError("Existing extension context conflict")
        names = sorted(set(candidate["target_taxa"]) - set(old.get("target_taxa", [])))
        if names or prior is None:
            overlays.append(
                {
                    "source_id": old["source_id"],
                    "unit_key": old["unit_key"],
                    "expected_target_taxa": list(old.get("target_taxa", [])),
                    "target_taxa_additions": names,
                    "context_addition": copy.deepcopy(review),
                    "expected_source_targets": sorted(selected.items()),
                }
            )
    return additions, overlays


def apply_overlays(records, overlays):
    index = {}
    for row in records:
        if identity(row) in index:
            raise ValueError("Duplicate destination")
        index[identity(row)] = row
    jobs = []
    seen = set()
    for overlay in overlays:
        key = identity(overlay)
        if key in seen:
            raise ValueError("Duplicate overlay")
        seen.add(key)
        if key not in index:
            raise ValueError("Missing overlay destination")
        row = index[key]
        if row.get("target_taxa", []) != overlay["expected_target_taxa"]:
            raise ValueError("Target taxonomy changed before overlay")
        pairs = list(
            zip(
                row["context"]["source_target_codes"],
                row["context"]["source_target_labels"],
                strict=True,
            )
        )
        for code, name in overlay["expected_source_targets"]:
            if code not in EXACT_TARGETS or EXACT_TARGETS[code][1] != name:
                raise ValueError("Unreviewed overlay code or scientific identity")
            if (code, EXACT_TARGETS[code][0]) not in pairs:
                raise ValueError("Source target changed before overlay")
        selected_names = {name for _, name in overlay["expected_source_targets"]}
        if not set(overlay["target_taxa_additions"]) <= selected_names:
            raise ValueError("Taxonomy overlay adds an undeclared target")
        if overlay["context_addition"]["exact_reviewed_targets"] != dict(
            overlay["expected_source_targets"]
        ):
            raise ValueError("Overlay source review differs from declared target set")
        prior = row["context"].get(CONTEXT_FIELD)
        if prior is not None and prior != overlay["context_addition"]:
            raise ValueError("Would overwrite existing review context")
        jobs.append((row, overlay))
    for row, overlay in jobs:
        row["target_taxa"] = sorted(
            set(row.get("target_taxa", [])) | set(overlay["target_taxa_additions"])
        )
        row["context"][CONTEXT_FIELD] = copy.deepcopy(overlay["context_addition"])
    return len(jobs)


def load_extension(factory, existing_records, *, root=ROOT, data_root=None, review_path=REVIEW):
    root = Path(root)
    data_root = Path(data_root) if data_root is not None else root / "research-data"
    review = json.loads(Path(review_path).read_text())
    actual_targets = {
        code: (t["source_label"], t["scientific_name"]) for code, t in review["targets"].items()
    }
    if actual_targets != EXACT_TARGETS:
        raise ValueError("Frozen two-target selection changed")
    verify_inputs(root, data_root, review)
    rows = []
    for archive in sorted(review["archives"], key=lambda a: a["year"]):
        relative = Path(archive["path"])
        payload = data_root.joinpath(*relative.parts[1:]).read_bytes()
        rows.extend(prepare_archive(payload, archive["year"], review["targets"]))
    if len({identity(r) for r in rows}) != len(rows):
        raise ValueError("Repeated extension identity")
    audit = summarize(rows, review["targets"])
    if audit["by_target"] != review["expected_by_target"]:
        raise ValueError("Target frequency changed")
    additions, overlays = split_candidates(rows, existing_records, review["targets"])
    # No caller factory invoked until every input and destination check has passed.
    output = []
    for row in additions:
        values = {
            k: copy.deepcopy(v)
            for k, v in row.items()
            if k not in {"source_id", "unit_key", "kind", "region", "waterbody_key"}
        }
        output.append(
            factory(
                row["source_id"],
                row["unit_key"],
                row["kind"],
                row["region"],
                row["waterbody_key"],
                **values,
            )
        )
    audit.update(
        new_records=len(output),
        taxonomy_overlays=len(overlays),
        new_HTTP_requests=0,
        new_archives=0,
        new_inventory_assets=0,
        quota_claimed=0,
    )
    assets = [
        {
            **a,
            "source": f"noaa_mrip{a['year']}",
            "inventory_action": "reuse_existing_asset_only",
            "license": "US-government-public-use",
            "attribution": "NOAA Fisheries MRIP public-use survey data; existing pinned annual archive.",
        }
        for a in review["archives"]
    ]
    return output, overlays, audit, assets
