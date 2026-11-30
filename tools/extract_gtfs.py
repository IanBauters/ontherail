"""Extract station and corridor-service data from the SNCB/NMBS GTFS feed.

GTFS gives us scheduled passenger information: stop order, arrival and
departure times, dwell times, and the operating calendar. It does NOT give track
paths, platform tracks, signals or speed restrictions, so nothing here is used
to define geometry. Phase 5 maps these services onto the track graph.

Two outputs:
  data/raw/gtfs_stops.json           every stop, with WGS84 coordinates
  data/processed/services_corridor.json
                                     services that run Kortrijk -> Gent-Sint-Pieters
                                     -> Brussels, exactly as scheduled

Usage:  python3 tools/extract_gtfs.py
"""

from __future__ import annotations

import csv
import io
import json
import os
import sys
import zipfile
from collections import defaultdict

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ZIP = os.path.join(ROOT, "data", "raw", "nmbs_gtfs.zip")
RAW = os.path.join(ROOT, "data", "raw")
PROC = os.path.join(ROOT, "data", "processed")

# GTFS stop names in this feed are French. These are the corridor anchors.
KORTRIJK = "Courtrai"
GENT_SP = "Gand-Saint-Pierre"
BRUSSELS = {"Bruxelles-Midi", "Bruxelles-Central", "Bruxelles-Nord"}


def read_table(zf: zipfile.ZipFile, name: str):
    with zf.open(name) as fh:
        return list(csv.DictReader(io.TextIOWrapper(fh, encoding="utf-8-sig")))


def hhmmss(t: str) -> int:
    h, m, s = (int(x) for x in t.split(":"))
    return h * 3600 + m * 60 + s


def main() -> int:
    if not os.path.exists(ZIP):
        print("missing data/raw/nmbs_gtfs.zip - run tools/fetch_infrabel.py")
        return 1
    os.makedirs(PROC, exist_ok=True)

    with zipfile.ZipFile(ZIP) as zf:
        stops = read_table(zf, "stops.txt")
        routes = {r["route_id"]: r for r in read_table(zf, "routes.txt")}
        trips = read_table(zf, "trips.txt")
        stop_times = read_table(zf, "stop_times.txt")
        calendar = {c["service_id"]: c for c in read_table(zf, "calendar.txt")}
        feed_info = read_table(zf, "feed_info.txt")

    # --- stops -----------------------------------------------------------
    # Keep parent stations and platforms; the game needs both, since platform
    # codes are what a driver actually sees.
    stop_out = []
    for s in stops:
        try:
            lat, lon = float(s["stop_lat"]), float(s["stop_lon"])
        except (TypeError, ValueError):
            continue
        stop_out.append({
            "id": s["stop_id"],
            "name": s["stop_name"],
            "lat": lat,
            "lon": lon,
            "platform": s.get("platform_code", ""),
            "parent": s.get("parent_station", ""),
            "location_type": s.get("location_type", "0"),
        })
    with open(os.path.join(RAW, "gtfs_stops.json"), "w", encoding="utf-8") as fh:
        json.dump(stop_out, fh, ensure_ascii=False)
    print(f"stops                 : {len(stop_out)}")

    names = {}
    for s in stop_out:
        names.setdefault(s["name"], s)

    # --- corridor services ----------------------------------------------
    by_trip = defaultdict(list)
    for st in stop_times:
        by_trip[st["trip_id"]].append(st)
    for seq in by_trip.values():
        seq.sort(key=lambda x: int(x["stop_sequence"]))

    name_of = {s["id"]: s["name"] for s in stop_out}
    trip_by_id = {t["trip_id"]: t for t in trips}

    services = []
    for tid, seq in by_trip.items():
        names_seq = [name_of.get(s["stop_id"], "") for s in seq]
        if KORTRIJK not in names_seq or GENT_SP not in names_seq:
            continue
        ik = names_seq.index(KORTRIJK)
        ig = names_seq.index(GENT_SP)
        ib = next((i for i, nm in enumerate(names_seq) if nm in BRUSSELS), None)
        if ib is None or not (ik < ig < ib):
            continue
        t = trip_by_id[tid]
        rt = routes[t["route_id"]]
        seg = seq[ik:ib + 1]
        services.append({
            "trip_id": tid,
            "service_id": t["service_id"],
            "train_number": t.get("trip_short_name", ""),
            "train_type": rt.get("route_short_name", ""),
            "route_long_name": rt.get("route_long_name", ""),
            "headsign": t.get("trip_headsign", ""),
            "stops": [{
                "name": name_of.get(s["stop_id"], ""),
                "stop_id": s["stop_id"],
                "arr": s["arrival_time"],
                "dep": s["departure_time"],
                "arr_s": hhmmss(s["arrival_time"]),
                "dep_s": hhmmss(s["departure_time"]),
                "dwell_s": hhmmss(s["departure_time"]) - hhmmss(s["arrival_time"]),
            } for s in seg],
        })

    services.sort(key=lambda s: (s["stops"][0]["dep_s"], s["train_number"]))
    out = {
        "source": "SNCB/NMBS GTFS via iRail",
        "feed_info": feed_info[0] if feed_info else {},
        "corridor": "Courtrai -> Gand-Saint-Pierre -> Brussels",
        "count": len(services),
        "note": "Scheduled passenger data only. Track paths are assigned in Phase 5.",
        "services": services,
    }
    path = os.path.join(PROC, "services_corridor.json")
    with open(path, "w", encoding="utf-8") as fh:
        json.dump(out, fh, ensure_ascii=False, indent=1)

    print(f"corridor services     : {len(services)}")
    if services:
        s = services[0]
        print(f"   example: train {s['train_number']} {s['train_type']} "
              f"{s['route_long_name']} -> {s['headsign']}")
        for st in s["stops"]:
            print(f"      {st['name']:<26} arr {st['arr']}  dep {st['dep']}  "
                  f"dwell {st['dwell_s']}s")
    print(f"written -> {os.path.relpath(path, ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
