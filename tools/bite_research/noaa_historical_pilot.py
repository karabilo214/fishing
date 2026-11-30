"""Bounded, separate 2022/2023 MRIP pilot; existing 2024 pins remain unchanged."""

from __future__ import annotations

import hashlib
import io
import json
import time
import urllib.error
import urllib.request
import urllib.robotparser
import zipfile
from pathlib import Path

from . import noaa_sessions

BUDGET = 20_000_000
UNPACKED_LIMIT = 200_000_000
INDEX = "https://apps-st.fisheries.noaa.gov/st1/recreational/MRIP_Survey_Data/CSV/"
MAPPING_VERSION = "0.2.0"
TARGETS = {
    "noaa_sp_code:8777020105": "CHANNEL CATFISH",
    "noaa_sp_code:8776010101": "COMMON CARP",
    "noaa_sp_code:8747010201": "ATLANTIC HERRING",
    "noaa_sp_code:8849010108": "EYESTRIPED SURGEONFISH",
    "noaa_sp_code:8849010118": "CONVICT TANG",
}

NAMES = {
    "noaa_sp_code:8777020105": "Ictalurus punctatus",
    "noaa_sp_code:8776010101": "Cyprinus carpio",
    "noaa_sp_code:8747010201": "Clupea harengus",
    "noaa_sp_code:8849010108": "Acanthurus dussumieri",
    "noaa_sp_code:8849010118": "Acanthurus triostegus",
}
ARCHIVE_PINS = {
    2023: "9d57b34b55f96d321b512782b59b4b5e8bb3f3f2373515eb2776545c04b65803",
    2022: "21a1551c95bfc47403198c482444a206257e10cdb23766e8b8a164371b6d5583",
}


def reviewed_candidates(rows):
    """Keep only exact declared targets; preserve unrelated intent as unresolved."""
    result = []
    for row in rows:
        context = row["context"]
        pairs = list(
            zip(context["source_target_codes"], context["source_target_labels"], strict=True)
        )
        if any(code in TARGETS and label != TARGETS[code] for code, label in pairs):
            raise ValueError("Exact target code/label conflict")
        names = {NAMES[code] for code, label in pairs if code in TARGETS and label == TARGETS[code]}
        if not names:
            continue
        row["target_taxa"] = sorted(names)
        context["historical_exact_target_review"] = {
            "version": MAPPING_VERSION,
            "reviewed_taxa": sorted(names),
            "unreviewed_codes": sorted({code for code, _ in pairs if code not in TARGETS}),
            "classification_mask": "typical_profile_not_observed_individual_diet",
            "life_stage": "unknown",
            "juvenile_channel_override": "Explicit <4inch juvenile evidence must override typical mixed profile; no stage inferred from target code.",
            "catch_taxonomy": "Outcomes retain source codes; caught species does not establish intended target.",
        }
        result.append(row)
    return result


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def checked_archive(data, year):
    if year not in (2022, 2023):
        raise ValueError("Pilot year outside approved scope")
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        members = archive.infolist()
        if len(members) > 100 or sum(m.file_size for m in members) > UNPACKED_LIMIT:
            raise ValueError("Unpacked budget exceeded")
        if any(m.flag_bits & 1 for m in members):
            raise ValueError("Encrypted archive")
        for member in members:
            if Path(member.filename).name.lower().startswith(("trip_", "catch_")):
                if (
                    not Path(member.filename)
                    .name.lower()
                    .startswith((f"trip_{year}", f"catch_{year}"))
                ):
                    raise ValueError("Archive year mismatch")
    return data


def summarize(rows):
    selected = {}
    union = set()
    union_interviews = set()
    for code, expected in TARGETS.items():
        cohort = []
        for row in rows:
            pairs = list(
                zip(
                    row["context"]["source_target_codes"],
                    row["context"]["source_target_labels"],
                    strict=True,
                )
            )
            if any(c == code and label != expected for c, label in pairs):
                raise ValueError("Exact target code/label conflict")
            if (code, expected) in pairs:
                cohort.append(row)
        ready = [r for r in cohort if r["rate_ready"]]
        parties = {
            r["context"]["party_cluster_hash"] for r in ready if r["context"]["party_cluster_hash"]
        }
        union.update(parties)
        union_interviews.update(r["unit_key"] for r in ready)
        selected[code] = {
            "expected_label": expected,
            "raw_interviews": len(cohort),
            "ready_interviews": len(ready),
            "ready_party_clusters": len(parties),
            "missing_ready_party": sum(not r["context"]["party_cluster_hash"] for r in ready),
            "whole_interview_zeros": sum(
                r["context"]["individual_unadjusted_total"] == 0 for r in ready
            ),
        }
    return {
        "targets": selected,
        "union_ready_interviews": len(union_interviews),
        "union_ready_party_clusters": len(union),
    }


