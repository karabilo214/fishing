"""Offline append-only exact Mugil herbivore addon, separate frozen selection."""

from __future__ import annotations

import copy
import hashlib
import json
from collections import Counter
from pathlib import Path

from . import noaa_2015_2019_sessions as base
from . import noaa_mixed_extension as mixed

ROOT = Path(__file__).resolve().parents[2]
REVIEW = Path(__file__).with_suffix(".json")
NAMESPACE = "noaa_2015_2019_mugil_addon_20261130"
EXACT = {
    "noaa_sp_code:8836010101": ("STRIPED MULLET", "Mugil cephalus"),
    "noaa_sp_code:8836010102": ("WHITE MULLET", "Mugil curema"),
}


def digest(value):
    return hashlib.sha256(
        json.dumps(value, sort_keys=True, ensure_ascii=False).encode()
    ).hexdigest()


def resolve(root, data_root, path):
    relative = Path(path)
    if relative.is_absolute() or ".." in relative.parts:
        raise ValueError("Unsafe frozen path")
    return (
        data_root.joinpath(*relative.parts[1:])
        if relative.parts[0] == "research-data"
        else root / relative
    )


def verify(root, data_root, review):
    if {
        code: (t["source_label"], t["scientific_name"]) for code, t in review["targets"].items()
    } != EXACT:
        raise ValueError("Unapproved addon targets")
    frozen_bytes = resolve(root, data_root, review["frozen_selection_path"]).read_bytes()
    if hashlib.sha256(frozen_bytes).hexdigest() != review["frozen_selection_sha256"]:
        raise ValueError("Pre-extraction selection receipt changed")
    frozen = json.loads(frozen_bytes)
    for field in [
        "targets",
        "pins",
        "semantic_profile_pins",
        "semantic_mapping_pins",
        "identity_receipts",
    ]:
        if frozen[field] != review[field]:
            raise ValueError("Addon selection differs from pre-extraction receipt")
    for pin in review["pins"]:
        if (
            hashlib.sha256(resolve(root, data_root, pin["path"]).read_bytes()).hexdigest()
            != pin["sha256"]
        ):
            raise ValueError("Addon evidence changed")
    profiles = json.loads((root / "tools/bite_research/feeding_profiles.json").read_text())[
        "profiles"
    ]
    mappings = json.loads((root / "tools/bite_research/noaa_target_review.json").read_text())[
        "mappings"
    ]
    for pin in review["semantic_profile_pins"]:
        selected = [p for p in profiles if p["scientific_name"] == pin["scientific_name"]]
        if len(selected) != 1 or digest(selected[0]) != pin["entry_sha256"]:
            raise ValueError("Selected typical profile changed")
    for pin in review["semantic_mapping_pins"]:
        selected = [m for m in mappings if m["source_code"] == pin["source_code"]]
        if len(selected) != 1 or digest(selected[0]) != pin["entry_sha256"]:
            raise ValueError("Selected mapping changed")


def source_pairs(context):
    return sorted(
        [
            [code, label]
            for code, label in zip(
                context["source_target_codes"], context["source_target_labels"], strict=True
            )
        ],
        key=lambda p: (p[0], p[1] or ""),
    )


def split(rows, existing_records, targets, archive_sha):
    lookup = {}
    for record in existing_records:
        key = mixed.identity(record)
        if key in lookup:
            raise ValueError("Duplicate existing identity")
        lookup[key] = record
    additions = []
    overlays = []
    for row in rows:
        old = lookup.get(mixed.identity(row))
        if old is None:
            additions.append(row)
            continue
        if old["context"].get("source_original_archive", {}).get("sha256") != archive_sha:
            raise ValueError("Existing source archive provenance differs")
        if source_pairs(old["context"]) != source_pairs(row["context"]):
            raise ValueError("Existing target declaration differs")
        additions_taxa = sorted(
            set(mixed.checked_targets(row["context"], targets).values())
            - set(old.get("target_taxa", []))
        )
        context = row["context"][NAMESPACE]
        prior = old["context"].get(NAMESPACE)
        if prior is not None and prior != context:
            raise ValueError("Existing addon context conflict")
        if additions_taxa or prior is None:
            overlays.append(
                {
                    "source_id": row["source_id"],
                    "unit_key": row["unit_key"],
                    "expected_target_taxa": list(old.get("target_taxa", [])),
                    "target_taxa_additions": additions_taxa,
                    "expected_source_pairs": source_pairs(row["context"]),
                    "source_archive_sha256": archive_sha,
                    "context_addition": copy.deepcopy(context),
                }
            )
    return additions, overlays


