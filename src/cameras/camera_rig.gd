class_name CameraRig
extends Node3D
## The three required views: driver's cab, front exterior, rear exterior.
##
## Cameras are children of the train, so switching is only a matter of which
## Camera3D is current. Nothing in the simulation is touched, which is what
## makes switching instantaneous and non-interrupting.
##
## The cab camera is rigidly mounted, as a real one is: it pitches with the
## gradient and rolls with cant, because it inherits the train's basis. That is
## a deliberate choice - a stabilised camera looks wrong when driving.
##
## ## Excluding the train from the cab view
##
## The cab camera sits inside the train, so the body shell and the nose would
## fill the screen with the inside of a wall. Godot solves this with render
## layers, not with parenting tricks: the exterior shell goes on layer 2, the
## cab interior on layer 3, and each camera's `cull_mask` decides what it sees.
##
##   cab camera      sees layer 1 (world) + layer 3 (cab interior)
##   exterior cams   see  layer 1 (world) + layer 2 (exterior shell)
##
## An earlier version reparented the train mesh under each camera in turn. That
## silently leaves the node under the *last* parent, because `add_child` moves a
## node rather than duplicating it - so two of the three views were wrong.

enum View { CAB, FRONT_EXTERIOR, REAR_EXTERIOR }

const VIEW_NAMES := {
	View.CAB: "Cab",
	View.FRONT_EXTERIOR: "Front",
	View.REAR_EXTERIOR: "Rear",
}

## Render layer bit masks. Kept in step with TrainVisual, which assigns the
## layers to the meshes.
const LAYER_WORLD := TrainVisual.LAYER_WORLD
const LAYER_EXTERIOR := TrainVisual.LAYER_EXTERIOR
const LAYER_CAB := TrainVisual.LAYER_CAB

var current: View = View.CAB
var train: TrainVisual

var _cameras: Dictionary = {}


func build(visual: TrainVisual) -> void:
	train = visual
	# The two driving ends. The nose is built into the last 1.3 m of the car, so
	# the extreme ends of the unit are the front coupler at z = 0 and the rear
	# coupler at z = 79.2.
	var nose_z := 0.0
	var tail_z := TrainVisual.CAR_LENGTH * 3.0

	var cab := _add(View.CAB, visual.cab_eye_local(), Vector3(0, 0, 0))
	cab.cull_mask = LAYER_WORLD | LAYER_CAB
	# A driver looks slightly down the track, not at the horizon. Pitched down
	# 8 degrees, which is where a driver's head sits with the desk in front of
	# them: the horizon lands a little above centre and the desk fills the
	# bottom third.
	#
	# ## Why 50 degrees, and why it matters
	#
	# `fov` in Godot is **vertical**. On a 16:9 frame the horizontal field is
	# `2*atan(tan(fov/2) * 16/9)`, so the 58 degrees this used to carry was 89
	# degrees across - wider than a 20 mm lens. At that width anything within a
	# metre of the eye is stretched across the frame: the cab wall is 0.98 m
	# from the driver's shoulder, and the window frame beside it occupied a
	# tenth of the screen as a near-black bar. Several passes blamed that bar
	# on the geometry when it was the lens.
	#
	# 50 degrees vertical is 78 across - still wider than a photograph, which
	# is what a driving view wants, but close to what the eye accepts. Narrower
	# than about 44 and the cab becomes a corridor.
	# Pitched further down than a driver's head would be, as Hmmsim does, so
	# the desk and its instruments sit in the bottom third of the frame.
	cab.rotation_degrees.x = -12.0
	cab.fov = 54.0

	# Exterior views: a three-quarter shot of each driving end, close enough
	# that the nose and the first car's livery fill the frame. Aimed at a point
	# a few metres *into* the train from the nose, so the nose sits in the near
	# third and the body runs away across the frame - aiming at the car centre
	# left the train small in a wide empty shot, and aiming ahead of the nose
	# pushed it to the edge.
	#
	# The eye is at windscreen height rather than at roof height: from above,
	# the roof dominates and the livery - the thing that identifies the unit -
	# is foreshortened away.
	var front_cam := _add(View.FRONT_EXTERIOR,
			Vector3(8.0, 3.2, nose_z - 9.0), Vector3.ZERO,
			Vector3(0.0, 1.95, nose_z + 5.0))
	front_cam.cull_mask = LAYER_WORLD | LAYER_EXTERIOR
	front_cam.fov = 50.0

	# Rear view: the same three-quarter shot of the ADx end, mirrored to the
	# other side so the two views are not identical.
	# The same side as the front camera, not the mirror of it: the mirrored view
	# looked at the shaded flank with the sun behind the train, which read as a
	# dark grey train rather than the light grey one.
	var rear_cam := _add(View.REAR_EXTERIOR,
			Vector3(8.0, 3.2, tail_z + 9.0), Vector3.ZERO,
			Vector3(0.0, 1.95, tail_z - 5.0))
	rear_cam.cull_mask = LAYER_WORLD | LAYER_EXTERIOR
	rear_cam.fov = 50.0

	select(View.CAB)


## Add a camera. If `look_target` is non-zero the camera is aimed at it in the
## train's local frame, which keeps the exterior views framed on the train no
## matter how the route curves.
func _add(view: View, pos: Vector3, rot_deg: Vector3,
		look_target := Vector3.ZERO) -> Camera3D:
	var cam := Camera3D.new()
	cam.name = "Cam_%s" % VIEW_NAMES[view]
	cam.position = pos
	if look_target != Vector3.ZERO:
		cam.look_at_from_position(pos, look_target, Vector3.UP)
	else:
		cam.rotation_degrees = rot_deg
	cam.fov = 62.0
	cam.near = 0.06
	cam.far = 3000.0
	cam.current = false
	add_child(cam)
	_cameras[view] = cam
	return cam


func select(view: View) -> void:
	current = view
	for v in _cameras:
		(_cameras[v] as Camera3D).current = (v == view)


func cycle() -> View:
	var order := [View.CAB, View.FRONT_EXTERIOR, View.REAR_EXTERIOR]
	var i := order.find(current)
	select(order[(i + 1) % order.size()])
	return current


func current_name() -> String:
	return VIEW_NAMES[current]


func active_camera() -> Camera3D:
	return _cameras[current]
