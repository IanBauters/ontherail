class_name StationMesh
extends RefCounted
## Platforms, canopies, name boards and stop markers at the four corridor stops.
##
## What is real and what is estimated
## ---------------------------------
## The station *positions* are real: they come from the GTFS stop points and are
## snapped onto the surveyed track in tools/build_route.py. The platform layout
## here is ESTIMATED. Infrabel's perron data gives the platform count, type and
## height per station but not the platform footprints, so the geometry is built
## to the standard dimensions of a Belgian two-track through station:
##
##   platform height   0.76 m above rail   (high platform, as tagged for
##                                          Harelbeke, Waregem and Deinze)
##   platform edge     1.70 m from track centre  (standard clearance)
##   platform width    4.8 m
##   platform length   200 m  (fits the IC stock; real lengths vary by station)
##
## These are documented in docs/04-assumptions.md as ESTIMATED and are the first
## thing to replace when platform footprint data is available. They are not
## presented as surveyed.
##
## Why side platforms rather than an island
## ----------------------------------------
## The two running tracks are 3.76 m apart for the whole route, which is the
## plain line spacing. An island platform does not fit in 3.76 m, and the real
## stations widen the formation to fit one - a widening the published centreline
## data does not contain. So each track gets a side platform on its outer flank,
## which is geometrically consistent with the track data even though several
## real platforms on this corridor are islands.

const PLATFORM_LENGTH := 200.0
const PLATFORM_HALF_WIDTH := 2.4
const PLATFORM_HEIGHT := 0.76
const EDGE_OFFSET := 1.70
const EDGE_STRIP := 0.30
const PLATFORM_DEPTH := 1.2       # how far the slab runs below rail level

const CANOPY_LENGTH := 110.0
const CANOPY_HEIGHT := 4.2
const POST_SPACING := 12.0


static func build(track: TrackData, parent: Node3D) -> void:
	_lights.clear()
	for st in track.stations:
		var s_c := float(st["s"])
		var s0 := clampf(s_c - PLATFORM_LENGTH * 0.5, 0.0, track.length)
		var s1 := clampf(s_c + PLATFORM_LENGTH * 0.5, 0.0, track.length)
		if s1 - s0 < 20.0:
			continue
		var name := str(st["name"])
		# Each platform on its line's outer flank, from the data rather than a
		# fixed hand - a hard-coded side put one between the tracks.
		_build_platform(track, parent, 0, track.outer_side(0), s0, s1, name)
		if track.has_second_track():
			_build_platform(track, parent, 1, track.outer_side(1), s0, s1, name)


