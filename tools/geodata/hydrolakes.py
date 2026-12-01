"""HydroLAKES v1.0 (CC BY 4.0) -> newline-delimited GeoJSON features for the backend import.

Only lakes of the requested continents are exported (first launch: Europe and Asia,
ADR-0010). Average depth and volume are geostatistical estimates unless HydroLAKES marks
the volume as reported; the status travels with every value. Missing names stay null.

    python3 -m tools.geodata.hydrolakes SHP OUTPUT.ndjson.gz --sha256 PIN
"""

from __future__ import annotations

import argparse
import gzip
import hashlib
import json
import math
from pathlib import Path

SOURCE = "hydrolakes-v10"
ATTRIBUTION = (
    "HydroLAKES v1.0, Messager et al. (2016), Nature Communications 7:13603, "
    "doi:10.1038/ncomms13603, CC BY 4.0"
)
FIELDS = [
    "Hylak_id",
    "Lake_name",
    "Country",
    "Continent",
    "Lake_type",
    "Lake_area",
    "Shore_len",
    "Vol_total",
    "Vol_src",
    "Depth_avg",
    "Elevation",
    "Pour_long",
    "Pour_lat",
]
KINDS = {1: "lake", 2: "reservoir", 3: "regulated_lake"}
# HydroLAKES technical documentation v1.0: 1 = reported lake volume, 2 = reported reservoir
# volume (GRanD), 3 = geostatistical estimate.
VOLUME_STATUS = {1: "reported", 2: "reported", 3: "modelled"}

# HydroLAKES country names -> ISO 3166-1 alpha-2 for the exported continents.
# Names without an ISO code (e.g. Northern Cyprus) map to None and keep the source name.
COUNTRIES = {
    "Afghanistan": "AF",
    "Albania": "AL",
    "Armenia": "AM",
    "Australia": "AU",
    "Austria": "AT",
    "Azerbaijan": "AZ",
    "Bahrain": "BH",
    "Bangladesh": "BD",
    "Belarus": "BY",
    "Belgium": "BE",
    "Bhutan": "BT",
    "Bosnia and Herzegovina": "BA",
    "Brunei": "BN",
    "Bulgaria": "BG",
    "Cambodia": "KH",
    "China": "CN",
    "Croatia": "HR",
    "Cyprus": "CY",
    "Czech Republic": "CZ",
    "Denmark": "DK",
    "East Timor": "TL",
    "Estonia": "EE",
    "Finland": "FI",
    "France": "FR",
    "Georgia": "GE",
    "Germany": "DE",
    "Greece": "GR",
    "Hungary": "HU",
    "Iceland": "IS",
    "India": "IN",
    "Indonesia": "ID",
    "Iran": "IR",
    "Iraq": "IQ",
    "Ireland": "IE",
    "Israel": "IL",
    "Italy": "IT",
    "Japan": "JP",
    "Jordan": "JO",
    "Kazakhstan": "KZ",
    "Kosovo": "XK",
    "Kuwait": "KW",
    "Kyrgyzstan": "KG",
    "Laos": "LA",
    "Latvia": "LV",
    "Lebanon": "LB",
    "Lithuania": "LT",
    "Luxembourg": "LU",
    "Macedonia": "MK",
    "Malaysia": "MY",
    "Maldives": "MV",
    "Moldova": "MD",
    "Mongolia": "MN",
    "Montenegro": "ME",
    "Myanmar": "MM",
    "Nepal": "NP",
    "Netherlands": "NL",
    "North Korea": "KP",
    "Northern Cyprus": None,
    "Norway": "NO",
    "Oman": "OM",
    "Pakistan": "PK",
    "Philippines": "PH",
    "Poland": "PL",
    "Portugal": "PT",
    "Qatar": "QA",
    "Republic of Serbia": "RS",
    "Romania": "RO",
    "Russia": "RU",
    "Saudi Arabia": "SA",
    "Singapore": "SG",
    "Slovakia": "SK",
    "Slovenia": "SI",
    "South Korea": "KR",
    "Spain": "ES",
    "Sri Lanka": "LK",
    "Sweden": "SE",
    "Switzerland": "CH",
    "Syria": "SY",
    "Taiwan": "TW",
    "Tajikistan": "TJ",
    "Thailand": "TH",
    "Turkey": "TR",
    "Turkmenistan": "TM",
    "Ukraine": "UA",
    "United Arab Emirates": "AE",
    "United Kingdom": "GB",
    "Uzbekistan": "UZ",
    "Vietnam": "VN",
    "Yemen": "YE",
}


