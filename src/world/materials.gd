class_name Materials
extends RefCounted
## Shared materials, created once and cached.
##
## Everything here is built for the Mobile renderer: unshaded or single-light
## StandardMaterial3D, no screen-space effects, no custom shaders. Keeping the
## materials in one place means a graphics-quality change is a single edit.
##
## ## Colour space
##
## Godot's `albedo_color` is a **linear** value, but colours are almost always
## authored as sRGB - a hex value off a colour chart, or a number picked by eye.
## Assigning sRGB numbers straight to albedo makes everything roughly twice as
## bright as intended, which is why the first renders of this scene came out
## as pale mint instead of dark green.
##
## So every colour in this file is written as sRGB and passed through `srgb()`.
## Author the number you want to see on screen; the conversion happens here.

static var _cache: Dictionary = {}


## sRGB (0-1 per channel) to linear. The piecewise inverse of the sRGB transfer
## function, which is what Godot applies on output.
static func srgb(r: float, g: float, b: float) -> Color:
	return Color(_to_linear(r), _to_linear(g), _to_linear(b))


## Same, from a "#RRGGBB" string - the form the livery data in ms96.json uses.
static func srgb_hex(hex: String) -> Color:
	var c := Color(hex)
	return srgb(c.r, c.g, c.b)


static func _to_linear(c: float) -> float:
	if c <= 0.04045:
		return c / 12.92
	return pow((c + 0.055) / 1.055, 2.4)


static func _cached(key: String, builder: Callable) -> Material:
	if not _cache.has(key):
		_cache[key] = builder.call()
	return _cache[key]


static var _detail_shader: Shader


## Generated close-up detail; see surface_detail.gdshader.
static func detail(key: String, mode: int, base_hex: String,
		vertex_colour := false) -> Material:
	return _cached("detail_" + key, func() -> Material:
		if _detail_shader == null:
			_detail_shader = load("res://src/shaders/surface_detail.gdshader")
		var m := ShaderMaterial.new()
		m.shader = _detail_shader
		m.set_shader_parameter("mode", mode)
		m.set_shader_parameter("base", Color(base_hex))
		m.set_shader_parameter("use_vertex_colour", vertex_colour)
		return m)


## Light grey granite chippings, the brightest surface in the corridor: on a
## real line the ballast shoulder is what reads as "track" from the cab.
static func ballast() -> Material:
	return detail("ballast", 0, "#8F8A82")


static func rail() -> Material:
	return _cached("rail", func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_color = srgb(0.44, 0.42, 0.39)
		# Low metallic on purpose: a high value mirrors the whole sky down the
		# length of the rail and turns it into a white line.
		m.metallic = 0.55
		m.roughness = 0.42
		return m)


## Concrete monoblock sleepers, as on Line 75. The earlier dark creosoted
## timber is the wrong sleeper for this line.
static func sleeper() -> Material:
	return detail("sleeper", 1, "#9C9A94")


## Ground surfaces that show the aerial photograph when one is loaded, and
## their own vertex colour times `tint` when not. See ortho_ground.gdshader.
static var _ortho_mats: Array[ShaderMaterial] = []
static var _ortho_shader: Shader


static func ortho_material(key: String, tint: Color, rough := 0.95,
		grass := 0.0) -> Material:
	return _cached("ortho_" + key, func() -> Material:
		if _ortho_shader == null:
			_ortho_shader = load("res://src/shaders/ortho_ground.gdshader")
		var m := ShaderMaterial.new()
		m.shader = _ortho_shader
		m.set_shader_parameter("fallback_tint", tint)
		m.set_shader_parameter("roughness_val", rough)
		m.set_shader_parameter("grass", grass)
		_ortho_mats.append(m)
		return m)


## Point every photo-ground material at a new window. `tex` null switches the
## photo off and leaves the fallback colours.
static func ortho_set_window(tex: Texture2D, window: Vector4, basis: Dictionary) -> void:
	for m in _ortho_mats:
		m.set_shader_parameter("ortho_tex", tex)
		m.set_shader_parameter("window", window if tex != null else Vector4.ZERO)
		m.set_shader_parameter("conv", Vector2(float(basis.get("c", 1.0)),
				float(basis.get("s", 0.0))))


static func ground() -> Material:
	return ortho_material("ground", Color(0.42, 0.46, 0.33), 0.95, 1.0)


