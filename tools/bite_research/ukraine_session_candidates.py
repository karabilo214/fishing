"""Deterministic, privacy-safe review queue for pinned Ukrainian forum posts; never sessions."""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import unicodedata
from collections import Counter
from html.parser import HTMLParser
from pathlib import Path

from .eurasia_new_sessions import CATALOGUE, posts
from .session_corpus import verify
from .ukraine_facts_batch2 import CATALOGUE as BATCH_REVIEW

VERSION = "ukraine-session-candidates/1"
# These are lexical review priorities, not scientific species or feeding-group assignments.
FISH = {
    "crucian_label": r"карас[а-яіїєґ]*",
    "carp_label": r"карп[а-я]*|короп[а-яіїєґ]*",
    "roach_label": r"плотв[а-я]*|плотич[а-я]*|плітк[а-яіїєґ]*",
    "rudd_label": r"красноп[её]р[а-я]*|червоноп[еі]р[а-яіїєґ]*",
    "bleak_label": r"укле[а-я]*|верховод[а-яіїєґ]*",
    "bream_label": r"лещ[а-я]*|лящ[а-яіїєґ]*|подлещ[а-я]*",
    "silver_bream_label": r"густ[её]р[а-я]*|плоск[иі]р[а-яіїєґ]*",
    "silver_carp_label": r"толстолоб[а-я]*|товстолоб[а-яіїєґ]*",
    "grass_carp_label": r"бел[ыо]й\s+амур[а-я]*|біл[иі]й\s+амур[а-яіїєґ]*",
    "sichel_label": r"чехон[а-я]*",
    "coarse_unspecified_label": r"бель|бел[а-я]*\s+рыб[а-я]*|біл[а-яіїєґ]*\s+риб[а-яіїєґ]*",
    "pike_label": r"щук[а-яіїєґ]*|щуч[а-яіїєґ]*",
    "perch_label": r"окун[а-яіїєґ]*|окуш[а-яіїєґ]*",
    "zander_label": r"судак[а-я]*|судач[а-я]*",
}
COARSE = set(FISH) - {"pike_label", "perch_label", "zander_label"}
MIXED_PRIORITY = {"roach_label", "rudd_label", "crucian_label"}
WORDS = {
    "один": 1,
    "одна": 1,
    "одну": 1,
    "одной": 1,
    "одно": 1,
    "два": 2,
    "две": 2,
    "три": 3,
    "четыре": 4,
    "пять": 5,
    "шесть": 6,
    "семь": 7,
    "восемь": 8,
    "девять": 9,
    "десять": 10,
}
NUMBER = r"(?:\d{1,3}(?:[ \u00a0]\d{3})+|\d{1,6}|" + "|".join(WORDS) + r")"
FISH_WORDS = "|".join("(?:" + pattern + ")" for pattern in FISH.values())
COUNT = re.compile(
    r"(?<![\w.,])(?P<low>"
    + NUMBER
    + r")(?:\s*[-–]\s*(?P<high>"
    + NUMBER
    + r"))?\s*(?P<unit>покл[её]в[а-я]*|клюван[а-яіїєґ]*|шт(?:ук[а-я]*)?|хвост[а-я]*|рыб(?:а|ы|у|е|ой|ою|ка|ке|ки|ок|ку|ками|ешек|ешки)?|риб(?:а|и|у|ою|і|ин|ини|инок|ки|ок)?|"
    + FISH_WORDS
    + r")\b",
    re.I,
)
WINDOW = re.compile(
    r"\b(?:с|c|з)\s*(?P<h1>\d{1,2})(?:[:.\-](?P<m1>\d{2}))?\s*(?:час(?:а|ов)?|ч\.?)?"
    r"\s*(?:до|по|[-–—])\s*(?P<h2>\d{1,2})(?:[:.\-](?P<m2>\d{2}))?\s*(?:час(?:а|ов)?|ч\.?)?",
    re.I,
)
WINDOW_CLOCK = re.compile(
    r"(?<![\d])(?P<h1>\d{1,2})[:.](?P<m1>\d{2})\s*[-–—]\s*(?P<h2>\d{1,2})[:.](?P<m2>\d{2})(?![\d])",
    re.I,
)
PERSONAL = re.compile(r"\b(?:я|мне|мой|моя|моих|мною|меня|у\s+меня)\b", re.I)
PARTY = re.compile(
    r"\b(?:мы|нами|вдво[её]м|втро[её]м|на\s+двоих|на\s+троих|вч[её]твером)\b|\b[2-9]\s*(?:челов[а-я]*|чол[а-яіїєґ]*)",
    re.I,
)
OTHER = re.compile(r"\b(?:друг|напарник|товарищ|сосед|кум|отец|брат|жена|сын|дочка)[а-я]*\b", re.I)
CATCH_VERB = re.compile(
    r"\b(?:пойма[а-я]*|слов[иа][а-я]*|вылов[а-я]*|налов[а-я]*|улов[а-я]*|пійма[а-яіїєґ]*|спійма[а-яіїєґ]*)\b",
    re.I,
)
STAGE = re.compile(
    r"\b(?:до\s+обеда|после\s+обеда|к\s+обеду|за\s+перв[а-я]*|на\s+перв[а-я]*|сначала|затем|потом|на\s+тот\s+момент|перш[а-яіїєґ]*\s+годин[а-яіїєґ]*)\b",
    re.I,
)
MULTIDAY = re.compile(
    r"\b(?:два\s+дня|двое\s+суток|2\s*дня|за\s+выходные|оба\s+дня|на\s+следующ[а-я]*\s+день|первый\s+день|другий\s+день)\b",
    re.I,
)
HYPOTHETICAL = re.compile(
    r"\b(?:если|планирую|собираюсь|собираемся|хотел\s+бы|можно\s+поймать|завтра|советую|буду|будем|поймаю|наловлю|возьму|заберу|куплю)\b",
    re.I,
)
ZERO = re.compile(
    r"\b(?:ничего\s+не\s+(?:поймал[аи]?|словил[аи]?|выловил[аи]?)|рыбы\s+не\s+поймал[аи]?|не\s+поймал[аи]?\s+ни\s+одной\s+рыбы|без\s+улова|полный\s+ноль|ні\s+однієї\s+риби)\b",
    re.I,
)
ZERO = re.compile(ZERO.pattern + r"|\b0\s+на\s+(?:[2-9]|двоих|троих)\b", re.I)
ZERO_BITES = re.compile(
    r"\b(?:ни\s+одной\s+покл[её]вки|покл[её]вок\s+не\s+было|жодного\s+клювання)\b", re.I
)
TARGET_PREFIX = re.compile(
    r"\b(?:ловил[аи]?|ловить|ловлю|ловли|ловле|половить|половил[аи]?|цель[ьюя]*\s*[-—:]?|за|рассчитывал[аи]?\s+на|нацел[а-я]*\s+на|охотил[а-я]*\s+на)\s*$",
    re.I,
)


