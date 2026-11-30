"""Conservative lexical preparation of existing FishingSib structured fields."""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sqlite3
from collections import Counter
from pathlib import Path

REVIEW = Path(__file__).with_name("fishingsib_field_review.json")
NUMBER = r"\d+(?:[.,]\d+)?"
COUNT = r"\d+(?:\s*[-–]\s*\d+)?\+?"
UNITS = r"(?:кг|килограмм(?:а|ов)?|гр(?:амм(?:а|ов)?)?|г)"


def normalize(text):
    return re.sub(r"\s+", " ", text.casefold()).strip()


def digest(value):
    return hashlib.sha256(value.encode()).hexdigest()


def quantity(token):
    token = token.replace(" ", "").replace("–", "-")
    if token.endswith("+"):
        return {"kind": "plus_notation", "lower_reference": int(token[:-1])}
    if "-" in token:
        low, high = map(int, token.split("-"))
        if low > high:
            return {"kind": "unresolved_reversed_range"}
        return {"kind": "range", "min": low, "max": high}
    return {"kind": "point", "value": int(token)}


def parse_catch(value, review=None):
    review = review or json.loads(REVIEW.read_text())
    text = normalize(value or "")
    stripped = re.sub(r"[^\wё]+", "", text)
    if not text:
        return {"status": "missing", "caught_labels": [], "counts": [], "masses": [], "fates": []}
    result = {
        "status": "unresolved_text",
        "caught_labels": [],
        "counts": [],
        "masses": [],
        "fates": [],
    }
    if stripped in review["zero_labels"]:
        result.update(
            status="explicit_numeric_zero", whole_field_count={"kind": "point", "value": 0}
        )
        return result
    if stripped in {re.sub(r"[^\wё]+", "", s) for s in review["non_numeric_status_labels"]}:
        result["status"] = "non_numeric_description"
        return result
    labels = []
    for label, pattern in review["caught_label_patterns"].items():
        for match in re.finditer(r"(?<![а-яёa-z])(?:" + pattern + r")(?![а-яёa-z])", text):
            labels.append((match.start(), match.end(), label))
    result["caught_labels"] = sorted({label for _, _, label in labels})
    result["caught_label_forms"] = [
        {"common_label": label, "source_form": text[start:end]} for start, end, label in labels
    ]
    count_spans = set()
    for start, end, label in labels:
        before, after = text[:start], text[end:]
        prefix = re.search(r"(?<!\d)(?<!\d[.,])(" + COUNT + r")\s*(?:шт\.?\s*)?$", before)
        suffix = re.match(r"\s*[,.:]?\s*(" + COUNT + r")\s*шт(?:ук[аи]?)?\b", after)
        if prefix:
            span = (prefix.start(1), start)
            # Values preceded by mass units or comparisons are not fish counts.
            preceding = before[: prefix.start(1)]
            qualifier = re.search(
                r"(?:до|от|около|более|менее|примерно|приблизительно|по|±|~)\s*$", preceding
            )
            amount = quantity(prefix.group(1))
            if qualifier:
                word = qualifier.group().strip()
                if word in {"до", "от", "более", "менее"}:
                    amount = {"kind": "bound", "source_qualifier": word, "reference": amount}
                elif word != "по":
                    amount = {"kind": "approximate", "source_qualifier": word, "reference": amount}
            count_spans.add(span)
            result["counts"].append(
                {
                    "source_label": label,
                    "quantity": amount,
                    "scope": "taxon_component_unknown_catcher_and_stage",
                }
            )
        elif suffix:
            count_spans.add((end + suffix.start(1), end + suffix.end(1)))
            result["counts"].append(
                {
                    "source_label": label,
                    "quantity": quantity(suffix.group(1)),
                    "scope": "taxon_component_unknown_catcher_and_stage",
                }
            )
    # Count units without a named taxon are still useful, with unknown component scope.
    for match in re.finditer(
        r"(?<!\d)(?<!\d[.,])("
        + COUNT
        + r")\s*(?:шт(?:ук[аи]?)?|хвост(?:а|ов|иков)?|голов(?:а|ы)?|рыб(?:а|ы|ов)?)\b",
        text,
    ):
        if any(a <= match.start(1) < b for a, b in count_spans):
            continue
        preceding = text[: match.start()]
        fate = (
            "retained"
            if re.search(r"(?:взял|забрал)\s*$", preceding)
            else ("released" if re.search(r"(?:отпустил|выпустил)\s*$", preceding) else None)
        )
        result["counts"].append(
            {
                "source_label": None,
                "quantity": quantity(match.group(1)),
                "scope": "fate_component" if fate else "unspecified_component",
                "fate": fate,
            }
        )
    whole = re.fullmatch(
        r"("
        + COUNT
        + r")\s*(?:шт(?:ук[аи]?)?|хвост(?:а|ов|иков)?|голов(?:а|ы)?|рыб(?:а|ы|ов)?)\s*[.!🎣]*",
        text,
    )
    if whole:
        result["whole_field_count"] = quantity(whole.group(1))
    # A mass number never becomes a fish count. Ranges/bounds remain as reported.
    for match in re.finditer(
        r"(?<!\d)(?<!\d[.,])(?P<qual>чуть больше|чуть менее|чуть меньше|приблизительно|около|примерно|более|менее|больше|меньше|до|от|почти|по|под|за|±|~)?\s*(?P<lo>"
        + NUMBER
        + r")(?:\s*[-–]\s*(?P<hi>"
        + NUMBER
        + r"))?\s*(?P<unit>"
        + UNITS
        + r")(?![а-яё])",
        text,
    ):

        def number(value):
            return float(value.replace(",", "."))

        factor = 1.0 if match["unit"].startswith(("кг", "килограмм")) else 0.001
        qualifier = match["qual"]
        after_mass = text[match.end() :]
        if re.match(r"[. ]*(?:примерно|с хвостиком)", after_mass):
            qualifier = "примерно"
        amount = {
            "kind": "range"
            if match["hi"]
            else (
                "approximate"
                if qualifier in {"около", "примерно", "приблизительно", "почти", "±", "~"}
                else "bound"
                if qualifier
                in {
                    "более",
                    "менее",
                    "больше",
                    "меньше",
                    "чуть больше",
                    "чуть менее",
                    "чуть меньше",
                    "до",
                    "от",
                    "под",
                    "за",
                }
                else "point"
            ),
            "value_kg": number(match["lo"]) * factor,
            "source_qualifier": qualifier,
        }
        if match["hi"]:
            amount["max_kg"] = number(match["hi"]) * factor
            if amount["value_kg"] > amount["max_kg"]:
                amount["kind"] = "unresolved_reversed_range"
        prefix = text[: match.start()]
        scope = "unspecified_mass_component"
        if qualifier == "по":
            scope = "per_fish_mass"
        elif qualifier in {"до", "от"} and labels:
            scope = "fish_size_bound_not_bag"
        elif re.search(r"(?:топ|самый большой|самого большого)\s*$", prefix):
            scope = "single_largest_fish"
        elif "забрал" in text or "взял" in text:
            scope = "retained_or_mixed_scope_unresolved"
        elif "на фото" in text:
            scope = "pictured_subset_not_verified_whole_catch"
        elif re.fullmatch(r"\s*" + re.escape(match.group()) + r"[.! ]*", text):
            scope = "whole_field_reported_mass_unknown_catcher"
        elif "общий вес" in text or "суммарно" in text or "в сумме" in text:
            scope = "claimed_report_total_mass"
        result["masses"].append({"quantity": amount, "scope": scope})
    # Fate statements remain scoped; singular grammatical form implies no count.
    if re.search(r"отпущ|отпуст|выпущ|выпуст", text):
        all_released = bool(
            re.fullmatch(r"(?:улов |весь улов |вся рыба |мелочь,? )?отпущен[аы]?[.! ,]*", text)
            or re.search(r"(?:вся рыба|весь улов) (?:отпущен|выпущен)", text)
        )
        result["fates"].append(
            {
                "fate": "released",
                "scope": "all_reported_catch"
                if all_released
                else "partial_or_taxon_scope_unresolved",
            }
        )
    if re.search(r"забрал|взял|забирал", text):
        result["fates"].append({"fate": "retained", "scope": "partial_scope_unresolved"})
    fate_numbers = set()
    for pattern, verb_first in (
        (
            r"(?<!\d)(?<!\d[.,])(\d+)\s*(шт(?:ук[аи]?)?\.?)?\s*(забрал|взял|отпустил|выпустил)\b",
            False,
        ),
        (r"\b(забрал|взял|отпустил|выпустил)\s*(\d+)\s*(шт(?:ук[аи]?)?\.?)?(?![\d.,])", True),
    ):
        for match in re.finditer(pattern, text):
            verb = match[1] if verb_first else match[3]
            value = int(match[2] if verb_first else match[1])
            explicit_unit = match[3] if verb_first else match[2]
            identity = (
                "released" if verb in {"отпустил", "выпустил"} else "retained",
                value,
                bool(explicit_unit),
            )
            if identity not in fate_numbers:
                fate_numbers.add(identity)
                result["fates"].append(
                    {
                        "fate": identity[0],
                        "reported_number": value,
                        "quantity_unit": "fish_count" if explicit_unit else "not_explicit",
                        "scope": "local_component_not_verified_whole_report",
                    }
                )
    result["ambiguities"] = [
        name
        for pattern, name in (
            (r"первый день|второй день|в субботу|в воскресенье", "multiple_stages_or_days"),
            (
                r"у меня|у него|у остальных|напарник|на двоих|на троих",
                "person_or_party_scope_requires_review",
            ),
            (r"на фидер|на поплавок|на пикер|на мах", "method_components_not_separate_trips"),
            (r"сход|сош[её]л|холост", "lost_or_unlanded_outcomes_present"),
            (
                r"около|примерно|пару|десят|±|\+|более|менее|почти|несколько|много|куча",
                "approximate_partial_or_bounded_information",
            ),
        )
        if re.search(pattern, text)
    ]
    if (
        any(result[k] for k in ("caught_labels", "counts", "masses", "fates"))
        or "whole_field_count" in result
    ):
        result["status"] = "partial_structured_facts"
    return result


