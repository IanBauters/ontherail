# Data acquisition and conversion plan

**Document date:** 2026-11-29
**Scope:** how real Belgian railway data becomes a playable route, what is
verified, what is derived, and what is still missing.

---

## 1. Sources in use

Every download is recorded automatically in `data/meta/sources.json` with URL,
retrieval timestamp, CRS, licence, feature count and SHA-256. Nothing is fetched
by hand into the repository.

| Layer | Dataset | Licence | Native CRS | Used for |
|---|---|---|---|---|
| Main track alignment | `geosporen` (Infrabel) | CC0 1.0 | EPSG:31370 | route geometry |
| All track segments, 3D | `geografische-positie-van-alle-spoorsegmenten` | CC0 1.0 | EPSG:31370 | rail elevation → gradient |
| Line sections | `lijnsecties` | CC0 1.0 | EPSG:31370 | electrification voltage/current, track count |
| ETCS deployment | `geo-etcs` | CC0 1.0 | EPSG:31370 | protection level per line/track |
| Kilometre posts | `relatie-tussen-kilometerpalen-en-lijnen` | CC0 1.0 | EPSG:31370 | chainage validation |
| Platform heights | `perronhoogten-in-stations` | CC0 1.0 | EPSG:31370 | boarding geometry (Phase 3) |
| Timetable | SNCB/NMBS GTFS via iRail | see §6 | WGS84 | services, stops, dwell, calendar |

Infrabel's portal licence page: <https://infrabel.opendatasoft.com/pages/license/>.

### Why Lambert 72 natively

Infrabel states that its data is managed in Lambert 72 (EPSG:31370) with 10 cm
to 1 m accuracy, and that the WGS84 copy on the portal has already been
reprojected, "which causes a small loss of accuracy". So:

* geometry is requested with `&epsg=31370` and used verbatim;
* no Infrabel coordinate is ever round-tripped through WGS84;
* WGS84 is used only where the source demands it (GTFS stop coordinates, OSM,
  weather lookups).

### The datum trap

EPSG:31370 is **BD72**, not "WGS84 projected". A correct WGS84 → Lambert 72
conversion needs the 7-parameter BD72 Helmert shift. Omitting it displaces every
point by ~180 m, which is roughly the spacing between two running tracks — the
error would look like a plausible route that is simply wrong.

`tools/lib/lambert72.py` implements this with no dependencies and is validated
against Infrabel's own dual-CRS export of the same 8,461 vertices:

```
$ python3 tools/verify_datum.py
vertices compared        : 8461
WGS84 -> Lambert72 worst :     1.20 cm
round-trip worst         :   0.0870 cm
grid scale error         : 7.56e-10
RESULT: PASS
```

