class_name ConsistMesh
extends RefCounted
## A simple but recognisable MS96 consist for other trains on the line.
##
## The player's own train is modelled in detail (`TrainVisual`) because the
## player is inside it and sees the cab, the interior, the door wells and the
## nose from every camera. A train 500 m away is a shape at the resolution of a
## few dozen pixels: what has to read correctly is the silhouette, the livery
## band, the window strip and the fact that there are three cars. Spending the
## player's budget on a second fully-detailed interior would buy nothing.
##
## So this is one merged mesh per consist, built from boxes, with the NMBS
## colour scheme from the same palette as the player's train. It casts no shadow
## and is one draw call.

const CAR_LENGTH := 26.4
const CAR_WIDTH := 2.86
const FLOOR_Y := 1.10
const ROOF_Y := 4.05
const CAR_GAP := 0.55

## Nose taper: the cab front is narrower than the body and the roofline drops.
const NOSE_LENGTH := 2.4

## Livery, sRGB. The MS96 wears the NMBS "new look": a light grey-white body,
## a broad dark blue band at the waist and dark glazing. Matched to the same
## palette the player's train uses, so an AI train and the player's own consist
## read as the same class of unit.
const BODY := Color(0.86, 0.87, 0.87)
const BAND := Color(0.09, 0.22, 0.52)
const GLASS := Color(0.07, 0.09, 0.11)
const UNDERFRAME := Color(0.16, 0.17, 0.18)


class Buffer:
	var positions := PackedVector3Array()
	var normals := PackedVector3Array()
	var colours := PackedColorArray()
	## Tint applied to every triangle emitted next. Set before each part, so one
	## material serves the body, the band, the glass and the underframe.
	var tint := Color.WHITE

	func tri(a: Vector3, b: Vector3, c: Vector3, n: Vector3) -> void:
		positions.push_back(a)
		positions.push_back(c)
		positions.push_back(b)
		for i in 3:
			normals.push_back(n)
			colours.push_back(tint)

	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3,
			centre: Vector3) -> void:
		var n := (b - a).cross(d - a).normalized()
		if n.dot((a + c) * 0.5 - centre) < 0.0:
			n = -n
			quad(a, d, c, b, centre)
			return
		tri(a, b, c, n)
		tri(a, c, d, n)

	## Axis-aligned box in the car's local frame: x across, y up, z along.
	func box(cx: float, cy: float, cz: float, sx: float, sy: float,
			sz: float) -> void:
		var hx := sx * 0.5
		var hy := sy * 0.5
		var hz := sz * 0.5
		var c := Vector3(cx, cy, cz)
		var p := [
			c + Vector3(-hx, -hy, -hz), c + Vector3(hx, -hy, -hz),
			c + Vector3(hx, hy, -hz), c + Vector3(-hx, hy, -hz),
			c + Vector3(-hx, -hy, hz), c + Vector3(hx, -hy, hz),
			c + Vector3(hx, hy, hz), c + Vector3(-hx, hy, hz),
		]
		quad(p[0], p[1], p[2], p[3], c)   # -z
		quad(p[5], p[4], p[7], p[6], c)   # +z
		quad(p[4], p[0], p[3], p[7], c)   # -x
		quad(p[1], p[5], p[6], p[2], c)   # +x
		quad(p[3], p[2], p[6], p[7], c)   # +y
		quad(p[4], p[5], p[1], p[0], c)   # -y

	func commit() -> ArrayMesh:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = positions
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colours
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return mesh


## Build one three-car consist as a MeshInstance3D, already oriented along +Z
## (Godot's forward). The caller positions and rotates it.
static func build(parent: Node3D, name_hint: String) -> MeshInstance3D:
	var buf := Buffer.new()

	# Car centres along z. The consist is centred on the origin so the caller can
	# place it by its middle; `AiTraffic` positions by the nose, so the offset is
	# applied there.
	var pitch := CAR_LENGTH + CAR_GAP
	var centres := [pitch, 0.0, -pitch]

	for i in centres.size():
		var z: float = centres[i]
		# Body shell.
		buf.tint = BODY
		buf.box(0.0, (FLOOR_Y + ROOF_Y) * 0.5, z,
				CAR_WIDTH, ROOF_Y - FLOOR_Y, CAR_LENGTH)
		# Window strip: a dark band just below the roof. Slightly proud of the
		# body so it is not z-fought.
		buf.tint = GLASS
		buf.box(0.0, 2.95, z, CAR_WIDTH + 0.02, 0.86, CAR_LENGTH - 2.6)
		# Livery band: the NMBS blue stripe along the waist.
		buf.tint = BAND
		buf.box(0.0, 1.42, z, CAR_WIDTH + 0.02, 0.30, CAR_LENGTH - 0.4)
		# Underframe, darker and inset.
		buf.tint = UNDERFRAME
		buf.box(0.0, 0.72, z, CAR_WIDTH - 0.55, 0.62, CAR_LENGTH - 1.2)
		# Bogies.
		buf.tint = UNDERFRAME
		for b in [z - CAR_LENGTH * 0.32, z + CAR_LENGTH * 0.32]:
			var bz: float = b
			buf.box(0.0, 0.42, bz, CAR_WIDTH - 1.1, 0.44, 2.6)

	# Cab noses at both ends, tapered in plan.
	for e in [1.0, -1.0]:
		var end: float = e
		var z_body: float = end * (pitch * 1.5 - CAR_LENGTH * 0.5)
		var z_tip: float = z_body + end * NOSE_LENGTH
		var hw := CAR_WIDTH * 0.5
		var hw_tip := CAR_WIDTH * 0.30
		var y0 := FLOOR_Y
		var y1 := ROOF_Y - 0.35
		var c := Vector3(0.0, (y0 + y1) * 0.5, (z_body + z_tip) * 0.5)
		var p := [
			Vector3(-hw, y0, z_body), Vector3(hw, y0, z_body),
			Vector3(hw, y1, z_body), Vector3(-hw, y1, z_body),
			Vector3(-hw_tip, y0 + 0.15, z_tip), Vector3(hw_tip, y0 + 0.15, z_tip),
			Vector3(hw_tip, y1 - 0.55, z_tip), Vector3(-hw_tip, y1 - 0.55, z_tip),
		]
		buf.tint = BODY
		buf.quad(p[0], p[1], p[2], p[3], c)
		buf.quad(p[5], p[4], p[7], p[6], c)
		buf.quad(p[4], p[0], p[3], p[7], c)
		buf.quad(p[1], p[5], p[6], p[2], c)
		buf.quad(p[3], p[2], p[6], p[7], c)
		buf.quad(p[4], p[5], p[1], p[0], c)
		# Windscreen.
		buf.tint = GLASS
		buf.box(0.0, 2.90, z_tip - end * 0.02, hw_tip * 1.7, 1.05, 0.12)

	var mi := MeshInstance3D.new()
	mi.name = name_hint
	mi.mesh = buf.commit()
	mi.material_override = Materials.ai_train()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi
