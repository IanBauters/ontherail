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

const LAMP_RADIUS := 0.095
const HEAD_WIDTH := 0.62
const HEAD_HEIGHT := 1.02
const HEAD_THICKNESS := 0.16

## Lamp layout on the head, metres from its centre (x to the driver's right,
## y up). Two columns: yellow top-left and bottom-right, so double yellow shows
## as two yellows on the diagonal; red and green across the middle. ESTIMATED
## from photographs - correct it against a real head if it differs. Belgian
## "yellow" lamps read orange, which is what the hex is.
const LAMPS := [
	{"role": "y1", "hex": "#FF9A1A", "at": Vector2(-0.14, 0.32)},
	{"role": "red", "hex": "#E8141B", "at": Vector2(-0.14, 0.0)},
	{"role": "green", "hex": "#19D25A", "at": Vector2(0.14, 0.0)},
	{"role": "y2", "hex": "#FF9A1A", "at": Vector2(0.14, -0.32)},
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
	# its driver sees it - which, on double track, is the outer side, away
	# from the other line. An earlier version offset to the left of the
	# chainage direction regardless, and on this route that stood every signal
	# in the gap between the two tracks.
	var outer := track.outer_side(idx)
	var side := l * outer
	var base := c + side * SignalPlan.MAST_OFFSET
	# The head faces back down the line, towards the approaching driver.
	var toward := -t * float(dir)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var post_h := SignalPlan.MAST_HEIGHT
	# Mast: a galvanised tube on a concrete foot.
	TrackMesh._box_at(st, base + Vector3.UP * 0.25, Vector3(0.45, 0.5, 0.45), l, t)
	TrackMesh._box_at(st, base + Vector3.UP * post_h * 0.5,
			Vector3(0.14, post_h, 0.14), l, t)
	# A short bracket out towards the track, so the head sits nearer the
	# driver's line of sight than the mast.
	var head_x := base - side * 0.35
	TrackMesh._box_at(st, (base + head_x) * 0.5 + Vector3.UP * (post_h - 0.15),
			Vector3(0.45, 0.10, 0.10), l, t)
	var mast_mi := MeshInstance3D.new()
	mast_mi.name = "Signal_T%d_%d_Mast" % [idx, sig.index]
	mast_mi.mesh = st.commit()
	mast_mi.material_override = Materials.signal_mast()
	parent.add_child(mast_mi)

	# Head: black, with a white border.
	var head_c := head_x + Vector3.UP * (post_h + HEAD_HEIGHT * 0.5 - 0.15)
	var hs := SurfaceTool.new()
	hs.begin(Mesh.PRIMITIVE_TRIANGLES)
	TrackMesh._box_at(hs, head_c, Vector3(HEAD_WIDTH, HEAD_HEIGHT, HEAD_THICKNESS), l, t)
	var head_mi := MeshInstance3D.new()
	head_mi.name = "Signal_T%d_%d_Head" % [idx, sig.index]
	head_mi.mesh = hs.commit()
	head_mi.material_override = Materials.signal_post()
	parent.add_child(head_mi)
	var bs := SurfaceTool.new()
	bs.begin(Mesh.PRIMITIVE_TRIANGLES)
	TrackMesh._box_at(bs, head_c - toward * 0.012,
			Vector3(HEAD_WIDTH + 0.10, HEAD_HEIGHT + 0.10, HEAD_THICKNESS), l, t)
	var border := MeshInstance3D.new()
	border.mesh = bs.commit()
	border.material_override = Materials.signal_border()
	parent.add_child(border)

	# Lamps, in two columns. Right of the driver is -side.
	var across := -side
	for entry in LAMPS:
		var p: Vector2 = entry["at"]
		var centre := head_c + across * p.x + Vector3.UP * p.y \
				+ toward * (HEAD_THICKNESS * 0.5 + 0.01)
		# Hood over the lamp: a dark visor that keeps the sun off the lens.
		var hood := MeshInstance3D.new()
		var hb := BoxMesh.new()
		hb.size = Vector3(LAMP_RADIUS * 2.6, 0.025, 0.20)
		hood.mesh = hb
		hood.material_override = Materials.signal_post()
		parent.add_child(hood)
		hood.global_position = centre + Vector3.UP * (LAMP_RADIUS + 0.03) + toward * 0.09
		hood.look_at(hood.global_position + toward, Vector3.UP)
		# Lens: a flat disc facing the driver.
		var lamp := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = LAMP_RADIUS
		cyl.bottom_radius = LAMP_RADIUS
		cyl.height = 0.03
		cyl.radial_segments = 14
		lamp.mesh = cyl
		lamp.name = "Signal_T%d_%d_Lamp_%s" % [idx, sig.index, entry["role"]]
		parent.add_child(lamp)
		lamp.global_position = centre
		lamp.look_at(centre + toward, Vector3.UP)
		lamp.rotate_object_local(Vector3.RIGHT, PI * 0.5)
		_lamps.append({
			"node": lamp,
			"signal": sig.index,
			"hex": str(entry["hex"]),
			"role": str(entry["role"]),
		})

	# Identification plate under the head: white, black lettering.
	var plate_c := head_c + Vector3.UP * (-HEAD_HEIGHT * 0.5 - 0.24) \
			+ toward * (HEAD_THICKNESS * 0.5)
	var plate := MeshInstance3D.new()
	var pb := BoxMesh.new()
	pb.size = Vector3(0.56, 0.26, 0.02)
	plate.mesh = pb
	plate.material_override = Materials.signal_border()
	parent.add_child(plate)
	plate.global_position = plate_c
	plate.look_at(plate_c + toward, Vector3.UP)
	var lbl := Label3D.new()
	lbl.text = sig_name(sig, idx)
	lbl.font_size = 64
	lbl.pixel_size = 0.16 / 64.0
	lbl.modulate = Color(0.05, 0.05, 0.05)
	lbl.outline_size = 0
	lbl.shaded = false
	lbl.double_sided = false
	parent.add_child(lbl)
	lbl.global_position = plate_c + toward * 0.015
	# Label3D faces +Z; turn it to face the driver.
	lbl.look_at(lbl.global_position - toward, Vector3.UP)


## The plate text: B for an automatic block signal, then a number from its
## position, as Infrabel names them. Illustrative - the real names come from
## the signalling dataset, which is not in the open data.
static func sig_name(sig: SignalPlan.TrackSignal, idx: int) -> String:
	var n := int(round(sig.s / 100.0))
	return "B.%d%s" % [n, "" if idx == 0 else "B"]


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
			return role == "y1" or role == "y2"
		SignalPlan.Aspect.RED:
			return role == "red"
	return false
