#!/usr/bin/env python3
"""Build a route's timetable from the NMBS/SNCB GTFS feed.

Writes routes/<route>/timetable.json: every passenger train that runs over the
route, in both directions, with its calls on the route, and on which dates it
runs. The game reads this file; it never needs the feed itself.

    python3 tools/extract_timetable.py data/raw/nmbs_gtfs.zip routes/kortrijk-deinze

Rules:
  * A trip belongs to the route if it calls at two or more of the route's
    stations, and every stop between them lies within 1.2 km of the line
    (so a train that leaves via another line and comes back is not counted).
  * Running time between the first and last route call must imply at least
    30 km/h, which drops trips that reach both ends by a detour.
  * Trips that are identical apart from their calendar are merged: one train
    number, one set of times, the union of their dates.
  * Station names are given in Dutch where the feed has French.
"""
import csv, io, json, math, sys, zipfile, datetime
from collections import defaultdict

NL = {
    "Courtrai": "Kortrijk", "Gand-Saint-Pierre": "Gent-Sint-Pieters",
    "Gand-Dampoort": "Gent-Dampoort", "Bruxelles-Midi": "Brussel-Zuid",
    "Bruxelles-Central": "Brussel-Centraal", "Bruxelles-Nord": "Brussel-Noord",
    "Bruxelles-Luxembourg": "Brussel-Luxemburg", "Louvain": "Leuven",
    "Anvers-Central": "Antwerpen-Centraal", "Malines": "Mechelen", "Alost": "Aalst",
    "Saint-Nicolas": "Sint-Niklaas", "Mouscron": "Moeskroen", "Tournai": "Doornik",
    "Bruges": "Brugge", "Ostende": "Oostende", "Ypres": "Ieper",
    "Schaerbeek": "Schaarbeek", "Termonde": "Dendermonde", "Audenarde": "Oudenaarde",
    "Renaix": "Ronse", "Lille-Flandres": "Rijsel-Vlaanderen", "Lierre": "Lier",
    "Hal": "Halle", "Braine-le-Comte": "'s-Gravenbrakel", "Mons": "Bergen",
    "Liège-Guillemins": "Luik-Guillemins", "Saint-Trond": "Sint-Truiden",
    "Tirlemont": "Tienen", "Ath": "Aat", "Grammont": "Geraardsbergen",
    "Bruxelles-Aéroport-Zaventem": "Brussels Airport-Zaventem",
    "Poperinge": "Poperinge", "Welkenraedt": "Welkenraedt",
}


def nl(name):
    return NL.get(name, name)


def hms(t):
    h, m, s = (int(x) for x in t.split(":"))
    return h * 3600 + m * 60 + s


def haversine(a, b):
    R = 6371000.0
    la1, lo1, la2, lo2 = map(math.radians, (a[0], a[1], b[0], b[1]))
    d = math.sin((la2 - la1) / 2) ** 2 + math.cos(la1) * math.cos(la2) * math.sin((lo2 - lo1) / 2) ** 2
    return 2 * R * math.asin(math.sqrt(d))


def to_xy(p, ref):
    k = 111320.0
    return ((p[1] - ref[1]) * k * math.cos(math.radians(ref[0])), (p[0] - ref[0]) * 110540.0)


def seg_dist(p, a, b):
    ax, ay = a; bx, by = b; px, py = p
    dx, dy = bx - ax, by - ay
    L = dx * dx + dy * dy
    t = 0.0 if L == 0 else max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / L))
    qx, qy = ax + t * dx, ay + t * dy
    return math.hypot(px - qx, py - qy), t


