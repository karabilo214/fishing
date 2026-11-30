"""Prepare the bounded Marukyu herabuna pilot; retain biomass and participant clusters."""

from __future__ import annotations

import hashlib
import json
import re
import shutil
import subprocess
from decimal import Decimal
from pathlib import Path

from .japan_reports import digest
from .session_corpus import verify

EVENT = "marukyu_hera_konan_20240706"
CATALOGUE = Path(__file__).with_name("eurasia_competition_candidates.json")


def parse_summary(text, *, round_number, expected_participants=41):
    """Read the published overall table only; block tables repeat the same anglers."""
    if round_number not in {1, 2}:
        raise ValueError("Unsupported pinned round")
    basket_columns = 3 if round_number == 1 else 2
    candidates = {}
    for line in text.splitlines():
        # Names between registration and seat are intentionally never retained.
        match = re.match(r"^\s*(\d+)\s+(\d{4})\s+.+?\s+(\d+-\d+)\s+(.+?)\s*$", line)
        if not match:
            continue
        rank, registration, seat, tail = match.groups()
        numbers = tail.split()
        if numbers and numbers[-1] == "同重量":
            numbers.pop()
        if len(numbers) != basket_columns + 1 or any(
            re.fullmatch(r"\d+\.\d{2}", value) is None for value in numbers
        ):
            raise ValueError("Unexpected summary biomass columns")
        block = int(seat.split("-")[0])
        if (round_number == 1 and block not in {1, 2, 3, 4}) or (
            round_number == 2 and block not in range(10, 17)
        ):
            raise ValueError("Unexpected competition block")
        if registration in candidates:
            raise ValueError("Repeated participant in overall table")
        candidates[registration] = {
            "rank": int(rank),
            "block": block,
            "source_competition_score_mass_kg": str(Decimal(numbers[-1])),
        }
    if len(candidates) != expected_participants:
        raise ValueError("Incomplete overall participant table")
    if {v["rank"] for v in candidates.values()} != set(range(1, expected_participants + 1)):
        raise ValueError("Incomplete or duplicated ranks")
    return candidates


def prepare(round1_text, round2_text):
    """Return one anonymised participant-day unit, with two dependent round outcomes."""
    first = parse_summary(round1_text, round_number=1)
    second = parse_summary(round2_text, round_number=2)
    if first.keys() != second.keys():
        raise ValueError("Round participant sets differ")
    event_cluster = hashlib.sha256(EVENT.encode()).hexdigest()
    rows = []
    for registration in sorted(first):
        cluster = hashlib.sha256(f"{EVENT}:{registration}".encode()).hexdigest()
        outcomes = []
        for round_number, table, start, end in (
            (1, first, "07:00", "10:00"),
            (2, second, "11:00", "14:00"),
        ):
            outcomes.append(
                {
                    "round": round_number,
                    "local_start_time": start,
                    "local_end_time": end,
                    "competition_elapsed_hours": 3,
                    **table[registration],
                }
            )
        rows.append(
            {
                "source_id": EVENT,
                "unit_key": cluster,
                "participant_cluster_hash": cluster,
                "event_cluster_hash": event_cluster,
                "local_date": "2024-07-06",
                "country": "JP",
                "continent": "Eurasia",
                "waterbody_source_label": "甲南へらの池",
                "target_source_label": "へら鮒",
                "target_taxa": [],
                "round_outcomes": outcomes,
                "flags": [
                    "biomass_not_fish_count",
                    "managed_competition_pond",
                    "same_event_shared_conditions",
                    "rounds_not_independent_participants",
                    "competition_elapsed_time_not_verified_active_effort",
                    "published_total_retained_no_tare_recalculation",
                    "target_taxonomy_and_feeding_profile_review_pending",
                    "public_results_no_open_reuse_license_found",
                    "not_quota_qualified",
                ],
            }
        )
    return rows, {
        "participant_day_units": len(rows),
        "participant_clusters": len(rows),
        "event_clusters": 1,
        "round_outcomes": 2 * len(rows),
        "duplicate_block_tables_counted": 0,
        "quota_added": 0,
    }


def pdf_text(path):
    executable = shutil.which("pdftotext")
    if executable is None:
        raise ValueError("Poppler pdftotext is required for the pinned competition pilot")
    try:
        result = subprocess.run(  # noqa: S603 - fixed command and verified source PDF.
            [executable, "-layout", str(path), "-"],
            check=True,
            capture_output=True,
            text=True,
            timeout=30,
        )
    except (OSError, subprocess.SubprocessError) as error:
        raise ValueError("Unable to extract pinned competition PDF text") from error
    if len(result.stdout) > 2_000_000:
        raise ValueError("Competition PDF text budget exceeded")
    return result.stdout


def load_batch(root, factory):
    """Read the existing private bounded pilot; no bulk fetching or product permission."""
    catalogue = json.loads(CATALOGUE.read_text())
    event = next(c for c in catalogue["candidates"] if c["source_id"] == EVENT)
    assets = [a for a in event["assets"] if "path" in a]
    expected = {"marukyu-konan.html", "konan-round1.pdf", "konan-round2.pdf"}
    if len(assets) != len(expected) or {a["path"] for a in assets} != expected:
        raise ValueError("Unexpected bounded competition asset set")
    if sum(a["bytes"] for a in assets) > catalogue["budget_bytes"]:
        raise ValueError("Competition source budget exceeded")
    for asset in assets:
        verify((root / asset["path"]).read_bytes(), asset)
    source_rows, audit = prepare(
        pdf_text(root / "konan-round1.pdf"), pdf_text(root / "konan-round2.pdf")
    )
    rows = [
        factory(
            EVENT,
            r["unit_key"],
            "competition_participant_day",
            "Eurasia",
            "JP:source-label:" + digest(r["waterbody_source_label"]),
            country=r["country"],
            local_date=r["local_date"],
            outcomes={"published_competition_scores": {"entries": r["round_outcomes"]}},
            flags=r["flags"] + ["bulk_and_product_redistribution_permission_unresolved"],
            context={
                "source_url": event["source_url"],
                "source_target_label": r["target_source_label"],
                "source_waterbody_label": r["waterbody_source_label"],
                "participant_cluster_hash": r["participant_cluster_hash"],
                "event_cluster_hash": r["event_cluster_hash"],
                "rights_status": "permission_required_no_bulk_or_product_export",
            },
        )
        for r in source_rows
    ]
    audit["rights_status"] = "permission_required_no_bulk_or_product_export"
    return (
        rows,
        audit,
        [
            {
                **a,
                "source": EVENT,
                "license": None,
                "attribution": "MARUKYU, Konan event 2024-07-06",
            }
            for a in assets
        ],
    )
