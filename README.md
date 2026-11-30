# Belgian Train Simulator

A realistic Belgian passenger train driving simulator for Android, built in
Godot 4. Drive an SNCB/NMBS MS96 ("Deense Neus") over real Infrabel track
geometry from Kortrijk to Gent-Sint-Pieters, with Hmmsim-style touch controls.

![Driver's cab](docs/img/cab.png)

**Status: Phase 1 complete on desktop. Android build untested — see
[Known gaps](#known-gaps).**

---

## What works today

- **41.35 km of real track** — Line 75, running track `L 75_2`, extracted from
  Infrabel open data (CC0) in its native EPSG:31370 Lambert 72 and shifted to
  game space by a Helmert transformation verified to **1.2 cm** against 8,461
  Infrabel control vertices.
- **MS96 traction and braking** — 115 kN constant tractive effort to 44 km/h,
  then 1400 kW constant power. Reproduces the published 0.60 m/s² initial
  acceleration, 0–50 km/h in 23.5 s.
- **Fixed 120 Hz physics** — the simulation steps on a fixed timestep and is
  identical at 30, 60 and 120 FPS (agreement to 0.01 %).
- **Three cameras** — real 3D driver's cab, front exterior, rear exterior.
  Switching never interrupts the simulation.
- **Touch controls** — ten-notch power and brake levers with the emergency
  brake always reachable, plus a speedometer, current limit and next station.
- **24 headless acceptance tests**, all passing.

![Front exterior](docs/img/exterior-front.png)

## Running it

Godot 4.7.2 is vendored at `tools/bin/Godot.app`.

```bash
# Play
./tools/bin/Godot.app/Contents/MacOS/Godot --path .

# Run the acceptance tests (no GPU, no window, no network)
./tools/bin/Godot.app/Contents/MacOS/Godot --headless --path . -- --selftest

# Take a screenshot
./tools/bin/Godot.app/Contents/MacOS/Godot --path . \
  --rendering-driver opengl3 --rendering-method gl_compatibility \
  -- --screenshot=$PWD/shot.png --frames=45 --view=front --start-km=2 --autodrive
```

On this machine, screenshots need `--rendering-driver opengl3
--rendering-method gl_compatibility`: MoltenVK fails with
`VK_ERROR_INITIALIZATION_FAILED`. The Mobile (Vulkan) renderer is the actual
target and has never rendered this scene — see `docs/07-android.md`.

### Useful flags

| Flag | Effect |
|---|---|
| `--start-km=N` | start at a chainage |
| `--view=cab\|front\|rear` | start in a given camera |
| `--route=<dir>` | load a different route package |
| `--autodrive` | apply power automatically, for screenshots |
| `--weather=clear\|hazy\|overcast\|rain\|fog` | lighting preset (default overcast) |
| `--time=HH:MM` / `--date=YYYY-MM-DD` | the instant the run is set to; the sun is computed from it |
| `--time-scale=N` | simulated seconds per real second, so a run can watch the light change |
| `--difficulty=assist\|standard\|real` | what the HUD tells you. Never changes a TBL1+/ETCS rule |
| `--protection=tbl1+\|etcs` | which train protection is fitted |
| `--no-traffic` | run the line empty |
| `--autostart` | skip the title screen |
| `--menu-shot` / `--pause-shot` | capture the title or pause screen |
| `--solo=Ground` | show only one permanent-way mesh |
| `--solo=train` | hide the permanent way, keep the train |
| `--solo=aabb` | print each mesh's bounding box |
| `--solo=paint` | paint the permanent way unshaded magenta, culling off |
| `--probe-ray=x,y` | name the mesh under a screen pixel (see below) |
| `--probe` / `--probe-track` / `--probe-colour` | world, track and pixel diagnostics |

`--solo` is kept in the build on purpose. "Which mesh am I actually looking
at" is the question that cost the most time on this scene, and a one-flag
answer is worth twenty lines.

`--probe-ray` answers the same question for a single pixel, by walking the
camera ray against every mesh and printing what it hits, nearest first:

```bash
./tools/bin/Godot.app/Contents/MacOS/Godot --path . \
  --rendering-driver opengl3 --rendering-method gl_compatibility \
  -- --probe-ray=450,560 --view=cab --start-km=2
```

It respects the active camera's cull mask, so it names what is *rendered* at
that pixel rather than what happens to be geometrically in front. That is how
the black band across the bottom of the cab view was identified as a
windscreen sill sitting in front of the desk, rather than guessed at.

## Rebuilding the route

The processed route is committed; regenerating it needs the raw Infrabel
exports.

```bash
python3 tools/fetch_infrabel.py     # writes data/raw/ + data/meta/sources.json
python3 tools/verify_datum.py       # datum check: expect PASS, worst ~1.2 cm
python3 tools/extract_gtfs.py       # corridor services -> data/processed/
python3 tools/build_route.py        # -> routes/kortrijk-gent-brussels/
```

Requires Python 3 with no third-party packages — the Lambert 72 projection and
the BD72→WGS84 shift are implemented in `tools/lib/lambert72.py` rather than
pulled from `pyproj`, so the transform is auditable.

## Layout

```
src/
  main.gd              wiring, fixed timestep, CLI, diagnostics
  railway/             track data: binary loader, sampling, queries
  simulation/          train physics (pure, no scene dependencies)
  trains/              MS96 config and visual
  world/               track mesh (ballast, rails, ground, catenary, vegetation), materials
  cameras/             three-view rig, render-layer occlusion
  ui/                  HUD and touch levers
  tools/selftest.gd    the acceptance suite
routes/                versioned route package (track.bin + route.json)
data/                  train config, provenance, processed GTFS
tools/                 Python data pipeline, mesh probe
docs/                  architecture, data plan, assumptions, tests, Android
```

## Design rules this project holds to

- **Never invent data.** Every number is labelled VERIFIED, DERIVED, ESTIMATED
  or PROVISIONAL, with a source. The speed profile is PROVISIONAL — derived
  from curvature, because Infrabel publishes no line-speed dataset — and says
  so everywhere it appears. See `docs/04-assumptions.md`.
- **Provenance for every dataset.** `data/meta/sources.json` and each route's
  `route.json` record origin, licence and derivation method.
- **Physics is fixed-timestep and independent of graphics.** There is a test
  for it, not just a comment.
- **Only TBL1+ and ETCS** as playable protection systems. No invented rules.
- **Offline by default.** Live weather is an enhancement; with no network the
  sim runs a clear sky, never random weather.
- **No wall of switches.** Controls follow Hmmsim 2: two levers, a speed
  display, camera switching.

## Known gaps

Honest list, because the brief asks for working deliverables rather than
plausible ones:

| Gap | Where |
|---|---|
| **Android build never produced; never run on a Pixel 8a.** No SDK, JDK or device here. | `docs/07-android.md` |
| The Mobile (Vulkan) renderer has never drawn this scene. All screenshots are Compatibility. | `docs/07-android.md` |
| Speed profile is provisional, not official line speed. | `docs/04-assumptions.md` |
| No signals, balises, TBL1+ or ETCS yet — Phase 4. | `docs/05-task-breakdown.md` |
| Scenery is a placeholder: no DHMV II terrain, no buildings, no stations. | Phase 6 |
| MS96 is a box model, not the Blender unit. No audio. | Phase 2 |
| Route ends at Gent-Sint-Pieters. Infrabel's line-50 geometry stops at Brussels-North, and the North–South junction is absent from the open data. | `docs/04-assumptions.md` |

## Documentation

| Document | Contents |
|---|---|
| `01-architecture.md` | systems, fixed timestep, render layers, why no autoloads |
| `02-project-structure.md` | file-by-file |
| `03-data-plan.md` | sources, licence, pipeline, per-dataset confidence |
| `04-assumptions.md` | every VERIFIED / DERIVED / ESTIMATED / PROVISIONAL claim |
| `05-task-breakdown.md` | Phases 1–8 |
| `06-acceptance-tests.md` | the 24 tests, with measured values |
| `07-android.md` | export recipe, missing toolchain, device acceptance |
| `research/` | MS96 technical data, TBL1+ and ETCS rules |

## Licence

Code: not yet chosen. Data: Infrabel open data is CC0; SNCB/NMBS GTFS is
published via iRail — check each dataset's terms in `data/meta/sources.json`
before redistribution.
