"""Sequential bounded Kishinami HTML collection with verified cache and resume."""

from __future__ import annotations

import argparse
import hashlib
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
from html.parser import HTMLParser
from pathlib import Path

from .kishinami_targets import fields, fishing_day, window

ORIGIN = "https://kishinami.jp"
USER_AGENT = "FishTactixResearch/0.1"
MAX_BYTES = 30_000_000
MAX_HTML = 150
SEED_CATALOGUE = Path(__file__).with_name("plank_herb_new_sources_20261130.json")
CATEGORIES = {
    "wakasagi": ORIGIN + "/resultcat/" + urllib.parse.quote("ワカサギ釣り") + "/",
    "ayu": ORIGIN + "/resultfish/" + urllib.parse.quote("アユ") + "/",
}


class HaltCollection(Exception):
    """A budget or host restriction stops the sequential run."""


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        raise HaltCollection("Redirect requires a new robots/terms review")


class Links(HTMLParser):
    def __init__(self):
        super().__init__()
        self.urls = []

    def handle_starttag(self, tag, attrs):
        if tag == "a":
            href = dict(attrs).get("href")
            if href:
                self.urls.append(href)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def allowed_url(url):
    parsed = urllib.parse.urlsplit(url)
    return (
        parsed.scheme == "https"
        and parsed.netloc == "kishinami.jp"
        and not parsed.query
        and not parsed.fragment
        and (
            parsed.path in {"/robots.txt", "/privacypolicy/"}
            or re.fullmatch(r"/result/result-\d+/", parsed.path) is not None
            or parsed.path.startswith(("/resultcat/", "/resultfish/"))
        )
    )


def links(document, base):
    parser = Links()
    parser.feed(document.decode("utf8"))
    return list(
        dict.fromkeys(
            urllib.parse.urljoin(base, u)
            for u in parser.urls
            if allowed_url(urllib.parse.urljoin(base, u))
        )
    )


def describe_card(document, url):
    """Candidate facts only: scope stays unreviewed, never quotas or source prose."""
    source = fields(document)
    normalized = unicodedata.normalize("NFKC", source.get("釣果", ""))
    quantities = []
    for match in re.finditer(
        r"(?<!\d)(?<!\d[.,])(\d+)\s*(?:(?:[匹尾]\s*)?[〜～~–-]\s*(\d+)\s*)?[匹尾]", normalized
    ):
        quantities.append(
            {
                "kind": "range" if match[2] else "point",
                "min": int(match[1]),
                "max": int(match[2]) if match[2] else int(match[1]),
                "scope": "unreviewed_report_component",
            }
        )
    target = source.get("釣種", "")
    target_labels = [
        label
        for label in ("ワカサギ", "アユ", "鮎", "コイ", "鯉", "ヘラブナ", "へらぶな")
        if label in target
    ]
    clock_error = False
    try:
        clock = window(source.get("釣行日", ""))
    except ValueError:
        clock, clock_error = None, True
    try:
        day = fishing_day(source.get("釣行日", ""))
    except ValueError:
        day = None
    party_markers = bool(
        re.search(
            r"お客様|他[0-9一二三四五六七八九十]|[0-9０-９一二三四五六七八九十]+人|[0-9０-９一二三四五六七八九十]+名|船中|全体|トップ|合計",
            source.get("釣果", ""),
        )
    )
    shape = (
        "mixed_personal_or_party_components"
        if party_markers or len(quantities) > 1
        else (
            "single_point_quantity_personal_scope_unreviewed"
            if len(quantities) == 1 and quantities[0]["kind"] == "point"
            else "range_or_unresolved_scope"
        )
    )
    weekday = re.search(r"日[（(]([月火水木金土日])[）)]", source.get("釣行日", ""))
    weekday_conflict = bool(
        day and weekday and "月火水木金土日"[date.fromisoformat(day).weekday()] != weekday[1]
    )
    return {
        "url": url,
        "report_id": urllib.parse.urlsplit(url).path.rstrip("/").split("-")[-1],
        "source_sha256": sha(document),
        "structured_fields_sha256": sha(
            json.dumps(source, sort_keys=True, ensure_ascii=False).encode()
        ),
        "field_availability": {
            k: bool(source.get(k)) for k in ("釣行日", "場所", "釣り人", "釣種", "釣果", "タックル")
        },
        "fishing_date": day,
        "source_calendar_weekday_conflict": weekday_conflict,
        "reported_clock": clock,
        "clock_parse_requires_review": clock_error,
        "source_target_labels": target_labels,
        "quantity_components": quantities,
        "possible_date_place_cluster": sha((day + ":" + source["場所"]).encode())
        if day and source.get("場所")
        else None,
        "date_place_cluster_status": "possible_shared_outing_not_verified_identity",
        "reported_angler_field_cluster": sha(
            ("kishinami-reported-angler:" + source.get("釣り人", "")).encode()
        )
        if source.get("釣り人")
        else None,
        "source_outcome_shape": shape,
        "possible_numeric_zero_component": any(
            q["kind"] == "point" and q["min"] == 0 for q in quantities
        ),
        "masks": {
            "target_quantity_clock_fields_cooccur": bool(target_labels and quantities and clock),
            "manual_personal_scope_review_required": True,
            "independent_session_quota": False,
            "product_export": False,
        },
    }


