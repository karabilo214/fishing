"""Facts-only WCC 2024 score-table pilot; scores are not fishing-trip catches."""

import hashlib
import json
from decimal import Decimal, InvalidOperation
from pathlib import Path

from tools.bite_research.gunma_ayu_diary import document

HEADER = [
    "Position",
    "Peg",
    "Competitors",
    "Sponsor",
    "Country",
    "Fish 1",
    "Fish 2",
    "Fish 3",
    "Total",
]


def mass(value):
    raw = value.strip().lower().removesuffix("kgs").strip()
    if not raw:
        return None
    try:
        n = Decimal(raw)
    except InvalidOperation:
        return None
    return float(n) if n.is_finite() and n >= 0 else None


def parse(data):
    parsed = document(data, "utf-8")
    rows = parsed.rows
    starts = [i for i, r in enumerate(rows) if r == HEADER]
    if len(starts) != 1:
        raise ValueError("Expected exactly one primary score-table header")
    result = []
    for ordinal, cells in enumerate(rows[starts[0] + 1 :], starts[0] + 1):
        if len(cells) != 9 or not cells[0].isdigit() or not cells[1].isdigit():
            break
        components = [mass(x) for x in cells[5:8]]
        total = mass(cells[8])
        result.append(
            {
                "source_id": "wcc2024_score_pilot",
                "report_id": "2024:peg:" + cells[1],
                "source_sha256": hashlib.sha256(data).hexdigest(),
                "source_table_row_ordinal": ordinal,
                "competition_year": 2024,
                "local_date": None,
                "source_position": int(cells[0]),
                "source_peg_label": cells[1],
                "actor_unit": "One rostered party entry; participation and completed fishing effort not established.",
                "roster_separator_person_count": cells[2].count("&") + 1 if cells[2] else None,
                "roster_count_not_individual_session_count": True,
                "source_entry_country_label": cells[4] or None,
                "entry_country_role": "Source competition affiliation, not fishing country or verified participant nationality.",
                "country": None,
                "coordinates": None,
                "source_score_kg": total,
                "source_displayed_fish_weights_kg": components,
                "source_displayed_fish_weight_text": cells[5:8],
                "ambiguous_weight_unit_slots": sum(
                    bool(text.strip()) and mass(text) is None for text in cells[5:8]
                ),
                "displayed_positive_weight_components": sum(
                    x is not None and x > 0 for x in components
                ),
                "component_sum_matches_score": abs(
                    sum(x for x in components if x is not None) - total
                )
                < 0.000001
                if total is not None
                else None,
                "explicit_zero_score": total == 0,
                "empty_score": not cells[8].strip(),
                "whole_catch_count": None,
                "whole_catch_mass_kg": None,
                "explicit_no_catch": None,
                "duration_seconds": None,
                "target_taxa": [],
                "feeding_group": None,
                "fishing_status": "unknown_roster_only",
                "zero_scope": "Printed scorezero only; below-threshold/non-scoring fish, participation and effort unknown.",
                "score_scope": "Three displayed fish slots; not full catch accounting. 2024 rules/cutoff unverified.",
                "dnf_dns_status": None,
                "quota_eligible": False,
                "product_export_enabled": False,
            }
        )
    ids = [x["report_id"] for x in result]
    if len(ids) != len(set(ids)):
        raise ValueError("Duplicate primary entry identity")
    return result


def load_pilot(data_root, registry_path=None):
    registry = json.loads(
        Path(registry_path or Path(__file__).with_name("wcc_2024_pilot_20261130.json")).read_text()
    )
    root = Path(data_root)
    for asset in registry["assets"]:
        data = (root / asset["path"]).read_bytes()
        if len(data) != asset["bytes"] or hashlib.sha256(data).hexdigest() != asset["sha256"]:
            raise ValueError("WCC source snapshot changed")
    asset = next(a for a in registry["assets"] if a["path"] == "leaderboard2024.html")
    return parse((root / asset["path"]).read_bytes())
