# Technical architecture

**Project:** Belgian Train Simulator (Android)
**Status:** Phase 1 complete — playable proof of concept on real Infrabel geometry
**Document date:** 2026-11-29

---

## 1. What this document settles

The brief asked for six things before implementation. This document answers the
architectural one; the others are separate files:

| Deliverable | File |
|---|---|
| Technical architecture document | **this file** |
| Proposed Godot project structure | `02-project-structure.md` |
| Data acquisition and conversion plan | `03-data-plan.md` |
| Verified and unverified technical assumptions | `04-assumptions.md` |
| Development task breakdown | `05-task-breakdown.md` |
| First prototype's acceptance tests | `06-acceptance-tests.md` |

Source research that feeds the train and protection models:

| Research | File |
|---|---|
| MS96 verified technical data | `research/ms96-technical-data.md` |
| TBL1+ and ETCS behaviour | `research/tbl1plus-etcs.md` |

---

## 2. Feasibility findings

These were established by working with the real datasets, not by assumption.
They change what Phase 1 can honestly contain, so they come first.

### 2.1 What is confirmed working

| Requirement | Finding |
|---|---|
| Real Belgian track geometry | **Yes.** Infrabel publishes all track segments in native Lambert 72, CC0, 10 cm–1 m accuracy. 8,461 vertices on Line 75 chain into a single continuous 41.35 km alignment. |
| Rail elevation for gradients | **Yes.** The segment layer is 3D. 92% of vertices carry a real Z; the rest are interpolated. Derived gradients peak at 1.08% on the Kortrijk–Gent section, which is plausible for Flanders. |
| Passenger timetables | **Yes.** SNCB GTFS feed, 44,897 trips, 639 stations. 95 direct services run Kortrijk → Gent-Sint-Pieters → Brussels. |
| ETCS deployment per line | **Yes.** Infrabel `geo-etcs` gives level per line and track: this corridor is L1 FS Kortrijk–Deinze and L2 FS Deinze–Gent. |
| Electrification | **Yes.** `lijnsecties`: 3 kV DC throughout this section. |
| A drivable path on one track | **Yes.** Kortrijk → Gent-Sint-Pieters on track `L 75_2`, zero gaps, 41.35 km. |

### 2.2 What is blocked, and what was done instead

| Gap | Impact | Response |
|---|---|---|
| **No line-speed dataset.** Infrabel publishes no permitted-speed layer. | A simulator needs a speed profile. | Phase 1 derives a *provisional* profile from curvature (`a_lat = 0.65 m/s²`, cap 120 km/h) and labels it as derived in the route manifest and the HUD. Phase 3 replaces it with RINF / Network Statement data. **This is the single largest data gap in the project.** |
| **Line 50 geometry stops at Brussels-North.** Brussels-Midi is a further 3.1 km along the North–South junction, which is not in `geosporen`. | The full Kortrijk–Brussels path cannot be resolved from this dataset alone. | Phase 1 ships Kortrijk → Gent-Sint-Pieters, which is fully verified. Brussels is a Phase 3 path-resolution task, not a Phase 1 one. Cutting the route short is honest; inventing the missing 3 km would not be. |
| **No signals, balises or block data.** | TBL1+ and ETCS cannot be simulated yet. | Phase 4. Track geometry and chainage are already correct, which is the prerequisite. |
| **No published MS96 brake schedule.** | Brake decelerations must be estimated. | Marked `ESTIMATED` in the config with the one real anchor (1.34 m/s² mean from the 2016 Hermalle investigation). Drawing C-6-073M is the document to obtain. |
| **No Android SDK, device or Godot Android export template on this machine.** | An APK cannot be built or profiled here. | Documented in `07-android.md` with the exact steps and the acceptance test that must be run on a Pixel 8a. Everything up to the export is prepared. |

### 2.3 A correction to the brief's premise

The brief says the initial route is "Kortrijk to Brussels via Gent" and asks for
a real SNCB service over it. Both are right, but the service is **not** the
obvious one:

* The direct Kortrijk–Brussels IC (train 23xx) runs via **Oudenaarde, Zottegem
  and Denderleeuw** (line 89), *not* via Gent.
* The service that actually runs Kortrijk → Gent → Brussels is **IC 40x**
  (Kortrijk/Oostende ↔ Brussels ↔ Leuven, continuing to Liège/Welkenraedt),
  stopping Harelbeke, Waregem, Deinze, De Pinte, Gent-Sint-Pieters, then
  Brussels-Midi, Centraal, Noord.

Phase 1 follows IC 40x, which is why the stations on the route are the ones
above. Recorded in `data/processed/services_corridor.json`.

---

## 3. Architecture

### 3.1 Principles

1. **The simulation does not know about rendering.** `TrainPhysics` is a
   `RefCounted` with no scene tree dependency. It runs identically in the game,
   headless in CI, and in a test that steps it at 30, 60 or 120 Hz.
2. **Data is data.** Routes, trains, timetables and protection configurations
   are files with version numbers and provenance, not constants in code.
