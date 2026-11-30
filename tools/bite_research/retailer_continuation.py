"""Bounded Kishinami continuation using immutable, verified ancestor caches."""

from __future__ import annotations

import argparse
import json
import time
from collections import Counter
from pathlib import Path

from .kishinami_collector import Collector, HaltCollection, allowed_url, describe_card, sha


def read_json(path):
    return json.loads(path.read_text())


def write_json(path, value):
    temporary = path.with_suffix(".tmp")
    temporary.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n")
    temporary.replace(path)


def verified_asset(root, asset):
    path = (root / asset["path"]).resolve()
    if not path.is_relative_to(root.resolve()):
        raise ValueError("Asset escaped cache root")
    data = path.read_bytes()
    if len(data) != asset["bytes"] or sha(data) != asset["sha256"]:
        raise ValueError("Ancestor/cache asset SHA mismatch")
    return path


def ancestry(previous, manifest, pilot, catalogue):
    """Verify raw pins and access halts before preparing any network operation."""
    state_path = previous / "collector-state.json"
    state = read_json(state_path)
    if state.get("host_halted_for_policy_review") or any(
        f.get("status") in (401, 403, 429) for f in state["failures"].values()
    ):
        raise HaltCollection("Ancestor host halt persists")
    snapshot = read_json(manifest)
    halted = snapshot["collection_audit"].get("halted")
    if halted not in (None, "Explicit HTML/byte budget reached"):
        raise HaltCollection("Ancestor collection halt requires review")
    candidate = Path(snapshot["private_outputs"]["candidate_cards"])
    if sha(candidate.read_bytes()) != snapshot["private_outputs"]["candidate_cards_sha256"]:
        raise ValueError("Ancestor candidate snapshot SHA mismatch")
    seed = {}
    for asset in read_json(catalogue)["assets"]:
        seed[asset["url"]] = (verified_asset(pilot, asset), asset)
    for asset in state["assets"].values():
        seed.setdefault(asset["url"], (verified_asset(previous, asset), asset))
    for asset in snapshot["source_assets"]:
        if state["assets"].get(asset["url"]) != asset:
            raise ValueError("Manifest/state asset mismatch")
    excluded = set(seed) | set(state["failures"])
    queues = {
        g: [u for u in urls if u not in excluded]
        for g, urls in state["discovered_candidates"].items()
    }
    queue, seen = [], set()
    while any(queues.values()):
        for group, urls in queues.items():
            if urls:
                url = urls.pop(0)
                if not allowed_url(url) or "/result/result-" not in url:
                    raise ValueError("Non-report candidate route")
                if url not in seen:
                    queue.append({"url": url, "category": group})
                    seen.add(url)
    pins = [
        {"path": str(p), "sha256": sha(p.read_bytes())}
        for p in (manifest, state_path, catalogue, candidate)
    ]
    return seed, queue, pins, excluded


def verify_pins(pins):
    for pin in pins:
        if sha(Path(pin["path"]).read_bytes()) != pin["sha256"]:
            raise ValueError("Immutable ancestor lineage changed")


def safe_card(document, url):
    """Retain an ambiguous source card without guessing repeated field meaning."""
    try:
        return describe_card(document, url)
    except ValueError:
        return {
            "url": url,
            "source_sha256": sha(document),
            "parse_status": "ambiguous_structured_fields_manual_review_required",
            "masks": {
                "target_quantity_clock_fields_cooccur": False,
                "manual_personal_scope_review_required": True,
                "independent_session_quota": False,
                "product_export": False,
            },
        }


