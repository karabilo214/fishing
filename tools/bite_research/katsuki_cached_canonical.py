"""Private canonical bridge for verified cached Katsuki annual reports and event scores."""

import copy
import hashlib
import hmac
import json
import re
from collections import Counter
from pathlib import Path

from tools.bite_research.gunma_ayu_diary import clock_intervals, document, normalized
from tools.bite_research.katsuki_ayu_pilot import parse_private as parse_2006
from tools.bite_research.katsuki_schema_pilot import parse_private as parse_schema


def personal_fact(row, cells, year, asset):
    quantity_text = normalized(cells[4]).strip()
    count = row.get("reported_count")
    components = []
    party = None
    party_match = re.fullmatch(r"二人で\s*(\d+)匹", quantity_text)
    if party_match:
        count = int(party_match[1])
        party = 2
    if count is None:
        components = [int(x) for x in re.findall(r"(\d+)匹", quantity_text)]
    approximate = re.fullmatch(r"約(\d+)匹", quantity_text)
    elapsed = row["declared_elapsed_seconds"]
    clocks = row["clock_intervals"]
    river = row["source_river_label"]
    ready = count is not None and elapsed is not None and elapsed > 0
    return {
        "source_id": "katsuki_ayu_cached",
        "report_id": f"{year}:row:{row['source_row_ordinal']}",
        "kind": "angling_session",
        "year": year,
        "local_date": row["local_date"],
        "source_sha256": asset["sha256"],
        "source_row_ordinal": row["source_row_ordinal"],
        "actor_hmac_private": row["actor_hmac_private"],
        "source_river_label": river,
        "reported_count": count,
        "source_quantity_text": quantity_text,
        "reported_count_components": components,
        "approximate_reported_count": int(approximate[1]) if approximate else None,
        "reported_party_size": party,
        "actor_scope": "Explicit two-person party quantity"
        if party
        else "Source named-angler label; not verified person identity",
        "quantity_basis": "source_reported_party" if party else "source_reported_named_label",
        "declared_elapsed_seconds": elapsed,
        "source_time_label": row["source_time_label"],
        "clock_intervals": clocks,
        "stage_quantity_window_alignment_candidate": len(components) == len(clocks) > 1,
        "rate_ready": ready,
        "feeding_profile_river_context": bool(river and "川" in river),
        "completion_scope": "Source reported window/cutoff; no unobserved completion or net-rod time inferred.",
        "e1_completed_outing_protocol": False,
        "quota_eligible": False,
        "product_export": False,
        "training_export": False,
    }


def event_facts(data, year, asset, key):
    """Preserve the embedded2007 competition as scores, not personal independent trips."""
    rows = document(data, "cp932").rows
    result = []
    active = False
    for ordinal, cells in enumerate(rows):
        if len(cells) == 7 and cells[0] == "順位" and cells[1] == "氏名":
            active = True
            continue
        if not active:
            continue
        if len(cells) != 7:
            break
        if not re.fullmatch(r"優勝|\d+位", normalized(cells[0])):
            break
        result.append(
            {
                "source_id": "katsuki_ayu_cached",
                "report_id": f"{year}:competition-row:{ordinal}",
                "kind": "competition_result",
                "year": year,
                "local_date": None,
                "source_sha256": asset["sha256"],
                "source_row_ordinal": ordinal,
                "actor_hmac_private": hmac.new(
                    key, normalized(cells[1]).strip().encode(), hashlib.sha256
                ).hexdigest(),
                "source_river_label": None,
                "reported_count": None,
                "source_reported_event_score": int(cells[5]) if cells[5].isdigit() else None,
                "source_reported_final_score": int(cells[2]) if cells[2].isdigit() else None,
                "reported_event_clock_intervals": clock_intervals(cells[6], japanese=True),
                "reported_final_clock_intervals": clock_intervals(cells[3], japanese=True),
                "score_components_not_summed": True,
                "quantity_basis": "competition_score_rules_and_decoy_inclusion_unverified",
                "rate_ready": False,
                "feeding_profile_river_context": False,
                "quota_eligible": False,
                "product_export": False,
                "training_export": False,
            }
        )
    return result


