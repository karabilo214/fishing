"""Merge source units without converting fish, surveys or repeated views into trips.

python -m tools.bite_research.corpus_merge [--data research-data] [--weather]
The separate pooled store is a research inventory, not an activated model package.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import re
import sqlite3
import warnings
import zipfile
from collections import Counter, defaultdict
from datetime import date, datetime, timedelta
from pathlib import Path
from urllib.parse import parse_qsl, urlencode, urlsplit, urlunsplit
from xml.etree import ElementTree as ET

from . import group_corpus, session_corpus
from .belgium import load_batch as load_belgium
from .bunbun_collector import load_candidate_cache as load_bunbun_candidate_cache
from .bunbun_targets import load_batch as load_bunbun_targets
from .cefas_creel import load_batch as load_cefas_creel
from .cefas_preparation import audit_local as prepare_cefas_creel
from .discovery import datasets
from .discovery.environment import OpenMeteoArchive
from .discovery.schema import FITTING_BLOCKERS, modelling_exposure
from .eurasia_new_sessions import load_batch as load_eurasia_pilot
from .everglades import load_batch as load_everglades
from .expansion_batch import load_batch
from .field_surveys import load_batch as load_field_surveys
from .fishingsib_narrative_review import load_batch as load_fishingsib_narrative_review
from .fishingsib_preparation import prepare as prepare_fishingsib
from .israfish import load_batch as load_israfish
from .japan_preparation import REVIEW as JAPAN_REVIEW
from .japan_preparation import prepare as prepare_japan_reports
from .japan_reports import CATALOGUE as JAPAN_CATALOGUE
from .japan_reports import load_batch as load_japan_reports
from .japan_scope import REVIEW as JAPAN_SCOPE_REVIEW
from .japan_scope import review_sources as review_japan_scope
from .japan_scope_batch2 import REVIEW as JAPAN_SCOPE_BATCH2_REVIEW
from .japan_scope_batch2 import review_batch as review_japan_scope_batch2
from .japan_scope_batch3 import REVIEW as JAPAN_SCOPE_BATCH3_REVIEW
from .japan_scope_batch3 import review_batch as review_japan_scope_batch3
from .japan_scope_batch4 import REVIEW as JAPAN_SCOPE_BATCH4_REVIEW
from .japan_scope_batch4 import review_batch as review_japan_scope_batch4
from .japan_scope_batch5 import REVIEW as JAPAN_SCOPE_BATCH5_REVIEW
from .japan_scope_batch5 import SELECTION as JAPAN_SCOPE_BATCH5_SELECTION
from .japan_scope_batch5 import review_batch as review_japan_scope_batch5
from .japan_scope_batch6 import REVIEW as JAPAN_SCOPE_BATCH6_REVIEW
from .japan_scope_batch6 import SELECTION as JAPAN_SCOPE_BATCH6_SELECTION
from .japan_scope_batch6 import review_batch as review_japan_scope_batch6
from .japan_scope_batch6 import verify_queue_selection as verify_japan_scope_batch6_queue
from .japan_waterbody_anchors import validate as validate_japan_anchors
from .kishinami_collector import load_candidate_cache
from .kishinami_scope_review import load_review as load_kishinami_scope_review
from .kishinami_targets import load_batch as load_kishinami_targets
from .lure_trials import load_batch as load_lure_trials
from .marukyu_competitions import load_batch as load_marukyu_pilot
from .nies_fish import load_batch as load_nies_fish
from .noaa_sessions import load_batch as load_noaa_sessions
from .pole_skill import load_batch as load_pole_skill
from .ru_ua_target_reports import load_batch as load_ru_ua_targets
from .source_target_review import NOAA_REVIEW, apply_noaa_target_review
from .ukraine_facts_batch2 import load_batch as load_ukraine_batch2
from .ukraine_facts_batch3 import load_batch as load_ukraine_batch3
from .ukraine_preparation import REVIEW as UKRAINE_TARGET_REVIEW
from .ukraine_preparation import prepare as prepare_ukrainian_reports
from .wdfw_inland import load_batch as load_wdfw_inland

HERE = Path(__file__).resolve().parent
PROFILES = HERE / "feeding_profiles.json"
NS = group_corpus.NS
SESSION_KINDS = {"angling_session", "angler_site_day"}


def canonical(value):
    return json.dumps(value, sort_keys=True, ensure_ascii=False, allow_nan=False)


def unit(source, key, kind, region, waterbody, **values):
    return {
        "source_id": source,
        "unit_key": str(key),
        "kind": kind,
        "region": region,
        "country": None,
        "waterbody_key": waterbody if waterbody is not None else f"unresolved:{source}:{key}",
        "local_date": None,
        "outcomes": {},
        "target_taxa": [],
        "target_group_override": None,
        "effort": None,
        "effort_unit": None,
        "rate_ready": False,
        "flags": [],
        "context": {},
        **values,
    }


def deduplicate(records):
    """Only established source identities deduplicate; equal-valued fish may be distinct."""
    seen = {}
    reviewed_posts = {}
    for row in records:
        identity = (row["source_id"], row["unit_key"])
        if row["source_id"] == "fishing_kyiv_archive_pilot":
            post = row["context"].get("source_post_key")
            if post:
                if post in reviewed_posts and reviewed_posts[post] != row["unit_key"]:
                    raise ValueError("Ukrainian source post repeated under another review identity")
                reviewed_posts[post] = row["unit_key"]
        if identity in seen and canonical(seen[identity]) != canonical(row):
            raise ValueError(f"Conflicting source unit: {identity}")
        seen[identity] = row
    return list(seen.values())


def apply_probable_shared_outing_clusters(records, scope_rows):
    """Keep reports distinct while grouping explicitly reviewed probable shared outings."""
    by_key = {r["unit_key"]: r for r in records}
    graph = defaultdict(set)
    for row in scope_rows:
        for previous in row.get("probable_shared_outing_with_prior_report_ids", []):
            current = row["report_id"]
            if current not in by_key or previous not in by_key:
                raise ValueError("Reviewed shared outing lacks a source report")
            graph[current].add(previous)
            graph[previous].add(current)
    visited, groups = set(), 0
    for start in sorted(graph):
        if start in visited:
            continue
        pending, members = [start], set()
        while pending:
            key = pending.pop()
            if key in members:
                continue
            members.add(key)
            pending.extend(graph[key] - members)
        visited.update(members)
        cluster = hashlib.sha256(
            ("casting-probable-outing:" + canonical(sorted(members))).encode()
        ).hexdigest()
        for key in members:
            by_key[key]["context"]["probable_shared_outing_cluster_hash"] = cluster
            by_key[key]["flags"] = sorted(
                set(by_key[key]["flags"]) | {"probable_shared_party_requires_joint_validation"}
            )
        groups += 1
    return groups


def xlsx_table(path, sheet="sheet1"):
    """Small workbook reader; numeric cells never become shared-string references."""
    with zipfile.ZipFile(path) as archive:
        if sum(x.file_size for x in archive.infolist()) > 20_000_000:
            raise ValueError("Workbook budget exceeded")
        strings = []
        if "xl/sharedStrings.xml" in archive.namelist():
            strings = [
                "".join(x.itertext())
                for x in ET.fromstring(archive.read("xl/sharedStrings.xml"))  # noqa: S314
            ]
        root = ET.fromstring(archive.read(f"xl/worksheets/{sheet}.xml"))  # noqa: S314
        for row in root.findall(f"{NS}sheetData/{NS}row"):
            cells = {}
            for cell in row.findall(NS + "c"):
                value = cell.find(NS + "v")
                if value is not None:
                    text = strings[int(value.text)] if cell.get("t") == "s" else value.text
                else:
                    text = (
                        "".join(cell.find(NS + "is").itertext())
                        if cell.find(NS + "is") is not None
                        else None
                    )
                if text is not None and text.strip():
                    cells[re.sub(r"\d+$", "", cell.attrib["r"])] = text
            if cells:
                yield int(row.attrib["r"]), cells


def csv_file(path):
    return session_corpus.csv_rows(path.read_bytes())


def retailer_candidate_units(root, seed_root, seed_records, snapshot_path, loader, source_id):
    """Verify pinned candidate evidence without inferring fishing geography or session scope."""
    snapshot = json.loads(snapshot_path.read_text())
    continuation_sources = {
        "retailer-continuation-candidate-snapshot-v1": (
            "kishinami_target_reports",
            "kishinami_targets",
        ),
        "bunbun-continuation-candidate-snapshot-v1": ("bunbun_target_reports", "bunbun_targets"),
    }
    source_binding = continuation_sources.get(snapshot.get("format"))
    continuation = source_binding is not None
    if source_binding is not None and source_id != source_binding[0]:
        raise ValueError("Retailer candidate source identity mismatch")
    expected_source = source_binding[1] if source_binding else source_id
    if snapshot["source_id"] != expected_source:
        raise ValueError("Retailer candidate source identity mismatch")
    if continuation:
        for name, output in snapshot["private_outputs"].items():
            if hashlib.sha256((root / name).read_bytes()).hexdigest() != output["sha256"]:
                raise ValueError("Continuation output changed")
    candidate_bytes = (root / "candidate-cards.json").read_bytes()
    candidate_digest = (
        snapshot["private_outputs"]["candidate-cards.json"]["sha256"]
        if continuation
        else snapshot["private_outputs"]["candidate_cards_sha256"]
    )
    if hashlib.sha256(candidate_bytes).hexdigest() != candidate_digest:
        raise ValueError("Retailer candidate snapshot changed")
    cards, audit, assets = loader(root, seed_root=seed_root)

    def report_identity(card):
        if "report_id" in card:
            return card["report_id"]
        # A repeated structured field must not discard the stable article identity.
        prefix = "https://kishinami.jp/result/result-"
        url = card.get("url", "")
        if (
            source_id == "kishinami_target_reports"
            and url.startswith(prefix)
            and url.endswith("/")
            and url[len(prefix) : -1].isdigit()
            and card.get("parse_status") == "ambiguous_structured_fields_manual_review_required"
        ):
            return url[len(prefix) : -1]
        raise ValueError("Retailer report identity missing")

    def card_key(card):
        return card["url"] if "url" in card else report_identity(card)

    if sorted(cards, key=card_key) != sorted(json.loads(candidate_bytes), key=card_key):
        raise ValueError("Retailer recomputed candidates differ from pinned view")
    if canonical(sorted(assets, key=lambda a: a["path"])) != canonical(
        sorted(snapshot["source_assets"], key=lambda a: a["path"])
    ):
        raise ValueError("Retailer cached assets differ from pinned inventory")
    if len({report_identity(card) for card in cards}) != len(cards):
        raise ValueError("Repeated retailer report identity")
    seed_ids = {row["unit_key"] for row in seed_records}
    records = []
    for card in cards:
        report_id = report_identity(card)
        if report_id in seed_ids:
            continue
        outcomes = {"unreviewed_quantity_components": card.get("quantity_components", [])}
        if "mass_components" in card:
            outcomes["unreviewed_mass_components"] = card["mass_components"]
        conflict = card.get("source_calendar_weekday_conflict", False)
        records.append(
            unit(
                source_id,
                report_id,
                "angling_report",
                "Unresolved",
                source_id + ":unresolved:" + report_id,
                local_date=None if conflict else card.get("fishing_date"),
                outcomes=outcomes,
                flags=[
                    "source_licence_unresolved",
                    "candidate_personal_scope_unreviewed",
                    "reported_clock_not_active_effort",
                    "fishing_geography_requires_review",
                ]
                + (["source_calendar_weekday_conflict"] if conflict else []),
                context={
                    "candidate_preparation": card,
                    "source_archive_country": "JP",
                    "source_archive_country_is_not_fishing_country": True,
                },
            )
        )
    audit["new_report_units"] = len(records)
    audit["preserved_reviewed_seed_reports"] = len(seed_ids)
    return records, audit, assets


def kishinami_candidate_units(root, seed_root, seed_records, snapshot_path=None):
    """Compatibility entry point for the pinned Kishinami candidate snapshot."""
    return retailer_candidate_units(
        root,
        seed_root,
        seed_records,
        snapshot_path or HERE / "kishinami_candidate_snapshot_20261130.json",
        load_candidate_cache,
        "kishinami_target_reports",
    )


def apply_kishinami_scope_reviews(records, reviews):
    """Keep scope adjudication attached to the existing source card and its raw SHA."""
    index = {
        row["unit_key"]: row for row in records if row["source_id"] == "kishinami_target_reports"
    }
    seen, pairs = set(), []
    for review in reviews:
        key = review["report_id"]
        row = index.get(key)
        if row is None or key in seen:
            raise ValueError("Kishinami scope review identity missing or repeated")
        seen.add(key)
        source = row["context"].get("candidate_preparation", {})
        if source.get("source_sha256") != review["source_asset"]["sha256"]:
            raise ValueError("Kishinami scope review does not match source card")
        pairs.append((row, review))
    for row, review in pairs:
        row["context"]["scope_review"] = review
        row["flags"] = sorted(set(row["flags"]) | {"scope_review_not_session_qualification"})
    return len(pairs)


def apply_fishingsib_narrative_reviews(records, reviews):
    """Attach reviewed facts to original reports; never append another report per review."""
    index = {
        (row["source_id"], row["unit_key"]): row
        for row in records
        if row["source_id"] == "fishingsib2026"
    }
    pairs, seen = [], set()
    for review in reviews:
        key = (review["source_id"], review["context"]["source_report_id"])
        row = index.get(key)
        if row is None or key in seen:
            raise ValueError("FishingSib narrative review identity missing or repeated")
        seen.add(key)
        if (
            row["context"].get("text_sha256") != review["context"]["source_text_sha256"]
            or review["context"]["source_asset_sha256"]
            not in row["context"].get("source_snapshots", [])
            or "reviewed_report_facts" in row["outcomes"]
        ):
            raise ValueError("FishingSib narrative review does not match original source")
        pairs.append((row, review))
    for row, review in pairs:
        row["outcomes"]["reviewed_report_facts"] = review["outcomes"]["reviewed_report_facts"]
        row["context"]["narrative_review"] = review["context"]
        row["context"]["manual_country_status"] = (
            "confirmed_from_report"
            if review.get("country")
            else "narrative_unconfirmed_preserve_declared_source_region"
        )
        if row.get("country") is None and review.get("country") is not None:
            row["country"] = review["country"]
            row["region"] = review["region"]
        row["flags"] = sorted(set(row["flags"]) | set(review["flags"]))
    return len(pairs)


def existing_units(root):
    loaded, missing = datasets.load_catalogue(root)
    out = []
    for source, item in loaded.items():
        for row in item["rows"]:
            out.append(
                unit(
                    source,
                    row.source_key,
                    row.evidence_kind,
                    "Eurasia",
                    row.waterbody_key,
                    local_date=row.local_date,
                    country=row.country,
                    outcomes={row.scientific_name: {"count": row.catch_count}},
                    target_taxa=[row.scientific_name]
                    if row.evidence_kind == "angling_session"
                    else [],
                    effort=row.effort,
                    effort_unit=row.effort_unit,
                    rate_ready=row.evidence_kind == "angling_session"
                    and modelling_exposure(row) is not None
                    and not set(row.blockers) & FITTING_BLOCKERS,
                    flags=list(row.blockers),
                    context={
                        "covariates": {k: v.to_dict() for k, v in row.covariates.items()},
                        "measures": row.measures,
                        "clusters": row.clusters,
                        "site_key": row.site_key,
                        "effort_basis": row.effort_basis,
                        "input_sha256": item["input_sha256"],
                        "clock_start_minute": row.local_start_minute,
                        "clock_end_minute": row.local_end_minute,
                        "timezone": row.timezone,
                    },
                )
            )
    return out, missing, {s: v["input_sha256"] for s, v in loaded.items()}


def monk_units(root):
    audit = session_corpus.monk_audit(
        csv_file(root / "monk2018/effort.csv"), csv_file(root / "monk2018/catch.csv")
    )
    return [
        unit(
            "monk2017",
            r["session_key"],
            "angler_site_day",
            "Eurasia",
            r["waterbody_key"],
            local_date=r["local_date"],
            outcomes={s: {"count": n} for s, n in r["landed"].items()},
            target_taxa=["Cyprinus carpio", "Tinca tinca"],
            target_group_override="benthic_invertebrate_feeders",
            effort=r["rod_effort_seconds"],
            effort_unit="rod_seconds",
            rate_ready=True,
            flags=["derived_daily_unit", "baited_experiment", "single_waterbody"],
            context={
                "site_key": r["site_key"],
                "lost": r["lost"],
                "person_presence_seconds": r["person_presence_seconds"],
                "mean_active_rods": r["mean_active_rods"],
            },
        )
        for r in audit["records"]
    ]


def escanaba_units(root):
    rows = csv_file(root / "escanaba2021/incidental.csv")
    views = {n: csv_file(root / f"escanaba2021/{n}.csv") for n in ("walleye", "muskellunge")}
    session_corpus.escanaba_audit(rows, views)
    targets = {
        "walleye": ["Sander vitreus"],
        "musky": ["Esox masquinongy"],
        "walleye musky": ["Sander vitreus", "Esox masquinongy"],
    }
    return [
        unit(
            "escanaba2021",
            hashlib.sha256(
                canonical([r[k] for k in ("date", "party", "start", "end")]).encode()
            ).hexdigest(),
            "angling_session",
            "North America",
            "US:escanaba",
            local_date=datetime.strptime(r["date"], "%m/%d/%y").date().isoformat(),
            outcomes={
                "Sander vitreus": {"count": session_corpus.number(r["wae"], integer=True)},
                "Esox masquinongy": {"count": session_corpus.number(r["musky"], integer=True)},
            },
            target_taxa=targets.get(r["target"], []),
            effort=session_corpus.number(r["effort"]) * 3600,
            effort_unit="person_seconds",
            rate_ready=True,
            flags=["licence_unresolved", "source_view_difference", "single_waterbody"],
            context={
                "target_source_label": r["target"],
                "source_weather": {
                    k: r.get(k)
                    for k in (
                        "water",
                        "air.high",
                        "avg.air.temp",
                        "avg.wind.speed",
                        "dir.peak.wind",
                        "baro",
                        "lunar.phase",
                        "lunar.illum",
                        "tot.precip",
                        "avg.sol.rad",
                    )
                },
                "weather_units_review_pending": True,
            },
        )
        for r in rows
    ]


def reviewed_mosley_units(root):
    samples = csv_file(root / "mosley2023/fishSamplesIS.csv")
    fish = csv_file(root / "mosley2023/fishInfoIS.csv")
    audit = group_corpus.mosley_audit(samples, fish)
    by_id = {s["sampleID"]: s for s in samples}
    out = []
    for row in audit["records"]:
        sample = by_id[row["session_id"]]
        in_experiment = (
            sample["lakeID"] in ("PE", "PA")
            and "2022-06-01" <= sample["dateSample"] <= "2022-08-05"
        )
        flags = list(row["review_flags"])
        effort = None
        if in_experiment and not flags:
            start = datetime.fromisoformat(sample["dateTimeSet"])
            end = datetime.fromisoformat(sample["dateTimeSample"])
            elapsed = (end - start).total_seconds()
            anglers = session_corpus.number(sample["nAnglers"], integer=True)
            if elapsed <= 0 or anglers != 2 or abs(elapsed - float(sample["effort"]) * 3600) > 61:
                flags.append("effort_clock_discrepancy")
            else:
                # Published CPUE = catch / (elapsed time * number of anglers), Methods 2.1/2.2.
                effort = float(sample["effort"]) * 3600 * anglers
                flags.append("source_effort_label_corrected_from_published_method")
        else:
            flags.append("outside_reviewed_experiment")
        if in_experiment:
            flags.append("design_discrepancy_unresolved")
        outcomes = {
            "Micropterus nigricans" if s == "largemouth_bass" else s: {"count": n}
            for s, n in row["catch_counts"].items()
        }
        if in_experiment:
            outcomes.setdefault("Micropterus nigricans", {"count": 0})
        out.append(
            unit(
                "mosley2023",
                row["session_id"],
                "angling_session",
                "North America",
                f"mosley2023:{sample['lakeID']}",
                local_date=sample["dateSample"],
                outcomes=outcomes,
                target_taxa=["Micropterus nigricans"] if in_experiment else [],
                effort=effort,
                effort_unit="person_seconds" if effort else None,
                flags=flags,
                context={
                    "raw_effort_hours": float(sample["effort"]),
                    "raw_effort_unit": sample["effortUnits"],
                    "anglers": int(sample["nAnglers"]) if sample["nAnglers"].isdigit() else None,
                    "reference_location": {
                        "latitude": 46 + 15 / 60 + 10.3674 / 3600,
                        "longitude": -(89 + 30 / 60 + 12.924 / 3600),
                        "scope": "shared_study_reference_not_fishing_point",
                        "source": "https://doi.org/10.1111/fme.12694",
                    }
                    if in_experiment
                    else None,
                },
            )
        )
    return out


IFISKE_NAMES = {
    "northern pike": "Esox lucius",
    "pikeperch": "Sander lucioperca",
    "perch": "Perca fluviatilis",
    "common carp": "Cyprinus carpio",
    "tench": "Tinca tinca",
    "grass carp": "Ctenopharyngodon idella",
    "vendace": "Coregonus albula",
    "roach": "Rutilus rutilus",
    "common bream": "Abramis brama",
    "rudd": "Scardinius erythrophthalmus",
    "ruffe": "Gymnocephalus cernua",
}


def ifiske_units(root):
    raw = csv_file(root / "ifiske2024/angling.csv")
    fishery_counts = Counter(r["Lake_ID"] for r in raw)
    for i, row in enumerate(raw, 2):
        name = IFISKE_NAMES.get(row["SpeciesName"], "source-label:" + row["SpeciesName"])
        yield unit(
            "ifiske2024",
            f"row:{i}",
            "reported_fish",
            "Eurasia",
            "ifiske2024:" + row["Lake_ID"],
            outcomes={
                name: {
                    "count": 1,
                    "mass_kg": None
                    if row["Weight"] in ("NA", "", "NaN")
                    else session_corpus.number(row["Weight"]) / 1000,
                }
            },
            flags=[
                "zero_reports_removed",
                "trip_identity_unavailable",
                "effort_missing",
                "year_only",
                "anonymized_waterbody",
            ],
            context={
                "source_species_label": row["SpeciesName"],
                "year": row["Year"],
                "fate": row["Fate"],
                "report": row["Report"],
                "mass_basis": "joint_report_mean" if row["Report"] == "Joint" else "individual",
                "in_published_minimum_catch_subset": fishery_counts[row["Lake_ID"]] >= 100,
            },
        )


def context_units(expansion, group):
    with zipfile.ZipFile(expansion / "iznajar2026/zenodo_deposit.zip") as archive:
        contests = session_corpus.csv_rows(archive.read("data/competitions_2008_2025.csv"))
        counts = {
            r["contest_date"]: r
            for r in session_corpus.csv_rows(archive.read("data/competition_counts_2008_2025.csv"))
        }
    for row in contests:
        count = counts.get(row["contest_date"])
        yield unit(
            "iznajar2026",
            row["contest_date"],
            "competition",
            "Eurasia",
            "ES:iznajar",
            local_date=row["contest_date"],
            outcomes={
                "Cyprinus carpio": {"count": int(count["n_carp"])},
                "Luciobarbus sclateri": {"count": int(count["n_barbel"])},
            }
            if count
            else {},
            flags=["aggregate_not_individual_trips", "protocol_duration_not_measured"],
            context=row,
        )
    for i, row in enumerate(csv_file(expansion / "symons2018/data.csv"), 2):
        yield unit(
            "symons2018",
            f"row:{i}",
            "sampled_fish",
            "North America",
            "symons2018:" + row["LakeID"],
            outcomes={"source-label:" + row["Species"]: {"sampled_fish": 1}},
            flags=["lake_cpue_repeated_on_fish_rows", "trip_frame_missing"],
            context=row,
        )
    # Dataset1B is the sole canonical capture view. Dataset5 is the same study, not added again.
    for i, row in enumerate(
        group_corpus.xlsx_nonempty_rows(group / "salmon2015/data.xlsx", "sheet3")
    ):
        if i:
            yield unit(
                "salmon2015",
                f"dataset1b:{i}",
                "reported_fish",
                "Eurasia",
                "NO:etne-source-zones",
                outcomes={"Salmo salar": {"count": 1}},
                flags=["trip_frame_missing", "effort_missing", "week_only"],
                context={"source_cells": row},
            )
    for i, row in xlsx_table(group / "banyuls2020/all-catch.xlsx"):
        if i > 1:
            yield unit(
                "banyuls2020",
                f"all-catch:{i}",
                "reported_rate",
                "Eurasia",
                "FR:cerbere-banyuls-study-area",
                local_date=(datetime(1899, 12, 30) + timedelta(days=float(row["A"])))
                .date()
                .isoformat(),
                flags=["marine", "count_and_effort_not_exported", "no_species_resolution"],
                context=row,
            )
    for i, row in xlsx_table(group / "klefoth2017/data.xlsx"):
        if i > 1:
            yield unit(
                "klefoth2017",
                f"fish:{row['A']}",
                "experimental_fish",
                "Eurasia",
                "klefoth2017:pond:" + row["B"],
                flags=["individual_fitness_not_trip_cpue", "juvenile_carp"],
                context=row,
            )
    # Field isotope sheets contain fish samples. Other sheets remain archived experimental context.
    for sheet in ("sheet1", "sheet2"):
        for i, row in xlsx_table(group / "britton2022/data.xlsx", sheet):
            if i > 1:
                yield unit(
                    "britton2022",
                    f"{sheet}:{i}",
                    "isotope_sample",
                    "Eurasia",
                    "britton2022:site:" + row["A"],
                    flags=["diet_context_not_angling_outcome"],
                    context=row,
                )


def kaunas_units(path):
    try:
        import rdata
    except ImportError:
        return [], "optional_reader_missing"
    with warnings.catch_warnings():
        warnings.simplefilter("ignore", UserWarning)
        frame = rdata.read_rda(path)["catch_id"]
    names = session_corpus.kaunas_audit(path)["source_taxon_columns"]
    out = []
    for i, row in frame.iterrows():
        duration = float(row["duration"])
        out.append(
            unit(
                "kaunas2022",
                f"row:{i}",
                "interview",
                "Eurasia",
                "LT:kaunas-reservoir",
                outcomes={
                    "source-label:" + name: {"mass_kg": float(row[name]) / 1000} for name in names
                },
                flags=[
                    "licence_unresolved",
                    "duration_unit_and_trip_completion_review",
                    "season_only",
                ],
                context={
                    "year": str(row["year"]),
                    "season": str(row["season"]),
                    "duration_source_value": duration if math.isfinite(duration) else None,
                },
            )
        )
    return out, "loaded_mass_outcomes"


def livefish_units(protocol, study_context=None):
    """A single public final protocol: weighed fish are not total catch or timed effort."""
    if protocol["tournament"]["status"] != "FINISHED":
        raise ValueError("Only finished competition protocols are accepted")
    teams = protocol["teams"]
    if len({t["team"]["id"] for t in teams}) != len(teams):
        raise ValueError("Duplicate competition team")
    fish_ids = []
    out = []
    for team in teams:
        fish = team["fish"]
        if team["fishCount"] != len(fish):
            raise ValueError("Protocol fish list does not match reported count")
        clean = []
        for item in fish:
            fish_ids.append(item["id"])
            clean.append(
                {
                    "fish_key": hashlib.sha256(item["id"].encode()).hexdigest(),
                    "mass_kg": session_corpus.number(item["weight"]),
                    "species_code": item["species"]["code"],
                    "weighed_at": item["weighedAt"],
                    "time_meaning": "weighing_not_capture",
                }
            )
        out.append(
            unit(
                "ua_livefish_pilot",
                team["team"]["id"],
                "competition_team",
                "Eurasia",
                "UA:livefish:bounty",
                outcomes={
                    "scored_fish": {
                        "recorded_count": len(fish),
                        "recorded_mass_kg": session_corpus.number(team["totalWeight"]),
                    }
                },
                flags=[
                    "licence_unresolved",
                    "competition_scoring_not_all_catches",
                    "actual_effort_missing",
                    "weighing_time_not_capture_time",
                ],
                context={
                    "sector_code": team["sector"]["code"] if team.get("sector") else None,
                    "team_status": team["team"]["status"],
                    "weighed_fish": clean,
                    "tournament_slug": protocol["tournament"]["slug"],
                    "scoring_format": protocol["tournament"]["regulations"]["scoringFormat"],
                    "study_context": study_context or {},
                },
            )
        )
    if len(set(fish_ids)) != len(fish_ids):
        raise ValueError("Fish repeated across teams")
    if len(fish_ids) != protocol["summary"]["fishCount"]:
        raise ValueError("Protocol summary does not match fish rows")
    return out


def primorye_units(transcription):
    """Keep concurrent rod trials and net controls separate with a shared event cluster."""
    out = []
    for values in transcription["rows"]:
        row = dict(zip(transcription["columns"], values, strict=True))
        if not 0 <= row["depth_min_m"] <= row["depth_max_m"] or row["hours"] <= 0:
            raise ValueError("Invalid experimental depth or duration")
        for method, column, hooks in (
            ("net", "net_count", None),
            ("one_hook", "one_hook_count", [1, 1]),
            ("three_hooks", "three_hook_count", [3, 3]),
            ("six_to_ten_hooks", "six_to_ten_hook_count", [6, 10]),
        ):
            out.append(
                unit(
                    "ru_primorye2025",
                    row["date"] + ":" + method,
                    "population_survey" if method == "net" else "angling_gear_trial",
                    "Eurasia",
                    "RU:primorye:bay:" + row["bay"],
                    local_date=row["date"],
                    outcomes={"source-label:taxa-unresolved": {"count": row[column]}},
                    effort=row["hours"] * 3600 * (row["net_length_m"] if method == "net" else 1),
                    effort_unit="net_metre_seconds" if method == "net" else "rod_seconds",
                    flags=[
                        "licence_unresolved",
                        "taxonomic_composition_unresolved",
                        "concurrent_gear_experiment",
                    ],
                    context={
                        "event_key": row["date"] + ":" + row["bay"],
                        "method": method,
                        "source_depth_range_m": [row["depth_min_m"], row["depth_max_m"]],
                        "hook_count_range": hooks,
                        "source_locator": transcription["locator"],
                    },
                )
            )
    return out


def feeding_profile(name, profiles):
    return next((p for p in profiles["profiles"] if p["scientific_name"] == name), None)


def qualified_party_event(row):
    """Admit a verified fished party event while preserving its score/event units."""
    if row["kind"] != "competition_team" or not row["rate_ready"]:
        return False
    from .uk_carp_weight_event_qualification import PROTOCOL

    context = row["context"]
    qualification = context.get("weight_event_qualification", {})
    mass = row["outcomes"].get("eligible_competition_weight", {}).get("mass_kg")
    return (
        row["source_id"] == "uk_carp_promotions_pilot"
        and type(row["effort"]) in (int, float)
        and row["effort"] == 1
        and row["effort_unit"] == "source_reported_pair_event"
        and context.get("qualification_protocol") == PROTOCOL
        and context.get("verified_party_event_session") is True
        and bool(context.get("party_session_cluster_hash"))
        and type(mass) in (int, float)
        and math.isfinite(mass)
        and mass > 0
        and all(
            qualification.get(key) is True
            for key in (
                "broad_sourceconditional_weight_event_mask",
                "source_positive_weight",
                "source_completed_event_supported",
                "numerator_denominator_aligned_E1",
                "reviewed_common_carp_scope_bound",
            )
        )
    )


def summarise(records, profiles, groups):
    result = {
        "units_by_kind": dict(Counter(r["kind"] for r in records)),
        "sources": {},
        "groups": {},
        "independence": "Source units are not necessarily independent fishing trips.",
    }
    for source in sorted({r["source_id"] for r in records}):
        rows = [r for r in records if r["source_id"] == source]
        result["sources"][source] = {
            "units": len(rows),
            "kinds": dict(Counter(r["kind"] for r in rows)),
            "rate_ready_units": sum(r["rate_ready"] for r in rows),
            "waterbody_keys": len({r["waterbody_key"] for r in rows}),
        }
    for group in groups:
        fish, conditional = 0, 0
        directed = defaultdict(set)
        worldwide_directed, worldwide_ready, worldwide_quota = set(), set(), set()
        quota_protocols = defaultdict(set)
        for row in records:
            if row["kind"] == "reported_fish":
                for name in row["outcomes"]:
                    profile = feeding_profile(name, profiles)
                    if profile and profile["group"] == group:
                        if profile["status"] == "reviewed_typical_profile":
                            fish += 1
                        else:
                            conditional += 1
            party_event = qualified_party_event(row)
            if row["kind"] not in SESSION_KINDS and not party_event:
                continue
            assigned = {
                p["group"]
                for name in row["target_taxa"]
                if (p := feeding_profile(name, profiles))
                and p["status"] == "reviewed_typical_profile"
            }
            override = row.get("target_group_override")
            if override:
                assigned = {override}
            if group not in assigned:
                continue
            key = (row["source_id"], row["unit_key"])
            directed[row["region"] + ":directed_units"].add(key)
            worldwide_directed.add(key)
            if row["rate_ready"]:
                directed[row["region"] + ":rate_ready_units"].add(key)
                worldwide_ready.add(key)
                if row["kind"] == "angling_session" or party_event:
                    cluster = (
                        row["context"].get("party_cluster_hash")
                        or row["context"].get("probable_shared_outing_cluster_hash")
                        or row["context"].get("verified_event_session_cluster_hash")
                        or row["context"].get("party_session_cluster_hash")
                    )
                    if row["source_id"].startswith("noaa_mrip") and not cluster:
                        directed[row["region"] + ":independence_unresolved_units"].add(key)
                    else:
                        quota_key = (row["source_id"], cluster or row["unit_key"])
                        directed[row["region"] + ":quota_session_units"].add(quota_key)
                        worldwide_quota.add(quota_key)
                        quota_protocols[row.get("effort_unit") or "unspecified"].add(quota_key)
                else:
                    directed[row["region"] + ":derived_day_units"].add(key)
        counts = {k: len(v) for k, v in sorted(directed.items())}
        result["groups"][group] = {
            "reported_fish_typical_profile": fish,
            "reported_fish_conditional_profile": conditional,
            **counts,
            "eurasia_session_target": 3000,
            "eurasia_remaining": max(0, 3000 - counts.get("Eurasia:quota_session_units", 0)),
            "worldwide_directed_units": len(worldwide_directed),
            "worldwide_rate_ready_units": len(worldwide_ready),
            "worldwide_quota_session_units": len(worldwide_quota),
            "worldwide_quota_session_units_by_effort_unit": {
                protocol: len(keys) for protocol, keys in sorted(quota_protocols.items())
            },
            "worldwide_remaining": max(0, 3000 - len(worldwide_quota)),
        }
    return result


def enrichment_readiness(row):
    reference = row["context"].get("reference_location")
    return {
        "daily_weather_context": bool(row["local_date"] and reference),
        "hourly_weather": bool(
            row["local_date"]
            and reference
            and row["context"].get("timezone")
            and row["context"].get("clock_start_minute") is not None
        ),
        "depth_at_fishing_point": False,
        "depth_reason": "No verified fishing-point coordinate and bathymetry join yet.",
    }


class ExplicitEra5(OpenMeteoArchive):
    def _request_url(self, *args, **kwargs):
        parts = urlsplit(super()._request_url(*args, **kwargs))
        params = dict(parse_qsl(parts.query))
        params["models"] = "era5"
        return urlunsplit(parts._replace(query=urlencode(params)))


def apply_anchors(records, anchors):
    """Attach explicitly reviewed reference context without changing measured covariates."""
    by_key = {(a["source_id"], a["waterbody_key"]): a for a in anchors}
    if len(by_key) != len(anchors):
        raise ValueError("Duplicate enrichment anchor")
    count = 0
    for row in records:
        anchor = by_key.get((row["source_id"], row["waterbody_key"]))
        if anchor is None:
            continue
        for name in ("reference_location", "waterbody_context"):
            if row["context"].get(name) is not None:
                raise ValueError("Enrichment cannot overwrite source context")
            row["context"][name] = anchor[name]
        row["context"]["anchor_match_basis"] = anchor["match_basis"]
        count += 1
    return count


def enrich_weather(records, cache):
    """Bounded angling pilot at two reference points; UTC context, never hourly truth."""
    by_reference = defaultdict(list)
    for row in records:
        if row["kind"] in SESSION_KINDS and enrichment_readiness(row)["daily_weather_context"]:
            by_reference[canonical(row["context"]["reference_location"])].append(row)
    if len(by_reference) > 2:
        raise ValueError("Pilot budget permits two reference points only")
    windows = []
    for ref, rows in sorted(by_reference.items()):
        start = date.fromisoformat(min(r["local_date"] for r in rows))
        end = date.fromisoformat(max(r["local_date"] for r in rows))
        if (end - start).days > 90:
            raise ValueError("Pilot weather interval exceeds 90 days")
        windows.append((json.loads(ref), rows, start, end))
    provider = ExplicitEra5(cache)
    for point, rows, start, end in windows:
        data = provider.daily(point["latitude"], point["longitude"], start, end)
        for row in rows:
            row["context"]["weather_utc_day"] = {
                "values": data["days"].get(row["local_date"], {}),
                "provenance": data["provenance"],
                "status": "reconstructed_grid_context",
                "temporal_scope": "UTC day bearing source date, not verified local session window",
                "location_scope": point["scope"],
                "usable_for_hourly_tendencies": False,
            }
    return sum(len(rows) for rows in by_reference.values())


def write_store(path, records, inventory):
    path.parent.mkdir(parents=True, exist_ok=True)
    pending = path.with_suffix(".tmp.sqlite")
    pending.unlink(missing_ok=True)
    try:
        with sqlite3.connect(pending) as db:
            db.execute("CREATE TABLE metadata (key TEXT PRIMARY KEY, payload TEXT NOT NULL)")
            db.execute(
                "CREATE TABLE units (source_id TEXT, unit_key TEXT, kind TEXT NOT NULL, region TEXT NOT NULL, waterbody_key TEXT NOT NULL, payload TEXT NOT NULL, PRIMARY KEY(source_id, unit_key))"
            )
            db.executemany(
                "INSERT INTO units VALUES (?,?,?,?,?,?)",
                (
                    (
                        r["source_id"],
                        r["unit_key"],
                        r["kind"],
                        r["region"],
                        r["waterbody_key"],
                        canonical(r),
                    )
                    for r in records
                ),
            )
            db.execute("INSERT INTO metadata VALUES (?,?)", ("inventory", canonical(inventory)))
        pending.replace(path)
    finally:
        pending.unlink(missing_ok=True)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=HERE.parents[1] / "research-data")
    parser.add_argument("--weather", action="store_true")
    parser.add_argument(
        "--fetch-regional",
        action="store_true",
        help="Fetch the bounded pinned regional batch, including one public protocol sample.",
    )
    parser.add_argument(
        "--fetch-expansion",
        action="store_true",
        help="Fetch the pinned report/experiment/occurrence batch.",
    )
    parser.add_argument(
        "--fetch-field-surveys",
        action="store_true",
        help="Fetch pinned population observations and partial creel records.",
    )
    parser.add_argument(
        "--fetch-lure-trials",
        action="store_true",
        help="Fetch pinned paired-lure trials and pike contact records.",
    )
    parser.add_argument(
        "--fetch-pole-skill",
        action="store_true",
        help="Fetch pinned pole-angling interval and capture tables.",
    )
    parser.add_argument(
        "--fetch-wdfw-inland",
        action="store_true",
        help="Fetch the complete pinned WDFW inland interview/catch/gear cohort.",
    )
    parser.add_argument(
        "--fetch-everglades",
        action="store_true",
        help="Fetch pinned NPS boat-survey catches, QA flags, metadata and area polygons.",
    )
    parser.add_argument(
        "--fetch-japan-reports",
        action="store_true",
        help="Fetch pinned Japanese staff-report snapshots.",
    )
    parser.add_argument(
        "--fetch-nies-fish",
        action="store_true",
        help="Fetch pinned NIES fish counts/biomass and source documentation.",
    )
    parser.add_argument(
        "--fetch-belgium",
        action="store_true",
        help="Fetch the pinned original Belgian diary event/occurrence/measurement archive.",
    )
    parser.add_argument(
        "--fetch-israfish",
        action="store_true",
        help="Fetch pinned public competition calendar and scored-result snapshots.",
    )
    parser.add_argument(
        "--fetch-cefas-creel",
        action="store_true",
        help="Fetch pinned public IFCA 2012 interview, catch and site-visit tables.",
    )
    parser.add_argument(
        "--fetch-noaa-sessions",
        action="store_true",
        help="Fetch the existing pinned NOAA 2024 cohort for interview-level preparation.",
    )
    parser.add_argument(
        "--fetch-eurasia-pilot",
        action="store_true",
        help="Fetch pinned Ukrainian archive pilot and supporting source documents.",
    )
    args = parser.parse_args(argv)
    group, expansion = args.data / "group-collection", args.data / "session-expansion"
    first = json.loads(session_corpus.CATALOGUE.read_text())
    second = json.loads(group_corpus.CATALOGUE.read_text())
    regional = json.loads((HERE / "regional_sources.json").read_text())
    if sum(a["bytes"] for a in regional["assets"]) > regional["download_budget_bytes"]:
        raise ValueError("Regional download budget exceeded")
    if args.fetch_regional:
        for asset in regional["assets"]:
            session_corpus.fetch_asset(group, asset)
    inventory = []
    source_meta = {s["id"]: s for s in second["sources"] + regional["sources"]}
    for root, assets in (
        (
            expansion,
            [
                {**a, "source": s["id"], "license": s["licence"]}
                for s in first["sources"]
                for a in s["files"]
            ],
        ),
        (
            group,
            [
                {**a, "license": source_meta[a["source"]]["license"]}
                for a in second["assets"] + regional["assets"]
            ],
        ),
    ):
        for asset in assets:
            session_corpus.verify((root / asset["path"]).read_bytes(), asset)
            inventory.append({**asset, "root": str(root.relative_to(args.data))})
    records, missing, hashes = existing_units(args.data)
    records += monk_units(expansion) + escanaba_units(expansion) + reviewed_mosley_units(group)
    records += list(ifiske_units(group)) + list(context_units(expansion, group))
    kaunas, kaunas_status = kaunas_units(expansion / "kaunas2022/recrCatch_data.RData")
    records += kaunas
    transcription_path = HERE / "regional_observations.json"
    transcription = json.loads(transcription_path.read_text())
    if transcription["source_sha256"] != next(
        a["sha256"] for a in regional["assets"] if a["source"] == "ru_primorye2025"
    ):
        raise ValueError("Experimental transcription source changed")
    records += primorye_units(transcription)
    records += livefish_units(
        json.loads((group / "regional-screen/livefish-current-protocol.json").read_text()),
        source_meta["ua_livefish_pilot"].get("study_context"),
    )
    batch_root = args.data / "expansion-20261130"
    batch_records, batch_audit, batch_assets = load_batch(
        batch_root, unit, fetch=args.fetch_expansion
    )
    records += batch_records
    inventory += [
        {**asset, "root": str(batch_root.relative_to(args.data))} for asset in batch_assets
    ]
    field_root = args.data / "field-surveys-20261130"
    field_records, field_audit, field_assets = load_field_surveys(
        field_root, unit, fetch=args.fetch_field_surveys
    )
    records += field_records
    inventory += [
        {**asset, "root": str(field_root.relative_to(args.data))} for asset in field_assets
    ]
    lure_root = args.data / "lure-trials-20261130"
    lure_records, lure_audit, lure_assets = load_lure_trials(
        lure_root, unit, xlsx_table, fetch=args.fetch_lure_trials
    )
    records += lure_records
    inventory += [{**asset, "root": str(lure_root.relative_to(args.data))} for asset in lure_assets]
    pole_root = args.data / "pole-skill-20261130"
    pole_records, pole_audit, pole_assets = load_pole_skill(
        pole_root, unit, xlsx_table, fetch=args.fetch_pole_skill
    )
    records += pole_records
    inventory += [{**asset, "root": str(pole_root.relative_to(args.data))} for asset in pole_assets]
    wdfw_root = args.data / "wdfw-inland-20261130"
    wdfw_records, wdfw_audit, wdfw_assets = load_wdfw_inland(
        wdfw_root, unit, fetch=args.fetch_wdfw_inland
    )
    records += wdfw_records
    inventory += [{**asset, "root": str(wdfw_root.relative_to(args.data))} for asset in wdfw_assets]
    nps_root = args.data / "everglades-20261130"
    nps_records, nps_audit, nps_assets = load_everglades(
        nps_root, unit, fetch=args.fetch_everglades
    )
    records += nps_records
    inventory += [{**asset, "root": str(nps_root.relative_to(args.data))} for asset in nps_assets]
    japan_root = args.data / "japan-reports-20261130"
    japan_records, japan_audit, japan_assets = load_japan_reports(
        japan_root, unit, fetch=args.fetch_japan_reports
    )
    japan_annotations, japan_preparation_audit = prepare_japan_reports(
        japan_records, json.loads(JAPAN_REVIEW.read_text())
    )
    for row, annotation in zip(japan_records, japan_annotations, strict=True):
        if row["unit_key"] != annotation["report_id"]:
            raise ValueError("Japanese preparation identity mismatch")
        row["context"]["target_preparation"] = annotation
    scope_records, japan_scope_audit = review_japan_scope(
        japan_root,
        json.loads(JAPAN_SCOPE_REVIEW.read_text()),
        json.loads(JAPAN_CATALOGUE.read_text()),
        json.loads(JAPAN_REVIEW.read_text()),
    )
    scope_by_id = {row["report_id"]: row for row in scope_records}
    scope_batch2_records, japan_scope_batch2_audit = review_japan_scope_batch2(
        japan_root,
        json.loads(JAPAN_SCOPE_BATCH2_REVIEW.read_text()),
        json.loads(JAPAN_SCOPE_REVIEW.read_text()),
        json.loads(JAPAN_CATALOGUE.read_text()),
        json.loads(JAPAN_REVIEW.read_text()),
    )
    for annotation in scope_batch2_records:
        if annotation["report_id"] in scope_by_id:
            raise ValueError("Japanese scope batches overlap")
        scope_by_id[annotation["report_id"]] = annotation
    scope_batch3_records, japan_scope_batch3_audit = review_japan_scope_batch3(
        japan_root,
        json.loads(JAPAN_SCOPE_BATCH3_REVIEW.read_text()),
        {"reports": scope_records + scope_batch2_records},
        json.loads(JAPAN_CATALOGUE.read_text()),
        json.loads(JAPAN_REVIEW.read_text()),
    )
    for annotation in scope_batch3_records:
        if annotation["report_id"] in scope_by_id:
            raise ValueError("Japanese third scope batch overlaps prior review")
        scope_by_id[annotation["report_id"]] = annotation
    scope_batch4_records, japan_scope_batch4_audit = review_japan_scope_batch4(
        japan_root,
        json.loads(JAPAN_SCOPE_BATCH4_REVIEW.read_text()),
        {
            "reports": scope_records
            + scope_batch2_records
            + scope_batch3_records
            + json.loads(JAPAN_SCOPE_BATCH3_REVIEW.read_text()).get(
                "supplemental_unmapped_target_reports", []
            )
        },
        json.loads(JAPAN_CATALOGUE.read_text()),
        json.loads(JAPAN_REVIEW.read_text()),
    )
    for annotation in scope_batch4_records:
        if annotation["report_id"] in scope_by_id:
            raise ValueError("Japanese fourth scope batch overlaps prior review")
        scope_by_id[annotation["report_id"]] = annotation
    japan_scope_selection = json.loads(JAPAN_SCOPE_BATCH5_SELECTION.read_text())
    frozen_candidate_module = HERE / "japan_scope_candidates.py"
    frozen_candidate_queue = (
        args.data / "japan-scope-candidates-20261130/new-priority-candidates.json"
    )
    if (
        hashlib.sha256(frozen_candidate_module.read_bytes()).hexdigest()
        != japan_scope_selection["candidate_module_sha256"]
        or hashlib.sha256(frozen_candidate_queue.read_bytes()).hexdigest()
        != japan_scope_selection["queue_sha256"]
    ):
        raise ValueError("Frozen Japanese candidate rules or queue changed")
    scope_batch5_records, japan_scope_batch5_audit = review_japan_scope_batch5(
        japan_root,
        json.loads(JAPAN_SCOPE_BATCH5_REVIEW.read_text()),
        {
            "reports": scope_records
            + scope_batch2_records
            + scope_batch3_records
            + scope_batch4_records
            + json.loads(JAPAN_SCOPE_BATCH3_REVIEW.read_text()).get(
                "supplemental_unmapped_target_reports", []
            )
        },
        json.loads(JAPAN_CATALOGUE.read_text()),
        json.loads(JAPAN_REVIEW.read_text()),
        japan_scope_selection,
    )
    for annotation in scope_batch5_records:
        if annotation["report_id"] in scope_by_id:
            raise ValueError("Japanese fifth scope batch overlaps prior review")
        scope_by_id[annotation["report_id"]] = annotation
    japan_scope_batch6_selection = json.loads(JAPAN_SCOPE_BATCH6_SELECTION.read_text())
    verify_japan_scope_batch6_queue(
        (
            args.data / "japan-scope-candidates-v2-20261130/new-priority-candidates.json"
        ).read_bytes(),
        japan_scope_batch6_selection,
    )
    scope_batch6_records, japan_scope_batch6_audit = review_japan_scope_batch6(
        japan_root,
        json.loads(JAPAN_SCOPE_BATCH6_REVIEW.read_text()),
        {
            "reports": list(scope_by_id.values())
            + json.loads(JAPAN_SCOPE_BATCH3_REVIEW.read_text()).get(
                "supplemental_unmapped_target_reports", []
            )
        },
        json.loads(JAPAN_CATALOGUE.read_text()),
        json.loads(JAPAN_REVIEW.read_text()),
        japan_scope_batch6_selection,
    )
    for annotation in scope_batch6_records:
        if annotation["report_id"] in scope_by_id:
            raise ValueError("Japanese sixth scope batch overlaps prior review")
        scope_by_id[annotation["report_id"]] = annotation
    from .japan_scope_batch7 import REVIEW as JAPAN_SCOPE_BATCH7_REVIEW
    from .japan_scope_batch7 import SELECTION as JAPAN_SCOPE_BATCH7_SELECTION
    from .japan_scope_batch7 import review_batch as review_japan_scope_batch7
    from .japan_scope_batch7 import verify_previous_pins as verify_japan_scope_batch7_previous
    from .japan_scope_batch7 import verify_queue_selection as verify_japan_scope_batch7_queue

    japan_scope_batch7_selection = json.loads(JAPAN_SCOPE_BATCH7_SELECTION.read_text())
    batch7_previous = verify_japan_scope_batch7_previous(
        HERE.parents[1], japan_scope_batch7_selection
    )
    verify_japan_scope_batch7_queue(
        (
            args.data / "japan-scope-candidates-v2-20261130/new-priority-candidates.json"
        ).read_bytes(),
        japan_scope_batch7_selection,
        {r["report_id"] for r in batch7_previous},
    )
    scope_batch7_records, japan_scope_batch7_audit = review_japan_scope_batch7(
        japan_root,
        json.loads(JAPAN_SCOPE_BATCH7_REVIEW.read_text()),
        {"reports": batch7_previous},
        json.loads(JAPAN_CATALOGUE.read_text()),
        json.loads(JAPAN_REVIEW.read_text()),
        japan_scope_batch7_selection,
    )
    for annotation in scope_batch7_records:
        if annotation["report_id"] in scope_by_id:
            raise ValueError("Japanese seventh scope batch overlaps prior review")
        scope_by_id[annotation["report_id"]] = annotation
    for row in japan_records:
        if row["unit_key"] in scope_by_id:
            row["context"]["scope_review"] = scope_by_id[row["unit_key"]]
    japan_shared_outing_groups = apply_probable_shared_outing_clusters(
        japan_records,
        scope_batch2_records
        + [
            {
                "report_id": r["report_id"],
                "probable_shared_outing_with_prior_report_ids": [
                    peer["report_id"] for peer in r["checked_peer_links"]
                ],
            }
            for r in scope_batch7_records
        ],
    )
    japan_anchor_path = HERE / "japan_waterbody_anchors.json"
    japan_anchor_payload = json.loads(japan_anchor_path.read_text())
    japan_anchor_audit = validate_japan_anchors(
        HERE.parents[1], japan_anchor_payload, data_root=args.data
    )
    japan_by_id = {row["unit_key"]: row for row in japan_records}
    for anchor in japan_anchor_payload["anchors"]:
        for evidence in anchor["matched_reports"]:
            row = japan_by_id[evidence["report_id"]]
            if row["local_date"] != evidence["local_date"]:
                raise ValueError("Japanese waterbody anchor date mismatch")
            row["context"]["reviewed_waterbody_reference"] = {
                "anchor_id": anchor["anchor_id"],
                "hydrolakes_source_id": anchor["geometry"]["source_id"],
                "reference_lon_lat": anchor["reference_lon_lat"],
                "spatial_role": anchor["spatial_role"],
                "within_waterbody_position_uncertainty_radius_m": anchor[
                    "within_waterbody_position_uncertainty_radius_m"
                ],
                "source": anchor["source"],
                "geometry": anchor["geometry"],
                "report_evidence": evidence,
                "angler_position_known": False,
            }
    records += japan_records
    inventory += [
        {**asset, "root": str(japan_root.relative_to(args.data))} for asset in japan_assets
    ]
    from .japan_himemasu_import import load_batch as load_himemasu_additions

    himemasu_rows, himemasu_audit, himemasu_assets = load_himemasu_additions(
        HERE.parents[1], unit, existing_records=records, data_root=args.data
    )
    records += himemasu_rows
    inventory += [
        {
            **asset,
            "root": str(Path(asset["path"]).parent),
            "path": Path(asset["path"]).name,
            "license": "unresolved_research_quarantine_no_product_export",
        }
        for asset in himemasu_assets
    ]
    nies_root = args.data / "nies-fish-20261130"
    nies_records, nies_audit, nies_assets = load_nies_fish(
        nies_root, unit, xlsx_table, fetch=args.fetch_nies_fish
    )
    records += nies_records
    inventory += [{**asset, "root": str(nies_root.relative_to(args.data))} for asset in nies_assets]
    belgium_root = args.data / "belgium-20261130"
    belgium_records, belgium_audit, belgium_assets = load_belgium(
        belgium_root, unit, fetch=args.fetch_belgium
    )
    records += belgium_records
    inventory += [
        {**asset, "root": str(belgium_root.relative_to(args.data))} for asset in belgium_assets
    ]
    israfish_root = args.data / "israfish-20261130"
    israfish_records, israfish_audit, israfish_assets = load_israfish(
        israfish_root, unit, fetch=args.fetch_israfish
    )
    records += israfish_records
    inventory += [
        {**asset, "root": str(israfish_root.relative_to(args.data))} for asset in israfish_assets
    ]
    cefas_root = args.data / "cefas-2012-20261130"
    cefas_records, cefas_audit, cefas_assets = load_cefas_creel(
        cefas_root, unit, fetch=args.fetch_cefas_creel
    )
    cefas_masks, cefas_preparation_audit = prepare_cefas_creel(cefas_root)
    masks_by_key = {row["unit_key"]: row["masks"] for row in cefas_masks}
    if set(masks_by_key) != {row["unit_key"] for row in cefas_records}:
        raise ValueError("Cefas preparation identities do not match source interviews")
    for row in cefas_records:
        row["context"]["research_masks"] = masks_by_key[row["unit_key"]]
    records += cefas_records
    inventory += [
        {**asset, "root": str(cefas_root.relative_to(args.data))} for asset in cefas_assets
    ]
    noaa_root = args.data / "noaa-20261130"
    noaa_records, noaa_audit, noaa_assets = load_noaa_sessions(
        noaa_root, unit, fetch=args.fetch_noaa_sessions
    )
    noaa_target_audit = apply_noaa_target_review(noaa_records, noaa_audit["archive_sha256"])
    records += noaa_records
    inventory += [{**asset, "root": str(noaa_root.relative_to(args.data))} for asset in noaa_assets]
    from .noaa_historical_pilot import load_pilot as load_noaa_historical_pilot

    historical_snapshot_path = HERE / "noaa_historical_pilot_snapshot_20261130.json"
    historical_snapshot = json.loads(historical_snapshot_path.read_text())
    for pin in (
        historical_snapshot["source_pins"]
        + historical_snapshot["target_mapping_review"]["dlnr_primary_assets"]
    ):
        path = Path(pin["path"])
        if path.is_absolute() or ".." in path.parts:
            raise ValueError("Unsafe historical source evidence path")
        resolved = (
            args.data.joinpath(*path.parts[1:])
            if path.parts[0] == "research-data"
            else HERE.parents[1] / path
        )
        session_corpus.verify(resolved.read_bytes(), pin)
    for pin in historical_snapshot["target_mapping_review"]["biology_evidence_unchanged"]:
        path = Path(pin["path"])
        if path.is_absolute() or ".." in path.parts:
            raise ValueError("Unsafe historical biology evidence path")
        if hashlib.sha256((HERE.parents[1] / path).read_bytes()).hexdigest() != pin["sha256"]:
            raise ValueError("Historical biological target review changed")
    historical_root = args.data / "noaa-historical-pilot-20261130"
    historical_rows, historical_audit, historical_assets = load_noaa_historical_pilot(
        historical_root, unit
    )
    records += historical_rows
    inventory += [
        {
            **asset,
            "root": str(historical_root.relative_to(args.data)),
            "source": f"noaa_mrip{asset['year']}",
            "license": "US-public-domain",
            "attribution": "NOAA Fisheries MRIP public-use historical interview pilot, 2022/2023.",
        }
        for asset in historical_assets
    ]
    from .noaa_trait_extension import apply_overlays as apply_noaa_trait_extension
    from .noaa_trait_extension import load_extension as load_noaa_trait_extension

    trait_rows, trait_overlays, trait_audit = load_noaa_trait_extension(
        historical_root,
        unit,
        existing_records=historical_rows,
        repo_root=HERE.parents[1],
        data_root=args.data,
    )
    inventory_sha256 = {asset["sha256"] for asset in inventory}
    if any(a["sha256"] not in inventory_sha256 for a in trait_audit["reused_archive_assets"]):
        raise ValueError("NOAA trait extension must reuse inventoried archives")
    trait_audit["taxonomy_overlays_applied"] = apply_noaa_trait_extension(
        historical_rows, trait_overlays
    )
    records += trait_rows
    from .noaa_recent_pilot import SNAPSHOT as NOAA_RECENT_SNAPSHOT
    from .noaa_recent_pilot import load_batch as load_noaa_recent_pilot
    from .noaa_trait_extension import checked_pins as verify_noaa_extension_pins

    recent_snapshot = json.loads(NOAA_RECENT_SNAPSHOT.read_text())
    recent_pins = (
        recent_snapshot["target_mapping_review"]["biology_evidence"]
        + recent_snapshot["target_mapping_review"]["reused_primary_biology_assets"]
    )
    baseline = recent_snapshot["five_target_baseline"]
    recent_pins += [
        {"path": baseline[key], "sha256": baseline[key + "_sha256"]}
        for key in ("public_code", "public_snapshot", "private_freeze_proof")
    ]
    protocol = recent_snapshot["protocol_evidence"]
    recent_pins.append(
        {
            "path": protocol["variable_definitions_path"],
            "sha256": protocol["variable_definitions_sha256"],
        }
    )
    verify_noaa_extension_pins({"pins": recent_pins}, HERE.parents[1], args.data)
    recent_root = args.data / "noaa-recent-pilot-20261130"
    recent_rows, recent_audit, recent_assets = load_noaa_recent_pilot(
        recent_root, unit, metadata_root=args.data / "noaa-20261130"
    )
    records += recent_rows
    inventory += [
        {
            **asset,
            "root": str(recent_root.relative_to(args.data)),
            "source": f"noaa_mrip{asset['year']}",
            "license": "US-public-domain",
            "attribution": "NOAA Fisheries MRIP public-use interviews, 2020/2021/2025; borrowed observations explicitly masked.",
        }
        for asset in recent_assets
    ]
    eurasia_root = args.data / "eurasia-new-20261130"
    eurasia_records, eurasia_audit, eurasia_assets = load_eurasia_pilot(
        eurasia_root, unit, fetch=args.fetch_eurasia_pilot
    )
    records += eurasia_records
    inventory += [
        {**asset, "root": str(eurasia_root.relative_to(args.data))} for asset in eurasia_assets
    ]
    ukraine_records, ukraine_audit, ukraine_assets = load_ukraine_batch2(eurasia_root, unit)
    if ukraine_assets:
        raise ValueError("Additional Ukrainian review must reuse inventoried source assets")
    ukraine_batch3_records, ukraine_batch3_audit, ukraine_batch3_assets = load_ukraine_batch3(
        eurasia_root, unit
    )
    if ukraine_batch3_assets:
        raise ValueError("Third Ukrainian review must reuse inventoried source assets")
    ukraine_all = eurasia_records + ukraine_records + ukraine_batch3_records
    assets_by_url = {asset["url"]: asset for asset in eurasia_assets}
    for row in ukraine_all:
        asset = assets_by_url[row["context"]["source_url"]]
        row["context"]["source_asset_path"] = asset["path"]
        row["context"]["source_asset_sha256"] = asset["sha256"]
    ukraine_prepared, ukraine_preparation_audit = prepare_ukrainian_reports(ukraine_all)
    ukraine_by_key = {row["unit_key"]: row for row in ukraine_prepared}
    for row in ukraine_all:
        row["context"]["target_preparation"] = ukraine_by_key[row["unit_key"]]
    records += ukraine_records + ukraine_batch3_records
    marukyu_root = args.data / "ayu-competition-20261130"
    marukyu_records, marukyu_audit, marukyu_assets = load_marukyu_pilot(marukyu_root, unit)
    records += marukyu_records
    inventory += [
        {**asset, "root": str(marukyu_root.relative_to(args.data))} for asset in marukyu_assets
    ]
    targets_root = args.data / "ru-ua-targets-20261130"
    targets_records, targets_audit, targets_assets = load_ru_ua_targets(targets_root, unit)
    records += targets_records
    inventory += [
        {**asset, "root": str(targets_root.relative_to(args.data))} for asset in targets_assets
    ]
    kishinami_root = args.data / "plank-herb-new-20261130"
    kishinami_records, kishinami_audit, kishinami_assets = load_kishinami_targets(
        kishinami_root, unit
    )
    records += kishinami_records
    inventory += [
        {**asset, "root": str(kishinami_root.relative_to(args.data))} for asset in kishinami_assets
    ]
    kishinami_candidate_root = args.data / "kishinami-expansion-20261130"
    kishinami_candidate_path = HERE / "kishinami_candidate_snapshot_20261130.json"
    candidate_records, kishinami_candidate_audit, candidate_assets = kishinami_candidate_units(
        kishinami_candidate_root, kishinami_root, kishinami_records, kishinami_candidate_path
    )
    records += candidate_records
    inventory += [
        {
            **asset,
            "source": "kishinami_target_reports",
            "license": "unresolved_research_quarantine_no_product_export",
            "root": str(kishinami_candidate_root.relative_to(args.data)),
        }
        for asset in candidate_assets
    ]
    from .retailer_continuation import load_job_cache

    continuation_audits = []
    for job_number in (1, 2, 3):
        job_root = args.data / f"retailer-continuation-20261130-job{job_number}"
        manifest_name = (
            "retailer_continuation_snapshot_20261130.json"
            if job_number == 1
            else f"retailer_continuation_job{job_number}_snapshot_20261130.json"
        )
        job_rows, job_audit, job_assets = retailer_candidate_units(
            job_root,
            kishinami_root,
            [row for row in records if row["source_id"] == "kishinami_target_reports"],
            HERE / manifest_name,
            lambda root, seed_root: load_job_cache(root),
            "kishinami_target_reports",
        )
        records += job_rows
        continuation_audits.append(job_audit)
        inventory += [
            {
                **asset,
                "source": "kishinami_target_reports",
                "license": "unresolved_research_quarantine_no_product_export",
                "root": str(job_root.relative_to(args.data)),
            }
            for asset in job_assets
        ]
    bunbun_root = args.data / "bunbun-pilot-20261130"
    bunbun_records, bunbun_audit, bunbun_assets = load_bunbun_targets(bunbun_root, unit)
    records += bunbun_records
    inventory += [
        {**asset, "root": str(bunbun_root.relative_to(args.data))} for asset in bunbun_assets
    ]
    bunbun_candidate_root = args.data / "bunbun-expansion-20261130"
    bunbun_candidate_path = HERE / "bunbun_candidate_snapshot_20261130.json"
    bunbun_candidate_records, bunbun_candidate_audit, bunbun_candidate_assets = (
        retailer_candidate_units(
            bunbun_candidate_root,
            bunbun_root,
            bunbun_records,
            bunbun_candidate_path,
            load_bunbun_candidate_cache,
            "bunbun_target_reports",
        )
    )
    records += bunbun_candidate_records
    inventory += [
        {
            **asset,
            "source": "bunbun_target_reports",
            "license": "unresolved_research_quarantine_no_product_export",
            "root": str(bunbun_candidate_root.relative_to(args.data)),
        }
        for asset in bunbun_candidate_assets
    ]
    from .bunbun_continuation import load_job_cache as load_bunbun_job_cache

    bunbun_continuation_audits = []
    for job_number in (1, 2):
        job_root = args.data / f"bunbun-continuation-20261130-job{job_number}"
        manifest_name = (
            "bunbun_continuation_snapshot_20261130.json"
            if job_number == 1
            else "bunbun_continuation_job2_snapshot_20261130.json"
        )
        job_rows, job_audit, job_assets = retailer_candidate_units(
            job_root,
            bunbun_root,
            [row for row in records if row["source_id"] == "bunbun_target_reports"],
            HERE / manifest_name,
            lambda root, seed_root: load_bunbun_job_cache(root),
            "bunbun_target_reports",
        )
        records += job_rows
        bunbun_continuation_audits.append(job_audit)
        inventory += [
            {
                **asset,
                "source": "bunbun_target_reports",
                "license": "unresolved_research_quarantine_no_product_export",
                "root": str(job_root.relative_to(args.data)),
            }
            for asset in job_assets
        ]
    from .swac_competitions import load_batch as load_swac_competitions

    swac_root = args.data / "saffron-walden-pilot-20261130"
    swac_rows, swac_audit, swac_assets = load_swac_competitions(
        swac_root, unit, repo_root=HERE.parents[1], data_root=args.data
    )
    from .swac_competitions import attach_venue_country as attach_swac_venue_country

    swac_country_audit = attach_swac_venue_country(swac_rows, HERE.parents[1], data_root=args.data)
    records += swac_rows
    for asset in swac_assets:
        path = Path(asset["path"])
        if path.parts[0] == "research-data":
            relative = Path(*path.parts[1:])
            asset_root, asset_path = str(relative.parent), relative.name
        else:
            asset_root, asset_path = str(swac_root.relative_to(args.data)), asset["path"]
        inventory.append(
            {
                **asset,
                "source": "swac_match_pilot",
                "path": asset_path,
                "root": asset_root,
                "license": "unresolved_research_quarantine_no_product_export",
            }
        )
    from .ayu_diary_canonical import load_batch as load_ayu_diary

    ayu_rows, ayu_audit, ayu_assets = load_ayu_diary(HERE.parents[1], unit, data_root=args.data)
    from .ayu_country import REVIEW as AYU_COUNTRY_REVIEW
    from .ayu_country import attach as attach_ayu_country

    ayu_country_audit = attach_ayu_country(ayu_rows, args.data)
    ayu_country_review = json.loads(AYU_COUNTRY_REVIEW.read_text())
    ayu_assets.append(
        {
            **ayu_country_review["raw_asset"],
            "path": str(
                Path(ayu_country_review["raw_root"]) / ayu_country_review["raw_asset"]["path"]
            ),
            "source": "ayu_personal_annual_diary",
            "license": "government_reference_research_review",
            "product_export_enabled": False,
        }
    )
    records += ayu_rows
    for asset in ayu_assets:
        relative = Path(asset["path"])
        inventory.append({**asset, "root": str(relative.parent), "path": relative.name})
    from .gunma_session_bridge import load_batch as load_gunma_sessions

    gunma_rows, gunma_audit, gunma_assets = load_gunma_sessions(args.data, unit)
    for row in gunma_rows:
        row["context"]["source_archive_country_is_not_fishing_country"] = True
    records += gunma_rows
    for asset in gunma_assets:
        relative = Path(asset["path"])
        inventory.append({**asset, "root": str(relative.parent), "path": relative.name})
    from .casting_ayu_outing_qualification import load_extension as load_casting_outings

    casting_overlays, casting_outing_audit, casting_reused_assets = load_casting_outings(
        unit, records, root=HERE.parents[1], data_root=args.data
    )
    registered_asset_sha256 = {asset["sha256"] for asset in inventory}
    if any(
        asset["sha256"] not in registered_asset_sha256
        and not asset.get("auxiliary_primary_profile_evidence")
        for asset in casting_reused_assets
    ):
        raise ValueError("Casting qualification introduced an unregistered report asset")
    casting_replacements = {}
    for row in casting_overlays:
        key = (row["source_id"], row["unit_key"])
        if key in casting_replacements:
            raise ValueError("Repeated Casting qualification destination")
        if row["context"].get("reported_fishing_outing_session"):
            if row.get("target_group_override") not in (None, "herbivores"):
                raise ValueError("Casting river profile conflicts with existing target group")
            row["target_taxa"] = sorted(set(row["target_taxa"]) | {"Plecoglossus altivelis"})
            row["target_group_override"] = "herbivores"
            row["context"]["source_table_and_selected_quantity_are_not_additive"] = True
        casting_replacements[key] = row
    matched_casting = 0
    for position, row in enumerate(records):
        key = (row["source_id"], row["unit_key"])
        if key in casting_replacements:
            records[position] = casting_replacements.pop(key)
            matched_casting += 1
    if casting_replacements or matched_casting != len(casting_overlays):
        raise ValueError("Casting qualification destination missing")
    from .katsuki_cached_canonical import load_batch as load_katsuki_sessions

    katsuki_rows, katsuki_audit, katsuki_assets = load_katsuki_sessions(
        args.data,
        unit,
        actor_hmac_key=(args.data / "katsuki-ayu-pilot-20261130/actor-hmac.key").read_bytes(),
    )
    from .katsuki_country_review import attach_review as attach_katsuki_country

    katsuki_country_path = HERE / "katsuki_country_review_20261201.json"
    katsuki_country_review = json.loads(katsuki_country_path.read_text())
    country_root = args.data / "katsuki-country-reference-20261201"
    for asset in katsuki_country_review["reference_assets"]:
        raw = (country_root / asset["path"]).read_bytes()
        if len(raw) != asset["bytes"] or hashlib.sha256(raw).hexdigest() != asset["sha256"]:
            raise ValueError("Katsuki primary country reference changed")
    katsuki_rows = attach_katsuki_country(katsuki_rows, katsuki_country_path)
    katsuki_audit["country_reference_units"] = sum(r["country"] == "JP" for r in katsuki_rows)
    katsuki_audit["country_review_sha256"] = hashlib.sha256(
        katsuki_country_path.read_bytes()
    ).hexdigest()
    for row in katsuki_rows:
        context = row["context"]
        if row["rate_ready"] and context.get("actor_hmac_private") and row["local_date"]:
            cluster = canonical(
                [
                    row["source_id"],
                    context["actor_hmac_private"],
                    row["local_date"],
                    context.get("source_river_label"),
                ]
            )
            context["probable_shared_outing_cluster_hash"] = hashlib.sha256(
                cluster.encode()
            ).hexdigest()
            context["probable_shared_outing_cluster_basis"] = (
                "conservative_same_reported_actor_label_day_river_not_proven_identity_or_duplicate"
            )
            context["ecological_independence_established"] = False
    katsuki_audit["ready_conservative_actor_day_river_clusters"] = len(
        {
            row["context"].get("probable_shared_outing_cluster_hash", row["unit_key"])
            for row in katsuki_rows
            if row["rate_ready"]
        }
    )
    country_reference_sha256 = {
        evidence["primary_asset_sha256"]
        for evidence in katsuki_country_review["reviewed_exact_labels"].values()
    }
    for asset in katsuki_country_review["reference_assets"]:
        if asset["sha256"] in country_reference_sha256:
            katsuki_assets.append(
                {
                    **asset,
                    "path": str(Path("katsuki-country-reference-20261201") / asset["path"]),
                    "source": "katsuki_ayu_cached",
                    "license": "government_river_reference_research_review",
                    "role": "country_only_reference_not_fishing_point",
                    "product_export_enabled": False,
                }
            )
    records += katsuki_rows
    for asset in katsuki_assets:
        relative = Path(asset["path"])
        inventory.append({**asset, "root": str(relative.parent), "path": relative.name})
    from .noaa_2000_2004_sessions import load_batch as load_noaa_2000_2004

    earliest_rows, earliest_audit, earliest_assets = load_noaa_2000_2004(
        HERE.parents[1], unit, data_root=args.data
    )
    earliest_identities = {(row["source_id"], row["unit_key"]) for row in records}
    if any((row["source_id"], row["unit_key"]) in earliest_identities for row in earliest_rows):
        raise ValueError("Earliest historical cohort overlaps an existing source identity")
    records += earliest_rows
    inventory += [{**asset, "root": "noaa-2000-2004-pilot-20261201"} for asset in earliest_assets]
    from .noaa_2005_2009_sessions import load_batch as load_noaa_2005_2009

    oldest_rows, oldest_audit, oldest_assets = load_noaa_2005_2009(
        HERE.parents[1], unit, data_root=args.data
    )
    oldest_identities = {(row["source_id"], row["unit_key"]) for row in records}
    if any((row["source_id"], row["unit_key"]) in oldest_identities for row in oldest_rows):
        raise ValueError("Older historical cohort overlaps an existing source identity")
    records += oldest_rows
    inventory += [{**asset, "root": "noaa-2005-2009-pilot-20261201"} for asset in oldest_assets]
    from .noaa_2010_2014_sessions import load_batch as load_noaa_2010_2014

    earlier_rows, earlier_audit, earlier_assets = load_noaa_2010_2014(
        HERE.parents[1], unit, data_root=args.data
    )
    earlier_identities = {(row["source_id"], row["unit_key"]) for row in records}
    if any((row["source_id"], row["unit_key"]) in earlier_identities for row in earlier_rows):
        raise ValueError("Earlier historical cohort overlaps an existing source identity")
    records += earlier_rows
    inventory += [{**asset, "root": "noaa-2010-2014-pilot-20261130"} for asset in earlier_assets]
    from .noaa_2015_2019_sessions import load_batch as load_noaa_combined_mixed

    combined_rows, combined_audit, combined_assets = load_noaa_combined_mixed(
        HERE.parents[1], unit, data_root=args.data
    )
    existing_identities = {(row["source_id"], row["unit_key"]) for row in records}
    if any((row["source_id"], row["unit_key"]) in existing_identities for row in combined_rows):
        raise ValueError("Combined historical cohort overlaps an existing source identity")
    records += combined_rows
    inventory += [{**asset, "root": "noaa-2015-2019-pilot-20261130"} for asset in combined_assets]
    from .noaa_2015_2019_carp_channel_addon import apply_overlays as apply_combined_addon
    from .noaa_2015_2019_carp_channel_addon import load_extension as load_combined_addon

    addon_rows, addon_overlays, addon_audit, addon_assets = load_combined_addon(
        unit, records, root=HERE.parents[1], data_root=args.data
    )
    if addon_assets:
        raise ValueError("Offline combined addon must reuse the registered archive")
    addon_audit["taxonomy_overlays_applied"] = apply_combined_addon(records, addon_overlays)
    records += addon_rows
    from .noaa_2015_2019_mugil_addon import apply_overlays as apply_combined_mugil
    from .noaa_2015_2019_mugil_addon import load_extension as load_combined_mugil

    mugil_rows, mugil_overlays, mugil_audit, mugil_assets = load_combined_mugil(
        unit, records, root=HERE.parents[1], data_root=args.data
    )
    if mugil_assets:
        raise ValueError("Offline mullet addon must reuse the registered archive")
    mugil_audit["taxonomy_overlays_applied"] = apply_combined_mugil(records, mugil_overlays)
    records += mugil_rows
    from .uk_carp_weight_event_qualification import load_batch as load_ukcp_weight_events

    ukcp_rows, ukcp_audit, ukcp_assets = load_ukcp_weight_events(args.data, HERE.parents[1], unit)
    records += ukcp_rows
    for asset in ukcp_assets:
        relative = Path(asset["path"])
        inventory.append(
            {
                **asset,
                "root": str(relative.parent),
                "path": relative.name,
                "source": "uk_carp_promotions_pilot",
                "license": "source_specific_factual_research_quarantine",
                "product_export_enabled": False,
            }
        )
    from .noaa_mixed_extension import apply_overlays as apply_noaa_mixed_extension
    from .noaa_mixed_extension import load_extension as load_noaa_mixed_extension

    mixed_rows, mixed_overlays, mixed_audit, mixed_assets = load_noaa_mixed_extension(
        unit, records, root=HERE.parents[1], data_root=args.data
    )
    if any(a["sha256"] not in {x["sha256"] for x in inventory} for a in mixed_assets):
        raise ValueError("Mixed extension introduced an unregistered archive")
    mixed_audit["taxonomy_overlays_applied"] = apply_noaa_mixed_extension(records, mixed_overlays)
    records += mixed_rows
    country_by_source = {
        s["id"]: s.get("country")
        for s in first["sources"] + second["sources"] + regional["sources"]
    }
    for row in records:
        if row["country"] is None and not row["context"].get(
            "source_archive_country_is_not_fishing_country"
        ):
            row["country"] = country_by_source.get(row["source_id"])
    records = deduplicate(records)
    from .escanaba_covariates import attach_reviewed_context

    escanaba_covariates_audit = attach_reviewed_context(
        records,
        args.data / "session-expansion/escanaba2021/incidental.csv",
        args.data / "escanaba-covariates-20261130/article.html",
    )
    from .bunbun_scope_batch2 import apply_overlay as apply_bunbun_scope_batch2
    from .bunbun_scope_batch2 import load_overlay as load_bunbun_scope_batch2

    bunbun_scope_rows, bunbun_scope_audit, bunbun_scope_assets = load_bunbun_scope_batch2(
        HERE.parents[1]
    )
    inventory_sha256 = {asset.get("sha256") for asset in inventory}
    if any(asset["sha256"] not in inventory_sha256 for asset in bunbun_scope_assets):
        raise ValueError("Bunbun scope review must reuse existing source assets")
    bunbun_scope_audit["attached_to_original_reports"] = apply_bunbun_scope_batch2(
        records, bunbun_scope_rows
    )
    kishinami_scope_rows, kishinami_scope_audit = load_kishinami_scope_review(
        kishinami_candidate_root
    )
    kishinami_scope_audit["attached_to_original_reports"] = apply_kishinami_scope_reviews(
        records, kishinami_scope_rows
    )
    narrative_reviews, fishingsib_review_audit, narrative_assets = load_fishingsib_narrative_review(
        batch_root, unit
    )
    if narrative_assets:
        raise ValueError("FishingSib narrative review must reuse existing assets")
    fishingsib_review_audit["attached_to_original_reports"] = apply_fishingsib_narrative_reviews(
        records, narrative_reviews
    )
    fishingsib_rows = [row for row in records if row["source_id"] == "fishingsib2026"]
    fishingsib_views, fishingsib_audit = prepare_fishingsib(fishingsib_rows)
    for row, view in zip(fishingsib_rows, fishingsib_views, strict=True):
        if (row["source_id"], row["unit_key"]) != (view["source_id"], view["unit_key"]):
            raise ValueError("FishingSib preparation identity mismatch")
        row["context"]["field_preparation"] = view
    from .cross_source_lake_overlay import attach as attach_reviewed_lake_references

    cross_source_lake_audit = attach_reviewed_lake_references(
        records, HERE.parents[1], data_root=args.data
    )
    from .retailer_lake_overlay_v2 import attach as attach_retailer_lake_references_v2

    retailer_lake_v2_audit = attach_retailer_lake_references_v2(
        records, HERE.parents[1], data_root=args.data
    )
    from .retailer_geography_review import apply as apply_retailer_geography_review

    retailer_geography_audit = apply_retailer_geography_review(records)
    from .casting_prefecture_review import attach as attach_casting_prefecture_countries

    casting_prefecture_audit = attach_casting_prefecture_countries(records, HERE.parents[1])
    from .retailer_weather_overlay_v2 import attach_weather as attach_retailer_weather_v2

    retailer_weather_v2_audit = attach_retailer_weather_v2(
        records, args.data / "retailer-weather-v2-20261130"
    )
    anchors_path = HERE / "enrichment_anchors.json"
    anchor_count = apply_anchors(records, json.loads(anchors_path.read_text())["anchors"])
    weather_rows = (
        enrich_weather(records, args.data / "pooled-corpus/weather-cache") if args.weather else 0
    )
    report = summarise(records, json.loads(PROFILES.read_text()), second["groups"])
    report.update(
        {
            "format": "fishtactix.pooled-corpus-audit/v1",
            "expansion_batch": batch_audit,
            "field_surveys": field_audit,
            "lure_trials": lure_audit,
            "pole_skill": pole_audit,
            "wdfw_inland": wdfw_audit,
            "everglades": nps_audit,
            "japan_reports": japan_audit,
            "nies_fish": nies_audit,
            "belgium": belgium_audit,
            "israfish": israfish_audit,
            "cefas_creel": cefas_audit,
            "escanaba_source_covariates": escanaba_covariates_audit,
            "cefas_preparation": cefas_preparation_audit,
            "cefas_session_review_sha256": hashlib.sha256(
                (HERE / "cefas_session_review.json").read_bytes()
            ).hexdigest(),
            "noaa_sessions": noaa_audit,
            "noaa_target_review": noaa_target_audit,
            "noaa_historical_pilot": historical_audit,
            "noaa_trait_extension": trait_audit,
            "noaa_recent_pilot": recent_audit,
            "ayu_personal_annual_diary": ayu_audit,
            "ayu_country_context": ayu_country_audit,
            "gunma_personal_ayu": gunma_audit,
            "casting_ayu_reported_outings": casting_outing_audit,
            "casting_ayu_reported_outing_review_sha256": hashlib.sha256(
                (HERE / "casting_ayu_outing_qualification_review.json").read_bytes()
            ).hexdigest(),
            "katsuki_cached_ayu": katsuki_audit,
            "katsuki_session_bridge_review_sha256": hashlib.sha256(
                (HERE / "katsuki_cached_canonical_20261130.json").read_bytes()
            ).hexdigest(),
            "noaa_combined_2000_2004_six_targets": earliest_audit,
            "noaa_combined_2000_2004_review_sha256": hashlib.sha256(
                (HERE / "noaa_2000_2004_sessions.json").read_bytes()
            ).hexdigest(),
            "noaa_combined_2005_2009_six_targets": oldest_audit,
            "noaa_combined_2005_2009_review_sha256": hashlib.sha256(
                (HERE / "noaa_2005_2009_sessions.json").read_bytes()
            ).hexdigest(),
            "noaa_combined_2010_2014_six_targets": earlier_audit,
            "noaa_combined_2010_2014_review_sha256": hashlib.sha256(
                (HERE / "noaa_2010_2014_sessions.json").read_bytes()
            ).hexdigest(),
            "noaa_combined_2015_2019_mixed": combined_audit,
            "noaa_combined_2015_2019_carp_channel": addon_audit,
            "noaa_combined_2015_2019_mugil": mugil_audit,
            "noaa_combined_2015_2019_mugil_review_sha256": hashlib.sha256(
                (HERE / "noaa_2015_2019_mugil_addon.json").read_bytes()
            ).hexdigest(),
            "noaa_combined_2015_2019_carp_channel_review_sha256": hashlib.sha256(
                (HERE / "noaa_2015_2019_carp_channel_addon.json").read_bytes()
            ).hexdigest(),
            "noaa_combined_2015_2019_review_sha256": hashlib.sha256(
                (HERE / "noaa_2015_2019_sessions.json").read_bytes()
            ).hexdigest(),
            "ukcp_weight_events": ukcp_audit,
            "ukcp_weight_event_qualification_review_sha256": hashlib.sha256(
                (HERE / "uk_carp_weight_event_qualification_review.json").read_bytes()
            ).hexdigest(),
            "noaa_mixed_exact_target_extension": mixed_audit,
            "noaa_mixed_exact_target_review_sha256": hashlib.sha256(
                (HERE / "noaa_mixed_extension.json").read_bytes()
            ).hexdigest(),
            "gunma_session_bridge_review_sha256": hashlib.sha256(
                (HERE / "gunma_session_bridge_20261130.json").read_bytes()
            ).hexdigest(),
            "ayu_personal_annual_diary_review_sha256": hashlib.sha256(
                (HERE / "ayu_diary_canonical.json").read_bytes()
            ).hexdigest(),
            "noaa_recent_snapshot_sha256": hashlib.sha256(
                NOAA_RECENT_SNAPSHOT.read_bytes()
            ).hexdigest(),
            "noaa_trait_extension_review_sha256": hashlib.sha256(
                (HERE / "noaa_trait_extension.json").read_bytes()
            ).hexdigest(),
            "noaa_historical_snapshot_sha256": hashlib.sha256(
                historical_snapshot_path.read_bytes()
            ).hexdigest(),
            "noaa_target_review_sha256": hashlib.sha256(NOAA_REVIEW.read_bytes()).hexdigest(),
            "japan_preparation": japan_preparation_audit,
            "japan_target_review_sha256": hashlib.sha256(JAPAN_REVIEW.read_bytes()).hexdigest(),
            "fishingsib_preparation": fishingsib_audit,
            "fishingsib_narrative_review": fishingsib_review_audit,
            "fishingsib_narrative_review_sha256": hashlib.sha256(
                (HERE / "fishingsib_narrative_review.json").read_bytes()
            ).hexdigest(),
            "cross_source_lake_references": cross_source_lake_audit,
            "retailer_lake_references_v2": retailer_lake_v2_audit,
            "retailer_geography_review": retailer_geography_audit,
            "casting_prefecture_countries": casting_prefecture_audit,
            "retailer_weather_v2": retailer_weather_v2_audit,
            "bunbun_scope_batch2": bunbun_scope_audit,
            "swac_competitions": swac_audit,
            "swac_venue_countries": swac_country_audit,
            "japan_waterbody_anchors": japan_anchor_audit,
            "japan_waterbody_anchors_sha256": hashlib.sha256(
                japan_anchor_path.read_bytes()
            ).hexdigest(),
            "japan_scope": japan_scope_audit,
            "japan_scope_batch2": japan_scope_batch2_audit,
            "japan_scope_batch3": japan_scope_batch3_audit,
            "japan_scope_batch4": japan_scope_batch4_audit,
            "japan_scope_batch5": japan_scope_batch5_audit,
            "japan_scope_batch6": japan_scope_batch6_audit,
            "japan_scope_batch7": japan_scope_batch7_audit,
            "japan_scope_batch7_review_sha256": hashlib.sha256(
                JAPAN_SCOPE_BATCH7_REVIEW.read_bytes()
            ).hexdigest(),
            "japan_scope_batch7_selection_sha256": hashlib.sha256(
                JAPAN_SCOPE_BATCH7_SELECTION.read_bytes()
            ).hexdigest(),
            "himemasu_monthly_import": himemasu_audit,
            "japan_scope_batch6_review_sha256": hashlib.sha256(
                JAPAN_SCOPE_BATCH6_REVIEW.read_bytes()
            ).hexdigest(),
            "japan_scope_batch6_selection_sha256": hashlib.sha256(
                JAPAN_SCOPE_BATCH6_SELECTION.read_bytes()
            ).hexdigest(),
            "japan_scope_batch5_review_sha256": hashlib.sha256(
                JAPAN_SCOPE_BATCH5_REVIEW.read_bytes()
            ).hexdigest(),
            "japan_scope_batch5_selection_sha256": hashlib.sha256(
                JAPAN_SCOPE_BATCH5_SELECTION.read_bytes()
            ).hexdigest(),
            "japan_scope_batch4_review_sha256": hashlib.sha256(
                JAPAN_SCOPE_BATCH4_REVIEW.read_bytes()
            ).hexdigest(),
            "japan_scope_batch3_review_sha256": hashlib.sha256(
                JAPAN_SCOPE_BATCH3_REVIEW.read_bytes()
            ).hexdigest(),
            "japan_probable_shared_outing_groups": japan_shared_outing_groups,
            "japan_scope_batch2_review_sha256": hashlib.sha256(
                JAPAN_SCOPE_BATCH2_REVIEW.read_bytes()
            ).hexdigest(),
            "japan_scope_review_sha256": hashlib.sha256(
                JAPAN_SCOPE_REVIEW.read_bytes()
            ).hexdigest(),
            "eurasia_pilot": eurasia_audit,
            "ukraine_additional_review": ukraine_audit,
            "ukraine_third_review": ukraine_batch3_audit,
            "ukraine_third_review_sha256": hashlib.sha256(
                (HERE / "ukraine_facts_batch3.json").read_bytes()
            ).hexdigest(),
            "ukraine_preparation": ukraine_preparation_audit,
            "ukraine_target_review_sha256": hashlib.sha256(
                UKRAINE_TARGET_REVIEW.read_bytes()
            ).hexdigest(),
            "marukyu_pilot": marukyu_audit,
            "ru_ua_target_reports": targets_audit,
            "kishinami_target_reports": kishinami_audit,
            "bunbun_target_reports": bunbun_audit,
            "retailer_continuations": continuation_audits,
            "bunbun_continuations": bunbun_continuation_audits,
            "bunbun_candidates": bunbun_candidate_audit,
            "bunbun_candidate_snapshot_sha256": hashlib.sha256(
                bunbun_candidate_path.read_bytes()
            ).hexdigest(),
            "kishinami_candidates": kishinami_candidate_audit,
            "kishinami_scope_review": kishinami_scope_audit,
            "kishinami_scope_review_sha256": hashlib.sha256(
                (HERE / "kishinami_scope_review.json").read_bytes()
            ).hexdigest(),
            "kishinami_candidate_snapshot_sha256": hashlib.sha256(
                kishinami_candidate_path.read_bytes()
            ).hexdigest(),
            "ukraine_additional_review_sha256": hashlib.sha256(
                (HERE / "ukraine_facts_batch2.json").read_bytes()
            ).hexdigest(),
            "missing_existing_datasets": missing,
            "kaunas_status": kaunas_status,
            "source_assets": len(inventory),
            "source_bytes": sum(a["bytes"] for a in inventory),
            "prepared_input_sha256": hashes,
            "profiles_sha256": hashlib.sha256(PROFILES.read_bytes()).hexdigest(),
            "regional_transcription_sha256": hashlib.sha256(
                transcription_path.read_bytes()
            ).hexdigest(),
            "reported_depth_range_units": sum(
                "source_depth_range_m" in r["context"] for r in records
            ),
            "weather_context_rows": weather_rows,
            "reviewed_anchor_units": anchor_count,
            "enrichment_anchors_sha256": hashlib.sha256(anchors_path.read_bytes()).hexdigest(),
            "waterbody_mean_depth_context_units": sum(
                "waterbody_context" in r["context"] for r in records
            ),
            "weather_anchor_units": sum(
                enrichment_readiness(r)["daily_weather_context"] for r in records
            ),
            "hourly_weather_ready_units": sum(
                enrichment_readiness(r)["hourly_weather"] for r in records
            ),
            "quotas_achieved": all(g["eurasia_remaining"] == 0 for g in report["groups"].values()),
            "worldwide_quotas_achieved": all(
                g["worldwide_remaining"] == 0 for g in report["groups"].values()
            ),
            "archived_only": {
                "covid2023": "Municipality-day aggregates, not individual sessions; rights pending.",
                "banyuls2020_families": "Overlapping family-level rate view, not added as new trips.",
                "salmon2015_dataset5": "Overlapping capture view, not counted twice.",
                "ru_baikal2025": "Paper aggregate context; 550 reported interviews are not downloaded raw sessions.",
                "ru_ponoi2024": "Paper annual/weekly context, not individual trips.",
                "ru_primorye2025": "Table 1 transcribed separately: 30 rod trials and 10 net controls, taxa unresolved.",
            },
        }
    )
    write_store(args.data / "pooled-corpus/corpus.sqlite", records, inventory)
    session_corpus.write_json(args.data / "pooled-corpus/audit.json", report)
    print(json.dumps(report, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
