# Project structure

```
belgian-train-sim/
├── project.godot                  Godot 4 project, Mobile renderer
├── icon.svg
├── export_presets.cfg             Android export preset (Phase 8)
│
├── src/                           game code, one directory per system
│   ├── main.tscn                  single entry scene
│   ├── main.gd                    wiring + fixed-timestep loop
│   │
│   ├── railway/
│   │   └── track_data.gd          route file -> chainage, gradient, limits
│   │                              Phase 3 adds signals/, balises/, platforms/,
│   │                              junctions/, blocks/
│   ├── simulation/
│   │   └── train_physics.gd       longitudinal dynamics, fixed dt, no nodes
│   │                              Phase 2 adds traction.gd, braking.gd, adhesion.gd
│   ├── trains/
│   │   ├── train_config.gd        typed access to data/trains/*.json
│   │   └── train_visual.gd        Phase 1 placeholder -> Phase 2 MS96 model
│   │                              Phase 2 adds ms96/{exterior,cab,audio}/
│   ├── cameras/
│   │   └── camera_rig.gd          cab / front / rear, instant switch
│   ├── ui/
│   │   ├── driving_hud.gd         speed, limit, next restriction, station
│   │   └── drive_controls.gd      the two levers + emergency brake
│   │
│   ├── protection/                (Phase 4)
│   │   ├── tbl1plus/
│   │   └── etcs/
│   ├── traffic/                   (Phase 5)
│   │   ├── timetable.gd
│   │   ├── ai_train.gd
│   │   ├── occupancy_manager.gd
│   │   └── conflict_manager.gd
│   ├── world/
│   │   ├── track_mesh.gd          ballast, rails, sleepers, ground
│   │   ├── materials.gd           cached material factory
│   │   └── (Phase 6) terrain/, scenery/, weather/, lighting/
│   ├── data/                      (Phase 7)
│   │   ├── route_manager.gd
│   │   ├── package_manager.gd
│   │   └── weather_manager.gd
│   └── tools/
│       └── selftest.gd            headless acceptance tests
│
├── routes/                        installed route packages
│   └── kortrijk-gent-brussels/
│       ├── route.json             manifest: provenance, stations, segments
│       └── track.bin              binary track (see track_data.gd for layout)
│
├── data/                          source data and processed tables
│   ├── raw/                       downloaded, unmodified
│   ├── processed/                 derived tables (services_corridor.json)
│   ├── meta/sources.json          provenance for every download
│   └── trains/ms96.json           train configuration + confidence labels
│
├── tools/                         build pipeline (not shipped in the APK)
│   ├── lib/lambert72.py           BD72 / Lambert 72, dependency-free
│   ├── fetch_infrabel.py          download + record provenance
│   ├── verify_datum.py            validate the projection against Infrabel
│   ├── extract_gtfs.py            timetable -> corridor services
│   ├── build_route.py             geometry -> route package
│   ├── probe_mesh.gd              mesh build timings, headless
│   └── bin/Godot.app              pinned engine build
│
└── docs/
    ├── 01-architecture.md
    ├── 02-project-structure.md
    ├── 03-data-plan.md
    ├── 04-assumptions.md
    ├── 05-task-breakdown.md
    ├── 06-acceptance-tests.md
    ├── 07-android.md
    └── research/
        ├── ms96-technical-data.md
        └── tbl1plus-etcs.md
```

## Conventions

**Naming.** `snake_case` files, `PascalCase` classes with `class_name`, so a
class is globally available without a `preload`. One class per file.

**Node scripts vs `RefCounted`.** Anything with simulation state that must be
testable without a scene tree is a `RefCounted` (`TrainPhysics`, `TrackData`).
Anything that draws or receives input is a `Node`/`Node3D`. This is what lets
`--selftest` run with no window.

**Wiring.** `main.gd` constructs every system explicitly. There are no
autoloads and no global singletons. The dependency graph is therefore readable
in one file, and tests build the objects they need.

**Data.** Route and train data live outside `src/` so a content update never
requires a code change. Route packages are self-contained directories with a
`route.json` manifest, matching the brief's package layout.

## Where the brief's suggested structure differs

The brief proposed `core/`, `ui/menus`, `data/route_manager` and so on. Those
directories exist in the plan above but several are deferred: `core/` has
nothing in Phase 1 because there is no save, settings or clock manager yet, and
creating empty directories would imply work that has not been done. Each
deferred directory is marked with its phase.
