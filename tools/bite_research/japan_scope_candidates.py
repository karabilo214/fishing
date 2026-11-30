"""Deterministic review candidates from pinned reports, never automatic scope or quota labels."""

from __future__ import annotations

import argparse
import hashlib
import json
import re
from collections import Counter
from pathlib import Path

from . import japan_reports
from .japan_preparation import review_index
from .japan_scope import TARGETS, blocks, normalized
from .session_corpus import verify, write_json

GOLD = [
    Path(__file__).with_name(name)
    for name in (
        "japan_scope_review.json",
        "japan_scope_batch2.json",
        "japan_scope_batch3.json",
        "japan_scope_batch4.json",
    )
]
PERSONAL = [
    re.compile(
        r"(?P<actor>私|自分|僕)(?:の)?(?:釣果|トータル|結果)(?:は|も|が|で|:)?\s*(?:合計)?\s*(?P<count>(?:[1-9]\d{0,2}(?:,\d{3})+|\d+))\s*(?P<unit>匹|尾|枚)"
    ),
    re.compile(
        r"(?P<actor>私|自分|僕)(?:は|も)\s*(?:(?:合計|トータル|最終的に|最終|結局|込み|混み|で|は|、|,)\s*)*(?P<count>(?:[1-9]\d{0,2}(?:,\d{3})+|\d+))\s*(?P<unit>匹|尾|枚)"
    ),
]
ENDING_COUNT = re.compile(
    r"(?P<count>(?:[1-9]\d{0,2}(?:,\d{3})+|\d+))\s*(?P<unit>匹|尾|枚)[」』]?\s*(?:で|にて|に)(?:納竿|終了|終わり|終える|フィニッシュ|ギブアップ)"
)
OUTCOME = re.compile(
    r"(?:釣果は|合計|トータル|最終的には|釣れました|キャッチ)(?:約|は|で|、|\s)*(?P<count>(?:[1-9]\d{0,2}(?:,\d{3})+|\d+))\s*(?P<unit>匹|尾|枚)"
)
ENDING = re.compile(r"納竿|終了|終える|終わってみれば|ギブアップ")
ENDING_CLOCK = re.compile(
    r"(?P<hour>\d{1,2})時(?:(?P<minute>\d{1,2})分|(?P<half>半))?(?:に|で|には)?(?:納竿|終了)"
)
INTERRUPTION = re.compile(r"休憩|昼食|食事|見学|待機|再開|移動|中断|強制終了")
ZERO = re.compile(
    r"ボウズ|ボーズ|ゼロ|ノーフィッシュ|釣れず|釣れませんでした|(?<!\d)0\s*(?:匹|尾|枚)"
)
PARTIAL = re.compile(r"朝|午前|昼まで|\d+時間|\d+時まで|最初|開始|途中|までは|前半|時点")
NONCURRENT = re.compile(
    r"前回|昨日|昨年|前日|先日|去年|次回|予定|つもり|覚悟|回避|脱出|なら|かも|目標|心配|予想"
)
DECOY = re.compile(r"(?:オトリ|囮|おとり)?(?:込み|混み|込)\s*(\d+)\s*(匹|尾|枚)")
PARTY = re.compile(r"(\d+)人で(?:合計|約|\s)*?(\d+)\s*(匹|尾|枚)")
CURRENT_SOLO = re.compile(
    r"(?:今回|本日|今日)(?:は|も|の釣行は)?(?:ソロ|単独|一人|ひとり)|単独釣行"
)


def sentences(paragraph):
    return list(re.finditer(r"[^。.!?\n]+[。.!?]?", paragraph))


