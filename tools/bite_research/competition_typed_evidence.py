"""Offline competition outcome/exposure audit, retaining incompatible source grains."""

from __future__ import annotations

import csv
import hashlib
import io
import json
import math
import re
import zipfile
from collections import Counter
from datetime import datetime
from decimal import Decimal
from pathlib import Path

from . import israfish, swac_competitions

REVIEW = Path(__file__).with_name("competition_typed_evidence_review.json")


def sha(raw):
    return hashlib.sha256(raw).hexdigest()


def source_props(document):
    """Recover public embedded frontend properties, not an administrative endpoint."""
    chunks = []
    for match in re.finditer(r"self\.__next_f\.push\((\[.*?\])\)", document, re.S):
        value = json.loads(match[1])
        if len(value) > 1 and isinstance(value[1], str):
            chunks.append(value[1])
    found = []

    def walk(value):
        if isinstance(value, dict):
            if "initialTournament" in value and "regulations" in value:
                found.append(value)
            else:
                for child in value.values():
                    walk(child)
        elif isinstance(value, list):
            for child in value:
                walk(child)

    for line in "".join(chunks).splitlines():
        _, _, text = line.partition(":")
        try:
            walk(json.loads(text))
        except json.JSONDecodeError:
            continue
    if len(found) != 1:
        raise ValueError("Public source tournament properties are ambiguous")
    return found[0]


def qualify(record):
    """Outcome and exposure masks are independent; unknown features never mean zero."""
    mass = record["response"].get("mass_kg")
    if mass is not None and (isinstance(mass, bool) or not math.isfinite(mass) or mass < 0):
        raise ValueError("Invalid competition mass")
    if (
        record["response"]["status"] in {"did_not_weigh_unknown_catch", "blank_unknown"}
        and mass is not None
    ):
        raise ValueError("DNW or missing observation cannot create zero mass")
    duration = record["exposure"].get("reported_elapsed_seconds")
    if duration is not None and (
        isinstance(duration, bool) or not math.isfinite(duration) or duration <= 0
    ):
        raise ValueError("Invalid reported duration")
    basis = record["exposure"]["basis"]
    if basis == "planned_schedule_only" and duration is not None:
        raise ValueError("A planned schedule cannot masquerade as observed reported elapsed")
    usable_duration = (
        duration is not None
        and basis
        in {
            "retrospective_source_reported_event_duration",
            "source_confirmed_completed_official_clock",
        }
        and record["closure"]["completed_source_supported"]
    )
    usable_weight = (
        mass is not None and record["response"]["status"] == "published_competition_weight_score"
    )
    grain = record["grain"]
    return record | {
        "outcome_usable_as_published_weight_score": usable_weight,
        "usable_team_event_weight_per_source_reported_clock": usable_weight
        and usable_duration
        and grain == "team_event",
        "usable_participant_event_weight_per_source_reported_clock": usable_weight
        and usable_duration
        and grain == "participant_event",
        "usable_event_aggregate_weight_per_source_reported_duration": usable_weight
        and usable_duration
        and grain == "competition_event_aggregate",
        "published_score_mass_kg_per_reported_event_hour": mass * 3600 / duration
        if usable_weight and usable_duration
        else None,
        "reported_clock_is_net_active_effort": False,
        "fish_count_inferred_from_mass": False,
        "quota_added": 0,
        "binary_bite_probability_supported": False,
    }


def _factory(source, key, kind, region, waterbody, **values):
    return dict(
        source_id=source, unit_key=key, kind=kind, region=region, waterbody_key=waterbody, **values
    )


def _base(source, key, event, grain, response, binding):
    return dict(
        source_id=source,
        source_outcome_id=sha((source + ":" + key).encode()),
        event_cluster_id=source + ":" + event,
        grain=grain,
        response=response,
        source_binding=binding,
        exposure={
            "basis": "not_reported",
            "reported_elapsed_seconds": None,
            "actual_start": None,
            "actual_end": None,
        },
        closure={"completed_source_supported": True},
        unknown_covariates={
            "dissolved_oxygen": None,
            "fishing_point_depth": None,
            "vegetation": None,
            "net_active_rod_time": None,
        },
        shared_event_requires_grouped_validation=True,
    )