def load_facts(data_root, actor_hmac_key, registry_path=None):
    registry = json.loads(
        Path(
            registry_path or Path(__file__).with_name("katsuki_cached_canonical_20261130.json")
        ).read_text()
    )
    root = Path(data_root)
    verified = {}
    for asset in registry["assets"] + [registry["biology_asset"]]:
        b = (root / asset["path"]).read_bytes()
        if len(b) != asset["bytes"] or hashlib.sha256(b).hexdigest() != asset["sha256"]:
            raise ValueError("Canonical source pin mismatch")
        verified[asset["path"]] = b
    facts = []
    seen = {}
    duplicates = []
    per_year = {}
    for asset in registry["assets"]:
        year = asset["year"]
        b = verified[asset["path"]]
        source_rows = document(b, "cp932").rows
        parsed, _ = (
            parse_2006(b, actor_hmac_key) if year == 2006 else parse_schema(b, year, actor_hmac_key)
        )
        for row in parsed:
            cells = source_rows[row["source_row_ordinal"]]
            signature = hashlib.sha256(
                (str(year) + "|" + json.dumps(cells, ensure_ascii=False)).encode()
            ).hexdigest()
            if signature in seen:
                duplicates.append(
                    {
                        "year": year,
                        "duplicate_ordinal": row["source_row_ordinal"],
                        "original_ordinal": seen[signature],
                    }
                )
                continue
            seen[signature] = row["source_row_ordinal"]
            facts.append(personal_fact(row, cells, year, asset))
        events = event_facts(b, year, asset, actor_hmac_key)
        facts.extend(events)
        per_year[str(year)] = {"personal_source_rows": len(parsed), "competition_rows": len(events)}
    audit = {
        "unique_units": len(facts),
        "kinds": dict(Counter(r["kind"] for r in facts)),
        "nominal_quantity_elapsed_units": sum(r["rate_ready"] for r in facts),
        "named_label_quantity_elapsed_units": sum(
            r["rate_ready"] and r.get("reported_party_size") is None for r in facts
        ),
        "explicit_party_quantity_elapsed_units": sum(
            r["rate_ready"] and r.get("reported_party_size") is not None for r in facts
        ),
        "river_profile_contexts": sum(r["feeding_profile_river_context"] for r in facts),
        "explicit_scalar_zeros": sum(r["reported_count"] == 0 for r in facts),
        "duplicates_not_independent": duplicates,
        "per_year": per_year,
        "quota_claimed": 0,
        "new_http": 0,
    }
    return facts, audit, registry


def load_batch(data_root, factory, *, actor_hmac_key, registry_path=None):
    facts, audit, registry = load_facts(data_root, actor_hmac_key, registry_path)
    output = []
    for fact in facts:
        context = copy.deepcopy(fact)
        context.update(
            primary_biology_evidence=registry["biology_asset"],
            coordinates=None,
            country=None,
            rate_ready_protocol="source_reported_named_label_or_explicit_party_quantity_per_window",
            product_export_enabled=False,
            training_export_enabled=False,
            actor_hash_private_only=True,
        )
        output.append(
            factory(
                fact["source_id"],
                fact["report_id"],
                fact["kind"],
                "Unresolved",
                "source_label_sha256:"
                + hashlib.sha256(fact["source_river_label"].encode()).hexdigest()
                if fact["source_river_label"]
                else None,
                country=None,
                local_date=fact["local_date"],
                target_taxa=["Plecoglossus altivelis"] if fact["kind"] == "angling_session" else [],
                target_group_override="herbivores"
                if fact["feeding_profile_river_context"]
                else None,
                outcomes={
                    "source_reported_quantity": {
                        "count": fact["reported_count"],
                        "count_basis": fact["quantity_basis"],
                        "natural_count": None,
                    },
                    "source_components": fact.get("reported_count_components", []),
                },
                effort=fact.get("declared_elapsed_seconds") if fact["rate_ready"] else None,
                effort_unit="source_reported_elapsed_seconds" if fact["rate_ready"] else None,
                rate_ready=fact["rate_ready"],
                flags=["private_source_reported_not_natural_cpue", "published_convenience_sample"],
                context=context,
            )
        )
    inventory = [
        {
            **a,
            "source": "katsuki_ayu_cached",
            "license": "copyright-research-quarantine",
            "product_export_enabled": False,
            "training_export_enabled": False,
            "reused_existing_asset": True,
        }
        for a in registry["assets"]
    ]
    return output, audit, inventory
