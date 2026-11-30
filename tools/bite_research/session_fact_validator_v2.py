"""Development-only local semantic validation; extraction prompt and schema stay unchanged.

The output is a new internal artifact, not a replacement CLI schema. Approximate points,
open bounds, rates and scores carry typed measurements rather than invented catch bounds.
All facts remain unapproved and no actor identity is recovered from global source pronouns.
"""

from __future__ import annotations

import argparse
import copy
import hashlib
import json
import re
from collections import Counter
from pathlib import Path

from . import session_fact_extractor as v1
from .session_corpus import write_json

VERSION = "session-facts-local-semantic-development/2"
NUM = r"(?:[1-9]\d{0,2}(?:,\d{3})+|\d+|一)"
RANGE = re.compile(rf"(?<![\d.,−-])(?P<lo>{NUM})\s*[-~〜～－]\s*(?P<hi>{NUM})\s*(?P<unit>匹|尾|枚)")
COUNT = re.compile(rf"(?<![\d.,−-])(?P<n>{NUM})\s*(?P<unit>匹|尾|枚|キャッチ|連発|バラシ)")
SELF = re.compile(r"私|自分|僕|俺|自身|ソロ|単独")
OTHER = re.compile(r"\[ENTITY_[A-Z_]+\]|同行者|友人|子供|娘|息子|相方|先輩")
BOUNDARY = re.compile(r"[。.!?;、/]|(?<!\d),|,(?!\d)")
ACTOR_BOUNDARY = re.compile(r"[。.!?;/]")
RATE = re.compile(r"時速|毎時|分速|(?:1|一)時間(?:あたり|当たり)")
APPROX = re.compile(r"^(程|ほど|くらい|ぐらい|程度|前後|強|弱|位)")
MULTISITE = re.compile(r"[2二](?:か|ヶ|ケ|カ|箇)所|複数(?:の)?(?:場所|ポイント|河川)")
PLACE = re.compile(
    r"(?:橋|川|湖|池|沼|エリア|ポイント|場所)(?:では|で|にて)|(?:ここ|こちら)(?:では|で)|移動先"
)
STAGE_LOCAL = re.compile(r"午前|午後|昼まで|お昼の時点|時点で|開始(?:早々|直後)|最初の|途中で")
SUMMARY = re.compile(r"合計|トータル|総計|全行程|最終(?:的|釣果|結果)?")
DAY = re.compile(r"初日|最終日|[一二三四五六七八九1-9]日(?:目|め)")
DAY_RANGE = re.compile(r"\d{1,2}日\s*[~〜～－-]\s*\d{1,2}日|[2-9二三四五六七八九]日間")


def numeral(value):
    return 1 if value == "一" else int(value.replace(",", ""))


def quantity_tokens(text):
    """Lexical fish counters and capture/hit/loss events, without unit conversion."""
    result = []
    occupied = []
    for match in RANGE.finditer(text):
        result.append(
            {
                "start": match.start(),
                "end": match.end(),
                "values": [numeral(match["lo"]), numeral(match["hi"])],
                "range": True,
                "unit": match["unit"],
            }
        )
        occupied.append(match.span())
    for match in COUNT.finditer(text):
        if any(start <= match.start() < end for start, end in occupied):
            continue
        result.append(
            {
                "start": match.start(),
                "end": match.end(),
                "values": [numeral(match["n"])],
                "range": False,
                "unit": match["unit"],
            }
        )
    return sorted(result, key=lambda token: token["start"])


def actor_binding(quote, selected):
    """A self marker must bind this quantity, not an earlier quantity or another actor."""
    bindings = []
    tokens = quantity_tokens(quote)
    for target in selected:
        floor = 0
        for match in ACTOR_BOUNDARY.finditer(quote[: target["start"]]):
            floor = match.end()
        for previous in tokens:
            if previous["end"] <= target["start"]:
                floor = max(floor, previous["end"])
        prefix = quote[floor : target["start"]]
        selves = list(SELF.finditer(prefix))
        others = list(OTHER.finditer(prefix))
        ambiguous_group = re.search(
            r"(?:私|僕|俺)(?:達|たち|ら)|(?:私|僕|俺|自分)と|(?:2|二)人で", prefix
        )
        if not selves or ambiguous_group or (others and others[-1].start() > selves[-1].start()):
            bindings.append("unknown")
        else:
            bindings.append("explicit_self_in_quantity_clause")
    return (
        "explicit_self_in_quantity_clause"
        if bindings and all(value == "explicit_self_in_quantity_clause" for value in bindings)
        else "unknown"
    )