def audit(project_root, data_root, review=None):
    """Read pinned existing cohorts, return private typed rows and public aggregate audit."""
    project_root, data_root = Path(project_root), Path(data_root)
    review = review or json.loads(REVIEW.read_text())
    for pin in review["public_dependency_pins"]:
        if sha((project_root / pin["path"]).read_bytes()) != pin["sha256"]:
            raise ValueError("Source parser/catalogue dependency changed")
    assets = {}
    for asset in review["assets"]:
        path = Path(asset["path"])
        if path.is_absolute() or ".." in path.parts or path.parts[0] != "research-data":
            raise ValueError("Unsafe competition source path")
        raw = data_root.joinpath(*path.parts[1:]).read_bytes()
        if len(raw) != asset["bytes"] or sha(raw) != asset["sha256"]:
            raise ValueError("Pinned competition source changed")
        assets[asset["path"]] = asset
    result = []
    israel, isra_audit, _ = israfish.load_batch(data_root / "israfish-20261130", _factory)
    isra_catalogue = json.loads(
        (project_root / "tools/bite_research/israfish_sources.json").read_text()
    )
    isra_events = {e["id"]: e for e in isra_catalogue["events"]}
    for row in israel:
        context, outcome = row["context"], row["outcomes"]["source_scored_catch"]
        event = isra_events[context["competition_id"]]
        path = "research-data/israfish-20261130/" + event["path"]
        r = _base(
            "israfish_competitions",
            row["unit_key"],
            context["competition_id"],
            "team_event" if row["kind"] == "competition_team" else "participant_event",
            {
                "status": "published_competition_weight_score",
                "mass_kg": outcome["mass_kg"],
                "recorded_fish_count": outcome["count"],
                "count_basis": "source_scored_fish_not_all_catches",
            },
            {
                "source_url": event["url"],
                "asset_sha256": assets[path]["sha256"],
                "locator": "#results_table; participant_unit_id source link; fish/weight columns and control totals",
            },
        )
        r["team_or_participant_cluster_id"] = sha(
            (r["event_cluster_id"] + ":" + context["participant_unit_id"]).encode()
        )
        r["closure"] = {
            "completed_source_supported": event["status"] == "Завершён",
            "basis": "published_completed_event_status_and_final_results",
            "status_locator": "index-all tournament card",
        }
        r["calendar_only_dates"] = [event["start"], event["end"]]
        r["source_metadata_notes"] = event.get("quality_notes", [])
        r["protocol"] = {
            "declared_target_taxa": None,
            "minimum_eligible_mass_kg": None,
            "minimum_eligible_length_cm": None,
            "scoring_thresholds": "unreviewed_for_historical_event",
            "time_of_result_update_is_not_fishing_end": True,
        }
        result.append(qualify(r))
    protocol_path = "research-data/group-collection/regional-screen/livefish-current-protocol.json"
    html_path = "research-data/group-collection/regional-screen/livefish-stalker.html"
    protocol = json.loads(data_root.joinpath(*Path(protocol_path).parts[1:]).read_text())
    props = source_props(data_root.joinpath(*Path(html_path).parts[1:]).read_text())
    tournament, rules = protocol["tournament"], props["regulations"]
    if (
        tournament["status"] != "FINISHED"
        or tournament["id"] != props["initialTournament"]["id"]
        or tournament["slug"] != props["slug"]
    ):
        raise ValueError("Ukraine final protocol does not match published event properties")
    if {t["team"]["id"] for t in protocol["teams"]} != {t["id"] for t in props["initialTeams"]}:
        raise ValueError("Ukraine final roster does not match source roster")
    seen_fish, seen_teams = set(), set()
    for team in protocol["teams"]:
        team_id = team["team"]["id"]
        if team_id in seen_teams:
            raise ValueError("Duplicate competition team")
        seen_teams.add(team_id)
        fish = team["fish"]
        if team["fishCount"] != len(fish) or sum(Decimal(f["weight"]) for f in fish) != Decimal(
            team["totalWeight"]
        ):
            raise ValueError("Ukraine final team count/mass control mismatch")
        for f in fish:
            if f["id"] in seen_fish:
                raise ValueError("Fish repeated across teams")
            seen_fish.add(f["id"])
        r = _base(
            "ua_livefish_pilot",
            team_id,
            tournament["slug"],
            "team_event",
            {
                "status": "published_competition_weight_score",
                "mass_kg": float(Decimal(team["totalWeight"])),
                "recorded_fish_count": len(fish),
                "count_basis": "source_weighed_scoring_fish_not_all_catches",
                "observed_species_codes": dict(Counter(f["species"]["code"] for f in fish)),
            },
            {
                "source_url": "https://livefish.ai/tournaments/" + tournament["slug"],
                "asset_sha256": assets[protocol_path]["sha256"],
                "locator": "teams[].team.id /fishCount /totalWeight /fish[].id; tournament.status",
            },
        )
        r["team_or_participant_cluster_id"] = sha((r["event_cluster_id"] + ":" + team_id).encode())
        r["exposure"] = {
            "basis": "planned_schedule_only",
            "reported_elapsed_seconds": None,
            "actual_start": None,
            "actual_end": None,
            "planned_start": rules["tournamentStartAt"],
            "planned_end": rules["tournamentFinishAt"],
            "planned_seconds_not_actual_exposure": (
                datetime.fromisoformat(rules["tournamentFinishAt"])
                - datetime.fromisoformat(rules["tournamentStartAt"])
            ).total_seconds(),
        }
        r["closure"] = {
            "completed_source_supported": True,
            "basis": "tournament.status_FINISHED_and_final_protocol",
        }
        r["protocol"] = {
            "declared_scorable_species_codes": tournament["scoringFishSpecies"],
            "scoring_format": rules["scoringFormat"],
            "minimum_eligible_mass_kg": float(rules["minimumFishWeightKg"]),
            "minimum_eligible_length_cm": None,
            "rods_allowed": rules["rodsAllowedCount"],
            "allowed_team_size_range": [rules["minTeamMembersCount"], rules["maxTeamMembersCount"]],
            "observed_team_size": None,
            "source_html_sha256": assets[html_path]["sha256"],
            "locator": "public regulations; tournamentStartAt/tournamentFinishAt are schedule fields",
            "weighing_startedAt_is_not_fishing_startedAt": True,
        }
        r["weighed_at_range_not_capture_window"] = (
            [min(f["weighedAt"] for f in fish), max(f["weighedAt"] for f in fish)] if fish else None
        )
        result.append(qualify(r))
    if len(seen_fish) != protocol["summary"]["fishCount"] or sum(
        Decimal(t["totalWeight"]) for t in protocol["teams"]
    ) != Decimal(protocol["summary"]["totalWeight"]):
        raise ValueError("Ukraine event count/mass control mismatch")
    spain_root = data_root / "session-expansion/iznajar2026"
    readme = (spain_root / "README.md").read_text()
    if "All competitions lasted 4 h." not in readme:
        raise ValueError("Retrospective competition-duration source statement changed")
    with zipfile.ZipFile(spain_root / "zenodo_deposit.zip") as archive:
        contests = list(
            csv.DictReader(io.StringIO(archive.read("data/competitions_2008_2025.csv").decode()))
        )
        counts = list(
            csv.DictReader(
                io.StringIO(archive.read("data/competition_counts_2008_2025.csv").decode())
            )
        )
    by_date = {r["contest_date"]: r for r in counts}
    if len(by_date) != len(counts) or len({r["contest_date"] for r in contests}) != len(contests):
        raise ValueError("Duplicate event aggregate rows")
    for row in contests:
        count = by_date.get(row["contest_date"])
        if count and (
            row["anglers"] != count["anglers"]
            or Decimal(row["total_kg"]) != Decimal(count["total_kg"])
        ):
            raise ValueError("Spain species-count join conflicts with event aggregate")
        r = _base(
            "iznajar2026",
            row["contest_date"],
            row["contest_date"],
            "competition_event_aggregate",
            {
                "status": "published_competition_weight_score",
                "mass_kg": float(Decimal(row["total_kg"])),
                "source_species_counts": {
                    "Cyprinus carpio": int(count["n_carp"]),
                    "Luciobarbus sclateri": int(count["n_barbel"]),
                }
                if count
                else None,
                "count_basis": "all_event_recorded_fish_by_species_when_available_not_individual_rows",
            },
            {
                "source_url": "https://zenodo.org/records/23126098",
                "asset_sha256": assets[
                    "research-data/session-expansion/iznajar2026/zenodo_deposit.zip"
                ]["sha256"],
                "locator": "data/competitions_2008_2025.csv contest_date=" + row["contest_date"],
            },
        )
        r["team_or_participant_cluster_id"] = None
        r["published_event_date"] = row["contest_date"]
        r["source_reported_angler_participations_not_sessions"] = int(row["anglers"])
        r["source_published_mean_kg_per_angler_not_new_individual_observations"] = float(
            row["mean_kg_angler"]
        )
        r["exposure"] = {
            "basis": "retrospective_source_reported_event_duration",
            "reported_elapsed_seconds": 14400,
            "actual_start": None,
            "actual_end": None,
            "duration_source_sha256": assets[
                "research-data/session-expansion/iznajar2026/README.md"
            ]["sha256"],
            "locator": "Data dictionary: All competitions lasted4h; date exists but local start/end clocks not published",
        }
        r["closure"] = {
            "completed_source_supported": True,
            "basis": "retrospective_final_competitions_2008_2025_dataset",
        }
        r["protocol"] = {
            "declared_target_taxa": None,
            "species_with_count_columns": ["Cyprinus carpio", "Luciobarbus sclateri"],
            "minimum_eligible_mass_kg": None,
            "minimum_eligible_length_cm": None,
            "method": "standardised_angling_competition_source_description",
            "species_mass_partition": None,
            "published_date_precision_beyond_source_literal": "unverified",
        }
        result.append(qualify(r))
    swac_rows, _, _ = swac_competitions.load_batch(
        data_root / "saffron-walden-pilot-20261130", repo_root=project_root, data_root=data_root
    )
    for row in swac_rows:
        context, score = row["context"], row["outcomes"]["reported_competition_weight"]
        r = _base(
            "swac_match_pilot",
            row["unit_key"],
            context["source_event_cluster"],
            "participant_event",
            {
                "status": "published_competition_weight_score"
                if score["score_mass_kg"] is not None
                else score["status"],
                "mass_kg": score["score_mass_kg"],
                "recorded_fish_count": None,
                "count_basis": "not_reported",
                "source_weight_display": context["source_weight_display"],
            },
            {
                "asset_sha256": context["source_sheet_sha256"],
                "event_asset_sha256": context["source_event_sha256"],
                "locator": "visually checked results sheet row; anonymous reported-name HMAC; source original lb.oz token",
            },
        )
        r["team_or_participant_cluster_id"] = context["reported_participant_sha256"]
        r["closure"] = {
            "completed_source_supported": True,
            "basis": "retrospective_official_match_report_and_results_sheet",
        }
        r["protocol"] = {
            "event_broad_scoring_rule": context["source_broad_scoring_rule"],
            "historical_rule_applicability": False,
            "uncapped_physical_biomass": None,
            "minimum_eligible_mass_kg": None,
            "minimum_eligible_length_cm": None,
            "species_composition": None,
            "current_rules": "Bordeaux non-F1 carp above2lb score as2lb; finish-signal hook permits15min landing grace; no historical clock inferred",
            "dnw_is_zero": False,
        }
        result.append(qualify(r))
    summaries = {}
    for source in sorted({r["source_id"] for r in result}):
        rows = [r for r in result if r["source_id"] == source]
        summaries[source] = {
            "source_units": len(rows),
            "grain_counts": dict(Counter(r["grain"] for r in rows)),
            "event_clusters": len({r["event_cluster_id"] for r in rows}),
            "published_numeric_weight_outcomes": sum(
                r["outcome_usable_as_published_weight_score"] for r in rows
            ),
            "team_event_weight_per_reported_clock": sum(
                r["usable_team_event_weight_per_source_reported_clock"] for r in rows
            ),
            "participant_event_weight_per_reported_clock": sum(
                r["usable_participant_event_weight_per_source_reported_clock"] for r in rows
            ),
            "event_aggregate_weight_per_reported_duration": sum(
                r["usable_event_aggregate_weight_per_source_reported_duration"] for r in rows
            ),
            "source_count_available": sum(
                r["response"].get("recorded_fish_count") is not None
                or r["response"].get("source_species_counts") is not None
                for r in rows
            ),
            "explicit_zero_weight_scores_not_zero_bites": sum(
                r["response"].get("mass_kg") == 0 for r in rows
            ),
            "dnw_unknown": sum(
                r["response"]["status"] == "did_not_weigh_unknown_catch" for r in rows
            ),
        }
    return result, {
        "format": "fishtactix.competition-typed-evidence-audit/v1",
        "sources": summaries,
        "total_source_units": len(result),
        "verified_raw_assets": len(assets),
        "new_downloads": 0,
        "new_model_calls": 0,
        "quota_added": 0,
        "verification": "All raw asset bytes/SHA and old parser/catalogue pins checked; final controls preserved; no team/member/day/weighing expansion",
        "independence": "Shared events require grouped validation; anonymous within-event IDs do not establish cross-event team/person identity. Repeated venue/season still dependent.",
        "not_required_for_outcome_retention": [
            "fish_count_when_weight_is_reported",
            "measured_net_active_rod_time",
            "dissolved_oxygen",
            "point_depth",
            "vegetation",
        ],
        "limitations": "Weight is a scoring response, not fish count or bites. Planned schedules, weighing timestamps and result-update stamps are not actual fishing clocks. Competition-selected catches and unknown eligibility thresholds limit external transfer.",
    }
