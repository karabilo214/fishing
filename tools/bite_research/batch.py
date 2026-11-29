"""Bounded, resumable single-source extraction; progress never contains source full text."""

import fcntl
import hashlib
import json
import os
import re
import sqlite3
import tempfile
import time
from contextlib import closing
from pathlib import Path
from types import SimpleNamespace

if __package__:
    from .extractor import PROMPT_VERSION, ArticleText, CodexClient, extract_claims, sanitize
else:
    from extractor import PROMPT_VERSION, ArticleText, CodexClient, extract_claims, sanitize


def save_progress(path, report):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as stream:
        temporary = Path(stream.name)
        json.dump(report, stream, ensure_ascii=False, indent=2, allow_nan=False)
    os.replace(temporary, path)


def select_materials(catalog_path, rows, limit, offset):
    if not 1 <= limit <= 1000 or not 0 <= offset <= 50000:
        raise ValueError("Batch requires limit 1..1000 and offset 0..50000")
    catalog_path = Path(catalog_path).resolve()
    if not catalog_path.is_file():
        raise ValueError("Batch species catalog does not exist")
    by_id = {str(row["SpecCode"]): row for row in rows}
    selected = []
    with closing(sqlite3.connect(catalog_path.as_uri() + "?mode=ro", uri=True)) as db:
        for (payload,) in db.execute("SELECT payload FROM species ORDER BY scientific_name"):
            species = json.loads(payload)
            if species.get("extinct") is True:
                continue
            fishbase = [r for r in species["source_records"] if r["provider"] == "fishbase"]
            if len(fishbase) != 1:
                continue
            identifier = fishbase[0]["taxon_id"].split(":")[-1]
            row = by_id.get(identifier)
            if not row or not isinstance(row.get("Comments"), str) or not row["Comments"].strip():
                continue
            name = str(row.get("Genus", "")) + " " + str(row.get("Species", ""))
            if name != species["scientific_name"]:
                raise ValueError("Batch snapshot does not match catalog species identity")
            parser = ArticleText()
            parser.feed("<article>" + row["Comments"] + "</article>")
            text = sanitize(
                "Scientific name: "
                + name
                + ". Taxonomic identifier: fishbase:"
                + identifier
                + ". Biology: "
                + " ".join(parser.parts)
            )
            selected.append(
                {
                    "species_id": species["id"],
                    "scientific_name": name,
                    "fishbase_id": identifier,
                    "text": text,
                }
            )
    return selected[offset : offset + limit]


