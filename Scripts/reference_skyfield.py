"""Optional reproduction of the six topocentric fixtures. Tested with Skyfield 1.55."""
import json
from pathlib import Path

from skyfield.api import EarthSatellite, load, wgs84

ts = load.timescale(builtin=True)
samples = [
    ("Chamonix", 45.924, 6.870, 1035, 25544, 16257),
    ("Sydney", -33.869, 151.209, 32, 25544, 30530),
    ("Tokyo", 35.676, 139.650, 40, 48274, 24510),
    ("Singapore", 1.290, 103.850, 15, 20580, 38783),
    ("Rio de Janeiro", -22.907, -43.173, 10, 27424, 16485),
    ("London", 51.507, -0.128, 25, 25544, 16152),
]
catalog = Path(__file__).resolve().parents[1] / "Tests" / "OrbitTraceTests" / "Fixtures" / "Elements.json"
fleet = {row["NORAD_CAT_ID"]: EarthSatellite.from_omm(ts, row)
         for row in json.loads(catalog.read_text(encoding="utf-8"))}
for name, lat, lon, meters, number, tick in samples:
    site = wgs84.latlon(lat, lon, elevation_m=meters)
    moment = ts.utc(2026, 12, 25, 2, 0, tick)
    el, az, distance = (fleet[number] - site).at(moment).altaz()
    print(name, number, tick, el.degrees, az.degrees, distance.km)
