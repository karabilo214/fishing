"""Preserve source-bound partial dates in the cached Gunma historical diary."""

import hashlib
import re
from datetime import date

from tools.bite_research.gunma_ayu_diary import base_fact, clock_intervals, document, normalized


def parse_partial(data):
    text = normalized("".join(document(data, "utf-8").text))
    if "記録" not in text:
        return []
    pattern = r"(\d+)回目(?:\([^)]*\)|アユイング)?\s*:\s*(\d{4})年(\d{1,2})月(上旬|中旬|下旬|\d{1,2}日)\s*:"
    headers = list(re.finditer(pattern, text))
    result = []
    for ordinal, header in enumerate(headers):
        segment = text[
            header.end() : headers[ordinal + 1].start() if ordinal + 1 < len(headers) else len(text)
        ]
        line = next((x.strip() for x in segment.splitlines() if x.strip()), "")
        year, month, label = int(header[2]), int(header[3]), header[4]
        if not 1 <= month <= 12:
            continue
        day = None
        if label.endswith("日"):
            try:
                day = date(year, month, int(label[:-1])).isoformat()
            except ValueError:
                pass
        quantity = re.match(r"(\d+)匹", line)
        duration = re.search(
            r"(?:^|:|;)\s*(約)?(\d+(?:\.\d+)?)時間(?:(\d+)分)?(?:\(([^)]*)\))?", line
        )
        seconds = (float(duration[2]) * 3600 + int(duration[3] or 0) * 60) if duration else None
        components = [
            {"source_taxon_label": m[1], "reported_count": int(m[2])}
            for m in re.finditer(r"(鮎|オイカワ|カワムツ)(\d+)匹", line)
        ]
        level = re.search(r"水位([\d.m]+)", line)
        row = base_fact(
            "gunma_gunmer_historical_partial", hashlib.sha256(data).hexdigest(), ordinal, day
        )
        row.update(
            source_sequence=int(header[1]),
            source_header_offset=header.start(),
            reported_year=year,
            reported_month=month,
            source_date_precision_label=label,
            date_precision="day" if label.endswith("日") else "month_period",
            historical_year_not_coerced=True,
            reported_catch_count=int(quantity[1]) if quantity else None,
            catch_count_scope="source_reported_ayu_context; explicit species components kept separately, not summed",
            caught_components=components,
            reported_duration_seconds=seconds,
            duration_approximate=bool(duration and duration[1]),
            clock_intervals=clock_intervals(duration[4] or "", japanese=True) if duration else [],
            source_water_level_label=level[1] if level else None,
            water_level_meaning="Source gauge level, not fishing depth.",
            actor_review="Personal diary context; companion scope may require individual report review.",
            catch_basis="Source reported; decoy, retained and released basis unknown.",
            method_review="Tomozuri/lure/snagging not interchangeable with feeding response.",
            use_masks={
                "reported_count": quantity is not None,
                "explicit_reported_zero": bool(quantity and int(quantity[1]) == 0),
                "reported_duration": seconds is not None,
                "count_exposure_association_candidate": quantity is not None
                and seconds is not None
                and seconds > 0,
                "exact_date_weather_link": day is not None,
                "direct_feeding_response_calibration": False,
            },
        )
        result.append(row)
    return result


def load_partial(data_root, registry_path=None):
    import json
    from pathlib import Path

    registry = json.loads(
        Path(
            registry_path or Path(__file__).with_name("gunma_partial_review_20261130.json")
        ).read_text()
    )
    asset = registry["report_asset"]
    data = (Path(data_root) / asset["path"]).read_bytes()
    if len(data) != asset["bytes"] or hashlib.sha256(data).hexdigest() != asset["sha256"]:
        raise ValueError("Source pin mismatch")
    return parse_partial(data)
