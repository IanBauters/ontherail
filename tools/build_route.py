"""Build a driveable double-track route from Infrabel track geometry.

Pipeline
--------
    geosporen (line 75, Lambert 72)
        -> chain the published parts of each running track into one polyline
        -> slice each track between the two end stations
        -> resample the driving track at a fixed spacing with arc-length
           chainage, and pair every sample with its counterpart on the
           adjacent track by projection
        -> attach rail elevation from the 3D segment layer -> gradient
        -> derive curvature
        -> write a compact binary track (both tracks) + a JSON manifest

Why two tracks
--------------
Line 75 is double track for its whole length, and each running track is
published separately as `L 75_1` and `L 75_2`. Both chain into a single
continuous polyline, which means the second track does not have to be
approximated by offsetting the first: it is real geometry, and the separation
between them is whatever the railway actually is (measured at 3.75-3.78 m
along this corridor, which is the standard Belgian track centre spacing).

What is real data and what is derived
-------------------------------------
Real (Infrabel, CC0): horizontal alignment of both running tracks, track
                      identity, rail elevation, electrification, ETCS level.
Derived (documented formula): gradient (smoothed elevation difference),
                      curvature (heading change), and the *provisional* speed
                      profile, which is computed from curvature because Infrabel
                      publishes no line-speed dataset. Every derived field is
                      flagged in the manifest; see docs/03-data-plan.md.

Usage
-----
    python3 tools/build_route.py
    python3 tools/build_route.py --spacing 5 --out routes/kortrijk-deinze
"""

from __future__ import annotations

import argparse
import bisect
import json
import math
import os
import struct
import sys
import unicodedata

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "lib"))
import lambert72 as l72  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW = os.path.join(ROOT, "data", "raw")

MAGIC = b"BTSTRK02"
FORMAT_VERSION = 2

# Stations served, in travel order, with the running track the player drives.
#
# This is the real stop pattern of the corridor's IC service, taken from the
# GTFS feed rather than guessed: of 95 direct Kortrijk-Brussels trips, 78 stop
# Courtrai -> Harelbeke -> Waregem -> Deinze -> De Pinte -> Gand-Saint-Pierre.
# The slice ends at Deinze, which is where the vertical-slice phase stops.
#
# Names are the Dutch GTFS names, which is what the on-board displays and the
# HUD use; the French name is carried alongside because the GTFS stop list is
# keyed by it.
STATIONS = [
    # (gtfs_name_fr, display_name_nl, expect_track)
    ("Courtrai", "Kortrijk", "L 75_1"),
    ("Harelbeke", "Harelbeke", "L 75_1"),
    ("Waregem", "Waregem", "L 75_1"),
    ("Deinze", "Deinze", "L 75_1"),
]

# The two running tracks of line 75, and which one the player starts on.
DRIVE_TRACK = "L 75_1"
ADJACENT_TRACK = "L 75_2"

# --- Provisional speed profile ---------------------------------------------
# Infrabel publishes no line-speed dataset (see docs/03-data-plan.md). To give
# the route a varying, physically motivated limit we derive one from curvature
# using an uncompensated lateral acceleration limit, and cap it by a line-class
# maximum. This is NOT the official line speed and the manifest says so.
LATERAL_ACCEL_LIMIT = 0.65      # m/s^2, comfortable uncompensated lateral accel
LINE_CLASS_MAX_KMH = 120.0      # provisional ceiling for this corridor
MIN_LIMIT_KMH = 40.0
SPEED_SMOOTH_M = 300.0          # blend window so the profile has no steps


# ---------------------------------------------------------------------------
# Geometry helpers
# ---------------------------------------------------------------------------
def dist(a, b):
    return math.hypot(b[0] - a[0], b[1] - a[1])


def polyline_length(pts):
    return sum(dist(pts[i], pts[i + 1]) for i in range(len(pts) - 1))


def cumulative(pts):
    cum = [0.0]
    for i in range(len(pts) - 1):
        cum.append(cum[-1] + dist(pts[i], pts[i + 1]))
    return cum