## One side platform: a concrete slab along the track, a yellow tactile edge,
## a canopy over its outer half, a name board and a stop marker at the entry.
##
## `side` is +1 for the platform on the left of that track's direction of
## travel, -1 for the right.
static func _build_platform(track: TrackData, parent: Node3D, track_index: int,
		side: float, s0: float, s1: float, station_name: String) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var edge := SurfaceTool.new()
	edge.begin(Mesh.PRIMITIVE_TRIANGLES)

	var step := 3.0
	var s := s0
	var prev := {}
	var first := true
	while s <= s1 + 0.01:
		var c := track.position_on(track_index, s)
		var l := track.left_on(track_index, s)
		var up := Vector3.UP
		var in_off := side * EDGE_OFFSET
		var out_off := side * (EDGE_OFFSET + PLATFORM_HALF_WIDTH)
		# An island platform: where another track runs alongside on this side
		# (Waregem's third track, from OSM), the platform reaches across to
		# serve it, stopping the same clearance short of that track.
		var base_off := (c - track.position_at(s)).dot(track.left_at(s))
		var other := SideTracks.nearest_offset(s, side, 18.0 + absf(base_off))
		if other != INF:
			var rel := (other - base_off) * side
			if rel > EDGE_OFFSET * 2.0 + 1.0 and rel < 16.0:
				out_off = side * (rel - EDGE_OFFSET)
		var edge_off := side * (EDGE_OFFSET + EDGE_STRIP)
		var top_y := c.y + PLATFORM_HEIGHT
		var bot_y := c.y - PLATFORM_DEPTH

		var row := {
			"tin": Vector3(c.x + l.x * in_off, top_y, c.z + l.z * in_off),
			"tin_e": Vector3(c.x + l.x * edge_off, top_y, c.z + l.z * edge_off),
			"tout": Vector3(c.x + l.x * out_off, top_y, c.z + l.z * out_off),
			"bin": Vector3(c.x + l.x * in_off, bot_y, c.z + l.z * in_off),
			"bout": Vector3(c.x + l.x * out_off, bot_y, c.z + l.z * out_off),
			"edge": Vector3(c.x + l.x * edge_off, top_y, c.z + l.z * edge_off),
			"centre": Vector3(c.x, c.y + PLATFORM_HEIGHT * 0.5, c.z),
		}
		if not first:
			var centre: Vector3 = (prev["centre"] + row["centre"]) * 0.5
			# Top surface, split so the outer band is the tactile edge strip.
			# The two quads must not overlap: they are coplanar, and a shared
			# boundary quad z-fights into a flickering yellow band. The edge
			# strip owns tin..tin_e, the paving owns tin_e..tout.
			TrackMesh._quad_up(st, prev["tin_e"], prev["tout"], row["tout"],
					row["tin_e"])
			TrackMesh._quad_up(edge, prev["tin"], prev["tin_e"],
					row["tin_e"], row["tin"])
			# Vertical faces: track side and outer side, down to the ground.
			TrackMesh._quad_outward(st, prev["tin"], prev["bin"],
					row["bin"], row["tin"], centre)
			TrackMesh._quad_outward(st, prev["tout"], prev["bout"],
					row["bout"], row["tout"], centre)
		prev = row
		first = false
		s += step

	var mi := MeshInstance3D.new()
	mi.name = "Platform%d_%s" % [track_index, station_name]
	mi.mesh = st.commit()
	mi.material_override = Materials.platform()
	parent.add_child(mi)

	var ei := MeshInstance3D.new()
	ei.name = "PlatformEdge%d_%s" % [track_index, station_name]
	ei.mesh = edge.commit()
	ei.material_override = Materials.platform_edge()
	parent.add_child(ei)

	_build_canopy(track, parent, track_index, side, s0, s1)
	_build_name_board(track, parent, track_index, side, (s0 + s1) * 0.5,
			station_name)
	_build_stop_marker(track, parent, track_index, side, s0 + 6.0)
	_build_lamps(track, parent, track_index, side, s0, s1)


static func _build_canopy(track: TrackData, parent: Node3D, track_index: int,
		side: float, s0: float, s1: float) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mid := (s0 + s1) * 0.5
	var cs0 := maxf(s0, mid - CANOPY_LENGTH * 0.5)
	var cs1 := minf(s1, mid + CANOPY_LENGTH * 0.5)
	# Canopy: covers the outer part of the platform and stops just inside its
	# outer edge. It must not overhang the platform - a roof hanging in mid-air
	# past the slab is the first thing the eye rejects from the cab.
	var in_off := side * (EDGE_OFFSET + 0.6)
	var out_off := side * (EDGE_OFFSET + PLATFORM_HALF_WIDTH - 0.25)

	# Roof: a thin slab swept along the platform, at CANOPY_HEIGHT above rail.
	var step := 4.0
	var s := cs0
	var prev := {}
	var first := true
	while s <= cs1 + 0.01:
		var c := track.position_on(track_index, s)
		var l := track.left_on(track_index, s)
		var y := c.y + CANOPY_HEIGHT
		var row := {
			"a": Vector3(c.x + l.x * in_off, y + 0.18, c.z + l.z * in_off),
			"b": Vector3(c.x + l.x * out_off, y + 0.18, c.z + l.z * out_off),
			"c": Vector3(c.x + l.x * out_off, y - 0.10, c.z + l.z * out_off),
			"d": Vector3(c.x + l.x * in_off, y - 0.10, c.z + l.z * in_off),
		}
		if not first:
			TrackMesh._quad_up(st, prev["a"], prev["b"], row["b"], row["a"])
			TrackMesh._quad_up(st, prev["d"], prev["c"], row["c"], row["d"])
			TrackMesh._quad_outward(st, prev["c"], prev["b"], row["b"],
					row["c"], Vector3(c.x, y, c.z))
			TrackMesh._quad_outward(st, prev["a"], prev["d"], row["d"],
					row["a"], Vector3(c.x, y, c.z))
		prev = row
		first = false
		s += step

	# Posts along the outer edge, every POST_SPACING metres.
	var ps := cs0 + 4.0
	while ps <= cs1 - 2.0:
		var c := track.position_on(track_index, ps)
		var l := track.left_on(track_index, ps)
		var base := Vector3(c.x + l.x * out_off * 0.92, c.y + PLATFORM_HEIGHT,
				c.z + l.z * out_off * 0.92)
		var t := track.tangent_on(track_index, ps)
		var h := CANOPY_HEIGHT - PLATFORM_HEIGHT
		TrackMesh._box_at(st, base + Vector3.UP * h * 0.5,
				Vector3(0.12, h, 0.12), l, t)
		ps += POST_SPACING

	var mi := MeshInstance3D.new()
	mi.name = "Canopy%d" % track_index
	mi.mesh = st.commit()
	mi.material_override = Materials.canopy()
	parent.add_child(mi)


