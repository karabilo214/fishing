"""Photos of lakes from Wikimedia Commons, through Wikidata (free licences only).

1. `candidates`: lakes and reservoirs of a country that have a coordinate and an image in
   Wikidata (SPARQL) -> NDJSON with label, point and Commons file name.
2. The backend attaches waterbody ids: `php artisan waterbodies:match-points`.
3. `download`: for each matched line, the file's licence and author are read from Commons;
   only public domain, CC0, CC BY and CC BY-SA files without extra restrictions are taken.
   The picture is cropped to the card's 16:9 and saved as WebP with a manifest line for
   `php artisan waterbody-images:import`.

    python3 -m tools.geodata.wikimedia_photos candidates --country Q33 OUT.ndjson
    python3 -m tools.geodata.wikimedia_photos download MATCHED.ndjson OUT_DIR

The adapted (cropped) file stays under the original licence; its credit names the author,
the licence and Wikimedia Commons.
"""

from __future__ import annotations

import argparse
import html
import io
import json
import re
import sys
import time
import urllib.parse
import urllib.request
from pathlib import Path

USER_AGENT = "FishTactix-geodata/1.0 (https://fishtactix.com; lake photos import)"
SPARQL_URL = "https://query.wikidata.org/sparql"
COMMONS_API = "https://commons.wikimedia.org/w/api.php"
WIDTH, HEIGHT = 640, 360
LAKE = "Q23397"
RESERVOIR = "Q131681"
# Direct instance-of classes instead of a subclass walk, which times out for large countries:
# glacial lake, artificial lake.
MORE_KINDS = ("Q211302", "Q3253281")
FILE_PATH = re.compile(r"Special:FilePath/(.+)$")
TAGS = re.compile(r"<[^>]+>")


LANGUAGES = ("fi", "sv", "nb", "no", "et", "lv", "lt", "ru", "be", "uk", "pl", "de", "da", "en")


def sparql(country):
    """Lakes and reservoirs with a point and an image. Labels come straight from rdfs:label
    (the label service is far slower for whole countries); one row per label language."""
    kinds = " ".join("wd:" + k for k in (LAKE, RESERVOIR, *MORE_KINDS))
    langs = ", ".join(f'"{lang}"' for lang in LANGUAGES)
    return f"""
SELECT ?item ?label ?coord ?image WHERE {{
  VALUES ?kind {{ {kinds} }}
  ?item wdt:P31 ?kind; wdt:P17 wd:{country}; wdt:P625 ?coord; wdt:P18 ?image.
  OPTIONAL {{ ?item rdfs:label ?label FILTER(LANG(?label) IN ({langs})) }}
}}"""


def parse_point(wkt):
    """'Point(lon lat)' -> (lat, lon), or None."""
    match = re.match(r"Point\(([-\d.eE]+) ([-\d.eE]+)\)", wkt or "")
    return None if match is None else (float(match.group(2)), float(match.group(1)))


def candidate(binding):
    """One SPARQL result row -> candidate line, or None when unusable."""
    point = parse_point(binding.get("coord", {}).get("value"))
    image = FILE_PATH.search(binding.get("image", {}).get("value", ""))
    if point is None or image is None:
        return None
    return {
        "wikidata": binding["item"]["value"].rsplit("/", 1)[-1],
        "label": binding.get("label", {}).get("value"),
        "label_lang": binding.get("label", {}).get("xml:lang"),
        "latitude": point[0],
        "longitude": point[1],
        "file": urllib.parse.unquote(image.group(1)).replace("_", " "),
    }


def label_rank(line):
    """Local languages first, English last, no label after all."""
    lang = line.get("label_lang")
    return LANGUAGES.index(lang) if lang in LANGUAGES else len(LANGUAGES)


def free_licence(meta):
    """Licence name when the file may be used in a commercial app with credit; else None."""
    licence = (meta.get("LicenseShortName") or "").strip()
    low = licence.lower()
    if meta.get("Restrictions", "").strip():
        return None  # personality rights, trademarks...
    if "nc" in re.split(r"[\s-]+", low) or "nd" in re.split(r"[\s-]+", low):
        return None
    if low.startswith(("cc0", "public domain", "pd")) or re.match(r"cc by(-sa)? \d", low):
        return licence
    return None


def plain(text):
    return html.unescape(TAGS.sub("", text or "")).strip()


def credit(meta, licence):
    """The credit line, or None when the licence needs an author that is not given."""
    author = plain(meta.get("Artist"))[:200]
    public = licence.lower().startswith(("cc0", "public domain", "pd"))
    if not author and not public:
        return None, None
    who = author or "unknown author"
    return author or None, f"Photo: {who}, {licence}, via Wikimedia Commons"


def captured_on(meta):
    match = re.match(r"(\d{4}-\d{2}-\d{2})", plain(meta.get("DateTimeOriginal")))
    return match.group(1) if match else None


