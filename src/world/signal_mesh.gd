class_name SignalMesh
extends RefCounted
## Signal heads, the two balise groups per signal, and the lamp colours.
##
## The head is a Belgian-style main signal on a post: a black rectangular head
## with up to three lamp positions, mounted on the left of the track as the
## driver sees it. Each lamp is its own MeshInstance3D so the aspect can change
## without rebuilding geometry - which matters because the aspect changes every
## few seconds as trains move.
##
## The head faces the traffic that reads it. On the driving line that is the
## driver travelling with increasing chainage, so the lenses sit on the upstream
## face; on the opposing line the whole signal is turned round.
##
## Lamp colours are the real ones: green for clear, yellow for approach, and
## red. Two yellows are two lit yellow lamps, not a different colour.
##
## Balises are drawn as small pale slabs in the four-foot, so the driver can see
## where the protection actually is. A TBL1+-only group is two balises (VERIFIED
## N_TOTAL = 001), which is what is drawn.

const LAMP_RADIUS := 0.085

## The Belgian main signal, from Infrabel/NMBS "Basisprincipes van de
## seininrichting" (B-TR.2): a black main panel with a white border, shaped as
## a lamp column with an ear at the top on the track side, cut back
## diagonally underneath. Metres, x towards the track, y up, origin at the
## bottom-left of the column.
const PANEL_BOTTOM := 2.70
const PANEL_H := 1.62
const PANEL_OUTLINE := [
	Vector2(0.0, 0.0), Vector2(0.55, 0.0), Vector2(0.55, 0.78),
	Vector2(0.98, 1.16), Vector2(0.98, 1.62), Vector2(0.0, 1.62),
]

## Lamps on a normal-track signal (same document, aspect table): the column
## holds green at the top, then red, yellow and the white used for red+white;
## the second yellow sits in the ear. So:
##   green          G           double yellow   Y-ear + Y-low (diagonal)
##   red            R           green-yellow H  G + Y-ear
##   green-yellow V G + Y-low
## Belgian "yellow" lamps read orange, which is what the hex is.
const LAMPS := [
	{"role": "green", "hex": "#19D25A", "at": Vector2(0.275, 1.36)},
	{"role": "red", "hex": "#E8141B", "at": Vector2(0.275, 1.00)},
	{"role": "y_low", "hex": "#FF9A1A", "at": Vector2(0.275, 0.64)},
	{"role": "white", "hex": "#F4F1E8", "at": Vector2(0.275, 0.28)},
	{"role": "y_ear", "hex": "#FF9A1A", "at": Vector2(0.74, 1.36)},
]

var _lamps: Array = []       ## [{node, colour}]
var _plan: SignalPlan


func build(plan: SignalPlan, track: TrackData, parent: Node3D) -> void:
	_plan = plan
	for sig in plan.signals:
		_build_signal(sig, track, parent)
	_build_balises(track, parent)


