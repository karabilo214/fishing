"""Frozen offline source-evidence candidates; no verified sessions, rates or quotas."""

from __future__ import annotations

import hashlib
import re

from .japan_scope import normalized

VERSION = "fishtactix.personal-elapsed-candidates/v1"
NUMBER = r"(?:[1-9]\d{0,2}(?:,\d{3})+|\d+|[一二三四五六七八九十])"
QUANTITY = re.compile(rf"(?P<number>{NUMBER})\s*(?P<unit>匹|尾|枚)")
ACTOR = r"(?:私|わたし|自分|僕|ぼく|俺)"
PERSONAL = re.compile(
    rf"(?P<actor>{ACTOR})(?:(?:の)?(?:最終釣果|最終的な釣果|釣果|トータル|結果)(?:は|が|も|で|:)?|(?:は|が|も))"
    rf"\s*(?:(?:合計|トータル|最終的に|結局|、|,)\s*)*(?:約|およそ)?\s*(?P<number>{NUMBER})\s*(?P<unit>匹|尾|枚)"
)
ENDING = re.compile(r"納竿|終了|フィニッシュ|帰ります|帰りました|終えました")
FINAL = re.compile(r"最終(?:釣果|的な釣果|的には|的に|結果)|トータル|合計")
RULES = {
    "actor": "Direct first-person syntactic binding in the same clause, or explicit current solo/companion-none plus a local ending quantity. Table author is never assumed.",
    "endpoint": "Local ending cue, or explicit final-result marker. Plain total alone does not establish an endpoint.",
    "elapsed": "Source reported clock seconds, not active rod effort; elapsed is not divided into phases and no rate is emitted.",
    "guards": "Approximation/difference/rate/subtotal/other-actor/decoy-inclusive/multiday/correction/window-alignment remain explicit blockers; breaks/moves remain warnings unless a source clock conflict is explicit, never silently erased.",
    "provenance": "Raw source SHA; normalized paragraph SHA and Unicode codepoint spans; structured fields carry field name and value SHA. Narrative and names stay private.",
}


def _sha(value):
    return hashlib.sha256(value.encode()).hexdigest()


def _number(value):
    if value in "一二三四五六七八九十":
        return "一二三四五六七八九十".index(value) + 1
    return int(value.replace(",", ""))