def point_at(pts, cum, s):
    """Interpolate a position at chainage s along a polyline."""
    if s <= 0:
        return pts[0]
    if s >= cum[-1]:
        return pts[-1]
    i = bisect.bisect_right(cum, s) - 1
    seg = cum[i + 1] - cum[i]
    t = 0.0 if seg <= 1e-12 else (s - cum[i]) / seg
    return (
        pts[i][0] + (pts[i + 1][0] - pts[i][0]) * t,
        pts[i][1] + (pts[i + 1][1] - pts[i][1]) * t,
    )


def heading_at(pts, cum, s):
    """Unit heading (dx, dy) at chainage s."""
    d = 1.0
    a = point_at(pts, cum, max(0.0, s - d))
    b = point_at(pts, cum, min(cum[-1], s + d))
    dx, dy = b[0] - a[0], b[1] - a[1]
    n = math.hypot(dx, dy)
    return (1.0, 0.0) if n < 1e-12 else (dx / n, dy / n)


def project_onto(pts, cum, p):
    """Nearest point on a polyline: returns (distance_along, offset_m, xy)."""
    best = (0.0, float("inf"), pts[0])
    for i in range(len(pts) - 1):
        ax, ay = pts[i]
        bx, by = pts[i + 1]
        dx, dy = bx - ax, by - ay
        L2 = dx * dx + dy * dy
        t = 0.0 if L2 <= 1e-12 else ((p[0] - ax) * dx + (p[1] - ay) * dy) / L2
        t = max(0.0, min(1.0, t))
        qx, qy = ax + dx * t, ay + dy * t
        d = math.hypot(p[0] - qx, p[1] - qy)
        if d < best[1]:
            best = (cum[i] + t * math.sqrt(L2), d, (qx, qy))
    return best


def chain_parts(parts, tol=2.0):
    """Join published track parts into one or more continuous polylines.

    Infrabel splits each track into a handful of parts that are not returned in
    order. We greedily join on matching endpoints. If a track has a branch (two
    parts sharing one endpoint) the leftovers are returned as extra chains, so
    nothing is silently dropped.
    """
    remaining = [list(p) for p in parts if len(p) >= 2]
    chains = []
    while remaining:
        cur = remaining.pop(0)
        extended = True
        while extended:
            extended = False
            for i, cand in enumerate(remaining):
                if dist(cur[-1], cand[0]) <= tol:
                    cur = cur + cand[1:]
                elif dist(cur[-1], cand[-1]) <= tol:
                    cur = cur + list(reversed(cand))[1:]
                elif dist(cur[0], cand[-1]) <= tol:
                    cur = cand[:-1] + cur
                elif dist(cur[0], cand[0]) <= tol:
                    cur = list(reversed(cand))[:-1] + cur
                else:
                    continue
                remaining.pop(i)
                extended = True
                break
        chains.append(cur)
    return chains


def slice_chain(pts, cum, s0, s1):
    """Cut a polyline between two chainages, interpolating exact end points.

    Both tracks are single continuous chains, so the route between two stations
    is simply the piece of that chain between them. This replaces the endpoint
    graph search the single-track version needed, and removes its failure mode:
    a graph jump across a gap that does not exist.
    """
    if s1 < s0:
        rev = slice_chain(pts, cum, s1, s0)
        return list(reversed(rev))
    out = [point_at(pts, cum, s0)]
    for i in range(len(pts) - 1):
        if cum[i] > s0 and cum[i] < s1:
            out.append(pts[i])
    out.append(point_at(pts, cum, s1))
    # Drop duplicates that appear when a vertex lands exactly on an end point.
    dedup = [out[0]]
    for p in out[1:]:
        if dist(dedup[-1], p) > 1e-6:
            dedup.append(p)
    return dedup


