"""Separate bounded, resumable paired-month Himemasu source collection.

No existing collector state, catalogue, taxonomy or quota is mutated. An attempt is
checkpointed before I/O; interrupted or failed attempts are never retried silently.
"""

from __future__ import annotations

import hashlib
import json
import time
from collections import Counter
from pathlib import Path
from urllib.error import HTTPError
from urllib.parse import urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener

from .japan_himemasu_monthly import inspect_response, monthly_url
from .japan_himemasu_pilot import LAKES, target_kind


def sha(data):
    return hashlib.sha256(data).hexdigest()


def write(path, value):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    pending = path.with_suffix(path.suffix + ".tmp")
    pending.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n")
    pending.replace(path)


def make_plan(form, ancestors, policy_pin):
    queue = [
        {"month": f"{year}-{month:02}", "url": monthly_url(form, year, month)}
        for year in range(2010, 2027)
        for month in range(1, 13)
        if (year, month) <= (2026, 11)
    ]
    if len(queue) != 203:
        raise ValueError("Expected203 declared months")
    return {
        "format": "fishtactix.himemasu-monthly-collection-plan/v1",
        "queue": queue,
        "ancestors": ancestors,
        "policy_pin": policy_pin,
        "form_sha256": sha(form.encode()),
        "max_html": 240,
        "max_new_bytes": 30_000_000,
        "minimum_delay_seconds": 1,
        "no_retries": True,
        "cutoff_month_inclusive": "2026-11",
    }


def safe_report(row):
    place = row["source_fields"].get("釣り場など") or ""
    target = row["source_fields"].get("釣種")
    return {
        "source_id": row["source_id"],
        "report_id": row["report_id"],
        "local_date": row["local_date"],
        "author_pseudonym_hash": row["author_hash"],
        "source_target_label": target,
        "target_kind": target_kind(target),
        "source_time_label": row["source_fields"].get("時間"),
        "reported_window_seconds": row["reported_window_seconds"],
        "source_place_sha256": sha(place.encode()),
        "public_waterbody_candidates": [name for name in LAKES if name in place],
        "companions_status": row.get("companions_status"),
        "catches": row["catches"],
        "quantity_scope": "individual_or_party_not_assumed",
        "feeding_stage": None,
        "fishing_depth": None,
        "oxygen": None,
        "quota_added": 0,
    }


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        raise ValueError("Redirect stops bounded source collection")


def get(url, cap):
    """Fixed public origin, no redirects, retries, authentication or hidden endpoints."""
    parts = urlsplit(url)
    if parts.scheme != "https" or parts.netloc != "castingnet.jp":
        raise ValueError("Unexpected source origin")
    try:
        with build_opener(NoRedirect()).open(Request(url), timeout=25) as response:  # noqa: S310 - fixed HTTPS origin checked above
            raw = response.read(cap)
            if len(raw) == cap:
                raise ValueError("Response reached cap; completeness unconfirmed")
            return response.status, raw, response.url
    except HTTPError as error:
        return error.code, b"", url


def _identity(record):
    return {key: value for key, value in record.items() if key != "source_instances"}


def consume(state, plan, asset, raw):
    if len(raw) != asset["bytes"] or sha(raw) != asset["sha256"]:
        raise ValueError("Source byte provenance changed")
    month = plan["queue"][state["month_index"]]["month"]
    year, number = map(int, month.split("-"))
    rows, inspection = inspect_response(
        raw.decode(), asset["url"], year, number, page=state["page"]
    )
    marker = inspection["last_pages_source_marker"]
    if len(marker) != 1:
        raise ValueError("Provider terminal marker missing or ambiguous")
    for row in rows:
        record = safe_report(row)
        key = record["report_id"]
        if key in state["reports"] and _identity(state["reports"][key]) != record:
            raise ValueError("Conflicting repeated source report identity")
        previous = state["reports"].get(key, {**record, "source_instances": []})
        previous["source_instances"].append({"path": asset["path"], "sha256": asset["sha256"]})
        state["reports"][key] = previous
    state["pages"].append({**asset, "inspection": inspection})
    if inspection["terminal_page_per_provider_marker"]:
        state["completed_months"].append(month)
        state["month_index"] += 1
        state["page"] = 1
        state["next_url"] = None
    elif inspection["published_next_url"]:
        state["page"] += 1
        state["next_url"] = inspection["published_next_url"]
    else:
        raise ValueError("Nonterminal month has no permitted published next page")


def validate_plan(plan):
    if (
        plan["policy_pin"]["url"] != "https://castingnet.jp/robots.txt"
        or plan["policy_pin"]["expected_http_status"] != 404
    ):
        raise ValueError("Policy origin must be the reviewed Casting robots URL")
    expected = [
        f"{year}-{month:02}"
        for year in range(2010, 2027)
        for month in range(1, 13)
        if (year, month) <= (2026, 11)
    ]
    for item in plan["queue"]:
        year, month = map(int, item["month"].split("-"))
        from .japan_reports import allowed

        if not allowed(item["url"], "ヒメマス", year, month):
            raise ValueError("Frozen monthly URL differs from paired Casting filter")
    if [entry["month"] for entry in plan["queue"]] != expected:
        raise ValueError("Frozen203-month queue changed")
    if (
        plan["max_html"] != 240
        or plan["max_new_bytes"] != 30_000_000
        or plan["minimum_delay_seconds"] < 1
        or not plan["no_retries"]
    ):
        raise ValueError("Authorized collection bounds changed")