def detect(paragraphs, source, profile=None):
    """Return narrow locators and flags; actor ambiguity is retained, never resolved from a table."""
    evidence = []
    seen = set()
    flags = set()
    for index, raw in enumerate(paragraphs):
        paragraph = normalized(raw)
        for sentence_match in sentences(paragraph):
            sentence = sentence_match[0]
            noncurrent = bool(NONCURRENT.search(sentence))
            partial = bool(PARTIAL.search(sentence))
            for rule, patterns in (
                ("explicit_first_person_quantity", PERSONAL),
                ("quantity_at_ending", [ENDING_COUNT]),
                ("unresolved_actor_outcome_quantity", [OUTCOME]),
            ):
                for pattern in patterns:
                    for match in pattern.finditer(sentence):
                        key = (index, sentence_match.start() + match.start(), rule)
                        if key in seen:
                            continue
                        seen.add(key)
                        evidence.append(
                            {
                                "rule": rule,
                                "paragraph_index": index,
                                "character_offset": key[1],
                                "count": int(match["count"].replace(",", "")),
                                "numeric_locator": match["count"] + match["unit"],
                                "actor_locator": match.groupdict().get("actor"),
                                "noncurrent_or_hypothetical_context": noncurrent,
                                "partial_stage_context": partial,
                                "inclusive_decoy_score_context": bool(DECOY.search(match[0])),
                            }
                        )
                        flags.add(rule)
            for match in ENDING_CLOCK.finditer(sentence):
                hour = int(match["hour"])
                minute = int(match["minute"]) if match["minute"] else 30 if match["half"] else 0
                if hour < 24 and minute < 60:
                    evidence.append(
                        {
                            "rule": "ending_clock_text_not_window_alignment",
                            "paragraph_index": index,
                            "character_offset": sentence_match.start() + match.start(),
                            "locator": match[0],
                            "hour_literal": hour,
                            "minute_literal": minute,
                            "noncurrent_or_hypothetical_context": noncurrent,
                            "partial_stage_context": partial,
                        }
                    )
                    flags.add("ending_clock_text_requires_alignment_review")
            if INTERRUPTION.search(sentence):
                flags.add("break_restart_or_move_cue")
            if ENDING.search(sentence):
                flags.add("ending_cue_present_not_proof_of_whole_trip")
            if CURRENT_SOLO.search(sentence) and not noncurrent:
                flags.add("current_solo_narrative_candidate")
            if DECOY.search(sentence):
                flags.add("inclusive_decoy_measurement_cue")
            if PARTY.search(sentence):
                flags.add("explicit_party_quantity_cue")
            for match in ZERO.finditer(sentence):
                evidence.append(
                    {
                        "rule": "zero_phrase",
                        "paragraph_index": index,
                        "character_offset": sentence_match.start() + match.start(),
                        "locator": match[0],
                        "noncurrent_or_hypothetical_context": noncurrent,
                        "partial_stage_context": partial,
                    }
                )
                flags.add("zero_phrase_requires_scope_review")
    if source.get("companions_status") == "explicit_none":
        flags.add("explicit_none_companion_field_not_whole_trip_proof")
    if source.get("reported_window_seconds"):
        flags.add("reported_elapsed_window_present_not_active_effort")
    personal = [
        e
        for e in evidence
        if e["rule"] == "explicit_first_person_quantity"
        and not e["noncurrent_or_hypothetical_context"]
        and not e["partial_stage_context"]
        and not e.get("inclusive_decoy_score_context", False)
    ]
    endings = [
        e
        for e in evidence
        if e["rule"] == "quantity_at_ending" and not e["noncurrent_or_hypothetical_context"]
    ]
    zeros = [
        e
        for e in evidence
        if e["rule"] == "zero_phrase" and not e["noncurrent_or_hypothetical_context"]
    ]
    score = 8 * bool(personal) + 5 * bool(endings) + 4 * bool(zeros)
    score += 3 * bool(source.get("reported_window_seconds"))
    score += 2 * ("ending_cue_present_not_proof_of_whole_trip" in flags)
    score += 2 * (
        "explicit_none_companion_field_not_whole_trip_proof" in flags
        or "current_solo_narrative_candidate" in flags
    )
    score -= 2 * (
        "inclusive_decoy_measurement_cue" in flags or "explicit_party_quantity_cue" in flags
    )
    return {
        "report_id": source["report_id"],
        "local_date": source["local_date"],
        "source_target_label": source["source_fields"].get("釣種") if profile else None,
        "source_target_label_present": bool(source["source_fields"].get("釣種")),
        "source_target_label_sha256": hashlib.sha256(
            normalized(source["source_fields"].get("釣種")).encode()
        ).hexdigest(),
        "profile_id": profile["id"] if profile else None,
        "group_candidate": profile["group_candidate"] if profile else None,
        "reported_window_seconds": source.get("reported_window_seconds"),
        "evidence": evidence,
        "candidate_flags": sorted(flags),
        "review_priority_score": score,
        "explicit_personal_quantity_candidate": bool(personal),
        "personal_quantity_with_clock_and_ending_candidate": bool(personal)
        and bool(source.get("reported_window_seconds"))
        and "ending_cue_present_not_proof_of_whole_trip" in flags,
        "count_taxon_link_verified": False,
        "trip_completeness_verified": False,
        "verified_scope": False,
        "quota_added": 0,
    }


