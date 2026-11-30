"""One source-bound Ishiguro report; unrelated footer reports are not sessions."""

import hashlib
import json
import re
from datetime import date
from pathlib import Path

from tools.bite_research.gunma_ayu_diary import clock_intervals, document, normalized

FIELDS = {"釣行日", "釣行時間", "釣場", "ポイント", "釣り方", "釣魚", "釣果", "サイズ"}


def parse(data):
    doc = document(data, "utf-8")
    fields = {}
    for cells in doc.rows:
        if len(cells) < 2 or cells[0] not in FIELDS:
            if fields:
                break
            continue
        if cells[0] in fields:
            raise ValueError("Duplicate field in primary report table")
        fields[cells[0]] = normalized(cells[1])
    day = None
    if re.fullmatch(r"\d{4}/\d{2}/\d{2}", fields.get("釣行日", "")):
        try:
            day = date.fromisoformat(fields["釣行日"].replace("/", "-")).isoformat()
        except ValueError:
            pass
    quantity = re.fullmatch(r"アユ\s*(\d+)匹", fields.get("釣果", ""))
    title = normalized("".join(doc.title))
    title_count = re.search(r"(\d+(?:\.\d+)?)時間(\d+)匹", title)
    text = normalized("".join(doc.text))
    declared = re.search(r"トータル(\d+(?:\.\d+)?)時間(\d+)匹", text)
    aligned = bool(
        quantity
        and title_count
        and declared
        and int(quantity[1]) == int(title_count[2]) == int(declared[2])
        and float(title_count[1]) == float(declared[1])
    )
    intervals = clock_intervals(fields.get("釣行時間", ""))
    target_context = "鮎釣りへ行ってきました" in text and fields.get("釣り方") == "友釣り"
    return {
        "source_id": "ishiguro_staff_pilot",
        "report_id": "40512",
        "source_sha256": hashlib.sha256(data).hexdigest(),
        "local_date": day,
        "source_target_label": "アユ" if target_context else None,
        "target_intention_explicit_in_narrative": target_context,
        "source_method": fields.get("釣り方"),
        "reported_catch_count": int(quantity[1]) if quantity else None,
        "source_clock_intervals": intervals,
        "declared_fishing_seconds": float(declared[1]) * 3600 if aligned else None,
        "clock_interval_not_forced_active_effort": True,
        "quantity_elapsed_alignment_verified": aligned,
        "source_size_label": fields.get("サイズ"),
        "source_river_label": "九頭竜川" if "九頭竜川" in fields.get("釣場", "") else None,
        "actor_scope": "Principal staff narrator personal outing supported by explicit own outing and total; no group total stated.",
        "unknowns": [
            "Decoy inclusion/natural catch basis",
            "Retained/released total",
            "Individual age",
            "Exact active rod time",
            "Full substantive site terms",
        ],
        "reported_quantity_not_natural_decoy_free": True,
        "country": None,
        "coordinates": None,
        "quota_eligible": False,
        "product_export": False,
        "training_export": False,
        "policy_review_incomplete": True,
        "source_conditional_quantity_elapsed_candidate": bool(aligned and day and target_context),
    }


def load_pilot(data_root, registry_path=None):
    registry = json.loads(
        Path(
            registry_path or Path(__file__).with_name("ishiguro_single_pilot_20261130.json")
        ).read_text()
    )
    asset = registry["report_asset"]
    data = (Path(data_root) / asset["path"]).read_bytes()
    if len(data) != asset["bytes"] or hashlib.sha256(data).hexdigest() != asset["sha256"]:
        raise ValueError("Report pin mismatch")
    return parse(data)
