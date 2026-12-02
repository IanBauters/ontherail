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
## Platform width (the name is historical: it is the full width), m.
const PLATFORM_HALF_WIDTH := 4.0
const PLATFORM_HEIGHT := 0.76
const EDGE_OFFSET := 1.70
const EDGE_STRIP := 0.30
const PLATFORM_DEPTH := 1.2       # how far the slab runs below rail level

const CANOPY_LENGTH := 80.0
const CANOPY_HEIGHT := 4.4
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
			# Walls face away from the platform's own middle, so the track-side
			# wall faces the track. (Facing away from the track centre, as it
			# once did, culled that wall and left a see-through gap under the
			# edge.)
			var centre: Vector3 = (prev["tin"] + prev["tout"] + row["tin"] + row["tout"]) * 0.25 \
					- Vector3.UP * (PLATFORM_HEIGHT * 0.5)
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

	_build_safety_line(track, parent, track_index, side, s0, s1)
	_build_cess_fill(track, parent, track_index, side, s0, s1)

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
	_build_furniture(track, parent, track_index, side, s0, s1, station_name)
	_build_fence(track, parent, track_index, side, s0, s1)


## The canopy, after the NMBS standard shelters on lines like this: a row of
## steel columns down the platform, a roof cantilevered both ways and tipped
## slightly towards the back, a white fascia with the blue band along the track
## side, and strip lights underneath.
static func _build_canopy(track: TrackData, parent: Node3D, track_index: int,
		side: float, s0: float, s1: float) -> void:
	var steel := SurfaceTool.new()
	steel.begin(Mesh.PRIMITIVE_TRIANGLES)
	var roof := SurfaceTool.new()
	roof.begin(Mesh.PRIMITIVE_TRIANGLES)
	var fascia := SurfaceTool.new()
	fascia.begin(Mesh.PRIMITIVE_TRIANGLES)
	var band := SurfaceTool.new()
	band.begin(Mesh.PRIMITIVE_TRIANGLES)
	var strips := SurfaceTool.new()
	strips.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mid := (s0 + s1) * 0.5
	var cs0 := maxf(s0 + 4.0, mid - CANOPY_LENGTH * 0.5)
	var cs1 := minf(s1 - 4.0, mid + CANOPY_LENGTH * 0.5)
	var col_off := EDGE_OFFSET + PLATFORM_HALF_WIDTH * 0.62
	var in_off := EDGE_OFFSET + 0.55          # clear of the train's kinematic envelope
	var out_off := EDGE_OFFSET + PLATFORM_HALF_WIDTH - 0.15
	var step := 4.0
	var s := cs0
	var prev := {}
	while s <= cs1 + 0.01:
		var c := track.position_on(track_index, s)
		var l := track.left_on(track_index, s) * side
		var y := c.y + CANOPY_HEIGHT
		var tip := 0.25   # track edge higher than the back
		var row := {
			"ia": c + l * in_off + Vector3.UP * (y - c.y + tip + 0.12),
			"oa": c + l * out_off + Vector3.UP * (y - c.y + 0.12),
			"ib": c + l * in_off + Vector3.UP * (y - c.y + tip - 0.12),
			"ob": c + l * out_off + Vector3.UP * (y - c.y - 0.12),
			"if": c + l * in_off + Vector3.UP * (y - c.y + tip - 0.42),
			"of": c + l * out_off + Vector3.UP * (y - c.y - 0.30),
			"centre": c + l * col_off + Vector3.UP * (y - c.y),
		}
		if not prev.is_empty():
			var ctr: Vector3 = (prev["centre"] + row["centre"]) * 0.5
			TrackMesh._quad_up(roof, prev["ia"], prev["oa"], row["oa"], row["ia"])
			TrackMesh._quad_outward(roof, prev["ib"], prev["ob"], row["ob"], row["ib"],
					ctr + Vector3.UP * 3.0)
			# Fascia on the track side, deeper, with the blue band in it.
			TrackMesh._quad_outward(fascia, prev["ia"], prev["if"], row["if"], row["ia"], ctr)
			var b0: Vector3 = prev["ia"].lerp(prev["if"], 0.55) + (prev["ia"] - ctr).normalized() * 0.01
			var b1: Vector3 = prev["ia"].lerp(prev["if"], 0.8) + (prev["ia"] - ctr).normalized() * 0.01
			var b2: Vector3 = row["ia"].lerp(row["if"], 0.8) + (row["ia"] - ctr).normalized() * 0.01
			var b3: Vector3 = row["ia"].lerp(row["if"], 0.55) + (row["ia"] - ctr).normalized() * 0.01
			TrackMesh._quad_outward(band, b0, b1, b2, b3, ctr)
			TrackMesh._quad_outward(fascia, prev["oa"], prev["of"], row["of"], row["oa"], ctr)
		prev = row
		s += step
	# Columns with a knee brace each way, and a light strip between columns.
	var ps := cs0 + 3.0
	while ps <= cs1 - 2.0:
		var c := track.position_on(track_index, ps)
		var l := track.left_on(track_index, ps)
		var t := track.tangent_on(track_index, ps)
		var base := c + l * side * col_off + Vector3.UP * PLATFORM_HEIGHT
		var h := CANOPY_HEIGHT - PLATFORM_HEIGHT - 0.1
		TrackMesh._box_at(steel, base + Vector3.UP * h * 0.5, Vector3(0.22, h, 0.22), l, t)
		TrackMesh._box_at(steel, base + Vector3.UP * 0.05, Vector3(0.36, 0.1, 0.36), l, t)
		# Cross beam under the roof.
		var beam_mid := c + l * side * ((in_off + out_off) * 0.5) + Vector3.UP * (CANOPY_HEIGHT - 0.2)
		TrackMesh._box_at(steel, beam_mid, Vector3(out_off - in_off, 0.22, 0.14), l, t)
		ps += POST_SPACING
	var ls := cs0 + 6.0
	while ls <= cs1 - 4.0:
		var c := track.position_on(track_index, ls)
		var l := track.left_on(track_index, ls)
		var t := track.tangent_on(track_index, ls)
		var p := c + l * side * (in_off + 1.0) + Vector3.UP * (CANOPY_HEIGHT - 0.12)
		TrackMesh._box_at(strips, p, Vector3(0.18, 0.05, 1.6), l, t)
		ls += 6.0

	_add_mesh(parent, "CanopySteel%d" % track_index, steel, _steel())
	_add_mesh(parent, "CanopyRoof%d" % track_index, roof, Materials.canopy())
	_add_mesh(parent, "CanopyFascia%d" % track_index, fascia, _paint("fascia", Color(0.93, 0.93, 0.92)))
	_add_mesh(parent, "CanopyBand%d" % track_index, band, Materials.station_sign())
	_add_mesh(parent, "CanopyLights%d" % track_index, strips, lamp_material())