def evaluate(candidates, gold):
    """Precision means agreement with reviewed full-result labels, not corpus validity."""
    by_id = {r["report_id"]: r for r in candidates}
    strata = {}
    errors = []
    for reviewed in gold:
        candidate = by_id.get(reviewed["report_id"])
        if candidate is None:
            raise ValueError("Gold report absent from pinned corpus")
        actor = reviewed.get("actor_resolution_basis", "not_coded_in_gold_actor_field")
        predictions = [
            e["count"]
            for e in candidate["evidence"]
            if e["rule"] == "explicit_first_person_quantity"
            and not e["noncurrent_or_hypothetical_context"]
            and not e["partial_stage_context"]
            and not e.get("inclusive_decoy_score_context", False)
        ]
        truth = (
            reviewed.get("catch_scope") in {"individual", "individual_conflict"}
            and reviewed.get("individual_reported_count") is not None
        )
        aligned = reviewed.get("window_alignment") not in {
            "participant_start_mismatch",
            "multiple_current_outings",
            "multiple_sites_unsplit",
        } and not reviewed.get("additional_window_blocker")
        closed_truth = (
            truth
            and reviewed.get("catch_scope") == "individual"
            and reviewed.get("temporal_scope") == "explicit_ending"
            and bool(reviewed.get("reported_window_seconds"))
            and aligned
        )
        ending_predictions = [
            e["count"]
            for e in candidate["evidence"]
            if e["rule"] == "quantity_at_ending"
            and not e["noncurrent_or_hypothetical_context"]
            and not e["partial_stage_context"]
        ]
        for name, predicted, positive, predicted_counts in [
            ("explicit_personal_quantity", bool(predictions), truth, predictions),
            (
                "personal_quantity_clock_ending",
                candidate["personal_quantity_with_clock_and_ending_candidate"],
                closed_truth,
                predictions,
            ),
            (
                "actor_unresolved_quantity_at_ending",
                bool(ending_predictions),
                closed_truth,
                ending_predictions,
            ),
        ]:
            key = name + ":" + actor
            counts = strata.setdefault(
                key,
                {
                    "gold_reports": 0,
                    "gold_positive": 0,
                    "predicted_positive": 0,
                    "true_positive": 0,
                    "false_positive": 0,
                    "false_negative": 0,
                },
            )
            counts["gold_reports"] += 1
            counts["gold_positive"] += positive
            counts["predicted_positive"] += predicted
            correct = positive and reviewed.get("individual_reported_count") in predicted_counts
            counts["true_positive"] += predicted and correct
            counts["false_positive"] += predicted and not correct
            counts["false_negative"] += positive and not (predicted and correct)
            if predicted and not correct:
                errors.append(
                    {
                        "report_id": reviewed["report_id"],
                        "rule": name,
                        "gold_actor_basis": actor,
                        "gold_scope": reviewed.get("catch_scope"),
                        "gold_count": reviewed.get("individual_reported_count"),
                        "candidate_counts": predicted_counts,
                        "gold_temporal_scope": reviewed.get("temporal_scope"),
                    }
                )
    for counts in strata.values():
        counts["precision"] = (
            counts["true_positive"] / counts["predicted_positive"]
            if counts["predicted_positive"]
            else None
        )
        counts["recall"] = (
            counts["true_positive"] / counts["gold_positive"] if counts["gold_positive"] else None
        )
    aggregate = {}
    for key, counts in strata.items():
        rule = key.split(":", 1)[0]
        total = aggregate.setdefault(
            rule,
            {
                name: 0
                for name in (
                    "gold_reports",
                    "gold_positive",
                    "predicted_positive",
                    "true_positive",
                    "false_positive",
                    "false_negative",
                )
            },
        )
        for name in total:
            total[name] += counts[name]
    for total in aggregate.values():
        total["precision"] = (
            total["true_positive"] / total["predicted_positive"]
            if total["predicted_positive"]
            else None
        )
        total["recall"] = (
            total["true_positive"] / total["gold_positive"] if total["gold_positive"] else None
        )
    partial_gold = [
        r for r in gold if r.get("zero_stage_evidence") or r.get("partial_zero_count") == 0
    ]
    return {
        "explicit_partial_zero_gold_reports": len(partial_gold),
        "explicit_partial_zero_gold_with_any_zero_cue": sum(
            "zero_phrase_requires_scope_review" in by_id[r["report_id"]]["candidate_flags"]
            for r in partial_gold
        ),
        "zero_precision_estimate": None,
        "zero_precision_limitation": "No exhaustive gold annotation of every negative/partial/hypothetical phrase; absence of a gold zero label is not a confirmed negative.",
        "aggregate": aggregate,
        "gold_reports": len(gold),
        "actor_strata": strata,
        "error_cases": errors,
        "limitation": "Purposive gold cases informed rule design; no held-out precision estimate. Flags do not establish taxa, current actor, whole-trip completeness, active hours or independent outings.",
    }