# ---------------------------------------------------------------------------
# Elevation
# ---------------------------------------------------------------------------
class ElevationIndex:
    """Rail elevation lookup over the 3D track segment layer.

    A plain nearest-neighbour lookup is not good enough: the corridor layer
    contains sidings, yard tracks and bridges a few metres away, and a single
    mismatched vertex turns into a spurious 6% gradient. So we take the *median*
    of every vertex within a small radius, which rejects isolated outliers, and
    fall back to a wider radius only where the track is genuinely isolated.
    """

    def __init__(self, path, cell=120.0):
        self.cell = cell
        self.grid = {}
        with open(path, encoding="utf-8") as fh:
            doc = json.load(fh)
        n = 0
        for ft in doc["features"]:
            for c in ft["geometry"]["coordinates"]:
                if len(c) < 3 or c[2] == 0.0:
                    continue
                k = (int(c[0] // cell), int(c[1] // cell))
                self.grid.setdefault(k, []).append((c[0], c[1], c[2]))
                n += 1
        self.count = n

    def _candidates(self, x, y, radius):
        cx, cy = int(x // self.cell), int(y // self.cell)
        r = int(math.ceil(radius / self.cell))
        out = []
        r2 = radius * radius
        for dx in range(-r, r + 1):
            for dy in range(-r, r + 1):
                for px, py, pz in self.grid.get((cx + dx, cy + dy), ()):
                    if (px - x) ** 2 + (py - y) ** 2 <= r2:
                        out.append(pz)
        return out

    def at(self, x, y):
        for radius in (25.0, 45.0, 80.0):
            cand = self._candidates(x, y, radius)
            if cand:
                cand.sort()
                return cand[len(cand) // 2], radius
        return None, None


def median_filter(values, window):
    """Odd-window median filter; rejects isolated spikes in a profile."""
    if window <= 1:
        return list(values)
    half = window // 2
    n = len(values)
    out = []
    for i in range(n):
        lo = max(0, i - half)
        hi = min(n, i + half + 1)
        seg = sorted(values[lo:hi])
        out.append(seg[len(seg) // 2])
    return out


def smooth(values, window):
    if window <= 1:
        return list(values)
    half = window // 2
    n = len(values)
    out = []
    for i in range(n):
        lo = max(0, i - half)
        hi = min(n, i + half + 1)
        seg = [v for v in values[lo:hi] if v is not None]
        out.append(sum(seg) / len(seg) if seg else None)
    return out


# ---------------------------------------------------------------------------
# Export
# ---------------------------------------------------------------------------
def write_track(path, tracks, shared, stations, meta):
    """Write format v2: two (or more) track position tables, shared profiles.

    Layout (little endian):

        char[8]  magic "BTSTRK02"
        u32      format version (2)
        u32      sample count n
        f64 f64  Lambert 72 origin easting, northing
        f32      sample spacing (m)
        f32      grid convergence (deg)
        f32      route length (m)
        u32      station count
        u32      track count
        per track:  f32[n] easting, f32[n] northing, f32[n] elevation
        shared:     f32[n] chainage, grade, curvature, speed limit
        per station: u16 name length, utf8 name, f32 s, f32 offset,
                     u16 index, u16 flags

    The per-track positions are stored rather than a lateral offset, because
    both tracks are real geometry and their separation is not constant.
    """
    n = len(shared["s"])
    with open(path, "wb") as fh:
        fh.write(MAGIC)
        fh.write(struct.pack("<II", FORMAT_VERSION, n))
        fh.write(struct.pack("<ddf f f I I",
                             meta["origin_x"], meta["origin_y"],
                             meta["spacing_m"], meta["grid_convergence_deg"],
                             meta["length_m"], len(stations), len(tracks)))
        for t in tracks:
            fh.write(struct.pack(f"<{n}f", *t["x"]))
            fh.write(struct.pack(f"<{n}f", *t["y"]))
            fh.write(struct.pack(f"<{n}f", *t["z"]))
        for field in ("s", "grade", "curv", "vmax"):
            fh.write(struct.pack(f"<{n}f", *shared[field]))
        for st in stations:
            name = unicodedata.normalize("NFC", st["name"]).encode("utf-8")
            fh.write(struct.pack("<H", len(name)))
            fh.write(name)
            fh.write(struct.pack("<ffHH", st["s"], st["offset_m"],
                                 st["index"], st["flags"]))


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--spacing", type=float, default=5.0)
    ap.add_argument("--out", default=os.path.join(ROOT, "routes", "kortrijk-deinze"))
    args = ap.parse_args()

    # --- load and chain both running tracks -----------------------------
    doc = json.load(open(os.path.join(RAW, "l75_test.geojson"), encoding="utf-8"))
    by_track = {}
    for ft in doc["features"]:
        tc = ft["properties"]["trackcode"]
        by_track.setdefault(tc, []).append(
            [(c[0], c[1]) for c in ft["geometry"]["coordinates"]])

    chains = {}
    for tc, parts in sorted(by_track.items()):
        ch = chain_parts(parts)
        if len(ch) != 1:
            raise RuntimeError(f"{tc} chained into {len(ch)} pieces, expected 1")
        chains[tc] = ch[0]
        print(f"{tc:<10} {polyline_length(ch[0])/1000:7.2f} km  "
              f"{len(ch[0])} vertices")

    for need in (DRIVE_TRACK, ADJACENT_TRACK):
        if need not in chains:
            raise RuntimeError(f"running track {need} missing from geosporen")

    # --- locate the end stations on each track ---------------------------
    with open(os.path.join(RAW, "gtfs_stops.json"), encoding="utf-8") as fh:
        gtfs_stops = json.load(fh)

    def stop_xy(fr_name):
        hit = next((s for s in gtfs_stops if s["name"] == fr_name), None)
        if hit is None:
            raise RuntimeError(f"stop not found in GTFS: {fr_name}")
        return l72.wgs84_to_lambert72(hit["lat"], hit["lon"])

    first_fr = STATIONS[0][0]
    last_fr = STATIONS[-1][0]
    p_first = stop_xy(first_fr)
    p_last = stop_xy(last_fr)

    def chainage_on(track_code, p):
        pts = chains[track_code]
        cum = cumulative(pts)
        s, off, _xy = project_onto(pts, cum, p)
        return s, off

    print("\nstation projections:")
    station_slice = {}
    for tc in (DRIVE_TRACK, ADJACENT_TRACK):
        s_first, off_first = chainage_on(tc, p_first)
        s_last, off_last = chainage_on(tc, p_last)
        station_slice[tc] = (s_first, s_last)
        print(f"  {tc:<10} {first_fr:<12} s={s_first/1000:7.3f} km "
              f"(off {off_first:5.1f} m)   {last_fr:<8} s={s_last/1000:7.3f} km "
              f"(off {off_last:5.1f} m)")

    # --- slice both tracks between the two stations ----------------------
    sliced = {}
    for tc in (DRIVE_TRACK, ADJACENT_TRACK):
        pts = chains[tc]
        cum = cumulative(pts)
        s0, s1 = station_slice[tc]
        sliced[tc] = slice_chain(pts, cum, s0, s1)
    drive_len = polyline_length(sliced[DRIVE_TRACK])
    adj_len = polyline_length(sliced[ADJACENT_TRACK])
    print(f"\nsliced {DRIVE_TRACK}: {drive_len/1000:.3f} km")
    print(f"sliced {ADJACENT_TRACK}: {adj_len/1000:.3f} km "
          f"(difference {abs(drive_len-adj_len):.1f} m)")

    # --- resample the driving track --------------------------------------
    drive = sliced[DRIVE_TRACK]
    drive_cum = cumulative(drive)
    n = int(drive_len // args.spacing) + 1
    print(f"resampling: {n} samples @ {args.spacing} m")
    xy = [point_at(drive, drive_cum, i * args.spacing) for i in range(n)]

    # --- pair every sample with the adjacent track -----------------------
    # Projection rather than an offset: the second track is its own surveyed
    # geometry, so the pairing has to come from the data. Measured separation
    # along this corridor is reported below; a wildly varying number would mean
    # the pairing had gone wrong and the manifest should not be trusted.
    adj = sliced[ADJACENT_TRACK]
    adj_cum = cumulative(adj)
    adj_xy = []
    seps = []
    for p in xy:
        _s, off, q = project_onto(adj, adj_cum, p)
        adj_xy.append(q)
        seps.append(off)
    seps_sorted = sorted(seps)
    print(f"track separation: median {seps_sorted[len(seps)//2]:.2f} m, "
          f"min {min(seps):.2f} m, max {max(seps):.2f} m")

    # Which side is the adjacent track on? +1 = left of travel, -1 = right.
    sides = []
    for i in range(0, n, max(1, n // 40)):
        h = heading_at(drive, drive_cum, i * args.spacing)
        dx = adj_xy[i][0] - xy[i][0]
        dy = adj_xy[i][1] - xy[i][1]
        cross = h[0] * dy - h[1] * dx
        sides.append(1 if cross > 0 else -1)
    left_count = sum(1 for s in sides if s > 0)
    side_of_adjacent = 1 if left_count * 2 >= len(sides) else -1
    print(f"adjacent track is on the "
          f"{'left' if side_of_adjacent > 0 else 'right'} of travel "
          f"({left_count}/{len(sides)} samples)")

    # --- elevation for both tracks ---------------------------------------
    elev = ElevationIndex(os.path.join(RAW, "segments_corridor.geojson"))
    print(f"elevation index: {elev.count} vertices with Z")

    def elevations(points):
        zs = []
        misses = 0
        for (x, y) in points:
            z, _r = elev.at(x, y)
            if z is None:
                zs.append(None)
                misses += 1
            else:
                zs.append(z)
        known = [i for i, z in enumerate(zs) if z is not None]
        if not known:
            return [0.0] * len(points), len(points)
        for i in range(len(zs)):
            if zs[i] is not None:
                continue
            lo = max((k for k in known if k < i), default=None)
            hi = min((k for k in known if k > i), default=None)
            if lo is None:
                zs[i] = zs[hi]
            elif hi is None:
                zs[i] = zs[lo]
            else:
                t = (i - lo) / (hi - lo)
                zs[i] = zs[lo] + (zs[hi] - zs[lo]) * t
        zs = median_filter(zs, 5)
        zs = smooth(zs, max(1, int(400.0 / args.spacing)))
        return zs, misses

    zs_drive, miss_drive = elevations(xy)
    zs_adj, miss_adj = elevations(adj_xy)
    print(f"elevation: {miss_drive} driving-track samples without rail Z, "
          f"{miss_adj} adjacent-track samples")

    # --- gradient and curvature (from the driving track) ------------------
    grade = [0.0] * n
    for i in range(1, n):
        grade[i] = (zs_drive[i] - zs_drive[i - 1]) / args.spacing
    grade = smooth(grade, max(1, int(150.0 / args.spacing)))

    curv = [0.0] * n
    win = max(1, int(20.0 / args.spacing))
    for i in range(n):
        a = max(0, i - win)
        b = min(n - 1, i + win)
        if b - a < 2:
            continue
        h1 = math.atan2(xy[a + 1][1] - xy[a][1], xy[a + 1][0] - xy[a][0])
        h2 = math.atan2(xy[b][1] - xy[b - 1][1], xy[b][0] - xy[b - 1][0])
        dh = (h2 - h1 + math.pi) % (2 * math.pi) - math.pi
        curv[i] = dh / ((b - a) * args.spacing)
    curv = smooth(curv, max(1, int(30.0 / args.spacing)))

    # --- provisional speed profile ---------------------------------------
    vmax = []
    for c in curv:
        r = 1.0 / abs(c) if abs(c) > 1e-9 else 1e9
        v_curve = math.sqrt(LATERAL_ACCEL_LIMIT * r) * 3.6
        vmax.append(max(MIN_LIMIT_KMH, min(LINE_CLASS_MAX_KMH, v_curve)))
    vmax = smooth(vmax, max(1, int(SPEED_SMOOTH_M / args.spacing)))
    # A limit must never rise faster than braking allows; backward pass.
    for i in range(n - 2, -1, -1):
        v_next = vmax[i + 1] / 3.6
        v_allowed = math.sqrt(v_next * v_next + 2 * 0.6 * args.spacing) * 3.6
        vmax[i] = min(vmax[i], v_allowed)

    # --- stations ---------------------------------------------------------
    stations = []
    for fr, nl, _track in STATIONS:
        p = stop_xy(fr)
        s_proj, off, _q = project_onto(drive, drive_cum, p)
        idx = int(round(s_proj / args.spacing))
        idx = max(0, min(n - 1, idx))
        stations.append({
            "name": nl,
            "name_fr": fr,
            "s": round(idx * args.spacing, 2),
            "offset_m": round(off, 1),
            "index": idx,
            "flags": 0,
        })
        print(f"station {nl:<10} s={idx*args.spacing/1000:7.3f} km "
              f"(snapped {off:.1f} m from the GTFS stop point)")

    # --- write ------------------------------------------------------------
    origin = xy[0]
    lat0, lon0 = l72.lambert72_to_wgs84(origin[0], origin[1])
    conv = l72.grid_convergence_deg(lat0, lon0)
    meta = {
        "origin_x": origin[0], "origin_y": origin[1],
        "spacing_m": args.spacing, "grid_convergence_deg": conv,
        "length_m": (n - 1) * args.spacing,
    }
    tracks = [
        {"code": DRIVE_TRACK, "x": [p[0] for p in xy],
         "y": [p[1] for p in xy], "z": zs_drive},
        {"code": ADJACENT_TRACK, "x": [p[0] for p in adj_xy],
         "y": [p[1] for p in adj_xy], "z": zs_adj},
    ]
    shared = {
        "s": [i * args.spacing for i in range(n)],
        "grade": grade, "curv": curv, "vmax": [v / 3.6 for v in vmax],
    }

    os.makedirs(args.out, exist_ok=True)
    track_path = os.path.join(args.out, "track.bin")
    write_track(track_path, tracks, shared, stations, meta)

    manifest = {
        "route_id": "be.kortrijk-deinze",
        "name": "Kortrijk - Harelbeke - Waregem - Deinze",
        "version": "0.2.0-vertical-slice",
        "data_date": "2026-11-29",
        "format_version": FORMAT_VERSION,
        "origin": {"lambert72_x": origin[0], "lambert72_y": origin[1],
                   "wgs84_lat": lat0, "wgs84_lon": lon0},
        "grid_convergence_deg": conv,
        "length_m": meta["length_m"],
        "samples": n,
        "spacing_m": args.spacing,
        "tracks": [
            {"index": 0, "code": DRIVE_TRACK, "role": "driving track"},
            {"index": 1, "code": ADJACENT_TRACK, "role": "adjacent running track",
             "side_of_travel": "left" if side_of_adjacent > 0 else "right",
             "separation_m": {
                 "median": round(seps_sorted[len(seps) // 2], 2),
                 "min": round(min(seps), 2),
                 "max": round(max(seps), 2),
             }},
        ],
        "stations": stations,
        "provenance": {
            "horizontal_alignment": "Infrabel geosporen, CC0, native EPSG:31370; "
                                    "both running tracks (L 75_1, L 75_2)",
            "rail_elevation": "Infrabel track segments (3D), CC0",
            "electrification": "Infrabel lijnsecties, CC0",
            "etcs": "Infrabel geo-etcs, CC0",
            "station_order": "NMBS/SNCB GTFS via iRail: 78 of 95 direct "
                             "Kortrijk-Brussels trips stop at these stations",
            "gradient": "derived: smoothed elevation difference",
            "curvature": "derived: heading change over a 40 m window",
            "speed_profile": "PROVISIONAL, derived from curvature "
                             f"(a_lat={LATERAL_ACCEL_LIMIT} m/s^2, cap "
                             f"{LINE_CLASS_MAX_KMH} km/h). Not official line speed.",
        },
        "files": {"track": "track.bin"},
    }
    with open(os.path.join(args.out, "route.json"), "w", encoding="utf-8") as fh:
        json.dump(manifest, fh, indent=2, ensure_ascii=False)

    print(f"\nwrote {os.path.relpath(track_path, ROOT)} "
          f"({os.path.getsize(track_path)/1024:.0f} KiB)")

    grades = [abs(g) for g in grade]
    print("\n--- profile summary ---")
    print(f"length              : {meta['length_m']/1000:.2f} km")
    print(f"elevation range     : {min(zs_drive):.1f} .. {max(zs_drive):.1f} m")
    print(f"max gradient        : {max(grades)*100:.2f} %")
    print(f"tightest radius     : {1.0/max(abs(c) for c in curv):.0f} m")
    print(f"speed range         : {min(vmax):.0f} .. {max(vmax):.0f} km/h")
    return 0


if __name__ == "__main__":
    sys.exit(main())
