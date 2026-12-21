"""Builds Resources/airports.tsv from OurAirports' public-domain data.

Usage:
  python3 tools/build_airports.py airports.csv runways.csv FlightTimer.swiftpm/Resources/airports.tsv
Source: https://github.com/davidmegginson/ourairports-data (airports.csv, runways.csv)

Output columns (tab separated, no header):
size(L/M/S)  code  ident  name  city  country(ISO)  latitude  longitude  runways
runways = ";"-separated list of  lengthM,latA,lonA,latB,lonB,identA,identB
(A and B are the two runway thresholds; taking off from A heads towards B.)
"""
import csv
import math
import sys

SIZES = {"large_airport": "L", "medium_airport": "M", "small_airport": "S"}
ORDER = {"L": 0, "M": 1, "S": 2}
R = 6371.0


def clean(s):
    return " ".join((s or "").replace("\t", " ").split())


def num(s):
    try:
        return float(s)
    except (TypeError, ValueError):
        return None


def offset(lat, lon, bearing_deg, km):
    φ1, λ1, θ, δ = math.radians(lat), math.radians(lon), math.radians(bearing_deg), km / R
    φ2 = math.asin(math.sin(φ1) * math.cos(δ) + math.cos(φ1) * math.sin(δ) * math.cos(θ))
    λ2 = λ1 + math.atan2(math.sin(θ) * math.sin(δ) * math.cos(φ1), math.cos(δ) - math.sin(φ1) * math.sin(φ2))
    return math.degrees(φ2), (math.degrees(λ2) + 540) % 360 - 180


def ident_heading(ident):
    digits = ""
    for ch in ident:
        if ch.isdigit():
            digits += ch
        else:
            break
    if digits and 1 <= int(digits) <= 36:
        return int(digits) * 10.0
    return None


def runway_entry(r, airport_lat, airport_lon):
    if r["closed"] == "1":
        return None
    le, he = clean(r["le_ident"]), clean(r["he_ident"])
    if le.upper().startswith("H"):  # helipads
        return None
    length_m = (num(r["length_ft"]) or 0) * 0.3048
    la, loa, lb, lob = (num(r[k]) for k in
                        ("le_latitude_deg", "le_longitude_deg", "he_latitude_deg", "he_longitude_deg"))
    if None in (la, loa, lb, lob):
        heading = num(r["le_heading_degT"])
        if heading is None:
            heading = ident_heading(le)
        if heading is None or length_m < 100:
            return None
        # No exact ends: centre the runway on the airport.
        la, loa = offset(airport_lat, airport_lon, heading + 180, length_m / 2000)
        lb, lob = offset(airport_lat, airport_lon, heading, length_m / 2000)
    elif length_m < 100:
        φ1, φ2 = math.radians(la), math.radians(lb)
        h = math.sin((φ2 - φ1) / 2) ** 2 + math.cos(φ1) * math.cos(φ2) * math.sin(math.radians(lob - loa) / 2) ** 2
        length_m = 2 * R * 1000 * math.asin(math.sqrt(h))
        if length_m < 100:
            return None
    ids = [x.replace(",", "").replace(";", "") for x in (le, he)]
    return f"{length_m:.0f},{la:.5f},{loa:.5f},{lb:.5f},{lob:.5f},{ids[0]},{ids[1]}"


def main(airports_csv, runways_csv, dst):
    runways = {}
    with open(runways_csv, encoding="utf-8", newline="") as f:
        for r in csv.DictReader(f):
            runways.setdefault(r["airport_ident"], []).append(r)

    rows = []
    with_runways = 0
    with open(airports_csv, encoding="utf-8", newline="") as f:
        for r in csv.DictReader(f):
            size = SIZES.get(r["type"])
            if not size or "(duplicate)" in r["name"].lower():
                continue
            lat, lon = num(r["latitude_deg"]), num(r["longitude_deg"])
            if lat is None or lon is None:
                continue
            ident = clean(r["ident"])
            code = clean(r["iata_code"]) or clean(r["icao_code"]) or clean(r["gps_code"]) or ident
            entries = [e for e in (runway_entry(x, lat, lon) for x in runways.get(r["ident"], [])) if e]
            with_runways += bool(entries)
            rows.append((size, code, ident, clean(r["name"]), clean(r["municipality"]),
                         clean(r["iso_country"]), f"{lat:.5f}", f"{lon:.5f}", ";".join(entries)))
    rows.sort(key=lambda r: (ORDER[r[0]], r[3].lower()))
    with open(dst, "w", encoding="utf-8", newline="\n") as f:
        for r in rows:
            f.write("\t".join(r) + "\n")
    print(f"wrote {len(rows)} airports ({with_runways} with runways) to {dst}")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], sys.argv[3])
