class_name TrainVisual
extends Node3D
## The MS96 / AM96, built from the verified dimensions and livery.
##
## Local frame: -Z is the direction of travel, origin at the front coupler.
##
## ## Two sets of geometry, on two render layers
##
## The driver's camera sits inside the train, so it cannot be allowed to see the
## body shell: it would be looking at the inside of a wall. Godot's answer is
## render layers, and it is the reason this file builds two things where you
## might expect one:
##
##   LAYER_EXTERIOR   body shell, roof, doors, bogies, nose. Seen by the
##                    exterior cameras, invisible to the driver.
##   LAYER_CAB        cab interior: walls, desk, console, seat. Seen by the
##                    driver, invisible from outside (the nose covers that view).
##
## Because the exterior shell is invisible to the cab camera it can run the full
## length of each car and the nose can close the front completely.
##
## ## Shape
##
## The body is a lofted cross-section, not a box: it has the tumblehome at the
## skirt and the curved roof shoulder that make the silhouette right, and the
## roof is a separate skin so it can carry a different colour and its own
## clutter.
##
## The nose is the detail that identifies the unit, so it is worth the geometry.
## It is **not** a tapered cone. The real front is a fat rounded rubber ring -
## an inner tube - standing proud of the body, with a flat yellow face recessed
## inside it, carrying the windscreen, the unit number, the marker lights and the
## headlights. A cone with a yellow disc on the end is what an earlier version
## had, and it read as a toy.
##
## ## What is modelled and what is not
##
## Modelled: body section, livery band, windows with rubber, doors, roof skin
## and equipment, folded pantograph, nose ring and face, coupler, bogies with
## side frames, springs, dampers and brake discs, headlights.
##
## Not modelled: panel joints, rivets, brake rigging, the passenger saloons, and
## the articulation bellows beyond a dark block. None of these is claimed.

## Render layer bits. CameraRig builds its cull masks from these.
const LAYER_WORLD := 1 << 0
const LAYER_EXTERIOR := 1 << 1
const LAYER_CAB := 1 << 2

## VERIFIED. Length over couplers 79.2 m, car length 26.4 m, width 2.86 m,
## height 4.05 m; bogie centres 18.7 / 18.4 / 18.7 m; axle spacing 2.56 m;
## wheel diameter 1.01 m (motor) and 0.92 m (trailer).
const CAR_LENGTH := 26.4
const CAR_WIDTH := 2.86
const ROOF_Y := 4.05
const BOGIE_CENTRES := 18.7
const AXLE_SPACING := 2.56
const WHEEL_R_MOTOR := 0.505
const WHEEL_R_TRAILER := 0.46

## ESTIMATED heights above rail. The monograph gives the overall height and the
## floor, not the livery band or the window sill, so these are chosen to match
## photographs of the unit and are the numbers to replace when a body drawing
## (monograph p.197, drawing C-6-073M) becomes available.
const FLOOR_Y := 1.10          ## underframe top / solebar
const SKIRT_BOTTOM := 0.80     ## bottom of the lower body panel
const BODY_BOTTOM := 0.94      ## bottom of the painted body side
## The cobalt band is a stripe along the bottom of the bodyside, not a sash.
## At 0.56 m tall it read as a sash across the middle of the car; the real
## stripe is about 0.30 m and sits low, with the white body continuing below it
## down to the underframe.
const BAND_BOTTOM := 1.14      ## cobalt band lower edge
const BAND_TOP := 1.44         ## cobalt band upper edge
const WINDOW_BOTTOM := 2.28    ## passenger window sill
const WINDOW_TOP := 3.32       ## passenger window head
const DOOR_BOTTOM := 1.14      ## door leaf lower edge
const DOOR_TOP := 3.16         ## door leaf upper edge
const DOOR_OFFSET := 7.40      ## door centre, from the car centre

## Roof skin starts where the shoulder is. Above this the body is roof.
const ROOF_START := 3.42
## How far the roof skin is pushed out along the surface normal, so it sits on
## the body rather than in it. See `_roof_skin_y`.
const ROOF_SKIN_OFFSET := 0.026

## The unit number carried on the nose and the bodysides. Taken from the
## reference photograph of the unit rather than from a verified roster, so it is
## illustrative: 120 units were built and this is one plausible number, not a
## claim about a specific vehicle.
const UNIT_NUMBER := "561"

var config: TrainConfig
## Shown on the front destination displays. Set before or after build.
var destination := "Gent-Sint-Pieters"
var _dest_labels: Array[Label3D] = []
## Per-car paint materials, updated each frame with the car's transform.
var _car_materials: Array = []
var cars: Array[Node3D] = []
var headlights: Array[SpotLight3D] = []
var cab: CabInterior

## Headlight energy in daylight and after dark. In daylight the beam is there so
## the lamps read as lit; at night it has to actually light the track, which
## takes several times as much, exactly as a real headlamp's output looks
## unremarkable at noon and blinding at midnight.
const HEADLIGHT_DAY := 2.4
const HEADLIGHT_NIGHT := 16.0

## Reused mesh for the small round fittings.
var _disc_mesh: CylinderMesh


func build(cfg: TrainConfig) -> void:
	config = cfg
	var body_hex := _livery("body", "#C5C8C9")
	var band_hex := _livery("band", "#0F4C81")
	var door_hex := _livery("doors", "#B3282D")
	var roof_hex := _livery("roof_and_equipment", "#4A4E52")

	_disc_mesh = CylinderMesh.new()
	_disc_mesh.top_radius = 1.0
	_disc_mesh.bottom_radius = 1.0
	_disc_mesh.height = 1.0
	_disc_mesh.radial_segments = 16

	# Bx (driving motor car), B (trailer), ADx (driving trailer).
	var formation := ["Bx", "B", "ADx"]
	for i in formation.size():
		var car := _build_car(i, formation[i], body_hex, band_hex, door_hex,
				roof_hex)
		cars.append(car)
		add_child(car)
		_assign_heights(car, Transform3D.IDENTITY)

	_build_headlights()


## Give each car its own copy of every paint material, so the paint shader can
## be told where that car is. See vehicle_paint.gdshader.
func _assign_heights(car: Node3D, _t: Transform3D) -> void:
	var own: Dictionary = {}
	_own_materials(car, own)
	_car_materials.append(own.values())


func _own_materials(node: Node, own: Dictionary) -> void:
	for child in node.get_children():
		if child is MeshInstance3D:
			var mi := child as MeshInstance3D
			if mi.material_override is ShaderMaterial:
				var shared := mi.material_override as ShaderMaterial
				if not own.has(shared):
					own[shared] = shared.duplicate()
				mi.material_override = own[shared]
		_own_materials(child, own)


func _process(_delta: float) -> void:
	for i in cars.size():
		if i >= _car_materials.size() or not cars[i].is_inside_tree():
			continue
		var inv := Projection(cars[i].global_transform.affine_inverse())
		for m in _car_materials[i]:
			(m as ShaderMaterial).set_shader_parameter("car_inv", inv)


## Change the destination shown on both fronts.
func set_destination(text: String) -> void:
	destination = text
	for l in _dest_labels:
		l.text = text


func _livery(key: String, fallback: String) -> String:
	var livery: Dictionary = config.raw.get("livery", {}) if config else {}
	return str(livery.get(key, fallback))


