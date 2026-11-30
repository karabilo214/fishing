"""One approved older combined archive, using pinned metadata without extra HTTP."""

from __future__ import annotations

import hashlib
import json
import time
import urllib.request
import zipfile
from pathlib import Path

from .noaa_recent_pilot import NoRedirect

URL = (
    "https://apps-st.fisheries.noaa.gov/st1/recreational/MRIP_Survey_Data/CSV/ps_2010_2014_csv.zip"
)
EXPECTED_BYTES = 39_838_152
COMPRESSED_CAP = 40_000_000
UNPACKED_CAP = 800_000_000
MEMBER_CAP = 1000
TARGET_CODES = {
    "noaa_sp_code:8777020102",
    "noaa_sp_code:8835430201",
    "noaa_sp_code:8777020105",
    "noaa_sp_code:8776010101",
    "noaa_sp_code:8836010101",
    "noaa_sp_code:8836010102",
}


def collect(root, job, plan_path):
    root = Path(root)
    job = Path(job)
    plan_bytes = Path(plan_path).read_bytes()
    plan = json.loads(plan_bytes)
    if (job / "ledger.json").exists():
        raise ValueError("Archive job never reset or retried")
    if plan["url"] != URL or set(plan["targets"]) != TARGET_CODES:
        raise ValueError("Unapproved archive or targets")
    for pin in plan["pins"]:
        path = Path(pin["path"])
        if path.is_absolute() or ".." in path.parts:
            raise ValueError("Unsafe evidence pin")
        if hashlib.sha256((root / path).read_bytes()).hexdigest() != pin["sha256"]:
            raise ValueError("Frozen input changed before GET")
    profiles = json.loads((root / "tools/bite_research/feeding_profiles.json").read_text())[
        "profiles"
    ]
    mappings = json.loads((root / "tools/bite_research/noaa_target_review.json").read_text())[
        "mappings"
    ]
    for collection, key, pins in [
        (profiles, "scientific_name", plan["semantic_profile_pins"]),
        (mappings, "source_code", plan["semantic_mapping_pins"]),
    ]:
        for pin in pins:
            matches = [entry for entry in collection if entry[key] == pin[key]]
            if (
                len(matches) != 1
                or hashlib.sha256(
                    json.dumps(matches[0], sort_keys=True, ensure_ascii=False).encode()
                ).hexdigest()
                != pin["entry_sha256"]
            ):
                raise ValueError("Selected semantic profile or identity changed before GET")
    receipt = json.loads((root / plan["metadata_ledger_path"]).read_text())
    if (
        receipt["status"] != "metadata_complete_NO_ARCHIVE_DOWNLOAD_AUTHORIZED"
        or receipt["head"]["compressed_bytes"] != EXPECTED_BYTES
    ):
        raise ValueError("Verified HEAD receipt differs")
    directory = receipt["directory"]
    if (
        not directory["safe"]
        or directory["member_count"] > MEMBER_CAP
        or directory["unpacked_bytes"] > UNPACKED_CAP
    ):
        raise ValueError("CD budgets")
    job.mkdir(parents=True, exist_ok=True)
    ledger = {
        "status": "archive_started",
        "url": URL,
        "archive_get_attempts": 1,
        "archive_body_bytes": 0,
        "metadata_new_body_bytes": 0,
        "reused_suffix_bytes": receipt["metadata_body_bytes"],
        "reused_suffix_sha256": receipt["suffix_sha256"],
        "plan_sha256": hashlib.sha256(plan_bytes).hexdigest(),
        "requests": [{"method": "GET", "purpose": "one_original_combined_archive", "url": URL}],
    }

    def save():
        (job / "ledger.json").write_text(json.dumps(ledger, indent=2) + "\n")

    save()
    time.sleep(1)
    partial = job / "ps_2010_2014_csv.zip.partial"
    try:
        with urllib.request.build_opener(NoRedirect).open(URL, timeout=45) as response:
            ledger["requests"][-1]["status"] = response.status
            if response.status != 200 or response.headers.get("Content-Length") != str(
                EXPECTED_BYTES
            ):
                raise ValueError("Archive GET differs from verified HEAD")
            with partial.open("wb") as output:
                while ledger["archive_body_bytes"] < EXPECTED_BYTES:
                    chunk = response.read(min(65536, EXPECTED_BYTES - ledger["archive_body_bytes"]))
                    if not chunk:
                        break
                    output.write(chunk)
                    ledger["archive_body_bytes"] += len(chunk)
            if (
                ledger["archive_body_bytes"] != EXPECTED_BYTES
                or ledger["archive_body_bytes"] > COMPRESSED_CAP
            ):
                raise ValueError("Incomplete or oversized archive")
        with partial.open("rb") as file:
            file.seek(-receipt["metadata_body_bytes"], 2)
            if (
                hashlib.sha256(file.read(receipt["metadata_body_bytes"])).hexdigest()
                != receipt["suffix_sha256"]
            ):
                raise ValueError("Actual archive tail differs from metadata")
        with zipfile.ZipFile(partial) as source:
            infos = source.infolist()
            actual = [
                {
                    "name": m.filename,
                    "compressed_bytes": m.compress_size,
                    "unpacked_bytes": m.file_size,
                    "method": m.compress_type,
                    "crc32": m.CRC,
                }
                for m in infos
            ]
            if (
                actual != directory["members"]
                or len(infos) > MEMBER_CAP
                or sum(m.file_size for m in infos) > UNPACKED_CAP
            ):
                raise ValueError("Actual archive differs from metadata budgets")
        final = job / "ps_2010_2014_csv.zip"
        partial.rename(final)
        ledger.update(
            status="archive_complete",
            archive_path=final.name,
            archive_sha256=hashlib.sha256(final.read_bytes()).hexdigest(),
            member_count=len(infos),
            unpacked_bytes=sum(m.file_size for m in infos),
        )
    except Exception as error:
        ledger.update(status="stopped", error_type=type(error).__name__, error=str(error))
        save()
        raise
    save()
    return ledger
