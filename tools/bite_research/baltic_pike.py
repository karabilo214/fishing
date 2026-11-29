"""Audit independent paired coastal pike surveys without treating CPUE as a census."""

import argparse
import hashlib
import json
import math
import warnings
from collections import defaultdict
from datetime import date, timedelta
from pathlib import Path

FILES = {
    "Data_Angling_Boat_Grouped.rds": "638c5dd49888579290593a7ac2cffae577e024a675c2ceb36edf7faaf03e7c50",
    "Data_Spring_Gillnets.rds": "3564e8f29cbe184fd62b9b5f484e624dacd0986b6458846c237f28506d1f8693",
    "Data_Length.rds": "d9aa93d76ae6209ae7471ac9099776dd141e6f929a12524251cc811e722e8091",
}
AREAS = {"Grabow", "Ummanz", "Neuensiener_Selliner_See"}


def numeric(row, key, *, integer=False, positive=False):
    raw = row[key]
    if raw is None or isinstance(raw, bool):
        raise ValueError(f"Missing or invalid {key}")
    value = float(raw)
    if not math.isfinite(value) or value < 0 or (positive and value == 0):
        raise ValueError(f"Invalid {key}")
    if integer and not value.is_integer():
        raise ValueError(f"Expected count: {key}")
    return int(value) if integer else value


def base(row):
    if row["Area_Name"] not in AREAS or row["Site"] not in {"MPA", "OA"}:
        raise ValueError("Unknown area or site")
    serial = numeric(row, "Date", integer=True)
    return {
        "area": row["Area_Name"],
        "site_source_code": row["Site"],
        "local_date": (date(1970, 1, 1) + timedelta(days=serial)).isoformat(),
        "timezone": None,
    }


def normalize_angling(row):
    result = base(row)
    captures = numeric(row, "Captured_Pike_No", integer=True)
    bites = numeric(row, "All_Bites", integer=True)
    attacks = numeric(row, "Attacks", integer=True)
    followers = numeric(row, "Follower", integer=True)
    if attacks != captures + bites:
        raise ValueError("Attacks must equal captures plus unsuccessful bites")
    if row["MPA_Comparison"] not in {"Random_Angling", "Nonrandom_Angling"}:
        raise ValueError("Unknown sampling stratum")
    result.update(
        {
            "captures": captures,
            "unsuccessful_bites": bites,
            "attacks": attacks,
            "followers": followers,
            "recorded_anglers": numeric(row, "n_anglers", integer=True, positive=True),
            "source_effort_seconds": numeric(row, "Sum_Effort_h", positive=True) * 3600,
            "effort_semantics": "Sum_Effort_h; boat-versus-angler denominator requires review",
            "sampling_stratum": row["MPA_Comparison"],
            "boat_cluster": hashlib.sha256(f"osf-cfj7x:{row['Boat_Captain']}".encode()).hexdigest()[
                :16
            ],
            "attack_fraction": attacks / (attacks + followers) if attacks + followers else None,
            "landing_fraction": captures / attacks if attacks else None,
        }
    )
    return result


def normalize_net(row):
    result = base(row)
    if row["Gear"] != "S" or row["Net_Type"] not in {"Pike_Gillnets", "Bait_Gillnets"}:
        raise ValueError("Unknown net gear/type")
    seconds = numeric(row, "Session_Hours", positive=True) * 3600
    length = numeric(row, "Net_Length", positive=True)
    result.update(
        {
            "captures": numeric(row, "Captured_Pike_No", integer=True),
            "net_type": row["Net_Type"],
            "net_id": row["Net_ID"],
            "soak_seconds": seconds,
            "net_length_m": length,
            "effort_m_seconds": seconds * length,
        }
    )
    return result


def summarize(records, kind):
    groups = defaultdict(lambda: {"rows": 0, "zero_capture_rows": 0, "captures": 0, "effort": 0.0})
    for row in records:
        stratum = row["sampling_stratum"] if kind == "angling" else row["net_type"]
        group = groups[(row["area"], row["site_source_code"], stratum)]
        group["rows"] += 1
        group["zero_capture_rows"] += row["captures"] == 0
        group["captures"] += row["captures"]
        group["effort"] += row["source_effort_seconds" if kind == "angling" else "effort_m_seconds"]
    return [
        {
            "area": area,
            "site_source_code": site,
            "stratum": stratum,
            **values,
            "effort_unit": "source_effort_seconds" if kind == "angling" else "m*s",
        }
        for (area, site, stratum), values in sorted(groups.items())
    ]


