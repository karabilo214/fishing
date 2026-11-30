"""Continue only the pinned Bunbun report queue in a new bounded private job."""

from __future__ import annotations

import argparse
import time
from collections import Counter
from pathlib import Path

from .bunbun_collector import Collector, allowed, describe
from .kishinami_collector import HaltCollection, sha
from .retailer_continuation import read_json, verified_asset, verify_pins, write_json

PLAN = Path("tools/bite_research/bunbun_continuation_plan_20261130.json")


def safe_card(document, url):
    try:
        return describe(document, url)
    except ValueError:
        return {
            "url": url,
            "source_sha256": sha(document),
            "parse_status": "ambiguous_structured_fields_manual_review_required",
            "masks": {
                "quantity_and_time_expressions_cooccur": False,
                "manual_personal_target_protocol_review_required": True,
                "independent_session_quota": False,
                "product_export": False,
            },
        }


def run(
    root,
    *,
    previous,
    pilot,
    catalogue,
    plan=PLAN,
    max_html=100,
    max_bytes=10_000_000,
    opener=None,
    sleeper=time.sleep,
):
    if not 0 < max_html <= 100 or not 0 < max_bytes <= 10_000_000:
        raise ValueError("Explicit continuation bounds exceeded")
    if any(root.resolve().is_relative_to(p.resolve()) for p in (previous, pilot)):
        raise ValueError("New separate root required")
    proposal = read_json(plan)
    pins = proposal["ancestor_pins"]
    verify_pins(pins)
    state = read_json(previous / "collector-state.json")
    if state.get("host_halt") or any(
        f.get("status") in (401, 403, 429) for f in state["failures"].values()
    ):
        raise HaltCollection("Ancestor host halt persists")
    if not all(p.get("same_reviewed_policy_text") for p in state["policy"].values()):
        raise HaltCollection("Ancestor policy requires review")
    seed = {}
    for asset in read_json(catalogue)["bunbun_pilot"]["assets"]:
        seed[asset["url"]] = (verified_asset(pilot, asset), asset)
    for asset in state["assets"].values():
        seed.setdefault(asset["url"], (verified_asset(previous, asset), asset))
    excluded = set(seed) | set(state["failures"]) | set(state.get("cards", {}))
    queue = proposal["queue"]
    if len({item["url"] for item in queue}) != len(queue):
        raise ValueError("Duplicate planned URLs")
    for item in queue:
        url = item["url"]
        if (
            not allowed(url)
            or "/fishing/" not in url
            or not url.rstrip("/").split("/")[-1].isdigit()
        ):
            raise ValueError("Queue contains a non-report route")
        if url in excluded:
            raise ValueError("Queue contains an ancestor URL")
    source_pins = [
        {"path": str(p), "sha256": sha(p.read_bytes())}
        for p in (
            Path("tools/bite_research/bunbun_collector.py"),
            Path("tools/bite_research/bunbun_targets.py"),
        )
    ]
    frozen = {
        "input_plan": str(plan),
        "input_plan_sha256": sha(plan.read_bytes()),
        "ancestor_pins": pins + source_pins,
        "queue": queue,
        "max_html": max_html,
        "max_bytes": max_bytes,
        "delay_seconds": 1.0,
        "quota_added": 0,
        "product_export": False,
    }
    root.mkdir(parents=True, exist_ok=True)
    frozen_path = root / "continuation-plan.json"
    fresh_plan = not frozen_path.exists()
    if not fresh_plan:
        if read_json(frozen_path) != frozen:
            raise ValueError("Immutable continuation lineage/plan changed")
    elif list(root.iterdir()):
        raise ValueError("Nonempty unrecognized continuation root")
    else:
        write_json(frozen_path, frozen)
    frozen_sha = sha(frozen_path.read_bytes())
    if not (root / "collector-state.json").exists() and not fresh_plan:
        raise ValueError("Refusing to reset missing state counters")
    collector = Collector(
        root,
        seed_root=pilot,
        seed_catalogue=catalogue,
        max_html=max_html,
        max_bytes=max_bytes,
        delay=1.0,
        opener=opener,
        sleeper=sleeper,
    )
    if collector.state["new_html"] < len(collector.state["assets"]) or collector.state[
        "new_bytes"
    ] < sum(a["bytes"] for a in collector.state["assets"].values()):
        raise ValueError("Refusing reduced resume counters")
    if collector.state.get("continuation_plan_sha256", frozen_sha) != frozen_sha:
        raise ValueError("State/plan mismatch")
    collector.state["continuation_plan_sha256"] = frozen_sha
    collector.state.setdefault("cards", {})
    collector.seed = seed
    original = collector.opener

    def guarded(request, **kwargs):
        verify_pins(frozen["ancestor_pins"])
        if (
            sha(plan.read_bytes()) != frozen["input_plan_sha256"]
            or sha(frozen_path.read_bytes()) != frozen_sha
        ):
            raise ValueError("Immutable plan changed")
        if request.full_url in excluded:
            raise ValueError("Ancestor URL cannot be downloaded again")
        return original(request, **kwargs)

    collector.opener = guarded
    halted = None
    try:
        collector.policy()
        for item in queue:
            document = collector.get(item["url"])
            if document:
                card = safe_card(document, item["url"])
                card["discovered_category"] = item["discovered_category"]
                card["discovered_categories"] = [item["discovered_category"]]
                card["reused_seed_snapshot"] = False
                collector.state["cards"][item["url"]] = card
                collector.save()
    except HaltCollection as error:
        halted = str(error)
    verify_pins(frozen["ancestor_pins"])
    cards = list(collector.state["cards"].values())
    for asset in collector.state["assets"].values():
        verified_asset(root, asset)
    audit = {
        "new_html": collector.state["new_html"],
        "new_bytes": collector.state["new_bytes"],
        "candidate_cards": len(cards),
        "by_category": dict(Counter(c["discovered_category"] for c in cards)),
        "quantity_time_cooccurrences": sum(
            c["masks"]["quantity_and_time_expressions_cooccur"] for c in cards
        ),
        "halted": halted,
        "failures": collector.state["failures"],
        "ancestor_pins_unchanged": True,
        "quota_added": 0,
        "product_export": False,
    }
    write_json(root / "candidate-cards.json", cards)
    write_json(root / "candidate-audit.json", audit)
    return cards, audit, list(collector.state["assets"].values())


