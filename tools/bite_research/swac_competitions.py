"""Two manually checked score sheets; reported competition weights, not fish counts."""

from __future__ import annotations

import hashlib
import hmac
import json
import re
import unicodedata
from collections import Counter
from datetime import datetime
from decimal import Decimal
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
CATALOGUE = HERE / "swac_competitions_review.json"


def sha(raw):
    return hashlib.sha256(raw).hexdigest()


def participant_hash(name, salt):
    normalized = " ".join(unicodedata.normalize("NFKC", name).casefold().split())
    if not normalized:
        raise ValueError("Empty transcribed participant")
    return hmac.new(salt, ("swac-reported-name:" + normalized).encode(), hashlib.sha256).hexdigest()


def weight(raw):
    """Only the visually reviewed lb/oz format, never a floating-point pound token."""
    if raw == "DNW":
        return dict(
            status="did_not_weigh_unknown_catch", score_mass_kg=None, explicit_zero_score=False
        )
    if raw == "":
        return dict(status="blank_unknown", score_mass_kg=None, explicit_zero_score=False)
    match = re.fullmatch(r"(\d+)\.(\d{1,2})", raw)
    if not match:
        raise ValueError("Expected explicitly reviewed pounds.ounces source token")
    pounds, ounces = map(int, match.groups())
    if ounces >= 16:
        raise ValueError("Out-of-range ounces need new source review")
    kg = Decimal(pounds) * Decimal("0.45359237") + Decimal(ounces) * Decimal("0.028349523125")
    return dict(
        status="reported_competition_weight_score",
        score_mass_kg=float(kg),
        source_pounds=pounds,
        source_ounces=ounces,
        explicit_zero_score=kg == 0,
    )


def load_batch(raw_root, factory=None, *, catalogue=None, repo_root=ROOT, data_root=None):
    raw_root = Path(raw_root)
    repo_root = Path(repo_root)
    data_root = Path(data_root) if data_root is not None else repo_root / "research-data"
    catalogue = catalogue or json.loads(CATALOGUE.read_text())
    assets = catalogue["assets"]
    if sum(a["kind"] == "results_sheet" for a in assets) > 2:
        raise ValueError("Image count budget exceeded")
    if sum(a["bytes"] for a in assets if a["kind"] == "policy") > 200000:
        raise ValueError("Policy budget exceeded")
    if sum(a["bytes"] for a in assets if a["kind"] in {"results_sheet", "protocol"}) > 2000000:
        raise ValueError("Score/protocol budget exceeded")
    for asset in assets:
        path = Path(asset["path"])
        if path.is_absolute() or ".." in path.parts:
            raise ValueError("Unsafe source asset path")
        data = (
            data_root.joinpath(*path.parts[1:])
            if path.parts[0] == "research-data"
            else raw_root / path
        ).read_bytes()
        if len(data) != asset["bytes"] or sha(data) != asset["sha256"]:
            raise ValueError("Pinned score/event/policy asset changed")
        if asset["kind"] == "results_sheet" and not data.startswith(b"\xff\xd8"):
            raise ValueError("Expected original JPEG sheet")
    manual_raw = (raw_root / "manual-transcription.json").read_bytes()
    salt = (raw_root / "participant-salt.bin").read_bytes()
    if (
        sha(manual_raw) != catalogue["manual_transcription_sha256"]
        or len(salt) != 32
        or sha(salt) != catalogue["participant_salt_sha256"]
    ):
        raise ValueError("Private review/name pseudonymisation pin changed")
    manual = {e["event_id"]: e for e in json.loads(manual_raw)["events"]}
    if len(manual) != len(catalogue["events"]):
        raise ValueError("Manual event selection changed")
    output = []
    seen = set()
    name_hashes = []
    by_path = {a["path"]: a for a in assets}
    for event in catalogue["events"]:
        day = datetime.fromisoformat(event["local_date"]).date().isoformat()
        raw_day = event["printed_source_date"].replace("/", "-")
        printed = datetime.strptime(raw_day, "%d-%m-%y").date().isoformat()
        if day != printed:
            raise ValueError("Image printed day differs from review")
        actual = manual[event["event_id"]]
        if len(event["rows"]) != event["declared_participants"] or len(actual["rows"]) != len(
            event["rows"]
        ):
            raise ValueError("Participant roster incomplete")
        if actual.get("excluded_rows", []) != event["excluded_rows"]:
            raise ValueError("Crossed-out rows changed")
        for public, private in zip(event["rows"], actual["rows"], strict=True):
            if any(public.get(k) != v for k, v in private.items() if k != "reported_name"):
                raise ValueError("Numeric transcription differs from review")
            person = participant_hash(private["reported_name"], salt)
            if person != public["reported_participant_sha256"]:
                raise ValueError("Participant pseudonym differs")
            identity = (event["event_id"], public["row_ordinal"])
            if identity in seen:
                raise ValueError("Repeated source sheet entry")
            seen.add(identity)
            name_hashes.append(person)
            scored = weight(public["source_weight"])
            record = dict(
                source_id="swac_match_pilot",
                unit_key=event["event_id"] + ":row:" + str(public["row_ordinal"]),
                kind="competition_participant_day",
                region="Unresolved",
                waterbody_key="SWAC:source-label:" + sha(event["waterbody_source_label"].encode()),
                country=None,
                local_date=day,
                effort=None,
                effort_unit=None,
                rate_ready=False,
                target_taxa=[],
                outcomes=dict(reported_competition_weight=scored),
                context=dict(
                    source_event_cluster=event["event_id"],
                    source_row_ordinal=public["row_ordinal"],
                    source_match_peg=public["peg"],
                    reported_participant_sha256=person,
                    participant_identity_scope="HMAC_reported_name_not_verified_identity",
                    reported_name_transcription_uncertain=bool(
                        public.get("reported_name_ambiguous")
                    ),
                    source_weight_display=public["source_weight"],
                    source_rank=public.get("rank"),
                    waterbody_source_label=event["waterbody_source_label"],
                    source_sheet_sha256=by_path[event["sheet_asset"]]["sha256"],
                    source_event_sha256=by_path[event["event_asset"]]["sha256"],
                    source_broad_scoring_rule=event["source_broad_scoring_rule"],
                    reported_window_seconds=None,
                    actual_method=None,
                    fate_observed=None,
                    source_conflicts=[
                        c
                        for c in event.get("conflicts", [])
                        if c["row_ordinal"] == public["row_ordinal"]
                    ],
                    source_protocol=catalogue["protocol_review"],
                    no_fish_count_or_guild_inferred=True,
                ),
                flags=[
                    "public_club_self_selected_competition",
                    "reported_score_not_verified_uncapped_biomass",
                    "duration_unknown",
                    "source_licence_unresolved_product_export_quarantined",
                    "not_independent_session_quota",
                ],
            )
            if factory:
                values = {
                    k: v
                    for k, v in record.items()
                    if k not in {"source_id", "unit_key", "kind", "region", "waterbody_key"}
                }
                record = factory(
                    record["source_id"],
                    record["unit_key"],
                    record["kind"],
                    record["region"],
                    record["waterbody_key"],
                    **values,
                )
            output.append(record)
    audit = dict(
        participant_entries=len(output),
        event_clusters=len(catalogue["events"]),
        outcome_status=dict(
            Counter(r["outcomes"]["reported_competition_weight"]["status"] for r in output)
        ),
        explicit_zero_scores=sum(
            r["outcomes"]["reported_competition_weight"]["explicit_zero_score"] for r in output
        ),
        reported_name_hashes=len(set(name_hashes)),
        repeated_reported_name_hashes_not_independence_proof=sum(
            v > 1 for v in Counter(name_hashes).values()
        ),
        quota_added=0,
        new_network_requests=0,
    )
    return output, audit, assets