static func ground_plain() -> Material:
	return _cached("ground", func() -> Material:
		var m := StandardMaterial3D.new()
		# Late-autumn Flemish pasture: desaturated and olive rather than the
		# "grass green" a placeholder reaches for. Authored at the sRGB value
		# wanted on screen - the linear albedo is 0.13, 0.18, 0.06 - and lit by
		# a 1.2-energy sun, which lands it around 90, 110, 70 in daylight.
		m.albedo_color = srgb(0.42, 0.46, 0.33)
		m.roughness = 1.0
		m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
		m.vertex_color_use_as_albedo = true
		return m)


## Distant terrain, matched to the corridor colour so the join is invisible;
## the fog, not a colour difference, provides the sense of distance.
static func distant_ground() -> Material:
	return _cached("distant_ground", func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_color = srgb(0.42, 0.46, 0.33)
		m.roughness = 1.0
		m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
		return m)


## Placeholder vegetation: hedgerows and tree belts.
##
## Deliberately abstract - dark rounded blobs, no leaves, no textures. Their job
## is to give the eye parallax and depth cues along the corridor, which a flat
## green plane cannot. Phase 6 replaces them with real vegetation from OSM/GRB.
##
## Specular is disabled on purpose. A foliage albedo this dark still picks up a
## broad white specular lobe from a rough surface, and at a distance the lobe
## covers the whole blob - which is why the first renders of the treeline came
## out as pale grey rocks. Roughness alone does not fix it; the lobe has to go.
static func foliage() -> Material:
	return _cached("foliage", func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_color = srgb(0.26, 0.32, 0.19)
		m.roughness = 1.0
		m.metallic = 0.0
		m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
		return m)


## Overhead line equipment: weathered galvanised steel, deliberately not shiny.
static func catenary() -> Material:
	return _cached("catenary", func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_color = srgb(0.30, 0.31, 0.30)
		m.metallic = 0.25
		m.roughness = 0.80
		return m)


## Platform surface: faded grey concrete paving with a pale tactile edge. The
## yellow safety line is drawn as a separate accent material because it is the
## one strong colour on an otherwise grey platform and it is what tells the eye
## where the platform ends.
## Platform paving: concrete slabs with speckle and stains (detail mode 1).
static func platform() -> Material:
	return detail("platform", 1, "#8C8A85")


static func platform_edge() -> Material:
	return _cached("platform_edge", func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_color = srgb(0.82, 0.72, 0.32)
		m.roughness = 1.0
		m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
		return m)


## Canopy steelwork and roof: pale grey painted steel, matte.
static func canopy() -> Material:
	return _cached("canopy", func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_color = srgb(0.66, 0.67, 0.66)
		m.roughness = 0.85
		m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
		return m)


## The dark railside furniture of a signal: matte black post and head.
## Galvanised steel mast.
static func signal_mast() -> Material:
	return _cached("signal_mast", func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_color = srgb(0.55, 0.57, 0.58)
		m.metallic = 0.5
		m.roughness = 0.6
		return m)


## The white border round a signal head, and the white number plate.
static func signal_border() -> Material:
	return _cached("signal_border", func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_color = srgb(0.92, 0.92, 0.90)
		m.roughness = 0.6
		return m)


static func signal_post() -> Material:
	return _cached("signal_post", func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_color = srgb(0.09, 0.09, 0.10)
		m.roughness = 0.9
		m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
		return m)


## Signal lamp, emissive so it reads at distance and in dull light.
static func signal_lamp(hex: String) -> Material:
	return _cached("lamp_" + hex, func() -> Material:
		var c := srgb_hex(hex)
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = 2.2
		m.roughness = 0.4
		return m)


## Scenery. All four use vertex colours as the albedo, because the geometry is
## merged into a handful of chunk meshes and a per-object material would defeat
## that: one material, many tints.
static func _vertex_coloured(key: String, roughness: float,
		specular := false) -> Material:
	return _cached(key, func() -> Material:
		var m := StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.roughness = roughness
		if not specular:
			m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
		return m)


## A train other than the player's. Vertex-coloured, so the body, livery band,
## glazing and underframe are one draw call per consist.
static func ai_train() -> Material:
	return _vertex_coloured("ai_train", 0.55)


static func building() -> Material:
	return detail("building", 2, "#FFFFFF", true)


## Lineside buildings: brick, render, cladding, tiles and windows, all drawn by
## building.gdshader from the per-vertex class the scenery emitter writes.
static var _buildings: ShaderMaterial

static func buildings() -> ShaderMaterial:
	if _buildings == null:
		_buildings = ShaderMaterial.new()
		_buildings.shader = load("res://src/shaders/building.gdshader")
	return _buildings


static func road() -> Material:
	return ortho_material("road", Color(1, 1, 1), 0.9)


static func landuse() -> Material:
	return ortho_material("landuse", Color(1, 1, 1), 0.95, 0.6)