def main(feed, route_dir):
    route = json.load(open(f"{route_dir}/route.json", encoding="utf-8"))
    z = zipfile.ZipFile(feed)
    read = lambda n: csv.DictReader(io.TextIOWrapper(z.open(n), encoding="utf-8-sig"))

    stops = {r["stop_id"]: r for r in read("stops.txt")}
    def station_name(sid):
        r = stops[sid]
        p = r.get("parent_station") or ""
        return stops[p]["stop_name"] if p in stops else r["stop_name"]
    def latlon(sid):
        r = stops[sid]
        return (float(r["stop_lat"]), float(r["stop_lon"]))

    # Route stations: chainage and position. Positions come from the feed.
    route_st = {}
    for st in route["stations"]:
        route_st[st["name"]] = float(st["s"])
        route_st[st.get("name_fr", st["name"])] = float(st["s"])
    pos = {}
    for sid, r in stops.items():
        if r["location_type"] == "1" and (r["stop_name"] in route_st):
            pos[nl(r["stop_name"])] = (float(r["stop_lat"]), float(r["stop_lon"]))
    chain = sorted({nl(n): s for n, s in route_st.items()}.items(), key=lambda x: x[1])
    ref = pos[chain[0][0]]
    poly = [(to_xy(pos[n], ref), s) for n, s in chain if n in pos]

    def on_line(ll):
        """Distance to the station chain, and chainage of the nearest point."""
        p = to_xy(ll, ref)
        best = (1e18, 0.0)
        for (a, sa), (b, sb) in zip(poly, poly[1:]):
            d, t = seg_dist(p, a, b)
            if d < best[0]:
                best = (d, sa + t * (sb - sa))
        return best

    routes = {r["route_id"]: r for r in read("routes.txt")}
    trips = {}
    for r in read("trips.txt"):
        rt = routes.get(r["route_id"], {})
        if rt.get("route_type") not in ("2", "100", "101", "102", "103", "106", "109"):
            continue
        trips[r["trip_id"]] = r

    calls = defaultdict(list)
    for r in read("stop_times.txt"):
        if r["trip_id"] in trips:
            calls[r["trip_id"]].append(r)

    services = {}
    for tid, cs in calls.items():
        cs.sort(key=lambda r: int(r["stop_sequence"]))
        names = [station_name(c["stop_id"]) for c in cs]
        idx = [i for i, n in enumerate(names) if n in route_st]
        if len(idx) < 2:
            continue
        ok = True
        out = []
        for i in range(idx[0], idx[-1] + 1):
            n = names[i]
            if n in route_st:
                s = route_st[n]
            else:
                d, s = on_line(latlon(cs[i]["stop_id"]))
                if d > 1200.0:
                    ok = False
                    break
            # pickup/drop-off type 1 means "no": a passing point, not a call.
            stops_here = not (cs[i]["pickup_type"] == "1" and cs[i]["drop_off_type"] == "1")
            out.append({
                "station": nl(n), "s": round(s, 1),
                "arr": hms(cs[i]["arrival_time"]), "dep": hms(cs[i]["departure_time"]),
                "platform": stops[cs[i]["stop_id"]].get("platform_code") or "",
                "stop": stops_here,
            })
        if not ok:
            continue
        ds = out[-1]["s"] - out[0]["s"]
        dt = out[-1]["arr"] - out[0]["dep"]
        if dt <= 0 or abs(ds) / dt < 30 / 3.6:
            continue
        t = trips[tid]
        rt = routes[t["route_id"]]
        key = (t["trip_short_name"], json.dumps([(c["station"], c["arr"], c["dep"]) for c in out]))
        svc = services.setdefault(key, {
            "number": t["trip_short_name"],
            "type": rt.get("route_short_name", ""),
            "line": rt.get("route_long_name", ""),
            "headsign": nl(t["trip_headsign"]),
            "origin": nl(names[0]),
            "dir": 1 if ds > 0 else -1,
            "calls": out,
            "service_ids": set(),
        })
        svc["service_ids"].add(t["service_id"])

    # Calendars, only for the service ids we use.
    used = set()
    for s in services.values():
        used |= s["service_ids"]
    info = next(read("feed_info.txt"))
    start = datetime.datetime.strptime(info["feed_start_date"].strip(), "%Y%m%d").date()
    end = datetime.datetime.strptime(info["feed_end_date"].strip(), "%Y%m%d").date()
    ndays = (end - start).days + 1
    days = {sid: bytearray(b"0" * ndays) for sid in used}
    wd = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
    for r in read("calendar.txt"):
        sid = r["service_id"]
        if sid not in days:
            continue
        a = datetime.datetime.strptime(r["start_date"], "%Y%m%d").date()
        b = datetime.datetime.strptime(r["end_date"], "%Y%m%d").date()
        d = max(a, start)
        while d <= min(b, end):
            if r[wd[d.weekday()]] == "1":
                days[sid][(d - start).days] = ord("1")
            d += datetime.timedelta(days=1)
    for r in read("calendar_dates.txt"):
        sid = r["service_id"]
        if sid not in days:
            continue
        d = datetime.datetime.strptime(r["date"], "%Y%m%d").date()
        if start <= d <= end:
            days[sid][(d - start).days] = ord("1") if r["exception_type"] == "1" else ord("0")

    out_services = []
    for s in services.values():
        mask = bytearray(b"0" * ndays)
        for sid in s["service_ids"]:
            for i, c in enumerate(days[sid]):
                if c == ord("1"):
                    mask[i] = ord("1")
        if b"1" not in mask:
            continue
        s = dict(s)
        del s["service_ids"]
        s["days"] = mask.decode()
        out_services.append(s)
    # One physical train can appear under two numbers - cross-border services
    # carry a French number (19xxx) and a Belgian one. Same direction and the
    # same times at every call is the same train: keep the shorter number.
    merged = {}
    for s in out_services:
        # Coupled portions that split or join at the end of the route share
        # every call but the last one's times, so that one is left out.
        k = (s["dir"], json.dumps([c["station"] for c in s["calls"]]),
             json.dumps([(c["arr"], c["dep"]) for c in s["calls"][:-1]]))
        if k in merged:
            m = merged[k]
            m["days"] = "".join("1" if a == "1" or b == "1" else "0"
                                for a, b in zip(m["days"], s["days"]))
            if len(s["number"]) < len(m["number"]):
                m["number"], s["number"] = s["number"], m["number"]
            m.setdefault("also", [])
            m["also"].append(s["number"] + " (" + s["headsign"] + ")")
        else:
            merged[k] = s
    out_services = list(merged.values())
    out_services.sort(key=lambda s: (s["calls"][0]["dep"], s["dir"]))

    result = {
        "source": "NMBS/SNCB GTFS (nmbssncb), via iRail",
        "licence": "NMBS/SNCB open data - check the publisher's terms before redistribution",
        "feed_version": info.get("feed_version", ""),
        "first_date": start.isoformat(),
        "days": ndays,
        "note": "Times are seconds after midnight local time and may exceed 86400. "
                "'days' has one character per date from first_date: 1 = runs.",
        "station_positions": {n: {"lat": p[0], "lon": p[1]} for n, p in pos.items()},
        "services": out_services,
    }
    json.dump(result, open(f"{route_dir}/timetable.json", "w", encoding="utf-8"),
              ensure_ascii=False, separators=(",", ":"))
    up = sum(1 for s in out_services if s["dir"] > 0)
    print(f"{route_dir}: {len(out_services)} services ({up} up, {len(out_services) - up} down), "
          f"{ndays} days from {start}")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
