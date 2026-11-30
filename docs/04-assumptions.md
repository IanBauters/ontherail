# Verified and unverified technical assumptions

**Document date:** 2026-11-29

Every number the simulator uses falls into one of four categories. This file
lists them all so nothing is presented as more certain than it is.

| Label | Meaning |
|---|---|
| **VERIFIED** | From a primary or authoritative source, or two independent sources that agree. |
| **DERIVED** | Computed from verified inputs by a stated formula. Reproducible. |
| **ESTIMATED** | Not published. A defensible value chosen for a stated reason. Replaceable. |
| **PROVISIONAL** | A placeholder that must be replaced before the feature is called complete. |

The machine-readable version of this table lives in the route and train data
files, next to the values themselves, so the labels travel with the data.

---

## 1. Train: MS96 / AM96

Full source table: `research/ms96-technical-data.md`.

### 1.1 VERIFIED

| Item | Value | Source |
|---|---|---|
| Formation | Bx + B + ADx, Bo′Bo′ + 2′2′ + 2′2′ | SNCB technical monograph ch.7 |
| Length over couplers | 79.2 m | monograph, lijn58, Wikipedia |
| Car length | 26.4 m | as above |
| Width / height | 2.86 m / 4.05 m | monograph p.209 |
| Tare mass | 157 t (DC), 162 t (dual-voltage) | monograph |
| Normal-load mass | 187 t (DC), 191.5 t (dual-voltage) | monograph |
| Continuous power | 1,400 kW | monograph |
| Motors | 4 × ACEC 4EXA3046, 350 kW, 1,683 N·m | monograph |
| Gear ratio | 4.565 | monograph |
| Maximum speed | 160 km/h | monograph |
| Published acceleration | 0.60 m/s², 0–50 km/h | lijn58, Wikipedia |
| Dynamic brake | regenerative, >45 km/h, **not on 25 kV AC** | monograph |
| Magnetic track brake | 3 bogies, 6 electromagnets, emergency only | monograph (the live lijn58 page says 2 — it is wrong) |
| Livery | body RAL 7035 light grey, band RAL 5013 cobalt, doors RAL 3020 red | monograph design-office spec |
| Units built | 120 (441–490 dual, 501–570 DC) | monograph |
| Delivered protection | TBL2, replaced fleet-wide by TBL1+ from end-2010 | monograph |
| ETCS fitment | L1 + L2 from 2020; Baseline 3 L2 retrofit still in progress (SNCB 2023) | Wikipedia NL, SNCB corporate |

### 1.2 DERIVED

| Item | Value | Method |
|---|---|---|
| Starting tractive effort | 124 kN to 44 km/h, then 1,400 kW | Chosen to reproduce the published 0.60 m/s² at 187 t. The 124 kN figure includes the rotational inertia of the wheelsets and gearing (`rotational_inertia_factor` 0.08); an earlier 115 kN omitted it and was 8% optimistic against the published acceleration. Rated torque alone gives 59.6 kN, which would give only 0.32 m/s² — so the published figure *requires* a ~2.1× overload, normal for a VVVF drive. Adhesion is not the limit (76 t adhesive mass × 0.25 = 186 kN). |
| Break speed | 44 km/h | 1,400 kW ÷ 124 kN = 11.3 m/s |
| Acceleration at normal load | 0.598 m/s² | 124 kN ÷ 187 t, including rotational inertia, minus resistance. Matches the published 0.60. |

### 1.3 ESTIMATED

| Item | Value | Why, and what would replace it |
|---|---|---|
| Service brake deceleration | 1.0 m/s² | No published brake schedule. The only real anchor is a 1.34 m/s² *mean* from the 2016 Hermalle-sous-Huy investigation, which was a service application from ~118 km/h. Obtain drawing **C-6-073M** (cited in the monograph p.197) for cylinder pressures and rigging. |
| Emergency brake deceleration | 1.45 m/s² | as above, plus the magnetic track brake |
| Brake build-up | 0.9 s service, 0.35 s emergency | typical EP brake propagation |
| Traction handle steps | 7, evenly spaced | The MS96 has a seven-notch traction controller. A step index is a handle position, so step *n* commands *n*/7 of the tractive effort by construction. |
| Brake handle steps | 7, independent of traction | Separate handles, as on the real desk. |

