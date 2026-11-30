# Development task breakdown

Phases follow the brief. Each entry states what is done, what the deliverable
is, and what blocks it. Nothing is marked complete unless it was built and
tested.

---

## Phase 1 — Foundation ✅ complete

**Deliverable achieved:** a train driving on real Belgian track geometry, with
working acceleration and braking, a speedometer and speed limit, a driver's
camera, and an Hmmsim-style touch interface.

| Task | State | Notes |
|---|---|---|
| Godot 4 project, Mobile renderer | ✅ | 4.7.2 |
| Project architecture | ✅ | `01-architecture.md` |
| Track coordinate system | ✅ | chainage + sample table |
| Import real Belgian geometry | ✅ | Line 75, Lambert 72 native |
| Train follows the geometry | ✅ | 41.35 km, zero gaps |
| Acceleration and braking | ✅ | derived MS96 model |
| Speedometer and speed limit | ✅ | HUD |
| Driver's camera + 2 exterior | ✅ | instant switch |
| Hmmsim-style touch controls | ✅ | two levers + emergency |
| Android export configured | ⚠️ partial | project settings and export recipe in `07-android.md`; no preset committed (it carries a keystore path) |
| Tested on a Pixel 8a | ❌ **blocked** | no SDK, no JDK, no device |

**Acceptance tests:** 24, all passing (`docs/06-acceptance-tests.md`).

**Carried into later phases:**
- speed profile is provisional (Phase 3)
- no signals or balises (Phase 4)
- Brussels extension not yet resolvable (Phase 3)
- scenery is a placeholder (Phase 6)

---

## Phase 2 — MS96 prototype

| Task | Depends on | Notes |
|---|---|---|
| Blender model: exterior | — | use the monograph drawings; Bo′Bo′+2′2′+2′2′, 79.2 m, 2.86 m wide |
| Blender model: cab interior | exterior | driver's desk, ETCS/TBL1+ screens, AWS-style controls |
| Passenger interior + lighting | exterior | 212 seats, 45 first class |
| Replace placeholder in `train_visual.gd` | models | cameras must not move |
| Door animation + interlock | model | doors open → brake held (already in physics) |
| Wipers, lights, bogie movement | model | |
| Audio: traction, rolling, brake, doors, horn, alerts | — | inverter fundamental scales with speed (config field exists) |
| Traction/braking split into sub-models | — | dynamic brake only >45 km/h and never on 25 kV |
| Load-proportional braking | — | |
| Verify against the 0.60 m/s² published figure on device | physics | already verified headless |

**Deliverable:** a driveable MS96 prototype that looks and sounds like the real
unit.

---

## Phase 3 — Infrastructure

| Task | Depends on | Notes |
|---|---|---|
| **Obtain real line speeds** | — | RINF, Network Statement, or data request. **Highest priority in the project.** |
| Replace the provisional speed profile | line speeds | |
| Resolve Gent → Brussels path | — | line 50 ends at Brussels-Nord; the North–South junction is missing from `geosporen` |
| Signals: positions and aspects | signalling dataset | |
| Balises: positions and telegrams | ETCS dataset | |
| Platforms: extents and stopping marks | `perronhoogten` + OSM | |
| Junctions, points and crossovers | geometry | |
| Block sections | signal spacing | |
| Track continuity validation tool | — | automated, in CI |

**Deliverable:** a geographically accurate, driveable Kortrijk–Brussels route.

---

## Phase 4 — Protection systems

| Task | Depends on | Notes |
|---|---|---|
| `src/protection/tbl1plus/` | balise data | spot system: 2-hex code, 4 s acknowledge, CVR 40 km/h, 20 s lockout |
| `src/protection/etcs/` | balise + RBC data | start with **L1 FS**, then L2 FS (Baseline 3 / SRS 3.4.0) |
| ETCS braking curves | — | Indication, Permitted, Warning, Service, Emergency |
| `Q_NVSBTSMPERM = No` behaviour | curves | stop target → emergency brake |
| DMI | — | standard ETCS layout, labelled as such |
| STM overlay for TBL1+ on ETCS trains | both modules | NID_STM 28 |
| Documented-scenario tests | both modules | from Infrabel specs |

**Deliverable:** a working Belgian protection simulation that is defensible
against the published specifications.

---

## Phase 5 — Timetable and AI

| Task | Depends on | Notes |
|---|---|---|
| Import GTFS into a versioned package | — | already extracted for the corridor |
| Map services to track paths | Phase 3 graph | by stop sequence + line identity |
| Stopping patterns and dwell | GTFS | |
| AI train driver (simplified) | physics + graph | same constraints as the player |
| Occupancy manager | block sections | |
| Conflict manager | occupancy | junction reservations |
| Distant-traffic LOD | occupancy | timetable logic must not degrade |
| Service selection UI | all above | |

**Deliverable:** a scheduled passenger service in a populated railway
environment.

---

## Phase 6 — World and graphics

| Task | Depends on | Notes |
|---|---|---|
| Terrain from DHMV II | — | replaces the flat ribbon |
| Buildings, roads, water, vegetation from OSM/GRB | terrain | ODbL attribution required |
| Station models | Phase 3 platforms | prioritise the two Phase 1 stations, then the corridor |
| Lighting, sky, day/night | — | sun from position + date + time |
| Weather (Open-Meteo), hourly, cached | — | observed vs forecast distinguished |
| Weather fallback | — | clear sky, no penalties |
| Graphics quality tiers | — | Low/Medium/High; simulation identical |
| Performance pass | all | profile on device |

**Deliverable:** a convincing Belgian railway environment.

---

## Phase 7 — Complete route and connectivity

| Task | Notes |
|---|---|
| Complete Kortrijk → Brussels via Gent | needs Phase 3 path resolution |
| Route package format + installer | `manifest.json`, checksum, versioning |
| Safe interrupted-download handling | atomic install, resume |
| Timetable update checks | versioned, compatibility-checked |
| Weather retrieval + cache | |
| Offline gameplay | installed route must never need the network |
| Service selection | |

**Deliverable:** a complete playable passenger service.

---

## Phase 8 — Testing and release

| Task | Notes |
|---|---|
| Test on Pixel 8a | **cannot be done in this environment** |
| Test on newer Pixel devices | |
| Validate railway data | continuity, gradients, station positions |
| Validate physics | against published figures |
| Validate protection systems | against documented scenarios |
| Offline mode | aeroplane mode, cold start |
| Performance profiling | on device, thermal soak |
| Monetisation decision | undecided per the brief |

**Deliverable:** the first public version.

---

## Immediate next steps, in order

1. **Get real line speeds.** Everything the player drives to depends on it, and
   the current profile is provisional.
2. **Build the APK and measure it on a Pixel 8a.** The one acceptance test that
   cannot be run here. Until it is, "runs on Android" is unproven.
3. **Phase 2 model.** The placeholder proves the driving loop; the MS96 makes
   it the product the brief describes.
4. **Phase 3 path resolution to Brussels.** The route is the headline feature.
