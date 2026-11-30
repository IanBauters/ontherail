class_name RainFX
extends Node3D
## Rain, drawn as streaks that follow the camera.
##
## Why it is done this way
## -----------------------
## Rain is the classic performance trap in a driving scene: a realistic volume of
## drops over a 2 km corridor is millions of particles, and a GPU particle system
## large enough to fill the view costs more than the whole railway. But rain is
## also one of the few things the eye reads purely by *motion* - it does not need
## to be spatially correct, only to move correctly relative to the viewer.
##
## So this is a fixed box of streaks centred on the camera, a few tens of metres
## across, wrapped as it scrolls. Because the streaks are relative to the camera
## the box never has to be large, and because they are one MultiMesh it is a
## single draw call.
##
## The streaks are tilted along the apparent wind, which is what makes rain look
## like rain rather than like falling dashes: a drop at 9 m/s falling while the
## train does 33 m/s moves diagonally across the windscreen at about 15 degrees
## from horizontal, which is why a windscreen in rain is streaked rather than
## dotted.
##
## This is visual only. It has no effect on adhesion, braking or visibility
## distance in the physics, and it does not claim to.

## How many streaks at full strength. This is a density, not a count of real
## drops: 7,000 in a 32 m box reads as heavy rain at the cab, where the eye
## compares it against the windscreen rather than against the sky.
const COUNT := 7000
## Half-extent of the box, metres. Smaller than it looks: the streaks are
## relative to the camera, so the box only has to cover the view, and a smaller
## box at the same count is denser where it matters - close to the glass.
const EXTENT := 16.0
## Vertical span, relative to the camera. It reaches well below eye height
## because the lower half of a cab view is the track, and rain that stops at the
## horizon reads as a texture pasted on the sky.
const BELOW := -7.0
const ABOVE := 15.0
## Fall speed, m/s. Real terminal velocity for a raindrop of this size is about
## 9 m/s; ESTIMATE at the usual value.
const FALL_SPEED := 9.0

var _mm: MultiMesh
var _mmi: MultiMeshInstance3D
var _positions := PackedVector3Array()
var _phase := PackedFloat32Array()
var _amount := 0.0
var _train_speed := 0.0


func build(amount: float) -> void:
	_amount = clampf(amount, 0.0, 1.0)
	var mesh := BoxMesh.new()
	# A streak: long and thin, oriented down the local Y before the instance
	# transform tilts it.
	mesh.size = Vector3(0.011, 0.34, 0.011)

	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.mesh = mesh
	_mm.instance_count = COUNT
	_mm.visible_instance_count = 0

	_mmi = MultiMeshInstance3D.new()
	_mmi.name = "Streaks"
	_mmi.multimesh = _mm
	# A translucent, unshaded material: rain does not cast or receive shadow and
	# must not be lit like a solid.
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	# Dim and cool: rain against a grey sky is barely brighter than the sky
	# behind it, and at full opacity the streaks read as scratches on the lens.
	mat.albedo_color = Color(0.82, 0.86, 0.92, 0.22)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	_mmi.material_override = mat
	_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mmi)

	_positions.resize(COUNT)
	_phase.resize(COUNT)
	for i in COUNT:
		_positions[i] = Vector3(
			randf_range(-EXTENT, EXTENT),
			randf_range(BELOW, ABOVE),
			randf_range(-EXTENT, EXTENT))
		_phase[i] = randf_range(0.0, ABOVE - BELOW)


## How fast the train is moving, so the streaks lean with the apparent wind.
func set_train_speed(v: float) -> void:
	_train_speed = maxf(v, 0.0)


func set_amount(amount: float) -> void:
	_amount = clampf(amount, 0.0, 1.0)


func _process(delta: float) -> void:
	if _mm == null:
		return
	var visible_count := int(round(COUNT * _amount))
	_mm.visible_instance_count = visible_count
	if visible_count == 0:
		return

	var fall := FALL_SPEED * delta
	# Lean: the streak's axis points along (0, -1, 0) rotated by the apparent
	# wind. atan2 of horizontal speed over fall speed gives the angle from
	# vertical.
	var lean := atan2(_train_speed, FALL_SPEED)
	# Clamped so at 120 km/h the streaks are nearly horizontal but still read as
	# drops rather than as wires.
	lean = clampf(lean, 0.0, 1.30)
	var basis := Basis(Vector3.RIGHT, lean)

	for i in visible_count:
		var p := _positions[i]
		p.y -= fall
		# Wrap vertically, keeping the same column so a drop does not visibly
		# jump sideways when it resets.
		if p.y < BELOW:
			p.y += ABOVE - BELOW
		_positions[i] = p
		_mm.set_instance_transform(i, Transform3D(basis, p))