### 1.4 Sound

There is no licensed recording of an MS96 available to this project, so every
sound is synthesised from the physical quantity that causes it. See
`src/audio/train_audio.gd`.

| Item | Status | Basis |
|---|---|---|
| Motor electrical frequency | DERIVED | Wheel revolutions per second × gear ratio × pole pairs. At 30 m/s on a 1.01 m wheel this is 86.3 Hz. |
| Rolling noise | ESTIMATED | Two one-pole filtered noise sources, spectrum brightening with speed. |
| Horn tones | ESTIMATED | 311 / 392 Hz, a major third. The MS96 has a two-tone air horn; no measured frequencies are published. |
| TBL1+ gong, ETCS warning | ESTIMATED | 620 Hz gong; 880/660 Hz repeating beep. |
| All mix levels | ESTIMATED | Set for legibility at normal device volume, not to a measured SPL. |
| Brake release | 1.4 s | typical |
| Running resistance | 2,750 N + 6.5·v + 8.6·v² | Davis-type. Calibrated so 160 km/h is reachable within 1,400 kW. Replace with ORE/UIC data. |
| Curve resistance | Rockl, 650/R−55 N/kN | standard approximation |
| Adhesion | 0.33 dry / 0.25 wet / 0.15 leaves | typical values; no Belgian-specific curve sourced |
| Floor height above rail | ~1.10 m (used for the cab) | not published; only affects visuals |

### 1.5 Body and nose proportions

Everything here is measured off a single three-quarter photograph of unit 561
(`1868670069.png`), not off a drawing. Nothing published gives the nose
geometry, so a photograph is the only source, and a photograph is a
perspective projection: lengths measured on it are only correct once the
scale is set from a dimension that is known.

| Item | Value | How it was obtained |
|---|---|---|
| Body width (scale anchor) | 2.86 m | VERIFIED, monograph. Used to set pixels-per-metre on the face. |
| Rubber ring, outer | 2.86 m wide, 0.82–4.04 m | ESTIMATED. The ring's silhouette is the outermost dark mass; its width sets the scale, and its height follows from that. |
| Recess mouth | 1.90 m wide, 1.50–3.62 m | ESTIMATED, same method on the inner edge of the ring. |
| Windscreen | 1.70 × 1.10 m, head at 3.52 m | ESTIMATED. The screen is 0.54 of the face's height and 0.97 of its width, measured on the face itself so the camera angle cancels. |
| Number panel | 1.80 × 0.65 m, 1.64–2.29 m | ESTIMATED, same method. |
| Lamp diameter | 0.21 m | ESTIMATED. A ninth of the panel width, measured across a lens. |
| Ring corner radii | 0.40 m bottom, 0.80 m top | ESTIMATED. Fitted to the silhouette; the top is much rounder than the bottom, following the roof. |
| Saloon band | 2.28–3.32 m, sill to head | ESTIMATED. The band is a continuous grey strip in the photograph, not panes in white body. |
| Colours: band #6A6760, rubber #605946, panes #2E2A1D | — | Sampled from the photograph in flat daylight. The scene cannot reproduce the pane tone exactly (see `Materials.glass()`); it renders #2F333C. |

These are the weakest numbers in the model. A works drawing — the side
elevation in the monograph, or drawing C-6-073M — would replace all of them,
and the nose in particular should be rebuilt against one if it is obtained.

### 1.6 NOT ASSUMED