class Collector:
    def __init__(
        self,
        root,
        *,
        seed_root=None,
        seed_catalogue=SEED_CATALOGUE,
        max_html=MAX_HTML,
        max_bytes=MAX_BYTES,
        delay=1.0,
        opener=None,
        sleeper=time.sleep,
    ):
        if not 0 < max_html <= MAX_HTML or not 0 < max_bytes <= MAX_BYTES or delay < 0.25:
            raise ValueError("Explicit collection limits exceeded or request delay too short")
        self.root = root
        root.mkdir(parents=True, exist_ok=True)
        self.state_path = root / "collector-state.json"
        self.state = (
            json.loads(self.state_path.read_text())
            if self.state_path.exists()
            else {
                "assets": {},
                "failures": {},
                "new_html": 0,
                "new_bytes": 0,
                "rights_status": "private_facts_only_quarantine_product_export_false",
            }
        )
        self.max_html, self.max_bytes, self.delay = max_html, max_bytes, delay
        self.opener, self.sleeper = (
            opener or urllib.request.build_opener(NoRedirect()).open,
            sleeper,
        )
        self.seed = {}
        if seed_root is not None:
            catalogue = json.loads(seed_catalogue.read_text())
            self.seed = {a["url"]: (seed_root / a["path"], a) for a in catalogue["assets"]}
        self.robots = None

    def save(self):
        temporary = self.state_path.with_suffix(".tmp")
        temporary.write_text(json.dumps(self.state, ensure_ascii=False, indent=2) + "\n")
        temporary.replace(self.state_path)

    def get(self, url, *, policy=False):
        if not allowed_url(url):
            raise ValueError("URL outside bounded public HTML routes")
        if not policy and (self.robots is None or not self.robots.can_fetch(USER_AGENT, url)):
            raise HaltCollection("Robots policy does not allow this request")
        if url in self.seed:
            path, asset = self.seed[url]
            data = path.read_bytes()
            if len(data) != asset["bytes"] or sha(data) != asset["sha256"]:
                raise ValueError("Seed cache SHA mismatch")
            return data
        if url in self.state["assets"]:
            asset = self.state["assets"][url]
            data = (self.root / asset["path"]).read_bytes()
            if len(data) != asset["bytes"] or sha(data) != asset["sha256"]:
                raise ValueError("Resume cache SHA mismatch")
            return data
        if url in self.state["failures"]:
            return None
        if self.state.get("host_halted_for_policy_review"):
            raise HaltCollection("Host access restriction persists; manual review required")
        remaining = self.max_bytes - self.state["new_bytes"]
        if self.state["new_html"] >= self.max_html or remaining < 500_001:
            raise HaltCollection("Explicit HTML/byte budget reached")
        self.sleeper(self.delay)
        request = urllib.request.Request(  # noqa: S310 - allowed_url restricts HTTPS host and public routes.
            url, headers={"User-Agent": USER_AGENT, "Accept": "text/html,text/plain"}
        )
        try:
            with self.opener(request, timeout=20) as response:
                if response.geturl() != url:
                    raise HaltCollection("Unexpected redirect requires policy review")
                data = response.read(500_001)
        except HaltCollection:
            self.state["host_halted_for_policy_review"] = "redirect"
            self.save()
            raise
        except urllib.error.HTTPError as error:
            self.state["failures"][url] = {"status": error.code, "retry_automatically": False}
            if error.code in {401, 403, 429}:
                self.state["host_halted_for_policy_review"] = error.code
                self.save()
                raise HaltCollection("Access or rate restriction; no bypass/retry") from error
            self.save()
            return None
        except (urllib.error.URLError, TimeoutError) as error:
            self.state["failures"][url] = {
                "status": type(error).__name__,
                "retry_automatically": False,
            }
            self.save()
            return None
        self.state["new_html"] += 1
        self.state["new_bytes"] += len(data)
        if len(data) > 500_000:
            self.state["failures"][url] = {
                "status": "asset_size_limit",
                "retry_automatically": False,
            }
            self.save()
            raise HaltCollection("Source response exceeds bounded single-HTML limit")
        name = sha(url.encode()) + ".html"
        (self.root / name).write_bytes(data)
        self.state["assets"][url] = {
            "path": name,
            "url": url,
            "bytes": len(data),
            "sha256": sha(data),
            "role": "index" if "/result/result-" not in url else "primary_report_card",
        }
        self.save()
        return data

    def policy(self):
        data = self.get(ORIGIN + "/robots.txt", policy=True)
        if not data:
            raise HaltCollection("Robots unavailable")
        parser = urllib.robotparser.RobotFileParser()
        parser.parse(data.decode("utf8").splitlines())
        self.robots = parser
        terms = self.get(ORIGIN + "/privacypolicy/")
        if not terms:
            raise HaltCollection("Published terms unavailable")
        self.state["policy"] = {
            "robots_sha256": sha(data),
            "terms_sha256": sha(terms),
            "human_review": "Existing primary privacy/disclaimer review: no explicit factual extraction prohibition located; no open data licence. Stop for any changed terms SHA.",
            "product_export": False,
        }
        if self.seed and ORIGIN + "/privacypolicy/" in self.seed:
            if sha(terms) != self.seed[ORIGIN + "/privacypolicy/"][1]["sha256"]:
                raise HaltCollection("Terms changed; manual review required")
        self.save()

    def run(self):
        self.policy()
        queues = {group: [url] for group, url in CATEGORIES.items()}
        visited = set()
        candidates = {group: [] for group in CATEGORIES}
        halted = None
        try:
            while any(queues.values()):
                for group, queue in queues.items():
                    if not queue:
                        continue
                    url = queue.pop(0)
                    if url in visited:
                        continue
                    visited.add(url)
                    data = self.get(url)
                    if not data:
                        continue
                    for link in links(data, url):
                        if re.fullmatch(r"https://kishinami.jp/result/result-\d+/", link):
                            if link not in candidates[group]:
                                candidates[group].append(link)
                        elif (
                            link.startswith(CATEGORIES[group])
                            and link not in visited
                            and link not in queue
                        ):
                            queue.append(link)
            self.state["discovered_candidates"] = candidates
            self.save()
            offsets = {group: 0 for group in candidates}
            while any(offsets[g] < len(v) for g, v in candidates.items()):
                for group, urls in candidates.items():
                    if offsets[group] >= len(urls):
                        continue
                    url = urls[offsets[group]]
                    offsets[group] += 1
                    data = self.get(url)
                    if data:
                        candidate = describe_card(data, url)
                        candidate["discovered_group"] = group
                        candidate["reused_seed_snapshot"] = url in self.seed
                        self.state.setdefault("cards", {})[url] = candidate
                        self.save()
        except HaltCollection as error:
            halted = str(error)
        cards = list(self.state.get("cards", {}).values())
        audit = {
            "source": "kishinami",
            "new_html": self.state["new_html"],
            "new_bytes": self.state["new_bytes"],
            "max_new_html": self.max_html,
            "max_new_bytes": self.max_bytes,
            "discovered_distinct_card_urls": len(set(u for v in candidates.values() for u in v)),
            "discovered_by_index": {g: len(v) for g, v in candidates.items()},
            "candidate_cards_cached": len(cards),
            "candidate_reused_seed_cards": sum(c.get("reused_seed_snapshot", False) for c in cards),
            "candidate_new_source_cards": sum(
                not c.get("reused_seed_snapshot", False) for c in cards
            ),
            "candidate_by_group": dict(Counter(c["discovered_group"] for c in cards)),
            "quantity_clock_cooccurrence": sum(
                c["masks"]["target_quantity_clock_fields_cooccur"] for c in cards
            ),
            "possible_zero_components": sum(c["possible_numeric_zero_component"] for c in cards),
            "outcome_shapes": dict(Counter(c["source_outcome_shape"] for c in cards)),
            "halted": halted,
            "failed_urls": len(self.state["failures"]),
            "quota_added": 0,
            "product_export": False,
            "note": "Candidate facts, not reviewed individual sessions. Cached original20 reports are not new observations; author identifiers are hashes only.",
        }
        (self.root / "candidate-audit.json").write_text(
            json.dumps(audit, ensure_ascii=False, indent=2) + "\n"
        )
        self.save()
        return audit