def run_materials(store, http, materials, args, validate_claim, client=None):
    progress_path = Path(args.progress).resolve()
    if progress_path in {store.path, Path(args.catalog).resolve()}:
        raise ValueError("Batch progress cannot overwrite a database")
    settings = {
        "model": args.model,
        "snapshot": args.snapshot,
        "offset": args.offset,
        "limit": args.limit,
        "source": "fishbase",
        "prompt_version": PROMPT_VERSION,
        "db": str(store.path),
    }
    fingerprint = hashlib.sha256(
        json.dumps(
            {
                "settings": settings,
                "materials": [
                    (m["fishbase_id"], hashlib.sha256(m["text"].encode()).hexdigest())
                    for m in materials
                ],
            },
            sort_keys=True,
        ).encode()
    ).hexdigest()
    report = {
        "schema": "fishtactix.extraction-batch/v1",
        "pid": os.getpid(),
        "fingerprint": fingerprint,
        "settings": settings,
        "status": "running",
        "target": len(materials),
        "requested": args.limit,
        "downloaded_source_body_bytes": args.downloaded_bytes,
        "traffic_scope": "source response body only; excludes Codex network traffic",
        "results": [],
        "token_usage": {},
        "started_at": time.time(),
        "source_archive_sha256": getattr(args, "archive_sha256", None),
    }
    if progress_path.exists():
        old = json.loads(progress_path.read_text())
        if old.get("fingerprint") != fingerprint:
            raise ValueError(
                "Batch progress belongs to different inputs; choose another progress file"
            )
        report.update(
            results=old["results"],
            started_at=old["started_at"],
            token_usage=old.get("token_usage", {}),
            downloaded_source_body_bytes=old.get("downloaded_source_body_bytes", 0)
            + args.downloaded_bytes,
        )
        for result in report["results"]:
            if result["status"] == "in_progress":
                result["status"] = "interrupted_not_retried"
    done = {r["fishbase_id"] for r in report["results"]}
    client = client or CodexClient(args.model, args.cli_timeout)
    consecutive_failures = 0
    with tempfile.TemporaryDirectory(prefix="fishtactix-batch-") as directory:
        root = Path(directory)
        source_path, text_path = root / "source.json", root / "excerpt.txt"
        for material in materials:
            if material["fishbase_id"] in done:
                continue
            if Path(args.stop_file).exists():
                report["status"] = "stopped"
                break
            report["current_species"] = material["scientific_name"]
            report["updated_at"] = time.time()
            save_progress(progress_path, report)
            source_url = "https://www.fishbase.se/summary/" + material["fishbase_id"]
            source = {
                "id": "fishbase_biology",
                "category": "scientific_publication",
                "url": "https://www.fishbase.se/",
                "rights": "permission",
                "version": args.snapshot,
                "permission_reference": args.permission_reference,
                "rights_url": "https://fishbaseapi.readme.io/reference/license",
            }
            source_path.write_text(json.dumps(source))
            extract_args = SimpleNamespace(
                source=source_path,
                url=None,
                input=text_path,
                encoding="utf-8",
                max_chars=20000,
                max_output_tokens=8000,
                provider="codex-cli",
                model=args.model,
                api_base=None,
                cli_timeout=args.cli_timeout,
                source_locator=source_url,
            )
            text_path.write_text(material["text"])
            result = {
                key: material[key] for key in ("species_id", "scientific_name", "fishbase_id")
            }
            result["status"] = "in_progress"
            report["results"].append(result)
            save_progress(progress_path, report)
            started = time.monotonic()
            client.last_usage = {}
            try:
                output = extract_claims(store, http, extract_args, validate_claim, client)
                result.update(status="completed", claims=output["claims"], cached=output["cached"])
                consecutive_failures = 0
            except (ValueError, OSError, KeyError):
                # No automatic retry; this attempt may have consumed the account's quota.
                result.update(status="failed", error="extraction_or_validation_failed")
                consecutive_failures += 1
            result["elapsed_seconds"] = round(time.monotonic() - started, 3)
            result["usage"] = getattr(client, "last_usage", {})
            for key, value in result["usage"].items():
                report["token_usage"][key] = report["token_usage"].get(key, 0) + value
            report["processed"] = len(report["results"])
            report["updated_at"] = time.time()
            if consecutive_failures >= 3:
                report["status"] = "blocked_after_three_failures"
            save_progress(progress_path, report)
            if consecutive_failures >= 3:
                break
        else:
            report["status"] = "completed" if len(materials) == args.limit else "source_exhausted"
    report.pop("current_species", None)
    report["updated_at"] = time.time()
    save_progress(progress_path, report)
    return {key: report[key] for key in ("status", "target", "token_usage")}


def _run_fishbase_batch(store, http, args, validate_claim):
    if not re.fullmatch(r"\d{2}\.\d{2}", args.snapshot):
        raise ValueError("Invalid FishBase snapshot version")
    if not args.permission_reference:
        raise ValueError("Batch FishBase permission must be confirmed")
    try:
        import pyarrow as pa
        import pyarrow.parquet as pq
    except ImportError:
        raise ValueError("Batch requires requirements-species.txt") from None
    url = f"https://data.source.coop/cboettig/fishbase/fb/v{args.snapshot}/parquet/species.parquet"
    raw = http.get(url, 100 * 1024 * 1024)
    args.downloaded_bytes = len(raw)
    rows = pq.read_table(
        pa.BufferReader(raw), columns=["SpecCode", "Genus", "Species", "Comments"]
    ).to_pylist()
    args.archive_sha256 = hashlib.sha256(raw).hexdigest()
    materials = select_materials(args.catalog, rows, args.limit, args.offset)
    return run_materials(store, http, materials, args, validate_claim)


def run_fishbase_batch(store, http, args, validate_claim):
    lock_path = Path(str(args.progress) + ".lock")
    lock_path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    with lock_path.open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise ValueError("Batch progress is already owned by a running process") from None
        return _run_fishbase_batch(store, http, args, validate_claim)