func _build_car(index: int, kind: String, body: String, band: String,
		door: String, roof: String) -> Node3D:
	var car := Node3D.new()
	car.name = "Car%d_%s" % [index, kind]
	car.position = Vector3(0, 0, index * CAR_LENGTH + CAR_LENGTH * 0.5)

	var is_front_driving := kind == "Bx"
	var is_rear_driving := kind == "ADx"
	var front := -CAR_LENGTH * 0.5
	var back := CAR_LENGTH * 0.5

	# The nose stands *proud* of the body face, it does not replace part of it.
	# An earlier version had the shell stop 0.92 m short and the nose fill that
	# span, which left a hole you could see the far door through. The body now
	# runs the full car and the nose is bolted onto its front.
	#
	# At a non-driving end the shell stops 0.35 m short, which is the gangway.
	var shell_front := front + (0.0 if is_front_driving else 0.35)
	var shell_back := back - (0.0 if is_rear_driving else 0.35)

	car.add_child(_shell(body, band, door, shell_front, shell_back))
	# The roof skin is body colour on this livery: the light grey wraps over the
	# shoulder and the roof, and only the ducts and ventilators are dark. Painting
	# the whole roof dark grey made the train read as black-topped.
	car.add_child(_roof(body, shell_front, shell_back))
	car.add_child(_bogies(index == 0))

	# Gangway between cars: a dark block filling the gap, so the train reads as
	# three coupled cars and not as one long body with lines drawn on it.
	if not is_rear_driving:
		car.add_child(_box(Vector3(2.10, 2.60, 0.72),
				Vector3(0, BODY_BOTTOM + 1.40, back - 0.34), "#26292C",
				LAYER_EXTERIOR))

	# The pantograph goes on the middle car. On the real unit it is on one of
	# the trailers, and putting it on the leading car would have it under the
	# cab roof where the camera cannot see it.
	if kind == "B":
		car.add_child(_pantograph(roof))

	if is_front_driving:
		car.add_child(_nose(front, -1.0))
		cab = CabInterior.new()
		cab.name = "CabInterior"
		cab.build(LAYER_CAB)
		car.add_child(cab)
	elif is_rear_driving:
		car.add_child(_nose(back, 1.0))

	return car


# --- body --------------------------------------------------------------------

## The body cross-section, right half only, from the skirt to the crown. The
## left half is this mirrored, so the section is symmetric and the ring closes
## without a duplicated vertex at the top.
static func _profile() -> Array:
	return [
		Vector2(1.30, BODY_BOTTOM),
		Vector2(1.40, BODY_BOTTOM + 0.10),
		Vector2(1.43, 1.30),
		Vector2(1.43, 2.90),
		Vector2(1.42, 3.16),
		Vector2(1.38, ROOF_START),
		Vector2(1.29, 3.63),
		Vector2(1.13, 3.82),
		Vector2(0.88, 3.96),
		Vector2(0.55, 4.04),
		Vector2(0.22, 4.06),
		Vector2(0.00, 4.06),
	]


## A closed ring at `z`: the right half, then the left half back down.
static func _body_ring(z: float, x_scale := 1.0, y_off := 0.0) -> Array:
	var prof := _profile()
	var pts: Array = []
	for p in prof:
		pts.append(Vector3(p.x * x_scale, p.y + y_off, z))
	# Top to bottom on the left, skipping the duplicated crown point.
	for i in range(prof.size() - 2, -1, -1):
		var p: Vector2 = prof[i]
		pts.append(Vector3(-p.x * x_scale, p.y + y_off, z))
	return pts


## The body's half-width at height `y`, read off `_profile()`.
##
## The section is not a slab: it is 1.43 m wide at the waist and narrows to
## 1.38 by the roof shoulder. Anything applied to the side - windows, band,
## door leaves - has to follow that, or it stands off the body at the top and
## buries itself at the bottom. Flat boxes did exactly that, and the result was
## a glazing band that read as a dark slab bolted to the flank.
static func _half_width_at(y: float) -> float:
	var prof := _profile()
	for i in prof.size() - 1:
		var a: Vector2 = prof[i]
		var b: Vector2 = prof[i + 1]
		if y >= a.y and y <= b.y:
			var t := (y - a.y) / maxf(b.y - a.y, 0.0001)
			return lerpf(a.x, b.x, t)
	return prof[prof.size() - 1].x


## A flat panel on the bodyside that follows the tumblehome, built as a stack
## of horizontal strips so it hugs the curved section.
##
## A single quad will not do. The section is not straight over the window
## height - it is 1.43 m at the sill, still 1.43 at 2.90, then 1.42 and 1.38 -
## so a plane spanning sill to head sits *inside* the body over most of its
## height and emerges only at the two edges. That is exactly what the band did
## at first: a grey sliver along the bottom of the window run with white body
## showing through the pillars above it.
func _side_panel(side: float, y0: float, y1: float, z0: float, z1: float,
		out: float, colour: String) -> MeshInstance3D:
	var steps := 6
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	for i in steps:
		var ya := lerpf(y0, y1, float(i) / float(steps))
		var yb := lerpf(y0, y1, float(i + 1) / float(steps))
		var xa := side * (_half_width_at(ya) + out)
		var xb := side * (_half_width_at(yb) + out)
		var a0 := Vector3(xa, ya, z0)
		var a1 := Vector3(xa, ya, z1)
		var b1 := Vector3(xb, yb, z1)
		var b0 := Vector3(xb, yb, z0)
		# Wound so the outward face is the one the camera sees, whichever side
		# of the train this is on. Godot's front faces are clockwise from the
		# viewer, so the outward normal is the *negated* cross product.
		if side > 0.0:
			_tri(st, a0, a1, b1)
			_tri(st, a0, b1, b0)
		else:
			_tri(st, a0, b0, b1)
			_tri(st, a0, b1, a1)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.layers = LAYER_EXTERIOR
	if colour != "":
		mi.material_override = Materials.body_colour(colour)
	return mi


## Height of the body's roof surface at half-width `x`, read off the profile.
## Fittings that sit on the roof need this: the crown is at 4.06 but the
## shoulder drops 0.4 m by the time you reach the roof edge, so a box placed at
## a flat `ROOF_Y` floats over the shoulder and sinks into the crown.
static func _roof_surface_y(x: float) -> float:
	var prof := _profile()
	var ax := absf(x)
	for i in prof.size() - 1:
		var a: Vector2 = prof[i]
		var b: Vector2 = prof[i + 1]
		# The profile runs up the right side, so x increases then decreases.
		var lo := minf(a.x, b.x)
		var hi := maxf(a.x, b.x)
		if ax >= lo and ax <= hi and absf(b.x - a.x) > 0.0001:
			var t := (ax - a.x) / (b.x - a.x)
			return lerpf(a.y, b.y, t)
	return prof[prof.size() - 1].y


## Gradient of the roof surface at half-width `x`, dy/dx.
static func _roof_slope_at(x: float) -> float:
	var prof := _profile()
	var ax := absf(x)
	for i in prof.size() - 1:
		var a: Vector2 = prof[i]
		var b: Vector2 = prof[i + 1]
		var lo := minf(a.x, b.x)
		var hi := maxf(a.x, b.x)
		if ax >= lo and ax <= hi and absf(b.x - a.x) > 0.0001:
			return (b.y - a.y) / (b.x - a.x)
	return 0.0


## Where the roof skin actually is at half-width `x`.
##
## Not `_roof_surface_y`: the skin is pushed out along the surface normal so it
## does not z-fight with the body loft, and on the shoulder that is 2 cm of
## offset in y. Anything laid on the roof has to clear *the skin*, not the
## profile, or the two surfaces interpenetrate and the fitting renders as a
## dotted line where the depth test alternates between them.
static func _roof_skin_y(x: float) -> float:
	var radial := Vector2(absf(x), _roof_surface_y(x) - ROOF_START)
	if radial.length() > 0.001:
		radial = radial.normalized() * ROOF_SKIN_OFFSET
	return _roof_surface_y(x) + radial.y


