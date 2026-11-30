"""Separate bounded MRIP job with conservative observed-record provenance masks."""

from __future__ import annotations

import hashlib
import io
import json
import time
import urllib.error
import urllib.request
import urllib.robotparser
import zipfile
from collections import Counter
from pathlib import Path

from . import noaa_sessions

ROOT_URL = "https://apps-st.fisheries.noaa.gov/st1/recreational/MRIP_Survey_Data/CSV/"
TARGETS = {
    "noaa_sp_code:8850030302": ("ATLANTIC MACKEREL", "Scomber scombrus"),
    "noaa_sp_code:8836010101": ("STRIPED MULLET", "Mugil cephalus"),
    "noaa_sp_code:8836010102": ("WHITE MULLET", "Mugil curema"),
    "noaa_sp_code:8777020105": ("CHANNEL CATFISH", "Ictalurus punctatus"),
    "noaa_sp_code:8776010101": ("COMMON CARP", "Cyprinus carpio"),
    "noaa_sp_code:8747010201": ("ATLANTIC HERRING", "Clupea harengus"),
    "noaa_sp_code:8849010108": ("EYESTRIPED SURGEONFISH", "Acanthurus dussumieri"),
    "noaa_sp_code:8849010118": ("CONVICT TANG", "Acanthurus triostegus"),
}
YEARS = (2025, 2021, 2020)
EXPECTED_BYTES = {2025: 8820988, 2021: 9171979, 2020: 9993329}
WIRE_CAP = 30_000_000
UNPACKED_CAP = 200_000_000
SNAPSHOT = Path(__file__).with_name("noaa_recent_pilot_snapshot_20261130.json")
READ_ME = Path(__file__).resolve().parents[2] / "research-data/noaa-20261130/readme.pdf"
READ_ME_SHA = "1c724309c2cd2e7a49c79dd610f6e1c11bd1ae07ad0ceb79aeddae8ae1971bfb"
CORE_FIELDS = {"id_code", "year", "wave", "month", "st", "hrsf", "prim1", "prim2"}
PROTOCOL_FIELDS = {
    "imp_rec",
    "gear",
    "celltype",
    "add_hrs",
    "catch",
    "sep_fish",
    "cntrbtrs",
    "prt_code",
}


class HaltCollection(ValueError):
    """No automatic retry or budget reset after an uncertain acquisition."""


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def sha(payload):
    return hashlib.sha256(payload).hexdigest()


def imp_status(value, present):
    if not present:
        return "unknown_absent_column"
    if value == "0":
        return "observed_explicit_zero"
    if value == "1":
        return "imputed"
    if value is None or str(value).strip() == "":
        return "unknown_blank"
    if value == ".":
        return "unknown_missing_sentinel"
    return "unknown_other"


def original_year(identifier):
    identifier = str(identifier or "")
    if len(identifier) != 16 or not identifier.isdigit():
        return None
    return int(identifier[5:9])


def stream_body(response, output, limit, charge):
    """Never request an overflow probe byte; an exhausted unknown-length stream halts."""
    used = 0
    while used < limit:
        chunk = response.read(min(65536, limit - used))
        if not chunk:
            return used
        if len(chunk) > limit - used:
            raise HaltCollection("Transport returned more than requested")
        output.write(chunk)
        used += len(chunk)
        charge(len(chunk))
    return used