## Platform lighting: a lamp post every LAMP_SPACING metres with a head that
## glows after dark, and real lights over the platform. The lights are
## switched on only near the train (see `update_lights`), because a phone
## cannot afford dozens of lights at once.
const LAMP_SPACING := 20.0
const LIGHT_SPACING := 40.0
const LAMP_HEIGHT := 4.6

static var _lights: Array[OmniLight3D] = []
static var _lamp_mat: StandardMaterial3D


static func lamp_material() -> StandardMaterial3D:
	if _lamp_mat == null:
		_lamp_mat = StandardMaterial3D.new()
		_lamp_mat.albedo_color = Color(0.9, 0.88, 0.8)
		_lamp_mat.emission_enabled = true
		_lamp_mat.emission = Color(1.0, 0.86, 0.62)
		_lamp_mat.emission_energy_multiplier = 0.0
	return _lamp_mat


static func _build_lamps(track: TrackData, parent: Node3D, track_index: int,
		side: float, s0: float, s1: float) -> void:
	var posts := SurfaceTool.new()
	posts.begin(Mesh.PRIMITIVE_TRIANGLES)
	var heads := SurfaceTool.new()
	heads.begin(Mesh.PRIMITIVE_TRIANGLES)
	var off := side * (EDGE_OFFSET + 1.5)
	var ps := s0 + 8.0
	var since_light := LIGHT_SPACING
	while ps <= s1 - 4.0:
		var c := track.position_on(track_index, ps)
		var l := track.left_on(track_index, ps)
		var t := track.tangent_on(track_index, ps)
		var base := c + l * off + Vector3.UP * PLATFORM_HEIGHT
		var h := LAMP_HEIGHT - PLATFORM_HEIGHT
		TrackMesh._box_at(posts, base + Vector3.UP * h * 0.5, Vector3(0.10, h, 0.10), l, t)
		# Arm out over the platform edge, and the lamp head on it.
		var arm_end := base - l * side * 0.9 + Vector3.UP * h
		TrackMesh._box_at(posts, (base + Vector3.UP * h + arm_end) * 0.5,
				Vector3(0.9, 0.06, 0.06), l, t)
		TrackMesh._box_at(heads, arm_end - Vector3.UP * 0.08, Vector3(0.50, 0.10, 0.22), l, t)
		since_light += LAMP_SPACING
		if since_light >= LIGHT_SPACING:
			since_light = 0.0
			var light := OmniLight3D.new()
			light.light_color = Color(1.0, 0.86, 0.62)
			light.light_energy = 0.0
			light.omni_range = 16.0
			light.omni_attenuation = 1.2
			light.shadow_enabled = false
			light.visible = false
			parent.add_child(light)
			light.global_position = arm_end - Vector3.UP * 0.3
			_lights.append(light)
		ps += LAMP_SPACING
	for pair in [[posts, Materials.signal_mast(), "LampPosts%d" % track_index],
			[heads, lamp_material(), "LampHeads%d" % track_index]]:
		var stt: SurfaceTool = pair[0]
		stt.generate_normals()
		var mi := MeshInstance3D.new()
		mi.name = pair[2]
		mi.mesh = stt.commit()
		mi.material_override = pair[1]
		parent.add_child(mi)


