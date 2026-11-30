"""Download and record provenance for the Infrabel open-data layers we use.

Design rules this script enforces
---------------------------------
1. Every download is written with a sidecar record of where it came from, when,
   under which licence, and with which query. Provenance is a project
   requirement, not an afterthought.
2. Geometry is requested in EPSG:31370 (Lambert 72), Infrabel's native CRS,
   because the portal warns that its WGS84 view has already been reprojected
   and has lost accuracy. One WGS84 copy is fetched purely to self-test our own
   projection code.
3. Downloads are idempotent: an existing file is kept unless --force is given,
   so re-running never silently changes the data a build was made from.

Usage
-----
    python3 tools/fetch_infrabel.py            # fetch anything missing
    python3 tools/fetch_infrabel.py --force    # re-fetch everything
    python3 tools/fetch_infrabel.py --list     # show what is configured
"""

from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import json
import os
import ssl
import sys
import time
import urllib.parse
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW = os.path.join(ROOT, "data", "raw")
META = os.path.join(ROOT, "data", "meta")
PORTAL = "https://opendata.infrabel.be/api/explore/v2.1/catalog/datasets"

LICENCE = "CC0 1.0 Universal (Public Domain Dedication)"
LICENCE_URL = "https://infrabel.opendatasoft.com/pages/license/"
ATTRIBUTION = "Source: Infrabel open data (opendata.infrabel.be), CC0 1.0"

# Corridor: Kortrijk -> Gent-Sint-Pieters (L75) -> Brussels (L50).
CORRIDOR_LINES = ["75", "50"]

# Datasets we consume. 'where' is an ODSQL expression.
DATASETS = [
    {
        "name": "l75_test",
        "dataset": "geosporen",
        "where": "linecnum=75",
        "epsg": 31370,
        "why": "Main-track geometry, Line 75 (Kortrijk-Gent), Lambert 72 native.",
    },
    {
        "name": "l75_wgs84",
        "dataset": "geosporen",
        "where": "linecnum=75",
        "epsg": None,
        "why": "Same geometry in WGS84, used only to validate tools/lib/lambert72.py.",
    },
    {
        "name": "l50_test",
        "dataset": "geosporen",
        "where": "linecnum=50",
        "epsg": 31370,
        "why": "Main-track geometry, Line 50 (Gent-Brussels), Lambert 72 native.",
    },
    {
        "name": "segments_corridor",
        "dataset": "geografische-positie-van-alle-spoorsegmenten",
        "where": "in_bbox(geo_point_2d,50.68,3.10,51.12,4.45)",
        "epsg": 31370,
        "why": "All track segments in the corridor, including rail elevation (Z) "
               "used to derive gradients.",
    },
    {
        "name": "etcs",
        "dataset": "geo-etcs",
        "where": None,
        "epsg": 31370,
        "why": "ETCS level deployed per line/track (L1 FS, L1 LS, L2 FS).",
    },
    {
        "name": "lijnsecties",
        "dataset": "lijnsecties",
        "where": None,
        "epsg": 31370,
        "why": "Line sections: electrification voltage/current, track count.",
    },
    {
        "name": "km_palen",
        "dataset": "relatie-tussen-kilometerpalen-en-lijnen",
        "where": None,
        "epsg": 31370,
        "why": "Kilometre posts per track, to validate chainage against official km.",
    },
    {
        "name": "perrons",
        "dataset": "perronhoogten-in-stations",
        "where": None,
        "epsg": 31370,
        "why": "Platform nominal heights per station (boarding geometry).",
    },
]

GTFS_URL = "https://gtfs.irail.be/nmbs/gtfs/latest.zip"
GTFS_WHY = "SNCB/NMBS static timetable (GTFS). Source: iRail / Infrabel GTFS export."


