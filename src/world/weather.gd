class_name Weather
extends RefCounted
## Sky, sun and precipitation presets.
##
## Why this is a separate thing from the environment
## ------------------------------------------------
## `_build_environment` sets up the machinery once: a sky, a sun, fog, a tone
## mapping decision. Weather is what those things are *set to*, and it changes.
## Keeping them apart means a preset can be swapped at runtime without rebuilding
## the world, and means the reason for each number lives next to the number
## rather than inside a 120-line setup function.
##
## The presets are Belgian, not generic
## ------------------------------------
## Flanders averages around 200 overcast days a year and rain on about 200 days
## in some form. A simulator of Line 75 that is always in golden-hour sunshine is
## not a picture of the place. `OVERCAST` is therefore the default, `RAIN` is the
## weather a driver most often actually meets, and `CLEAR` is the exception it is
## worth having for the view.
##
## All values are ESTIMATES chosen to read correctly under linear tone mapping.
## There is no measured photometry here and none is claimed.
##
## Day and night
## -------------
## The sun's *direction* is not here: it is computed from the date, the time and
## the line's coordinates in `sun_position.gd`, because that is astronomy and
## not a matter of taste. What this file owns is how bright and what colour the
## light is, and how the sky and the air change when the sun goes down.

enum Preset { CLEAR, HAZY, OVERCAST, RAIN, FOG }

## The presets' sun energies were tuned for a linear tone curve. Under AgX
## with sky-sourced ambient the same scene needs a brighter sun to keep the
## contrast between lit and shaded faces; this scales every preset together so
## the ratios between them, which the tests check, are untouched.
const SUN_SCALE := 2.0

## Cloud cover, 0 (none) to 1 (closed deck), per preset. Drawn over the sky
## gradient so a clear day has fair-weather cumulus and overcast is a grey lid.
const CLOUD_COVER := {
	Preset.CLEAR: 0.38,
	Preset.HAZY: 0.55,
	Preset.OVERCAST: 0.95,
	Preset.RAIN: 1.0,
	Preset.FOG: 0.7,
}

static var _clouds: Texture2D


## A panoramic cloud layer for `ProceduralSkyMaterial.sky_cover`, generated
## once from noise. Not a photograph of a real sky, so nothing to license, and
## small enough to build on a phone at start-up.
static func cloud_texture() -> Texture2D:
	if _clouds != null:
		return _clouds
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.0042
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 5
	noise.fractal_gain = 0.52
	noise.seed = 9617
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 0))
	ramp.set_offset(0, 0.48)
	ramp.set_color(1, Color(1, 1, 1, 1))
	ramp.set_offset(1, 0.78)
	var tex := NoiseTexture2D.new()
	tex.width = 2048
	tex.height = 1024
	tex.seamless = true
	tex.noise = noise
	tex.color_ramp = ramp
	_clouds = tex
	return tex