def paired_comparisons(groups):
    pairs = defaultdict(dict)
    for group in groups:
        pairs[(group["area"], group["stratum"])][group["site_source_code"]] = group
    result = []
    for (area, stratum), sites in sorted(pairs.items()):
        if set(sites) != {"MPA", "OA"}:
            raise ValueError("Incomplete protected/open pair")
        protected, opened = sites["MPA"], sites["OA"]
        protected_rate = protected["captures"] / protected["effort"]
        open_rate = opened["captures"] / opened["effort"]
        result.append(
            {
                "area": area,
                "stratum": stratum,
                "protected_to_open_rate_ratio": protected_rate / open_rate if open_rate else None,
                "interpretation": "Descriptive pooled ratio within source stratum; "
                "not a causal estimate, fitted effect or bite-index multiplier.",
            }
        )
    return result


def load_pinned(path):
    if hashlib.sha256(path.read_bytes()).hexdigest() != FILES[path.name]:
        raise ValueError(f"Unreviewed source version: {path.name}")
    import rdata  # Optional dependency; offline core tests do not require it.

    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter("always", UserWarning)
        frame = rdata.read_rds(path)
    rows = json.loads(frame.to_json(orient="records", double_precision=15))
    return rows, sorted({str(item.message) for item in caught})


def audit(directory):
    loaded = {name: load_pinned(directory / name) for name in FILES}
    angling = [normalize_angling(r) for r in loaded["Data_Angling_Boat_Grouped.rds"][0]]
    nets = [normalize_net(r) for r in loaded["Data_Spring_Gillnets.rds"][0]]
    lengths = loaded["Data_Length.rds"][0]
    return {
        "study_doi": "10.1111/fme.12769",
        "repository": "https://osf.io/cfj7x/",
        "scientific_name": "Esox lucius",
        "country": "DE",
        "source_sha256": FILES,
        "dataset_license": None,
        "rights_status": "OSF node_license null; no wiki/license file in listed deposit",
        "reader_warnings": {name: value[1] for name, value in loaded.items()},
        "summary": {
            "angling_rows": len(angling),
            "angling_captures": sum(r["captures"] for r in angling),
            "angling_zero_capture_rows": sum(r["captures"] == 0 for r in angling),
            "gillnet_rows": len(nets),
            "gillnet_captures": sum(r["captures"] for r in nets),
            "gillnet_zero_capture_rows": sum(r["captures"] == 0 for r in nets),
            "length_rows": len(lengths),
            "missing_lengths": sum(r["Total_Length_cm"] is None for r in lengths),
            "angling_groups": summarize(angling, "angling"),
            "gillnet_groups": summarize(nets, "gillnet"),
            "angling_paired_comparisons": paired_comparisons(summarize(angling, "angling")),
            "gillnet_paired_comparisons": paired_comparisons(summarize(nets, "gillnet")),
        },
        "calibration_ready": False,
        "eligible_for_index": False,
        "index_delta": None,
        "review_findings": [
            {
                "field": "angling_observations",
                "paper_section_2_5_3_1": 178,
                "deposit": len(angling),
            },
            "Sum_Effort_h and n_anglers require denominator clarification before CPUE fitting.",
            "Random and nonrandom sampling strata must remain separate.",
            "Net and angling catches are relative abundance proxies, not a population census.",
            "Paired areas are independent of the single-lake learning dataset; not independent "
            "replicates within dates, boats or sites.",
            "No event-level history of harvest/release or recovery period in these tables.",
            "Unspecified deposit license does not authorize product reuse or redistribution.",
        ],
        "angling_records": angling,
        "net_records": nets,
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    result = audit(args.directory)
    args.output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps({k: v for k, v in result["summary"].items() if not isinstance(v, list)}))