def attach_venue_country(records, root, *, data_root=None, review=None):
    """Verify official venue evidence before attaching country-only context."""
    review_path = Path(__file__).with_name("swac_venue_country_review.json")
    payload = (
        review_path.read_bytes() if review is None else json.dumps(review, sort_keys=True).encode()
    )
    review = json.loads(payload)
    recorded = Path(review["raw_root"])
    if recorded.is_absolute() or ".." in recorded.parts or recorded.parts[0] != "research-data":
        raise ValueError("Unsafe venue evidence root")
    source_root = Path(data_root or Path(root) / "research-data").joinpath(*recorded.parts[1:])
    assets = {}
    for asset in review["assets"]:
        relative = Path(asset["path"])
        if relative.is_absolute() or ".." in relative.parts:
            raise ValueError("Unsafe venue asset path")
        raw = (source_root / relative).read_bytes()
        if len(raw) != asset["bytes"] or sha(raw) != asset["sha256"]:
            raise ValueError("Venue evidence SHA/length changed")
        if asset["path"] in assets:
            raise ValueError("Duplicate venue evidence asset")
        assets[asset["path"]] = asset
    matches = {m["event_id"]: m for m in review["matches"]}
    if len(matches) != len(review["matches"]):
        raise ValueError("Duplicate venue match")
    pending = []
    for record in records:
        if record["source_id"] != "swac_match_pilot":
            continue
        context = record["context"]
        match = matches.get(context["source_event_cluster"])
        if (
            match is None
            or match["source_field"] != context["waterbody_source_label"]
            or match["event_html_sha256"] != context["source_event_sha256"]
            or match["country"] != "GB"
            or match["region"] != "Eurasia"
        ):
            raise ValueError("Competition row is not bound to reviewed venue")
        proofs = match.get("proof_assets", [match.get("proof_asset")])
        if not proofs or any(path not in assets for path in proofs):
            raise ValueError("Venue proof asset missing")
        evidence = {
            "review_sha256": sha(payload),
            "source_event_cluster": match["event_id"],
            "source_event_sha256": match["event_html_sha256"],
            "country": "GB",
            "spatial_role": "official_venue_country_only_not_angler_position",
            "proof_asset_sha256": [assets[path]["sha256"] for path in proofs],
        }
        existing = context.get("reviewed_venue_country")
        if (
            record.get("country") not in {None, "GB"}
            or record.get("region") not in {"Unresolved", "Eurasia"}
            or (existing is not None and existing != evidence)
        ):
            raise ValueError("Conflicting existing venue geography")
        pending.append((record, evidence))
    for record, evidence in pending:
        record.update(country="GB", region="Eurasia")
        record["context"]["reviewed_venue_country"] = evidence
    return {
        "confirmed_existing_entries": len(pending),
        "source_assets_verified": len(assets),
        "quota_added": 0,
        "positions_or_effort_changed": False,
    }