def apply_overlays(records, overlays):
    lookup = {}
    for row in records:
        if mixed.identity(row) in lookup:
            raise ValueError("Duplicate destination")
        lookup[mixed.identity(row)] = row
    jobs = []
    seen = set()
    for overlay in overlays:
        key = mixed.identity(overlay)
        if key in seen or key not in lookup:
            raise ValueError("Duplicate or missing overlay destination")
        seen.add(key)
        row = lookup[key]
        if row.get("target_taxa", []) != overlay["expected_target_taxa"]:
            raise ValueError("Taxonomy changed before overlay")
        if source_pairs(row["context"]) != overlay["expected_source_pairs"]:
            raise ValueError("Source target changed before overlay")
        if (
            row["context"].get("source_original_archive", {}).get("sha256")
            != overlay["source_archive_sha256"]
        ):
            raise ValueError("Source archive changed before overlay")
        allowed = {
            EXACT[code][1]
            for code, label in overlay["expected_source_pairs"]
            if code in EXACT and label == EXACT[code][0]
        }
        if not set(overlay["target_taxa_additions"]) <= allowed:
            raise ValueError("Undeclared taxonomy addition")
        expected_review = {
            code: EXACT[code][1]
            for code, label in overlay["expected_source_pairs"]
            if code in EXACT and label == EXACT[code][0]
        }
        if overlay["context_addition"]["exact_reviewed_targets"] != expected_review:
            raise ValueError("Addon context would invent target identity")
        if (
            overlay["context_addition"]["primary_source_archive_sha256"]
            != overlay["source_archive_sha256"]
        ):
            raise ValueError("Addon context archive differs")
        prior = row["context"].get(NAMESPACE)
        if prior is not None and prior != overlay["context_addition"]:
            raise ValueError("Would overwrite addon namespace")
        jobs.append((row, overlay))
    for row, overlay in jobs:
        row["target_taxa"] = sorted(
            set(row.get("target_taxa", [])) | set(overlay["target_taxa_additions"])
        )
        row["context"][NAMESPACE] = copy.deepcopy(overlay["context_addition"])
    return len(jobs)


def party_set(rows):
    return {
        r["context"]["party_cluster_hash"]
        for r in rows
        if r["rate_ready"] and r["context"]["party_cluster_hash"]
    }