def collect(root, *, opener=None):
    root = Path(root)
    root.mkdir(parents=True, exist_ok=True)
    state_path = root / "state.json"
    if state_path.exists():
        state = json.loads(state_path.read_text())
        if state.get("status") == "complete":
            for asset in state["archives"]:
                noaa_sessions.verify((root / asset["path"]).read_bytes(), asset)
            return state
        raise HaltCollection("Existing unfinished/halted job; no automatic network resume")
    if any(root.iterdir()):
        raise HaltCollection("Nonempty job without state; no reset")
    state = {
        "status": "collecting",
        "wire_body_bytes": 0,
        "wire_cap_bytes": WIRE_CAP,
        "archive_gets": 0,
        "archives": [],
        "metadata": [],
        "requests": [],
    }

    def save():
        state_path.write_text(json.dumps(state, indent=2) + "\n")

    save()
    opener = opener or urllib.request.build_opener(NoRedirect)
    robot_url = "https://apps-st.fisheries.noaa.gov/robots.txt"
    allowed = {robot_url, *(ROOT_URL + f"ps_{y}_csv.zip" for y in YEARS)}

    def request(url, method):
        if url not in allowed:
            raise HaltCollection("URL outside literal approved scope")
        time.sleep(1)
        # Only literal HTTPS allowlisted URLs reach the transport.
        req = urllib.request.Request(  # noqa: S310 - literal HTTPS allowlist above.
            url, method=method, headers={"User-Agent": "FishTactix bounded public-use research"}
        )
        response = opener.open(req, timeout=30)
        state["requests"].append({"url": url, "method": method, "status": response.status})
        save()
        return response

    def charge(size):
        state["wire_body_bytes"] += size
        if state["wire_body_bytes"] > WIRE_CAP:
            raise HaltCollection("Wire cap exceeded")
        save()

    try:
        robots = None
        try:
            with request(robot_url, "GET") as response:
                output = io.BytesIO()
                size = stream_body(
                    response, output, min(100000, WIRE_CAP - state["wire_body_bytes"]), charge
                )
                if size == 100000:
                    raise HaltCollection("Robots metadata cap reached")
                body = output.getvalue()
                (root / "robots.txt").write_bytes(body)
                state["metadata"].append(
                    {"path": "robots.txt", "url": robot_url, "bytes": size, "sha256": sha(body)}
                )
                robots = urllib.robotparser.RobotFileParser()
                robots.parse(body.decode("utf-8", errors="replace").splitlines())
        except urllib.error.HTTPError as error:
            if error.code != 404:
                raise
            state["requests"].append({"url": robot_url, "method": "GET", "status": 404})
            save()
        for year in YEARS:
            name = f"ps_{year}_csv.zip"
            url = ROOT_URL + name
            if robots is not None and not robots.can_fetch("FishTactix", url):
                raise HaltCollection("Robots disallows archive")
            if robots is not None and (
                robots.crawl_delay("FishTactix") or robots.crawl_delay("*")
            ) not in {None, 0, 1}:
                raise HaltCollection("Source crawl delay requires a revised schedule")
            with request(url, "HEAD") as response:
                length = response.headers.get("Content-Length")
                if length is None or int(length) != EXPECTED_BYTES[year]:
                    raise HaltCollection("HEAD size changed or absent; review before GET")
                if int(length) > WIRE_CAP - state["wire_body_bytes"]:
                    raise HaltCollection("Remaining wire budget insufficient")
            if state["archive_gets"] >= 3:
                raise HaltCollection("Archive GET cap")
            state["archive_gets"] += 1
            save()
            with request(url, "GET") as response:
                if response.headers.get("Content-Length") != str(EXPECTED_BYTES[year]):
                    raise HaltCollection("GET size changed or absent")
                partial = root / (name + ".partial")
                with partial.open("wb") as output:
                    size = stream_body(response, output, EXPECTED_BYTES[year], charge)
                if size != EXPECTED_BYTES[year]:
                    raise HaltCollection("Incomplete body")
            payload = partial.read_bytes()
            with zipfile.ZipFile(io.BytesIO(payload)) as archive:
                if (
                    len(archive.infolist()) > 100
                    or sum(x.file_size for x in archive.infolist()) > UNPACKED_CAP
                ):
                    raise HaltCollection("Unpacked archive budget exceeded")
                if any(x.flag_bits & 1 for x in archive.infolist()):
                    raise HaltCollection("Encrypted archive")
            partial.rename(root / name)
            state["archives"].append(
                {"path": name, "year": year, "url": url, "bytes": size, "sha256": sha(payload)}
            )
            save()
        state["status"] = "complete"
        save()
        return state
    except Exception as error:
        state.update(status="halted", error_type=type(error).__name__)
        if isinstance(error, urllib.error.HTTPError):
            state["http_status"] = error.code
        save()
        raise


