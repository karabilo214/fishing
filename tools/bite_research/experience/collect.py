"""Extract bounded behavioural observations without publishing source prose.

FishBase reuse is authorized by the project owner (2026-11-29); this is not
an assertion that the upstream license permits arbitrary commercial reuse.
An observation is not an independent experiment or an activity coefficient.
"""

import argparse
import hashlib
import html
import json
import re
import sqlite3
from collections import Counter
from pathlib import Path

SNAPSHOT_SHA256 = "87c99bc57f368c6102ea4042e7e6c8019c7405d5a352ead840f06244609ab101"
URL = "https://data.source.coop/cboettig/fishbase/fb/v26.06/parquet/species.parquet"
UNCERTAIN = re.compile(
    r"\b(?:suggest|possibly|probably|apparently|presumably|may|seems?|thought|likely)\b", re.I
)
LIFE_STAGE = re.compile(r"\b(?:juvenile|larva|larvae|young|fry|fingerling)\b", re.I)
REPRODUCTION = re.compile(r"\b(?:spawn\w*|breed\w*|reproduc\w*|courtship)\b", re.I)
NEGATION = re.compile(r"\b(?:not|never|non[- ]|rarely|inactive|except|unlike)\b", re.I)

CONDITIONAL_CONTEXT = re.compile(
    r"\b(?:winter|summer|spring|autumn|fall|rainy season|dry season|wet season|monsoon|drought|flood(?:ed|ing|s)?|temperatures?)\b",
    re.I,
)


def digest(value):
    return hashlib.sha256(
        json.dumps(value, sort_keys=True, ensure_ascii=False).encode()
    ).hexdigest()


def taxonomy(path):
    result = {}
    with sqlite3.connect(f"file:{Path(path).resolve()}?mode=ro", uri=True) as db:
        for (raw,) in db.execute("SELECT payload FROM species"):
            row = json.loads(raw)
            family = row.get("classification", {}).get("family")
            if not family or row.get("extinct") is True:
                continue
            for source in row["source_records"]:
                if source["provider"] == "fishbase":
                    key = int(source["taxon_id"].split(":")[-1])
                    item = {
                        "family": family,
                        "species": row["scientific_name"],
                        "taxonomy_source": row.get("classification_source_id"),
                    }
                    if key in result and result[key] != item:
                        raise ValueError("Ambiguous source taxon mapping")
                    result[key] = item
    return result


def classify(sentence):
    """Keep conjunctions and uncertain claims out of automatic rule promotion."""
    if REPRODUCTION.search(sentence) or re.match(
        r"^(?:Its |Their |The )?(?:prey|food|diet|predators)\b", sentence, re.I
    ):
        return []
    out = []
    periods = [
        name
        for name in ["nocturnal", "diurnal", "crepuscular"]
        if re.search(r"\b" + name + r"\b", sentence, re.I)
    ]
    if re.search(r"\b(?:active|feeds?|feeding)\b.{0,12}\bat night\b", sentence, re.I):
        periods.append("nocturnal")
    periods = sorted(set(periods))
    if len(periods) == 1:
        # Movement alone is not evidence about feeding or general activity.
        target = (
            "feeding_activity" if re.search(r"\bfeed\w*\b", sentence, re.I) else "general_activity"
        )
        if not re.search(r"\b(?:vertical|tidal|migration|movements?)\b", sentence, re.I):
            out.append(("daily_activity", target, periods[0]))
    # Only explicit preference, not mere occurrence, is coded as preference.
    preference = re.search(r"\bprefer\w*\b(.{0,120})", sentence, re.I)
    if preference:
        text = preference[1]
        if re.search(
            r"\b(?:slow[- ]flowing|slow current|sluggish|still water|standing water|stagnant)\b",
            text,
            re.I,
        ):
            out.append(("current", "habitat_preference", "slow"))
        elif re.search(
            r"\b(?:fast[- ]flowing|swift|strong current|rapid|fast current)\b", text, re.I
        ):
            out.append(("current", "habitat_preference", "fast"))
        if re.search(r"\b(?:vegetation|vegetated|macrophytes?|weeds?)\b", text, re.I):
            out.append(("vegetation", "habitat_preference", "present"))
    return out


