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

const LAMP_RADIUS := 0.115
const HEAD_WIDTH := 0.52
const HEAD_HEIGHT := 1.30
const HEAD_THICKNESS := 0.20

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
	# A signal stands on the left of its own line as that line's driver sees it.
	# On the opposing line "left" is the other side, so the offset flips.
	var base := c + l * SignalPlan.MAST_OFFSET * float(dir)

	# Post.
	var post_st := SurfaceTool.new()
	post_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var post_h := SignalPlan.MAST_HEIGHT
	TrackMesh._box_at(post_st, base + Vector3.UP * post_h * 0.5,
			Vector3(0.13, post_h, 0.13), l, t)
	# Head, on top of the post, facing back down the track toward the driver.
	var head_y := post_h + HEAD_HEIGHT * 0.5 - 0.1
	var head_centre := base + Vector3.UP * head_y
	TrackMesh._box_at(post_st, head_centre,
			Vector3(HEAD_WIDTH, HEAD_HEIGHT, HEAD_THICKNESS), l, t)
	var post_mi := MeshInstance3D.new()
	post_mi.name = "Signal%d_Post" % sig.index
	post_mi.mesh = post_st.commit()
	post_mi.material_override = Materials.signal_post()
	parent.add_child(post_mi)

	# Three lamps stacked: green (bottom), yellow (middle), red (top), which is
	# the Belgian order read from below.
	var colours := [
		{"hex": "#1FBF4A", "dy": -0.38},
		{"hex": "#FFC21A", "dy": 0.0},
		{"hex": "#E01B22", "dy": 0.38},
	]
	for entry in colours:
		var dy: float = entry["dy"]
		var lamp := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radius = LAMP_RADIUS
		sphere.height = LAMP_RADIUS * 2.0
		sphere.radial_segments = 10
		sphere.rings = 5
		lamp.mesh = sphere
		# Push the lamp toward the driver's side of the head so it is not buried.
		lamp.position = head_centre + Vector3.UP * dy - t * 0.12 * float(dir)
		lamp.name = "Signal_T%d_%d_Lamp%d" % [_plan.track_index, sig.index,
				int(round(dy * 10.0))]
		parent.add_child(lamp)
		_lamps.append({
			"node": lamp,
			"signal": sig.index,
			"hex": str(entry["hex"]),
		})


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
		var lit := _is_lit(aspect, hex)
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
static func _is_lit(aspect: int, hex: String) -> bool:
	match aspect:
		SignalPlan.Aspect.CLEAR:
			return hex == "#1FBF4A"
		SignalPlan.Aspect.DOUBLE_YELLOW, SignalPlan.Aspect.APPROACH:
			return hex == "#FFC21A"
		SignalPlan.Aspect.RED:
			return hex == "#E01B22"
	return false
