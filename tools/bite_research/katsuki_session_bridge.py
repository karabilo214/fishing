"""Private source-conditional Katsuki2006 sessions; no natural CPUE or quota claim."""

import copy
import hashlib
import json
from pathlib import Path

from tools.bite_research.katsuki_ayu_pilot import load_pilot


def convert(row, factory, biology):
    ready = row["source_conditional_candidate"]
    river = bool(row["source_river_label"] and "川" in row["source_river_label"])
    flags = [
        "source_named_label_not_verified_person_identity",
        "source_reported_quantity_decoy_basis_unknown",
        "private_research_quarantine",
    ]
    if not ready:
        flags.append("elapsed_or_scalar_quantity_unresolved")
    if row["multiwindow_component_alignment_candidate"]:
        flags.append("stage_vectors_not_summed_or_independent_sessions")
    context = copy.deepcopy(row)
    context.update(
        country=None,
        coordinates=None,
        depth=None,
        actor_cluster=row["actor_hmac_private"],
        actor_hash_private_only=True,
        rate_ready_protocol="source_named_angler_reported_quantity_per_declared_window",
        primary_biology_evidence=copy.deepcopy(biology),
        product_export_enabled=False,
        training_export_enabled=False,
        source_personal_contract="Named-angler annual row; no literalfirstperson required. Not measured per-person naturalCPUE or completepublishedtripframe.",
        whole_outing_completion="Source reported row/window; independent completion and decoy inventory unverified.",
        e1_reported_outing_protocol="Not activated; unknown-hours rows can be cutoff/partial and require completion review.",
    )
    return factory(
        "katsuki_ayu2006",
        row["report_id"],
        "angling_session",
        "Unresolved",
        "source_label_sha256:" + hashlib.sha256(row["source_river_label"].encode()).hexdigest()
        if row["source_river_label"]
        else None,
        country=None,
        local_date=row["local_date"],
        target_taxa=["Plecoglossus altivelis"],
        target_group_override="herbivores" if river else None,
        outcomes={
            "reported_catches": {
                "reported_total_count": row["reported_count"],
                "count_basis": "source_reported",
                "landed_natural_count": None,
            },
            "reported_stage_quantities": row["reported_count_components"],
        },
        effort=row["declared_elapsed_seconds"] if ready else None,
        effort_unit="source_reported_elapsed_seconds" if ready else None,
        rate_ready=ready,
        flags=flags,
        context=context,
    )


def load_batch(data_root, factory, *, actor_hmac_key, registry_path=None, pilot_registry_path=None):
    registry = json.loads(
        Path(
            registry_path or Path(__file__).with_name("katsuki_session_bridge_20261130.json")
        ).read_text()
    )
    pilot_path = Path(
        pilot_registry_path or Path(__file__).with_name("katsuki_ayu_pilot_20261130.json")
    )
    if hashlib.sha256(pilot_path.read_bytes()).hexdigest() != registry["pilot_registry_sha256"]:
        raise ValueError("Pilot registry pin mismatch")
    biology = registry["biology_asset"]
    data = (Path(data_root) / biology["path"]).read_bytes()
    if len(data) != biology["bytes"] or hashlib.sha256(data).hexdigest() != biology["sha256"]:
        raise ValueError("Biology source pin mismatch")
    facts, original_audit = load_pilot(
        Path(data_root) / registry["pilot_directory"], actor_hmac_key, pilot_path
    )
    if (
        len(facts) != registry["expected_rows"]
        or sum(r["source_conditional_candidate"] for r in facts)
        != registry["expected_nominal_candidates"]
    ):
        raise ValueError("Pilot cohort audit mismatch")
    rows = [convert(r, factory, biology) for r in facts]
    audit = {
        **original_audit,
        "source": "katsuki_ayu2006",
        "rate_ready_protocol": "source_named_angler_reported_quantity_per_declared_window",
        "nominal_reported_window_candidates": sum(r["rate_ready"] for r in rows),
        "herb_override_contexts": sum(r["target_group_override"] == "herbivores" for r in rows),
        "new_download_bytes": 0,
        "quota_claimed": 0,
        "product_export_enabled": False,
        "training_export_enabled": False,
        "biology_asset": biology,
    }
    asset = json.loads(pilot_path.read_text())["report_asset"]
    inventory = [
        {
            **asset,
            "path": registry["pilot_directory"] + "/" + asset["path"],
            "source": "katsuki_ayu2006",
            "license": "copyright-research-quarantine",
            "product_export_enabled": False,
            "training_export_enabled": False,
            "reused_existing_asset": True,
        }
    ]
    return rows, audit, inventory