def token_semantics(text, token, source):
    prefix, tail = (
        text[max(0, token["start"] - 100) : token["start"]],
        text[token["end"] : token["end"] + 30],
    )
    if token["unit"] in {"連発", "バラシ"}:
        return ("consecutive_hit_events" if token["unit"] == "連発" else "lost_fish_events"), None
    if re.match(r"(?:も|の)?差", tail):
        return "difference", None
    clause = BOUNDARY.split(prefix)[-1]
    if RATE.search(clause) or re.match(r"(?:/時|ペース)", tail):
        return "rate", "explicit_rate_context"
    # A following personal clause can inherit a rate comparison; it cannot inherit ownership.
    if (
        RATE.search(prefix[-60:])
        and not SUMMARY.search(clause)
        and not re.match(r"(?:で|にて)(?:終了|納竿|フィニッシュ)", tail)
    ):
        return "rate_or_subtotal", "nearby_rate_comparison"
    approximate = APPROX.match(tail)
    if approximate or re.search(r"(?:約|およそ|だいたい|大体)\s*$", prefix):
        return "approximate_point", approximate[0] if approximate else "approximate_prefix"
    for suffix, kind, operator in [
        ("以上", "lower_bound", "gte"),
        ("超", "lower_bound", "gt"),
        ("以下", "upper_bound", "lte"),
        ("未満", "upper_bound", "lt"),
    ]:
        if tail.startswith(suffix):
            return kind, operator
    suffix_inclusive = re.search(r"^[ (]*(?:オトリ|おとり|囮)(?:込み|込)", tail)
    if re.search(r"(?:込み|混み|込)(?:で|は|の)?\s*$", prefix) or suffix_inclusive:
        explicit_decoy = bool(suffix_inclusive or re.search(r"オトリ|おとり|囮", clause))
        return (
            "decoy_inclusive_score" if explicit_decoy else "inclusive_score_unresolved_basis"
        ), None
    if token["range"]:
        return "reported_range", None
    multiday = bool(DAY_RANGE.search(source)) or len(set(DAY.findall(source))) > 1
    stage_start = token["start"] - len(clause)
    for previous in quantity_tokens(text):
        if stage_start <= previous["end"] <= token["start"]:
            stage_start = max(stage_start, previous["end"])
    stage_prefix = text[stage_start : token["start"]]
    local = bool(MULTISITE.search(source) and PLACE.search(stage_prefix))
    local_stage = bool(STAGE_LOCAL.search(stage_prefix) and not SUMMARY.search(stage_prefix))
    if multiday or local or local_stage:
        return "partial_stage_count", "explicit_stage_or_multiday_or_location_context"
    return "exact_count", None


def count_values(text):
    """Lexical fish-counter values outside differences/rates/bundles; not whole catches."""
    text = v1.normalized(text)
    return {
        value
        for token in quantity_tokens(text)
        if token_semantics(text, token, text)[0]
        not in {
            "difference",
            "rate",
            "rate_or_subtotal",
            "consecutive_hit_events",
            "lost_fish_events",
        }
        for value in token["values"]
    }


def _structural_error(fact, source):
    definition = v1.schema()["properties"]["facts"]["items"]["properties"]
    if not isinstance(fact, dict) or set(fact) - set(definition):
        return "invalid_fact_shape"
    if any(fact.get(key) not in prop["enum"] for key, prop in definition.items() if "enum" in prop):
        return "invalid_category"
    quote = fact.get("evidence")
    if not isinstance(quote, str) or not 1 <= len(quote) <= 60 or quote not in source:
        return "evidence_not_exact_source_fragment"
    lower, upper = fact.get("minimum"), fact.get("maximum")
    if any(
        value is not None and (isinstance(value, bool) or not isinstance(value, int) or value < 0)
        for value in (lower, upper)
    ):
        return "invalid_count"
    if lower is not None and upper is not None and lower > upper:
        return "reversed_range"
    return None