func _build_signal(sig: SignalPlan.TrackSignal, track: TrackData, parent: Node3D) -> void:
	var s := sig.s
	var idx := _plan.track_index
	var dir := _plan.direction
	var c := track.position_on(idx, s)
	var l := track.left_on(idx, s)
	var t := track.tangent_on(idx, s)
	# Belgium runs on the left and puts its signals on the left of the line as
	# its driver sees it: on double track that is the outer side.
	var side := l * track.outer_side(idx)
	var base := c + side * SignalPlan.MAST_OFFSET
	var toward := (-t * float(dir)).normalized()    # towards the driver
	var across := (-side).normalized()               # driver's right: towards the track

	# Mast: a galvanised tube on a concrete foot, up to the top of the panel.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top := PANEL_BOTTOM + PANEL_H + 0.25
	TrackMesh._box_at(st, base + Vector3.UP * 0.25, Vector3(0.45, 0.5, 0.45), l, t)
	TrackMesh._box_at(st, base + Vector3.UP * top * 0.5, Vector3(0.14, top, 0.14), l, t)
	var mast := MeshInstance3D.new()
	mast.name = "Signal_T%d_%d_Mast" % [idx, sig.index]
	mast.mesh = st.commit()
	mast.material_override = Materials.signal_mast()
	parent.add_child(mast)

	# The panel is drawn in its own plane: x towards the track, y up, z towards
	# the driver, origin at the bottom-left of the lamp column, mounted just in
	# front of the mast.
	var origin := base + across * 0.10 + Vector3.UP * PANEL_BOTTOM + toward * 0.10
	var frame := Transform3D(Basis(across, Vector3.UP, toward), origin)

	# Black main panel with a white border, the Belgian shape: a lamp column
	# with an ear at the top on the track side, cut back diagonally beneath.
	var outline := PackedVector2Array(PANEL_OUTLINE)
	parent.add_child(_slab(frame, outline, 0.0, 0.10, Materials.signal_post(), "Panel"))
	var border := Geometry2D.offset_polygon(outline, 0.055)
	if not border.is_empty():
		# White rim at the front only; the back of the signal is black.
		parent.add_child(_slab(frame, border[0], 0.07, 0.025, Materials.signal_border(), "Border"))
		parent.add_child(_slab(frame, border[0], 0.0, 0.07, Materials.signal_post(), "Back"))
	# Supplementary panel below, for the speed figure (unlit here).
	var lower := PackedVector2Array([Vector2(0.03, -0.62), Vector2(0.52, -0.62),
			Vector2(0.52, -0.08), Vector2(0.03, -0.08)])
	parent.add_child(_slab(frame, lower, 0.0, 0.08, Materials.signal_post(), "Lower"))

	# Lamps, with a short hood over each.
	for entry in LAMPS:
		var p: Vector2 = entry["at"]
		var centre := frame * Vector3(p.x, p.y, 0.11)
		var hood := MeshInstance3D.new()
		var hb := BoxMesh.new()
		hb.size = Vector3(LAMP_RADIUS * 2.5, 0.022, 0.16)
		hood.mesh = hb
		hood.material_override = Materials.signal_post()
		parent.add_child(hood)
		hood.global_transform = Transform3D(frame.basis,
				frame * Vector3(p.x, p.y + LAMP_RADIUS + 0.03, 0.18))
		var lamp := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = LAMP_RADIUS
		cyl.bottom_radius = LAMP_RADIUS
		cyl.height = 0.025
		cyl.radial_segments = 16
		lamp.mesh = cyl
		lamp.name = "Signal_T%d_%d_Lamp_%s" % [idx, sig.index, entry["role"]]
		parent.add_child(lamp)
		# Cylinder axis is Y; turn it to face the driver.
		lamp.global_transform = Transform3D(
				frame.basis * Basis(Vector3.RIGHT, PI * 0.5), centre)
		_lamps.append({
			"node": lamp,
			"signal": sig.index,
			"hex": str(entry["hex"]),
			"role": str(entry["role"]),
		})

	# Identification plate on the mast below: white, black lettering.
	var plate_c := frame * Vector3(0.20, -0.95, 0.06)
	var plate := MeshInstance3D.new()
	var pb := BoxMesh.new()
	pb.size = Vector3(0.50, 0.24, 0.02)
	plate.mesh = pb
	plate.material_override = Materials.signal_border()
	parent.add_child(plate)
	plate.global_transform = Transform3D(frame.basis, plate_c)
	var lbl := Label3D.new()
	lbl.text = sig_name(sig, idx)
	lbl.font_size = 64
	lbl.pixel_size = 0.15 / 64.0
	lbl.modulate = Color(0.08, 0.08, 0.08)
	lbl.outline_size = 0
	lbl.shaded = false
	lbl.double_sided = false
	parent.add_child(lbl)
	lbl.global_transform = Transform3D(frame.basis, plate_c + toward * 0.015)