def load_pilot(root, factory):
    """Offline verify and normalize exact historical years with existing year-aware keys."""
    root = Path(root)
    manifest = json.loads((root / "manifest.json").read_text())
    if manifest.get("status") != "complete" or {a["year"] for a in manifest["archives"]} != {
        2022,
        2023,
    }:
        raise ValueError("Historical pilot is incomplete")
    rows = []
    for asset in manifest["archives"]:
        payload = (root / asset["path"]).read_bytes()
        noaa_sessions.verify(payload, asset)
        if asset["sha256"] != ARCHIVE_PINS.get(asset["year"]):
            raise ValueError("Unreviewed historical archive pin")
        checked_archive(payload, asset["year"])
        year = asset["year"]

        def historical_factory(_source, *args, actual_year=year, **kwargs):
            return factory(f"noaa_mrip{actual_year}", *args, **kwargs)

        batch, _ = noaa_sessions.prepare(payload, historical_factory, year=year)
        rows.extend(batch)
    if len(rows) != len({r["unit_key"] for r in rows}):
        raise ValueError("Historical interview identity collision")
    audit = summarize(rows)
    audit["all_prepared_interviews_before_target_filter"] = len(rows)
    return reviewed_candidates(rows), audit, manifest["archives"]


def collect(root):
    """Two ordinary sequential archive GETs only after literal official index links and HEAD."""
    root = Path(root)
    root.mkdir(parents=True, exist_ok=True)
    if (root / "manifest.json").exists():
        return json.loads((root / "manifest.json").read_text())
    if any(root.iterdir()):
        raise ValueError("Nonempty incomplete job; no reset or automatic retry")
    opener = urllib.request.build_opener(NoRedirect)
    spent = 0
    requests = []
    rp = None

    def request(url, method="GET", cap=BUDGET):
        nonlocal spent
        if url not in {
            INDEX,
            "https://apps-st.fisheries.noaa.gov/robots.txt",
            INDEX + "ps_2022_csv.zip",
            INDEX + "ps_2023_csv.zip",
        }:
            raise ValueError("URL outside literal approved scope")
        time.sleep(1)
        req = urllib.request.Request(  # noqa: S310 - literal HTTPS allowlist checked above.
            url, method=method, headers={"User-Agent": "FishTactix bounded public-use research"}
        )
        with opener.open(req, timeout=30) as response:
            info = {
                "url": url,
                "method": method,
                "status": response.status,
                "content_length": response.headers.get("Content-Length"),
            }
            requests.append(info)
            if method == "HEAD":
                return b"", info
            output = bytearray()
            while True:
                remaining = min(cap - len(output), BUDGET - spent)
                if remaining <= 0:
                    raise ValueError("Wire budget exhausted before EOF")
                chunk = response.read(min(65536, remaining))
                if not chunk:
                    break
                output.extend(chunk)
                spent += len(chunk)
            info["bytes"] = len(output)
            return bytes(output), info

    manifest = {
        "source_id": "noaa_mrip_historical_pilot",
        "wire_budget_bytes": BUDGET,
        "archives": [],
        "requests": requests,
        "product_export_enabled": False,
        "quota_added": 0,
    }
    try:
        # robots404 means unavailable, not a bypass; explicit access denials stop the job.
        try:
            robots, _ = request("https://apps-st.fisheries.noaa.gov/robots.txt", cap=100000)

            rp = urllib.robotparser.RobotFileParser()
            rp.parse(robots.decode("utf-8", errors="replace").splitlines())
            if not rp.can_fetch("FishTactix", INDEX):
                raise ValueError("Robots disallows source directory")
            (root / "robots.txt").write_bytes(robots)
        except urllib.error.HTTPError as error:
            if error.code != 404:
                raise
            requests.append({"url": "https://apps-st.fisheries.noaa.gov/robots.txt", "status": 404})
        index, _ = request(INDEX, cap=100000)
        (root / "index.html").write_bytes(index)
        for year in (2023, 2022):
            name = f"ps_{year}_csv.zip"
            if f'href="{name}"'.encode() not in index:
                raise ValueError("Literal official archive link absent")
            url = INDEX + name
            if rp is not None and not rp.can_fetch("FishTactix", url):
                raise ValueError("Robots disallows archive")
            _, head = request(url, "HEAD")
            length = head["content_length"]
            if length is not None and int(length) > BUDGET - spent:
                raise ValueError("Content length exceeds remaining wire cap")
            payload, _ = request(url)
            checked_archive(payload, year)
            (root / name).write_bytes(payload)
            manifest["archives"].append(
                {
                    "path": name,
                    "year": year,
                    "url": url,
                    "bytes": len(payload),
                    "sha256": hashlib.sha256(payload).hexdigest(),
                }
            )
        manifest["status"] = "complete"
    except Exception as error:
        manifest.update(status="halted", error_type=type(error).__name__)
        if isinstance(error, urllib.error.HTTPError):
            manifest["http_status"] = error.code
        raise
    finally:
        manifest["wire_body_bytes"] = spent
        (root / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    return manifest