def load_candidate_cache(root, *, seed_root=None, seed_catalogue=SEED_CATALOGUE):
    """Verify cached source bytes and recompute candidate facts without networking."""
    state = json.loads((root / "collector-state.json").read_text())
    seed = {}
    if seed_root is not None:
        catalogue = json.loads(seed_catalogue.read_text())
        seed = {a["url"]: (seed_root / a["path"], a) for a in catalogue["assets"]}
    documents = {}
    for url, asset in state["assets"].items():
        path = Path(asset["path"])
        if not allowed_url(url) or path.is_absolute() or ".." in path.parts:
            raise ValueError("Unsafe cached source")
        data = (root / path).read_bytes()
        if len(data) != asset["bytes"] or sha(data) != asset["sha256"]:
            raise ValueError("Cached source SHA mismatch")
        documents[url] = data
    cards = []
    for url, prior in state.get("cards", {}).items():
        if url not in documents:
            if url not in seed:
                raise ValueError("Seed source root required for reused candidate")
            path, asset = seed[url]
            data = path.read_bytes()
            if len(data) != asset["bytes"] or sha(data) != asset["sha256"]:
                raise ValueError("Seed source SHA mismatch")
            documents[url] = data
        candidate = describe_card(documents[url], url)
        candidate["discovered_group"] = prior["discovered_group"]
        candidate["reused_seed_snapshot"] = url in seed
        cards.append(candidate)
    return (
        cards,
        {
            "candidate_cards": len(cards),
            "new_html": state["new_html"],
            "new_bytes": state["new_bytes"],
            "quota_added": 0,
        },
        list(state["assets"].values()),
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, required=True)
    parser.add_argument("--seed-root", type=Path)
    parser.add_argument("--max-html", type=int, default=MAX_HTML)
    parser.add_argument("--max-bytes", type=int, default=MAX_BYTES)
    args = parser.parse_args()
    collector = Collector(
        args.root, seed_root=args.seed_root, max_html=args.max_html, max_bytes=args.max_bytes
    )
    print(json.dumps(collector.run(), ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
