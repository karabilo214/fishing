"""Keep published competition outcomes at participant/team-event grain, without names."""

from __future__ import annotations

import json
import re
import urllib.request
from datetime import date
from decimal import Decimal, InvalidOperation
from pathlib import Path

from .japan_reports import plain
from .session_corpus import fetch_asset, verify

CATALOGUE = Path(__file__).with_name("israfish_sources.json")


def numeric(value):
    value = value.replace("\xa0", "").replace(" ", "").replace(",", ".")
    if not value or value in {"—", "-"}:
        return None
    try:
        result = Decimal(value)
    except InvalidOperation as error:
        raise ValueError("Unexpected competition numeric value") from error
    if not result.is_finite() or result < 0:
        raise ValueError("Invalid competition numeric value")
    return result


def parse(document, event, factory):
    start, end = date.fromisoformat(event["start"]), date.fromisoformat(event["end"])
    if end < start:
        raise ValueError("Reversed competition calendar")
    tables = re.findall(r'<table\b[^>]*id="results_table"[^>]*>(.*?)</table>', document, re.S)
    if not tables:
        return [], {"status": "no_structured_results", "records": 0}
    if len(tables) != 1:
        raise ValueError("Ambiguous competition result table")
    source_rows = re.findall(r"<tr\b([^>]*)>(.*?)</tr>", tables[0], re.S)
    headers = [
        plain(c).replace("↕", "").strip()
        for c in re.findall(r"<th\b[^>]*>(.*?)</th>", source_rows[0][1], re.S)
    ]
    count_header = next((h for h in ("Рыб", "Хвосты") if h in headers), None)
    if count_header is None:
        raise ValueError("Missing competition catch-count heading")
    participant_header = "Команда" if "Команда" in headers else "Участник"
    if participant_header not in headers or len(headers) != len(set(headers)):
        raise ValueError("Unexpected competition participant schema")
    results, identifiers = [], set()
    controls = None
    for attrs, body in source_rows[1:]:
        cells = re.findall(r"<td\b[^>]*>(.*?)</td>", body, re.S)
        if "totals-row" in attrs:
            if controls is not None:
                raise ValueError("Duplicate competition totals row")
            # The leading total label spans the participant columns.
            controls = [numeric(plain(c)) for c in cells[1:]]
            continue
        if len(cells) != len(headers):
            raise ValueError("Competition result row width changed")
        values = dict(zip(headers, cells, strict=True))
        linked_event = re.search(r"competition_id=(\d+)", values[participant_header])
        if linked_event is None or linked_event[1] != event["id"]:
            raise ValueError("Competition participant belongs to another event")
        identity = re.search(
            r"(?:[?&]|&amp;)(?:unit_id|participant_unit_id)=(\d+)",
            values[participant_header],
        )
        if identity is None or identity[1] in identifiers:
            raise ValueError("Missing or duplicate competition participant ID")
        identifiers.add(identity[1])
        count = numeric(plain(values[count_header]))
        if count is not None and count != count.to_integral_value():
            raise ValueError("Fractional competition fish count")
        mass = numeric(plain(values["Вес"])) if "Вес" in values else None
        flags = [
            "competition_selected_participants",
            "scored_catch_not_all_bites",
            "scoring_thresholds_unreviewed",
            "source_species_composition_unresolved",
            "effort_not_reported",
            "source_licence_unresolved_no_product_export",
        ]
        if "Тренировка" in event["name"]:
            flags.append("training_event_not_independent_natural_trip")
        if event.get("quality_notes"):
            flags.append("source_event_metadata_review_required")
        if count == 0 and mass is not None and mass != 0:
            flags.append("source_zero_count_nonzero_mass_conflict")
        # Calendar dates delimit the contest, not active fishing/person-hours.
        results.append(
            factory(
                "israfish_competitions",
                event["id"] + ":" + identity[1],
                "competition_team"
                if participant_header == "Команда"
                else "competition_participant",
                event.get("region", "Unresolved"),
                event.get("waterbody_key", "israfish:unresolved:" + event["id"]),
                country=event.get("country"),
                local_date=event["start"] if event["start"] == event["end"] else None,
                outcomes={
                    "source_scored_catch": {
                        "count": int(count) if count is not None else None,
                        "mass_kg": float(mass / 1000) if mass is not None else None,
                    }
                },
                flags=flags,
                context={
                    "source_url": event["url"],
                    "competition_id": event["id"],
                    "participant_unit_id": identity[1],
                    "competition_name": event["name"],
                    "contest_start_date": event["start"],
                    "contest_end_date": event["end"],
                    "source_sector": plain(values.get("Сектор", values.get("№", ""))) or None,
                    "source_zone": plain(values.get("Зона", "")) or None,
                    "source_beach": plain(values.get("Пляж", "")) or None,
                    "dependence_cluster": "israfish:" + event["id"],
                    "source_metadata_notes": event.get("quality_notes", []),
                },
            )
        )
    catch_headers = headers[headers.index("Вес") :] if "Вес" in headers else [count_header]
    if controls is None or len(controls) != len(catch_headers):
        raise ValueError("Competition control totals unavailable or schema changed")
    mismatches = []
    for header, field in ((count_header, "count"), ("Вес", "mass_kg")):
        if header not in catch_headers:
            continue
        control = controls[catch_headers.index(header)]
        measured = [r["outcomes"]["source_scored_catch"][field] for r in results]
        if control is None or any(v is None for v in measured):
            mismatches.append("unverifiable_" + field)
        else:
            expected = control / 1000 if field == "mass_kg" else control
            if abs(sum(Decimal(str(v)) for v in measured) - expected) > Decimal("0.000001"):
                mismatches.append("control_mismatch_" + field)
    for row in results:
        row["flags"].extend(mismatches)
    return results, {
        "status": "structured_results",
        "records": len(results),
        "explicit_zero_scored_results": sum(
            r["outcomes"]["source_scored_catch"]["count"] == 0 for r in results
        ),
        "control_flags": mismatches,
    }