## A fitting laid on the roof: a box `w` wide across the car, `h` tall and `d`
## long, centred on `x` and `z`, sitting `clear` above the skin and tilted to
## the roof's chord slope over its own width.
##
## Laying these on a flat y was the mistake: the crown is 4.06 but the shoulder
## has dropped 7 cm by the time the fitting's outer edge is reached, so a level
## box cuts through the skin at one edge and floats at the other. The result
## was a dotted line down every car instead of a rib.
func _roof_fitting(w: float, h: float, d: float, x: float, z: float,
		clear: float, colour: String) -> MeshInstance3D:
	var ya := _roof_skin_y(x - w * 0.5)
	var yb := _roof_skin_y(x + w * 0.5)
	var mi := _box(Vector3(w, h, d),
			Vector3(x, (ya + yb) * 0.5 + clear + h * 0.5, z), colour,
			LAYER_EXTERIOR)
	mi.rotation_degrees = Vector3(0, 0, rad_to_deg(atan2(yb - ya, w)))
	return mi


## Body sides, band, windows and doors, as one node.
func _shell(body: String, band: String, door: String,
		shell_front: float, shell_back: float) -> Node3D:
	var g := Node3D.new()
	g.name = "Shell"
	var shell_len := shell_back - shell_front
	var mid := (shell_front + shell_back) * 0.5
	var hw := CAR_WIDTH * 0.5

	# --- lofted body -----------------------------------------------------
	# The loft runs the full length with no ring stations in between: the
	# section is constant, so two rings are enough and the mesh stays at
	# 2 x 23 vertices.
	var rings: Array = [
		_body_ring(shell_front),
		_body_ring(shell_back),
	]
	g.add_child(_loft(rings, body))

	# The lower body panel below the band. It is body colour on the real unit,
	# in a slightly darker shade because it is in the shadow of the band above
	# it; painting it near-black made the car look like it was floating on a
	# dark plinth.
	var skirt_h := BODY_BOTTOM - SKIRT_BOTTOM
	g.add_child(_box(Vector3(CAR_WIDTH - 0.10, skirt_h, shell_len),
			Vector3(0, SKIRT_BOTTOM + skirt_h * 0.5, mid), "#AEB2B4",
			LAYER_EXTERIOR))
	# And the dark underframe proper, below it, inset well back so it is only
	# seen from a low angle. Not black: on the real unit this is a run of
	# equipment boxes and battery rafts in weathered grey, and painting it
	# near-black put a hard dark plinth under every car that no photograph
	# shows.
	g.add_child(_box(Vector3(CAR_WIDTH - 0.44, 0.26, shell_len),
			Vector3(0, SKIRT_BOTTOM - 0.06, mid), "#565A52",
			LAYER_EXTERIOR))

	# The equipment raft hanging under the solebar. On the reference this is
	# the busiest part of the car - a row of pale boxes of different depths
	# between the bogies - and without it the underside is a smooth slab.
	var eq_z := [-5.2, -3.9, -2.5, 1.9, 3.2, 4.5]
	for i in eq_z.size():
		var depth: float = 0.30 + 0.10 * float(i % 3)
		var w: float = 2.05 + 0.10 * float(i % 2)
		g.add_child(_box(Vector3(w, depth, 1.24),
				Vector3(0, SKIRT_BOTTOM - 0.26 - depth * 0.5,
				float(eq_z[i])), "#6E7166", LAYER_EXTERIOR))

	# --- livery band -----------------------------------------------------
	# Proud of the body by 12 mm, so it reads as paint over a panel rather than
	# as a decal that z-fights with it. The band follows the tumblehome, which
	# is why it is slightly narrower than the body at the bottom.
	var band_h := BAND_TOP - BAND_BOTTOM
	g.add_child(_box(Vector3(CAR_WIDTH + 0.024, band_h, shell_len),
			Vector3(0, (BAND_BOTTOM + BAND_TOP) * 0.5, mid), band,
			LAYER_EXTERIOR))

	# --- windows ---------------------------------------------------------
	# One continuous glazing band along the car, with the panes sunk into it.
	#
	# This is what the reference photograph shows and what the earlier version
	# got wrong. The unit does not have windows punched into a white side: it
	# has a grey band running the length of the saloon, with dark panes set in
	# it and the pillars between them in the same grey. Drawing each pane in
	# its own black gasket against white body left the pillars white, and the
	# window run read as a row of dark rectangles floating in the side.
	var win_h := WINDOW_TOP - WINDOW_BOTTOM
	# The window run fills the space between the two doors.
	var pillar := 0.34
	var win_w := 1.24
	var span := DOOR_OFFSET - 1.02          # window run, from the car centre
	var count := int(floor((span * 2.0 + pillar) / (win_w + pillar)))
	var pitch := (span * 2.0) / float(count)

	# The band, following the tumblehome. It stands 14 mm proud of the body,
	# and the panes a further 14 mm proud of the band.
	#
	# Those offsets are not decorative. At 4 mm the band and the body z-fought:
	# the exterior camera sits 15 m away with a near plane of 5 cm, and the
	# depth buffer cannot separate two surfaces a few millimetres apart at that
	# range, so the band showed only along its own top and bottom edges - a
	# magenta test colour proved it - and the pillars between panes stayed
	# white. The same reason the panes have to clear the band by a visible
	# margin rather than by a hair.
	for side in [-1.0, 1.0]:
		var band_panel := _side_panel(side, WINDOW_BOTTOM - 0.10,
				WINDOW_TOP + 0.10, -span - 0.16, span + 0.16, 0.022, "")
		band_panel.material_override = Materials.saloon_band()
		g.add_child(band_panel)

	var z := -span + (pitch - win_w) * 0.5
	for _i in count:
		for side in [-1.0, 1.0]:
			var glass := _side_panel(side, WINDOW_BOTTOM, WINDOW_TOP,
					z - win_w * 0.5, z + win_w * 0.5, 0.040, "")
			glass.material_override = Materials.glass()
			glass.layers = LAYER_EXTERIOR
			g.add_child(glass)
		z += pitch

	# --- doors -----------------------------------------------------------
	# One wide leaf per bay, running from the band to just under the roof, with
	# a tall narrow window. The leaf interrupts the band, as it does on the real
	# unit: the band is painted over the body, not over the doors.
	var door_h := DOOR_TOP - DOOR_BOTTOM
	for side in [-1.0, 1.0]:
		for dz in [-DOOR_OFFSET, DOOR_OFFSET]:
			# A black surround first, then the red leaf inside it. The real
			# door sits in a recess with a dark rubber edge, and without it the
			# red reads as a sticker on the side.
			g.add_child(_box(Vector3(0.035, door_h + 0.08, 1.06),
					Vector3(side * (hw - 0.012), (DOOR_BOTTOM + DOOR_TOP) * 0.5,
					dz), "#1C1E21", LAYER_EXTERIOR))
			var leaf := _box(Vector3(0.05, door_h, 0.96),
					Vector3(side * (hw + 0.002), (DOOR_BOTTOM + DOOR_TOP) * 0.5,
					dz), door, LAYER_EXTERIOR)
			g.add_child(leaf)
			# The glazed upper part of the leaf, tall and narrow.
			var dg := _box(Vector3(0.030, 0.86, 0.30),
					Vector3(side * (hw + 0.020), DOOR_TOP - 0.58, dz), "")
			dg.material_override = Materials.glass()
			dg.layers = LAYER_EXTERIOR
			g.add_child(dg)
			# Handle recess and the small step light below the leaf.
			g.add_child(_box(Vector3(0.04, 0.22, 0.07),
					Vector3(side * (hw + 0.018), DOOR_BOTTOM + 0.92,
					dz - 0.34), "#2A2C2F", LAYER_EXTERIOR))

	# --- bodyside lettering ----------------------------------------------
	# The unit number in small dark figures between the door and the windows,
	# and the class figure beside the door. Both are the real unit's markings,
	# set flat on the bodyside.
	for side in [-1.0, 1.0]:
		var out := Vector3(side, 0, 0)
		_text(g, UNIT_NUMBER, Vector3(side * (hw + 0.012), BAND_TOP + 0.26,
				DOOR_OFFSET + 0.86), 0.20, out)
		_text(g, "2", Vector3(side * (hw + 0.012), WINDOW_BOTTOM - 0.30,
				DOOR_OFFSET - 0.82), 0.16, out)

	return g


