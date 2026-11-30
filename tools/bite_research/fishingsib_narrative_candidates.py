"""Reuse grounded Russian-language cues on pinned FishingSib narratives, never as sessions."""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import unicodedata
from collections import Counter
from pathlib import Path

from .expansion_batch import CATALOGUE, ListingParser, clean_text, clock_window, parse_reports
from .session_corpus import verify
from .ukraine_session_candidates import VERSION as SCANNER_VERSION
from .ukraine_session_candidates import scan_text


def narratives(document):
    """Match the existing adapter's canonical narrative digest before scanning any text."""
    original = {r["report_id"]: r for r in parse_reports(document)}
    parser = ListingParser()
    parser.feed(document)
    output = {}
    for section in parser.root.nodes():
        if section.tag != "section" or not section.has_class("articleFS"):
            continue
        articles = [
            n for n in section.nodes() if n.tag == "article" and n.has_class("articleFS__content")
        ]
        if len(articles) != 1:
            continue
        article = articles[0]
        path = next(
            (
                n.attrs.get("href", "")
                for n in article.nodes()
                if n.tag == "a" and re.fullmatch(r"/tidings/view/\d+/", n.attrs.get("href", ""))
            ),
            None,
        )
        if path is None:
            continue
        identifier = path.split("/")[-2]
        body = next((n for n in article.nodes() if n.has_class("js-readmore")), article)
        text = clean_text(body.text())
        digest = hashlib.sha256(text.encode()).hexdigest()
        if identifier not in original or digest != original[identifier]["text_sha256"]:
            raise ValueError("FishingSib narrative identity differs from existing adapter")
        output[identifier] = {
            "text": text,
            "text_sha256": digest,
            "structured_reported_clock": clock_window(
                original[identifier]["fields"].get("time", "")
            ),
        }
    if set(output) != set(original):
        raise ValueError("FishingSib narrative coverage differs from existing adapter")
    return output


def scan(root, catalogue):
    records, versions = {}, {}
    assets = [a for a in catalogue["assets"] if a["source"] == "fishingsib2026"]
    total = sum(a["bytes"] for a in assets)
    if total > catalogue["download_budget_bytes"]:
        raise ValueError("Pinned FishingSib source budget exceeded")
    for asset in assets:
        path = Path(asset["path"])
        if path.is_absolute() or ".." in path.parts:
            raise ValueError("Unsafe FishingSib source path")
        raw = (root / path).read_bytes()
        verify(raw, asset)
        for identifier, body in narratives(raw.decode("utf8")).items():
            versions.setdefault(identifier, set()).add(body["text_sha256"])
            if identifier in records:
                continue
            normalized = " ".join(unicodedata.normalize("NFKC", body["text"]).casefold().split())
            cues = scan_text(normalized)
            cues["features"]["personal_quantity_and_structured_clock_candidate"] = bool(
                body["structured_reported_clock"]
                and not cues["features"]["multiple_days_or_comparison"]
                and not cues["features"]["positive_and_zero_claims_require_scope_review"]
                and any(
                    c["actor_scope"] == "author_explicit"
                    and c["timing_scope"] != "partial_stage_candidate"
                    and c["kind"] in {"fish_count_candidate", "zero_catch_phrase_candidate"}
                    for c in cues["counts"]
                )
            )
            records[identifier] = {
                "report_id": identifier,
                "source_asset_path": asset["path"],
                "source_asset_sha256": asset["sha256"],
                "text_sha256": body["text_sha256"],
                "normalized_text_sha256": hashlib.sha256(normalized.encode()).hexdigest(),
                "source_scope": "published_report_narrative_not_verified_whole_outing",
                "structured_reported_clock": body["structured_reported_clock"],
                **cues,
            }
    for identifier, row in records.items():
        row["narrative_versions"] = len(versions[identifier])
        row["snapshot_narrative_conflict_requires_review"] = len(versions[identifier]) > 1
    rows = list(records.values())
    priority = sorted(
        [
            r
            for r in rows
            if r["priority_score"] and (r["counts"] or r["windows"] or r["target_candidates"])
        ],
        key=lambda r: (-r["priority_score"], r["report_id"]),
    )
    audit = {
        "adapter_version": "fishingsib-narrative-candidates/1",
        "scanner_version": SCANNER_VERSION,
        "transfer_validation": "Russian-language cues reused without a FishingSib-specific gold precision estimate; every match remains unreviewed.",
        "source_id": "fishingsib2026",
        "verified_html_assets": len(assets),
        "source_bytes": total,
        "unique_reports": len(rows),
        "narrative_version_conflicts": sum(len(v) > 1 for v in versions.values()),
        "candidate_reports": len(priority),
        "feature_counts": dict(Counter(k for r in rows for k, v in r["features"].items() if v)),
        "lexical_mentions": dict(Counter(k for r in rows for k in r["lexical_mentions"])),
        "quota_added": 0,
        "model_calls": 0,
        "new_downloads": 0,
        "meaning": "Unreviewed narrative cues, not targets, scientific taxa, fish population or independent sessions. No raw prose, names, places or coordinates exported.",
    }
    return priority, audit


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=Path("research-data/expansion-20261130"))
    parser.add_argument(
        "--out", type=Path, default=Path("research-data/fishingsib-narrative-candidates-20261130")
    )
    args = parser.parse_args(argv)
    rows, audit = scan(args.data, json.loads(CATALOGUE.read_text()))
    args.out.mkdir(parents=True, exist_ok=True)
    payload = "".join(json.dumps(r, ensure_ascii=False, sort_keys=True) + "\n" for r in rows)
    (args.out / "candidates.jsonl").write_text(payload)
    audit["queue_sha256"] = hashlib.sha256(payload.encode()).hexdigest()
    audit["catalogue_sha256"] = hashlib.sha256(CATALOGUE.read_bytes()).hexdigest()
    (args.out / "audit.json").write_text(json.dumps(audit, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps(audit, ensure_ascii=False))


if __name__ == "__main__":
    main()