static func _add_mesh(parent: Node3D, node_name: String, st: SurfaceTool, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = st.commit()
	mi.material_override = mat
	parent.add_child(mi)


static var _mats := {}

static func _paint(key: String, c: Color, rough := 0.7) -> StandardMaterial3D:
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = rough
		_mats[key] = m
	return _mats[key]


static func _steel() -> StandardMaterial3D:
	return _paint("steel", Color(0.22, 0.24, 0.27), 0.55)


## Ballast right up to the platform wall, as at a real station. Without it the
## gap between the outer rail and the wall shows the field below.
static func _build_cess_fill(track: TrackData, parent: Node3D, track_index: int,
		side: float, s0: float, s1: float) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var a_off := side * 1.0
	var b_off := side * (EDGE_OFFSET + 0.02)
	var s := s0 - 3.0
	var prev := {}
	while s <= s1 + 3.01:
		var c := track.position_on(track_index, s)
		var l := track.left_on(track_index, s)
		var pa := c + l * a_off
		var pb := c + l * b_off
		# Above the corridor ground wherever that is higher, or it hides us.
		var rc := track.position_at(s)
		var rl := track.left_at(s)
		var ga := TrackMesh.ground_y_at(rc.y, (pa - rc).dot(rl)) + 0.04
		var gb := TrackMesh.ground_y_at(rc.y, (pb - rc).dot(rl)) + 0.04
		pa.y = maxf(c.y - 0.22, ga)
		pb.y = maxf(c.y - 0.30, gb)
		var row := {"a": pa, "b": pb}
		if not prev.is_empty():
			TrackMesh._quad_up(st, prev["a"], prev["b"], row["b"], row["a"])
		prev = row
		s += 3.0
	_add_mesh(parent, "CessFill%d" % track_index, st, Materials.ballast())


## The white line a metre back from the edge that passengers wait behind.
static func _build_safety_line(track: TrackData, parent: Node3D, track_index: int,
		side: float, s0: float, s1: float) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var a_off := side * (EDGE_OFFSET + 0.95)
	var b_off := side * (EDGE_OFFSET + 1.05)
	var s := s0
	var prev := {}
	while s <= s1 + 0.01:
		var c := track.position_on(track_index, s)
		var l := track.left_on(track_index, s)
		var y := PLATFORM_HEIGHT + 0.006
		var row := {"a": c + l * a_off + Vector3.UP * y, "b": c + l * b_off + Vector3.UP * y}
		if not prev.is_empty():
			TrackMesh._quad_up(st, prev["a"], prev["b"], row["b"], row["a"])
		prev = row
		s += 4.0
	_add_mesh(parent, "SafetyLine%d" % track_index, st, _paint("white_line", Color(0.92, 0.92, 0.90), 0.9))


## Benches and bins under the canopy, glass shelters beyond it, and an LED
## departure board hanging from the canopy at its middle.
static func _build_furniture(track: TrackData, parent: Node3D, track_index: int,
		side: float, s0: float, s1: float, station_name: String) -> void:
	var steel := SurfaceTool.new()
	steel.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wood := SurfaceTool.new()
	wood.begin(Mesh.PRIMITIVE_TRIANGLES)
	var glass := SurfaceTool.new()
	glass.begin(Mesh.PRIMITIVE_TRIANGLES)
	var dark := SurfaceTool.new()
	dark.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mid := (s0 + s1) * 0.5
	var cs0 := maxf(s0 + 4.0, mid - CANOPY_LENGTH * 0.5)
	var cs1 := minf(s1 - 4.0, mid + CANOPY_LENGTH * 0.5)
	var back := EDGE_OFFSET + PLATFORM_HALF_WIDTH - 0.75

	# Benches facing the track, with a bin beside every other one.
	var bs := cs0 + 9.0
	var k := 0
	while bs < cs1 - 4.0:
		var f := _frame(track, track_index, side, bs, back)
		_bench(steel, wood, f)
		if k % 2 == 0:
			var fb := _frame(track, track_index, side, bs + 1.6, back)
			TrackMesh._box_at(dark, fb["p"] + Vector3.UP * 0.45, Vector3(0.4, 0.9, 0.4), fb["l"], fb["t"])
		bs += POST_SPACING
		k += 1

	# Glass shelters out on the open platform, one each end.
	for ss in [s0 + (cs0 - s0) * 0.5, cs1 + (s1 - cs1) * 0.5]:
		if absf(ss - mid) < CANOPY_LENGTH * 0.5 + 4.0:
			continue
		var f := _frame(track, track_index, side, ss, back - 0.3)
		_shelter(steel, glass, wood, f)

	_add_mesh(parent, "Benches%d" % track_index, steel, _steel())
	_add_mesh(parent, "BenchWood%d" % track_index, wood, _paint("wood", Color(0.45, 0.32, 0.20), 0.8))
	_add_mesh(parent, "Bins%d" % track_index, dark, _paint("bin", Color(0.16, 0.18, 0.20), 0.6))
	var gm := _paint("glass", Color(0.75, 0.85, 0.90, 0.28), 0.08)
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.cull_mode = BaseMaterial3D.CULL_DISABLED
	_add_mesh(parent, "ShelterGlass%d" % track_index, glass, gm)

	# Departure board: a black LED panel hung under the canopy at mid-platform,
	# readable from the platform edge, orange figures.
	var fd := _frame(track, track_index, side, mid + 2.0, EDGE_OFFSET + PLATFORM_HALF_WIDTH * 0.45)
	var board := SurfaceTool.new()
	board.begin(Mesh.PRIMITIVE_TRIANGLES)
	var by := CANOPY_HEIGHT - 0.95
	TrackMesh._box_at(board, fd["p"] + Vector3.UP * (by - PLATFORM_HEIGHT), Vector3(0.14, 0.55, 2.3), fd["l"], fd["t"])
	TrackMesh._box_at(board, fd["p"] + Vector3.UP * (by - PLATFORM_HEIGHT + 0.6), Vector3(0.04, 0.65, 0.04), fd["l"], fd["t"])
	_add_mesh(parent, "DepartureBoard%d" % track_index, board, _paint("led_box", Color(0.05, 0.05, 0.06), 0.5))
	var towards := "Gent-Sint-Pieters" if track_index == 0 else "Kortrijk"
	for face in [1.0, -1.0]:
		var lbl := Label3D.new()
		lbl.text = "IC  %s" % towards
		lbl.font_size = 48
		lbl.pixel_size = 0.0045
		lbl.modulate = Color(1.0, 0.62, 0.12)
		lbl.outline_size = 0
		lbl.shaded = false
		lbl.double_sided = false
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var l: Vector3 = fd["l"]
		var t: Vector3 = fd["t"]
		var n: Vector3 = l * side * face   # faces towards / away from the track
		var basis := Basis(t * -face * side, Vector3.UP, n)
		lbl.transform = Transform3D(basis, fd["p"] + Vector3.UP * (by - PLATFORM_HEIGHT) + n * 0.075)
		parent.add_child(lbl)


## Position and axes on a platform: track sample at s, `off` metres out.
static func _frame(track: TrackData, idx: int, side: float, s: float, off: float) -> Dictionary:
	var c := track.position_on(idx, s)
	var l := track.left_on(idx, s)
	return {"p": c + l * side * off + Vector3.UP * PLATFORM_HEIGHT, "l": l,
			"t": track.tangent_on(idx, s), "side": side}


static func _bench(steel: SurfaceTool, wood: SurfaceTool, f: Dictionary) -> void:
	var p: Vector3 = f["p"]
	var l: Vector3 = f["l"]
	var t: Vector3 = f["t"]
	var sd: float = f["side"]
	for e in [-0.75, 0.75]:
		TrackMesh._box_at(steel, p + t * e + Vector3.UP * 0.22, Vector3(0.45, 0.44, 0.06), l, t)
	TrackMesh._box_at(wood, p + Vector3.UP * 0.45, Vector3(0.42, 0.05, 1.8), l, t)
	TrackMesh._box_at(wood, p + l * sd * 0.22 + Vector3.UP * 0.72, Vector3(0.05, 0.36, 1.8), l, t)


static func _shelter(steel: SurfaceTool, glass: SurfaceTool, wood: SurfaceTool, f: Dictionary) -> void:
	var p: Vector3 = f["p"]
	var l: Vector3 = f["l"]
	var t: Vector3 = f["t"]
	var sd: float = f["side"]
	var w := 4.0
	var d := 1.5
	var h := 2.5
	# Corner posts and roof.
	for a in [-w * 0.5, w * 0.5]:
		for b in [-d * 0.5, d * 0.5]:
			TrackMesh._box_at(steel, p + t * a + l * sd * b + Vector3.UP * h * 0.5,
					Vector3(0.07, h, 0.07), l, t)
	TrackMesh._box_at(steel, p + Vector3.UP * (h + 0.05), Vector3(d + 0.3, 0.1, w + 0.3), l, t)
	# Glass back and ends.
	TrackMesh._box_at(glass, p + l * sd * (d * 0.5) + Vector3.UP * (h * 0.5 + 0.05),
			Vector3(0.02, h - 0.2, w - 0.1), l, t)
	for a in [-w * 0.5, w * 0.5]:
		TrackMesh._box_at(glass, p + t * a + Vector3.UP * (h * 0.5 + 0.05),
				Vector3(d - 0.1, h - 0.2, 0.02), l, t)
	TrackMesh._box_at(wood, p + l * sd * 0.4 + Vector3.UP * 0.45, Vector3(0.4, 0.05, w - 0.6), l, t)


## A steel palisade along the back of the platform: posts, two rails and
## close vertical pales, dark grey-green. Not where the platform is an island.
static func _build_fence(track: TrackData, parent: Node3D, track_index: int,
		side: float, s0: float, s1: float) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var off := EDGE_OFFSET + PLATFORM_HALF_WIDTH - 0.08
	var h := 1.6
	var s := s0 + 2.0
	while s < s1 - 2.0:
		var c := track.position_on(track_index, s)
		var base_off := (c - track.position_at(s)).dot(track.left_at(s))
		if SideTracks.nearest_offset(s, side, 18.0 + absf(base_off)) != INF:
			s += 2.5
			continue
		var f := _frame(track, track_index, side, s, off)
		var p: Vector3 = f["p"]
		var l: Vector3 = f["l"]
		var t: Vector3 = f["t"]
		TrackMesh._box_at(st, p + Vector3.UP * h * 0.5, Vector3(0.08, h, 0.08), l, t)
		TrackMesh._box_at(st, p + t * 1.25 + Vector3.UP * 0.3, Vector3(0.05, 0.05, 2.5), l, t)
		TrackMesh._box_at(st, p + t * 1.25 + Vector3.UP * (h - 0.2), Vector3(0.05, 0.05, 2.5), l, t)
		for i in 12:
			var a := 0.1 + float(i) * 0.2
			TrackMesh._box_at(st, p + t * a + l * side * 0.03 + Vector3.UP * h * 0.5,
					Vector3(0.02, h, 0.05), l, t)
		s += 2.5
	_add_mesh(parent, "Fence%d" % track_index, st, _paint("fence", Color(0.18, 0.24, 0.22), 0.7))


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
	var mid := (s0 + s1) * 0.5
	while ps <= s1 - 4.0:
		var c := track.position_on(track_index, ps)
		var l := track.left_on(track_index, ps)
		var t := track.tangent_on(track_index, ps)
		var base := c + l * off + Vector3.UP * PLATFORM_HEIGHT
		# Under the canopy its own strip lights do the job: no post through
		# the roof. The light itself is still placed below.
		var covered := absf(ps - mid) < CANOPY_LENGTH * 0.5 - 2.0
		var h := LAMP_HEIGHT - PLATFORM_HEIGHT
		var arm_end := base - l * side * 0.9 + Vector3.UP * h
		if not covered:
			TrackMesh._box_at(posts, base + Vector3.UP * h * 0.5, Vector3(0.10, h, 0.10), l, t)
			# Arm out over the platform edge, and the lamp head on it.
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
