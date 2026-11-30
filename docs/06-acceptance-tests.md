# Acceptance tests

The Phase 1 suite is a headless Godot run. It needs no GPU, no window and no
network, so it runs the same on this machine and on CI.

```bash
./tools/bin/Godot.app/Contents/MacOS/Godot --headless --path . -- --selftest
```

Exit code is `0` on pass and `1` on failure, so a build step can gate on it.
Each check prints one line, with the measured value beside it, so a failure
says *what* the value was rather than only that it was out of range.

Last full run: **24 checks, 0 failed — RESULT: PASS** (2026-11-29, Godot
4.7.2.stable.official.ed1daf0bf).

---

## What the suite covers

The checks are grouped by what they protect. Each one exists because a specific
mistake was possible, not because coverage looked thin.

### Route data integrity (7 checks)

These guard the hand-off from `tools/build_route.py` to the game. The route is
a binary sample table; a silently truncated or misaligned file would produce a
train that drives off the end of the world rather than an error.

| Check | Measured | Why |
|---|---|---|
| route has samples | 8,271 samples | a zero-length table must fail loudly |
| route length matches sample table | 41,350.0 m | the declared length and the table agree |
| route length is plausible for Kortrijk–Gent | 41.35 km | catches a truncated or doubled extract |
| chainage strictly increasing | — | a non-monotonic chainage breaks every `position_at` |
| no positional jumps between samples | worst gap error 0.02 m | catches a bad vertex in the source geometry |
| all positions finite | 0 bad | NaN in a track file poisons the whole transform chain |
| route stays within a plausible extent | max radius 39.0 km | catches a datum error, which shows as a route in the sea |

### Speed profile sanity (3 checks)

| Check | Measured | Why |
|---|---|---|
| no impossible gradients | max 1.08 % | a derived gradient that steep means the elevation join is wrong |
| speed limits within MS96 capability | 69–120 km/h | a limit above 160 would be a data error, not a challenge |
| speed limits are not degenerate | min 69 km/h | an all-zero or flat profile means the curvature pass failed |

The speed profile is **PROVISIONAL** — derived from curvature, not official
line speed. These checks verify it is self-consistent, not that it is correct.
See `03-data-plan.md` and `04-assumptions.md`.

### Stations (4 checks)

| Check | Measured | Why |
|---|---|---|
| two stations defined | 2 | |
| station chainages inside the route | — | a station beyond the route can never be reached |
| Kortrijk at the start | s = 0 m | |
| Gent-Sint-Pieters near the end | s = 41,350 m of 41,350 m | |

### Train physics (9 checks)

These are the ones that matter for the "physics identical at any frame rate"
requirement, and for the MS96 being a model rather than a guess.

| Check | Measured | Target | Source of target |
|---|---|---|---|
| initial acceleration | 0.600 m/s² | 0.60 m/s² | published MS96 figure |
| 0–50 km/h | 23.5 s | 22–34 s | derived from constant TE to 44 km/h |
| full service brake from 80 km/h | 248 m | 230–330 m | service deceleration 1.0 m/s² (ESTIMATE) |
| emergency from 120 km/h | 384 m | 380–520 m | emergency deceleration 1.45 m/s² (ESTIMATE) |
| emergency stops shorter than service | — | — | a wiring error would make emergency weaker |
| 1 % upgrade costs speed | 81.6 vs 94.1 km/h | — | grade resistance is actually applied |
| train still climbs a 1 % grade | 81.6 km/h | — | a sign error would stall it |
| never exceeds 160 km/h | 160.0 km/h | 160 km/h | MS96 maximum speed |
| reaches at least 150 km/h on the level | 160.0 km/h | — | the power model is not over-damped |
| speed agrees across 30/60/120 Hz steps | worst 0.01 % | < 1 % | **fixed timestep is real** |

The last one is the load-bearing test for the brief's requirement that graphics
settings and frame rate must not change the simulation. It steps the same
scenario at 30, 60 and 120 Hz and compares final speed. A variable-timestep
integrator drifts by whole percent here; this one agrees to 0.01 %.

---

## Deliberately not tested

Stated so the gaps are visible rather than implied:

- **Visual output.** Rendering is checked by eye against screenshots in
  `shots/`. Pixel-comparison tests are not worth the maintenance until the art
  is final (Phase 6).
- **TBL1+ and ETCS behaviour.** Not implemented in Phase 1. Their rules are
  researched in `research/tbl1plus-etcs.md` and land in Phase 4, with their own
  suite.
- **Touch input.** Cannot be tested headless. Requires the Pixel 8a run below.
- **Performance on target hardware.** The desktop numbers say nothing about a
  phone GPU.
- **Android build.** See `07-android.md` — blocked on toolchain and device.

---

## Outstanding: on-device acceptance

These are the checks that cannot run on this machine and must be done before
Phase 1 is called complete on the target platform.

| # | Test | Pass condition |
|---|---|---|
| A1 | Build and install the APK on a Pixel 8a | app launches to the cab view |
| A2 | Frame rate, cab view, Gent–Kortrijk in daylight | ≥ 60 FPS sustained, no stutter at chunk boundaries |
| A3 | Frame rate with 30 FPS cap forced | stays at 30, no input lag |
| A4 | Physics under load | 0–50 km/h still 23.5 s ± 0.2 s while the GPU is saturated |
| A5 | Touch levers | 10 notches reachable, no double-fires, emergency always hittable with one thumb |
| A6 | Camera switch while moving | no visible hitch, no reset of speed or position |
| A7 | Backgrounding the app mid-drive | resumes at the same chainage and speed |
| A8 | Thermal: 20 minutes of driving | no throttle-driven frame collapse |
| A9 | Offline launch | full drive works with the radio off |

A4 is the one to watch: it is the on-device form of the 30/60/120 Hz check, and
it is where a fixed timestep that was quietly coupled to the render loop would
show up.