def extract(paragraphs, source, source_sha256):
    """Return source-wise partial facts and narrowly eligible semantic tuple candidates."""
    paragraphs = [normalized(p) for p in paragraphs]
    all_text = "\n".join(paragraphs)
    global_guards = []
    if re.search(r"初日|[2-9二三四五六七八九]日目|[2-9二三四五六七八九]日間", all_text):
        global_guards.append("multiple_day_scope_unresolved")
    if re.search(r"混入|数え直|数え間違|訂正", all_text):
        global_guards.append("quantity_correction_requires_review")
    moves = bool(re.search(r"移動|休憩|昼食|再開|中断", all_text))
    solo = source.get("companions_status") == "explicit_none" or bool(
        re.search(r"お一人様釣行|単独釣行|(?:本日|今日|今回)(?:は|も)?(?:一人|単独|ソロ)", all_text)
    )
    clock = normalized(source.get("source_fields", {}).get("時間", ""))
    times = re.findall(r"(\d{1,2})(?::(\d{1,2})|時(?:(\d{1,2})分|(半))?)", clock)

    def minutes(value):
        h, m, japanese_m, half = value
        return int(h) * 60 + (int(m or japanese_m) if m or japanese_m else 30 if half else 0)

    if len(times) == 2:
        for stamp in re.finditer(
            r"(\d{1,2})時(?:(\d{1,2})分|(半))?(?:に|で)?(?:納竿|終了)", all_text
        ):
            value = int(stamp[1]) * 60 + (int(stamp[2]) if stamp[2] else 30 if stamp[3] else 0)
            if value != minutes(times[1]):
                global_guards.append("explicit_ending_clock_disagrees_with_source_window")
    facts = []
    for index, paragraph in enumerate(paragraphs):
        for clause in re.finditer(r"[^。!?\n]+[。!?]?", paragraph):
            text = clause[0]
            personal = list(PERSONAL.finditer(text))
            for q in QUANTITY.finditer(text):
                number_start, number_end = q.span("number")
                prefix, tail = (
                    text[max(0, q.start() - 45) : q.start()],
                    text[q.end() : q.end() + 30],
                )
                bound = next((m for m in personal if m.span("number") == q.span("number")), None)
                guards = list(global_guards)
                approx = bool(
                    re.search(r"(?:約|およそ)\s*$", prefix)
                    or re.match(r"\s*(?:ほど|くらい|ぐらい|程度|前後|以上|以下|超|強|弱|位)", tail)
                )
                if approx:
                    guards.append("approximate_or_bounded_quantity")
                if re.match(r"\s*差", tail) or re.search(r"(?:負け|勝ち|差)[^、。]{0,8}$", prefix):
                    guards.append("comparison_not_capture_total")
                if re.search(
                    r"時速|毎時|分速|[一1]時間(?:で|あたり)|\d+時間で", prefix
                ) or re.match(r"\s*(?:/時|ペース)", tail):
                    guards.append("rate_or_timed_subtotal")
                if re.search(r"午前|午後|時点|までに|開始|最初|一投目|途中|前半|後半", prefix):
                    guards.append("stage_or_subtotal")
                if re.search(r"昨日|前回|前日|去年|昨年|先週|目標|予定|つもり|予想", prefix):
                    guards.append("noncurrent_or_intended")
                if re.search(r"(?:オトリ|おとり|囮).{0,5}(?:込|混)|(?:込|混)み?で?\s*$", prefix):
                    guards.append("decoy_inclusive_or_inventory")
                if re.search(r"船中|船内|全員|人で|二人で|2人で|みんなで", prefix):
                    guards.append("party_quantity")
                if re.search(r"(?:さん|氏|くん|様)(?:は|が|も)[^、。]{0,8}$", prefix):
                    guards.append("other_actor_near_quantity")
                ending = ENDING.search(tail)
                final = re.search(r"最終(?:釣果|的な釣果|的には|的に|結果)", prefix)
                endpoint = (
                    "explicit_ending"
                    if ending
                    else "explicit_final_result"
                    if final
                    else "unresolved"
                )
                actor = (
                    "explicit_first_person"
                    if bound
                    else "explicit_solo_with_ending_quantity"
                    if solo and ending
                    else "unknown"
                )
                if actor == "unknown":
                    guards.append("actor_unresolved")
                if endpoint == "unresolved":
                    guards.append("endpoint_unresolved")
                base = clause.start()
                span = {
                    "paragraph_index": index,
                    "paragraph_sha256": _sha(paragraph),
                    "coordinate_system": "normalized_paragraph_unicode_codepoints",
                    "quantity": [base + q.start(), base + q.end()],
                    "number": [base + number_start, base + number_end],
                }
                if bound:
                    a, b = bound.span("actor")
                    span["actor"] = [base + a, base + b]
                if ending:
                    span["endpoint"] = [
                        base + q.end() + ending.start(),
                        base + q.end() + ending.end(),
                    ]
                elif final:
                    # Prefix is a bounded slice; restore its paragraph coordinate offset.
                    offset = base + max(0, q.start() - 45)
                    span["endpoint"] = [offset + final.start(), offset + final.end()]
                facts.append(
                    {
                        "response_kind": "reported_fish_quantity",
                        "count": _number(q["number"]),
                        "precision": "approximate_or_bounded" if approx else "exact_point",
                        "unit": q["unit"],
                        "actor_basis": actor,
                        "endpoint_basis": endpoint,
                        "count_basis": "source_reported_count_not_verified_natural_captures",
                        "source_evidence": span,
                        "guards": sorted(set(guards)),
                        "context_warnings": ["reported_elapsed_includes_possible_break_or_move"]
                        if moves
                        else [],
                        "tuple_candidate": not guards
                        and bool(source.get("reported_window_seconds")),
                    }
                )
    fields = source.get("source_fields", {})
    return {
        "format": VERSION,
        "report_id": source["report_id"],
        "source_asset_sha256": source_sha256,
        "local_date": source.get("local_date"),
        "reported_elapsed_seconds": source.get("reported_window_seconds"),
        "elapsed_unit": "reported_clock_window_not_net_active_rod_time",
        "field_evidence": [
            {
                "field": name,
                "value_sha256": _sha(fields.get(name, "")),
                "basis": "source_structured_field",
            }
            for name in ("釣種", "時間")
        ],
        "facts": facts,
        "tuple_candidates": sum(f["tuple_candidate"] for f in facts),
        "quota_added": 0,
        "rate_ready": False,
    }