static func water() -> Material:
	# The one surface that should catch a little light: still water is not
	# matte, and a flat grey sheet reads as tarmac.
	var m := _vertex_coloured("scenery_water", 0.18, true)
	return m


## NMBS station name board: the house blue, matte, with no sheen so it stays
## legible against a bright sky.
static func station_sign() -> Material:
	return _cached("station_sign", func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_color = srgb(0.09, 0.15, 0.42)
		m.roughness = 0.9
		m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
		return m)


## Signal lamp, unlit (dark lens).
static func signal_lamp_off() -> Material:
	return _cached("lamp_off", func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_color = srgb(0.05, 0.05, 0.05)
		m.roughness = 0.5
		m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
		return m)


## Body paint. Takes an sRGB hex string, because that is how the livery data in
## data/trains/ms96.json is written.
##
## Specular is kept low. A painted steel body does have a sheen, but this
## renderer's specular lobe is broad, and at a glancing angle it covers a whole
## panel - which turned a #2E3134 bogie pure white and made the RAL 7035 body
## read as white rather than light grey. The paint should be defined by its
## albedo, with only a hint of highlight.
static func body_colour(spec: String) -> Material:
	return _cached("body_" + spec, func() -> Material:
		return vehicle_paint(spec))


## Vehicle finishes, by name. A colour may carry one as a suffix -
## "#2A2B2B:rubber" - so the geometry code can stay a list of colours.
##
##   paint   gloss two-pack paint with a clear coat (the default)
##   rubber  the nose ring: matte, no coat, collects less visible dirt
##   metal   bare or galvanised steel: bogie frames, deflector, coupler
##   yellow  the retroreflective front panel: paint plus a faint return
##   trim    plastic and dark mouldings
const FINISHES := {
	"paint":  {"rough": 0.30, "coat": 0.65, "metal": 0.0, "grime": 1.0},
	"rubber": {"rough": 0.62, "coat": 0.0, "metal": 0.0, "grime": 0.45},
	"metal":  {"rough": 0.55, "coat": 0.0, "metal": 0.6, "grime": 1.3},
	"yellow": {"rough": 0.35, "coat": 0.5, "metal": 0.0, "grime": 0.55},
	"trim":   {"rough": 0.50, "coat": 0.0, "metal": 0.0, "grime": 0.7},
	"lamp":   {"rough": 0.10, "coat": 0.8, "metal": 0.0, "grime": 0.0},
	# Cab interior: moulded plastics, no road dirt.
	"cabin":       {"rough": 0.72, "coat": 0.0, "metal": 0.0, "grime": 0.0},
	"cabin_dark":  {"rough": 0.45, "coat": 0.15, "metal": 0.0, "grime": 0.0},
	"cabin_metal": {"rough": 0.30, "coat": 0.0, "metal": 0.85, "grime": 0.0},
	"rubber_in":   {"rough": 0.70, "coat": 0.0, "metal": 0.0, "grime": 0.0},
	"needle":      {"rough": 0.40, "coat": 0.0, "metal": 0.0, "grime": 0.0},
	"blind":       {"rough": 0.90, "coat": 0.0, "metal": 0.0, "grime": 0.0},
	"screen":      {"rough": 0.15, "coat": 0.0, "metal": 0.0, "grime": 0.0},
	"lamp_soft":   {"rough": 0.60, "coat": 0.0, "metal": 0.0, "grime": 0.0},
}

static var _paint_shader: Shader
static var _noise: Texture2D


static func vehicle_noise() -> Texture2D:
	if _noise == null:
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.frequency = 0.02
		n.fractal_octaves = 4
		n.seed = 4411
		var t := NoiseTexture2D.new()
		t.width = 512
		t.height = 512
		t.seamless = true
		t.generate_mipmaps = true
		t.noise = n
		_noise = t
	return _noise