## Roof skin and equipment.
func _roof(skin: String, shell_front: float, shell_back: float) -> Node3D:
	var g := Node3D.new()
	g.name = "Roof"
	var mid := (shell_front + shell_back) * 0.5
	var shell_len := shell_back - shell_front

	# The skin is the top arc of the body profile, pushed out 10 mm along the
	# surface normal so it sits on the body rather than in it. Without the
	# offset the two lofts z-fight along the whole shoulder.
	var prof := _profile()
	var arc: Array = []
	var first := 0
	for i in prof.size():
		if prof[i].y >= ROOF_START - 0.01:
			first = i
			break
	# Right shoulder up to the crown.
	for i in range(first, prof.size()):
		arc.append(prof[i])
	# Crown back down the left shoulder. The crown itself is not repeated.
	for i in range(prof.size() - 2, first - 1, -1):
		arc.append(Vector2(-prof[i].x, prof[i].y))

	var a: Array = []
	var b: Array = []
	for p in arc:
		# Outward normal of the arc, approximated radially about the shoulder
		# line: at the crown it is straight up, at the shoulder mostly sideways.
		var radial := Vector2(p.x, p.y - ROOF_START)
		if radial.length() > 0.001:
			radial = radial.normalized() * ROOF_SKIN_OFFSET
		a.append(Vector3(p.x + radial.x, p.y + radial.y, shell_front))
		b.append(Vector3(p.x + radial.x, p.y + radial.y, shell_back))
	g.add_child(_loft_open([a, b], skin))

	# Roof ribs, running *lengthwise*. That is the direction they go on this
	# unit - the roof is a pressed sheet with longitudinal stiffening, which
	# is what makes it read as ribbed from a three-quarter view. An earlier
	# pass had them transverse, which looked like a ladder laid along the roof
	# and is not what the photograph shows.
	#
	# `_roof_fitting` handles both the clearance over the skin and the tilt to
	# the local slope. Laying these on a flat y produced a dotted line the
	# length of every car.
	for i in 5:
		var x: float = 0.20 + 0.19 * float(i)
		for side in [-1.0, 1.0]:
			g.add_child(_roof_fitting(0.095, 0.020, shell_len * 0.94,
					side * x, mid, 0.004, "#BFC0B8"))

	# Cable ducts along each side of the roof, and the ventilator boxes. The
	# ducts are roof-coloured: on this unit they are covered by the same pale
	# pressing as the rest of the roof, and running them in the dark equipment
	# grey drew a heavy black stripe the length of every car.
	for side in [-1.0, 1.0]:
		g.add_child(_roof_fitting(0.22, 0.045, shell_len * 0.84,
				side * 0.98, mid, 0.004, skin))
	for dz in [-5.2, 3.0]:
		g.add_child(_box(Vector3(0.94, 0.14, 1.30),
				Vector3(0, ROOF_Y - 0.02, mid + dz), "#B7B8B0",
				LAYER_EXTERIOR))
		for k in 4:
			g.add_child(_box(Vector3(0.80, 0.02, 0.06),
					Vector3(0, ROOF_Y + 0.06, mid + dz - 0.42 + float(k) * 0.28),
					"#9A9C94", LAYER_EXTERIOR))

	# The anti-slip walkway panels, the pale tan rectangles that break up the
	# roof in every photograph of these cars. They run diagonally in plan,
	# which is what gives the roof its pattern.
	for dz in [-2.6, 1.4, 5.0]:
		for side in [-1.0, 1.0]:
			var w: MeshInstance3D = _roof_fitting(0.62, 0.018, 2.05,
					side * 0.44, mid + dz, 0.004, "#C6C0AC")
			w.rotation_degrees.y = side * 7.0
			g.add_child(w)

	return g


# --- nose --------------------------------------------------------------------