def collect(snapshot, catalog):
    import pyarrow.parquet as pq

    raw_hash = hashlib.sha256(Path(snapshot).read_bytes()).hexdigest()
    if raw_hash != SNAPSHOT_SHA256:
        raise ValueError("Unreviewed FishBase snapshot")
    taxa = taxonomy(catalog)
    columns = ["SpecCode", "Genus", "Species", "Comments", "Fresh", "Brack", "Saltwater"]
    rows = pq.read_table(snapshot, columns=columns).to_pylist()
    records = {}
    audit = Counter()
    for row in rows:
        identifier = int(row["SpecCode"])
        if identifier not in taxa:
            audit["unresolved_taxonomy"] += 1
            continue
        text = html.unescape(re.sub(r"<[^>]+>", "", row["Comments"] or ""))
        for span in re.finditer(r".+?(?:(?<=[.!?])\s+(?=[A-Z])|$)", text, re.S):
            sentence = span[0].strip()
            if not sentence:
                continue
            definitions = classify(sentence)
            for group, target, condition in definitions:
                refs = sorted(
                    set(
                        int(n)
                        for block in re.findall(r"Refs?\.\s*([\d, ]+)", sentence)
                        for n in re.findall(r"\d+", block)
                    )
                )
                restrictions = []
                if UNCERTAIN.search(sentence):
                    restrictions.append("uncertain_source_language")
                if NEGATION.search(sentence):
                    restrictions.append("negation_or_exception_requires_review")
                if CONDITIONAL_CONTEXT.search(sentence):
                    restrictions.append("conditional_context_requires_review")
                if LIFE_STAGE.search(sentence):
                    restrictions.append("life_stage_requires_review")
                if target == "habitat_preference":
                    restrictions.append("habitat_preference_not_activity_effect")
                if not refs:
                    restrictions.append("primary_reference_not_resolved")
                record = {
                    "family": taxa[identifier]["family"],
                    "species": taxa[identifier]["species"],
                    "original_species": row["Genus"] + " " + row["Species"],
                    "taxonomy_source": taxa[identifier]["taxonomy_source"],
                    "mechanism_group": group,
                    "response_target": target,
                    "condition": condition,
                    "direction": "association",
                    "source_type": "reference_summary",
                    "source_url": f"https://www.fishbase.se/summary/{identifier}",
                    "source_record": f"fishbase:26.06:{identifier}:Comments",
                    "primary_reference_ids": refs,
                    "independence_group": "fishbase-ref:" + ",".join(map(str, refs))
                    if refs
                    else "fishbase-unresolved",
                    "source_snapshot_sha256": raw_hash,
                    "support": {
                        "normalization": "html_unescape_strip_tags/v1",
                        "text_sha256": hashlib.sha256(text.encode()).hexdigest(),
                        "start": span.start(),
                        "end": span.end(),
                        "clause_sha256": hashlib.sha256(sentence.encode()).hexdigest(),
                    },
                    "environments": [
                        name
                        for field, name in [
                            ("Fresh", "freshwater"),
                            ("Brack", "brackish"),
                            ("Saltwater", "marine"),
                        ]
                        if row.get(field) == 1
                    ],
                    "restrictions": restrictions,
                    "status": "source_observation_requires_review",
                    "eligible_for_index": False,
                }
                # Same source taxon + response + condition is one observation,
                # irrespective of repeated wording or duplicated references.
                key = digest([identifier, group, target, condition])
                record["id"] = "fee-observation:" + key[:24]
                if key in records:
                    audit["duplicate_taxon_response_condition"] += 1
                    continue
                records[key] = record
    observations = sorted(records.values(), key=lambda r: (r["family"], r["species"], r["id"]))
    return {
        "schema": "fishing-experience-observations/v1",
        "observations": observations,
        "audit": dict(audit),
        "counts": {
            "observations": len(observations),
            "species": len({r["species"] for r in observations}),
            "families": len({r["family"] for r in observations}),
            "by_mechanism": dict(Counter(r["mechanism_group"] for r in observations)),
            "feeding_observations": sum(
                r["response_target"] == "feeding_activity" for r in observations
            ),
            "requires_review": len(observations),
            "active_rules": 0,
        },
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--snapshot", type=Path, required=True)
    parser.add_argument("--catalog", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    result = collect(args.snapshot, args.catalog)
    args.output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps(result["counts"], ensure_ascii=False))