## Light the stations for the time of day: lamp heads glow and the lights near
## `near` come on as it gets dark (`darkness` 0 by day, 1 at night). Dusk, not
## full night, is when station lighting switches on.
static func update_lights(near: Vector3, darkness: float) -> void:
	var on := clampf((darkness - 0.15) / 0.35, 0.0, 1.0)
	if _lamp_mat != null:
		_lamp_mat.emission_energy_multiplier = 3.0 * on
	for light in _lights:
		if not is_instance_valid(light):
			continue
		var close := light.global_position.distance_to(near) < 450.0
		light.visible = on > 0.0 and close
		light.light_energy = 2.2 * on


static func _build_name_board(track: TrackData, parent: Node3D,
		track_index: int, side: float, s: float, station_name: String) -> void:
	# Two flat boards on posts, angled to face along the platform rather than a
	# Label3D. Label3D's `pixel_size` is not honoured on the Compatibility
	# renderer, and the fallback scaled the station name to fill the sky - it
	# rendered as 40 m tall letters across the whole corridor. Geometry is
	# predictable on every renderer, so the board is geometry.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 2:
		var at_s := s + (float(k) - 0.5) * 14.0
		var c := track.position_on(track_index, at_s)
		var l := track.left_on(track_index, at_s)
		var t := track.tangent_on(track_index, at_s)
		var off := side * (EDGE_OFFSET + 1.2)
		var base := Vector3(c.x + l.x * off, c.y + PLATFORM_HEIGHT,
				c.z + l.z * off)
		# Post.
		TrackMesh._box_at(st, base + Vector3.UP * 1.35,
				Vector3(0.09, 2.7, 0.09), l, t)
		# Board: a wide, thin plate above the post, in the NMBS house blue.
		# It faces *across* the platform, as a real name board does - so the
		# width runs along the track (size.z) and the thin axis is the one
		# perpendicular to it. Built the other way round it was a plate facing
		# down the track, which is both wrong and permanently in its own shade.
		TrackMesh._box_at(st, base + Vector3.UP * 2.45,
				Vector3(0.06, 0.62, 2.20), l, t)
	var mi := MeshInstance3D.new()
	mi.name = "NameBoard_%s_%d" % [station_name, track_index]
	mi.mesh = st.commit()
	mi.material_override = Materials.station_sign()
	parent.add_child(mi)


static func _build_stop_marker(track: TrackData, parent: Node3D,
		track_index: int, side: float, s: float) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var c := track.position_on(track_index, s)
	var l := track.left_on(track_index, s)
	var t := track.tangent_on(track_index, s)
	var base := Vector3(c.x + l.x * side * (EDGE_OFFSET + 0.5),
			c.y + PLATFORM_HEIGHT, c.z + l.z * side * (EDGE_OFFSET + 0.5))
	# Post.
	TrackMesh._box_at(st, base + Vector3.UP * 1.1, Vector3(0.07, 2.2, 0.07), l, t)
	# Board, a flat plate facing the oncoming train.
	var bc := base + Vector3.UP * 2.1
	TrackMesh._box_at(st, bc, Vector3(0.9, 0.55, 0.05), l, t)
	var mi := MeshInstance3D.new()
	mi.name = "StopMarker%d" % track_index
	mi.mesh = st.commit()
	mi.material_override = Materials.platform_edge()
	parent.add_child(mi)