## The front end.
##
## `face_z` is the car-local chainage of the body face and `dir` is -1 for the
## leading end or +1 for the trailing end.
##
## The geometry is always built *forward in +Z* from a node placed at the body
## face, and the leading end is that node turned through 180 degrees. That is not
## a stylistic choice: every loft in this file assumes rings run in +Z, so
## building the leading nose directly in -Z produced inward-facing triangles that
## the renderer culled, and the nose was invisible from the front while the
## recess panels were inside out. Rotating a canonical nose keeps the winding
## correct, and the nose is symmetric in X so nothing shows.
##
## ## Proportions, which are the whole thing
##
## The AM96 front is a very fat rubber ring with a comparatively *narrow* yellow
## face set into it. That is what makes it recognisable, and it is what an
## earlier version got wrong: the yellow panel filled most of the opening, so the
## front read as a yellow box with a rubber rim - the opposite of the real shape.
##
## The numbers below are measured off the reference photograph, correcting for
## the perspective of the shot by fitting the ring's silhouette width to the
## known 2.86 m body width:
##
##   ring outer      2.86 m wide, 0.82..4.04 m  (the full body width and height)
##   recess mouth    1.90 m wide, 1.50..3.62 m
##   yellow face     1.78 m wide, 1.56..3.56 m
##   windscreen      1.62 m wide, 2.60..3.46 m
##
## So the rubber is 0.54 m thick each side of the yellow, and 0.74 m above and
## below it. Getting this ratio wrong is what makes a front read as a toy: too
## wide a yellow and it is a bus, too narrow and it is a letterbox.
##
## The corner radii matter just as much. The real ring has **straight vertical
## sides** and rounds only at the shoulders - a rounded rectangle, not an oval.
## Large radii at every corner turn it into an inner tube, which is what an
## earlier pass produced.
func _nose(face_z: float, dir: float) -> Node3D:
	var g := Node3D.new()
	g.name = "Nose"
	g.position = Vector3(0, 0, face_z)
	if dir < 0.0:
		g.rotation_degrees = Vector3(0, 180, 0)

	# The rubber's own extents, which everything else is measured against.
	var rub_y0 := 0.82
	var rub_y1 := 4.04
	var rub_w := 2.86

	# The recess mouth and the yellow panel inside it.
	var mouth_w := 1.90
	var mouth_y0 := 1.50
	var mouth_y1 := 3.62

	# Stations, measured forward from the body face:
	# (z, width, y0, y1, r_bottom, r_top).
	#
	# The tube holds its section for the first 0.44 m and then rolls over in
	# 0.32 m, which is what makes it read as a fat rubber tube rather than as a
	# taper. The last four stations double back: that return leg is the inside
	# wall of the recess.
	#
	# The top corner radius is much larger than the bottom one. The real ring is
	# very round over the top, following the roof, and squarer at the bottom
	# where it meets the coupler; with one radius for both it read as a slab
	# with the corners knocked off.
	# The radii are deliberately modest: 0.34 at the bottom and 0.56 at the top
	# leave the sides straight over more than half the height, which is what
	# makes the silhouette a rounded rectangle. Anything near half the width
	# turns the ring into an oval.
	# The roll is deliberately short and the front face deliberately broad. An
	# earlier pass spread the roll over 0.34 m, which made a torus - a fat
	# rounded tube with a small hole - and the front read as an inner tube with
	# a yellow porthole. The real ring is a *block* of rubber with its edges
	# rounded off: the front face is flat and wide, and the rounding happens in
	# the last 0.18 m.
	# Every station of the roll must stay *outside* the mouth outline, or the
	# rubber passes over the yellow panel instead of around it. An earlier pass
	# had the second-to-last roll station 0.24 m shorter than the mouth, and the
	# result was a bright yellow sliver along the top of the ring, where the
	# panel poked through the rubber that was supposed to be in front of it.
	#
	# The two stations at z = 0.60 form the flat front face of the ring: the
	# annulus between the outer edge and the mouth.
	var stations := [
		# z,     width,         y0,           y1,           r_bot, r_top
		[-0.02, rub_w - 0.04, rub_y0 + 0.04, rub_y1 - 0.04, 0.34, 0.60],
		[0.16, rub_w, rub_y0, rub_y1, 0.40, 0.78],
		[0.34, rub_w, rub_y0, rub_y1, 0.42, 0.80],
		[0.44, rub_w - 0.02, rub_y0 + 0.02, rub_y1 - 0.02, 0.41, 0.79],
		[0.50, rub_w - 0.07, rub_y0 + 0.06, rub_y1 - 0.06, 0.40, 0.77],
		[0.545, rub_w - 0.16, rub_y0 + 0.16, rub_y1 - 0.14, 0.38, 0.74],
		[0.575, rub_w - 0.36, rub_y0 + 0.34, rub_y1 - 0.24, 0.35, 0.68],
		[0.595, rub_w - 0.64, mouth_y0 - 0.10, mouth_y1 + 0.08, 0.31, 0.56],
		[0.60, mouth_w + 0.20, mouth_y0 - 0.08, mouth_y1 + 0.06, 0.24, 0.40],
		# The annulus: same z, the mouth's section.
		[0.60, mouth_w, mouth_y0, mouth_y1, 0.22, 0.36],
		# Back down the recess wall, which is shallow. At 0.24 m deep the wall
		# was visible all the way round the yellow panel as a dark frame, and
		# because the camera looks at the nose from one side, the frame was much
		# wider on the far side - the front read as a yellow panel sunk in a
		# black box. The real recess is a few centimetres: just enough to stop
		# the panel being proud of the rubber.
		[0.585, mouth_w, mouth_y0, mouth_y1, 0.22, 0.36],
		[0.56, mouth_w, mouth_y0, mouth_y1, 0.22, 0.36],
		[0.545, mouth_w, mouth_y0, mouth_y1, 0.22, 0.36],
	]

	# The outer skin and the recess wall are lofted separately. One loft that
	# doubles back has its side winding reversed on the return leg, so the recess
	# wall would face into the rubber instead of into the hole.
	var outer: Array = []
	for st in stations.slice(0, 10):
		outer.append(_rr_ring(float(st[1]), float(st[2]), float(st[3]),
				float(st[4]), 6, float(st[0]), float(st[5])))
	# Capped at the back only: the front is the annulus that the next station
	# across forms.
	g.add_child(_loft(outer, "#2C2D2D:rubber", true, false))

	# The recess wall, with its rings reversed so the surface faces into the
	# cavity - which is the side a driver standing in front of the train sees.
	var inner: Array = []
	for st in stations.slice(9, 13):
		var ring := _rr_ring(float(st[1]), float(st[2]), float(st[3]),
				float(st[4]), 6, float(st[0]), float(st[5]))
		ring.reverse()
		inner.append(ring)
	g.add_child(_loft(inner, "#202121:rubber", false, false))

	# --- yellow face -----------------------------------------------------
	# Fills the recess floor and stands 40 mm proud of it, so it reads as a panel
	# bolted into the ring rather than as paint on the back of a hole.
	#
	# It is exactly the size of the mouth and sits 40 mm back from the front
	# face, so its edges meet the recess wall exactly. Oversizing it by 30 mm
	# to be safe made it poke *through* the wall instead, and the front grew a
	# bright yellow sliver along the top of the ring.
	var panel_z := 0.545
	var face := panel_z + 0.04
	# The face is painted with a *retroreflective* yellow in reality - it is a
	# visibility panel, and it stays yellow at night under a headlamp, which is
	# the whole point of it. In shade that reads as olive unless it carries a
	# little of its own light, so this uses an emissive variant rather than the
	# plain body paint. The energy is low: enough to hold the hue, not enough to
	# make the panel glow in the dark.
	g.add_child(_yellow_face(mouth_w, mouth_y0, mouth_y1, 0.22, panel_z))
	# No dark lip over the panel. One was tried, to make the yellow read as set
	# into the ring rather than painted on its end; at this size it simply
	# covered the yellow and left a thin bright outline, which looked like a
	# black hole with a yellow rim. The step is already there - the recess wall
	# is 0.22 m deep and the panel sits at its floor.

	# --- windscreen ------------------------------------------------------
	# Proportions taken off the reference photograph, measured on the face
	# itself so the camera angle cancels out: the windscreen is 0.54 of the
	# face's height and 0.97 of its width, leaving only a thin yellow lip round
	# three sides. An earlier version had it at 0.44 by 0.80 - a modest window
	# in a large yellow panel - which is not what this unit looks like: the
	# screen is the dominant feature of the face and the yellow is mostly the
	# panel *below* it.
	var scr_w := 1.70
	var scr_y1 := 3.52
	var scr_y0 := 2.42
	g.add_child(_rr_panel(scr_w + 0.10, scr_y0 - 0.05, scr_y1 + 0.05, 0.15,
			0.022, face, 1.0, "#17191B"))
	var glass := _rr_panel(scr_w, scr_y0, scr_y1, 0.12, 0.016,
			face + 0.024, 1.0, "")
	glass.material_override = Materials.windscreen_glass()
	glass.layers = LAYER_EXTERIOR
	g.add_child(glass)

	# Destination display, at the top of the windscreen as on the real unit:
	# a black matrix with amber LED lettering. Drawn just in front of the
	# glass because the glass is opaque here; from outside it reads the same.
	g.add_child(_rr_panel(scr_w - 0.16, scr_y1 - 0.20, scr_y1 - 0.04, 0.03,
			0.006, face + 0.042, 1.0, "#0B0C0D:trim"))
	var dest := Label3D.new()
	dest.text = destination
	dest.font_size = 64
	dest.pixel_size = 0.15 / 64.0
	dest.modulate = Color(1.0, 0.48, 0.0)
	dest.outline_size = 0
	dest.shaded = false
	dest.double_sided = false
	dest.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	dest.width = 1400.0
	dest.autowrap_mode = TextServer.AUTOWRAP_OFF
	dest.position = Vector3(0, scr_y1 - 0.12, face + 0.050)
	dest.layers = LAYER_EXTERIOR
	g.add_child(dest)
	_dest_labels.append(dest)

	# Wiper, parked across the bottom of the glass. Built on the +X side because
	# this canonical nose is turned through 180 degrees for the leading end,
	# which puts it on the driver's side of the leading cab.
	# (It was built but never added to the nose, so no front had a wiper.)
	# Arm from the spindle at the bottom centre, parked leaning over, with a
	# longer blade along it.
	for part in [[0.030, 0.62, 0.050], [0.018, 0.78, 0.060]]:
		var wipe := _box(Vector3(part[0], part[1], 0.020),
				Vector3(0, 0, 0), "#1A1B1D:trim", LAYER_EXTERIOR)
		var ang := deg_to_rad(52.0)
		var half: float = part[1] * 0.5
		wipe.position = Vector3(sin(ang) * half, scr_y0 + 0.07 + cos(ang) * half,
				face + float(part[2]))
		wipe.rotation = Vector3(0, 0, -ang)
		g.add_child(wipe)

	# The wiper's spindle boss, at the top centre of the glass - a pale disc in
	# every photograph of the front, and without it the wiper looks like a
	# scratch on the pane rather than a mechanism.
	g.add_child(_disc(0.06, Vector3(0.0, scr_y0 + 0.07, face + 0.040),
			"#9DA2A4", Vector3(0, 0, 1)))

	# --- lower panel: number and lights -----------------------------------
	# On the real face the lower quarter is a separate yellow panel bolted to
	# the ring, outlined in black, carrying the unit number between two pairs
	# of lamps. It is a distinct panel, not paint on the main face, and the
	# outline is what makes it read as one.
	var lp_y0 := 1.64
	var lp_y1 := 2.29
	# The outline, a dark panel a few millimetres larger than the yellow one.
	g.add_child(_rr_panel(1.84, lp_y0 - 0.022, lp_y1 + 0.022, 0.10, 0.008,
			face + 0.002, 1.0, "#1A1C1E"))
	# The panel itself.
	var num_panel := _rr_panel(1.80, lp_y0, lp_y1, 0.082, 0.010,
			face + 0.006, 1.0, "")
	num_panel.material_override = _yellow_material()
	g.add_child(num_panel)

	# Two small indicator lamps just above the panel's top edge, left of
	# centre, as photographed.
	for vx in [-0.62, -0.44]:
		g.add_child(_box(Vector3(0.085, 0.032, 0.010),
				Vector3(vx, lp_y1 + 0.055, face + 0.014), "#1E2123",
				LAYER_EXTERIOR))

	# The number, centred on the panel.
	var mid := (lp_y0 + lp_y1) * 0.5
	_text(g, UNIT_NUMBER, Vector3(0, mid, face + 0.020), 0.21,
			Vector3(0, 0, 1), "#101010")
	# The lamps, one pair in each corner of the panel: a red marker above a
	# white headlamp, both set well in from the edge. Measured off the
	# reference they are large - 0.22 m across, a ninth of the panel's width -
	# and the first version had them at 0.13 m, which read as two small dots.
	#
	# The headlight *beams* are built in `_build_headlights`, on the train root
	# rather than on one car; these are the lenses you see.
	# Leading end: white headlamps lit, red markers dark. Trailing end: the
	# reverse, as on the railway.
	var leading := dir < 0.0
	var red := "#FF2A1A:lamp" if not leading else "#5A1512:trim"
	var white := "#FFF4DA:lamp" if leading else "#C9C6BC:trim"
	for side in [-1.0, 1.0]:
		g.add_child(_disc(0.105, Vector3(side * 0.745, mid + 0.175,
				face + 0.016), red, Vector3(0, 0, 1)))
		g.add_child(_disc(0.098, Vector3(side * 0.745, mid - 0.085,
				face + 0.016), white, Vector3(0, 0, 1)))

	# --- obstacle deflector ----------------------------------------------
	# The angled steel apron under the nose, which is a strong horizontal in
	# every photograph of the front and was missing entirely.
	var defl := _box(Vector3(2.20, 0.24, 0.08),
			Vector3(0, rub_y0 - 0.09, 0.20), "#9AA0A4:metal",
			LAYER_EXTERIOR)
	defl.rotation_degrees = Vector3(-34, 0, 0)
	for side in [-1.0, 1.0]:
		g.add_child(_box(Vector3(0.09, 0.18, 0.12),
				Vector3(side * 1.04, rub_y0 - 0.03, 0.16), "#7A7E82:metal",
				LAYER_EXTERIOR))

	# --- coupler and buffer beam ----------------------------------------
	# A dark beam across the bottom with the Scharfenberg coupler head in the
	# middle, which from any exterior distance reads as a boxy head on a shank.
	g.add_child(_box(Vector3(2.00, 0.18, 0.24),
			Vector3(0, rub_y0 + 0.22, 0.46), "#24262A",
			LAYER_EXTERIOR))
	g.add_child(_box(Vector3(0.40, 0.36, 0.42),
			Vector3(0, rub_y0 + 0.26, 0.60), "#33363A:metal",
			LAYER_EXTERIOR))
	for side in [-1.0, 1.0]:
		g.add_child(_box(Vector3(0.055, 0.14, 0.05),
				Vector3(side * 0.56, rub_y0 + 0.32, 0.62),
				"#D8B31E", LAYER_EXTERIOR))

	return g


