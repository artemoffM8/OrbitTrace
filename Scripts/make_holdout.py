"""Generate offline test inputs with Skyfield. No OrbitTrace calls or scores."""
import argparse
import hashlib
import json
import random
from datetime import datetime, timezone
from pathlib import Path

import numpy as np
from skyfield.api import EarthSatellite, load, wgs84

FIXTURES = Path(__file__).resolve().parents[1] / "Sources/TraceBench/Fixtures"
SNAPSHOT = "58277eac9e28725eee98275f355335aac31a2747c1d82411f975e885d2ed5fb4"
# Public city centres, elevation (m), start of evening sampling window (UTC).
SITES = [("Wellington", -41.2865, 174.7762, 12, 8, 40),
         ("Berlin", 52.52, 13.405, 34, 16, 0)]


def eligible(row):
    return ("2026-12-26T12" <= row["EPOCH"] < "2026-12-27T06"
            and 11.6 < row["MEAN_MOTION"] < 16.2
            and row["ECCENTRICITY"] < 0.015 and abs(row["BSTAR"]) < 0.1
            and abs(row["MEAN_MOTION_DOT"]) < 0.02 and abs(row["MEAN_MOTION_DDOT"]) < 0.02)


def select(source, excluded):
    raw = source.read_bytes()
    if hashlib.sha256(raw).hexdigest() != SNAPSHOT:
        raise ValueError("Expected the archived Active snapshot. Omit --active for offline replay.")
    candidates = [r for r in json.loads(raw) if r["NORAD_CAT_ID"] not in excluded and eligible(r)]
    candidates.sort(key=lambda r: hashlib.sha256(f"sky-v1/{r['NORAD_CAT_ID']}".encode()).digest())
    return candidates[:1536]


def utc(hour, minute):
    return int(datetime(2026, 12, 27, hour, minute, tzinfo=timezone.utc).timestamp())


def windows(position, alt, zenith):
    # Approximate sunlight on this date only. Keep an 80 km buffer outside
    # a cylindrical shadow. Selection never uses the production pass planner.
    ra, dec = np.radians([276.0, -23.3])
    sun = np.array([np.cos(ra)*np.cos(dec), np.sin(ra)*np.cos(dec), np.sin(dec)])
    dot = sun @ position
    clear = np.sum(position**2, axis=0) - np.minimum(dot, 0.0)**2 > (6378 + 80)**2
    dark = sun @ zenith < np.sin(np.radians(-7))
    mask = (alt > 12) & clear & dark
    edges = np.flatnonzero(np.diff(np.r_[False, mask, False].astype(int)))
    return edges.reshape(-1, 2)


def site_cases(ts, fleet, site):
    name, lat, lon, meters, hour, minute = site
    observer = wgs84.latlon(lat, lon, elevation_m=meters)
    offsets = np.arange(0, 100*60+1, 10)
    times = ts.utc(2026, 12, 27, hour, minute, offsets)
    zenith = observer.at(times).position.km
    zenith /= np.linalg.norm(zenith, axis=0)
    cases = []
    for sat_id, sat in fleet:
        pos = sat.at(times)
        relative = sat - observer
        heights = relative.at(times).altaz()[0].degrees
        for start, stop in windows(pos.position.km, heights, zenith):
            available = int(offsets[stop-1] - offsets[start])
            if available < 60:
                continue
            rng = random.Random(f"sky-v1/{name}/{sat_id}/{start}")
            length = rng.randrange(60, min(140, available)+1, 2)
            begin = int(offsets[start]) + rng.randint(0, available-length)
            seconds = [0, *sorted(rng.sample(range(1, length), rng.randint(5, 14))), length]
            moments = ts.utc(2026, 12, 27, hour, minute, begin + np.array(seconds))
            el, az, _ = relative.at(moments).altaz()
            bias = rng.uniform(-0.5, 0.5)
            marks = [[round((a+bias+rng.gauss(0, 0.75)) % 360, 5), round(h+rng.gauss(0, 0.65), 5)]
                     for a, h in zip(az.degrees, el.degrees)]
            first = utc(hour, minute) + begin
            cases.append(dict(target=sat_id, start=first+rng.randint(-2, 2),
                              midpoint=first+length//2+rng.randint(-60, 60),
                              duration=round(length*rng.uniform(0.85, 1.15)), marks=marks))
    return dict(name=name, lat=lat, lon=lon, meters=meters, cases=cases)


def write(path, records):
    path.write_text(json.dumps(records, separators=(",", ":"), allow_nan=False)+"\n", encoding="utf-8")
    print(path.name, hashlib.sha256(path.read_bytes()).hexdigest())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--active", type=Path, help="Optional original CelesTrak snapshot")
    parser.add_argument("--out", type=Path, default=Path.cwd())
    args = parser.parse_args()
    args.out.mkdir(exist_ok=True, parents=True)
    excluded = {r["NORAD_CAT_ID"] for r in json.loads((FIXTURES/"FirstLight.json").read_bytes())}
    catalog = "HoldoutGP.json"
    rows = (select(args.active, excluded) if args.active
            else json.loads((FIXTURES/catalog).read_bytes()))
    ids = {r["NORAD_CAT_ID"] for r in rows}
    if ids & excluded or len(ids) != len(rows) or len(ids) != 1536:
        raise ValueError("Overlapping, repeated or missing orbit IDs")
    if args.active:
        write(args.out/catalog, rows)
    ts = load.timescale(builtin=True)
    fleet = [(r["NORAD_CAT_ID"], EarthSatellite.from_omm(ts, r)) for r in rows]
    sites = [site_cases(ts, fleet, site) for site in SITES]
    for s in sites:
        print(s["name"], len(s["cases"]), "strokes")
    write(args.out/"HoldoutLines.json", sites)


if __name__ == "__main__":
    main()