class BodyText(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.stack = []
        self.parts = []

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        ignored = bool(self.stack and self.stack[-1][1]) or tag in {"script", "style", "blockquote"}
        ignored = ignored or any(
            "quote" in attrs.get(key, "").casefold() for key in ("class", "id")
        )
        if tag == "br":
            if not ignored:
                self.parts.append(" ; ")
        elif tag not in {"img", "hr", "meta", "link", "input"}:
            self.stack.append((tag, ignored))

    def handle_endtag(self, tag):
        for index in range(len(self.stack) - 1, -1, -1):
            if self.stack[index][0] == tag:
                del self.stack[index:]
                break

    def handle_data(self, text):
        if not self.stack or not self.stack[-1][1]:
            self.parts.append(text)


def clean_body(body):
    parser = BodyText()
    parser.feed(body)
    return " ".join(unicodedata.normalize("NFKC", " ".join(parser.parts)).casefold().split())


def evidence(text, start, end):
    return {
        "start": start,
        "end": end,
        "span_sha256": hashlib.sha256(text[start:end].encode()).hexdigest(),
    }


def clause(text, start, end):
    left = max(text.rfind(mark, 0, start) for mark in (";", "!", "?", ".")) + 1
    endings = [pos for mark in (";", "!", "?", ".") if (pos := text.find(mark, end)) >= 0]
    right = min(endings) if endings else len(text)
    return text[max(left, start - 120) : min(right, end + 90)]


def actor(context):
    cues = [
        (match.start(), label)
        for pattern, label in (
            (PERSONAL, "author_explicit"),
            (PARTY, "party_explicit"),
            (OTHER, "other_actor_or_comparison"),
        )
        for match in pattern.finditer(context)
    ]
    return max(cues)[1] if cues else "unknown"


def preceding_clause(text, start):
    left = max(text.rfind(mark, 0, start) for mark in (";", "!", "?", ".")) + 1
    return text[max(left, start - 120) : start]


def integer(value):
    return (
        WORDS[value.casefold()]
        if value.casefold() in WORDS
        else int(value.replace(" ", "").replace("\u00a0", ""))
    )


def scan_text(text):
    """Return cues only. No narrative/people/location values or session records are emitted."""
    counts, windows, targets = [], [], []
    mentions = []
    for label, pattern in FISH.items():
        matches = list(re.finditer(r"\b(?:" + pattern + r")\b", text, re.I))
        if matches:
            mentions.append(label)
        for match in matches:
            prefix = text[max(0, match.start() - 45) : match.start()]
            if TARGET_PREFIX.search(prefix):
                context = clause(text, match.start(), match.end())
                targets.append(
                    {
                        "lexical_label": label,
                        "context": "hypothetical_or_planned"
                        if HYPOTHETICAL.search(context)
                        else "target_phrase_candidate",
                        "actor_scope": actor(preceding_clause(text, match.start())),
                        "evidence": evidence(text, match.start(), match.end()),
                    }
                )
    for match in COUNT.finditer(text):
        context = clause(text, match.start(), match.end())
        prefix = preceding_clause(text, match.start())
        if HYPOTHETICAL.search(context) or re.search(
            r"\bне\b.{0,25}(?:поймал|словил|выловил).{0,12}$|\bни\s*$", prefix
        ):
            continue
        unit = match["unit"]
        if unit.startswith("шт") and not (
            CATCH_VERB.search(context) or re.search(r"\b(?:итог[а-я]*|результат[а-я]*)\b", context)
        ):
            continue
        kind = "bite_count_candidate" if re.match(r"покл|клюван", unit) else "fish_count_candidate"
        if re.search(r"(?:сош[её]л|сошло|сход[а-я]*|сорвал[а-я]*)", context):
            kind = "lost_or_mixed_count_candidate"
        elif re.search(r"\b(?:отпустил[аи]?|відпустив[аи]?)\b", prefix):
            kind = "released_count_candidate"
        elif re.search(r"\b(?:забрал[аи]?|взял[аи]?|залишив[аи]?)\b", prefix):
            kind = "retained_count_candidate"
        if re.search(
            r"\b(?:купил[аи]?|покупал[аи]?|живц[а-я]*|живец|наживк[а-я]*|приманк[а-я]*)\b", context
        ):
            kind = "bait_or_purchase_quantity_candidate"
        low, high = integer(match["low"]), integer(match["high"] or match["low"])
        if low > high:
            continue
        precision = "range" if low != high else "exact_numeric_syntax_candidate"
        if re.search(r"\b(?:около|примерно|порядка|приблизно)\s*$", prefix):
            precision = "approximate"
        elif re.search(r"\b(?:до|менее|меньше)\s*$", prefix):
            precision, low = "upper_bound", None
        elif re.search(r"\b(?:более|больше|свыше)\s*$", prefix):
            precision, high = "lower_bound", None
        counts.append(
            {
                "kind": kind,
                "precision": precision,
                "count_scope": "per_person_phrase_candidate"
                if re.search(r"\bпо\s*$", prefix)
                or re.search(r"\bкажд(?:ому|ого|ый|ая)\b", context)
                else "unspecified",
                "minimum": low,
                "maximum": high,
                "actor_scope": actor(preceding_clause(text, match.start())),
                "timing_scope": "partial_stage_candidate"
                if STAGE.search(context)
                else "unspecified",
                "evidence": evidence(text, match.start(), match.end()),
            }
        )
    for pattern, kind in (
        (ZERO, "zero_catch_phrase_candidate"),
        (ZERO_BITES, "zero_bites_phrase_candidate"),
    ):
        for match in pattern.finditer(text):
            context = clause(text, match.start(), match.end())
            if HYPOTHETICAL.search(context):
                continue
            counts.append(
                {
                    "kind": kind,
                    "minimum": 0,
                    "maximum": 0,
                    "actor_scope": actor(preceding_clause(text, match.start())),
                    "timing_scope": "partial_stage_candidate"
                    if STAGE.search(context)
                    else "unspecified",
                    "evidence": evidence(text, match.start(), match.end()),
                }
            )
    seen_windows = []
    window_matches = sorted(
        [*WINDOW.finditer(text), *WINDOW_CLOCK.finditer(text)],
        key=lambda item: (item.start(), -(item.end() - item.start())),
    )
    for match in window_matches:
        if any(match.start() < end and match.end() > start for start, end in seen_windows):
            continue
        seen_windows.append((match.start(), match.end()))
        h1, h2 = int(match["h1"]), int(match["h2"])
        m1, m2 = int(match["m1"] or 0), int(match["m2"] or 0)
        after = text[match.end() : match.end() + 15]
        if (
            max(h1, h2) > 23
            or max(m1, m2) > 59
            or re.match(
                r"\s*(?:метр|м\b|см\b|мм\b|кг\b|грам|гр\b|шт\b|рыб|хвост|крюч|удоч|лет\b|год)",
                after,
            )
        ):
            continue
        context = clause(text, match.start(), match.end())
        if HYPOTHETICAL.search(context):
            continue
        delta = (h2 * 60 + m2) - (h1 * 60 + m1)
        windows.append(
            {
                "start_clock": f"{h1:02}:{m1:02}",
                "end_clock": f"{h2:02}:{m2:02}",
                "elapsed_seconds_candidate": delta * 60 if delta > 0 else None,
                "overnight_seconds_hypothesis": (delta + 24 * 60) * 60 if delta < 0 else None,
                "scope": "overnight_or_date_unresolved"
                if delta <= 0
                else "reported_clock_window_candidate",
                "evidence": evidence(text, match.start(), match.end()),
            }
        )
    multiday = bool(MULTIDAY.search(text))
    if re.search(r"\bвчера\b", text) and re.search(r"\bсегодня\b", text):
        multiday = True
    if re.search(
        r"\b(?:в\s+прошлый\s+раз|на\s+прошлой\s+рыбалке|прошлый\s+выезд|позавчера)\b", text
    ):
        multiday = True
    features = {
        "multiple_days_or_comparison": multiday,
        "partial_stage_cue": bool(STAGE.search(text)),
        "explicit_personal_cue": bool(PERSONAL.search(text)),
        "party_cue": bool(PARTY.search(text)),
        "coarse_mention": bool(set(mentions) & COARSE),
        "coarse_target_phrase": any(
            t["lexical_label"] in COARSE and t["context"] == "target_phrase_candidate"
            for t in targets
        ),
    }
    features["mixed_priority_mention"] = bool(set(mentions) & MIXED_PRIORITY)
    features["mixed_priority_target_phrase"] = any(
        t["lexical_label"] in MIXED_PRIORITY and t["context"] == "target_phrase_candidate"
        for t in targets
    )
    features["positive_and_zero_claims_require_scope_review"] = any(
        c["kind"] == "zero_catch_phrase_candidate" for c in counts
    ) and any(c["kind"] == "fish_count_candidate" and (c["minimum"] or 0) > 0 for c in counts)
    features["personal_quantity_window_candidate"] = (
        not features["positive_and_zero_claims_require_scope_review"]
        and not multiday
        and bool(windows)
        and any(
            c["actor_scope"] == "author_explicit"
            and c["timing_scope"] != "partial_stage_candidate"
            and c["kind"] in {"fish_count_candidate", "zero_catch_phrase_candidate"}
            for c in counts
        )
    )
    score = (
        4 * features["mixed_priority_target_phrase"]
        + 2 * features["mixed_priority_mention"]
        + 3 * features["personal_quantity_window_candidate"]
        + 4 * features["coarse_target_phrase"]
        + 2 * features["coarse_mention"]
        + bool(windows)
        + 2 * any(c["actor_scope"] == "author_explicit" for c in counts)
        + any(c["kind"] == "zero_catch_phrase_candidate" for c in counts)
    )
    return {
        "counts": counts,
        "windows": windows,
        "target_candidates": targets,
        "lexical_mentions": sorted(mentions),
        "features": features,
        "priority_score": int(score),
        "candidate_only": True,
        "quota_added": 0,
    }


def evaluate_gold(gold_rows):
    """Measure cue coverage on partial annotations, not candidate precision or verified sessions."""
    result = Counter()
    for annotation, prediction in gold_rows:
        counts = prediction["counts"]
        total = annotation.get("reported_total_count")
        if total is not None:
            result["gold_annotated_totals_may_require_manual_aggregation"] += 1
            matches = [
                item
                for item in counts
                if item["minimum"] == total == item["maximum"]
                and item["kind"] in {"fish_count_candidate", "zero_catch_phrase_candidate"}
            ]
            result["total_value_cue_matches_not_semantic_validation"] += bool(matches)
            if total == 0:
                result["gold_explicit_zero_totals"] += 1
                result["gold_zero_with_zero_catch_phrase"] += any(
                    item["kind"] == "zero_catch_phrase_candidate" for item in counts
                )
        duration = annotation.get("reported_window_seconds")
        if duration is not None:
            result["gold_reported_clock_windows"] += 1
            result["gold_window_equal_elapsed_candidate"] += any(
                item["elapsed_seconds_candidate"] == duration for item in prediction["windows"]
            )
        if annotation["catch_scope"] == "author":
            result["gold_author_posts"] += 1
            result["gold_author_with_explicit_author_count_cue"] += any(
                item["actor_scope"] == "author_explicit" for item in counts
            )
        elif annotation["catch_scope"] == "party":
            result["gold_party_posts"] += 1
            result["gold_party_with_party_cue"] += prediction["features"]["party_cue"]
            result["gold_party_with_author_count_cue_requires_review"] += any(
                item["actor_scope"] == "author_explicit" for item in counts
            )
        if annotation.get("source_primary_target_labels"):
            result["gold_target_label_posts"] += 1
            result["gold_target_posts_with_any_target_phrase_candidate"] += bool(
                prediction["target_candidates"]
            )
        if annotation.get("partial_stage_count") is not None or annotation.get(
            "partial_stage_scope"
        ):
            result["gold_explicit_partial_stage_posts"] += 1
            result["gold_stage_posts_with_stage_cue"] += prediction["features"]["partial_stage_cue"]
        segments = annotation.get("reported_session_segments", [])
        segment_dates = {
            part["fishing_local_date"] for part in segments if part.get("fishing_local_date")
        }
        if annotation.get("reported_date_range") or len(segment_dates) > 1:
            result["gold_multiday_posts"] += 1
            result["gold_multiday_with_multiday_or_comparison_cue"] += prediction["features"][
                "multiple_days_or_comparison"
            ]
        elif len(segments) > 1:
            result["gold_multiple_same_day_segment_posts"] += 1
            result["gold_same_day_segments_with_stage_cue"] += prediction["features"][
                "partial_stage_cue"
            ]
        result["gold_posts"] += 1
    return dict(result)


def build_queue(root, base=None, batch=None):
    root = Path(root)
    base = base if base is not None else json.loads(CATALOGUE.read_text())
    batch = batch if batch is not None else json.loads(BATCH_REVIEW.read_text())
    gold = base["reviewed_reports"] + batch["reviewed_reports"]
    gold_by_position = {(item["asset_path"], item["post_ordinal"]): item for item in gold}
    if len(gold_by_position) != len(gold):
        raise ValueError("Duplicate verified post identity")
    candidates, all_posts, gold_pairs, gold_keys = {}, set(), [], set()
    assets = []
    for asset in base["assets"]:
        if asset.get("role") != "forum_archive":
            continue
        data = (root / asset["path"]).read_bytes()
        verify(data, asset)
        document = data.decode("cp1251")
        metadata = list(posts(document))
        bodies = []
        for block in document.split('<div class="post">')[1:]:
            body = re.search(r'<div class="posttext">(.*?)</div></div><hr\s*/>', block, re.S)
            if body is None:
                raise ValueError("Source post body schema changed")
            bodies.append(body[1])
        if len(bodies) != len(metadata):
            raise ValueError("Source post metadata/body alignment changed")
        assets.append({"sha256": asset["sha256"], "bytes": asset["bytes"]})
        for post, body in zip(metadata, bodies, strict=True):
            text = clean_body(body)
            prediction = scan_text(text)
            key = post["source_post_key"]
            all_posts.add(key)
            annotation = gold_by_position.get((asset["path"], post["ordinal"]))
            if annotation is not None:
                if annotation["source_body_sha256"] != post["source_body_sha256"]:
                    raise ValueError("Verified post body changed")
                gold_pairs.append((annotation, prediction))
                gold_keys.add(key)
            if (
                prediction["counts"]
                or prediction["windows"]
                or prediction["features"]["coarse_mention"]
            ):
                record = {
                    "source_post_key": key,
                    "source_asset_sha256": asset["sha256"],
                    "source_body_sha256": post["source_body_sha256"],
                    "normalized_text_sha256": hashlib.sha256(text.encode()).hexdigest(),
                    "post_ordinal": post["ordinal"],
                    **prediction,
                }
                if (
                    key in candidates
                    and candidates[key]["normalized_text_sha256"]
                    != record["normalized_text_sha256"]
                ):
                    raise ValueError("Conflicting duplicate source identity")
                candidates[key] = record
    if len(gold_keys) != len(gold_pairs):
        raise ValueError("Verified annotations repeat a source post under different positions")
    if len(gold_pairs) != len(gold):
        raise ValueError("Verified posts were not all recovered")
    queue = [item for key, item in candidates.items() if key not in gold_keys]
    queue.sort(key=lambda item: (-item["priority_score"], item["source_post_key"]))
    report = {
        "version": VERSION,
        "priority_lexical_labels": sorted(MIXED_PRIORITY),
        "source_assets": assets,
        "archived_unique_posts": len(all_posts),
        "verified_posts_excluded": len(gold_keys),
        "remaining_unreviewed_posts": len(all_posts - gold_keys),
        "new_queue_posts": len(queue),
        "new_queue_priority_score_ge4": sum(item["priority_score"] >= 4 for item in queue),
        "new_queue_features": dict(
            Counter(key for item in queue for key, active in item["features"].items() if active)
        ),
        "new_queue_intersections": {
            "mixed_mentions_with_count_cue": sum(
                item["features"]["mixed_priority_mention"] and bool(item["counts"])
                for item in queue
            ),
            "mixed_mentions_with_clock_cue": sum(
                item["features"]["mixed_priority_mention"] and bool(item["windows"])
                for item in queue
            ),
            "mixed_target_phrase_with_count_cue": sum(
                item["features"]["mixed_priority_target_phrase"] and bool(item["counts"])
                for item in queue
            ),
            "mixed_mentions_with_personal_quantity_window_candidate": sum(
                item["features"]["mixed_priority_mention"]
                and item["features"]["personal_quantity_window_candidate"]
                for item in queue
            ),
            "zero_catch_phrase_posts_requires_whole_session_review": sum(
                any(c["kind"] == "zero_catch_phrase_candidate" for c in item["counts"])
                for item in queue
            ),
            "explicit_author_zero_phrase_with_clock_cue_requires_review": sum(
                bool(item["windows"])
                and any(
                    c["kind"] == "zero_catch_phrase_candidate"
                    and c["actor_scope"] == "author_explicit"
                    for c in item["counts"]
                )
                for item in queue
            ),
        },
        "priority_score_is_review_order_not_confidence": True,
        "new_queue_with_count_cue": sum(bool(item["counts"]) for item in queue),
        "new_queue_with_clock_cue": sum(bool(item["windows"]) for item in queue),
        "gold_evaluation": evaluate_gold(gold_pairs),
        "quota_added": 0,
        "privacy": "No post text, authors, companion names, locations, URLs or quotes exported. Locators use normalized-text character offsets and SHA256 only.",
        "limitations": [
            "Partial gold96annotations are not exhaustive; new numeric cues cannot be treated as false positives automatically.",
            "Coverage on purposively selected gold posts is not a prevalence or accuracy estimate for all posts.",
            "A post is a review candidate, never an independent trip. Party, stage, date and current-versus-past scope remain review tasks.",
            "Lexical coarse priority and target phrases do not assign scientific taxa, diet groups or capture mechanism.",
            "Window differences are candidates, not measured active rod time; overnight dates are not invented.",
            "Published post timestamps are not automatically fishing dates; missing a factor does not remove other candidate evidence.",
            "Forum licence remains unresolved; outputs are facts-only research quarantine, no product export.",
        ],
    }
    return queue, report


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, required=True)
    parser.add_argument("--output-dir", type=Path, required=True)
    args = parser.parse_args(argv)
    base_bytes, batch_bytes = CATALOGUE.read_bytes(), BATCH_REVIEW.read_bytes()
    queue, report = build_queue(args.root, json.loads(base_bytes), json.loads(batch_bytes))
    if CATALOGUE.read_bytes() != base_bytes or BATCH_REVIEW.read_bytes() != batch_bytes:
        raise ValueError("Candidate review inputs changed during scan; rerun stable inputs")
    report["script_sha256"] = hashlib.sha256(Path(__file__).read_bytes()).hexdigest()
    report["base_catalogue_sha256"] = hashlib.sha256(base_bytes).hexdigest()
    report["gold_batch_sha256"] = hashlib.sha256(batch_bytes).hexdigest()
    args.output_dir.mkdir(parents=True, exist_ok=True)
    with (args.output_dir / "candidates.jsonl").open("w") as stream:
        for row in queue:
            stream.write(json.dumps(row, ensure_ascii=False, sort_keys=True) + "\n")
    report["candidate_queue_sha256"] = hashlib.sha256(
        (args.output_dir / "candidates.jsonl").read_bytes()
    ).hexdigest()
    (args.output_dir / "audit.json").write_text(
        json.dumps(report, ensure_ascii=False, indent=2) + "\n"
    )
    print(json.dumps(report, ensure_ascii=False))


if __name__ == "__main__":
    main()