## The yellow front face, as a panel with a little emissive so it holds its hue
## in shade. See `_nose` for why.
func _yellow_face(width: float, y0: float, y1: float, radius: float,
		z: float) -> MeshInstance3D:
	var a := _rr_ring(width, y0, y1, radius, 5, z)
	var b := _rr_ring(width, y0, y1, radius, 5, z + 0.04)
	var mi := _loft([a, b], "#F2D912")
	mi.material_override = _yellow_material()
	return mi


## The visibility yellow, shared by the main face and the number panel.
##
## Both must use it: the first pass made only the face emissive, so the panel
## bolted to the bottom of it - the one carrying the number and the lamps -
## stayed plain paint and rendered olive-brown in the same shade, and the nose
## read as a bright panel above a dirty one.
##
## The energy is high because this surface is almost always in shade. The nose
## points forward and the sun is above and behind it for most of the day, so
## the face receives ambient only; on the reference photograph, taken in flat
## light, the yellow is still #E9E90E. Paint alone cannot do that in this
## renderer, and in reality it does not: the panel is retroreflective, which is
## the whole point of it. The emissive is a stand-in for that return.
func _yellow_material() -> Material:
	return Materials.body_colour("#E8D10F:yellow")


## A flat rounded-rectangle panel, `thickness` deep, facing `dir`.
##
## Flat-shaded, deliberately. `_loft` smooths normals by averaging every face
## that meets at a vertex, and on a thin panel the ring vertices are shared
## between the broad front face and the narrow return wall round its edge. The
## averaged normal there leans sideways, so the front face shades as four
## triangles meeting at the centre - on the windscreen that drew a hard X of
## light across the glass. Flat shading gives the front one normal, which is
## what a real pane has.
func _rr_panel(width: float, y0: float, y1: float, radius: float,
		thickness: float, z: float, dir: float, colour: String) -> MeshInstance3D:
	var a := _rr_ring(width, y0, y1, radius, 5, z)
	var b := _rr_ring(width, y0, y1, radius, 5, z + dir * thickness)
	return _loft([a, b], colour, true, true, false)


