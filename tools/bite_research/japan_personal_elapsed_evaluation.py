"""Offline frozen-rule heldout replay; descriptive source-wise semantic audit only."""

from __future__ import annotations

import hashlib
import json
import math
import re
from collections import Counter

from . import japan_reports
from .japan_personal_elapsed_candidates import extract
from .japan_scope import blocks, normalized


def wilson(successes, trials):
    """Descriptive95% binomial interval; undefined when no candidates were proposed."""
    if not trials:
        return None
    z = 1.959963984540054
    p = successes / trials
    denominator = 1 + z * z / trials
    middle = (p + z * z / (2 * trials)) / denominator
    half = z * math.sqrt(p * (1 - p) / trials + z * z / (4 * trials * trials)) / denominator
    return [
        0 if successes == 0 else max(0, middle - half),
        1 if successes == trials else min(1, middle + half),
    ]


def metrics(predictions, reviewed):
    """Compare source-wise semantic tuples; quantity facts are not additional sessions."""
    truth = {r["report_id"]: r for r in reviewed}
    if (
        len(truth) != len(reviewed)
        or len(predictions) != len(truth)
        or {p["report_id"] for p in predictions} != set(truth)
    ):
        raise ValueError("Prediction and review source sets differ")
    errors, counts = [], Counter()
    for prediction in predictions:
        row = truth[prediction["report_id"]]
        proposed = [f for f in prediction["facts"] if f["tuple_candidate"]]
        counts["reviewed"] += 1
        counts["manually_supported"] += bool(row["tuple_supported"])
        counts["sources_with_retained_quantity_facts"] += bool(prediction["facts"])
        if not proposed:
            counts["supported_but_not_proposed"] += bool(row["tuple_supported"])
            continue
        counts["proposed_sources"] += 1
        # Multiple candidate quantities in one report are unresolved, not independent trials.
        one = len(proposed) == 1
        fact = proposed[0]
        components = {
            "single_quantity": one,
            "actor": row["actor"] == "individual",
            "count": one
            and row["personal_count"] is not None
            and fact["count"] == row["personal_count"]
            and fact["precision"] == row["precision"],
            "endpoint": row["endpoint"]
            in {"explicit_ending", "explicit_final_result", "bounded_interval_result"},
            "elapsed": prediction["reported_elapsed_seconds"] == row["reported_elapsed_seconds"]
            and row["clock_alignment"] != "personal_start_after_teaching",
            "response_kind": row["response_kind"]
            in {"source_reported_count", "natural_capture_count"},
        }
        for key, ok in components.items():
            counts[key + "_agreements"] += ok
        exact = all(components.values()) and row["tuple_supported"]
        counts["correct_tuple_sources"] += exact
        if not exact:
            errors.append(
                {
                    "report_id": row["report_id"],
                    "source_asset_sha256": row["source_asset_sha256"],
                    "failed_components": [k for k, ok in components.items() if not ok],
                    "candidate_quantities": [f["count"] for f in proposed],
                    "reviewed_personal_count": row["personal_count"],
                    "reviewed_response_kind": row["response_kind"],
                }
            )
    proposed, correct, supported = (
        counts["proposed_sources"],
        counts["correct_tuple_sources"],
        counts["manually_supported"],
    )
    return {
        "source_counts": dict(counts),
        "tuple_precision": correct / proposed if proposed else None,
        "tuple_precision_wilson95": wilson(correct, proposed),
        "coverage_of_manually_supported": correct / supported if supported else None,
        "coverage_wilson95": wilson(correct, supported),
        "proposal_fraction_of_sample": proposed / counts["reviewed"]
        if counts["reviewed"]
        else None,
        "component_agreements_among_proposed": {
            key: counts[key + "_agreements"]
            for key in ("single_quantity", "actor", "count", "endpoint", "elapsed", "response_kind")
        },
        "exact_errors": errors,
        "ci_unit": "source_report_descriptive_binomial_not_proven_independent_outings",
        "quota_added": 0,
    }


