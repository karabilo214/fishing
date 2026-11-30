"""Source-conditional canonical Gunma diary facts; no network or quota activation."""

import hashlib
import json
import re
from pathlib import Path

from tools.bite_research.gunma_ayu_diary import (
    clock_intervals,
    document,
    normalized,
    parse_gunma_summary,
)
from tools.bite_research.gunma_partial_diary import parse_partial


def partial_river_labels(data):
    text = normalized("".join(document(data, "utf-8").text))
    headers = list(
        re.finditer(
            r"(\d+)回目(?:\([^)]*\)|アユイング)?\s*:\s*\d{4}年\d{1,2}月(?:上旬|中旬|下旬|\d{1,2}日)\s*:",
            text,
        )
    )
    result = {}
    for i, match in enumerate(headers):
        segment = text[match.end() : headers[i + 1].start() if i + 1 < len(headers) else len(text)]
        line = next((x.strip() for x in segment.splitlines() if x.strip()), "")
        river = re.search(r"神流川|利根川|渡良瀬川", line)
        result[match.start()] = river[0] if river else None
    return result


def canonicalize(row, asset, river=None):
    """Keep source quantity and declared elapsed distinct from inferred natural CPUE."""
    partial = "reported_year" in row
    year = row["reported_year"] if partial else int(row["local_date"][:4])
    quantity = row["reported_catch_count"]
    elapsed = row.get("reported_duration_seconds")
    clocks = row.get("clock_intervals", [])
    river = river if partial else row.get("source_waterbody_label")
    river_supported = bool(river and ("川" in river))
    single_clock = clocks[0]["elapsed_seconds"] if len(clocks) == 1 else None
    disagreement = (
        single_clock - elapsed if single_clock is not None and elapsed is not None else None
    )
    conditional = quantity is not None and elapsed is not None and elapsed > 0
    return {
        "source_id": "gunma_personal_ayu_canonical",
        "report_id": f"{year}:source-sequence:{row['source_sequence']}:date:{row['local_date'] or 'partial'}",
        "source_sha256": asset["sha256"],
        "source_url": asset["url"],
        "source_row_ordinal_zero_based": row["source_ordinal_zero_based"],
        "source_header_offset": row.get("source_header_offset"),
        "local_date": row["local_date"],
        "reported_year": year,
        "reported_month": row.get(
            "reported_month", int(row["local_date"][5:7]) if row["local_date"] else None
        ),
        "date_precision": row.get("date_precision", "day"),
        "source_date_precision_label": row.get("source_date_precision_label"),
        "source_sequence": row["source_sequence"],
        "source_target_label": "鮎",
        "target_taxa": ["Plecoglossus altivelis"],
        "source_waterbody_label": river,
        "country": None,
        "region": "Unresolved",
        "feeding_group": "herbivores" if river_supported else None,
        "feeding_profile_scope": "Typical angling-sized river-phase Ayu, attached-algae diet; individual age/spawning stage unknown."
        if river_supported
        else "Habitat unverified; no herbivory assignment.",
        "reported_catch_count": quantity,
        "quantity_endpoint": "source_reported_personal_ayu_quantity; not guaranteed natural catch excluding decoys",
        "caught_components": row.get("caught_components", []),
        "retained_count": None,
        "released_count": None,
        "reported_duration_seconds": elapsed,
        "duration_approximate": row.get("duration_approximate", False),
        "declared_elapsed_includes_travel": row.get("declared_elapsed_includes_travel", False),
        "clock_intervals": clocks,
        "declared_elapsed_minus_clock_seconds": -disagreement if disagreement is not None else None,
        "source_water_level_label": row.get("source_water_level_label"),
        "water_level_role": "Gauge/river reference, not fish depth.",
        "actor_contract": "Principal diary narrator cumulative annual history; source-reported personal outcomes supported by annual schema. Companions may occur; no independently enumerated group catch substituted.",
        "author_cluster_sha256": hashlib.sha256(b"gunma-gunmer|principal-diary").hexdigest(),
        "method_scope": "Tomozuri/lure/korogashi differ; this is not necessarily bait-feeding response.",
        "masks": {
            "source_reported_personal_quantity_elapsed": conditional,
            "source_reported_numeric_zero": quantity == 0,
            "exact_calendar_date": row["local_date"] is not None,
            "day_weather_link_candidate": row["local_date"] is not None,
            "river_phase_feeding_profile": river_supported,
            "single_clock_elapsed_disagrees": disagreement not in (None, 0),
            "multiple_clock_windows": len(clocks) > 1,
            "partial_calendar_source_conditional": partial and conditional,
            "net_rod_effort": False,
        },
        "quota_eligible": False,
        "product_export": False,
        "training_export": False,
    }


def load_canonical(data_root, registry_path=None):
    """Verify all raw and biological inputs before constructing any returned cohort."""
    registry = json.loads(
        Path(
            registry_path or Path(__file__).with_name("gunma_canonical_schema_20261130.json")
        ).read_text()
    )
    root = Path(data_root)
    verified = {}
    for asset in registry["source_assets"] + [registry["biology_asset"]]:
        data = (root / asset["path"]).read_bytes()
        if len(data) != asset["bytes"] or hashlib.sha256(data).hexdigest() != asset["sha256"]:
            raise ValueError("Canonical source pin mismatch")
        verified[asset["path"]] = data
    result = []
    for asset in registry["source_assets"]:
        data = verified[asset["path"]]
        partial = asset["kind"] == "partial"
        rivers = partial_river_labels(data) if partial else {}
        rows = parse_partial(data) if partial else parse_gunma_summary(data)
        if partial:
            text = normalized("".join(document(data, "utf-8").text))
            for row in rows:
                line = text[row["source_header_offset"] :].splitlines()[0]
                travel = re.search(r"移動含め(\d+(?:\.\d+)?)時間(?:\(([^)]*)\))?", line)
                if travel:
                    row["reported_duration_seconds"] = float(travel[1]) * 3600
                    row["declared_elapsed_includes_travel"] = True
                    row["clock_intervals"] = clock_intervals(travel[2] or "", japanese=True)
                level = re.search(r"水位(-?[\d.]+m)", line)
                if level:
                    row["source_water_level_label"] = level[1]
        result.extend(
            canonicalize(r, asset, rivers.get(r.get("source_header_offset"))) for r in rows
        )
    identities = [(r["source_id"], r["report_id"]) for r in result]
    if len(identities) != len(set(identities)):
        raise ValueError("Overlapping annual source identities")
    return result
