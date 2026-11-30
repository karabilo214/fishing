"""Bounded public-web Bunbun discovery and candidate collection, never app/API access."""

from __future__ import annotations

import argparse
import hashlib
import html
import json
import re
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
import urllib.robotparser
from collections import Counter
from datetime import date
from pathlib import Path

from .bunbun_targets import fields
from .kishinami_collector import HaltCollection, Links, NoRedirect

ORIGIN = "https://bunbun-fishing.com"
USER_AGENT = "FishTactixResearch/0.1"
SEED = Path(__file__).with_name("retailer_target_pilot_20261130.json")
GROUPS = {"herabuna": "90", "wakasagi": "78", "ayu": "110", "common_carp": "113"}
METHODS = {
    "☆へら": "herabuna_float_bait",
    "友釣り": "ayu_live_decoy",
    "☆アユイング": "ayu_lure",
    "☆ワカサギ釣り": "wakasagi_rod",
    "鮎釣り": "ayu_method_unspecified",
    "☆その他淡水釣り": "freshwater_unspecified",
    "☆バスフィッシング": "bass_angling",
}


def sha(data):
    return hashlib.sha256(data).hexdigest()


def visible(document):
    text = re.sub(r"<(script|style|head)\b.*?</\1>", "", document.decode("utf8"), flags=re.S | re.I)
    return re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", " ", text))).strip()


def allowed(url):
    p = urllib.parse.urlsplit(url)
    if p.scheme != "https" or p.netloc != "bunbun-fishing.com" or p.fragment:
        return False
    if p.path in {"/robots.txt", "/privacy/", "/terms_of_use/"}:
        return not p.query
    if re.fullmatch(r"/fishing/\d+/", p.path):
        return not p.query
    if not re.fullmatch(r"/fishing/(?:page/\d+/)?", p.path):
        return False
    return all(
        re.fullmatch(r"species_cat\[\d*\]", key) and value in GROUPS.values()
        for key, value in urllib.parse.parse_qsl(p.query, keep_blank_values=True)
    )


def links(document, base):
    parser = Links()
    parser.feed(document.decode("utf8"))
    return list(
        dict.fromkeys(
            urllib.parse.urljoin(base, link)
            for link in parser.urls
            if allowed(urllib.parse.urljoin(base, link))
        )
    )


def group_url(group):
    return ORIGIN + "/fishing/?" + urllib.parse.urlencode({"species_cat[]": GROUPS[group]})


def matching_index(url, group):
    p = urllib.parse.urlsplit(url)
    return bool(re.fullmatch(r"/fishing/(?:page/\d+/)?", p.path)) and any(
        value == GROUPS[group] for _, value in urllib.parse.parse_qsl(p.query)
    )