def load_batch(root, factory, *, fetch=False):
    catalogue = json.loads(CATALOGUE.read_text())
    if sum(a["bytes"] for a in catalogue["assets"]) > catalogue["download_budget_bytes"]:
        raise ValueError("Competition download budget exceeded")
    for asset in catalogue["assets"]:
        if fetch:
            if asset.get("public_year_filter") and not (root / asset["path"]).exists():
                if (
                    asset["url"] != "https://israfish.co.il/API/public/index.php?lang=ru"
                    or asset["public_year_filter"] != "all"
                ):
                    raise ValueError("Unexpected public calendar filter")
                request = urllib.request.Request(
                    "https://israfish.co.il/API/public/index.php?lang=ru",
                    headers={"Cookie": "public_tournament_year=all"},
                )
                with urllib.request.urlopen(request, timeout=30) as response:  # noqa: S310
                    if response.url != asset["url"]:
                        raise ValueError("Unexpected public calendar redirect")
                    data = response.read(asset["bytes"] + 1)
                verify(data, asset)
                root.mkdir(parents=True, exist_ok=True)
                pending = root / (asset["path"] + ".download")
                pending.write_bytes(data)
                pending.replace(root / asset["path"])
            else:
                fetch_asset(root, asset)
        verify((root / asset["path"]).read_bytes(), asset)
    records, audits = [], {}
    for event in catalogue["events"]:
        if event["id"] in audits:
            raise ValueError("Duplicate competition event ID")
        rows, audit = parse((root / event["path"]).read_text(), event, factory)
        records.extend(rows)
        audits[event["id"]] = audit
    return (
        records,
        {
            "events": audits,
            "records": len(records),
            "quota_added": 0,
            "meaning": "Scored team/participant events; calendar duration is not active fishing effort.",
        },
        catalogue["assets"],
    )
