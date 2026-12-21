"""Builds Resources/airports.tsv from OurAirports' public-domain airports.csv.

Usage: python3 tools/build_airports.py path/to/airports.csv FlightTimer.swiftpm/Resources/airports.tsv
Source: https://github.com/davidmegginson/ourairports-data (airports.csv)

Output columns (tab separated, no header):
size(L/M/S)  code  ident  name  city  country(ISO)  latitude  longitude
"""
import csv
import sys

SIZES = {"large_airport": "L", "medium_airport": "M", "small_airport": "S"}
ORDER = {"L": 0, "M": 1, "S": 2}


def clean(s):
    return " ".join((s or "").replace("\t", " ").split())


def main(src, dst):
    rows = []
    with open(src, encoding="utf-8", newline="") as f:
        for r in csv.DictReader(f):
            size = SIZES.get(r["type"])
            if not size:
                continue
            try:
                lat = float(r["latitude_deg"])
                lon = float(r["longitude_deg"])
            except ValueError:
                continue
            if "(duplicate)" in r["name"].lower():
                continue
            ident = clean(r["ident"])
            code = clean(r["iata_code"]) or clean(r["icao_code"]) or clean(r["gps_code"]) or ident
            rows.append((size, code, ident, clean(r["name"]), clean(r["municipality"]),
                         clean(r["iso_country"]), f"{lat:.5f}", f"{lon:.5f}"))
    rows.sort(key=lambda r: (ORDER[r[0]], r[3].lower()))
    with open(dst, "w", encoding="utf-8", newline="\n") as f:
        for r in rows:
            f.write("\t".join(r) + "\n")
    print(f"wrote {len(rows)} airports to {dst}")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