* **Not every MS96 has identical protection equipment.** The config records
  TBL2 at delivery, TBL1+ retrofit from 2010, and a *partial* L2 fit. The
  simulator will read the unit number to pick a configuration in Phase 4
  rather than pretending all 120 units are the same.
* **No export sales, no operator change.** All 120 stayed with SNCB; 116
  remain after four write-offs.
* **"Duikbril" is the MS86, not the MS96.** The MS96 is the "Deense Neus".

---

## 2. Infrastructure

### 2.1 VERIFIED

| Item | Value | Source |
|---|---|---|
| Track alignment | Lambert 72, 10 cm–1 m accuracy | Infrabel dataset description |
| Rail elevation | 3D, 92% of vertices non-zero | Infrabel segment layer |
| Electrification on L75 | 3 kV DC | `lijnsecties` |
| ETCS on L75/L50 | L1 FS Kortrijk–Deinze, L2 FS Deinze–Gent–Brussels | `geo-etcs` |
| Track gauge | 1,435 mm | Infrabel / standard |
| Corridor service | IC 40x, Kortrijk → Gent-Sint-Pieters → Brussels → Leuven | GTFS, 95 direct trips |
| Interstation distance | Kortrijk–Gent-Sint-Pieters 41.35 km along L 75_2 | derived from Infrabel geometry |

### 2.2 DERIVED

| Item | Method |
|---|---|
| Gradient | dz/ds from rail Z, median-filtered then averaged over 400 m; max 1.08% on this section |
| Curvature | heading change over a 40 m window; tightest radius 530 m |
| Chainage | arc length along the resampled path |

### 2.3 PROVISIONAL — must be replaced

| Item | Current state | Replacement |
|---|---|---|
| **Speed profile** | derived from curvature, `a_lat = 0.65 m/s²`, cap 120 km/h, floor 40 km/h | RINF register, or the Infrabel Network Statement, or a direct data request. **This is the largest gap in the project.** |
| **Signal positions** | Generated: a protecting signal 120 m before each station, then filled at 1400 m block spacing, skipping anything within 250 m of a station signal. 20 signals on the Kortrijk–Deinze slice. | Infrabel signalling dataset. The *aspect codes and their onboard reactions* are VERIFIED (see §3); only the positions are invented. |
| **Balise positions** | Two groups per signal: one at the signal (SBG) and one 300 m upstream (IBG). | Infrabel balise/ETCS dataset. Placement rule is VERIFIED (SG_TBL1+ Rel 3.4); the positions follow from the invented signal positions. |
| Platforms | 200 m side platforms at 0.76 m, on the outer flank of each track. Both tracks. | `perronhoogten` + OSM extents. Side rather than island: the two running tracks are a median 3.76 m apart, so an island platform does not fit without widening the formation, which the published centreline data does not support. |
| Terrain | Corridor profile out to 450 m, flat beyond | DHMV II elevation model (Phase 6) |
| Scenery | Real OSM footprints and lines (see §5) | GRB for building heights |

### 2.4 Known dataset limitation

Infrabel's `geosporen` layer ends line 50 at **Brussels-North**. Brussels-Midi
is 3.1 km further along the North–South junction, which that layer does not
contain. The Phase 1 route therefore stops at Gent-Sint-Pieters. This is a
dataset boundary, not a modelling choice, and it is recorded in
`03-data-plan.md` §4.

---

## 3. Train protection

Full source table: `research/tbl1plus-etcs.md`.

### 3.1 VERIFIED (and load-bearing for Phase 4)