def _quantity_contexts(source, evidence, values):
    """Bind exact evidence occurrences to source-local units/qualifiers, never global actors."""
    quote = v1.normalized(evidence)
    full = v1.normalized(source)
    selected = [token for token in quantity_tokens(quote) if set(values).issubset(token["values"])]
    # An explicit landing verb binds a capture when the same quote also lists equal losses.
    capture_units = {"匹", "尾", "枚", "キャッチ"}
    if any(token["unit"] in capture_units for token in selected):
        selected = [token for token in selected if token["unit"] in capture_units]
    if not selected:
        return quote, [], []
    contexts = []
    for occurrence in re.finditer(re.escape(quote), full):
        for token in quantity_tokens(full):
            if (
                occurrence.start() <= token["start"] < occurrence.end()
                and set(values).issubset(token["values"])
                and token["unit"] in {item["unit"] for item in selected}
            ):
                narrative_at = full.find("NARRATIVE")
                semantic_source = (
                    "" if narrative_at >= 0 and token["start"] < narrative_at else full
                )
                contexts.append((token, token_semantics(full, token, semantic_source)))
    return quote, selected, contexts


def validate(result, source):
    """Normalize grounded measurements; every output remains unapproved and non-quota."""
    if (
        not isinstance(result, dict)
        or set(result) != {"facts"}
        or not isinstance(result["facts"], list)
        or len(result["facts"]) > 12
    ):
        raise ValueError("Invalid session extraction envelope")
    facts, rejected, repairs, recovered = [], [], [], []
    for index, raw in enumerate(result["facts"]):
        problem = _structural_error(raw, source)
        if problem:
            rejected.append({"raw_fact_index": index, "reason": problem})
            continue
        legacy = v1.validate({"facts": [raw]}, source)
        if raw["kind"] not in {"catch_count", "decoy_count"}:
            if legacy["rejected"]:
                rejected += [{"raw_fact_index": index, **reason} for reason in legacy["rejected"]]
                continue
            output = copy.deepcopy(legacy["facts"][0])
            output.update(
                raw_fact_index=index,
                measurement={"kind": raw["kind"], "point": None},
                whole_catch_candidate=False,
            )
            facts.append(output)
            repairs += [{"raw_fact_index": index, **reason} for reason in legacy["repairs"]]
            continue
        lower, upper = raw.get("minimum"), raw.get("maximum")
        values = sorted({value for value in (lower, upper) if value is not None})
        quote, selected, contexts = _quantity_contexts(source, raw["evidence"], values)
        if not values:
            if raw["count_basis"] == "live_decoys" and re.search(
                r"(?:オトリ|おとり|囮).*(?:買|購入|持参|使)", quote
            ):
                kind, qualifier, selected = "unquantified_decoy_presence", None, []
            else:
                rejected.append(
                    {
                        "raw_fact_index": index,
                        "reason": "unspecified_count_without_supported_measurement",
                    }
                )
                continue
        elif not selected or not contexts:
            rejected.append(
                {"raw_fact_index": index, "reason": "numeric_value_not_grounded_in_fish_counter"}
            )
            continue
        else:
            classes = {semantics for _, semantics in contexts}
            if len(classes) != 1:
                kind, qualifier = "ambiguous_quantity_context", None
            else:
                kind, qualifier = next(iter(classes))
            if kind == "reported_range" and not any(
                [lower, upper] == token["values"] for token in selected
            ):
                kind = "range_endpoint_only"
            if kind == "exact_count" and raw["count_basis"] == "table_reported":
                kind = "table_reported_count"
            elif kind == "exact_count" and (
                raw["count_basis"] == "intermediate_count" or raw["timing_scope"] == "partial_stage"
            ):
                kind = "partial_stage_count"
        # Use v1's existing categorical/timing conservatism, but isolate numeric recovery.
        surrogate = {
            **raw,
            "kind": "catch_scope",
            "minimum": None,
            "maximum": None,
            "count_basis": "unknown",
        }
        base = v1.validate({"facts": [surrogate]}, source)
        if base["rejected"]:
            rejected += [{"raw_fact_index": index, **reason} for reason in base["rejected"]]
            continue
        output = {
            **raw,
            "scope": base["facts"][0]["scope"],
            "timing_scope": base["facts"][0]["timing_scope"],
        }
        output["count_basis"] = raw["count_basis"]
        if raw["count_basis"] == "decoy_inclusive_score" and kind not in {
            "decoy_inclusive_score",
            "inclusive_score_unresolved_basis",
        }:
            output["count_basis"] = "unknown"
            repairs.append(
                {"raw_fact_index": index, "reason": "unsupported_decoy_basis_downgraded"}
            )
        repairs += [{"raw_fact_index": index, **reason} for reason in base["repairs"]]
        binding = actor_binding(quote, selected)
        if output["scope"] == "personal" and binding != "explicit_self_in_quantity_clause":
            output["scope"] = "unknown"
            repairs.append(
                {"raw_fact_index": index, "reason": "quantity_actor_not_bound_in_own_clause"}
            )
        if output["scope"] == "unknown" and output["count_basis"] == "personal_capture":
            output["count_basis"] = "unknown"
        point = values[0] if len(values) == 1 else None
        measurement = {
            "kind": kind,
            "point": point,
            "unit": "fish_counter" if values else None,
            "qualifier": qualifier,
            "actor_binding": binding,
        }
        if kind in {"consecutive_hit_events", "lost_fish_events"}:
            measurement["unit"] = "event_count"
        if kind == "rate":
            full = v1.normalized(source)
            context = " ".join(
                full[max(0, token["start"] - 80) : token["start"]] for token, _ in contexts
            )
            measurement["time_basis"] = (
                "per_minute"
                if "分速" in context
                else "per_hour"
                if re.search(r"時速|毎時|(?:1|一)時間(?:あたり|当たり)", context)
                else "unknown"
            )
        if kind == "rate_or_subtotal":
            measurement["time_basis"] = "unresolved"
        output["minimum"], output["maximum"] = lower, upper
        if kind in {
            "approximate_point",
            "difference",
            "consecutive_hit_events",
            "lost_fish_events",
            "rate",
            "rate_or_subtotal",
            "inclusive_score_unresolved_basis",
            "decoy_inclusive_score",
            "ambiguous_quantity_context",
            "range_endpoint_only",
            "unquantified_decoy_presence",
        }:
            output["minimum"] = output["maximum"] = None
            repairs.append(
                {"raw_fact_index": index, "reason": "typed_measurement_not_exact_whole_catch"}
            )
        if kind in {
            "difference",
            "consecutive_hit_events",
            "lost_fish_events",
            "rate",
            "rate_or_subtotal",
            "inclusive_score_unresolved_basis",
            "decoy_inclusive_score",
            "range_endpoint_only",
            "ambiguous_quantity_context",
        }:
            output["count_basis"] = (
                "decoy_inclusive_score" if kind == "decoy_inclusive_score" else "unknown"
            )
        if kind == "lower_bound":
            output["minimum"], output["maximum"] = (point if qualifier == "gte" else None), None
            measurement["bound_point"] = point
            measurement["point"] = None
        if kind == "upper_bound":
            output["minimum"], output["maximum"] = None, (point if qualifier == "lte" else None)
            measurement["bound_point"] = point
            measurement["point"] = None
        if kind == "partial_stage_count":
            output["timing_scope"] = "partial_stage"
            if output["count_basis"] == "personal_capture":
                output["count_basis"] = "intermediate_count"
        if kind == "unquantified_decoy_presence":
            output["count_basis"] = "live_decoys"
        output.update(
            extraction_proposal={
                key: raw.get(key)
                for key in ("kind", "scope", "count_basis", "timing_scope", "minimum", "maximum")
            },
            raw_fact_index=index,
            measurement=measurement,
            status="grounded_unapproved_requires_semantic_review",
            whole_catch_candidate=kind == "exact_count"
            and output["scope"] == "personal"
            and output["count_basis"] == "personal_capture"
            and output["timing_scope"] == "explicit_ending",
        )
        if legacy["rejected"]:
            recovered += [
                {
                    "raw_fact_index": index,
                    "previous_reason": reason["reason"],
                    "new_measurement_kind": kind,
                }
                for reason in legacy["rejected"]
            ]
        facts.append(output)
    return {
        "facts": facts,
        "rejected": rejected,
        "repairs": repairs,
        "v1_rejections_retained_as_typed_measurements": recovered,
        "whole_catch_candidate_indices": [
            f["raw_fact_index"] for f in facts if f["whole_catch_candidate"]
        ],
        "non_whole_measurement_indices": [
            f["raw_fact_index"] for f in facts if not f["whole_catch_candidate"]
        ],
        "validator_version": VERSION,
        "verified_session_created": False,
        "quota_added": 0,
        "artifact_schema_note": "Extended local validation artifact; the extraction CLI schema and prompt are unchanged.",
    }