# Source names outside Eurasia, retaining historical spellings from HydroLAKES v1.0.
COUNTRIES.update(
    {
        "Algeria": "DZ",
        "Angola": "AO",
        "Antigua and Barbuda": "AG",
        "Argentina": "AR",
        "Belize": "BZ",
        "Benin": "BJ",
        "Bolivia": "BO",
        "Botswana": "BW",
        "Brazil": "BR",
        "Burkina Faso": "BF",
        "Burundi": "BI",
        "Cameroon": "CM",
        "Canada": "CA",
        "Cape Verde": "CV",
        "Central African Republic": "CF",
        "Chad": "TD",
        "Chile": "CL",
        "Colombia": "CO",
        "Comoros": "KM",
        "Costa Rica": "CR",
        "Cuba": "CU",
        "Democratic Republic of the Congo": "CD",
        "Djibouti": "DJ",
        "Dominican Republic": "DO",
        "Ecuador": "EC",
        "Egypt": "EG",
        "El Salvador": "SV",
        "Equatorial Guinea": "GQ",
        "Eritrea": "ER",
        "Ethiopia": "ET",
        "Federated States of Micronesia": "FM",
        "Fiji": "FJ",
        "Gabon": "GA",
        "Gambia": "GM",
        "Ghana": "GH",
        "Guatemala": "GT",
        "Guinea": "GN",
        "Guinea Bissau": "GW",
        "Guyana": "GY",
        "Haiti": "HT",
        "Honduras": "HN",
        "Ivory Coast": "CI",
        "Jamaica": "JM",
        "Kenya": "KE",
        "Kiribati": "KI",
        "Lesotho": "LS",
        "Liberia": "LR",
        "Libya": "LY",
        "Madagascar": "MG",
        "Malawi": "MW",
        "Mali": "ML",
        "Mauritania": "MR",
        "Mauritius": "MU",
        "Mexico": "MX",
        "Morocco": "MA",
        "Mozambique": "MZ",
        "Namibia": "NA",
        "New Zealand": "NZ",
        "Nicaragua": "NI",
        "Niger": "NE",
        "Nigeria": "NG",
        "Palau": "PW",
        "Panama": "PA",
        "Papua New Guinea": "PG",
        "Paraguay": "PY",
        "Peru": "PE",
        "Republic of Congo": "CG",
        "Rwanda": "RW",
        "Saint Kitts and Nevis": "KN",
        "Samoa": "WS",
        "Senegal": "SN",
        "Seychelles": "SC",
        "Sierra Leone": "SL",
        "Solomon Islands": "SB",
        "Somalia": "SO",
        "South Africa": "ZA",
        "South Sudan": "SS",
        "Sudan": "SD",
        "Suriname": "SR",
        "Swaziland": "SZ",
        "The Bahamas": "BS",
        "Togo": "TG",
        "Tonga": "TO",
        "Trinidad and Tobago": "TT",
        "Tunisia": "TN",
        "Tuvalu": "TV",
        "Uganda": "UG",
        "United Republic of Tanzania": "TZ",
        "United States of America": "US",
        "Uruguay": "UY",
        "Vanuatu": "VU",
        "Venezuela": "VE",
        "Zambia": "ZM",
        "Zimbabwe": "ZW",
    }
)


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def _positive(value):
    if value is None:
        return None
    value = float(value)
    return value if math.isfinite(value) and value > 0 else None


def _finite(value):
    if value is None:
        return None
    value = float(value)
    return value if math.isfinite(value) else None


