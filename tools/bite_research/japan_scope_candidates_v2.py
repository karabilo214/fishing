"""Development-only semantic guards; retain partial facts and leave frozen v1 unchanged."""

from __future__ import annotations

import argparse
import copy
import hashlib
import json
import re
from collections import Counter
from pathlib import Path

from . import japan_reports
from .japan_preparation import review_index
from .japan_scope import TARGETS, blocks, normalized
from .japan_scope_candidates import detect as detect_v1
from .japan_scope_candidates import evaluate
from .session_corpus import verify, write_json

GOLD = [
    Path(__file__).with_name(name)
    for name in (
        "japan_scope_review.json",
        "japan_scope_batch2.json",
        "japan_scope_batch3.json",
        "japan_scope_batch4.json",
        "japan_scope_batch5.json",
    )
]
DAY_MARKER = re.compile(r"初日|最終日|[一二三四五六七八九1-9]日(?:目|め)")
DAY_RANGE = re.compile(r"\d{1,2}日\s*[~〜～－-]\s*\d{1,2}日|[2-9二三四五六七八九]日間")
MULTIPLE_LOCATIONS = re.compile(
    r"[2二](?:か|ヶ|ケ|カ|箇)所|複数(?:の)?(?:場所|ポイント|河川)|支流.{0,25}本流|本流.{0,25}支流"
)
LOCAL_PLACE = re.compile(
    r"(?:橋|川|湖|池|沼|エリア|ポイント|場所)(?:では|で|にて)|(?:ここ|こちら)(?:では|で)|移動先|移動(?:後|して)"
)
OVERALL = re.compile(
    r"総計|合計|トータル|全体|全行程|一日の釣果|本日の釣果|今日の釣果|最終(?:的|釣果|結果)?|終了時の釣果"
)
RATE = re.compile(r"時速|毎時|分速|(?:1|一)時間(?:あたり|当たり|で)|匹/時|尾/時|枚/時")
STAGE = re.compile(
    r"ほどなく|早々に?|開始(?:後|早々|直後)|スタート(?:後|直後)|最初の|一投目|1投目|時点で|途中で"
)
APPROXIMATE = re.compile(r"^(?:程|ほど|くらい|ぐらい|程度|前後|強|弱|超|以上|以下|未満|位)")


