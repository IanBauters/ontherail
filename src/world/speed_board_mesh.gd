class_name SpeedBoardMesh
extends RefCounted
## The fixed speed boards beside the line (HLT II.A.7, B-TR.2 section 4).
##
## Placed on the same side as the signals - the outer side on double track,
## which in Belgium is the driver's left - low enough to be caught by the
## headlights, as the rules ask. Figures are in tens of km/h: "9" is 90.
##
## All boards of one line share a handful of merged meshes, one per colour, so
## a line full of boards costs a few draw calls rather than hundreds; only the
## figures are separate nodes.

const BOARD_OFFSET := 2.75       ## from the track centre, m
const BOARD_Y := 2.05            ## board centre above the rail, m
const TRI_SIDE := 0.95           ## side of a speed triangle, m
const SQUARE := 0.66             ## side of an origin board, m
const SIGNAL_CLEARANCE := 12.0   ## keep this far from a signal mast, m

const COLOURS := {
	"yellow": Color(1.0, 0.84, 0.0),
	"green": Color(0.0, 0.52, 0.25),
	"white": Color(0.96, 0.96, 0.94),
	"black": Color(0.04, 0.04, 0.04),
}

static var _materials := {}


## Build the boards for one running line. Returns the boards placed, for tests.
static func build(signage: SpeedSignage, track: TrackData, plan: SignalPlan,
		parent: Node3D) -> Array:
	var idx := plan.track_index
	var dir := plan.direction
	var boards := signage.boards(dir, track.length)
	var tools := {}
	for key in ["grey", "yellow", "green", "white", "black"]:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		tools[key] = st
	var root := Node3D.new()
	root.name = "SpeedBoards_T%d" % idx
	parent.add_child(root)

	for b in boards:
		var s := float(b["s"])
		# Not inside a signal: step back towards the oncoming train.
		for sig in plan.signals:
			if absf(sig.s - s) < SIGNAL_CLEARANCE:
				s -= float(dir) * (SIGNAL_CLEARANCE + 2.0)
				break
		s = clampf(s, 5.0, track.length - 5.0)
		b["placed_s"] = s
		_build_board(b, s, idx, dir, track, tools, root)

	for key in tools:
		var st: SurfaceTool = tools[key]
		st.generate_normals()
		var mi := MeshInstance3D.new()
		mi.name = "SpeedBoards_%s" % key
		mi.mesh = st.commit()
		mi.material_override = Materials.signal_mast() if key == "grey" else _material(key)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if key != "grey" \
				else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		root.add_child(mi)
	return boards


static func _build_board(b: Dictionary, s: float, idx: int, dir: int,
		track: TrackData, tools: Dictionary, root: Node3D) -> void:
	var c := track.position_on(idx, s)
	var l := track.left_on(idx, s)
	var t := track.tangent_on(idx, s)
	var side := l * track.outer_side(idx)
	var base := c + side * BOARD_OFFSET
	var toward := (-t * float(dir)).normalized()
	var across := (-side).normalized()
	var frame := Transform3D(Basis(across, Vector3.UP, toward),
			base + Vector3.UP * BOARD_Y + toward * 0.06)

	# Post and foot, behind the board.
	var grey: SurfaceTool = tools["grey"]
	TrackMesh._box_at(grey, base + Vector3.UP * 0.15, Vector3(0.32, 0.3, 0.32), l, t)
	TrackMesh._box_at(grey, base + Vector3.UP * BOARD_Y * 0.5,
			Vector3(0.076, BOARD_Y, 0.076), l, t)

	var kind := str(b["kind"])
	var kmh := int(b["kmh"])
	var figure := str(kmh / 10)
	var h := TRI_SIDE * 0.8660254
	var down := PackedVector2Array([Vector2(-TRI_SIDE * 0.5, h / 3.0),
			Vector2(TRI_SIDE * 0.5, h / 3.0), Vector2(0.0, -2.0 * h / 3.0)])
	var up := PackedVector2Array([Vector2(-TRI_SIDE * 0.5, -h / 3.0),
			Vector2(TRI_SIDE * 0.5, -h / 3.0), Vector2(0.0, 2.0 * h / 3.0)])
	match kind:
		"announce":
			_back(grey, frame, down)
			_layer(tools["black"], frame, down, 0.010)
			_layer(tools["yellow"], frame, _inset(down, 0.035), 0.012)
			_figure(root, frame, figure, Vector2(0.0, 0.035), 0.30, COLOURS["black"])
		"end":
			_back(grey, frame, down)
			_layer(tools["green"], frame, down, 0.010)
			_layer(tools["yellow"], frame, _inset(down, 0.10), 0.012)
			_figure(root, frame, figure, Vector2(0.0, 0.035), 0.26, COLOURS["black"])
		"reference":
			_back(grey, frame, up)
			_layer(tools["green"], frame, up, 0.010)
			var fh := 0.26 if figure.length() > 1 else 0.30
			_figure(root, frame, figure, Vector2(0.0, -0.075), fh, COLOURS["white"])
		_:  # origin
			var sq := PackedVector2Array([Vector2(-SQUARE * 0.5, -SQUARE * 0.5),
					Vector2(SQUARE * 0.5, -SQUARE * 0.5), Vector2(SQUARE * 0.5, SQUARE * 0.5),
					Vector2(-SQUARE * 0.5, SQUARE * 0.5)])
			_back(grey, frame, sq)
			_layer(tools["black"], frame, sq, 0.010)
			_layer(tools["white"], frame, _inset(sq, 0.035), 0.012)
			_layer(tools["black"], frame, _circle(0.25), 0.014)
			_layer(tools["white"], frame, _circle(0.212), 0.016)
			var oh := 0.22 if figure.length() > 1 else 0.27
			_figure(root, frame, figure, Vector2(0.0, 0.0), oh, COLOURS["black"])


static func _inset(poly: PackedVector2Array, by: float) -> PackedVector2Array:
	var r := Geometry2D.offset_polygon(poly, -by)
	return r[0] if not r.is_empty() else poly


static func _circle(r: float) -> PackedVector2Array:
	var p := PackedVector2Array()
	for i in 40:
		var a := TAU * float(i) / 40.0
		p.append(Vector2(cos(a), sin(a)) * r)
	return p


## A flat face in the board plane at depth z, facing the driver.
static func _layer(st: SurfaceTool, frame: Transform3D, poly: PackedVector2Array,
		z: float) -> void:
	var tris := Geometry2D.triangulate_polygon(poly)
	for k in range(0, tris.size(), 3):
		SignalMesh._tri_out(st,
				frame * Vector3(poly[tris[k]].x, poly[tris[k]].y, z),
				frame * Vector3(poly[tris[k + 1]].x, poly[tris[k + 1]].y, z),
				frame * Vector3(poly[tris[k + 2]].x, poly[tris[k + 2]].y, z),
				frame.basis.z)


## The plain metal back of a board, seen by trains on the other line.
static func _back(st: SurfaceTool, frame: Transform3D, poly: PackedVector2Array) -> void:
	var tris := Geometry2D.triangulate_polygon(poly)
	for k in range(0, tris.size(), 3):
		SignalMesh._tri_out(st,
				frame * Vector3(poly[tris[k]].x, poly[tris[k]].y, 0.0),
				frame * Vector3(poly[tris[k + 1]].x, poly[tris[k + 1]].y, 0.0),
				frame * Vector3(poly[tris[k + 2]].x, poly[tris[k + 2]].y, 0.0),
				-frame.basis.z)


static func _figure(root: Node3D, frame: Transform3D, text: String, at: Vector2,
		height: float, colour: Color) -> void:
	var lbl := Label3D.new()
	lbl.text = text
	lbl.font_size = 96
	# The default font's figures are about 0.72 of the font size tall.
	lbl.pixel_size = height / (96.0 * 0.72)
	lbl.modulate = colour
	lbl.outline_modulate = colour
	lbl.outline_size = 10         # heavier strokes, like the board lettering
	lbl.shaded = true
	lbl.double_sided = false
	lbl.alpha_cut = Label3D.ALPHA_CUT_DISCARD
	lbl.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	root.add_child(lbl)
	lbl.global_transform = Transform3D(frame.basis, frame * Vector3(at.x, at.y, 0.02))


## Board paint: retroreflective sheeting, so a touch of its own light keeps the
## figures readable in poor light the way headlights make the real ones glow.
static func _material(key: String) -> Material:
	if not _materials.has(key):
		var m := StandardMaterial3D.new()
		var c: Color = COLOURS[key]
		m.albedo_color = c
		m.roughness = 0.45
		if key != "black":
			m.emission_enabled = true
			m.emission = c
			m.emission_energy_multiplier = 0.12
		_materials[key] = m
	return _materials[key]
