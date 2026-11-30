"""Metadata-only proposal for one literal published older NOAA combined archive."""

from __future__ import annotations

import hashlib
import json
import re
import stat
import struct
import time
import urllib.error
import urllib.request
from pathlib import Path
from urllib.parse import urljoin, urlparse

from .noaa_recent_pilot import NoRedirect

SUFFIX_CAP = 65_557
METADATA_CAP = 200_000
MEMBER_CAP = 1000
INDEX_URL = "https://apps-st.fisheries.noaa.gov/st1/recreational/MRIP_Survey_Data/CSV/"
INDEX_SHA = "eb651debd9c7e237f86c9d7bd27e25aa80587f8084181af7cd9f0da0abe3256f"


def inspect_directory(suffix, total_bytes):
    if len(suffix) > SUFFIX_CAP:
        raise ValueError("Metadata suffix byte budget")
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

    return {
        "safe": True,
        "members": members,
        "member_count": count,
        "unpacked_bytes": unpacked,
        "central_directory_offset": cd_offset,
        "central_directory_bytes": cd_size,
    }


def published_next(index_bytes):
    if hashlib.sha256(index_bytes).hexdigest() != INDEX_SHA:
        raise ValueError("Cached published index changed")
    links = []
    for match in re.finditer(rb'href="(ps_(\d{4})_(\d{4})_csv\.zip)"', index_bytes):
        if int(match[3]) < 2015:
            links.append((int(match[3]), int(match[2]), match[1].decode("ascii")))
    if not links:
        raise ValueError("No published older combined link")
    end, start, name = max(links)
    url = urljoin(INDEX_URL, name)
    parsed = urlparse(url)
    if parsed.scheme != "https" or parsed.hostname != "apps-st.fisheries.noaa.gov" or parsed.query:
        raise ValueError("Unexpected published URL origin")
    return {"url": url, "start_year": start, "end_year": end, "literal_href": name}


def inspect(root, job):
    root = Path(root)
    job = Path(job)
    ledger_path = job / "ledger.json"
    if ledger_path.exists():
        raise ValueError("Metadata job not reset or retried")
    job.mkdir(parents=True, exist_ok=True)
    index = root / "research-data/noaa-historical-pilot-20261130/index.html"
    candidate = published_next(index.read_bytes())
    ledger = {
        "status": "head_started",
        "candidate": candidate,
        "requests": [],
        "metadata_body_bytes": 0,
        "archive_GETs": 0,
        "metadata_cap": METADATA_CAP,
    }

    def save():
        ledger_path.write_text(json.dumps(ledger, indent=2) + "\n")

    opener = urllib.request.build_opener(NoRedirect)
    try:
        time.sleep(1)
        ledger["requests"].append({"method": "HEAD", "url": candidate["url"]})
        save()
        request = urllib.request.Request(candidate["url"], method="HEAD")  # noqa: S310 - validated published HTTPS origin
        with opener.open(request, timeout=25) as response:
            if response.status != 200:
                raise ValueError("Unexpected HEAD status")
            size = int(response.headers["Content-Length"])
            ledger["head"] = {
                "status": response.status,
                "compressed_bytes": size,
                "accept_ranges": response.headers.get("Accept-Ranges"),
                "last_modified": response.headers.get("Last-Modified"),
                "content_type": response.headers.get("Content-Type"),
            }
        if ledger["head"]["accept_ranges"] != "bytes":
            raise ValueError("Range support not advertised; no GET attempted")
        time.sleep(1)
        ledger["requests"].append(
            {
                "method": "GET",
                "purpose": "bounded_central_directory_suffix_only",
                "url": candidate["url"],
                "range": f"bytes=-{SUFFIX_CAP}",
            }
        )
        save()
        request = urllib.request.Request(  # noqa: S310 - validated published HTTPS origin
            candidate["url"], headers={"Range": f"bytes=-{SUFFIX_CAP}"}
        )
        with opener.open(request, timeout=25) as response:
            data = bytearray()
            while len(data) < SUFFIX_CAP:
                chunk = response.read(min(16384, SUFFIX_CAP - len(data)))
                if not chunk:
                    break
                data.extend(chunk)
                ledger["metadata_body_bytes"] += len(chunk)
            (job / "central-directory-suffix.bin").write_bytes(data)
            ledger["suffix_sha256"] = hashlib.sha256(data).hexdigest()
            ledger["requests"][-1]["status"] = response.status
            ledger["requests"][-1]["content_range"] = response.headers.get("Content-Range")
            if response.status != 206:
                raise ValueError("Server ignored Range; stopped at suffixcap")
            match = re.fullmatch(
                r"bytes (\d+)-(\d+)/(\d+)", response.headers.get("Content-Range", "")
            )
            if not match:
                raise ValueError("Content-Range invalid")
            start, end, total = map(int, match.groups())
            if (
                total != size
                or end != size - 1
                or start != max(0, size - SUFFIX_CAP)
                or len(data) != end - start + 1
            ):
                raise ValueError("Range/HEAD/body mismatch")
            if ledger["metadata_body_bytes"] > METADATA_CAP:
                raise ValueError("Metadata budget")
            ledger["directory"] = inspect_directory(bytes(data), size)
        ledger["status"] = "metadata_complete_NO_ARCHIVE_DOWNLOAD_AUTHORIZED"
    except Exception as error:
        ledger.update(status="stopped", error_type=type(error).__name__, error=str(error))
        save()
        raise
    save()
    return ledger