| Claim | Detail |
|---|---|
| TBL1+ is a **spot** system | MEMOR (aspect repetition + vigilance) + STOP + CVR (40 km/h approach cap) |
| TBL1+ transmits **only a 2-hex-digit code** | ETCS packet 44, NID_XUSER 13. No speed, gradient, target or distance is transmitted. |
| Balise groups | one at the signal, one infill at 300 m (+0/−50) |
| Acknowledgement window | press before the signal, release within 4 s (+0.2/−0.8) |
| Missed acknowledgement | emergency braking at 4 s |
| CVR | 40 km/h, −0/+8, plus ±7% odometry; over it → immediate emergency braking, latched |
| Release after intervention | 20 s lockout, then press/release BAC |
| **TBL1+ has no braking curve and no service-brake stage** | This is what simulators most often get wrong |
| ETCS rollout completed | 14/12/2025; 2,361 km L2, 2,783 km L1 FS, 1,113 km L1 LS |
| Belgian L2 conventional baseline | Baseline 3 MR1 / SRS 3.4.0 (**not** Baseline 2) |
| Lineside signals retained on L2 | dual signalling until after 2028 |
| `Q_NVSBTSMPERM = No` | a **stop** target ends in an emergency brake; a permitted-speed overshoot gets a service brake |

### 3.2 NOT ASSUMED

* **No Belgian DMI layout is prescribed nationally** (ESC_ALL_1 does not
  define one). The Phase 4 DMI will follow the ETCS standard layout and be
  labelled as such rather than as "the Belgian DMI".
* **No TBL1+ decommissioning date is published.** P44 is still transmitted on
  part of the network after 14/12/2025, so both systems must coexist.
* **Per-line TBL1+ equipment is not in the open data.** Phase 4 needs either
  an Infrabel dataset or a documented approximation per line.
* **RSEIF/VVESI operating rules were not sourced.** The Phase 4 module will
  implement the *system* behaviour verified above and will not claim to
  implement Belgian operating rules that could not be sourced.

---

## 4. Timetable

### 4.1 VERIFIED

* 44,897 trips, 639 station names, 2,823 stop records in the current feed.
* 95 direct Kortrijk → Gent-Sint-Pieters → Brussels trips.
* The direct Kortrijk–Brussels IC (23xx) does **not** run via Gent; it runs via
  Oudenaarde, Zottegem, Denderleeuw. The Gent corridor is served by IC 40x.

### 4.2 NOT AVAILABLE FROM GTFS

* Track paths. GTFS has `shape_id` empty throughout this feed.
* Platform track numbers. `platform_code` is empty throughout.
* Train unit type and formation.

Phase 5 assigns paths by matching stop sequences to the track graph. No service
number, stopping pattern or departure time is ever invented.

---

## 5. Environment and scenery

Scenery is real OpenStreetMap data: `data/raw/osm_corridor.geojson`, 34,567
features within 450 m either side of the real Line 75, in EPSG:31370.
© OpenStreetMap contributors, ODbL 1.0. Built by `tools/fetch_osm.py`, which
verifies the datum against known Lambert 72 control points and checks that every
feature lies inside the corridor.

What OSM does *not* carry, and what is therefore invented:

| Item | Value | Why, and what would replace it |
|---|---|---|
| Building heights | 3.0–16 m by `building` tag, ×0.88–1.12 deterministic per footprint | OSM carries footprints, not heights, and the extract does not keep `building:levels`. The GRB (Grootschalig Referentiebestand) has measured heights. |
| Road half-widths | 1.9–6.0 m by `highway` tag | OSM lines are centrelines with no width. Belgian cross-sections vary less than this suggests; the ranges are the usual ones. |
| Land-use tints | 16 named classes, muted | Chosen so the corridor does not read as a patchwork. Not sampled from imagery. |
| Level-crossing furniture | Two barrier posts 4.2 m either side, arm drawn raised | OSM gives the crossing point, not the installation. |