## Per-preset settings. Read as a table rather than as code so the differences
## are visible side by side.
##
##   sun_energy    directional light energy
##   sun_colour    directional light colour
##   ambient       ambient fill colour
##   ambient_energy
##   sky_top       sky zenith colour
##   sky_horizon   sky horizon colour
##   ground_horiz  colour of the ground half of the sky, at the horizon
##   fog_colour
##   fog_density   per metre; 0.00007 is the clear-day aerial perspective
##   rain          0..1 precipitation strength
##   sun_angle     degrees above the horizon, for the shadow direction
##   azimuth       degrees, compass
const PRESETS := {
	Preset.CLEAR: {
		"sun_energy": 1.20,
		"sun_colour": Color(1.00, 0.96, 0.90),
		"ambient": Color(0.55, 0.58, 0.62),
		"ambient_energy": 0.50,
		"sky_top": Color(0.20, 0.42, 0.78),
		"sky_horizon": Color(0.62, 0.75, 0.90),
		"ground_horizon": Color(0.42, 0.46, 0.42),
		"fog_colour": Color(0.62, 0.72, 0.84),
		"fog_density": 0.00007,
		"rain": 0.0,
		"sun_angle": 38.0,
		"azimuth": 148.0,
	},
	Preset.HAZY: {
		"sun_energy": 0.95,
		"sun_colour": Color(1.00, 0.95, 0.86),
		"ambient": Color(0.60, 0.62, 0.64),
		"ambient_energy": 0.62,
		"sky_top": Color(0.42, 0.55, 0.76),
		"sky_horizon": Color(0.76, 0.80, 0.84),
		"ground_horizon": Color(0.50, 0.52, 0.48),
		"fog_colour": Color(0.76, 0.79, 0.83),
		"fog_density": 0.00028,
		"rain": 0.0,
		"sun_angle": 30.0,
		"azimuth": 160.0,
	},
	Preset.OVERCAST: {
		# Overcast is not "dim clear": the sun is gone as a directional source and
		# the sky becomes a large, flat, bright lamp. Ambient therefore carries
		# most of the light and the sun is only a weak hint of direction, which is
		# what keeps shadows soft and almost absent.
		"sun_energy": 0.16,
		"sun_colour": Color(0.92, 0.94, 0.97),
		"ambient": Color(0.72, 0.75, 0.78),
		"ambient_energy": 1.05,
		"sky_top": Color(0.58, 0.63, 0.69),
		"sky_horizon": Color(0.79, 0.81, 0.83),
		"ground_horizon": Color(0.48, 0.50, 0.47),
		"fog_colour": Color(0.74, 0.77, 0.80),
		"fog_density": 0.00022,
		"rain": 0.0,
		"sun_angle": 44.0,
		"azimuth": 170.0,
	},
	Preset.RAIN: {
		# Wet surfaces go darker and slightly more saturated, which is handled in
		# the materials; here it is the light and the air. The horizon is lifted
		# relative to the zenith because rain scatters a lot of light sideways.
		"sun_energy": 0.10,
		"sun_colour": Color(0.88, 0.91, 0.95),
		"ambient": Color(0.62, 0.66, 0.70),
		"ambient_energy": 0.95,
		"sky_top": Color(0.44, 0.49, 0.55),
		"sky_horizon": Color(0.66, 0.69, 0.72),
		"ground_horizon": Color(0.40, 0.42, 0.40),
		"fog_colour": Color(0.62, 0.66, 0.70),
		"fog_density": 0.00055,
		"rain": 0.85,
		"sun_angle": 50.0,
		"azimuth": 180.0,
	},
	Preset.FOG: {
		# The one that changes how the line is driven rather than how it looks:
		# at 0.004 per metre, visibility is a few hundred metres and signals
		# appear out of the murk. Used for the low-visibility case.
		"sun_energy": 0.05,
		"sun_colour": Color(0.90, 0.92, 0.94),
		"ambient": Color(0.68, 0.70, 0.72),
		"ambient_energy": 1.10,
		"sky_top": Color(0.62, 0.65, 0.68),
		"sky_horizon": Color(0.72, 0.74, 0.76),
		"ground_horizon": Color(0.52, 0.53, 0.52),
		"fog_colour": Color(0.70, 0.72, 0.74),
		"fog_density": 0.00400,
		"rain": 0.0,
		"sun_angle": 40.0,
		"azimuth": 175.0,
	},
}

## What the world turns into after dark. Not "the day preset with the sun
## switched off": at night the sky is the brightest thing in the scene, because
## a moonlit overcast is a dim grey ceiling rather than black, and the ground is
## lit almost entirely by bounce from it.
##
## ESTIMATED, and the weakest numbers in this file - there is no photometry of
## a Flemish field at 23:00 behind them, only the requirement that the scene be
## dark enough to need the headlights and bright enough to drive.
const NIGHT := {
	"ambient": Color(0.13, 0.15, 0.21),
	# Enough that the ballast, the rails and the catenary masts are readable
	# without the headlights, which is what a moonlit Flanders night does, and
	# still low enough that the headlights are what actually show the line.
	"ambient_energy": 0.46,
	"sky_top": Color(0.020, 0.030, 0.060),
	"sky_horizon": Color(0.055, 0.070, 0.105),
	"ground_horizon": Color(0.030, 0.033, 0.036),
	"fog_colour": Color(0.045, 0.055, 0.075),
	# Above about 0.3 the sun is a directional source; below it, the light is
	# the sky and there is nothing to cast a shadow from.
}

## Display names, in the order the menu offers them.
const NAMES := {
	Preset.CLEAR: "clear",
	Preset.HAZY: "hazy",
	Preset.OVERCAST: "overcast",
	Preset.RAIN: "rain",
	Preset.FOG: "fog",
}


