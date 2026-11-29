"""Plan first, reuse validated assets, then extract independent materials in bounded packs."""

import fcntl
import hashlib
import json
import re
import time
from pathlib import Path

if __package__:
    from .batch import save_progress, select_materials
    from .extractor import PROMPT, PROMPT_VERSION, CodexClient, grounded_records, output_schema, sha
else:
    from batch import save_progress, select_materials
    from extractor import PROMPT, PROMPT_VERSION, CodexClient, grounded_records, output_schema, sha

PACK_VERSION = "1"
RELEVANT = re.compile(
    r"\b(feed\w*|diet\w*|spawn\w*|nocturn\w*|diurn\w*|night|daytime|"
    r"dawn|dusk|season\w*|migrat\w*|temperatur\w*|oxygen|salin\w*|rain\w*|"
    r"flood\w*|pressure|wind|winter|summer|spring|autumn|tide\w*)\b",
    re.I,
)
PACK_PROMPT = (
    PROMPT.replace(
        'Return {"claims": [...]} or an empty claims array when no explicit relationship is present.',
        "Use an empty claims array for a material without an explicit conditional relationship.",
    )
    + """
The input contains independent materials. Process each separately.
Return ONLY {"materials":[{"material_id":"supplied id","claims":[...]}]}.
Return each supplied material_id exactly once, including those with empty claims.
Every quote must occur in THAT material's text, never in another material.
Only extract claims about that material's explicit fishbase taxonomic identifier.
Do not transfer any relationship between species. No averaging or index points.
"""
)


def packed_schema(ids):
    base = output_schema()
    return {
        "type": "object",
        "additionalProperties": False,
        "required": ["materials"],
        "properties": {
            "materials": {
                "type": "array",
                "minItems": len(ids),
                "maxItems": len(ids),
                "items": {
                    "type": "object",
                    "additionalProperties": False,
                    "required": ["material_id", "claims"],
                    "properties": {
                        "material_id": {"type": "string", "enum": ids},
                        "claims": base["properties"]["claims"],
                    },
                },
            }
        },
        "$defs": base["$defs"],
    }


def known_asset(store, material, snapshot):
    source = store.db.execute("SELECT metadata FROM sources WHERE id='fishbase_biology'").fetchone()
    if source is None or json.loads(source[0]).get("version") != snapshot:
        return False
    url = "https://www.fishbase.se/summary/" + material["fishbase_id"]
    return (
        store.db.execute(
            "SELECT 1 FROM assets WHERE source_id='fishbase_biology' "
            "AND url LIKE ? AND sha256=? LIMIT 1",
            (url + "#extraction=%", sha(material["text"])),
        ).fetchone()
        is not None
    )


def make_plan(store, materials, snapshot, batch_size, max_chars):
    if not 1 <= batch_size <= 20 or not 1000 <= max_chars <= 40000:
        raise ValueError("Packed extraction requires batch size 1..20 and 1000..40000 source chars")
    report = {
        "selected": len(materials),
        "reused": 0,
        "duplicate_materials": 0,
        "deferred_low_relevance": 0,
        "deferred_oversized": 0,
        "pending": 0,
        "materials": [],
    }
    pending, seen = [], set()
    for material in materials:
        key = (material["fishbase_id"], sha(material["text"]))
        if key in seen:
            report["duplicate_materials"] += 1
            continue
        seen.add(key)
        item = {
            "fishbase_id": material["fishbase_id"],
            "scientific_name": material["scientific_name"],
            "text_sha256": key[1],
            "source_chars": len(material["text"]),
        }
        if known_asset(store, material, snapshot):
            status = "reused"
        elif not RELEVANT.search(material["text"].partition(". Biology: ")[2]):
            status = "deferred_low_relevance"
        elif len(material["text"]) > max_chars:
            status = "deferred_oversized"
        else:
            status = "pending"
            pending.append(material)
        report[status] += 1
        report["materials"].append({**item, "status": status})
    packs, current, size = [], [], 0
    for material in pending:
        if current and (len(current) >= batch_size or size + len(material["text"]) > max_chars):
            packs.append(current)
            current, size = [], 0
        current.append(material)
        size += len(material["text"])
    if current:
        packs.append(current)
    report["planned_calls"] = len(packs)
    report["index_rules_activated"] = False
    return packs, report