The grid scale is exactly 1.000000 at both standard parallels (49°50' and
51°10'), which confirms the cone constants independently of the datum test.

---

## 2. Pipeline

```
tools/fetch_infrabel.py     download + provenance
        │
        ├── data/raw/geosporen L75, L50 (Lambert 72)
        ├── data/raw/segments_corridor (3D, Lambert 72)
        ├── data/raw/lijnsecties, geo-etcs, km_palen, perrons
        └── data/raw/nmbs_gtfs.zip
        │
tools/extract_gtfs.py       GTFS -> stops + corridor services
        │
        └── data/processed/services_corridor.json     (95 services)
        │
tools/build_route.py        geometry -> route package
        │
        ├── chain published parts into continuous tracks
        ├── split at station chainage so stations are exact graph nodes
        ├── graph search for the real path between waypoints
        ├── resample at 5 m
        ├── attach rail Z -> gradient
        ├── derive curvature and provisional speed profile
        └── routes/kortrijk-gent-brussels/{track.bin, route.json}
        │
Godot                       TrackData.load_route() -> runtime
```

Everything is idempotent: `fetch_infrabel.py` keeps existing files unless
`--force` is given, so a build always reproduces from the data it was made from.

---

## 3. Geometry conversion details

### 3.1 Chaining

Infrabel publishes each track as 2–5 parts, out of order. `chain_parts()` joins
them on matching endpoints (2 m tolerance). Line 75 track `L 75_2` becomes a
single 41.35 km polyline from 3 parts.

### 3.2 Path resolution

Waypoints are given as GTFS stop names. Each is projected onto a **named track**
(not just "the nearest track"), because at Gent-Sint-Pieters the two running
tracks of line 75 and the terminus of line 50 all lie within 400 m of the
station coordinate. Without that constraint the station resolves to whichever
piece of geometry is marginally closer and the path search bridges a gap that
does not exist.

The track is then **split at the station chainage** so the station is an exact
node rather than being snapped to the nearest chain end — on a 38 km chain that
snap could be kilometres.

### 3.3 Elevation

The segment layer is 3D, but a plain nearest-vertex lookup is not safe: the
corridor layer contains sidings, yard tracks and bridges a few metres away, and
one mismatched vertex produces a spurious 6% gradient. The index therefore takes
the **median** of every vertex within 25 m (widening to 45 m and 80 m only where
the track is isolated), then applies a median filter and a 400 m moving average.

Result on the Kortrijk–Gent section: 0 samples unmatched, maximum gradient
1.08%, elevation 8.3–25.3 m — consistent with the Flemish plain.

### 3.4 Gradient and curvature

* `grade = dz/ds`, smoothed over 150 m. Positive = uphill in the direction of
  travel.
* `curvature = dθ/ds` from heading change over a 40 m window, signed, smoothed
  over 30 m. Tightest radius on the section: 530 m.

Both are **derived**, and `route.json` says so.

### 3.5 Speed profile — the known weak point

Infrabel publishes **no line-speed dataset**. Searches of the catalogue for
speed/limit/`snelheid` return only ETCS and TBL1+ statistics, and ERA's RINF
register (which legally contains line speeds) was not reachable from this
environment.

Phase 1 therefore computes a **provisional** limit:

```
v_curve = sqrt(a_lat * R)      a_lat = 0.65 m/s^2
v       = min(120 km/h, v_curve)
v       = max(40 km/h, v)
then a backward pass at 0.6 m/s^2 so the profile never steps up faster
than a train could brake for it
```

This yields 69–120 km/h on the section, which is the right order for this line
but is **not** the official line speed. It is labelled as provisional in:

* `route.json` → `provenance.speed_profile`
* the HUD's "next restriction" logic (which will inherit real data unchanged)
* `docs/04-assumptions.md`

**Phase 3 must replace it.** The routes to real data, in order of preference:

1. **RINF** (Register of Infrastructure, ERA). Legally mandated to include
   line speed per section. `https://data-interop.era.europa.eu/`.
2. **Infrabel Network Statement** ("Netverklaring"), published annually, which
   contains line characteristics including speed.
3. **Infrabel's own internal "lijnfiches"** via a data request.

---

## 4. Known gaps and how they are handled

| # | Gap | Consequence | Handling |
|---|---|---|---|
| 1 | No line-speed layer | provisional profile | §3.5 |
| 2 | Line 50 geometry ends at Brussels-Nord | cannot resolve Gent→Midi from `geosporen` alone | Phase 1 route ends at Gent-Sint-Pieters. Phase 3 resolves the North–South junction from a finer Infrabel layer or a documented approximation, flagged as such |
| 3 | No signal positions | TBL1+/ETCS impossible yet | Phase 4; needs an Infrabel signalling dataset or a licensed source |
| 4 | No balise positions | as above | Phase 4 |
| 5 | No block section / occupancy data | AI conflict logic has nothing to work with | Phase 5; will derive blocks from signal spacing once signals exist |
| 6 | No platform edge geometry in `geosporen` | platforms are point coordinates only | Phase 3; platform extents from `perronhoogten` + OSM |
| 7 | GTFS has no track paths | services cannot be assigned to tracks automatically | Phase 5; route matching by stop sequence + line identity |
| 8 | GTFS stop names are French-only | UI language | map through a name table; NL/DE/EN localisation in Phase 7 |

Nothing in this table has been papered over with invented data.

---

## 5. Scenery data (Phase 6)

| Source | Licence | Use |
|---|---|---|
| **DHMV II** (Digitaal Hoogtemodel Vlaanderen) 1 m / 25 m DTM | open, Flanders | terrain elevation |
| **EU-DEM** 25 m | Copernicus, open | fallback elevation |
| **OpenStreetMap** | ODbL 1.0 | buildings, roads, water, landuse, vegetation |
| **GRB** (Grootschalig Referentiebestand) | open, Flanders | building footprints, higher precision than OSM |
| **Orthophotos** (WMS, regional) | open | ground texture reference |

**Licensing caution.** OSM is ODbL: derived databases must be shared alike and
attributed. Infrabel is CC0 and imposes nothing. Phase 6 must therefore keep
OSM-derived data separable from CC0 data in the route package, and ship the
required attribution. This is a legal constraint on packaging, not a technical
one, and it is the reason `manifest.json` carries a licence block per asset.

---

## 6. Timetable data

**Source:** `https://gtfs.irail.be/nmbs/gtfs/latest.zip` (SNCB/NMBS GTFS).

Verified contents: 44,897 trips, 639 distinct stop names, 2,823 stop records,
`feed_info` present. GTFS gives scheduled arrival/departure, stop sequence,
dwell, and the operating calendar.

**What GTFS does not give**, and what Phase 5 must add:

* track path (which of the two running tracks, which junctions)
* platform track numbers (the feed's `platform_code` is empty throughout)
* train unit type / formation
* anything about signals or block occupancy

### The corridor service — a correction worth recording

The brief asks for "Kortrijk to Brussels via Gent" as a real service. It is, but
not the service most people would guess:

* **Direct Kortrijk–Brussels IC (train 23xx)** runs via Oudenaarde, Zottegem,
  Denderleeuw — line 89. It does **not** pass through Gent.
* **IC 40x** is the service that runs Kortrijk → Harelbeke → Waregem → Deinze →
  De Pinte → **Gent-Sint-Pieters** → Brussels-Midi/Centraal/Noord → Leuven, and
  on to Liège/Welkenraedt on some diagrams.

95 direct trips match Kortrijk → Gent-Sint-Pieters → Brussels in the current
feed. `data/processed/services_corridor.json` stores them exactly as scheduled,
including a night variant that runs via Lichtervelde and Tielt.

The Phase 1 route therefore models **IC 40x**, and its two stations are the
first two stops of that service.

---

## 7. Weather data (Phase 7)

| Requirement | Plan |
|---|---|
| Location-specific, real | Open-Meteo (no key, hourly, free) as primary; KMI/IRM as the authoritative Belgian source if an API is obtainable |
| Distinguish observed from forecast | request both `current`/`hourly` observations and forecast fields; store the distinction in the cache |
| Hourly, cached, interpolated | cache per (lat, lon, hour) rounded to 0.05°, interpolate along the route |
| Fallback | clear blue sky, no precipitation, no fog, **no adhesion penalty** — per the brief |
| Never required for play | cache-first; offline start uses the last cache or the fallback |

No weather is ever generated randomly.

---

## 8. Provenance and attribution requirements

Every route package must ship, in `route.json` / `manifest.json`:

* source name, dataset id and URL per layer;
* retrieval date;
* original CRS;
* licence and attribution string;
* which fields are derived and by what formula.

The current route package does this. `docs/04-assumptions.md` mirrors it in
prose for the human reader.