static func from_string(text: String) -> int:
	match text.to_lower():
		"clear", "sun":
			return Preset.CLEAR
		"hazy", "haze":
			return Preset.HAZY
		"rain", "wet":
			return Preset.RAIN
		"fog", "mist":
			return Preset.FOG
		_:
			return Preset.OVERCAST


## Apply a preset to an existing environment and sun.
##
## Both are mutated in place rather than rebuilt: rebuilding a WorldEnvironment
## recompiles the sky, which is a visible hitch, and the sun's shadow splits
## would be thrown away and recomputed for no reason.
##
## `darkness` is 0 in daylight and 1 after civil twilight, from
## `SunPosition.darkness`. `sun_rotation` is the light's rotation for the
## instant being shown, from `SunPosition.light_rotation`; passing it in keeps
## the astronomy out of the preset table.
##
## `live` is optional: a record from `LiveWeather.conditions_at`. When given,
## its preset replaces `preset`, and its measured cloud cover and visibility
## replace the preset's fixed ones.
static func apply(preset: int, env: Environment, sun: DirectionalLight3D,
		darkness := 0.0, sun_rotation := Vector3.ZERO, live := {}) -> void:
	if not live.is_empty():
		preset = int(live.get("preset", preset))
	var p: Dictionary = PRESETS.get(preset, PRESETS[Preset.OVERCAST])
	var night := clampf(darkness, 0.0, 1.0)

	sun.rotation_degrees = sun_rotation
	# Sunlight is attenuated to nothing as the sun sets; what is left at night
	# is the sky, which is `ambient`.
	sun.light_energy = float(p["sun_energy"]) * SUN_SCALE * (1.0 - night)
	sun.light_color = p["sun_colour"].lerp(Color(0.72, 0.78, 0.95), night)
	# Under overcast and rain a directional shadow is a lie: there is no sun to
	# cast one. Turning them off is both correct and cheaper. Nor does a sun
	# below the horizon cast one.
	sun.shadow_enabled = float(p["sun_energy"]) > 0.35 and night < 0.15

	env.ambient_light_color = (p["ambient"] as Color).lerp(NIGHT["ambient"], night)
	env.ambient_light_energy = lerpf(float(p["ambient_energy"]),
			float(NIGHT["ambient_energy"]), night)
	env.fog_light_color = (p["fog_colour"] as Color).lerp(NIGHT["fog_colour"], night)
	env.fog_density = float(p["fog_density"])
	if not live.is_empty():
		# Measured visibility, but never clearer than the preset's own haze.
		env.fog_density = maxf(float(live.get("fog_density", 0.0)) * 0.25,
				float(PRESETS[Preset.CLEAR]["fog_density"]))

	var sky: Sky = env.sky
	if sky != null and sky.sky_material is ProceduralSkyMaterial:
		var m := sky.sky_material as ProceduralSkyMaterial
		m.sky_top_color = (p["sky_top"] as Color).lerp(NIGHT["sky_top"], night)
		m.sky_horizon_color = (p["sky_horizon"] as Color).lerp(
				NIGHT["sky_horizon"], night)
		m.ground_horizon_color = (p["ground_horizon"] as Color).lerp(
				NIGHT["ground_horizon"], night)
		# The sun disc has to go with the sun's energy, or an overcast sky still
		# shows a hard bright spot where the sun would be - and a sun disc at
		# midnight is the single most obvious way to get night wrong.
		# Clouds: white by day, a dim grey at night so they still show against
		# the dark sky. Alpha is coverage; above ~0.9 it becomes a closed deck.
		var cover: float = CLOUD_COVER.get(preset, 0.6)
		if not live.is_empty():
			cover = clampf(float(live.get("cloud", cover)), 0.05, 1.0)
		var day_cloud := Color(1.0, 1.0, 1.0).lerp(Color(0.78, 0.80, 0.83),
				clampf((cover - 0.5) * 2.0, 0.0, 1.0))
		var cloud_col := day_cloud.lerp(Color(0.06, 0.07, 0.09), night)
		cloud_col.a = cover
		m.sky_cover_modulate = cloud_col
		m.sun_angle_max = 12.0 if (float(p["sun_energy"]) > 0.35 and night < 0.15) \
				else 0.5


static func rain_amount(preset: int) -> float:
	var p: Dictionary = PRESETS.get(preset, PRESETS[Preset.OVERCAST])
	return float(p["rain"])


static func name_of(preset: int) -> String:
	return NAMES.get(preset, "overcast")