def run(
    root,
    *,
    previous,
    manifest,
    pilot,
    catalogue,
    opener=None,
    sleeper=time.sleep,
    max_html=100,
    max_bytes=10_000_000,
    extra_ancestors=(),
):
    if not 0 < max_html <= 100 or not 0 < max_bytes <= 10_000_000:
        raise ValueError("Continuation authorization exceeded")
    old_roots = (previous, pilot, *(p for p, _ in extra_ancestors))
    if any(root.resolve().is_relative_to(p.resolve()) for p in old_roots):
        raise ValueError("Continuation must use a separate cache root")
    seed, queue, pins, excluded = ancestry(previous, manifest, pilot, catalogue)
    for ancestor_root, ancestor_manifest in extra_ancestors:
        ancestor_cards, ancestor_audit, ancestor_assets = load_job_cache(ancestor_root)
        ancestor_state = read_json(ancestor_root / "collector-state.json")
        if ancestor_state.get("host_halted_for_policy_review") or any(
            failure.get("status") in (401, 403, 429)
            for failure in ancestor_state["failures"].values()
        ):
            raise HaltCollection("Extra ancestor host halt persists")
        if ancestor_audit.get("halted") not in (None, "Explicit HTML/byte budget reached"):
            raise HaltCollection("Extra ancestor collection halt requires review")
        snapshot = read_json(ancestor_manifest)
        if snapshot["source_assets"] != ancestor_assets:
            raise ValueError("Extra ancestor manifest/assets mismatch")
        for name, output in snapshot["private_outputs"].items():
            path = ancestor_root / name
            if sha(path.read_bytes()) != output["sha256"]:
                raise ValueError("Extra ancestor private output SHA mismatch")
        for asset in ancestor_assets:
            seed.setdefault(asset["url"], (verified_asset(ancestor_root, asset), asset))
        excluded.update(asset["url"] for asset in ancestor_assets)
        excluded.update(ancestor_state["failures"])
        excluded.update(card["url"] for card in ancestor_cards)
        pins.extend(
            {"path": str(path), "sha256": sha(path.read_bytes())}
            for path in (
                ancestor_manifest,
                ancestor_root / "collector-state.json",
                ancestor_root / "continuation-plan.json",
                ancestor_root / "candidate-cards.json",
                ancestor_root / "candidate-audit.json",
            )
        )
    queue = [item for item in queue if item["url"] not in excluded]
    root.mkdir(parents=True, exist_ok=True)
    plan_path = root / "continuation-plan.json"
    plan = {
        "source": "kishinami",
        "ancestor_pins": pins,
        "queue": queue,
        "max_html": max_html,
        "max_bytes": max_bytes,
        "delay_seconds": 1.0,
        "product_export": False,
        "quota_added": 0,
    }
    if plan_path.exists():
        if read_json(plan_path) != plan:
            raise ValueError("Continuation plan/lineage changed")
    elif list(root.iterdir()):
        raise ValueError("Nonempty root without immutable continuation plan")
    else:
        write_json(plan_path, plan)
    plan_sha = sha(plan_path.read_bytes())
    if not (root / "collector-state.json").exists() and list(root.glob("*.html")):
        raise ValueError("Missing state: refusing to reset counters")
    collector = Collector(
        root, max_html=max_html, max_bytes=max_bytes, delay=1.0, opener=opener, sleeper=sleeper
    )
    cached = collector.state["assets"].values()
    if collector.state["new_html"] < len(collector.state["assets"]) or collector.state[
        "new_bytes"
    ] < sum(asset["bytes"] for asset in cached):
        raise ValueError("Resume counters cannot be reset below cached assets")
    original_open = collector.opener

    def guarded_open(request, **kwargs):
        verify_pins(pins)
        if sha(plan_path.read_bytes()) != plan_sha:
            raise ValueError("Immutable continuation plan changed")
        if request.full_url in excluded:
            raise ValueError("Ancestor URL cannot be downloaded again")
        return original_open(request, **kwargs)

    collector.opener = guarded_open
    collector.seed = seed
    if collector.state.get("continuation_plan_sha256", plan_sha) != plan_sha:
        raise ValueError("Continuation state/plan mismatch")
    collector.state["continuation_plan_sha256"] = plan_sha
    collector.state.setdefault("cards", {})
    halted = None
    try:
        collector.policy()
        for item in queue:
            document = collector.get(item["url"])
            if document:
                card = safe_card(document, item["url"])
                card["discovered_group"] = item["category"]
                card["ancestor_plan_sha256"] = plan_sha
                collector.state["cards"][item["url"]] = card
                collector.save()
    except HaltCollection as error:
        halted = str(error)
    verify_pins(pins)
    for asset in collector.state["assets"].values():
        verified_asset(root, asset)
    cards = list(collector.state["cards"].values())
    audit = {
        "new_html": collector.state["new_html"],
        "new_bytes": collector.state["new_bytes"],
        "new_candidate_cards": len(cards),
        "categories": dict(Counter(c["discovered_group"] for c in cards)),
        "count_clock_cooccurrences": sum(
            c["masks"]["target_quantity_clock_fields_cooccur"] for c in cards
        ),
        "failures": collector.state["failures"],
        "halted": halted,
        "quota_added": 0,
        "product_export": False,
        "ancestor_pins_unchanged": True,
    }
    write_json(root / "candidate-cards.json", cards)
    write_json(root / "candidate-audit.json", audit)
    return cards, audit, list(collector.state["assets"].values())


def load_job_cache(root):
    """Read-only reconstruction: verify ancestors, own raw pins and facts cache."""
    plan_path = root / "continuation-plan.json"
    plan = read_json(plan_path)
    verify_pins(plan["ancestor_pins"])
    state = read_json(root / "collector-state.json")
    if state["continuation_plan_sha256"] != sha(plan_path.read_bytes()):
        raise ValueError("Continuation state/plan mismatch")
    categories = {item["url"]: item["category"] for item in plan["queue"]}
    cards = []
    for url, stored in state["cards"].items():
        asset = state["assets"][url]
        data = verified_asset(root, asset).read_bytes()
        card = safe_card(data, url)
        card["discovered_group"] = categories[url]
        card["ancestor_plan_sha256"] = state["continuation_plan_sha256"]
        if card != stored:
            raise ValueError("Candidate facts/raw mismatch")
        cards.append(card)
    for asset in state["assets"].values():
        verified_asset(root, asset)
    if cards != read_json(root / "candidate-cards.json"):
        raise ValueError("Candidate export/state mismatch")
    audit = read_json(root / "candidate-audit.json")
    if audit["new_html"] != state["new_html"] or audit["new_bytes"] != state["new_bytes"]:
        raise ValueError("Audit/state counters mismatch")
    return cards, audit, list(state["assets"].values())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, required=True)
    parser.add_argument(
        "--extra-ancestor",
        type=Path,
        nargs=2,
        action="append",
        default=[],
        metavar=("CACHE_ROOT", "MANIFEST"),
    )
    args = parser.parse_args()
    _, audit, _ = run(
        args.root,
        previous=Path("research-data/kishinami-expansion-20261130"),
        manifest=Path("tools/bite_research/kishinami_candidate_snapshot_20261130.json"),
        pilot=Path("research-data/plank-herb-new-20261130"),
        catalogue=Path("tools/bite_research/plank_herb_new_sources_20261130.json"),
        extra_ancestors=args.extra_ancestor,
    )
    print(json.dumps(audit, indent=2))


if __name__ == "__main__":
    main()
