"""Collect bounded public FishingSib listing snapshots, not qualified fishing sessions.

python -m tools.bite_research.report_harvest --max-pages 150 --max-bytes 50000000
A checkpoint stays in ignored research-data; public source pins require separate review.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import time
import urllib.request
from pathlib import Path
from urllib.parse import urljoin, urlsplit
from urllib.robotparser import RobotFileParser

from .session_corpus import verify, write_json

BASE = "https://www.fishingsib.ru"


def listing_url(url):
    parts = urlsplit(url)
    return (
        parts.scheme == "https"
        and parts.netloc == "www.fishingsib.ru"
        and not parts.query
        and not parts.fragment
        and bool(re.fullmatch(r"/tidings/(?:page\d+/)?", parts.path))
    )


def next_listing(html, page):
    links = {
        int(number): path for path, number in re.findall(r'href="(/tidings/page(\d+)/)"', html)
    }
    path = links.get(page + 1)
    return urljoin(BASE, path) if path else None


def get(url, cap):
    parts = urlsplit(url)
    if parts.scheme != "https" or parts.netloc != "www.fishingsib.ru":
        raise ValueError("Unexpected source origin")
    with urllib.request.urlopen(url, timeout=30) as response:  # noqa: S310 - fixed HTTPS origin
        redirected = urlsplit(response.url)
        if redirected.scheme != "https" or redirected.netloc != "www.fishingsib.ru":
            raise ValueError("Unexpected source redirect")
        data = response.read(cap + 1)
    if len(data) > cap:
        raise ValueError("Source page exceeds budget")
    return data


def harvest(root, *, max_pages, max_bytes, delay=1.0, getter=get, pause=time.sleep):
    if not 1 <= max_pages <= 250 or max_bytes <= 0 or delay < 1:
        raise ValueError("Invalid harvest budget or delay")
    robots = RobotFileParser()
    robots.parse(getter(BASE + "/robots.txt", 100_000).decode().splitlines())
    checkpoint = root / "harvest.json"
    old = json.loads(checkpoint.read_text()) if checkpoint.exists() else {"assets": []}
    known = {a["path"]: a for a in old["assets"]}
    assets, url = [], BASE + "/tidings/"
    root.mkdir(parents=True, exist_ok=True)
    for page in range(1, max_pages + 1):
        if not listing_url(url) or not robots.can_fetch("*", url):
            raise ValueError("Listing URL not allowed")
        path = root / f"page-{page:03}.html"
        rel = "fishingsib/" + path.name
        if path.exists():
            data = path.read_bytes()
            if rel not in known:
                raise ValueError("Cached page has no provenance checkpoint")
            verify(data, known[rel])
            if known[rel]["url"] != url:
                raise ValueError("Cached page source URL changed")
        else:
            if page > 1:
                pause(delay)
            remaining = max_bytes - sum(a["bytes"] for a in assets)
            if remaining <= 0:
                raise ValueError("Total harvest budget exhausted")
            data = getter(url, min(500_000, remaining))
            if len(data) + sum(a["bytes"] for a in assets) > max_bytes:
                raise ValueError("Total harvest budget exceeded")
            pending = path.with_suffix(".download")
            try:
                pending.write_bytes(data)
                pending.replace(path)
            finally:
                pending.unlink(missing_ok=True)
        if len(data) + sum(a["bytes"] for a in assets) > max_bytes:
            raise ValueError("Total harvest budget exceeded")
        assets.append(
            {
                "source": "fishingsib2026",
                "path": rel,
                "url": url,
                "bytes": len(data),
                "sha256": hashlib.sha256(data).hexdigest(),
            }
        )
        write_json(
            checkpoint,
            {
                "format": "fishtactix.report-harvest/v1",
                "assets": list({**known, **{a["path"]: a for a in assets}}.values()),
                "note": "Listing snapshots are not qualified sessions or verified catches.",
            },
        )
        url = next_listing(data.decode(), page)
        if url is None:
            break
    return {
        "pages": len(assets),
        "bytes": sum(a["bytes"] for a in assets),
        "checkpoint": str(checkpoint),
    }


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--out", type=Path, default=Path("research-data/expansion-20261130/fishingsib")
    )
    parser.add_argument("--max-pages", type=int, default=10)
    parser.add_argument("--max-bytes", type=int, default=5_000_000)
    args = parser.parse_args(argv)
    print(
        json.dumps(harvest(args.out, max_pages=args.max_pages, max_bytes=args.max_bytes), indent=2)
    )


if __name__ == "__main__":
    main()