3. **One number locates a train.** A train's position is its chainage `s` on
   one route path. It cannot drift onto a neighbouring track, because there is
   no neighbouring track in its coordinate system.
4. **Fixed timestep, always.** Rendering may run at any rate; physics advances
   in 1/120 s increments from an accumulator. This is what makes the same train
   behave the same on a Pixel 8a at 60 FPS and a budget phone at 30 FPS.
5. **Every derived value is labelled.** If a number is computed rather than
   sourced, its manifest entry says so. The HUD and the docs never present an
   estimate as a verified figure.

### 3.2 Layers

```
┌──────────────────────────────────────────────────────────────────┐
│ PRESENTATION                                                     │
│   CameraRig · DrivingHud · DriveControls · menus · settings      │
│   Reads simulation state. Never writes physics directly except   │
│   through the control interface (set_power / set_brake /         │
│   set_emergency).                                                │
└───────────────────────────────┬──────────────────────────────────┘
                                │ read state / send commands
┌───────────────────────────────▼──────────────────────────────────┐
│ SIMULATION                                                       │
│   TrainPhysics · TrainConfig · (Phase 2: traction, braking split)│
│   Owns s, v, notches. Pure logic, fixed dt, no nodes.            │
└───────────────────────────────┬──────────────────────────────────┘
                                │ queries (grade, curvature, limit)
┌───────────────────────────────▼──────────────────────────────────┐
│ RAILWAY INFRASTRUCTURE                                           │
│   TrackData (chainage, geometry, gradient, curvature, limits)     │
│   Phase 3: signals, balises, platforms, junctions, block sections │
└───────────────────────────────┬──────────────────────────────────┘
                                │
┌───────────────────────────────▼──────────────────────────────────┐
│ PROTECTION (Phase 4)                                             │
│   TBL1+ and ETCS as separate modules with independent logic.      │
│   Both consume the same infra queries and can command an          │
│   emergency brake, but neither knows about the other.             │
└──────────────────────────────────────────────────────────────────┘

   Cross-cutting, fed by data packages:
   TRAFFIC (Phase 5) · ENVIRONMENT (Phase 6) · DATA/PACKAGING (Phase 7)
```

### 3.3 Why these boundaries

* **Physics above infrastructure, not beside it.** The train asks the route for
  gradient and curvature at its chainage. It does not hold a copy of the track.
  One route object serves the player, every AI train and every test.
* **Protection below presentation.** TBL1+ and ETCS output *commands* (an
  emergency brake, a permitted speed, a warning) that presentation renders.
  This is what keeps difficulty settings from being able to change the rules:
  difficulty tunes tolerances and scoring, and the protection modules never
  read the difficulty value.
* **Presentation last.** Everything on screen is a projection of simulation
  state. A graphics setting can remove a shadow; it cannot change a gradient.

### 3.4 The track coordinate system

This is the most important design decision in the project, so it is spelled out.

**Storage.** A route is one directed path, resampled at a fixed spacing
(5 m for Phase 1), stored as parallel arrays:

| Field | Unit | Source |
|---|---|---|
| `x, y` | Lambert 72 metres | Infrabel geometry, verbatim |
| `z` | metres above sea level | Infrabel 3D segment layer |
| `s` | metres from route origin | derived |
| `grade` | rise/run, signed | derived, smoothed |
| `curvature` | 1/m, signed | derived, 40 m window |
| `vmax` | m/s | **provisional**, derived from curvature |

**Runtime.** `TrackData.position_at(s)` interpolates. `tangent_at(s)` gives
direction. Everything a train or a signal needs is a function of `s`.