def normalize_partition(trips, catches, factory, *, year, wave, source_rule_sha=None):
    """Normalize only reviewed target declarations, retaining imputation/schema uncertainty."""
    target_trips = [
        t
        for t in trips
        if any(
            noaa_sessions.text(t.get(k)) and "noaa_sp_code:" + str(t[k]).strip() in TARGETS
            for k in ("prim1", "prim2")
        )
    ]
    ids = {t["id_code"] for t in target_trips}
    target_catches = [c for c in catches if c["id_code"] in ids]

    def actual_year_factory(_source, *args, **kwargs):
        return factory(f"noaa_mrip{year}", *args, **kwargs)

    normalized, synthetic = noaa_sessions.normalize(
        target_trips, target_catches, actual_year_factory, year=year, wave=wave
    )
    by_id = {
        noaa_sessions.hashed(f"noaa_mrip|{year}|{wave}|{t['id_code']}"): t for t in target_trips
    }
    catch_by_id = {}
    for c in target_catches:
        catch_by_id.setdefault(c["id_code"], []).append(c)
    for row in normalized:
        raw = by_id[row["unit_key"]]
        status = imp_status(raw.get("imp_rec"), "imp_rec" in raw)
        catch_statuses = sorted(
            {
                imp_status(c.get("imp_rec"), "imp_rec" in c)
                for c in catch_by_id.get(raw["id_code"], [])
            }
        )
        collection_year = original_year(raw["id_code"])
        observed = status == "observed_explicit_zero" and all(
            s == "observed_explicit_zero" for s in catch_statuses
        )
        source_rule_verified = source_rule_sha == READ_ME_SHA
        compatible_statuses = {
            "observed_explicit_zero",
            "unknown_absent_column",
            "unknown_blank",
            "unknown_missing_sentinel",
        }
        identifier_proof = (
            source_rule_verified
            and collection_year == year
            and row["local_date"] is not None
            and status in compatible_statuses
            and all(s in compatible_statuses for s in catch_statuses)
        )
        missing_protocol = sorted((CORE_FIELDS | PROTOCOL_FIELDS) - set(raw))
        blocking_missing = sorted(
            set(missing_protocol) - ({"imp_rec"} if identifier_proof else set())
        )
        qualified = (
            (observed or identifier_proof) and collection_year == year and not blocking_missing
        )
        row["rate_ready"] = row["rate_ready"] and qualified
        if not qualified:
            row["flags"] = sorted(
                set(row["flags"]) | {"historical_observed_provenance_unresolved_or_imputed"}
            )
        row["context"]["strict_observed_review"] = {
            "trip_imp_rec_status": status,
            "catch_imp_rec_statuses": catch_statuses,
            "original_collection_year_from_id": collection_year,
            "archive_year": year,
            "missing_protocol_fields": missing_protocol,
            "strict_observed_qualified": qualified,
            "independent_original_year_rule_sha256": source_rule_sha if identifier_proof else None,
            "provenance_basis": "verified_NOAA_original_id_year_rule"
            if identifier_proof
            else "explicit_observed_flag"
            if observed
            else "unresolved_or_imputed",
            "blocking_missing_protocol_fields": blocking_missing,
            "imputation_scope": "Borrowed/imputed or unknown provenance is not an independent observed new-year trip.",
        }
        if collection_year != year:
            row["local_date"] = None
            row["context"]["strict_observed_review"]["date_status"] = (
                "archive_year_not_original_collection_year"
            )
    for row in normalized:
        context = row["context"]
        pairs = list(
            zip(context["source_target_codes"], context["source_target_labels"], strict=True)
        )
        if any(code in TARGETS and label != TARGETS[code][0] for code, label in pairs):
            raise ValueError("Recent pilot exact target code/label conflict")
        row["target_taxa"] = sorted(
            {
                TARGETS[code][1]
                for code, label in pairs
                if code in TARGETS and label == TARGETS[code][0]
            }
        )
        context["recent_exact_target_review"] = {
            "version": "1.1.0-eight-targets",
            "unreviewed_codes": sorted({code for code, _ in pairs if code not in TARGETS}),
            "life_stage": "unknown",
            "classification_mask": "typical_profile_not_observed_individual_diet",
            "limits": "Typical profiles are not individual diet or confirmed adulthood. Early Channel Catfish juveniles and mullet larvae require separate interpretation; mullet detritus is not all plant-derived. Atlantic mackerel typical zooplanktivory is nonexclusive. No surgeonfish subspecies or freshwater transfer inferred.",
        }
    return normalized, synthetic


def resolve_readme(readme_path=None, metadata_root=None):
    if readme_path is not None and metadata_root is not None:
        raise ValueError("Pass readme_path or metadata_root, not both")
    if readme_path is not None:
        return Path(readme_path)
    if metadata_root is not None:
        return Path(metadata_root) / "readme.pdf"
    return READ_ME