## A flat polygon (in the panel's x/y plane) given thickness along +z.
static func _slab(frame: Transform3D, poly: PackedVector2Array, z0: float,
		depth: float, mat: Material, label: String) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var n := poly.size()
	var tris := Geometry2D.triangulate_polygon(poly)
	var zf := z0 + depth
	var normal_f := frame.basis.z
	for k in range(0, tris.size(), 3):
		var a := frame * Vector3(poly[tris[k]].x, poly[tris[k]].y, zf)
		var b := frame * Vector3(poly[tris[k + 1]].x, poly[tris[k + 1]].y, zf)
		var c := frame * Vector3(poly[tris[k + 2]].x, poly[tris[k + 2]].y, zf)
		_tri_out(st, a, b, c, normal_f)
		var a2 := frame * Vector3(poly[tris[k]].x, poly[tris[k]].y, z0)
		var b2 := frame * Vector3(poly[tris[k + 1]].x, poly[tris[k + 1]].y, z0)
		var c2 := frame * Vector3(poly[tris[k + 2]].x, poly[tris[k + 2]].y, z0)
		_tri_out(st, a2, b2, c2, -normal_f)
	var centroid := Vector2.ZERO
	for p in poly:
		centroid += p
	centroid /= float(n)
	for i in n:
		var p := poly[i]
		var q := poly[(i + 1) % n]
		var mid := (p + q) * 0.5
		var out2 := Vector2(q.y - p.y, p.x - q.x)
		if out2.dot(mid - centroid) < 0.0:
			out2 = -out2
		var out3 := frame.basis * Vector3(out2.x, out2.y, 0.0)
		var p0 := frame * Vector3(p.x, p.y, z0)
		var p1 := frame * Vector3(q.x, q.y, z0)
		var p2 := frame * Vector3(q.x, q.y, zf)
		var p3 := frame * Vector3(p.x, p.y, zf)
		_tri_out(st, p0, p1, p2, out3)
		_tri_out(st, p0, p2, p3, out3)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "Signal_" + label
	mi.mesh = st.commit()
	mi.material_override = mat
	return mi


static func _tri_out(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3,
		out: Vector3) -> void:
	if (-(b - a).cross(c - a)).dot(out) < 0.0:
		var tmp := b
		b = c
		c = tmp
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)


## The plate text, in the style of the real plates ("K7.30"): a letter and the
## signal's position. Illustrative - real names are not in the open data.
static func sig_name(sig: SignalPlan.TrackSignal, idx: int) -> String:
	var km := sig.s / 1000.0
	return "%s%d.%02d" % ["B" if idx == 0 else "BX", int(km), int(fposmod(km * 100.0, 100.0))]


func _build_balises(track: TrackData, parent: Node3D) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var idx := _plan.track_index
	for group in _plan.balise_groups():
		var gs := float(group["s"])
		# Two balises, 1.5 m apart along the track, centred in the four-foot.
		for k in SignalPlan.BALISES_PER_GROUP:
			var bs := gs + (float(k) - 0.5) * 1.5
			if bs < 0.0 or bs > track.length:
				continue
			var c := track.position_on(idx, bs)
			var l := track.left_on(idx, bs)
			var t := track.tangent_on(idx, bs)
			var centre := c + Vector3.UP * 0.06
			TrackMesh._box_at(st, centre, Vector3(0.20, 0.10, 0.34), l, t)
	var mi := MeshInstance3D.new()
	mi.name = "Balises_T%d" % idx
	mi.mesh = st.commit()
	mi.material_override = Materials.canopy()
	parent.add_child(mi)


## Show the current aspect on every head. Called when the plan changes.
##
## A dark lens is rendered as a dark material rather than hidden, because a
## signal with its unlit lamps invisible reads as a bare post.
func update_aspects() -> void:
	if _plan == null:
		return
	for entry in _lamps:
		var node: MeshInstance3D = entry["node"]
		var sig_index: int = entry["signal"]
		if sig_index < 0 or sig_index >= _plan.signals.size():
			continue
		var aspect: int = _plan.signals[sig_index].aspect
		var hex: String = entry["hex"]
		var lit := _is_lit(aspect, str(entry["role"]))
		node.material_override = Materials.signal_lamp(hex) if lit \
				else Materials.signal_lamp_off()


## Which of the three lamps are lit for an aspect.
##
##   CLEAR          green
##   DOUBLE_YELLOW  both yellows are on one lamp position in reality; here the
##                  single yellow lamp is lit, which is the honest simplification
##                  given one lamp per colour. Documented in 04-assumptions.
##   APPROACH       yellow
##   RED            red
static func _is_lit(aspect: int, role: String) -> bool:
	match aspect:
		SignalPlan.Aspect.CLEAR:
			return role == "green"
		SignalPlan.Aspect.DOUBLE_YELLOW, SignalPlan.Aspect.APPROACH:
			# Two yellows, ear and low, on the diagonal.
			return role == "y_ear" or role == "y_low"
		SignalPlan.Aspect.RED:
			return role == "red"
	return false
