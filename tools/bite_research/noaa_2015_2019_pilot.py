"""One combined published NOAA archive: bounded metadata and offline year partitions."""

from __future__ import annotations

import hashlib
import json
import re
import stat
import struct
import time
import urllib.request
import zipfile
from pathlib import Path

from .noaa_recent_pilot import NoRedirect

URL = (
    "https://apps-st.fisheries.noaa.gov/st1/recreational/MRIP_Survey_Data/CSV/ps_2015_2019_csv.zip"
)
COMPRESSED_CAP = 40_000_000
UNPACKED_CAP = 800_000_000
MEMBER_CAP = 1000
SUFFIX_CAP = 65_557
EXPECTED_BYTES = 39_265_836


def central_directory(suffix, total_bytes):
    if len(suffix) > SUFFIX_CAP or total_bytes > COMPRESSED_CAP:
        raise ValueError("Metadata or archive byte budget")
    eocd = suffix.rfind(b"PK\x05\x06")
    if eocd < 0 or eocd + 22 > len(suffix):
        raise ValueError("EOCD absent")
    signature, disk, cd_disk, disk_count, count, cd_size, cd_offset, comment = struct.unpack(
        "<4s4H2LH", suffix[eocd : eocd + 22]
    )
    if eocd + 22 + comment != len(suffix):
        raise ValueError("EOCD comment/truncation mismatch")
    if disk or cd_disk or disk_count != count:
        raise ValueError("Multidisk ZIP unsupported")
    if count == 65535 or cd_size == 0xFFFFFFFF or cd_offset == 0xFFFFFFFF:
        raise ValueError("ZIP64 requires separate review")
    if count > MEMBER_CAP:
        raise ValueError("Member cap")
    begin = cd_offset - (total_bytes - len(suffix))
    end = begin + cd_size
    if begin < 0 or end > eocd:
        raise ValueError("Central directory outside allowed suffix")
    members = []
    position = begin
    names = set()
    while position < end:
        if position + 46 > end:
            raise ValueError("Truncated CD entry")
        fields = struct.unpack("<4s6H3I5H2I", suffix[position : position + 46])
        if fields[0] != b"PK\x01\x02":
            raise ValueError("Unknown central-directory record")
        flags, method = fields[3], fields[4]
        compressed, unpacked = fields[8], fields[9]
        name_len, extra_len, comment_len = fields[10:13]
        external, local = fields[15:17]
        next_position = position + 46 + name_len + extra_len + comment_len
        if next_position > end:
            raise ValueError("Entry length exceeds directory")
        name = suffix[position + 46 : position + 46 + name_len].decode(
            "utf8" if flags & 0x800 else "cp437", errors="strict"
        )
        path = Path(name)
        if path.is_absolute() or ".." in path.parts or "\\" in name or name in names:
            raise ValueError("Unsafe or duplicate member")
        if flags & 1 or method not in (0, 8) or stat.S_ISLNK(external >> 16):
            raise ValueError("Unsupported encrypted/compressed/link member")
        if local >= cd_offset or compressed == 0xFFFFFFFF or unpacked == 0xFFFFFFFF:
            raise ValueError("Invalid local offset or ZIP64 sizes")
        names.add(name)
        members.append(
            {
                "name": name,
                "compressed_bytes": compressed,
                "unpacked_bytes": unpacked,
                "method": method,
                "crc32": fields[7],
            }
        )
        position = next_position
    if len(members) != count or position != end:
        raise ValueError("Directory count/size mismatch")
    unpacked = sum(m["unpacked_bytes"] for m in members)
    if unpacked > UNPACKED_CAP:
        raise ValueError("Unpacked aggregate exceeds cap")
    return {
        "safe": True,
        "members": members,
        "member_count": count,
        "unpacked_bytes": unpacked,
        "central_directory_offset": cd_offset,
        "central_directory_bytes": cd_size,
    }


def probe(job):
    job = Path(job)
    ledger_path = job / "ledger.json"
    if ledger_path.exists():
        raise ValueError("Existing metadata job not reset or retried")
    job.mkdir(parents=True, exist_ok=True)
    ledger = {
        "status": "range_started",
        "url": URL,
        "metadata_body_bytes": 0,
        "archive_get_attempts": 0,
        "archive_body_bytes": 0,
        "requests": [
            {
                "method": "GET",
                "purpose": "central_directory_suffix",
                "range": f"bytes=-{SUFFIX_CAP}",
                "url": URL,
            }
        ],
    }

    def save():
        ledger_path.write_text(json.dumps(ledger, indent=2) + "\n")

    save()
    time.sleep(1)
    try:
        with urllib.request.build_opener(NoRedirect).open(
            urllib.request.Request(URL, headers={"Range": f"bytes=-{SUFFIX_CAP}"}),  # noqa: S310 - fixed published HTTPS URL
            timeout=30,
        ) as response:
            ledger["requests"][-1]["status"] = response.status
            ledger["requests"][-1]["content_range"] = response.headers.get("Content-Range")
            data = bytearray()
            while len(data) < SUFFIX_CAP:
                chunk = response.read(min(16384, SUFFIX_CAP - len(data)))
                if not chunk:
                    break
                data.extend(chunk)
                ledger["metadata_body_bytes"] += len(chunk)
            (job / "central-directory-suffix.bin").write_bytes(data)
            ledger["range_sha256"] = hashlib.sha256(data).hexdigest()
            if response.status != 206:
                raise ValueError("Server ignored Range; stopped at suffix cap")
            match = re.fullmatch(
                r"bytes (\d+)-(\d+)/(\d+)", response.headers.get("Content-Range", "")
            )
            if not match:
                raise ValueError("Content-Range absent/invalid")
            start, end, total = map(int, match.groups())
            if (
                total != EXPECTED_BYTES
                or end != total - 1
                or len(data) != end - start + 1
                or start != max(0, total - SUFFIX_CAP)
            ):
                raise ValueError("Range boundaries differ from HEAD")
            ledger["directory"] = central_directory(bytes(data), total)
            ledger["status"] = "safe_metadata_complete"
    except Exception as error:
        ledger.update(status="stopped", error_type=type(error).__name__, error=str(error))
        save()
        raise
    save()
    return ledger


def collect(job, plan_path, *, root=None):
    job = Path(job)
    plan_bytes = Path(plan_path).read_bytes()
    plan = json.loads(plan_bytes)
    root = Path(root) if root is not None else Path(__file__).resolve().parents[2]
    for pin in plan["pins"]:
        relative = Path(pin["path"])
        if relative.is_absolute() or ".." in relative.parts:
            raise ValueError("Unsafe frozen evidence path")
        if hashlib.sha256((root / relative).read_bytes()).hexdigest() != pin["sha256"]:
            raise ValueError("Frozen pre-download evidence changed")
    if set(plan["targets"]) != {"noaa_sp_code:8777020102", "noaa_sp_code:8835430201"}:
        raise ValueError("Unapproved target selection")
    ledger_path = job / "ledger.json"
    ledger = json.loads(ledger_path.read_text())
    if ledger["status"] != "safe_metadata_complete" or ledger["archive_get_attempts"] != 0:
        raise ValueError("Job already attempted or metadata unsafe")
    if (
        plan["url"] != URL
        or plan["range_sha256"] != ledger["range_sha256"]
        or not ledger["directory"]["safe"]
    ):
        raise ValueError("Frozen plan or range differs")
    if (
        hashlib.sha256((job / "central-directory-suffix.bin").read_bytes()).hexdigest()
        != plan["range_sha256"]
    ):
        raise ValueError("Range payload changed")
    ledger.update(
        status="archive_started",
        archive_get_attempts=1,
        plan_sha256=hashlib.sha256(plan_bytes).hexdigest(),
    )

    def save():
        ledger_path.write_text(json.dumps(ledger, indent=2) + "\n")

    save()
    partial = job / "ps_2015_2019_csv.zip.partial"
    time.sleep(1)
    try:
        with urllib.request.build_opener(NoRedirect).open(URL, timeout=45) as response:
            ledger["requests"].append(
                {
                    "method": "GET",
                    "url": URL,
                    "purpose": "one_combined_archive",
                    "status": response.status,
                }
            )
            if response.status != 200 or response.headers.get("Content-Length") != str(
                EXPECTED_BYTES
            ):
                raise ValueError("Archive HEAD/GET header changed")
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
                raise ValueError("Incomplete/oversized archive")
        with partial.open("rb") as raw:
            raw.seek(-ledger["metadata_body_bytes"], 2)
            if (
                hashlib.sha256(raw.read(ledger["metadata_body_bytes"])).hexdigest()
                != plan["range_sha256"]
            ):
                raise ValueError("Full archive tail differs from frozen Range metadata")
        with zipfile.ZipFile(partial) as archive:
            members = archive.infolist()
            actual = [
                {
                    "name": m.filename,
                    "compressed_bytes": m.compress_size,
                    "unpacked_bytes": m.file_size,
                    "method": m.compress_type,
                    "crc32": m.CRC,
                }
                for m in members
            ]
            if actual != ledger["directory"]["members"]:
                raise ValueError("Actual archive differs from bounded CD")
            if len(members) > MEMBER_CAP or sum(m.file_size for m in members) > UNPACKED_CAP:
                raise ValueError("Actual archive cap exceeded")
        final = job / "ps_2015_2019_csv.zip"
        partial.rename(final)
        ledger.update(
            status="archive_complete",
            archive_sha256=hashlib.sha256(final.read_bytes()).hexdigest(),
            archive_path=final.name,
        )
    except Exception as error:
        ledger.update(status="stopped", error_type=type(error).__name__, error=str(error))
        save()
        raise
    save()
    return ledger