def verify_selection(queue_bytes, protocol, excluded_ids):
    """Reproduce the predeclared48 source-SHA order without inspecting outcomes."""
    if hashlib.sha256(queue_bytes).hexdigest() != protocol["queue_sha256"]:
        raise ValueError("Frozen sampling queue changed")
    queue = json.loads(queue_bytes)
    chosen = []
    for profile, size in (("ayu", 24), ("wakasagi", 12), ("herabuna", 12)):
        eligible = [
            r
            for r in queue
            if r["profile_id"] == profile
            and r["report_id"] not in excluded_ids
            and r["reported_window_seconds"]
        ]
        if (
            len(eligible) != protocol["availability_clock_present_before_review"][profile]
            or len(eligible) < size
        ):
            raise ValueError("Pre-review source availability changed")
        ordered = sorted(
            eligible,
            key=lambda r: hashlib.sha256(
                (protocol["seed"] + ":" + r["source_asset_sha256"] + ":" + r["report_id"]).encode()
            ).hexdigest(),
        )
        chosen += [
            {
                k: r[k]
                for k in (
                    "report_id",
                    "profile_id",
                    "group_candidate",
                    "source_asset_path",
                    "source_asset_sha256",
                )
            }
            for r in ordered[:size]
        ]
    if chosen != protocol["selected_sources"]:
        raise ValueError("Predeclared source-hash sample changed")
    return chosen


def replay(project_root, data_root, protocol, review):
    """Verify immutable protocol/source hashes and blind-review locators, then extract."""
    module = project_root / protocol["module_path"]
    if hashlib.sha256(module.read_bytes()).hexdigest() != protocol["module_sha256"]:
        raise ValueError("Extractor changed after freeze")
    old_ids = set()
    for pin in protocol["development_gold_pins"]:
        raw = (project_root / pin["path"]).read_bytes()
        if hashlib.sha256(raw).hexdigest() != pin["sha256"]:
            raise ValueError("Development gold pin changed")
        payload = json.loads(raw)
        old_ids.update(
            r["report_id"]
            for r in payload["reports"] + payload.get("supplemental_unmapped_target_reports", [])
        )
    if (
        hashlib.sha256(json.dumps(sorted(old_ids), separators=(",", ":")).encode()).hexdigest()
        != protocol["excluded_review_id_set_sha256"]
    ):
        raise ValueError("Development source exclusions changed")
    if len(old_ids) != protocol["development_reports"]:
        raise ValueError("Development source cardinality changed")
    selected = protocol["selected_sources"]
    if [r["report_id"] for r in review["rows"]] != [r["report_id"] for r in selected] or len(
        selected
    ) != protocol["heldout_count"]:
        raise ValueError("Heldout source order changed")
    if old_ids.intersection(r["report_id"] for r in selected):
        raise ValueError("Heldout source leaks into development")
    predictions = []
    for chosen, human in zip(selected, review["rows"], strict=True):
        for key in ("report_id", "source_asset_sha256", "source_asset_path", "profile_id"):
            if human[key] != chosen[key]:
                raise ValueError("Heldout source provenance changed")
        raw = (data_root / chosen["source_asset_path"]).read_bytes()
        if hashlib.sha256(raw).hexdigest() != chosen["source_asset_sha256"]:
            raise ValueError("Pinned HTML changed")
        found = blocks(raw.decode(), chosen["report_id"])
        if len(found) != 1:
            raise ValueError("Ambiguous heldout source")
        source = list(japan_reports.reports('<div class="result_detail">' + found[0]))[0]
        paragraphs = [
            japan_reports.plain(p)
            for p in re.findall(
                r'<p\b[^>]*class="[^"]*\btext\b[^"]*"[^>]*>(.*?)</p>', found[0], re.S
            )
        ]
        text = normalized(" ".join(paragraphs))
        if any(
            not locator or len(locator) > 45 or normalized(locator) not in text
            for locator in human["locators"]
        ):
            raise ValueError("Human review source locator absent")
        if (
            source["local_date"] != human["local_date"]
            or source["reported_window_seconds"] != human["reported_elapsed_seconds"]
            or source["source_fields"].get("時間") != human["source_clock"]
            or source["source_fields"].get("釣種") != human["target_label"]
        ):
            raise ValueError("Human date, declared target or source clock changed")
        # Only source observations reach extract; human labels and locators are never inputs.
        predictions.append(extract(paragraphs, source, chosen["source_asset_sha256"]))
    return predictions, metrics(predictions, review["rows"])