def feature(record, geometry):
    """One normalised feature in base units (m, m2, m3). ``geometry`` is a GeoJSON dict."""
    hylak = int(record["Hylak_id"])
    country = record["Country"] or None
    if country is not None and country not in COUNTRIES:
        raise ValueError(f"Unmapped HydroLAKES country: {country}")
    kind = KINDS.get(int(record["Lake_type"]))
    if kind is None:
        raise ValueError(f"Unknown lake type for {hylak}")
    status = VOLUME_STATUS.get(int(record["Vol_src"]))
    if status is None:
        raise ValueError(f"Unknown volume source for {hylak}")
    area = _positive(record["Lake_area"])
    if area is None:
        raise ValueError(f"Lake {hylak} has no positive area")
    volume = _positive(record["Vol_total"])
    depth = _positive(record["Depth_avg"])
    name = (record["Lake_name"] or "").strip() or None
    return {
        "type": "Feature",
        "geometry": geometry,
        "properties": {
            "source": SOURCE,
            "source_id": str(hylak),
            "name": name,
            "country_code": COUNTRIES.get(country) if country else None,
            "country_name": country,
            "kind": kind,
            "area_m2": area * 1e6,
            "shore_length_m": None
            if _positive(record["Shore_len"]) is None
            else float(record["Shore_len"]) * 1000,
            "volume_m3": None if volume is None else volume * 1e6,
            "volume_status": status if volume is not None else None,
            # Depth_avg = Vol_total / Lake_area, so it inherits the volume status.
            "depth_avg_m": depth,
            "depth_avg_status": status if depth is not None else None,
            "elevation_m": _finite(record["Elevation"]),
            "pour_point": [_finite(record["Pour_long"]), _finite(record["Pour_lat"])],
        },
    }


def export(shapefile: Path, output: Path, continents, expected_sha256=None):
    import shapely
    from pyogrio.raw import read

    if expected_sha256 is not None and sha256_file(shapefile) != expected_sha256:
        raise ValueError("HydroLAKES shapefile checksum mismatch")
    where = (
        None
        if continents is None
        else "Continent IN ({})".format(
            ", ".join("'" + c.replace("'", "''") + "'" for c in continents)
        )
    )
    meta, _, geometries, fields = read(shapefile, columns=FIELDS, where=where)
    # pyogrio returns fields in file order; map them by the names it reports.
    columns = dict(zip(meta["fields"], fields, strict=True))
    count = 0
    countries = {}
    tmp = output.with_suffix(output.suffix + ".tmp")
    output.parent.mkdir(parents=True, exist_ok=True)
    with gzip.open(tmp, "wt", encoding="utf-8") as out:
        for i, wkb in enumerate(geometries):
            geom = shapely.from_wkb(wkb)
            if not geom.is_valid:
                geom = shapely.make_valid(geom)
            geom = shapely.set_precision(geom, 1e-6)
            record = {name: columns[name][i] for name in FIELDS}
            item = feature(record, json.loads(shapely.to_geojson(geom)))
            out.write(json.dumps(item, separators=(",", ":"), ensure_ascii=False) + "\n")
            count += 1
            key = item["properties"]["country_code"] or "unknown"
            countries[key] = countries.get(key, 0) + 1
    tmp.replace(output)
    return {
        "source": SOURCE,
        "attribution": ATTRIBUTION,
        "licence": "CC BY 4.0",
        "input": shapefile.name,
        "input_sha256": sha256_file(shapefile),
        "continents": sorted(set(columns["Continent"])) if continents is None else list(continents),
        "scope": "world" if continents is None else "selected_continents",
        "features": count,
        "by_country": dict(sorted(countries.items())),
        "output_sha256": sha256_file(output),
    }


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("shapefile", type=Path)
    parser.add_argument("output", type=Path)
    scope = parser.add_mutually_exclusive_group()
    scope.add_argument("--continent", action="append", default=None)
    scope.add_argument("--all-continents", action="store_true")
    parser.add_argument("--sha256", default=None, help="expected SHA-256 of the .shp file")
    args = parser.parse_args(argv)
    manifest = export(
        args.shapefile,
        args.output,
        None if args.all_continents else args.continent or ["Europe", "Asia"],
        args.sha256,
    )
    manifest_path = args.output.with_name(args.output.name.split(".")[0] + ".manifest.json")
    manifest_path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n")
    print(json.dumps({k: manifest[k] for k in ("features", "output_sha256")}))


if __name__ == "__main__":
    main()