def describe(document, url):
    data = fields(document)
    text = unicodedata.normalize("NFKC", data.get("数", ""))
    quantities = []
    for m in re.finditer(
        r"(?<!\d)(?<!\d[.,])(\d+)\s*(?:(?:[匹尾枚本]\s*)?[〜～~–-]\s*(\d+)\s*)?([匹尾枚本])", text
    ):
        prefix = re.search(r"(約|およそ|ほぼ|±)\s*$", text[: m.start()])
        suffix = re.match(
            r"\s*(以上|以下|超|前後|程度|ほど|程|位|くらい|ぐらい|強|弱)", text[m.end() :]
        )
        qualifier = prefix[1] if prefix else suffix[1] if suffix else None
        kind = (
            "range"
            if m[2]
            else "bound"
            if qualifier in {"以上", "以下", "超"}
            else "approximate"
            if qualifier
            else "point"
        )
        quantities.append(
            {
                "kind": kind,
                "source_qualifier": qualifier,
                "first": int(m[1]),
                "last": int(m[2]) if m[2] else int(m[1]),
                "source_counter": m[3],
                "scope": "unreviewed_count_field_component",
            }
        )
    masses = []
    for m in re.finditer(
        r"(?<!\d)(?<!\d[.,])(\d+(?:\.\d+)?)\s*(?:[〜～~–-]\s*(\d+(?:\.\d+)?))?\s*(kg|g)(?![a-z])",
        text,
        re.I,
    ):
        masses.append(
            {
                "first": float(m[1]),
                "last": float(m[2]) if m[2] else None,
                "source_unit": m[3].casefold(),
                "scope": "unreviewed_mass_component_not_fish_count",
            }
        )
    try:
        day = date.fromisoformat(data.get("釣行日", "").replace(".", "-")).isoformat()
    except ValueError:
        day = None
    narrative_match = re.search(
        r'<div[^>]*class="[^"\n]*p-post_fishing__comment__body[^"\n]*"[^>]*>(.*?)</div>',
        document.decode("utf8"),
        re.S,
    )
    body = visible(narrative_match[1].encode()) if narrative_match else ""
    duration_expressions = []
    kanji = {
        "一": 1,
        "二": 2,
        "三": 3,
        "四": 4,
        "五": 5,
        "六": 6,
        "七": 7,
        "八": 8,
        "九": 9,
        "十": 10,
    }
    for m in re.finditer(
        r"(?<!\d)(\d+(?:\.\d+)?|[一二三四五六七八九十])時間(半)?(ぐらい|くらい|ほど|強|弱)?",
        unicodedata.normalize("NFKC", body),
    ):
        hours = float(m[1]) if m[1][0].isdigit() else kanji[m[1]]
        duration_expressions.append(
            {
                "hours_as_written": hours + (0.5 if m[2] else 0),
                "qualifier": m[3],
                "scope": "unreviewed_narrative_duration_may_be_partial_rental_or_advice",
            }
        )
    clock_expressions = []
    pattern = r"(?<!\d)(\d{1,2})\s*(?:時|:)\s*(\d{1,2}分?)?\s*(?:から|[〜～~–-])\s*(\d{1,2})\s*(?:時|:)\s*(\d{1,2}分?)?"
    for m in re.finditer(pattern, unicodedata.normalize("NFKC", body)):
        h1, h2 = int(m[1]), int(m[3])
        m1, m2 = int((m[2] or "0").rstrip("分")), int((m[4] or "0").rstrip("分"))
        if h1 < 24 and h2 < 24 and m1 < 60 and m2 < 60:
            clock_expressions.append(
                {
                    "start": f"{h1:02}:{m1:02}",
                    "end": f"{h2:02}:{m2:02}",
                    "scope": "unreviewed_narrative_expression_not_verified_whole_outing",
                }
            )
    species = data.get("魚種", "")
    fish_labels = [
        label
        for label in ("ヘラブナ", "ワカサギ", "アユ", "鮎", "コイ", "鯉", "フナ", "ブラックバス")
        if label in species
    ]
    party = bool(
        re.search(
            r"[0-9一二三四五六七八九十]+[人名]|船中|全体|トップ|合計|お客様", data.get("数", "")
        )
    )
    methods = [label for term, label in METHODS.items() if term in data.get("釣り方", "")]
    return {
        "url": url,
        "report_id": urllib.parse.urlsplit(url).path.strip("/").split("/")[-1],
        "source_sha256": sha(document),
        "structured_fields_sha256": sha(
            json.dumps(data, sort_keys=True, ensure_ascii=False).encode()
        ),
        "fishing_date": day,
        "source_common_fish_labels": fish_labels,
        "target_intention_status": "manual_review_required_species_field_not_goal",
        "quantity_components": quantities,
        "mass_components": masses,
        "time_expressions": clock_expressions,
        "duration_expressions": duration_expressions,
        "reported_method_labels": methods,
        "outcome_shape": "mixed_or_group_components"
        if party or len(quantities) > 1
        else "single_component_personal_scope_unreviewed"
        if quantities
        else "quantity_unresolved",
        "possible_zero_component": any(
            q["kind"] == "point" and q["first"] == 0 for q in quantities
        ),
        "staff_cluster_status": "hashed_reported_staff_field_not_verified_individual",
        "staff_field_cluster": sha(("bunbun-staff:" + data.get("スタッフ", "")).encode())
        if data.get("スタッフ")
        else None,
        "possible_same_date_area_cluster": sha((day + ":" + data["場所"]).encode())
        if day and data.get("場所")
        else None,
        "shared_outing_status": "unreviewed_area_is_often_only_prefecture_not_same_outing",
        "field_availability": {
            key: bool(data.get(key))
            for key in ("魚種", "数", "サイズ", "釣り方", "釣行日", "場所", "スタッフ")
        },
        "masks": {
            "quantity_and_time_expressions_cooccur": bool(
                quantities and (clock_expressions or duration_expressions)
            ),
            "manual_personal_target_protocol_review_required": True,
            "independent_session_quota": False,
            "product_export": False,
        },
    }