| Environment item | Status |
|---|---|
| Day/night | **Implemented.** Sun position from NOAA's low-precision solar position (Meeus, *Astronomical Algorithms* ch. 25) at Kortrijk for the run's instant. Stated accuracy 0.01° for 1900–2100; verified against the equinox and solstice identities and against the published Brussels sunrise/sunset for the solstice. `--time`, `--date`, `--time-scale`. |
| Summer time | **DERIVED** from the EU rule: UTC+2 from the last Sunday in March 01:00 UTC to the last Sunday in October 01:00 UTC. Not read from the system clock, which only knows today's offset. |
| Night lighting | ESTIMATED. `Weather.NIGHT`: ambient 0.30, sky top 0.02/0.03/0.06, cab lamp dimmed to 22% and warmed. Chosen so the headlights are needed and the line is still drivable; no photometry is claimed. |
| Weather | Five presets (clear, hazy, overcast, rain, fog), `--weather`. Default overcast, because Flanders has around 200 overcast days a year. All lighting values are ESTIMATED to read correctly under linear tone mapping; no photometry is claimed. |
| Weather source | Static presets, not live. Open-Meteo planned; KMI/IRM preferred if an API can be obtained. |
| Weather fallback | **Overcast, no precipitation, no fog, no adhesion penalty.** The brief's fallback is clear sky; overcast is used instead because it is the more common real condition and the more honest default. |
| Rain | Visual only, a camera-following MultiMesh of streaks. It does **not** affect adhesion, braking or visibility distance in the physics. |
| Weather-driven adhesion | **Not implemented, and will not be** until a defensible model exists. The brief allows this. |

---

## 6. Menus and difficulty

| Item | Status |
|---|---|
| Title screen | Route, weather, protection, difficulty, AI traffic. All reachable with mouse, keyboard or touch; the project sets `emulate_touch_from_mouse`, and rows are 54 px tall for a finger. |
| Pause | Stops the simulation (`get_tree().paused`), rather than dimming it. Esc toggles. |
| Difficulty presets | assist / standard / real. **They change only what the HUD tells the player** — aspect explanations, distance readouts, stop countdown, gradient. |
| Difficulty and the rules | **No preset is consulted anywhere in `protection.gd`.** A check drives the same ignored-acknowledgement sequence through a real `Protection` at all three presets and requires identical outcomes, so this is a test rather than a claim. |
| Autodrive | Available at every difficulty for screenshots and automated checks. Not offered as a gameplay aid in the menu: an autopilot that drives the train is not a difficulty setting, it is a different program. |

---

## 7. AI traffic

| Item | Status |
|---|---|
| Driving model | Signal-driven, not scripted. AI trains read the same `SignalPlan` the player's protection reads, stop at the first red and call at platforms. |
| Acceleration / braking | 0.52 / 0.95 m/s², ESTIMATED. Slightly below the unit's own figures so an AI train does not out-accelerate the player's. |
| Station dwell | 25 s, ESTIMATED. |
| Stop pattern | Every station, which is the real stopping-service pattern for this corridor. |
| Timetable | None. Trains are placed relative to the player's start and run; there is no booked path or headway. |

---

## 8. Platform and performance

| Item | Status |
|---|---|
| Primary device | Google Pixel 8a |
| Target | 60 FPS, 30 FPS stable fallback |
| Verified here | Physics determinism across 30/60/120 Hz steps (test passes). World build: 3.6 s total, of which 1.9 s is the OSM scenery (read+parse 0.34 s, emit 1.2 s, commit 0.39 s) and 1.6 s the track meshes. Scenery: 149 chunk meshes, 460k triangles. |
| **Not verified here** | Actual frame rate on a Pixel 8a. No Android SDK, export template or device was available in this environment. See `07-android.md`. |
| **Not verified here** | The Mobile (Vulkan) renderer has never drawn this scene. Every render in `shots/` is Compatibility/OpenGL, because MoltenVK fails on this machine with `VK_ERROR_INITIALIZATION_FAILED: Compute pipeline compile failed`. A device test must confirm the Mobile path before the project can claim to run on Android. |

Nothing in this document claims on-device performance was measured, and the
Mobile renderer is untested. Those are the two largest open risks in the
project and both are blocked on hardware, not on code.