def prepare(path, base_targets, targets, archive_sha):
    combined = {**base_targets, **targets}
    if len(combined) != 6:
        raise ValueError("Base/addon code selections overlap")
    rows, years = base.prepare_archive(path, combined, archive_sha)
    baseline = [r for r in rows if mixed.checked_targets(r["context"], base_targets)]
    selected = [r for r in rows if mixed.checked_targets(r["context"], targets)]
    base_audit = mixed.summarize(baseline, base_targets)
    addon_audit = mixed.summarize(selected, targets)
    base_ids = {mixed.identity(r) for r in baseline}
    addon_ids = {mixed.identity(r) for r in selected}
    base_parties = party_set(baseline)
    addon_parties = party_set(selected)
    deltas = {
        "base_interviews": len(baseline),
        "addon_targeted_interviews": len(selected),
        "shared_base_interviews": len(base_ids & addon_ids),
        "new_interviews_against_base": len(addon_ids - base_ids),
        "combined_interviews": len(base_ids | addon_ids),
        "base_ready_interviews": sum(r["rate_ready"] for r in baseline),
        "addon_ready_interviews": sum(r["rate_ready"] for r in selected),
        "combined_ready_interviews": sum(r["rate_ready"] for r in rows),
        "base_ready_party_clusters": len(base_parties),
        "addon_ready_party_clusters": len(addon_parties),
        "shared_ready_party_clusters": len(base_parties & addon_parties),
        "additional_ready_party_clusters_against_base": len(addon_parties - base_parties),
        "combined_ready_party_clusters": len(base_parties | addon_parties),
    }
    for row in selected:
        original = row["context"].pop(mixed.CONTEXT_FIELD)
        row["context"][NAMESPACE] = {
            **original,
            "exact_reviewed_targets": mixed.checked_targets(row["context"], targets),
            "already_reviewed_base_targets": mixed.checked_targets(row["context"], base_targets),
            "selection": "Mugilherbaddon; frozenfour-targetbase preserved; sourcecount/effort/date/zero/IMPprotocol unchanged",
            "candidate_typical_group": "herbivores",
            "typical_traits": [
                "benthic_microalgae",
                "detritivory",
                "nonexclusive_algal_primary_consumer",
            ],
            "capture_method_limits": "Gear1 retained; source doesnotproveeverycapturebaitfeeding vs snagging. Othergear/partialremainnonready; noindividualdiet/adultproofrequired.",
            "individual_life_stage": "unknown; broad typical trait not measured per-fish diet",
            "primary_source_archive_sha256": archive_sha,
        }
    return selected, {
        "addon_counts": addon_audit,
        "base_control_counts": base_audit,
        "deltas_against_base": deltas,
        "year_schema_audits": years,
    }


def load_extension(factory, existing_records, *, root=ROOT, data_root=None, review_path=REVIEW):
    root = Path(root)
    data_root = Path(data_root) if data_root is not None else root / "research-data"
    review = json.loads(Path(review_path).read_text())
    verify(root, data_root, review)
    base_review = json.loads(
        (root / "tools/bite_research/noaa_2015_2019_sessions.json").read_text()
    )
    source, _ = base.checked_inputs(root, data_root, base_review)
    four_review = json.loads(
        (root / "tools/bite_research/noaa_2015_2019_carp_channel_addon.json").read_text()
    )
    four_targets = {**base_review["targets"], **four_review["targets"]}
    rows, audit = prepare(source, four_targets, review["targets"], review["source_archive_sha256"])
    prior = four_review["expected_deltas_against_base"]
    control = {
        "candidate_interviews": prior["combined_interviews"],
        "strict_ready_observed_interviews": prior["combined_ready_interviews"],
        "strict_ready_observed_party_clusters": prior["combined_ready_party_clusters"],
    }
    for key, value in control.items():
        if audit["base_control_counts"][key] != value:
            raise ValueError("Frozenfour-targetbase control changed")
    if (
        review.get("expected_counts")
        and {k: audit["addon_counts"][k] for k in review["expected_counts"]}
        != review["expected_counts"]
    ):
        raise ValueError("Addon count snapshot changed")
    if (
        review.get("expected_deltas_against_base")
        and audit["deltas_against_base"] != review["expected_deltas_against_base"]
    ):
        raise ValueError("Frozen base/addon deltas changed")
    audit["source_gear_codes_all"] = dict(Counter(r["context"]["source_gear_code"] for r in rows))
    audit["ready_whole_interview_zeros"] = sum(
        r["rate_ready"] and r["context"]["individual_unadjusted_total"] == 0 for r in rows
    )
    audit["target_specific_zero_assumed"] = False
    additions, overlays = split(
        rows, existing_records, review["targets"], review["source_archive_sha256"]
    )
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
        taxonomy_context_overlays=len(overlays),
        new_HTTP_requests=0,
        new_archive_assets=0,
        reused_archive_sha256=review["source_archive_sha256"],
        quota_claimed=0,
    )
    return output, overlays, audit, []