static func vehicle_paint(spec: String) -> ShaderMaterial:
	var parts := spec.split(":")
	var hex := parts[0]
	var finish := parts[1] if parts.size() > 1 else "paint"
	var f: Dictionary = FINISHES.get(finish, FINISHES["paint"])
	if _paint_shader == null:
		_paint_shader = load("res://src/shaders/vehicle_paint.gdshader")
	var m := ShaderMaterial.new()
	m.shader = _paint_shader
	m.set_shader_parameter("paint", Color(hex))
	m.set_shader_parameter("roughness_base", f["rough"])
	m.set_shader_parameter("clearcoat_amt", f["coat"])
	m.set_shader_parameter("metal", f["metal"])
	m.set_shader_parameter("grime", f["grime"])
	m.set_shader_parameter("noise_tex", vehicle_noise())
	if finish.begins_with("cabin") or finish in ["rubber_in", "blind", "needle"]:
		m.set_shader_parameter("sky_occlusion", 0.28)
		if finish == "cabin":
			m.set_shader_parameter("specular_amt", 0.12)
	if finish == "yellow":
		# Retroreflective return: a faint glow of its own colour, so it holds
		# its hue in the shade the front of a train is nearly always in.
		m.set_shader_parameter("glow", Color(hex) * 0.30)
	elif finish == "needle":
		m.set_shader_parameter("glow", Color(hex) * 0.35)
	elif finish == "screen":
		m.set_shader_parameter("glow", Color(hex) * 1.2)
	elif finish == "lamp_soft":
		m.set_shader_parameter("glow", Color(hex) * 0.9)
	elif finish == "lamp":
		# A lit lamp lens: bright enough to bloom past the paint around it.
		m.set_shader_parameter("glow", Color(hex) * 1.5)
	return m


## The grey band the saloon windows are set into.
##
## Measured on the reference photograph the band sits at #6A6760 in flat
## daylight: a warm mid-grey, much lighter than the panes. Painted as plain
## body colour it rendered at #28292A - a vertical face turned away from the
## sun receives little more than the ambient term in this renderer, so a
## mid-grey albedo collapses to near-black and the whole window run reads as a
## black stripe along the car.
##
## The emission is a stand-in for the sky fill a pale painted band picks up in
## reality. It is deliberately close to the albedo, so the band looks the same
## colour in shade as in sun rather than glowing.
static func saloon_band() -> Material:
	return _cached("saloon_band", func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_color = srgb_hex("#78756C")
		m.roughness = 0.72
		m.metallic = 0.0
		m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
		m.emission_enabled = true
		m.emission = srgb_hex("#5C5954")
		m.emission_energy_multiplier = 0.85
		return m)


## Cab interior trim. Deliberately dark: a cab finished in body colour bounces
## the whole sky off the desk and reads as a pale blue box.
static func interior(hex: String) -> Material:
	return _cached("interior_" + hex, func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_color = srgb_hex(hex)
		m.roughness = 0.92
		m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
		return m)


## Vehicle glazing.
##
## A dark albedo alone gives a flat black rectangle, which is what the first
## version of the train had and what made every window read as a hole. What makes
## glass read as glass is the sky reflected in it, so this is metallic with a low
## roughness: the Environment's reflected light source is the sky, and at the
## angles a camera sees a bodyside from, most of what it gets is that reflection.
##
## The albedo is a dark blue-grey rather than near-black: in this renderer a
## fully metallic surface with nothing but the sky to reflect reads as a flat
## black hole, and a train whose windows are black holes looks like a model. A
## little diffuse keeps the pane reading as glass at every angle.
static func glass() -> Material:
	return _cached("glass", func() -> Material:
		# Tinted saloon glazing. What sells glass is the sky reflected in it,
		# strongest at grazing angles, so this is a smooth dielectric with
		# specular pushed up, and a faint warm emission for the saloon seen
		# through the tint. The earlier emission-only pane could not reflect
		# anything, which is why the window run read as painted on.
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.012, 0.014, 0.016)
		m.metallic = 0.0
		m.roughness = 0.04
		m.metallic_specular = 1.0
		m.emission_enabled = true
		m.emission = Color(0.030, 0.024, 0.016)
		m.emission_energy_multiplier = 1.0
		return m)


## The cab windscreen.
##
## Not `glass()`. The bodyside panes are hard mirrors - metallic 0.55, roughness
## 0.08 - which is right for a small window seen square on, but across the
## whole nose it turned the front of the train into a black slab with one hard
## diagonal of sky lying across it.
##
## On the reference photograph you do not see a reflection: the light is flat
## and you read the pale cab straight through the screen, so the glass sits at
## about #6A736C - a mid grey, a long way from black. This scene has no cab
## modelled behind the exterior view, so instead of transmitting anything the
## screen carries a little of its own light. That is a stand-in for
## transmission, not a claim about the glass: without it the screen falls to
## whatever the sky happens to give a shaded surface, which is near zero.
static func windscreen_glass() -> Material:
	return _cached("windscreen_glass", func() -> Material:
		# Same glass as the saloon, a touch lighter because the cab behind it
		# is pale and lit by the windscreen itself.
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.018, 0.020, 0.022)
		m.metallic = 0.0
		m.roughness = 0.03
		m.metallic_specular = 1.0
		m.emission_enabled = true
		m.emission = Color(0.045, 0.048, 0.050)
		m.emission_energy_multiplier = 1.0
		return m)