def prepare(rows, review=None):
    review = review or json.loads(REVIEW.read_text())
    output = []
    for row in rows:
        fields = row["context"].get("source_fields", {})
        catch = parse_catch(fields.get("catch"), review)
        methods = []
        unreviewed_method = False
        for label in normalize(fields.get("method", "")).split(";"):
            label = label.strip()
            if not label:
                continue
            if label in review["method_labels"]:
                methods.append(review["method_labels"][label])
            else:
                unreviewed_method = True
        conflict = bool(row["context"].get("alternate_fields"))
        masks = {
            "caught_common_label_description": bool(catch["caught_labels"]),
            "reported_count_component_description": bool(catch["counts"]),
            "reported_exact_taxon_count_component": any(
                c["source_label"] and c["quantity"]["kind"] == "point" for c in catch["counts"]
            ),
            "whole_field_count_description": "whole_field_count" in catch,
            "explicit_whole_field_numeric_zero": catch["status"] == "explicit_numeric_zero",
            "mass_component_description": bool(catch["masses"]),
            "fate_description": bool(catch["fates"]),
            "method_description": bool(methods),
            "canonical_source_snapshot_consistent": not conflict,
            "fishing_date_available_from_existing_adapter": bool(row.get("local_date")),
            "reported_clock_window_available_from_existing_adapter": bool(
                row["context"].get("reported_clock_window")
            ),
            "count_and_clock_field_cooccurrence": bool(
                catch["counts"] or "whole_field_count" in catch
            )
            and bool(row["context"].get("reported_clock_window")),
            "mass_and_clock_field_cooccurrence": bool(catch["masses"])
            and bool(row["context"].get("reported_clock_window")),
            "explicit_target_available": False,
            "normalized_person_hour_cpue": False,
            "independent_session_quota": False,
        }
        output.append(
            {
                "source_id": row["source_id"],
                "unit_key": row["unit_key"],
                "source_url": row["context"].get("source_url"),
                "source_snapshots": row["context"].get("source_snapshots", []),
                "source_field_digests": {k: digest(v) for k, v in fields.items() if v},
                "source_field_availability": {
                    k: bool(fields.get(k))
                    for k in ("catch", "method", "date", "time", "place", "weather", "tackle")
                },
                "catch_facts": catch,
                "methods": sorted(set(methods)),
                "unreviewed_method_present": unreviewed_method,
                "use_masks": masks,
                "blockers": {
                    "explicit_target_available": ["catch_and_method_do_not_establish_goal"],
                    "normalized_person_hour_cpue": ["actual_individual_effort_not_verified"],
                    "independent_session_quota": [
                        "individual_session_sampling_scope_not_qualified"
                    ],
                },
                "rights_status": "source_licence_unresolved_research_quarantine",
            }
        )
    audit = {
        "review_version": review["version"],
        "field_review_sha256": hashlib.sha256(
            json.dumps(review, sort_keys=True, ensure_ascii=False).encode()
        ).hexdigest(),
        "reports": len(output),
        "source_fields": {
            k: sum(r["source_field_availability"][k] for r in output)
            for k in ("catch", "method", "date", "time", "place", "weather", "tackle")
        },
        "catch_statuses": dict(Counter(r["catch_facts"]["status"] for r in output)),
        "masks": {k: sum(r["use_masks"][k] for r in output) for k in output[0]["use_masks"]}
        if output
        else {},
        "count_quantity_kinds": dict(
            Counter(c["quantity"]["kind"] for r in output for c in r["catch_facts"]["counts"])
        ),
        "mass_quantity_kinds": dict(
            Counter(m["quantity"]["kind"] for r in output for m in r["catch_facts"]["masses"])
        ),
        "method_reports": dict(Counter(m for r in output for m in r["methods"])),
        "independent_quota_added": 0,
    }
    return output, audit


def load_snapshot(snapshot):
    """Read a caller-created stable snapshot; never open the live DB for writing."""
    with snapshot.open("rb") as stream:
        before = hashlib.file_digest(stream, "sha256").hexdigest()
    with sqlite3.connect(snapshot.resolve().as_uri() + "?mode=ro", uri=True) as db:
        rows = [
            json.loads(r[0])
            for r in db.execute(
                "SELECT payload FROM units WHERE source_id = ? ORDER BY unit_key",
                ("fishingsib2026",),
            )
        ]
    with snapshot.open("rb") as stream:
        after = hashlib.file_digest(stream, "sha256").hexdigest()
    if after != before:
        raise ValueError("Input snapshot changed while reading")
    output, audit = prepare(rows)
    audit["input_sqlite_sha256"] = before
    audit["input_source_id"] = "fishingsib2026"
    return output, audit


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--snapshot", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    rows, audit = load_snapshot(args.snapshot)
    args.output.mkdir(parents=True, exist_ok=True)
    for name, value in (("prepared.json", rows), ("audit.json", audit)):
        (args.output / name).write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps(audit, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
