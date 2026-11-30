"""Private schema-aware pilot facts, preserving partial rows and source count units."""

import hashlib
import hmac
import re
from collections import Counter
from datetime import date

from tools.bite_research.gunma_ayu_diary import clock_intervals, document, normalized


def parse_private(data, year, actor_hmac_key):
    if len(actor_hmac_key) < 32:
        raise ValueError("Private HMAC key too short")
    doc = document(data, "cp932")
    if str(year) not in normalized("".join(doc.text)):
        raise ValueError("Visible annual year proof missing")
    header = next(
        (
            r
            for r in doc.rows
            if len(r) == 9 and "河川" in r and "時間" in r and ("氏名" in r or "釣り人" in r)
        ),
        None,
    )
    if header is None:
        raise ValueError("Unsupported source header")
    actor_col = header.index("氏名") if "氏名" in header else header.index("釣り人")
    count_unit_proven = "匹数" in re.sub(r"\s+", "", header[4])
    rows = []
    raw_row_signatures = {}
    for ordinal, cells in enumerate(doc.rows):
        if len(cells) != 9 or cells == header:
            continue
        date_match = re.match(r"(\d{1,2})/(\d{1,2})(.*)", normalized(cells[0]))
        if not date_match:
            continue
        day = None
        try:
            day = date(year, int(date_match[1]), int(date_match[2])).isoformat()
        except ValueError:
            pass
        text = normalized(cells[4]).strip()
        scalar = re.fullmatch(r"(\d+)(匹)?", text)
        count = int(scalar[1]) if scalar and (scalar[2] or count_unit_proven) else None
        approximate = re.fullmatch(r"約(\d+)匹", text)
        intervals = clock_intervals(cells[3], japanese=True) or clock_intervals(cells[3])
        duration = re.search(r"約?\s*(\d+(?:\.\d+)?)時間", normalized(cells[3]))
        elapsed = (
            float(duration[1]) * 3600
            if duration
            else intervals[0]["elapsed_seconds"]
            if len(intervals) == 1
            else None
        )
        actor = normalized(cells[actor_col]).strip()
        raw_signature = hashlib.sha256("\x1f".join(cells).encode()).hexdigest()
        duplicate_of = raw_row_signatures.get(raw_signature)
        raw_row_signatures.setdefault(raw_signature, ordinal)
        rows.append(
            {
                "exact_source_row_duplicate_of_ordinal": duplicate_of,
                "source_id": "katsuki_ayu_schema_pilot",
                "report_id": f"{year}:row:{ordinal}",
                "source_sha256": hashlib.sha256(data).hexdigest(),
                "source_row_ordinal": ordinal,
                "year": year,
                "local_date": day,
                "source_date_qualifier": date_match[3].strip() or None,
                "reported_count": count,
                "approximate_reported_count": int(approximate[1]) if approximate else None,
                "source_count_unit_from_header": count_unit_proven,
                "source_time_label": normalized(cells[3]),
                "clock_intervals": intervals,
                "declared_elapsed_seconds": elapsed,
                "source_river_label": cells[1] if len(cells[1]) < 35 else None,
                "actor_hmac_private": hmac.new(
                    actor_hmac_key, actor.encode(), hashlib.sha256
                ).hexdigest()
                if actor
                else None,
                "actor_label_present": bool(actor),
                "actor_honorific_present": bool(re.search("氏|さん|様", actor)),
                "source_named_actor_column_contract": True,
                "quantity_basis": "Source-reported count; not natural or decoy-free.",
                "source_conditional_candidate": count is not None
                and elapsed is not None
                and elapsed > 0,
                "quota_eligible": False,
                "product_export": False,
                "training_export": False,
            }
        )
    signatures = Counter(
        (
            r["actor_hmac_private"],
            r["local_date"],
            r["source_river_label"],
            r["source_time_label"],
            r["reported_count"],
        )
        for r in rows
    )
    audit = {
        "candidate_reports": len(rows),
        "unique_source_row_reports": sum(
            r["exact_source_row_duplicate_of_ordinal"] is None for r in rows
        ),
        "unique_quantity_elapsed_candidates": sum(
            r["source_conditional_candidate"] and r["exact_source_row_duplicate_of_ordinal"] is None
            for r in rows
        ),
        "exact_dates": sum(r["local_date"] is not None for r in rows),
        "exact_scalar_counts": sum(r["reported_count"] is not None for r in rows),
        "approximate_count_rows": sum(r["approximate_reported_count"] is not None for r in rows),
        "quantity_elapsed_candidates": sum(r["source_conditional_candidate"] for r in rows),
        "unknown_elapsed": sum(r["declared_elapsed_seconds"] is None for r in rows),
        "explicit_count_zeros": sum(r["reported_count"] == 0 for r in rows),
        "actor_label_missing": sum(not r["actor_label_present"] for r in rows),
        "actor_honorific_missing_not_dropped": sum(not r["actor_honorific_present"] for r in rows),
        "repeated_full_fact_signatures": sum(n - 1 for n in signatures.values() if n > 1),
        "rowspan_occurrences": len(re.findall(r"rowspan", data.decode("cp932"), re.I)),
        "row_cellcount_histogram": dict(Counter(str(len(r)) for r in doc.rows)),
        "quota": 0,
    }
    return rows, audit


def load_pilot(data_root, actor_hmac_key, registry_path=None):
    """Return private per-source rows and aggregate audit; no network or public-row export."""
    import json
    from pathlib import Path

    registry = json.loads(
        Path(
            registry_path or Path(__file__).with_name("katsuki_three_year_pilot_20261130.json")
        ).read_text()
    )
    root = Path(data_root)
    output = []
    audits = {}
    for asset in registry["assets"]:
        data = (root / asset["path"]).read_bytes()
        if len(data) != asset["bytes"] or hashlib.sha256(data).hexdigest() != asset["sha256"]:
            raise ValueError("Schema pilot source pin mismatch")
        selection = next(x for x in registry["selection"]["selected"] if x["url"] == asset["url"])
        rows, audit = parse_private(data, selection["year"], actor_hmac_key)
        output.extend(rows)
        audits[str(selection["year"])] = audit
    return output, audits
