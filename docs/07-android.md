# Android build and device testing

## Status: blocked

The Android target is **configured but never built or run**. This machine has
no Android SDK, no JDK, and no attached device, so the export cannot be
produced here. This document is the recipe for whoever has that toolchain, and
the record of what is therefore unverified.

Being explicit about this matters more than usual, because the brief names a
Pixel 8a as the primary target. Nothing in Phase 1 has been measured on one.
The desktop numbers in `06-acceptance-tests.md` say nothing about a phone GPU.

---

## What is already configured

`project.godot`:

| Setting | Value | Why |
|---|---|---|
| `renderer/rendering_method` | `mobile` | Vulkan Mobile, the primary target |
| `display/window/size/viewport_width` | 2400 | 20:9 at a 1080-class density |
| `display/window/size/viewport_height` | 1080 | |
| `display/window/stretch/mode` | `canvas_items` | UI scales to the panel, not to a fixed pixel size |
| `display/window/stretch/aspect` | `expand` | tall phones and tablets both get real estate, no letterboxing |
| `display/window/handheld/orientation` | `0` | landscape |
| `physics/common/physics_ticks_per_second` | `120` | fixed timestep, independent of render rate |
| `input_devices/pointing/emulate_touch_from_mouse` | `true` | the desktop build is testable with a mouse |

There is **no `export_presets.cfg`**. It is not committed because a preset
carries an absolute keystore path and a signing identity, which do not belong
in a repository. Create it on the machine that builds, once, and keep it local.

---

## What is missing on this machine

```bash
ls ~/Library/Android/sdk          # no such directory
java -version                     # no JDK
adb devices                       # command not found
```

Godot's Android export needs all three of:

1. **JDK 17** — `brew install --cask temurin@17`.
2. **Android SDK** — command-line tools, then
   `sdkmanager "platform-tools" "build-tools;34.0.0" "platforms;android-34" "ndk;23.2.8568313"`.
3. **The Android export templates for 4.7.2** — Editor → *Manage Export
   Templates* → download, or drop `android_release.apk` / `android_debug.apk`
   into `~/Library/Application Support/Godot/export_templates/4.7.2.stable/`.

Then point Godot at them: *Editor → Editor Settings → Export → Android*:
`Android Sdk Path`, `Java Sdk Path`, and the debug keystore (Godot generates
one on first export).

---

## Building

With the toolchain in place, create the preset in the editor
(*Project → Export → Add → Android*) with these values, which match the project
settings above:

| Preset field | Value |
|---|---|
| Package / Unique Name | `be.belgiantrainsim.app` |
| Version code / name | `1` / `0.1.0` |
| Min SDK | 24 |
| Target SDK | 34 |
| Architectures | `arm64-v8a` only — the Pixel 8a is arm64, and a fat APK buys nothing |
| Texture format | ETC2/ASTC |
| Screen | `landscape`, immersive mode on, keep screen awake on |
| Renderer | **Mobile** (do not override per preset) |

Then:

```bash
./tools/bin/Godot.app/Contents/MacOS/Godot --headless --path . \
  --export-debug "Android" build/belgian-train-sim.apk
adb install -r build/belgian-train-sim.apk
adb shell am start -n be.belgiantrainsim.app/com.godot.game.GodotApp
```

`build/` is already in `.gitignore` via `export/`; add `build/` if you use it.

---

## First thing to check on device

The Mobile (Vulkan) renderer is **not** what produced the screenshots in this
repository. Every screenshot was taken with:

```bash
--rendering-driver opengl3 --rendering-method gl_compatibility
```

because MoltenVK fails on this machine's GPU with
`VK_ERROR_INITIALIZATION_FAILED: Compute pipeline compile failed`. So the
Mobile renderer path has never rendered a frame of this scene anywhere.

Expect differences, and check for these specifically:

- **Specular on matte surfaces.** `Materials` disables specular on ballast,
  sleepers, ground, distant ground, foliage and all body paint. That was
  required under the Compatibility renderer to stop foliage reading as pale
  grey rock and a `#2E3134` bogie rendering white. The Mobile renderer's
  specular response is different — re-check those surfaces first.
- **`albedo_color` linearisation.** Every colour in `materials.gd` is authored
  as sRGB and converted through `Materials.srgb()`. If the train body or the
  fields look washed out on device, that conversion is the first place to look.
- **Vertex colours on the ground.** The corridor ground carries a per-quad tint
  via vertex colour. Confirm it survives the Mobile pipeline.
- **MSAA.** `msaa_3d=1` (2×). On a phone this may be the wrong trade against
  frame rate; measure before keeping it.

If Mobile will not run at all, `renderer/rendering_method="gl_compatibility"`
is the documented fallback and is known to work, since that is what every
screenshot used.

---

## Performance budget

Target: 60 FPS sustained on a Pixel 8a, 30 FPS fallback.

What the scene costs, from the mesh probe
(`tools/probe_mesh.gd`, run headless):

```bash
./tools/bin/Godot.app/Contents/MacOS/Godot --headless --path . \
  --script tools/probe_mesh.gd
```

The expensive parts are, in order: the corridor ground mesh (one 41 km ribbon,
built once at startup), the sleeper window (rebuilt as the train moves), and
vegetation (a few thousand low-poly clumps in a single mesh). All three are
built on the CPU at load or on a distance window, so the steady-state cost is
draw calls and fill rate, not geometry generation.

Known risks on device, in the order they are likely to bite:

1. **Draw calls.** Ballast, rails, sleepers, ground, catenary and vegetation
   are separate `MeshInstance3D`s. That is fine. If chunks multiply this, they
   need merging or `MultiMesh`.
2. **Sleeper rebuild hitching.** `_update_sleepers` frees and rebuilds a window
   of sleepers every `SLEEPER_REBUILD_M` metres. On a phone, allocating a fresh
   mesh mid-drive can produce a frame spike. If A2 in `06-acceptance-tests.md`
   shows stutter at regular intervals, this is why — the fix is to build the
   window on a worker thread or keep two windows and swap.
3. **Fill rate at 2400×1080.** The ground ribbon covers the whole lower screen
   and the sky covers the rest. No overdraw tricks have been applied.
4. **Thermal throttling.** Twenty minutes of driving on a phone in a warm room
   will throttle. A8 in the acceptance list exists for this.

---

## Unverified on device

Restating, because it is the honest summary:

- ❌ the APK has never been built
- ❌ the app has never run on a Pixel 8a or any Android device
- ❌ frame rate on target hardware is unknown
- ❌ touch input has never been exercised by a finger, only by emulated mouse
- ❌ the Mobile (Vulkan) renderer has never drawn this scene
- ❌ thermal behaviour is unknown
- ❌ suspend/resume behaviour is unknown

All nine device tests (A1–A9) in `06-acceptance-tests.md` are open. Phase 1
should not be described as complete on Android until they pass.