def detect(paragraphs, source, profile=None):
    """Classify ambiguous numeric evidence without deleting it or inferring table ownership."""
    result = detect_v1(paragraphs, source, profile)
    result["candidate_flags_v1"] = list(result["candidate_flags"])
    result["explicit_personal_quantity_candidate_v1"] = result[
        "explicit_personal_quantity_candidate"
    ]
    result["personal_quantity_with_clock_and_ending_candidate_v1"] = result[
        "personal_quantity_with_clock_and_ending_candidate"
    ]
    result["review_priority_score_v1"] = result["review_priority_score"]
    text = [normalized(p) for p in paragraphs]
    combined = "\n".join(text)
    multiday = bool(DAY_RANGE.search(combined)) or len(set(DAY_MARKER.findall(combined))) > 1
    multiple_places = bool(MULTIPLE_LOCATIONS.search(combined))
    reasons = set()
    for evidence in result["evidence"]:
        guards = []
        if "numeric_locator" in evidence:
            paragraph = text[evidence["paragraph_index"]]
            offset = evidence["character_offset"]
            locator = evidence["numeric_locator"]
            match = re.search(
                re.escape(locator[:-1]) + r"\s*" + re.escape(locator[-1]), paragraph[offset:]
            )
            if match is None:
                raise ValueError("Numeric evidence cannot be relocated in its source paragraph")
            number_start = offset + match.start()
            number_end = offset + match.end()
            prefix, tail = (
                paragraph[max(0, number_start - 120) : number_start],
                paragraph[number_end : number_end + 35],
            )
            summary = bool(OVERALL.search(prefix[-50:]))
            if tail.startswith("差"):
                guards.append("difference_not_catch_total")
            if APPROXIMATE.search(tail) or re.search(r"(?:約|およそ|大体|だいたい)\s*$", prefix):
                guards.append("approximate_or_bounded_quantity")
            direct_rate = bool(
                re.search(r"(?:時速|毎時|分速)[^。.!?]{0,20}$", prefix)
                or re.match(r"(?:/時|ペース)", tail)
            )
            inherited_rate = (
                bool(RATE.search(prefix[-60:]))
                and not summary
                and not re.match(r"(?:で|にて)(?:納竿|終了|フィニッシュ)", tail)
            )
            if direct_rate or inherited_rate:
                guards.append("rate_context_not_trip_total")
            current_clause = re.split(r"[。.!?]", prefix)[-1]
            if STAGE.search(current_clause) and not summary:
                guards.append("intermediate_stage_not_trip_total")
            if multiday:
                guards.append("multiday_or_day_stage_not_single_session")
            local = bool(LOCAL_PLACE.search(prefix[-95:]))
            if local and not summary and (multiple_places or "移動" in prefix[-95:]):
                guards.append("location_or_move_stage_not_trip_total")
        evidence["v2_scope_guards"] = guards
        evidence["v2_exact_whole_session_candidate_eligible"] = (
            "numeric_locator" in evidence and not guards
        )
        reasons.update(guards)
    result["v2_scope_guard_reasons"] = sorted(reasons)
    result["candidate_flags"] = sorted(
        set(result["candidate_flags"]) | {"v2_" + reason for reason in reasons}
    )
    personal = [
        e
        for e in result["evidence"]
        if e["rule"] == "explicit_first_person_quantity"
        and not e["noncurrent_or_hypothetical_context"]
        and not e["partial_stage_context"]
        and not e.get("inclusive_decoy_score_context")
        and not e["v2_scope_guards"]
    ]
    endings = [
        e
        for e in result["evidence"]
        if e["rule"] == "quantity_at_ending"
        and not e["noncurrent_or_hypothetical_context"]
        and not e["partial_stage_context"]
        and not e["v2_scope_guards"]
    ]
    result["explicit_personal_quantity_candidate"] = bool(personal)
    result["personal_quantity_with_clock_and_ending_candidate"] = (
        bool(personal)
        and bool(source.get("reported_window_seconds"))
        and "ending_cue_present_not_proof_of_whole_trip" in result["candidate_flags"]
    )
    result["eligible_actor_unknown_ending_quantity_candidate"] = bool(endings)
    result["review_priority_score"] -= 8 * (
        result["explicit_personal_quantity_candidate_v1"] and not personal
    )
    if "quantity_at_ending" in result["candidate_flags_v1"] and not endings:
        result["review_priority_score"] -= 5
    mixed = result["group_candidate"] == "mixed_feeders"
    mixed_context = mixed and (
        source.get("reported_window_seconds")
        or any(e.get("count") is not None for e in result["evidence"])
        or "ending_cue_present_not_proof_of_whole_trip" in result["candidate_flags"]
    )
    result["mixed_explicit_target_context_review_candidate"] = bool(mixed_context)
    result["review_priority_score"] += 2 * bool(mixed_context)
    result["review_candidate_tier"] = (
        "explicit_personal_quantity"
        if personal
        else "actor_unknown_ending_quantity"
        if endings
        else "guarded_numeric_fact_review"
        if reasons
        else "mixed_explicit_target_context_only"
        if mixed_context
        else "other_partial_or_negative_evidence"
    )
    return result


def evaluation_view(record, version):
    result = copy.deepcopy(record)
    if version == "v1":
        result["personal_quantity_with_clock_and_ending_candidate"] = record[
            "personal_quantity_with_clock_and_ending_candidate_v1"
        ]
    elif version == "v2":
        result["evidence"] = [e for e in record["evidence"] if not e.get("v2_scope_guards")]
    else:
        raise ValueError("Unknown candidate rules version")
    return result