def save_pack(store, pack, result, model, snapshot, permission_reference, validate_claim):
    if not isinstance(result, dict) or set(result) != {"materials"}:
        raise ValueError("Packed output must contain only materials")
    items = result["materials"]
    if not isinstance(items, list) or len(items) != len(pack):
        raise ValueError("Packed output is missing material results")
    by_id = {}
    for item in items:
        if not isinstance(item, dict) or set(item) != {"material_id", "claims"}:
            raise ValueError("Invalid packed material output")
        identifier = item["material_id"]
        if not isinstance(identifier, str) or identifier in by_id:
            raise ValueError("Duplicate or invalid packed material id")
        by_id[identifier] = item["claims"]
    if set(by_id) != {m["fishbase_id"] for m in pack}:
        raise ValueError("Packed output identifiers do not match the supplied materials")
    results = []
    for material in pack:
        identifier = material["fishbase_id"]
        url = "https://www.fishbase.se/summary/" + identifier
        try:
            claims = by_id[identifier]
            if not isinstance(claims, list) or any(
                c.get("species_id") != "fishbase:" + identifier
                for c in claims
                if isinstance(c, dict)
            ):
                raise ValueError("Packed claim belongs to another species")
            records = list(
                grounded_records(
                    {"claims": claims},
                    material["text"],
                    url,
                    "scientific_publication",
                    "codex-cli:" + model,
                    validate_claim,
                )
            )
            for _, _, claim in records:
                claim["extraction"]["pack_version"] = PACK_VERSION
            source = {
                "id": "fishbase_biology",
                "category": "scientific_publication",
                "url": "https://www.fishbase.se/",
                "rights": "permission",
                "version": snapshot,
                "permission_reference": permission_reference,
                "rights_url": "https://fishbaseapi.readme.io/reference/license",
            }
            asset = url + "#extraction=" + sha("packed|" + model + PROMPT_VERSION + PACK_VERSION)
            count = store.replace_asset(source, asset, material["text"].encode(), records)
            results.append({"fishbase_id": identifier, "status": "completed", "claims": count})
        except (ValueError, KeyError):
            results.append({"fishbase_id": identifier, "status": "validation_failed"})
    return results


def execute_packs(store, packs, report, args, validate_claim, client_factory=CodexClient):
    if not 1 <= args.max_calls <= 100 or not 1 <= args.max_total_tokens <= 2000000:
        raise ValueError("Packed execution requires explicit bounded call and token limits")
    report.update(
        status="planned",
        calls=[],
        token_usage={},
        max_calls=args.max_calls,
        max_total_tokens=args.max_total_tokens,
        usage_limit_policy="stop_between_calls; one CLI call can exceed the token threshold",
    )
    save_progress(args.report, report)
    if not args.execute:
        return report
    for pack in packs:
        if Path(args.stop_file).exists():
            report["status"] = "stopped"
            break
        if len(report["calls"]) >= args.max_calls:
            report["status"] = "call_limit_reached"
            break
        if report["token_usage"].get("total_tokens", 0) >= args.max_total_tokens:
            report["status"] = "token_limit_reached"
            break
        ids = [m["fishbase_id"] for m in pack]
        call = {"material_ids": ids, "status": "in_progress", "started_at": time.time()}
        report["calls"].append(call)
        report["status"] = "running"
        save_progress(args.report, report)
        client = client_factory(
            args.model, args.cli_timeout, prompt=PACK_PROMPT, schema=packed_schema(ids)
        )
        usage = {}
        try:
            result, usage = client.complete(
                json.dumps(
                    {
                        "materials": [
                            {"material_id": m["fishbase_id"], "text": m["text"]} for m in pack
                        ]
                    }
                ),
                8000,
            )
            call["results"] = save_pack(
                store,
                pack,
                result,
                args.model,
                args.snapshot,
                args.permission_reference,
                validate_claim,
            )
            call["status"] = (
                "completed"
                if all(r["status"] == "completed" for r in call["results"])
                else "partial_validation_failure"
            )
        except (ValueError, OSError, KeyError):
            call["status"] = "failed_not_retried"
        usage = getattr(client, "last_usage", usage)
        call["usage"] = usage
        call["elapsed_seconds"] = round(time.time() - call["started_at"], 3)
        for key, value in usage.items():
            report["token_usage"][key] = report["token_usage"].get(key, 0) + value
        save_progress(args.report, report)
        if call["status"] != "completed" or "total_tokens" not in usage:
            report["status"] = "stopped_after_failure_or_unknown_usage"
            break
    else:
        report["status"] = "completed"
    save_progress(args.report, report)
    return report


def _run_packed(store, http, args, validate_claim):
    if not args.permission_reference or not re.fullmatch(r"\d{2}\.\d{2}", args.snapshot):
        raise ValueError("Packed requires a pinned snapshot and confirmed permission")
    target = Path(args.report).resolve()
    if target in {store.path, Path(args.catalog).resolve()} or target.exists():
        raise ValueError("Packed report must be a new file; previous attempts must not be repeated")
    try:
        import pyarrow as pa
        import pyarrow.parquet as pq
    except ImportError:
        raise ValueError("Packed requires requirements-species.txt") from None
    url = f"https://data.source.coop/cboettig/fishbase/fb/v{args.snapshot}/parquet/species.parquet"
    raw = http.get(url, 100 * 1024 * 1024)
    rows = pq.read_table(
        pa.BufferReader(raw), columns=["SpecCode", "Genus", "Species", "Comments"]
    ).to_pylist()
    materials = select_materials(args.catalog, rows, args.limit, args.offset)
    packs, report = make_plan(store, materials, args.snapshot, args.batch_size, args.max_chars)
    report.update(
        schema="fishtactix.packed-extraction/v1",
        snapshot=args.snapshot,
        model=args.model,
        downloaded_body_bytes=len(raw),
        source_archive_sha256=hashlib.sha256(raw).hexdigest(),
        permission_reference=args.permission_reference,
        full_text_persisted=False,
    )
    return execute_packs(store, packs, report, args, validate_claim)


def run_packed(store, http, args, validate_claim):
    lock_path = Path(str(args.report) + ".lock")
    lock_path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    with lock_path.open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise ValueError("Packed report is owned by another running process") from None
        return _run_packed(store, http, args, validate_claim)