**World conversion.** Lambert 72 → Godot world is a translation to the route
origin plus a rotation by the **grid convergence** at that origin, with northing
mapped to −Z (Godot's forward). The rotation is not cosmetic: without it, a
heading read off the Lambert grid is up to 0.4° away from true north, and the
sun position would disagree with the railway's orientation. One constant,
`grid_convergence_deg`, is stored in the route file.

**Why not world-space physics?** Because a 41 km route in float32 accumulates
positional error, and because two tracks 4 m apart are indistinguishable at
that scale. Chainage is exact, cheap, and cannot be ambiguous.

### 3.5 Coordinate and datum handling

This deserves its own section because it is the easiest thing to get wrong and
the hardest to notice.

* **EPSG:31370 is BD72, not "WGS84 projected".** A WGS84 → Lambert 72
  conversion needs a 7-parameter Helmert datum shift. Omitting it puts every
  point **180 m** out — the same order as the distance between two tracks.
* The implementation (`tools/lib/lambert72.py`) is dependency-free and was
  validated against **Infrabel's own dual-CRS exports** of the same 8,461
  vertices:

  ```
  WGS84 -> Lambert72 worst : 1.20 cm
  round-trip worst         : 0.09 cm
  grid scale error         : 7.6e-10   (exactly 1.000000 at both standard parallels)
  ```

  `python3 tools/verify_datum.py` re-runs this.

* Infrabel coordinates are used in **Lambert 72 natively** and never round-tripped
  through WGS84, per Infrabel's own warning that their WGS84 view has lost
  accuracy in conversion.

### 3.6 Determinism

`main.gd` accumulates frame time and calls `physics.step(SIM_DT, track)` in
fixed 1/120 s increments, with a cap of 600 steps per frame so a long stall
cannot spiral. The integrator is semi-implicit Euler.

The acceptance test `_test_framerate_independence` steps the same train at
1/120, 1/60 and 1/30 s and asserts the resulting speeds agree within 1%. This is
the test that protects the "60 FPS target, 30 FPS fallback" requirement from
silently changing the driving model.

### 3.7 Rendering and the Mobile renderer

* Renderer: **Mobile**, per the brief. Compatibility remains a documented
  fallback for older hardware; nothing in the simulation depends on either.
* Static geometry (ballast, rails) is split into **750 m chunks** so the
  renderer can cull what is behind the train.
* Sleepers exist only within **±400 m** of the train and are rebuilt every
  120 m. A 41 km route would otherwise need ~65,000 sleepers resident; this
  keeps it at ~1,270.
* No custom shaders, no screen-space effects, no SSR, no SSAO. Shadows use
  2 splits at 320 m. This is a deliberate budget for a phone GPU.
* `Materials` is a single cached factory, so a quality tier change is one edit.

#### Lighting model

One directional sun, one neutral colour ambient, no sky-sourced ambient, and
**linear tonemapping at exposure 1.0**.

Those choices are coupled, and getting one wrong is what made the first renders
look wrong rather than merely flat:

* **Ambient from the sky** pushes a blue cast onto everything; on a green field
  it reads as mint. The ambient is therefore a neutral grey, which is what
  bounce light outdoors actually is.
* **Filmic tonemapping compresses midtones hard.** At exposure 1.25 a sunlit
  RAL 7035 panel (`#C5C8C9`) clipped to pure white with no shading detail, and
  the only way to stop it was to drop the sun until the fields went nearly
  black. The scene has one sun and a narrow dynamic range, so it needs none of
  the highlight roll-off filmic exists for. Linear means an authored sRGB colour
  and a lit surface land where arithmetic says they should, which is what makes
  the palette in `materials.gd` predictable.
* **Specular is disabled** on ballast, sleepers, ground, distant ground, foliage
  and all body paint. The Compatibility renderer's specular lobe is broad, and
  at a glancing angle it covered whole panels: a `#2E3134` bogie rendered pure
  white and the light-grey body read as white rather than light grey. Roughness
  1.0 alone was not enough. This is the first thing to re-check on the Mobile
  renderer, which responds differently — see `07-android.md`.

Colours in `materials.gd` are authored as sRGB and converted through
`Materials.srgb()`, because `albedo_color` is linear and assigning sRGB numbers
to it makes everything roughly twice as bright as intended.

The cab is the one enclosed volume, so it gets its own shadowless omni fill on
`LAYER_CAB` — the sun and sky reach none of it otherwise. It is sited at eye
height rather than under the ceiling: the cab is only 3.4 m deep, so a lamp near
any one surface lights that surface and leaves the opposite one dark.

---

## 4. How the systems will grow

Phase 1 deliberately implements the seams, not the subsystems:

| Seam | Phase 1 state | Grows into |
|---|---|---|
| `TrackData` | geometry, gradient, curvature, limits, stations | + signals, balises, platforms, junctions, blocks |
| `TrainPhysics` | longitudinal force balance | + traction/braking sub-models, adhesion, per-axle wheelslip |
| `TrainConfig` | JSON with confidence labels | unchanged; more fields |
| `CameraRig` | 3 views, instant switch | unchanged |
| `DrivingHud` | speed, limit, next restriction, station, gradient | + ETCS DMI, TBL1+ icons, timetable |
| Protection | absent | `src/protection/tbl1plus/`, `src/protection/etcs/` |
| Traffic | absent | timetable → path assignment → AI trains → occupancy |

The MS96 visual is a proportions-and-livery placeholder built from verified
dimensions. Its cab eye position, car length and coupler offset are already
correct, so the Phase 2 model drops in without moving cameras or stopping marks.

---

## 5. Risks and mitigations

| Risk | Severity | Mitigation |
|---|---|---|
| Provisional speed profile diverges from reality | **High** — it is what the player drives to | Labelled everywhere; Phase 3 replaces it; the data plan lists RINF and the Network Statement as the route to real data |
| No signals/balises means no protection systems yet | High for the product, not for Phase 1 | Phase 4; geometry prerequisite already met |
| Brake figures are estimates | Medium | Single real anchor documented; config field to swap in real data |
| Phone thermal throttling | Medium | Mobile renderer, chunked geometry, windowed sleepers; profile on device (not possible here) |
| Android export not validated on hardware | Medium | Exact steps and acceptance test in `07-android.md`; cannot be closed without a device |
| Licensing of derived scenery | Medium | Infrabel is CC0; OSM is ODbL and needs attribution + share-alike care. See data plan §6 |