def scan(root, catalogue, target_review, gold):
    profiles = review_index(target_review)
    gold_by_id = {r["report_id"]: r for r in gold}
    if len(gold_by_id) != len(gold):
        raise ValueError("Duplicate development gold IDs")
    records, gold_records = {}, {}
    for asset in sorted(catalogue["assets"], key=lambda a: a["path"]):
        raw = (root / asset["path"]).read_bytes()
        verify(raw, asset)
        document = raw.decode()
        for source in japan_reports.reports(document):
            key = source["report_id"]
            found = blocks(document, key)
            if len(found) != 1:
                raise ValueError("Ambiguous candidate source identity")
            block_sha = hashlib.sha256(found[0].encode()).hexdigest()
            reviewed = gold_by_id.get(key)
            is_gold_instance = (
                reviewed is not None and reviewed["source_asset_path"] == asset["path"]
            )
            if key in records:
                records[key]["pinned_source_instances"] += 1
                records[key]["multiple_source_block_variants"] |= (
                    block_sha != records[key]["source_block_sha256"]
                )
                if not is_gold_instance:
                    continue
            paragraphs = [
                japan_reports.plain(p)
                for p in re.findall(
                    r'<p\b[^>]*class="[^"]*\btext\b[^"]*"[^>]*>(.*?)</p>', found[0], re.S
                )
            ]
            record = detect(
                paragraphs, source, profiles.get(normalized(source["source_fields"].get("釣種")))
            )
            record.update(
                source_asset_path=asset["path"],
                source_asset_sha256=asset["sha256"],
                source_block_sha256=block_sha,
                pinned_source_instances=1,
                multiple_source_block_variants=False,
            )
            if is_gold_instance:
                if reviewed["source_asset_sha256"] != asset["sha256"]:
                    raise ValueError("Development gold source hash changed")
                gold_records[key] = record
            if key not in records:
                records[key] = record
    candidates = sorted(records.values(), key=lambda r: r["report_id"])
    priority_groups = {"herbivores", "planktivores", "mixed_feeders"}
    shortlist = sorted(
        (
            r
            for r in candidates
            if r["report_id"] not in gold_by_id
            and r["group_candidate"] in priority_groups
            and (
                any(e.get("count") is not None for e in r["evidence"])
                or "zero_phrase_requires_scope_review" in r["candidate_flags"]
                or r["mixed_explicit_target_context_review_candidate"]
            )
        ),
        key=lambda r: (-r["review_priority_score"], r["report_id"]),
    )
    development = {
        version: evaluate([evaluation_view(r, version) for r in gold_records.values()], gold)
        for version in ("v1", "v2")
    }
    frozen_batch5 = [r for r in gold if r.get("selection_stratum") == "narrow_first_person"]
    matched = sum(
        r.get("catch_scope") == "individual"
        and r.get("individual_reported_count") is not None
        and r["individual_reported_count"]
        in [
            e.get("count")
            for e in gold_records[r["report_id"]]["evidence"]
            if e["rule"] == "explicit_first_person_quantity"
        ]
        for r in frozen_batch5
    )
    baseline_queue = [
        r
        for r in candidates
        if r["report_id"] not in gold_by_id
        and r["group_candidate"] in priority_groups
        and any(
            flag in r["candidate_flags_v1"]
            for flag in (
                "explicit_first_person_quantity",
                "quantity_at_ending",
                "zero_phrase_requires_scope_review",
            )
        )
    ]
    suppressed = []
    for key, record in gold_records.items():
        if (
            record["explicit_personal_quantity_candidate_v1"]
            and not record["explicit_personal_quantity_candidate"]
        ):
            reviewed = gold_by_id[key]
            suppressed.append(
                {
                    "report_id": key,
                    "guard_reasons": record["v2_scope_guard_reasons"],
                    "gold_count": reviewed.get("individual_reported_count"),
                    "gold_actor_basis": reviewed.get("actor_resolution_basis"),
                    "raw_numeric_facts_retained": True,
                }
            )
    audit = {
        "v1_comparable_new_queue_count": len(baseline_queue),
        "v1_comparable_new_queue_by_group": dict(
            Counter(r["group_candidate"] for r in baseline_queue)
        ),
        "development_suppressed_personal_quantity_candidates": suppressed,
        "format": "fishtactix.japan-scope-candidates-v2-audit/v1",
        "unique_pinned_reports": len(candidates),
        "assets_verified": len(catalogue["assets"]),
        "development_gold_reports": len(gold),
        "development_comparison_not_held_out_accuracy": development,
        "historical_frozen_batch5_count_only_control": {
            "reviewed": len(frozen_batch5),
            "agreements": matched,
            "meaning": "Historical frozen-v1 control; these labels now inform v2 development. Not an independent v2 accuracy estimate.",
        },
        "all_partial_numeric_evidence_retained": True,
        "scope_guards_by_report": dict(
            Counter(reason for r in candidates for reason in r["v2_scope_guard_reasons"])
        ),
        "new_priority_candidates": len(shortlist),
        "new_candidates_by_group": dict(Counter(r["group_candidate"] for r in shortlist)),
        "new_candidates_by_tier": dict(Counter(r["review_candidate_tier"] for r in shortlist)),
        "new_mixed_tiers": dict(
            Counter(
                r["review_candidate_tier"]
                for r in shortlist
                if r["group_candidate"] == "mixed_feeders"
            )
        ),
        "excluded_reviewed_ids": len(gold_by_id),
        "overlap_new_queue_with_gold": 0,
        "verified_scope_added": 0,
        "quota_added": 0,
        "downloads": 0,
        "model_calls": 0,
    }
    return candidates, shortlist, audit


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=Path("research-data/japan-reports-20261130"))
    parser.add_argument(
        "--out", type=Path, default=Path("research-data/japan-scope-candidates-v2-20261130")
    )
    args = parser.parse_args(argv)
    gold = []
    for path in GOLD:
        payload = json.loads(path.read_text())
        gold += payload["reports"] + payload.get("supplemental_unmapped_target_reports", [])
    candidates, shortlist, audit = scan(
        args.data,
        json.loads(japan_reports.CATALOGUE.read_text()),
        json.loads(TARGETS.read_text()),
        gold,
    )
    audit["frozen_v1_module_sha256"] = hashlib.sha256(
        Path(__file__).with_name("japan_scope_candidates.py").read_bytes()
    ).hexdigest()
    audit["v2_module_sha256"] = hashlib.sha256(Path(__file__).read_bytes()).hexdigest()
    audit["source_catalogue_sha256"] = hashlib.sha256(
        japan_reports.CATALOGUE.read_bytes()
    ).hexdigest()
    audit["gold_files_sha256"] = {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in GOLD}
    audit["regression_history"] = (
        "Five synthetic semantic regressions first failed against unguarded v1 delegation (5/5 failures, exit1); guards then implemented without report-ID exceptions. A subsequent synthetic early-first-fish plus losing-margin regression also failed before the generic stage-context fix. A positive cross-sentence first-fish-context regression then failed before limiting that stage guard to its current clause."
    )
    audit["top_new_report_ids_by_group"] = {
        group: [r["report_id"] for r in shortlist if r["group_candidate"] == group][:30]
        for group in ("herbivores", "planktivores", "mixed_feeders")
    }
    write_json(args.out / "candidate-flags.json", candidates)
    write_json(args.out / "new-priority-candidates.json", shortlist)
    write_json(args.out / "audit.json", audit)
    print(
        json.dumps(
            {k: v for k, v in audit.items() if k != "development_comparison_not_held_out_accuracy"},
            ensure_ascii=False,
        )
    )


if __name__ == "__main__":
    main()