def validate_batch(result, sources):
    v1.prepare_batch(sources)
    if (
        not isinstance(result, dict)
        or set(result) != {"sources"}
        or not isinstance(result["sources"], list)
    ):
        raise ValueError("Invalid batch extraction envelope")
    expected = {s["source_id"]: s["text"] for s in sources}
    responses = {}
    for entry in result["sources"]:
        if (
            not isinstance(entry, dict)
            or set(entry) != {"source_id", "facts"}
            or entry["source_id"] not in expected
            or entry["source_id"] in responses
        ):
            raise ValueError("Unknown, duplicate or invalid source result")
        responses[entry["source_id"]] = entry["facts"]
    if set(responses) != set(expected):
        raise ValueError("Missing source result")
    return {
        "sources": [
            {"source_id": identifier, **validate({"facts": responses[identifier]}, source)}
            for identifier, source in expected.items()
        ],
        "validator_version": VERSION,
        "verified_session_created": False,
        "quota_added": 0,
    }


def compare_development(raw_sources, old_sources, new_sources, source_texts, expected):
    """Diagnostic coverage and transitions on known sources, never an accuracy estimate."""
    old_by_id = {r["source_id"]: r for r in old_sources}
    new_by_id = {r["source_id"]: r for r in new_sources}
    rows = []
    unknown_upgrades, preserved_uncertain = [], []
    for raw_source in raw_sources:
        identifier = raw_source["source_id"]
        gold = expected.get(identifier, {})
        human_count = gold.get("human_reviewed_personal_exact_count")
        previous, current = old_by_id[identifier], new_by_id[identifier]
        now_by_index = {f["raw_fact_index"]: f for f in current["facts"]}
        transitions = []
        for index, proposal in enumerate(raw_source["facts"]):
            legacy = v1.validate({"facts": [proposal]}, source_texts[identifier])
            old = legacy["facts"][0] if legacy["facts"] else None
            new = now_by_index.get(index)
            if not new:
                continue
            if old and old["scope"] == "unknown" and new["scope"] == "personal":
                unknown_upgrades.append({"source_id": identifier, "raw_fact_index": index})
            if (
                old
                and old["scope"] == "unknown"
                and proposal.get("scope") == "personal"
                and proposal.get("kind") == "catch_count"
                and proposal.get("count_basis") == "personal_capture"
                and human_count is not None
                and proposal.get("minimum") == human_count == proposal.get("maximum")
                and new["scope"] == "unknown"
            ):
                preserved_uncertain.append(
                    {"source_id": identifier, "raw_fact_index": index, "count": human_count}
                )
            transitions.append(
                {
                    "raw_fact_index": index,
                    "v1_scope": old["scope"] if old else None,
                    "v2_scope": new["scope"],
                    "v1_count_basis": old["count_basis"] if old else None,
                    "v2_count_basis": new["count_basis"],
                    "v1_bounds": [old.get("minimum"), old.get("maximum")] if old else None,
                    "v2_bounds": [new.get("minimum"), new.get("maximum")],
                    "v2_measurement": new["measurement"],
                }
            )

        def matches(facts, count):
            return count is not None and any(
                f["kind"] == "catch_count"
                and f["scope"] == "personal"
                and f["count_basis"] == "personal_capture"
                and f.get("minimum") == count == f.get("maximum")
                for f in facts
            )

        rows.append(
            {
                "source_id": identifier,
                "report_id": gold.get("report_id"),
                "v1_personal_exact_gold_match": matches(previous["facts"], human_count),
                "v2_personal_exact_gold_match": matches(current["facts"], human_count),
                "transitions": transitions,
            }
        )
    return rows, {
        "scope_unknown_to_personal_upgrades": unknown_upgrades,
        "manually_matching_but_actor_uncertain_totals_kept_unknown": preserved_uncertain,
        "v1_sources_with_personal_exact_gold_match": sum(
            r["v1_personal_exact_gold_match"] for r in rows
        ),
        "v2_sources_with_personal_exact_gold_match": sum(
            r["v2_personal_exact_gold_match"] for r in rows
        ),
        "meaning": "Known-slice development diagnostics. Matches are coverage, not held-out accuracy; measurement normalization is not session approval.",
    }


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--inputs",
        type=Path,
        default=Path("research-data/japan-session-facts-batch5-blinded-20261130"),
    )
    parser.add_argument(
        "--results",
        type=Path,
        default=Path("research-data/japan-session-facts-batch5-results-20261130"),
    )
    parser.add_argument(
        "--out", type=Path, default=Path("research-data/japan-session-facts-validator-v2-20261130")
    )
    parser.add_argument(
        "--gold",
        type=Path,
        default=Path(
            "research-data/japan-session-facts-batch5-evaluation-20261130/expected-categories.json"
        ),
    )
    args = parser.parse_args(argv)
    tracked_input_files = [
        *args.results.glob("*.json"),
        args.inputs / "input-manifest.json",
        args.inputs / "sources.json",
    ]
    original_hashes = {
        str(path): hashlib.sha256(path.read_bytes()).hexdigest() for path in tracked_input_files
    }
    manifest = json.loads((args.inputs / "input-manifest.json").read_text())
    if hashlib.sha256(Path(v1.__file__).read_bytes()).hexdigest() != manifest["extractor_sha256"]:
        raise ValueError("Original extractor changed since the frozen pilot")
    ledger = json.loads((args.results / "run-ledger.json").read_text())
    all_sources = {
        s["source_id"]: s for s in json.loads((args.inputs / "sources.json").read_text())
    }
    metadata = {r["source_id"]: r for r in manifest["sources"]}
    for identifier, item in all_sources.items():
        if (
            hashlib.sha256(item["text"].encode()).hexdigest()
            != metadata[identifier]["redacted_input_sha256"]
        ):
            raise ValueError("Frozen development input changed")
    expected = (
        {r["source_id"]: r for r in json.loads(args.gold.read_text())["records"]}
        if args.gold.exists()
        else {}
    )
    rows, comparison = [], []
    all_raw, all_old = [], []
    for pack in manifest["packs"]:
        raw_path = args.results / f"pack-{pack['pack']:02d}-raw.json"
        if not raw_path.exists():
            continue
        raw = json.loads(raw_path.read_text())
        sources = [all_sources[identifier] for identifier in pack["source_ids"]]
        old = v1.validate_batch(raw, sources)
        frozen_old = json.loads(
            (args.results / f"pack-{pack['pack']:02d}-checked.json").read_text()
        )
        if old["sources"] != frozen_old["sources"]:
            raise ValueError("Frozen v1 results cannot be reproduced from the same source input")
        new = validate_batch(raw, sources)
        write_json(args.out / f"pack-{pack['pack']:02d}-checked-v2.json", new)
        all_raw.extend(raw["sources"])
        all_old.extend(old["sources"])
        old_by_id = {r["source_id"]: r for r in old["sources"]}
        for row in new["sources"]:
            previous = old_by_id[row["source_id"]]
            rows.append(row)
            comparison.append(
                {
                    "source_id": row["source_id"],
                    "v1_fact_count": len(previous["facts"]),
                    "v2_fact_count": len(row["facts"]),
                    "v1_rejections": previous["rejected"],
                    "v2_rejections": row["rejected"],
                    "v2_measurement_types": dict(
                        Counter(f["measurement"]["kind"] for f in row["facts"])
                    ),
                    "whole_catch_candidates_unapproved": len(row["whole_catch_candidate_indices"]),
                }
            )
    development_rows, development = compare_development(
        all_raw, all_old, rows, {key: value["text"] for key, value in all_sources.items()}, expected
    )
    if any(
        hashlib.sha256(Path(path).read_bytes()).hexdigest() != checksum
        for path, checksum in original_hashes.items()
    ):
        raise ValueError("Existing input or v1 result changed during local replay")
    audit = {
        "development_comparison": development,
        "existing_inputs_and_results_unchanged": True,
        "v1_replay_matches_original_checked_outputs": True,
        "original_input_and_v1_result_hashes": original_hashes,
        "gold_sha256": hashlib.sha256(args.gold.read_bytes()).hexdigest()
        if args.gold.exists()
        else None,
        "format": "fishtactix.session-fact-validator-v2-development-audit/v1",
        "sources": len(rows),
        "existing_pilot_complete_attempts": ledger["complete_attempts"],
        "new_model_calls": 0,
        "v1_facts": sum(r["v1_fact_count"] for r in comparison),
        "v2_facts": sum(r["v2_fact_count"] for r in comparison),
        "v2_measurement_types": dict(
            Counter(f["measurement"]["kind"] for r in rows for f in r["facts"])
        ),
        "v2_rejections": dict(Counter(e["reason"] for r in rows for e in r["rejected"])),
        "recovered_v1_rejection_types": dict(
            Counter(
                e["previous_reason"]
                for r in rows
                for e in r["v1_rejections_retained_as_typed_measurements"]
            )
        ),
        "whole_catch_candidates_unapproved": sum(
            len(r["whole_catch_candidate_indices"]) for r in rows
        ),
        "approximate_points_without_bounds": sum(
            f["measurement"]["kind"] == "approximate_point"
            and f.get("minimum") is None
            and f.get("maximum") is None
            for r in rows
            for f in r["facts"]
        ),
        "local_quantity_actor_downgrades": [
            {
                "source_id": r["source_id"],
                "raw_fact_index": t["raw_fact_index"],
                "v2_measurement": t["v2_measurement"],
            }
            for r in development_rows
            for t in r["transitions"]
            if t["v1_scope"] == "personal" and t["v2_scope"] == "unknown"
        ],
        "recovered_numeric_lexical_formats": dict(
            Counter(
                "thousands_separator"
                if re.search(r"\d,\d{3}", f["evidence"])
                else "japanese_one_counter"
                if re.search(r"一(?:匹|尾|枚)", f["evidence"])
                else "other"
                for r in rows
                for f in r["facts"]
                if any(
                    e["raw_fact_index"] == f["raw_fact_index"]
                    and e["previous_reason"] == "numeric_value_not_in_evidence"
                    for e in r["v1_rejections_retained_as_typed_measurements"]
                )
            )
        ),
        "verified_sessions_created": 0,
        "quota_added": 0,
        "evaluation_status": "Development replay of the same known24 sources; not held-out accuracy or bite-index accuracy.",
        "future_design_note": "A future explicitly versioned schema could add source-local actor IDs and typed measurement units/precision; this module does not change the current CLI schema.",
        "regression_history": "Four synthetic regressions first failed against v1 delegation before the local v2 implementation.",
        "v1_module_sha256": hashlib.sha256(Path(v1.__file__).read_bytes()).hexdigest(),
        "v2_module_sha256": hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),
    }
    write_json(args.out / "source-wise-comparison.json", comparison)
    write_json(args.out / "source-wise-development-transitions.json", development_rows)
    write_json(args.out / "audit.json", audit)
    print(json.dumps(audit, ensure_ascii=False))


if __name__ == "__main__":
    main()