def crop_16_9(image):
    """Centre crop to the card's aspect ratio, then resize."""
    w, h = image.size
    target = WIDTH / HEIGHT
    if w / h > target:
        nw = int(h * target)
        box = ((w - nw) // 2, 0, (w - nw) // 2 + nw, h)
    else:
        nh = int(w / target)
        box = (0, (h - nh) // 2, w, (h - nh) // 2 + nh)
    return image.crop(box).resize((WIDTH, HEIGHT))


def _get(url, params=None, accept="application/json", timeout=60):
    if urllib.parse.urlparse(url).scheme != "https":
        raise ValueError(f"Only https URLs are fetched: {url}")
    if params:
        url += "?" + urllib.parse.urlencode(params)
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT, "Accept": accept})  # noqa: S310 (https checked)
    with urllib.request.urlopen(request, timeout=timeout) as response:  # noqa: S310 (https checked)
        return response.read()


def candidates(country, output):
    data = None
    for attempt in range(3):
        try:
            raw = _get(
                SPARQL_URL, {"query": sparql(country)}, "application/sparql-results+json", 180
            )
            data = json.loads(raw)
            break
        except (TimeoutError, json.JSONDecodeError, OSError) as error:
            print(f"query attempt {attempt + 1} failed: {error}", file=sys.stderr)
            time.sleep(30)
    if data is None:
        raise SystemExit("Wikidata query failed")
    best = {}
    for binding in data["results"]["bindings"]:
        line = candidate(binding)
        if line is None:
            continue
        current = best.get(line["wikidata"])
        if current is None or label_rank(line) < label_rank(current):
            best[line["wikidata"]] = line
    written = 0
    with output.open("w") as out:
        for line in best.values():
            line.pop("label_lang", None)
            out.write(json.dumps(line, ensure_ascii=False) + "\n")
            written += 1
    print(json.dumps({"candidates": written}))


def imageinfo(files):
    """Commons metadata of up to 50 files: name -> info."""
    data = json.loads(
        _get(
            COMMONS_API,
            {
                "action": "query",
                "format": "json",
                "prop": "imageinfo",
                "iiprop": "url|extmetadata|size",
                "iiurlwidth": 1000,
                "titles": "|".join("File:" + f for f in files),
            },
        )
    )
    out = {}
    normalized = {n["to"]: n["from"] for n in data["query"].get("normalized", [])}
    for page in data["query"]["pages"].values():
        if "imageinfo" not in page:
            continue
        name = normalized.get(page["title"], page["title"])[len("File:") :]
        info = page["imageinfo"][0]
        info["meta"] = {k: v.get("value", "") for k, v in info.get("extmetadata", {}).items()}
        out[name] = info
    return out


def download(matched, out_dir):
    from PIL import Image

    out_dir.mkdir(parents=True, exist_ok=True)
    manifest_path = out_dir / "manifest.ndjson"
    done = set()
    if manifest_path.exists():
        done = {json.loads(line)["waterbody_id"] for line in manifest_path.read_text().splitlines()}
    lines = [json.loads(line) for line in matched.read_text().splitlines() if line.strip()]
    lines = [line for line in lines if line["waterbody_id"] not in done]
    written = refused = failed = 0
    with manifest_path.open("a") as manifest:
        for start in range(0, len(lines), 50):
            batch = lines[start : start + 50]
            try:
                infos = imageinfo([line["file"] for line in batch])
            except Exception as error:
                failed += len(batch)
                print(f"metadata failed: {error}", file=sys.stderr)
                continue
            for line in batch:
                info = infos.get(line["file"])
                licence = free_licence(info["meta"]) if info else None
                author, attribution = credit(info["meta"], licence) if licence else (None, None)
                if not info or not licence or not attribution or info.get("width", 0) < WIDTH:
                    refused += 1
                    continue
                try:
                    raw = _get(info["thumburl"], accept="image/*")
                    image = crop_16_9(Image.open(io.BytesIO(raw)).convert("RGB"))
                except Exception as error:
                    failed += 1
                    print(f"download failed {line['file']}: {error}", file=sys.stderr)
                    continue
                file = f"{line['waterbody_id']}.webp"
                image.save(out_dir / file, "WEBP", quality=78, method=6)
                manifest.write(
                    json.dumps(
                        {
                            "waterbody_id": line["waterbody_id"],
                            "kind": "photo",
                            "file": file,
                            "width": WIDTH,
                            "height": HEIGHT,
                            "source": "wikimedia-commons",
                            "source_ref": info.get("descriptionurl"),
                            "author": author,
                            "licence": licence,
                            "licence_url": info["meta"].get("LicenseUrl") or None,
                            "attribution": attribution,
                            "captured_on": captured_on(info["meta"]),
                        },
                        ensure_ascii=False,
                    )
                    + "\n"
                )
                manifest.flush()
                written += 1
                time.sleep(0.2)  # be gentle with upload.wikimedia.org
    print(json.dumps({"written": written, "refused": refused, "failed": failed}))


def main(argv=None):
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    sub = parser.add_subparsers(dest="command", required=True)
    c = sub.add_parser("candidates")
    c.add_argument("--country", required=True, help="Wikidata id of the country, e.g. Q33")
    c.add_argument("output", type=Path)
    d = sub.add_parser("download")
    d.add_argument("matched", type=Path)
    d.add_argument("out_dir", type=Path)
    args = parser.parse_args(argv)
    if args.command == "candidates":
        candidates(args.country, args.output)
    else:
        download(args.matched, args.out_dir)


if __name__ == "__main__":
    main()
