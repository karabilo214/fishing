"""Private row facts and public aggregate audit for the source-pinned 2006 Ayu table."""

import hashlib
import hmac
import json
import re
from collections import Counter
from datetime import date
from pathlib import Path

from tools.bite_research.gunma_ayu_diary import clock_intervals, document, normalized

HEADER = ["日付", "河川", "場所", "時間", "釣果 匹数", "型 cm", "住所", "氏名", "状況／仕掛け"]


def parse_private(data, actor_hmac_key):
    """Return PRIVATE facts only. Do not publish row-level actor hashes or source prose."""
    if len(actor_hmac_key) < 32:
        raise ValueError("Private HMAC key must contain at least32bytes")
    doc = document(data, "cp932")
    if "2006" not in normalized("".join(doc.text)):
        raise ValueError("Explicit annual year proof missing")
    if HEADER not in doc.rows:
        raise ValueError("Primary annual table header missing")
    facts = []
    note_rows = 0
    for ordinal, cells in enumerate(doc.rows):
        if len(cells) != 9 or cells == HEADER:
            continue
        actor = normalized(cells[7]).strip()
        named = bool(re.search(r"氏|さん", actor))
        if not named:
            note_rows += 1
            continue
        monthday = re.fullmatch(r"(\d{1,2})/(\d{1,2})", normalized(cells[0]))
        local = None
        if monthday:
            try:
                local = date(2006, int(monthday[1]), int(monthday[2])).isoformat()
            except ValueError:
                pass
        catch = normalized(cells[4])
        quantity = re.fullmatch(r"(\d+)匹", catch)
        intervals = clock_intervals(cells[3], japanese=True)
        declared = re.search(r"約?\s*(\d+(?:\.\d+)?)時間", normalized(cells[3]))
        elapsed = (
            float(declared[1]) * 3600
            if declared
            else intervals[0]["elapsed_seconds"]
            if len(intervals) == 1
            else None
        )
        components = [int(m[1]) for m in re.finditer(r"(\d+)匹", catch)] if not quantity else []
        facts.append(
            {
                "source_id": "katsuki_ayu_annual2006",
                "report_id": "2006:row:" + str(ordinal),
                "source_sha256": hashlib.sha256(data).hexdigest(),
                "source_row_ordinal": ordinal,
                "local_date": local,
                "source_target_context": "Ayu-specialist annual catch table under dedicated01ayu section; target not assigned from bycatch.",
                "target_taxa": [],
                "source_river_label": cells[1] if len(cells[1]) < 35 else None,
                "actor_hmac_private": hmac.new(
                    actor_hmac_key, actor.encode(), hashlib.sha256
                ).hexdigest(),
                "actor_scope": "Source named-angler row; not individualfish and not conditionbulletin.",
                "reported_count": int(quantity[1]) if quantity else None,
                "reported_count_components": components,
                "clock_intervals": intervals,
                "declared_elapsed_seconds": elapsed,
                "elapsed_basis": "Explicit approx duration"
                if declared
                else "Single reported clock window"
                if len(intervals) == 1
                else "Unknown/multiple windows notsummed",
                "source_time_label": normalized(cells[3]),
                "source_size_label": normalized(cells[5]),
                "quantity_elapsed_scope": "Source reported personal quantity/window, naturalcatch and decoyinclusion unknown.",
                "multiwindow_component_alignment_candidate": len(components) == len(intervals) > 1,
                "source_conditional_candidate": quantity is not None
                and elapsed is not None
                and elapsed > 0,
                "country": None,
                "coordinates": None,
                "quota_eligible": False,
                "product_export": False,
                "training_export": False,
            }
        )
    audit = {
        "named_angler_reports": len(facts),
        "condition_rows_with_nine_cells": note_rows,
        "declared_exact_dates": sum(r["local_date"] is not None for r in facts),
        "scalar_quantities": sum(r["reported_count"] is not None for r in facts),
        "explicit_scalar_zeros": sum(r["reported_count"] == 0 for r in facts),
        "source_conditional_quantity_elapsed": sum(
            r["source_conditional_candidate"] for r in facts
        ),
        "multiple_clock_windows": sum(len(r["clock_intervals"]) > 1 for r in facts),
        "stage_quantity_window_candidates": sum(
            r["multiwindow_component_alignment_candidate"] for r in facts
        ),
        "unknown_elapsed": sum(r["declared_elapsed_seconds"] is None for r in facts),
        "private_actor_clusters": len(set(r["actor_hmac_private"] for r in facts)),
        "source_rows_by_cellcount": dict(Counter(str(len(r)) for r in doc.rows)),
        "quota": 0,
    }
    return facts, audit


def load_pilot(data_root, actor_hmac_key, registry_path=None):
    registry = json.loads(
        Path(
            registry_path or Path(__file__).with_name("katsuki_ayu_pilot_20261130.json")
        ).read_text()
    )
    asset = registry["report_asset"]
    data = (Path(data_root) / asset["path"]).read_bytes()
    if len(data) != asset["bytes"] or hashlib.sha256(data).hexdigest() != asset["sha256"]:
        raise ValueError("Source pin mismatch")
    return parse_private(data, actor_hmac_key)