def collect(root, plan, source_root, reuse=(), *, getter=get, pause=time.sleep):
    """Resume only successful checkpoints; caller owns a single-writer job lock."""
    root, source_root = Path(root), Path(source_root)
    validate_plan(plan)
    for pin in plan["ancestors"]:
        if sha((source_root / pin["path"]).read_bytes()) != pin["sha256"]:
            raise ValueError("Ancestor/source pin changed")
    plan_sha = sha(json.dumps(plan, sort_keys=True, ensure_ascii=False).encode())
    checkpoint = root / "state.json"
    if checkpoint.exists():
        state = json.loads(checkpoint.read_text())
        if state["plan_sha256"] != plan_sha:
            raise ValueError("Frozen plan differs from existing job")
        if state["status"] != "running":
            return state
        if any(a["status"] == "pending" for a in state["attempts"]):
            raise ValueError("Unresolved attempt; no retry without explicit recovery")
    else:
        state = {
            "plan_sha256": plan_sha,
            "status": "running",
            "month_index": 0,
            "page": 1,
            "next_url": None,
            "attempts": [],
            "pages": [],
            "reports": {},
            "completed_months": [],
            "new_html": 0,
            "new_bytes": 0,
            "policy_verified": False,
            "stop_reason": None,
        }
        write(checkpoint, state)
    reuse_index = {a["url"]: a for a in reuse}

    def request(url, cap, role):
        pause(plan["minimum_delay_seconds"])
        attempt = {"url": url, "role": role, "status": "pending"}
        state["attempts"].append(attempt)
        write(checkpoint, state)
        try:
            status, raw, final = getter(url, cap)
            if final != url:
                raise ValueError("Redirect stops collection")
            attempt.update(status="completed", http_status=status, bytes=len(raw), sha256=sha(raw))
            return status, raw
        except Exception:
            attempt["status"] = "failed_no_retry"
            raise

    try:
        if not state["policy_verified"]:
            status, raw = request(plan["policy_pin"]["url"], 50_000, "robots_policy")
            state["new_bytes"] += len(raw)
            if status != plan["policy_pin"]["expected_http_status"]:
                raise ValueError("Provider policy status changed or access blocked")
            if status != 404:
                raise ValueError("Unreviewed changed provider robots policy")
            state["policy_verified"] = True
            write(
                root / "policy-check.json",
                {
                    "url": plan["policy_pin"]["url"],
                    "http_status": status,
                    "bytes": len(raw),
                    "sha256": sha(raw),
                },
            )
            write(checkpoint, state)
        while state["month_index"] < len(plan["queue"]):
            if (
                len(state["pages"]) >= plan["max_html"]
                or state["new_html"] >= plan["max_html"]
                or state["new_bytes"] >= plan["max_new_bytes"]
            ):
                state["status"] = "capped_true_continuation_only"
                break
            item = plan["queue"][state["month_index"]]
            url = state["next_url"] or item["url"]
            if url in reuse_index:
                ancestor = reuse_index[url]
                raw = (source_root / ancestor["path"]).read_bytes()
                asset = {**ancestor, "reused": True}
            else:
                cap = min(1_000_000, plan["max_new_bytes"] - state["new_bytes"])
                status, raw = request(url, cap, "source_html")
                if status != 200:
                    raise ValueError(f"HTTP{status} stops job without retry")
                state["new_html"] += 1
                state["new_bytes"] += len(raw)
                path = root / "raw" / f"{item['month']}-page{state['page']:04}.html"
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(raw)
                asset = {
                    "url": url,
                    "path": str(path.relative_to(source_root)),
                    "bytes": len(raw),
                    "sha256": sha(raw),
                    "reused": False,
                }
            consume(state, plan, asset, raw)
            write(checkpoint, state)
        else:
            state["status"] = "queue_exhausted"
    except Exception as error:
        state["status"] = "stopped_error_no_retry"
        state["stop_reason"] = {"type": type(error).__name__, "message": str(error)[:180]}
    write(checkpoint, state)
    return state


def verify_offline(root, plan, source_root):
    """Rebuild solely from pinned bytes; this path contains no network call."""
    root, source_root = Path(root), Path(source_root)
    original = json.loads((root / "state.json").read_text())
    replay = {
        "month_index": 0,
        "page": 1,
        "next_url": None,
        "pages": [],
        "reports": {},
        "completed_months": [],
    }
    validate_plan(plan)
    for asset in original["pages"]:
        consume(replay, plan, asset, (source_root / asset["path"]).read_bytes())
    for key in ("month_index", "page", "next_url", "pages", "reports", "completed_months"):
        if replay[key] != original[key]:
            raise ValueError("Offline replay differs from collection state")
    reports = list(replay["reports"].values())
    result = {
        "format": "fishtactix.himemasu-full-monthly-audit/v1",
        "status": original["status"],
        "completed_months": len(replay["completed_months"]),
        "queue_months": len(plan["queue"]),
        "source_pages": len(original["pages"]),
        "new_html": original["new_html"],
        "new_bytes": original["new_bytes"],
        "reused_pages": sum(a["reused"] for a in original["pages"]),
        "unique_source_report_ids": len(reports),
        "target_kinds": dict(Counter(r["target_kind"] for r in reports)),
        "reported_clock_rows": sum(bool(r["reported_window_seconds"]) for r in reports),
        "confirmed_empty_source_months_not_trip_zeros": sum(
            a["inspection"]["confirmed_empty"] for a in original["pages"]
        ),
        "offline_replay_equal": True,
        "offline_network_calls": 0,
        "quota_added": 0,
        "verified_sessions_created": 0,
        "stop_reason": original["stop_reason"],
    }
    write(root / "snapshot.json", reports)
    write(root / "audit.json", result)
    return result
