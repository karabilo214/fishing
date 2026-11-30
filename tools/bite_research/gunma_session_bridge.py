"""Bridge pinned Gunma source-conditional observations into research sessions."""

import copy
import hashlib
import json
from collections import Counter
from pathlib import Path

from tools.bite_research.gunma_canonical import load_canonical

SOURCE = "gunma_personal_ayu"
PROTOCOL = "source_reported_personal_quantity_per_declared_elapsed"


def convert(row, factory, biology):
    ready = row["masks"]["source_reported_personal_quantity_elapsed"]
    river = row["masks"]["river_phase_feeding_profile"]
    context = copy.deepcopy(row)
    context.update(
        rate_ready_protocol=PROTOCOL,
        quantity_basis="source_reported",
        decoy_inclusion="unknown",
        coordinates=None,
        timezone=None,
        water_temperature=None,
        depth=None,
        source_admissibility=copy.deepcopy(row["masks"]),
        primary_biology_evidence=copy.deepcopy(biology),
        product_export_enabled=False,
        training_export_enabled=False,
    )
    flags = [
        "source_reported_quantity_not_natural_catch",
        "copyright_research_quarantine",
        "repeated_author_grouped_validation",
    ]
    if row["local_date"] is None:
        flags.append("partial_calendar_date")
    if row["masks"]["single_clock_elapsed_disagrees"]:
        flags.append("declared_elapsed_clock_disagreement")
    if row["masks"]["multiple_clock_windows"]:
        flags.append("multiple_reported_clock_windows_not_summed")
    if row["declared_elapsed_includes_travel"]:
        flags.append("declared_elapsed_includes_travel")
    return factory(
        SOURCE,
        row["report_id"],
        "angling_session",
        "Unresolved",
        "source_label_sha256:" + hashlib.sha256(row["source_waterbody_label"].encode()).hexdigest()
        if row["source_waterbody_label"]
        else None,
        country=None,
        local_date=row["local_date"],
        target_taxa=row["target_taxa"],
        target_group_override="herbivores" if river else None,
        outcomes={
            "reported_catches": {
                "source_common_label": "鮎",
                "reported_total_count": row["reported_catch_count"],
                "count_basis": "source_reported",
                "landed_natural_count": None,
                "zero_basis": "printed_source_quantity_zero"
                if row["reported_catch_count"] == 0
                else None,
            },
            "caught_components": copy.deepcopy(row["caught_components"]),
        },
        effort=row["reported_duration_seconds"] if ready else None,
        effort_unit="source_reported_elapsed_seconds" if ready else None,
        rate_ready=ready,
        flags=sorted(flags),
        context=context,
    )


def load_batch(data_root, factory, *, registry_path=None, canonical_registry_path=None):
    registry = json.loads(
        Path(
            registry_path or Path(__file__).with_name("gunma_session_bridge_20261130.json")
        ).read_text()
    )
    canonical_path = Path(
        canonical_registry_path or Path(__file__).with_name("gunma_canonical_schema_20261130.json")
    )
    if (
        hashlib.sha256(canonical_path.read_bytes()).hexdigest()
        != registry["canonical_registry_sha256"]
    ):
        raise ValueError("Canonical registry pin mismatch")
    canonical = json.loads(canonical_path.read_text())
    facts = load_canonical(data_root, canonical_path)
    rows = [convert(row, factory, canonical["biology_asset"]) for row in facts]
    audit = {
        "source": SOURCE,
        "source_units": len(rows),
        "rate_ready_units": sum(
            x["masks"]["source_reported_personal_quantity_elapsed"] for x in facts
        ),
        "reported_zeros": sum(x["reported_catch_count"] == 0 for x in facts),
        "river_typical_herb_context": sum(x["masks"]["river_phase_feeding_profile"] for x in facts),
        "partial_calendar_rows": sum(x["local_date"] is None for x in facts),
        "year_counts": dict(Counter(str(x["reported_year"]) for x in facts)),
        "rate_ready_protocol": PROTOCOL,
        "new_download_bytes": 0,
        "quota_claimed": 0,
        "verified_source_assets": 3,
        "biology_asset": copy.deepcopy(canonical["biology_asset"]),
    }
    if audit["source_units"] != registry["expected_rows"]:
        raise ValueError("Canonical cohort count mismatch")
    inventory = [
        {
            **asset,
            "source": SOURCE,
            "license": "copyright-research-quarantine",
            "product_export_enabled": False,
            "training_export_enabled": False,
            "reused_existing_asset": True,
            "cohort": "one personal annual diary; three distinct annual blocks, not copied summaries",
        }
        for asset in canonical["source_assets"]
    ]
    return rows, audit, inventory