def load_job_cache(root):
    """Reconstruct safe candidates from verified raw HTML without writes/network."""
    plan_path = root / "continuation-plan.json"
    plan = read_json(plan_path)
    verify_pins(plan["ancestor_pins"])
    if sha(Path(plan["input_plan"]).read_bytes()) != plan["input_plan_sha256"]:
        raise ValueError("Input plan changed")
    state = read_json(root / "collector-state.json")
    if state["continuation_plan_sha256"] != sha(plan_path.read_bytes()):
        raise ValueError("State/plan mismatch")
    categories = {item["url"]: item["discovered_category"] for item in plan["queue"]}
    cards = []
    for url, stored in state["cards"].items():
        data = verified_asset(root, state["assets"][url]).read_bytes()
        card = safe_card(data, url)
        card.update(
            discovered_category=categories[url],
            discovered_categories=[categories[url]],
            reused_seed_snapshot=False,
        )
        if card != stored:
            raise ValueError("Source/candidate mismatch")
        cards.append(card)
    for asset in state["assets"].values():
        verified_asset(root, asset)
    if cards != read_json(root / "candidate-cards.json"):
        raise ValueError("Candidate export mismatch")
    audit = read_json(root / "candidate-audit.json")
    if audit["new_html"] != state["new_html"] or audit["new_bytes"] != state["new_bytes"]:
        raise ValueError("Audit/state mismatch")
    return cards, audit, list(state["assets"].values())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, required=True)
    args = parser.parse_args()
    import json

    print(
        json.dumps(
            run(
                args.root,
                previous=Path("research-data/bunbun-expansion-20261130"),
                pilot=Path("research-data/bunbun-pilot-20261130"),
                catalogue=Path("tools/bite_research/retailer_target_pilot_20261130.json"),
            )[1],
            indent=2,
        )
    )


if __name__ == "__main__":
    main()