def scan(root, catalogue, target_review, gold):
    profiles = review_index(target_review)
    records = {}
    gold_paths = {r["report_id"]: r["source_asset_path"] for r in gold}
    gold_records = {}
    gold_hashes = {r["report_id"]: r["source_asset_sha256"] for r in gold}
    for asset in sorted(catalogue["assets"], key=lambda a: a["path"]):
        raw = (root / asset["path"]).read_bytes()
        verify(raw, asset)
        document = raw.decode()
        for source in japan_reports.reports(document):
            key = source["report_id"]
            found = blocks(document, key)
            if len(found) != 1:
                raise ValueError("Candidate report boundary ambiguous")
            block_sha = hashlib.sha256(found[0].encode()).hexdigest()
            if key in records:
                records[key]["pinned_source_instances"] += 1
                if block_sha != records[key]["source_block_sha256"]:
                    records[key]["multiple_source_block_variants"] = True
                if gold_paths.get(key) != asset["path"]:
                    continue
            paragraphs = [
                japan_reports.plain(p)
                for p in re.findall(
                    r'<p\b[^>]*class="[^"]*\btext\b[^"]*"[^>]*>(.*?)</p>', found[0], re.S
                )
            ]
            profile = profiles.get(normalized(source["source_fields"].get("釣種")))
            record = detect(paragraphs, source, profile)
            record.update(
                source_asset_path=asset["path"],
                source_asset_sha256=asset["sha256"],
                pinned_source_instances=1,
                source_block_sha256=block_sha,
                multiple_source_block_variants=False,
            )
            if gold_paths.get(key) == asset["path"]:
                if gold_hashes[key] != asset["sha256"]:
                    raise ValueError("Gold source asset hash changed")
                gold_records[key] = record
            if key not in records:
                records[key] = record
    candidates = sorted(records.values(), key=lambda r: r["report_id"])
    gold_ids = {r["report_id"] for r in gold}
    priority_groups = {"planktivores", "herbivores", "mixed_feeders"}
    shortlist = sorted(
        (
            r
            for r in candidates
            if r["report_id"] not in gold_ids
            and r["group_candidate"] in priority_groups
            and (
                "explicit_first_person_quantity" in r["candidate_flags"]
                or "quantity_at_ending" in r["candidate_flags"]
                or "zero_phrase_requires_scope_review" in r["candidate_flags"]
            )
        ),
        key=lambda r: (-r["review_priority_score"], r["report_id"]),
    )
    audit = {
        "format": "fishtactix.japan-scope-candidate-audit/v1",
        "unique_pinned_reports": len(candidates),
        "assets_verified": len(catalogue["assets"]),
        "reports_with_multiple_source_instances": sum(
            r["pinned_source_instances"] > 1 for r in candidates
        ),
        "reports_with_multiple_source_block_variants": sum(
            r["multiple_source_block_variants"] for r in candidates
        ),
        "gold_review": evaluate(list(gold_records.values()), gold),
        "gold_evaluation_source_basis": "Each manually reviewed report's pinned asset path, not an arbitrary duplicate source instance.",
        "gold_flags_different_from_canonical_instance": sum(
            gold_records[key]["evidence"] != records[key]["evidence"] for key in gold_records
        ),
        "new_priority_candidates": len(shortlist),
        "new_candidates_by_group": dict(Counter(r["group_candidate"] for r in shortlist)),
        "new_strong_personal_quantity_candidates": sum(
            r["explicit_personal_quantity_candidate"] for r in shortlist
        ),
        "new_strong_personal_quantity_by_group": dict(
            Counter(
                r["group_candidate"] for r in shortlist if r["explicit_personal_quantity_candidate"]
            )
        ),
        "candidate_flags_by_report": dict(
            Counter(flag for r in candidates for flag in r["candidate_flags"])
        ),
        "top_new_report_ids_by_group": {
            group: [r["report_id"] for r in shortlist if r["group_candidate"] == group][:20]
            for group in sorted(priority_groups)
        },
        "verified_scope_added": 0,
        "quota_added": 0,
        "downloads": 0,
    }
    return candidates, shortlist, audit


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=Path("research-data/japan-reports-20261130"))
    parser.add_argument(
        "--out", type=Path, default=Path("research-data/japan-scope-candidates-20261130")
    )
    args = parser.parse_args(argv)
    gold = []
    for path in GOLD:
        payload = json.loads(path.read_text())
        gold += payload["reports"] + payload.get("supplemental_unmapped_target_reports", [])
    if len({r["report_id"] for r in gold}) != len(gold):
        raise ValueError("Gold review contains duplicate report IDs")
    candidates, shortlist, audit = scan(
        args.data,
        json.loads(japan_reports.CATALOGUE.read_text()),
        json.loads(TARGETS.read_text()),
        gold,
    )
    audit["source_catalogue_sha256"] = hashlib.sha256(
        japan_reports.CATALOGUE.read_bytes()
    ).hexdigest()
    audit["target_review_sha256"] = hashlib.sha256(TARGETS.read_bytes()).hexdigest()
    audit["gold_files_sha256"] = {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in GOLD}
    write_json(args.out / "candidate-flags.json", candidates)
    write_json(args.out / "new-priority-candidates.json", shortlist)
    write_json(args.out / "audit.json", audit)
    print(json.dumps({k: v for k, v in audit.items() if k != "gold_review"}, ensure_ascii=False))


if __name__ == "__main__":
    main()
