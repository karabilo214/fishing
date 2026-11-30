"""Validate paired published calendar filters for a separate bounded source pilot."""

from __future__ import annotations

import html
import re
from html.parser import HTMLParser
from urllib.parse import parse_qs, urlencode, urljoin, urlsplit

from . import japan_reports


class CalendarOptions(HTMLParser):
    def __init__(self):
        super().__init__()
        self.field = None
        self.values = {"choko_ys": set(), "choko_ms": set()}

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == "select":
            self.field = attrs.get("name")
        if tag == "option" and self.field in self.values:
            self.values[self.field].add(attrs.get("value", ""))

    def handle_endtag(self, tag):
        if tag == "select":
            self.field = None


def monthly_url(document, year, month):
    """Both source calendar values must be explicitly published in the select."""
    options = CalendarOptions()
    options.feed(document)
    if (
        str(year) not in options.values["choko_ys"]
        or f"{month:02}" not in options.values["choko_ms"]
    ):
        raise ValueError("Calendar pair is not declared by the source form")
    url = (
        japan_reports.BASE
        + "/choka/search.php?"
        + urlencode({"fish": "ヒメマス", "choko_ys": str(year), "choko_ms": f"{month:02}"})
    )
    if not japan_reports.allowed(url, "ヒメマス", year, month):
        raise ValueError("Calendar pair URL not allowed")
    return url


def inspect_response(document, url, year, month, *, page=1):
    """Reject ignored months/missing dates; do not silently accept a current page."""
    if not japan_reports.allowed(url, "ヒメマス", year, month):
        raise ValueError("URL is not the requested paired monthly filter")
    rows = list(japan_reports.reports(document))
    if any(
        not r.get("local_date") or not r["local_date"].startswith(f"{year}-{month:02}-")
        for r in rows
    ):
        raise ValueError("Source ignored requested monthly filter or omitted source date")
    last_pages = re.findall(r"current\.page\s*>=\s*parseInt\('(\d+)',10\)", document)
    if not rows and not (
        last_pages == ["0"] and "この検索条件に該当する釣果はありません。" in document
    ):
        raise ValueError("No reports without the provider confirmed-empty marker")
    next_links = re.findall(r'<a\b[^>]*href="([^"]+)"[^>]*>次の10件を表示</a>', document)
    next_url = None
    if next_links:
        if len(next_links) != 1:
            raise ValueError("Ambiguous published pagination")
        candidate = urljoin(url, html.unescape(next_links[0]))
        if not japan_reports.allowed(candidate, "ヒメマス", year, month) or parse_qs(
            urlsplit(candidate).query
        ).get("page") != [str(page + 1)]:
            raise ValueError("Published pagination changed calendar/species or skipped a page")
        next_url = candidate
    terminal = bool(last_pages and page >= int(last_pages[0]))
    rendered_next_url = next_url
    if terminal:
        next_url = None
    return rows, {
        "requested_month": f"{year}-{month:02}",
        "source_report_count": len(rows),
        "source_dates_match_month": bool(rows),
        "confirmed_empty": not rows,
        "published_next_url": next_url,
        "rendered_next_href_checked": rendered_next_url,
        "terminal_page_per_provider_marker": terminal,
        "pagination_preserves_month": bool(rendered_next_url),
        "last_pages_source_marker": last_pages,
    }


def check_job_budget(assets):
    if len(assets) > 4 or sum(a["bytes"] for a in assets) > 600_000:
        raise ValueError("Separate monthly job exceeds four HTML/600KB cap")
