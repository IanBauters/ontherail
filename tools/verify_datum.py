"""Verify the Lambert 72 + BD72 datum implementation against Infrabel control points.

Infrabel serves the *same* Line 75 track vertices twice: once as WGS84
latitude/longitude and once as native Lambert 72. Those 8461 vertex pairs are a
dense control set covering the whole Kortrijk-Gent corridor, so they test both
halves of the conversion at once:

  * the LCC projection (via the round-trip and scale checks), and
  * the BD72 <-> WGS84 Helmert shift (via the WGS84 -> Lambert 72 residual).

If the datum shift were omitted, this test fails with a ~180 m error, which is
the single most common way a Belgian GIS conversion goes wrong.

Run:  python3 tools/verify_datum.py
"""

from __future__ import annotations

import json
import math
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "lib"))
import lambert72 as l72  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def load(name):
    with open(os.path.join(ROOT, "data", "raw", name), encoding="utf-8") as fh:
        return json.load(fh)


def group(doc):
    out = {}
    for ft in doc["features"]:
        key = (ft["properties"]["trackcode"], len(ft["geometry"]["coordinates"]))
        out.setdefault(key, []).append(ft["geometry"]["coordinates"])
    return out


def check_projection_scale() -> float:
    """Grid scale must be 1.000000 at both standard parallels."""
    worst = 0.0
    for lat0 in (49.83333333333334, 51.16666666666667):
        lon0 = 4.367486666666666
        x1, y1 = l72.bd72_to_lambert72(lat0, lon0)
        x2, y2 = l72.bd72_to_lambert72(lat0, lon0 + 0.01)
        # Meridian arc length on Hayford over 0.01 deg of longitude at lat0.
        e2 = l72.E2
        nn = l72.A / math.sqrt(1 - e2 * math.sin(math.radians(lat0)) ** 2)
        geo = nn * math.cos(math.radians(lat0)) * math.radians(0.01)
        grid = math.hypot(x2 - x1, y2 - y1)
        worst = max(worst, abs(grid / geo - 1.0))
    return worst


def main() -> int:
    wgs = group(load("l75_wgs84.geojson"))
    lam = group(load("l75_test.geojson"))
    shared = sorted(set(wgs) & set(lam))
    if not shared:
        print("FAIL: no paired features; run tools/fetch_infrabel.py first")
        return 1

    worst = 0.0
    checked = 0
    for key in shared:
        for cw, cl in zip(wgs[key], lam[key]):
            for (lon, lat, *_), (ex, ey, *_) in zip(cw, cl):
                px, py = l72.wgs84_to_lambert72(lat, lon)
                worst = max(worst, math.hypot(px - ex, py - ey))
                checked += 1

    rt = 0.0
    for key in shared:
        for cl in lam[key]:
            for ex, ey, *_ in cl[:5]:
                lat, lon = l72.lambert72_to_wgs84(ex, ey)
                bx, by = l72.wgs84_to_lambert72(lat, lon)
                rt = max(rt, math.hypot(bx - ex, by - ey))

    scale_err = check_projection_scale()

    print(f"vertices compared        : {checked}")
    print(f"WGS84 -> Lambert72 worst : {worst * 100:8.2f} cm")
    print(f"round-trip worst         : {rt * 100:8.4f} cm")
    print(f"grid scale error         : {scale_err:.2e}")

    ok = worst < 0.10 and rt < 0.01 and scale_err < 1e-6
    print("RESULT:", "PASS" if ok else "FAIL")
    if not ok:
        print("  hint: a ~180 m error means the BD72 datum shift is missing")
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