def prepare_archive(data, factory, year, *, readme_path=None, metadata_root=None):
    if year not in YEARS:
        raise ValueError("Unapproved recent pilot year")
    metadata_path = resolve_readme(readme_path, metadata_root)
    if sha(metadata_path.read_bytes()) != READ_ME_SHA:
        raise ValueError("Original-year provenance source pin mismatch")
    result = []
    histogram = {
        "trip_imp_rec": Counter(),
        "catch_imp_rec": Counter(),
        "original_year": Counter(),
        "schemas": [],
    }
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        if (
            len(archive.infolist()) > 100
            or sum(x.file_size for x in archive.infolist()) > UNPACKED_CAP
        ):
            raise ValueError("Unpacked cap")
        members = {}
        for name in archive.namelist():
            stem = Path(name).name.lower()
            for kind in ("trip", "catch"):
                for wave in range(1, 7):
                    if stem == f"{kind}_{year}{wave}.csv":
                        if (kind, wave) in members:
                            raise ValueError("Duplicate partition")
                        members[kind, wave] = name
        waves = sorted({wave for _, wave in members})
        if not waves:
            raise ValueError("No matching year partitions")
        for wave in waves:
            if not all((kind, wave) in members for kind in ("trip", "catch")):
                raise ValueError("Missing trip/catch pair")
            trips = list(noaa_sessions.csv_rows(archive, members["trip", wave], CORE_FIELDS))
            catches = list(
                noaa_sessions.csv_rows(
                    archive, members["catch", wave], {"id_code", "sp_code", "tot_cat"}
                )
            )
            for kind, rows in (("trip", trips), ("catch", catches)):
                fields = sorted(rows[0]) if rows else []
                histogram["schemas"].append(
                    {"wave": wave, "kind": kind, "columns": fields, "rows": len(rows)}
                )
                histogram[kind + "_imp_rec"].update(
                    imp_status(r.get("imp_rec"), "imp_rec" in r) for r in rows
                )
            histogram["original_year"].update(str(original_year(t["id_code"])) for t in trips)
            batch, _ = normalize_partition(
                trips, catches, factory, year=year, wave=wave, source_rule_sha=READ_ME_SHA
            )
            result.extend(batch)
    if len(result) != len({r["unit_key"] for r in result}):
        raise ValueError("Duplicate recent candidate identity")
    return result, histogram


def summarize(rows):
    counts = {}
    union_party, union_interview = set(), set()
    for code, (label, _) in TARGETS.items():
        cohort = [r for r in rows if code in r["context"]["source_target_codes"]]
        ready = [r for r in cohort if r["rate_ready"]]
        parties = {
            r["context"]["party_cluster_hash"] for r in ready if r["context"]["party_cluster_hash"]
        }
        union_party.update(parties)
        union_interview.update((r["source_id"], r["unit_key"]) for r in ready)
        counts[code] = {
            "expected_label": label,
            "raw_candidates": len(cohort),
            "ready_interviews": len(ready),
            "ready_party_clusters": len(parties),
            "whole_interview_zeros": sum(
                r["context"]["individual_unadjusted_total"] == 0 for r in ready
            ),
        }
    return {
        "targets": counts,
        "union_ready_interviews": len(union_interview),
        "union_ready_party_clusters": len(union_party),
    }


def load_batch(root, factory, *, snapshot_path=SNAPSHOT, readme_path=None, metadata_root=None):
    root = Path(root)
    metadata_path = resolve_readme(readme_path, metadata_root)
    snapshot = json.loads(Path(snapshot_path).read_text())
    state = json.loads((root / "state.json").read_text())
    if snapshot["adapter_sha256"] != sha(Path(__file__).read_bytes()):
        raise ValueError("Recent adapter pin mismatch")
    if snapshot["normalizer_sha256"] != sha(Path(noaa_sessions.__file__).read_bytes()):
        raise ValueError("Recent normalizer pin mismatch")
    if (
        state.get("status") != "complete"
        or sha((root / "state.json").read_bytes()) != snapshot["state_sha256"]
    ):
        raise ValueError("Recent pilot state pin mismatch")
    if len(snapshot["archives"]) != 3 or {a["year"] for a in snapshot["archives"]} != set(YEARS):
        raise ValueError("Recent archive scope mismatch")
    if snapshot["archives"] != state["archives"]:
        raise ValueError("Snapshot/state archive lineage mismatch")
    result, audits = [], {}
    for asset in snapshot["archives"]:
        if (
            asset["path"] != f"ps_{asset['year']}_csv.zip"
            or asset["url"] != ROOT_URL + asset["path"]
        ):
            raise ValueError("Recent asset outside literal source scope")
        data = (root / asset["path"]).read_bytes()
        noaa_sessions.verify(data, asset)
        rows, audit = prepare_archive(data, factory, asset["year"], readme_path=metadata_path)
        result.extend(rows)
        audits[str(asset["year"])] = audit
    if len(result) != len({(r["source_id"], r["unit_key"]) for r in result}):
        raise ValueError("Duplicate recent source identity")
    return (
        result,
        {"source_histograms": audits, "target_counts": summarize(result)},
        snapshot["archives"],
    )