## A small round fitting, as a short cylinder facing `axis`.
func _disc(radius: float, pos: Vector3, colour: String,
		axis: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _disc_mesh
	mi.scale = Vector3(radius, 0.03, radius)
	mi.position = pos
	if absf(axis.z) > 0.9:
		mi.rotation_degrees = Vector3(90, 0, 0)
	elif absf(axis.x) > 0.9:
		mi.rotation_degrees = Vector3(0, 0, 90)
	mi.layers = LAYER_EXTERIOR
	mi.material_override = Materials.body_colour(colour)
	return mi


## Flat painted lettering on a bodyside or a nose.
##
## `height_m` is the cap height on the surface. Label3D sizes text in font
## pixels, so the pixel size follows from the height and the font size; passing
## a pixel size directly is what made the first attempt at this come out either
## unreadable or the size of the door.
func _text(parent: Node3D, s: String, pos: Vector3, height_m: float,
		facing: Vector3, hex := "#292C2E") -> void:
	var lbl := Label3D.new()
	lbl.text = s
	lbl.font_size = 96
	lbl.pixel_size = height_m / 96.0
	lbl.modulate = Materials.srgb_hex(hex)
	lbl.outline_size = 0
	lbl.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	lbl.double_sided = false
	# Unshaded: painted lettering is not a lit surface, and a shaded label on a
	# body side in shadow disappears.
	lbl.shaded = false
	lbl.no_depth_test = false
	lbl.position = pos
	# Label3D faces +Z. Turn it so +Z follows the outward direction.
	lbl.rotation_degrees = Vector3(0, rad_to_deg(atan2(facing.x, facing.z)), 0)
	lbl.layers = LAYER_EXTERIOR
	parent.add_child(lbl)


# --- running gear ------------------------------------------------------------

func _bogies(motor: bool) -> Node3D:
	var g := Node3D.new()
	g.name = "Bogies"
	for bc in [-BOGIE_CENTRES * 0.5, BOGIE_CENTRES * 0.5]:
		g.add_child(_bogie(bc, motor))
	return g


## One bogie. Bo'Bo' on the motor car, 2'2' on the trailers.
##
## The parts that make a bogie read as a bogie rather than as four wheels and a
## slab: a side frame with the axleboxes at its ends, coil springs over each
## axlebox, a vertical damper, a bolster across the middle, a brake disc on each
## axle, and on the motor car the two traction motors inboard of the wheels.
func _bogie(bc: float, motor: bool) -> Node3D:
	var g := Node3D.new()
	g.name = "Bogie"
	g.position = Vector3(0, 0, bc)
	var wheel_r := WHEEL_R_MOTOR if motor else WHEEL_R_TRAILER
	var half_gauge := 0.7175
	var frame_x := 1.02

	for side in [-1.0, 1.0]:
		var x: float = side * frame_x
		# Side frame: a beam along the bogie with a deeper centre section, which
		# is the shape of a fabricated bogie frame.
		g.add_child(_box(Vector3(0.12, 0.26, AXLE_SPACING + 0.62),
				Vector3(x, wheel_r + 0.30, 0), "#3C4044", LAYER_EXTERIOR))
		g.add_child(_box(Vector3(0.16, 0.40, 0.80),
				Vector3(x, wheel_r + 0.22, 0), "#41454A", LAYER_EXTERIOR))
		# Axleboxes at each end, with the journal cover proud of them.
		for az in [-AXLE_SPACING * 0.5, AXLE_SPACING * 0.5]:
			g.add_child(_box(Vector3(0.19, 0.28, 0.36),
					Vector3(x, wheel_r, az), "#4A4E52", LAYER_EXTERIOR))
			g.add_child(_disc(0.075, Vector3(x + side * 0.10, wheel_r, az),
					"#585C60", Vector3(side, 0, 0)))
			# Coil springs over the axlebox: two stacks, drawn as short
			# cylinders with a disc between them so the coils read.
			for k in 3:
				g.add_child(_disc(0.095, Vector3(x, wheel_r + 0.24 + k * 0.075,
						az), "#5A5E62", Vector3.UP))
			# Vertical damper, outboard of the spring.
			g.add_child(_cylinder(0.035, 0.34, Vector3(x + side * 0.14,
					wheel_r + 0.32, az), "#34383B"))
		# Sandbox, ahead of the leading axlebox on each side.
		g.add_child(_box(Vector3(0.16, 0.26, 0.22),
				Vector3(x, wheel_r + 0.50, -AXLE_SPACING * 0.5 - 0.42),
				"#3A3E42", LAYER_EXTERIOR))

	# Wheels, axles and brake discs.
	for az in [-AXLE_SPACING * 0.5, AXLE_SPACING * 0.5]:
		for side in [-1.0, 1.0]:
			g.add_child(_wheel(wheel_r, Vector3(side * half_gauge, wheel_r, az)))
		g.add_child(_cylinder(0.085, half_gauge * 2.0 - 0.20,
				Vector3(0, wheel_r, az), "#2A2C2E"))
		# Brake disc inboard of each wheel.
		for side in [-1.0, 1.0]:
			g.add_child(_disc(0.30, Vector3(side * 0.52, wheel_r, az),
					"#4E5256", Vector3(1, 0, 0)))

	# Bolster across the bogie, with the centre pivot and the air reservoir
	# slung between the axles.
	g.add_child(_box(Vector3(1.94, 0.20, 0.54),
			Vector3(0, wheel_r + 0.52, 0), "#34373A", LAYER_EXTERIOR))
	g.add_child(_disc(0.24, Vector3(0, wheel_r + 0.64, 0), "#3A3D40",
			Vector3.UP))
	g.add_child(_cylinder(0.17, 1.10, Vector3(0, wheel_r + 0.30, 0),
			"#2E3134"))

	if motor:
		# Two traction motors per bogie, inboard of the wheels, slung from the
		# bolster. The real Bo'Bo' has one per axle; the pair reads correctly
		# from outside and there is no view of the far side of either.
		for side in [-1.0, 1.0]:
			g.add_child(_box(Vector3(0.46, 0.42, 0.88),
					Vector3(side * 0.30, wheel_r - 0.02, 0), "#2E3134",
					LAYER_EXTERIOR))
			g.add_child(_cylinder(0.16, 0.30, Vector3(side * 0.30,
					wheel_r + 0.28, 0), "#26292C"))
	return g


## A single wheel: tyre, web and hub.
func _wheel(radius: float, pos: Vector3) -> Node3D:
	var g := Node3D.new()
	g.name = "Wheel"
	g.position = pos

	var tyre := CylinderMesh.new()
	tyre.top_radius = radius
	tyre.bottom_radius = radius
	tyre.height = 0.135
	tyre.radial_segments = 28
	var tm := MeshInstance3D.new()
	tm.mesh = tyre
	tm.rotation_degrees = Vector3(0, 0, 90)
	tm.layers = LAYER_EXTERIOR
	tm.material_override = Materials.body_colour("#2A2C2E:metal")
	g.add_child(tm)

	# Web, slightly recessed from the tyre, so the wheel face has depth.
	var web := CylinderMesh.new()
	web.top_radius = radius * 0.94
	web.bottom_radius = radius * 0.94
	web.height = 0.10
	web.radial_segments = 28
	var wm := MeshInstance3D.new()
	wm.mesh = web
	wm.rotation_degrees = Vector3(0, 0, 90)
	wm.layers = LAYER_EXTERIOR
	wm.material_override = Materials.body_colour("#3A3D40:metal")
	g.add_child(wm)

	# Hub, proud of the web.
	var hub := CylinderMesh.new()
	hub.top_radius = radius * 0.40
	hub.bottom_radius = radius * 0.44
	hub.height = 0.16
	hub.radial_segments = 20
	var hm := MeshInstance3D.new()
	hm.mesh = hub
	hm.rotation_degrees = Vector3(0, 0, 90)
	hm.layers = LAYER_EXTERIOR
	hm.material_override = Materials.body_colour("#4E5256:metal")
	g.add_child(hm)
	return g


## A folded pantograph.
##
## Not articulated and does not move: a raised one would put the collector head
## above the contact wire, which at catenary height is worse than a folded one.
func _pantograph(roof: String) -> Node3D:
	var g := Node3D.new()
	g.name = "Pantograph"
	var base_y := ROOF_Y + 0.10

	# Base frame with its four insulators.
	g.add_child(_box(Vector3(2.00, 0.09, 1.70), Vector3(0, base_y, 0), roof,
			LAYER_EXTERIOR))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			g.add_child(_disc(0.085, Vector3(sx * 0.76, base_y + 0.16,
					sz * 0.64), "#6E5A46", Vector3.UP))
			g.add_child(_disc(0.075, Vector3(sx * 0.76, base_y + 0.26,
					sz * 0.64), "#7A6650", Vector3.UP))

	# Folded arms: lower arms rising forward, upper arms folded back, with the
	# collector head lying low across the roof.
	for side in [-1.0, 1.0]:
		var lower := _box(Vector3(0.06, 0.06, 1.15),
				Vector3(side * 0.62, base_y + 0.42, -0.24), "#4A4D50",
				LAYER_EXTERIOR)
		lower.rotation_degrees = Vector3(-30, 0, 0)
		g.add_child(lower)
		var upper := _box(Vector3(0.05, 0.05, 1.05),
				Vector3(side * 0.62, base_y + 0.68, 0.26), "#4A4D50",
				LAYER_EXTERIOR)
		upper.rotation_degrees = Vector3(34, 0, 0)
		g.add_child(upper)
	g.add_child(_box(Vector3(1.60, 0.05, 0.12),
			Vector3(0, base_y + 0.86, 0.04), "#3A3D40", LAYER_EXTERIOR))
	# The horns at each end of the collector head.
	for side in [-1.0, 1.0]:
		var horn := _box(Vector3(0.05, 0.05, 0.26),
				Vector3(side * 0.80, base_y + 0.90, 0.14), "#3A3D40",
				LAYER_EXTERIOR)
		horn.rotation_degrees = Vector3(28, 0, 0)
		g.add_child(horn)
	return g


# --- headlights --------------------------------------------------------------

func _build_headlights() -> void:
	# The lamp faces sit on the yellow panel at z = -0.52 (leading end), so the
	# spots belong just inside that, not at the body face 1.3 m behind it.
	var tip := -0.56
	for side in [-1.0, 1.0]:
		var light := SpotLight3D.new()
		light.position = Vector3(side * 0.58, 1.40, tip)
		# Pitched down 6 degrees: at 130 m range a level beam puts its hot spot
		# above the horizon and lights nothing but the sky.
		light.rotation_degrees = Vector3(-6, 0, 0)
		light.light_color = Color(1.0, 0.96, 0.86)
		light.light_energy = HEADLIGHT_DAY
		light.spot_range = 160.0
		light.spot_angle = 22.0
		# A soft edge, so the beam has no hard rim on the ballast.
		light.spot_attenuation = 0.7
		light.shadow_enabled = false
		# Headlights belong to the outside of the train, and casting them from
		# inside the cab would light the desk from the wrong side.
		light.light_cull_mask = LAYER_WORLD | LAYER_EXTERIOR
		add_child(light)
		headlights.append(light)


## Dim the cab as night falls. `darkness` is 0 in daylight and 1 after civil
## twilight, from `SunPosition.darkness`.
func set_darkness(darkness: float) -> void:
	var d := clampf(darkness, 0.0, 1.0)
	if cab != null:
		cab.set_darkness(d)
	# The headlights come up as the sky goes down. Doing this on a curve rather
	# than a switch means dusk looks like dusk: the lamps are already lit while
	# there is still some light left, which is what a driver does.
	var energy := lerpf(HEADLIGHT_DAY, HEADLIGHT_NIGHT, d * d)
	for light in headlights:
		light.light_energy = energy


## Driver's eye position, in this node's local frame.
##
## The leading car's front face is at train-local z = 0, because the car is
## offset by half its length. So the eye sits at +EYE_FROM_FRONT, *behind* the
## front face: +Z is backwards in this frame.
func cab_eye_local() -> Vector3:
	return Vector3(CabInterior.EYE_X, CabInterior.EYE_Y,
			CabInterior.EYE_FROM_FRONT)


# --- mesh helpers ------------------------------------------------------------

## Points around a rounded rectangle at chainage `z`, counter-clockwise when
## viewed from +Z. Each corner contributes `arc_seg` points spanning 90 degrees,
## so the ring closes without a duplicated vertex.
static func _rr_ring(width: float, y0: float, y1: float, radius: float,
		arc_seg: int, z: float, top_radius := -1.0) -> Array:
	var hw := width * 0.5
	var r_bot := clampf(radius, 0.0, minf(hw, (y1 - y0) * 0.5))
	var r_top := r_bot if top_radius < 0.0 else \
			clampf(top_radius, 0.0, minf(hw, (y1 - y0) * 0.5))
	var pts: Array = []
	# Corner centres, bottom right, top right, top left, bottom left.
	var corners := [
		Vector2(hw - r_bot, y0 + r_bot),
		Vector2(hw - r_top, y1 - r_top),
		Vector2(-hw + r_top, y1 - r_top),
		Vector2(-hw + r_bot, y0 + r_bot),
	]
	var radii := [r_bot, r_top, r_top, r_bot]
	var start := [-PI * 0.5, 0.0, PI * 0.5, PI]
	for c in 4:
		for i in arc_seg:
			var a: float = float(start[c]) + (PI * 0.5) * (float(i) / float(arc_seg))
			var p: Vector2 = corners[c] + Vector2(cos(a), sin(a)) * float(radii[c])
			pts.append(Vector3(p.x, p.y, z))
	return pts


## Loft a tube through a list of closed rings, and cap both ends.
##
## Godot front-faces are clockwise seen from the viewer, so the quad winding is
## chosen so that a ring ordered counter-clockwise about +Z gives outward
## normals. `_tri` is the single place that winding is written down.
func _loft(rings: Array, colour: String, cap_start := true,
		cap_end := true, smooth := true) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	if not smooth:
		st.set_smooth_group(-1)

	for r in rings.size() - 1:
		var a: Array = rings[r]
		var b: Array = rings[r + 1]
		var n := a.size()
		for i in n:
			var j := (i + 1) % n
			_tri(st, a[i], b[i], b[j])
			_tri(st, a[i], b[j], a[j])

	# End caps. The winding has to follow which way is *outward*, not which end
	# of the list the ring is at: the nose loft runs forward and then back, so
	# its first ring is at the back and its last at the front. Choosing by index
	# inverted both caps of the body loft, which is invisible from outside -
	# back faces are culled - so the car was see-through end to end.
	for end in [0, rings.size() - 1]:
		if (end == 0 and not cap_start) or (end != 0 and not cap_end):
			continue
		var ring: Array = rings[end]
		var neighbour: Array = rings[1 if end == 0 else rings.size() - 2]
		var centre := Vector3.ZERO
		for p in ring:
			centre += p
		centre /= float(ring.size())
		var n := ring.size()
		var outward_negative_z := centre.z < _mean_z(neighbour)
		for i in n:
			var j := (i + 1) % n
			if outward_negative_z:
				_tri(st, centre, ring[i], ring[j])
			else:
				_tri(st, centre, ring[j], ring[i])

	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	if colour != "":
		mi.material_override = Materials.body_colour(colour)
	mi.layers = LAYER_EXTERIOR
	return mi


## Loft an open strip: no wrap between the last and first point, no caps.
func _loft_open(rings: Array, colour: String) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in rings.size() - 1:
		var a: Array = rings[r]
		var b: Array = rings[r + 1]
		for i in a.size() - 1:
			_tri(st, a[i], b[i], b[i + 1])
			_tri(st, a[i], b[i + 1], a[i + 1])
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = Materials.body_colour(colour)
	mi.layers = LAYER_EXTERIOR
	return mi


func _box(size: Vector3, pos: Vector3, colour: String,
		layer := LAYER_EXTERIOR) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.layers = layer
	if colour != "":
		mi.material_override = Materials.body_colour(colour)
	return mi


func _cylinder(radius: float, height: float, pos: Vector3,
		colour: String) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.rotation_degrees = Vector3(0, 0, 90)
	mi.layers = LAYER_EXTERIOR
	mi.material_override = Materials.body_colour(colour)
	return mi


static func _mean_z(ring: Array) -> float:
	var t := 0.0
	for p in ring:
		t += p.z
	return t / float(ring.size())


func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)