class Collector:
    def __init__(
        self,
        root,
        *,
        seed_root,
        seed_catalogue=SEED,
        opener=None,
        sleeper=time.sleep,
        max_html=100,
        max_bytes=10_000_000,
        delay=1.0,
    ):
        if not 0 < max_html <= 100 or not 0 < max_bytes <= 10_000_000 or delay < 1:
            raise ValueError("Collection scope exceeds explicit limits")
        self.root, self.seed_root = root, seed_root
        root.mkdir(parents=True, exist_ok=True)
        self.state_file = root / "collector-state.json"
        self.state = (
            json.loads(self.state_file.read_text())
            if self.state_file.exists()
            else {"assets": {}, "failures": {}, "new_html": 0, "new_bytes": 0}
        )
        self.seed = {
            a["url"]: (seed_root / a["path"], a)
            for a in json.loads(seed_catalogue.read_text())["bunbun_pilot"]["assets"]
        }
        if not self.state["assets"] and (root / "initial-assets.json").exists():
            for asset in json.loads((root / "initial-assets.json").read_text()):
                self.verify(root / asset["path"], asset)
                self.state["assets"][asset["url"]] = asset
                self.state["new_html"] += 1
                self.state["new_bytes"] += asset["bytes"]
        self.opener = opener or urllib.request.build_opener(NoRedirect()).open
        self.sleeper, self.delay, self.max_html, self.max_bytes = (
            sleeper,
            delay,
            max_html,
            max_bytes,
        )
        self.robots = None
        self.save()

    @staticmethod
    def verify(path, asset):
        data = path.read_bytes()
        if len(data) != asset["bytes"] or sha(data) != asset["sha256"]:
            raise ValueError("Pinned cache mismatch")
        return data

    def save(self):
        temp = self.state_file.with_suffix(".tmp")
        temp.write_text(json.dumps(self.state, ensure_ascii=False, indent=2) + "\n")
        temp.replace(self.state_file)

    def get(self, url, *, policy=False):
        if not allowed(url):
            raise ValueError("Not an authorized public-web HTML route")
        if not policy and (self.robots is None or not self.robots.can_fetch(USER_AGENT, url)):
            raise HaltCollection("Robots not verified or route disallowed")
        if url in self.state["assets"]:
            a = self.state["assets"][url]
            return self.verify(self.root / a["path"], a)
        if url in self.seed:
            return self.verify(*self.seed[url])
        if url in self.state["failures"]:
            return None
        if self.state.get("host_halt"):
            raise HaltCollection("Host requires manual review")
        if (
            self.state["new_html"] >= self.max_html
            or self.max_bytes - self.state["new_bytes"] < 400_001
        ):
            raise HaltCollection("Authorized HTML/byte limit reached")
        self.sleeper(self.delay)
        try:
            request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})  # noqa: S310 - allowed validates HTTPS host and public routes.
            with self.opener(request, timeout=20) as response:
                if response.geturl() != url:
                    raise HaltCollection("Redirect changes request context")
                data = response.read(400_001)
        except HaltCollection:
            self.state["host_halt"] = "redirect"
            self.save()
            raise
        except urllib.error.HTTPError as error:
            self.state["failures"][url] = {"status": error.code, "automatic_retry": False}
            if error.code in {401, 403, 429}:
                self.state["host_halt"] = error.code
            self.save()
            if self.state.get("host_halt"):
                raise HaltCollection("Access/rate restriction; no bypass") from error
            return None
        except (urllib.error.URLError, TimeoutError) as error:
            self.state["failures"][url] = {"status": type(error).__name__, "automatic_retry": False}
            self.save()
            return None
        self.state["new_html"] += 1
        self.state["new_bytes"] += len(data)
        if len(data) > 400_000:
            self.state["host_halt"] = "oversize_response_requires_review"
            self.save()
            raise HaltCollection("Single HTML size cap exceeded")
        name = sha(url.encode()) + ".html"
        (self.root / name).write_bytes(data)
        self.state["assets"][url] = {
            "path": name,
            "url": url,
            "bytes": len(data),
            "sha256": sha(data),
            "role": "report"
            if re.fullmatch(r"/fishing/\d+/", urllib.parse.urlsplit(url).path)
            else "index",
        }
        self.save()
        return data

    def policy(self):
        for path in ("/robots.txt", "/privacy/", "/terms_of_use/"):
            url = ORIGIN + path
            data = self.get(url, policy=True)
            if data is None:
                raise HaltCollection("Policy unavailable")
            seed_data = self.verify(*self.seed[url])
            same = (
                data == seed_data if path == "/robots.txt" else visible(data) == visible(seed_data)
            )
            if not same:
                self.state["host_halt"] = "policy_text_changed"
                self.save()
                raise HaltCollection("Policy content changed; manual review required")
            self.state.setdefault("policy", {})[path] = {
                "raw_sha256": sha(data),
                "visible_sha256": sha(visible(data).encode()),
                "same_reviewed_policy_text": True,
            }
            if path == "/robots.txt":
                self.robots = urllib.robotparser.RobotFileParser()
                self.robots.parse(data.decode("utf8").splitlines())
        self.save()

    def run(self):
        self.policy()
        candidates = {g: [] for g in GROUPS}
        indexes = {g: [group_url(g)] for g in GROUPS}
        visited = set()
        discovery = {}
        halted = None
        try:
            for discovery_round in range(4):
                for group, queue in indexes.items():
                    if not queue:
                        continue
                    url = queue.pop(-1 if discovery_round == 1 else 0)
                    if url in visited:
                        continue
                    visited.add(url)
                    data = self.get(url)
                    if data is None:
                        continue
                    for link in links(data, url):
                        path = urllib.parse.urlsplit(link).path
                        if re.fullmatch(r"/fishing/\d+/", path):
                            if link not in candidates[group]:
                                candidates[group].append(link)
                        elif (
                            matching_index(link, group)
                            and path != "/fishing/"
                            and link not in visited
                            and link not in queue
                        ):
                            queue.append(link)
                    # First, next, and farthest pagination anchors establish bounded coverage.
                    queue.sort(key=lambda u: int((re.search(r"/page/(\d+)/", u) or [None, "1"])[1]))
                    discovery[group] = {
                        "observed_index_urls": sorted(
                            u for u in visited if matching_index(u, group)
                        ),
                        "largest_seen_page": max(
                            [1]
                            + [
                                int(m[1])
                                for u in queue + [v for v in visited if matching_index(v, group)]
                                for m in [re.search(r"/page/(\d+)/", u)]
                                if m
                            ]
                        ),
                        "unique_card_urls_seen": len(candidates[group]),
                        "full_archive_enumerated": False,
                    }
            self.state["discovery"] = discovery
            self.state["candidate_urls"] = candidates
            self.save()
            offset = {g: 0 for g in GROUPS}
            while any(offset[g] < len(candidates[g]) for g in GROUPS):
                for group in GROUPS:
                    if offset[group] >= len(candidates[group]):
                        continue
                    url = candidates[group][offset[group]]
                    offset[group] += 1
                    data = self.get(url)
                    if data:
                        card = describe(data, url)
                        previous = self.state.get("cards", {}).get(url, {})
                        memberships = previous.get(
                            "discovered_categories",
                            [previous["discovered_category"]]
                            if previous.get("discovered_category")
                            else [],
                        )
                        card["discovered_categories"] = sorted(set(memberships + [group]))
                        card["discovered_category"] = group
                        card["reused_seed_snapshot"] = url in self.seed
                        self.state.setdefault("cards", {})[url] = card
                        self.save()
        except HaltCollection as error:
            halted = str(error)
        cards = list(self.state.get("cards", {}).values())
        audit = {
            "new_html": self.state["new_html"],
            "new_bytes": self.state["new_bytes"],
            "max_html": self.max_html,
            "max_bytes": self.max_bytes,
            "candidate_cards": len(cards),
            "cached_seed_cards": sum(c["reused_seed_snapshot"] for c in cards),
            "by_category": dict(
                Counter(
                    g
                    for c in cards
                    for g in c.get("discovered_categories", [c["discovered_category"]])
                )
            ),
            "count_and_time_expression_cooccurrence": sum(
                c["masks"]["quantity_and_time_expressions_cooccur"] for c in cards
            ),
            "possible_zero_components": sum(c["possible_zero_component"] for c in cards),
            "failures": len(self.state["failures"]),
            "halted": halted,
            "quota_added": 0,
            "product_export": False,
        }
        (self.root / "candidate-audit.json").write_text(
            json.dumps(audit, ensure_ascii=False, indent=2) + "\n"
        )
        self.save()
        return audit


def load_candidate_cache(root, *, seed_root, seed_catalogue=SEED):
    """Rebuild candidate views from SHA-verified cached HTML without any network."""
    state = json.loads((root / "collector-state.json").read_text())
    seed = {
        a["url"]: (seed_root / a["path"], a)
        for a in json.loads(seed_catalogue.read_text())["bunbun_pilot"]["assets"]
    }
    documents = {}
    for url, asset in state["assets"].items():
        path = Path(asset["path"])
        if not allowed(url) or path.is_absolute() or ".." in path.parts:
            raise ValueError("Unsafe cached path or URL")
        documents[url] = Collector.verify(root / path, asset)
    cards = []
    for url, prior in state.get("cards", {}).items():
        if url not in documents:
            if url not in seed:
                raise ValueError("Unpinned reused card")
            documents[url] = Collector.verify(*seed[url])
        card = describe(documents[url], url)
        card["discovered_categories"] = prior.get(
            "discovered_categories", [prior["discovered_category"]]
        )
        card["discovered_category"] = prior["discovered_category"]
        card["reused_seed_snapshot"] = url in seed
        cards.append(card)
    audit = {
        "candidate_cards": len(cards),
        "new_html": state["new_html"],
        "new_bytes": state["new_bytes"],
        "quota_added": 0,
        "product_export": False,
    }
    return cards, audit, list(state["assets"].values())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, required=True)
    parser.add_argument("--seed-root", type=Path, required=True)
    args = parser.parse_args()
    print(
        json.dumps(
            Collector(args.root, seed_root=args.seed_root).run(), ensure_ascii=False, indent=2
        )
    )


if __name__ == "__main__":
    main()