def sha256(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def build_url(ds: dict) -> str:
    q = []
    if ds.get("where"):
        q.append(("where", ds["where"]))
    if ds.get("epsg"):
        q.append(("epsg", str(ds["epsg"])))
    url = f"{PORTAL}/{ds['dataset']}/exports/geojson"
    if q:
        url += "?" + urllib.parse.urlencode(q)
    return url


def ssl_context() -> ssl.SSLContext:
    """Build a verifying TLS context that works without a pip-installed CA bundle.

    The framework Python on macOS ships without root certificates wired into
    urllib. We try certifi first, then the OS trust store, and only then fall
    back to the default context. Certificate verification is never disabled.
    """
    try:
        import certifi  # noqa: PLC0415 - optional dependency

        return ssl.create_default_context(cafile=certifi.where())
    except Exception:  # noqa: BLE001 - optional
        pass
    for bundle in ("/etc/ssl/cert.pem", "/usr/local/etc/openssl/cert.pem"):
        if os.path.exists(bundle):
            return ssl.create_default_context(cafile=bundle)
    return ssl.create_default_context()


SSL_CTX = ssl_context()


def fetch(url: str, dest: str, attempts: int = 3) -> int:
    last = None
    for i in range(attempts):
        try:
            req = urllib.request.Request(
                url, headers={"User-Agent": "belgian-train-sim/0.1 (data build)"}
            )
            with urllib.request.urlopen(req, timeout=180, context=SSL_CTX) as resp:
                data = resp.read()
            with open(dest, "wb") as fh:
                fh.write(data)
            return len(data)
        except Exception as exc:  # noqa: BLE001 - report and retry
            last = exc
            if i < attempts - 1:
                time.sleep(2 * (i + 1))
    raise RuntimeError(f"download failed: {url}\n  {last}")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--list", action="store_true")
    args = ap.parse_args()

    if args.list:
        for ds in DATASETS:
            print(f"{ds['name']:<12} {ds['dataset']:<48} epsg={ds['epsg']}")
        print(f"{'gtfs':<12} SNCB static timetable")
        return 0

    os.makedirs(RAW, exist_ok=True)
    os.makedirs(META, exist_ok=True)

    manifest_path = os.path.join(META, "sources.json")
    manifest = {}
    if os.path.exists(manifest_path):
        with open(manifest_path, encoding="utf-8") as fh:
            manifest = json.load(fh)

    failures = []
    for ds in DATASETS:
        dest = os.path.join(RAW, f"{ds['name']}.geojson")
        if os.path.exists(dest) and not args.force:
            print(f"  keep   {ds['name']}  ({os.path.getsize(dest) / 1e6:.2f} MB)")
            continue
        url = build_url(ds)
        try:
            size = fetch(url, dest)
        except RuntimeError as exc:
            print(f"  FAIL   {ds['name']}: {exc}")
            failures.append(ds["name"])
            continue
        with open(dest, encoding="utf-8") as fh:
            head = json.load(fh)
        n = len(head.get("features", []))
        crs = head.get("crs", {}).get("properties", {}).get("name", "unknown")
        manifest[ds["name"]] = {
            "source": "Infrabel Open Data",
            "portal": "https://opendata.infrabel.be/",
            "dataset_id": ds["dataset"],
            "query_url": url,
            "where": ds["where"],
            "epsg": ds["epsg"],
            "crs_as_delivered": crs,
            "feature_count": n,
            "retrieved_utc": dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds"),
            "bytes": size,
            "sha256": sha256(dest),
            "licence": LICENCE,
            "licence_url": LICENCE_URL,
            "attribution": ATTRIBUTION,
            "purpose": ds["why"],
            "file": os.path.relpath(dest, ROOT),
        }
        print(f"  fetch  {ds['name']:<12} {n:>6} features  {size / 1e6:>6.2f} MB  {crs}")

    gtfs_dest = os.path.join(RAW, "nmbs_gtfs.zip")
    if args.force or not os.path.exists(gtfs_dest):
        try:
            size = fetch(GTFS_URL, gtfs_dest)
            manifest["gtfs"] = {
                "source": "SNCB/NMBS via iRail GTFS export",
                "url": GTFS_URL,
                "retrieved_utc": dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds"),
                "bytes": size,
                "sha256": sha256(gtfs_dest),
                "purpose": GTFS_WHY,
                "file": os.path.relpath(gtfs_dest, ROOT),
                "note": "GTFS gives scheduled passenger times and stop order, not track paths.",
            }
            print(f"  fetch  {'gtfs':<12} {size / 1e6:>6.2f} MB")
        except RuntimeError as exc:
            print(f"  FAIL   gtfs: {exc}")
            failures.append("gtfs")
    else:
        print(f"  keep   gtfs  ({os.path.getsize(gtfs_dest) / 1e6:.2f} MB)")

    with open(manifest_path, "w", encoding="utf-8") as fh:
        json.dump(manifest, fh, indent=2, sort_keys=True)
    print(f"\nprovenance -> {os.path.relpath(manifest_path, ROOT)}")
    if failures:
        print("INCOMPLETE:", ", ".join(failures))
        return 1
    print("OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
