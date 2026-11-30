class_name CabInterior
extends Node3D
## The MS96 driving cab, seen only by the driver's camera.
##
## ## What this is for
##
## The cab is half of how a driving game feels: it is on screen the whole
## time. The aim is the Hmmsim view - a believable desk filling the bottom of
## the frame, instruments you can actually read, and controls that move when
## you move the levers - rather than a set of coloured boxes.
##
## ## Layout
##
## The driver sits on the left, as in Belgium. Looking out:
##
##   - one large windscreen in a rubber gasket, slim pillars each side, a sun
##     blind housing across the top;
##   - a moulded desk the full width of the cab;
##   - in front of the driver, a raked instrument binnacle under an anti-glare
##     hood: brake gauge (brake pipe and brake cylinder), speedometer,
##     catenary voltmeter and traction ammeter, a row of warning lamps, and the
##     TBL1+ panel on its left;
##   - to the driver's left, the combined traction/brake controller, which
##     follows the on-screen levers;
##   - to the right, the ETCS-style DMI screen angled towards the driver, door
##     and horn buttons, the cab radio, and the red emergency button.
##
## Dial faces are drawn once in 2D (`DialFace`) and baked into textures, so
## they carry real numerals for the cost of a texture; the needles are meshes
## turned every frame. The DMI is a small live 2D viewport (`DmiDisplay`).
##
## ## Dimensions
##
## Car length, width and height are the verified figures from `ms96.json`. The
## heights of the windscreen, desk and console are ESTIMATED from photographs of
## the unit; replace them when a body drawing (monograph p.197, drawing
## C-6-073M) becomes available. The instrument set is typical of the class,
## not a panel-by-panel survey of one cab.

## VERIFIED. Repeated here so this file can be read on its own.
const CAR_LENGTH := 26.4
const CAR_WIDTH := 2.86
const ROOF_Y := 4.05
const FLOOR_Y := 1.10

## ESTIMATED. Driver's eye, relative to the car's front face.
const EYE_X := -0.40
const EYE_Y := 2.42
const EYE_FROM_FRONT := 1.58

## ESTIMATED. Windscreen aperture.
const SCREEN_SILL := 1.99
const SCREEN_HEAD := 3.30
const SCREEN_W := 2.44
const PILLAR_W := 0.10
## How far the cab volume runs back from the front face.
const CAB_DEPTH := 3.60
## The plane of the front wall and windscreen, back from the front face.
const SCREEN_D := 0.30

## Desk and binnacle, measured back from the front face.
const DESK_TOP := 1.88
const CONSOLE_Z := 0.62
const CONSOLE_H := 0.34

## Interior palette. Real MS96 cabs are mid-grey moulded plastics with a
## darker binnacle; the colours are chosen from photographs, not measured.
const WALL := "#B9BEC1:cabin"
const CEILING := "#C9CDCF:cabin"
const DESK := "#596168:cabin"
const DESK_TOP_COL := "#4B5359:cabin"
const BINNACLE := "#2D3237:cabin_dark"
const GASKET := "#111213:rubber_in"
const DARK := "#17191B:cabin_dark"
const METAL := "#8C9196:cabin_metal"

## Lamps: see `_lights`.
const FILL_DAY := 0.85
const FILL_NIGHT := 0.55
const DAY_ENERGY := 0.30
const DAY_NIGHT := 0.05

## Render layer the cab is drawn on, passed in rather than read from
## TrainVisual: the two files would otherwise reference each other.
var layer := 1 << 2

var _front := -CAR_LENGTH * 0.5
var _fill: OmniLight3D
var _day: OmniLight3D
var _disc_mesh: CylinderMesh

## The instrument binnacle's face. Everything on it is a child of this node.
var _console: Node3D
var _needles: Dictionary = {}
var _faces: Dictionary = {}
var _controller: Node3D
var _dmi: DmiDisplay
var _dmi_vp: SubViewport
var _door_lamps: Array[MeshInstance3D] = []
var _lamp_on: Material
var _lamp_off: Material


func build(layer_mask: int) -> void:
	layer = layer_mask
	_disc_mesh = CylinderMesh.new()
	_disc_mesh.top_radius = 1.0
	_disc_mesh.bottom_radius = 1.0
	_disc_mesh.height = 1.0
	_disc_mesh.radial_segments = 28
	_lamp_on = Materials.body_colour("#7CFF6A:lamp")
	_lamp_off = Materials.body_colour("#1F3A1C:cabin_dark")

	var hw := (CAR_WIDTH - 0.10) * 0.5
	_shell(hw)
	_windscreen(hw)
	_desk(hw)
	_binnacle()
	_right_desk()
	_controller_build()
	_wipers()
	_lights()


# --- shell ------------------------------------------------------------------

func _shell(hw: float) -> void:
	var back := _front + CAB_DEPTH
	var mid := (_front + back) * 0.5
	var w := hw * 2.0
	# Floor: ribbed rubber mat over steel.
	_box(self, Vector3(w, 0.05, CAB_DEPTH), Vector3(0, FLOOR_Y - 0.02, mid),
			"#2E3134:cabin")
	# Headlining, with a lighter lamp panel in it.
	_box(self, Vector3(w, 0.05, CAB_DEPTH - SCREEN_D),
			Vector3(0, ROOF_Y - 0.24, mid + SCREEN_D * 0.5), CEILING)
	_box(self, Vector3(0.9, 0.02, 0.5), Vector3(0, ROOF_Y - 0.27, _front + 1.9),
			"#F2F1EA:lamp_soft")

	# Side walls round a window each side.
	var win_y0 := 2.00
	var win_y1 := 3.00
	var win_d0 := 0.62
	for side in [-1.0, 1.0]:
		var x: float = side * hw
		_box(self, Vector3(0.08, win_y0 - FLOOR_Y, CAB_DEPTH),
				Vector3(x, (FLOOR_Y + win_y0) * 0.5, mid), WALL)
		_box(self, Vector3(0.08, ROOF_Y - 0.24 - win_y1, CAB_DEPTH),
				Vector3(x, (win_y1 + ROOF_Y - 0.24) * 0.5, mid), WALL)
		_box(self, Vector3(0.08, win_y1 - win_y0, win_d0 - SCREEN_D),
				Vector3(x, (win_y0 + win_y1) * 0.5,
				_front + (SCREEN_D + win_d0) * 0.5), WALL)
		# Rubber round the side window.
		for y in [win_y0, win_y1]:
			_box(self, Vector3(0.095, 0.05, CAB_DEPTH - win_d0),
					Vector3(x, y, _front + (win_d0 + CAB_DEPTH) * 0.5), GASKET)
		_box(self, Vector3(0.095, win_y1 - win_y0, 0.05),
				Vector3(x, (win_y0 + win_y1) * 0.5, _front + win_d0), GASKET)
		# Arm rest / side shelf under the window.
		_box(self, Vector3(0.16, 0.05, 1.4),
				Vector3(x - side * 0.10, win_y0 - 0.14, _front + 1.6), DESK)

	# Rear bulkhead with the door to the saloon.
	var door_w := 0.72
	var side_w := hw - door_w * 0.5
	for sgn in [-1.0, 1.0]:
		_box(self, Vector3(side_w, ROOF_Y - 0.24 - FLOOR_Y, 0.06),
				Vector3(sgn * (door_w * 0.5 + side_w * 0.5),
				(FLOOR_Y + ROOF_Y - 0.24) * 0.5, back), WALL)
	_box(self, Vector3(door_w, 0.08, 0.06), Vector3(0, FLOOR_Y + 2.10, back),
			WALL)
	_box(self, Vector3(door_w, 2.10, 0.04), Vector3(0, FLOOR_Y + 1.05,
			back + 0.02), "#7D8489:cabin")


func _windscreen(hw: float) -> void:
	var z := _front + SCREEN_D
	var top := ROOF_Y - 0.24
	# The front wall, as a flat annulus round the windscreen aperture: a
	# rectangle outside, a rounded rectangle inside.
	var outer := _rr_ring(hw * 2.0, FLOOR_Y, top, 0.0, 5, z)
	var inner := _rr_ring(SCREEN_W + 0.10, SCREEN_SILL - 0.05,
			SCREEN_HEAD + 0.05, 0.20, 5, z)
	add_child(_annulus(outer, inner, Vector3(0, 0, 1), WALL))
	# The gasket: a black rubber ring standing proud of the wall.
	var g_out := _rr_ring(SCREEN_W + 0.10, SCREEN_SILL - 0.05, SCREEN_HEAD + 0.05,
			0.20, 5, z + 0.035)
	var g_in := _rr_ring(SCREEN_W, SCREEN_SILL, SCREEN_HEAD, 0.16, 5, z + 0.035)
	add_child(_annulus(g_out, g_in, Vector3(0, 0, 1), GASKET))
	# The gasket's inner return, so it has depth.
	var g_back := _rr_ring(SCREEN_W, SCREEN_SILL, SCREEN_HEAD, 0.16, 5, z - 0.02)
	add_child(_tube([g_back, g_in], GASKET, true))

	# Sun blind roller housing across the top, and the blind pulled a little
	# way down - the detail every real cab photograph has.
	var roller := _cylinder(self, 0.05, SCREEN_W - 0.30,
			Vector3(0, SCREEN_HEAD - 0.02, z + 0.10), DARK, Vector3(1, 0, 0))
	roller.name = "SunBlind"
	_box(self, Vector3(SCREEN_W - 0.34, 0.10, 0.006),
			Vector3(-0.0, SCREEN_HEAD - 0.10, z + 0.06),
			"#2A2D24:blind")
	# Overhead console behind the screen head: destination setter and speaker.
	_box(self, Vector3(1.10, 0.20, 0.42),
			Vector3(0.45, top - 0.10, z + 0.36), "#A9AEB1:cabin")
	_box(self, Vector3(0.22, 0.08, 0.01),
			Vector3(0.30, top - 0.12, z + 0.575), "#0E1A0E:screen")


func _desk(hw: float) -> void:
	# The desk is a profile in (distance back from the front, height) extruded
	# across the cab: under the glass, back over the desk top, round a soft
	# front edge, and down the knee panel.
	var prof := PackedVector2Array([
		Vector2(SCREEN_D - 0.01, FLOOR_Y),
		Vector2(1.00, FLOOR_Y),
		Vector2(1.00, 1.60),
		Vector2(1.035, 1.70),
		Vector2(1.04, 1.79),
		Vector2(1.015, 1.845),
		Vector2(0.97, 1.87),
		Vector2(0.62, 1.89),
		Vector2(0.40, 1.93),
		Vector2(SCREEN_D - 0.01, 1.985),
	])
	add_child(_extrude(prof, -hw, hw, DESK))
	# A slightly darker inlay on the desk top where the hands rest.
	_box(self, Vector3(hw * 2.0 - 0.06, 0.008, 0.30),
			Vector3(0, 1.874, _front + 0.86), DESK_TOP_COL).rotation_degrees.x = 3.3
	# Foot well step.
	_box(self, Vector3(1.0, 0.12, 0.35), Vector3(-0.40, FLOOR_Y + 0.06,
			_front + 0.82), "#2A2D30:cabin")


# --- instruments ---------------------------------------------------------------

## The raked binnacle in front of the driver, and the instruments on it.
func _binnacle() -> void:
	var x0 := -1.14
	var x1 := 0.54
	# Face from C (near, low) to D (far, high).
	var c := Vector2(0.80, 1.915)
	var d := Vector2(0.58, 2.145)
	var prof := PackedVector2Array([
		Vector2(0.36, 1.92),
		Vector2(0.79, 1.885),
		c,
		d,
		Vector2(0.46, 2.165),
		Vector2(0.36, 2.06),
	])
	add_child(_extrude(prof, x0, x1, BINNACLE))

	# The console node sits on the face, x across, y up the face, z out of it.
	var up := Vector3(0, d.y - c.y, d.x - c.x).normalized()
	var normal := Vector3.RIGHT.cross(up)
	var mid := Vector3(0, (c.y + d.y) * 0.5, _front + (c.x + d.x) * 0.5)
	_console = Node3D.new()
	_console.name = "Console"
	_console.transform = Transform3D(Basis(Vector3.RIGHT, up, normal),
			mid + normal * 0.004)
	add_child(_console)
	var face_len := c.distance_to(d)

	# Face plate, slightly lighter than the moulding so the gauges sit in a
	# panel, and the anti-glare hood over the top edge.
	_cbox(Vector3(x1 - x0 - 0.04, face_len - 0.03, 0.006),
			Vector3((x0 + x1) * 0.5, 0, 0.0), "#24282C:cabin_dark")
	var hood := _cbox(Vector3(x1 - x0 + 0.02, 0.022, 0.16),
			Vector3((x0 + x1) * 0.5, face_len * 0.5 + 0.004, 0.07), BINNACLE)
	hood.rotation_degrees.x = -12.0

	# Gauges. Positions are on the face plate, metres from its centre. The
	# speedometer is straight ahead of the driver's eye (x = -0.40).
	_gauge("speed", Vector2(-0.40, -0.005), 0.108,
			{"v_max": 160.0, "major": 20.0, "minor": 5.0, "caption": "km/h"})
	_gauge("brake", Vector2(-0.73, -0.01), 0.078,
			{"v_max": 10.0, "major": 1.0, "minor": 0.5, "caption": "bar",
			"caption2": "CG  CF", "label_every": 2})
	_gauge("kv", Vector2(-0.99, 0.03), 0.056,
			{"v_max": 4.0, "major": 1.0, "minor": 0.5, "caption": "kV",
			"bands": [[3.6, 4.0, Color(0.8, 0.1, 0.1)]]})
	_gauge("amp", Vector2(0.44, 0.03), 0.056,
			{"v_min": -1000.0, "v_max": 1000.0, "major": 500.0, "minor": 250.0,
			"caption": "A", "label_every": 2})
	# The brake gauge has two needles: red brake cylinder over white brake pipe.
	_needle("bp", Vector2(-0.73, -0.01), 0.068, "#F3F1E8:needle")
	_needle("bc", Vector2(-0.73, -0.01), 0.060, "#E0241B:needle")
	_needle("speed", Vector2(-0.40, -0.005), 0.096, "#F6F3EA:needle")
	_needle("kv", Vector2(-0.99, 0.03), 0.048, "#F3F1E8:needle")
	_needle("amp", Vector2(0.44, 0.03), 0.048, "#F3F1E8:needle")
	# Line-speed marker on the speedometer's rim.
	_pip("limit", Vector2(-0.40, -0.005), 0.103, "#FF8A00:lamp")

	# Warning lamps along the top edge: traction, brake, doors, pantograph...
	var lamp_cols := ["#FF2A1A", "#FFB000", "#2EE36B", "#2EE36B", "#4FA8FF",
			"#FFB000", "#FF2A1A", "#F4F4F4"]
	for i in lamp_cols.size():
		var lx := -0.98 + float(i) * 0.07
		var lamp := _cdisc(Vector3(lx, 0.135, 0.008), 0.013, 0.012,
				lamp_cols[i] + (":lamp" if i in [2, 3] else ":cabin_dark"))
		if i in [2, 3]:
			_door_lamps.append(lamp)

	# The DMI, set into the binnacle right of the speedometer and turned a
	# little towards the driver.
	var dmi_root := Node3D.new()
	dmi_root.name = "DMI"
	dmi_root.position = Vector3(0.10, 0.0, 0.012)
	dmi_root.rotation_degrees = Vector3(0.0, 12.0, 0.0)
	_console.add_child(dmi_root)
	_box(dmi_root, Vector3(0.36, 0.28, 0.035), Vector3(0, 0, 0.0), DARK)
	_dmi_vp = SubViewport.new()
	_dmi_vp.size = Vector2i(480, 360)
	_dmi_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_dmi = DmiDisplay.new()
	_dmi.size = Vector2(480, 360)
	_dmi_vp.add_child(_dmi)
	add_child(_dmi_vp)
	var scr := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.304, 0.228)
	scr.mesh = q
	scr.position = Vector3(-0.012, 0, 0.0185)
	scr.layers = layer
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.albedo_texture = _dmi_vp.get_texture()
	sm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	scr.material_override = sm
	dmi_root.add_child(scr)
	for i in 4:
		_box(dmi_root, Vector3(0.020, 0.034, 0.010),
				Vector3(0.160, 0.08 - float(i) * 0.05, 0.020), "#3A3F44:cabin")


## A gauge on the console: bezel, printed face, glass, hub.
func _gauge(key: String, at: Vector2, r: float, spec: Dictionary) -> void:
	_cdisc(Vector3(at.x, at.y, 0.006), r + 0.012, 0.014, METAL)
	_cdisc(Vector3(at.x, at.y, 0.012), r + 0.004, 0.004, "#0A0B0C:cabin_dark")
	var face := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(r * 2.0, r * 2.0)
	face.mesh = q
	face.position = Vector3(at.x, at.y, 0.0145)
	face.layers = layer
	face.material_override = _dial_material(key, 512 if key == "speed" else 256,
			spec)
	_console.add_child(face)
	_faces[key] = face
	_cdisc(Vector3(at.x, at.y, 0.026), r * 0.09, 0.008, "#202224:cabin_dark")


func _needle(key: String, at: Vector2, length: float, colour: String,
		width := 0.006, tail := 0.22) -> void:
	var pivot := Node3D.new()
	pivot.position = Vector3(at.x, at.y, 0.022)
	_console.add_child(pivot)
	var n := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = Vector3(length * (1.0 + tail), width, 0.003)
	n.mesh = b
	n.position = Vector3(length * (1.0 - tail) * 0.5, 0, 0)
	n.layers = layer
	n.material_override = Materials.body_colour(colour)
	pivot.add_child(n)
	_needles[key] = pivot


## A short marker on the rim of a dial, turned like a needle.
func _pip(key: String, at: Vector2, radius: float, colour: String) -> void:
	var pivot := Node3D.new()
	pivot.position = Vector3(at.x, at.y, 0.021)
	_console.add_child(pivot)
	var n := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = Vector3(0.016, 0.009, 0.004)
	n.mesh = b
	n.position = Vector3(radius, 0, 0)
	n.layers = layer
	n.material_override = Materials.body_colour(colour)
	pivot.add_child(n)
	_needles[key] = pivot


## A printed dial face, drawn once in a SubViewport and baked to a mipmapped
## texture on the next frame.
func _dial_material(key: String, px: int, spec: Dictionary) -> Material:
	var vp := SubViewport.new()
	vp.size = Vector2i(px, px)
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	vp.transparent_bg = true
	var df := DialFace.new()
	df.size = Vector2(px, px)
	for k in spec.keys():
		df.set(k, spec[k])
	vp.add_child(df)
	add_child(vp)
	var m := StandardMaterial3D.new()
	m.albedo_texture = vp.get_texture()
	m.roughness = 0.35
	m.emission_enabled = true
	m.emission_texture = vp.get_texture()
	m.emission_energy_multiplier = 0.35
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	# The face is round; the quad's corners are transparent.
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.5
	_bake_later(vp, m)
	return m


func _bake_later(vp: SubViewport, m: StandardMaterial3D) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	if not is_instance_valid(vp):
		return
	var img := vp.get_texture().get_image()
	if img == null or img.is_empty():
		return
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	m.albedo_texture = tex
	m.emission_texture = tex
	vp.queue_free()


## The right-hand desk: DMI, buttons, radio, emergency button.
func _right_desk() -> void:
	var prof := PackedVector2Array([
		Vector2(0.36, 1.92),
		Vector2(0.74, 1.89),
		Vector2(0.76, 1.915),
		Vector2(0.56, 2.07),
		Vector2(0.42, 2.09),
		Vector2(0.36, 2.02),
	])
	add_child(_extrude(prof, 0.58, 1.30, BINNACLE))

	# Button strip on the raked face: doors left, doors right, horn.
	var face_root := Node3D.new()
	var c := Vector2(0.76, 1.915)
	var d := Vector2(0.56, 2.07)
	var up := Vector3(0, d.y - c.y, d.x - c.x).normalized()
	face_root.transform = Transform3D(Basis(Vector3.RIGHT, up,
			Vector3.RIGHT.cross(up)), Vector3(0, (c.y + d.y) * 0.5,
			_front + (c.x + d.x) * 0.5))
	add_child(face_root)
	var btns := [["#2EE36B", 0.95], ["#2EE36B", 1.04], ["#FFFFFF", 1.14],
			["#FFB000", 1.23]]
	# TBL1+ panel: a small black box with its acknowledge button and lamps.
	_box(face_root, Vector3(0.20, 0.13, 0.03), Vector3(0.74, -0.005, 0.016), DARK)
	for i in 3:
		_cyl_on(face_root, Vector3(0.68 + float(i) * 0.04, 0.035, 0.034), 0.011,
				0.01, ["#FFB000:lamp", "#1A1A1A:cabin_dark", "#2E6FFF:lamp"][i])
	_cyl_on(face_root, Vector3(0.80, -0.02, 0.034), 0.026, 0.02, "#E8C21A:cabin_dark")
	_cyl_on(face_root, Vector3(0.80, -0.02, 0.046), 0.019, 0.006, "#FFE14A:cabin_dark")
	for b in btns:
		_cyl_on(face_root, Vector3(float(b[1]), -0.02, 0.012), 0.024, 0.02,
				METAL)
		_cyl_on(face_root, Vector3(float(b[1]), -0.02, 0.026), 0.019, 0.012,
				str(b[0]) + ":cabin_dark")

	# Emergency mushroom on the desk top, right of the DMI.
	_cylinder(self, 0.035, 0.05, Vector3(1.02, 1.915, _front + 0.86),
			"#D7C21C:cabin", Vector3.UP)
	_cylinder(self, 0.045, 0.035, Vector3(1.02, 1.955, _front + 0.86),
			"#C8161B:cabin_dark", Vector3.UP)
	# Cab radio (GSM-R) handset cradle, left on the dash under the glass.
	_box(self, Vector3(0.26, 0.11, 0.16), Vector3(0.92, 2.04, _front + 0.44),
			"#25292D:cabin")
	_box(self, Vector3(0.12, 0.05, 0.005), Vector3(0.88, 2.07, _front + 0.523),
			"#2E5E8E:screen")
	# Timetable / tablet holder on the left desk wing.
	var tab := _box(self, Vector3(0.24, 0.17, 0.012),
			Vector3(-0.98, 1.98, _front + 0.98), "#16181A:cabin_dark")
	tab.rotation_degrees.x = -62.0


## The combined traction / brake controller, left of the driver.
func _controller_build() -> void:
	var base := Vector3(-0.92, 1.89, _front + 0.88)
	_box(self, Vector3(0.14, 0.05, 0.26), base + Vector3(0, 0.02, 0), DARK)
	# The gate: a slot in the base the lever runs along.
	_box(self, Vector3(0.025, 0.006, 0.22), base + Vector3(0, 0.048, 0),
			"#050505:cabin_dark")
	_controller = Node3D.new()
	_controller.name = "Controller"
	_controller.position = base + Vector3(0, 0.04, 0)
	add_child(_controller)
	_cylinder(_controller, 0.011, 0.20, Vector3(0, 0.10, 0), METAL, Vector3.UP)
	# T-handle grip.
	_cylinder(_controller, 0.015, 0.085, Vector3(0, 0.205, 0), "#1A1C1E:cabin_dark",
			Vector3(1, 0, 0))
	# Dead-man / vigilance button on top of the grip.
	_cylinder(_controller, 0.013, 0.012, Vector3(0.05, 0.215, 0), "#C8C8C8:cabin",
			Vector3(1, 0, 0))


## The wipers, outside the glass, seen from inside.
func _wipers() -> void:
	var z := _front + SCREEN_D - 0.06
	for xs in [-0.45, 0.55]:
		for part in [[0.022, 0.70], [0.014, 0.86]]:
			var w := _box(self, Vector3(float(part[0]), float(part[1]), 0.015),
					Vector3.ZERO, "#0D0E0F:cabin_dark")
			var ang := deg_to_rad(-84.0)
			var half: float = float(part[1]) * 0.5
			w.position = Vector3(float(xs) + sin(-ang) * half,
					SCREEN_SILL + 0.03 + cos(ang) * half, z)
			w.rotation = Vector3(0, 0, ang)


func _lights() -> void:
	# Ceiling lamp over the desk. The cab volume is lit by the sky ambient as
	# well now, so this is a fill rather than the only light.
	_fill = OmniLight3D.new()
	_fill.name = "CabFill"
	_fill.position = Vector3(0.0, ROOF_Y - 0.30, _front + 2.1)
	_fill.light_color = Color(1.0, 0.97, 0.93)
	_fill.light_energy = FILL_DAY
	_fill.omni_range = 5.0
	_fill.omni_attenuation = 1.0
	_fill.shadow_enabled = false
	_fill.light_cull_mask = layer
	add_child(_fill)
	# Daylight through the windscreen, from ahead and above.
	_day = OmniLight3D.new()
	_day.name = "CabDaylight"
	_day.position = Vector3(0.0, SCREEN_HEAD - 0.2, _front - 0.6)
	_day.light_color = Color(0.88, 0.92, 1.0)
	_day.light_energy = DAY_ENERGY
	_day.omni_range = 8.0
	_day.omni_attenuation = 1.0
	_day.shadow_enabled = false
	_day.light_cull_mask = layer
	add_child(_day)


## Dim the cab as night falls. `darkness` is 0 in daylight and 1 after civil
## twilight, from `SunPosition.darkness`.
func set_darkness(darkness: float) -> void:
	if _fill == null:
		return
	var d := clampf(darkness, 0.0, 1.0)
	_fill.light_energy = lerpf(FILL_DAY, FILL_DAY * FILL_NIGHT, d)
	_fill.light_color = Color(1.0, 0.97, 0.93).lerp(Color(1.0, 0.84, 0.62), d)
	_day.light_energy = lerpf(DAY_ENERGY, DAY_ENERGY * DAY_NIGHT, d)


# --- live state -------------------------------------------------------------

## Drive the instruments from the simulation. Called every frame.
##
## Brake pipe and cylinder pressures are derived from the brake step, not
## simulated pneumatically: 5.0 bar pipe released, a 1.5 bar drop at full
## service and venting on emergency, and cylinder pressure proportional to the
## demand up to 3.8 bar. ESTIMATED, typical of the class.
func update_instruments(kmh: float, limit_kmh: float, power: int, brake: float,
		emergency: bool, traction_n: float, v_ms: float, doors_open: bool,
		clock: String, tgt_kmh := -1.0, tgt_dist := -1.0, sys := "ETCS",
		msg := "") -> void:
	if _console == null:
		return
	var bp := 0.0 if emergency else 5.0 - 1.5 * brake
	var bc := 3.8 if emergency else 3.8 * brake
	var amps := traction_n * maxf(v_ms, 1.5) / 3000.0 * (1.0 if power > 0 else 0.0)
	_set_needle("speed", kmh, 0.0, 160.0)
	_set_needle("limit", limit_kmh, 0.0, 160.0)
	_set_needle("bp", bp, 0.0, 10.0)
	_set_needle("bc", bc, 0.0, 10.0)
	_set_needle("kv", 3.25, 0.0, 4.0)
	_set_needle("amp", clampf(amps, -1000.0, 1000.0), -1000.0, 1000.0)
	if _controller != null:
		# As on the MS96: push the handle forward (away from the driver) for
		# traction, P7 all the way forward; pull it back for the brake, EB
		# fully back. Negative rotation about x tips the top away from the
		# driver.
		var ang := 0.0
		if emergency:
			ang = 38.0
		elif power > 0:
			ang = -4.5 * float(power)
		else:
			ang = 30.0 * brake
		_controller.rotation_degrees.x = ang
	for l in _door_lamps:
		l.material_override = _lamp_on if doors_open else _lamp_off
	if _dmi != null:
		_dmi.set_state(kmh, limit_kmh, tgt_kmh, tgt_dist, clock, sys, msg)


func _set_needle(key: String, v: float, v_min: float, v_max: float) -> void:
	var p: Node3D = _needles.get(key)
	if p == null:
		return
	var t := clampf((v - v_min) / (v_max - v_min), 0.0, 1.0)
	# DialFace draws clockwise in screen space from 135 degrees; on the
	# console's face (y up) that is the negated angle.
	p.rotation.z = -deg_to_rad(135.0 + 270.0 * t)


# --- mesh helpers -------------------------------------------------------------

func _mat(spec: String) -> Material:
	return Materials.body_colour(spec)


func _box(parent: Node3D, size: Vector3, pos: Vector3, colour: String) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.layers = layer
	mi.material_override = _mat(colour)
	parent.add_child(mi)
	return mi


## A box on the console face.
func _cbox(size: Vector3, pos: Vector3, colour: String) -> MeshInstance3D:
	return _box(_console, size, pos, colour)


## A disc on the console face, axis out of the face.
func _cdisc(pos: Vector3, radius: float, height: float, colour: String) -> MeshInstance3D:
	return _cyl_on(_console, pos, radius, height, colour)


func _cyl_on(parent: Node3D, pos: Vector3, radius: float, height: float,
		colour: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _disc_mesh
	mi.scale = Vector3(radius, height, radius)
	mi.position = pos
	mi.rotation_degrees = Vector3(90, 0, 0)
	mi.layers = layer
	mi.material_override = _mat(colour)
	parent.add_child(mi)
	return mi


func _cylinder(parent: Node3D, radius: float, length: float, pos: Vector3,
		colour: String, axis: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _disc_mesh
	mi.scale = Vector3(radius, length, radius)
	mi.position = pos
	if absf(axis.z) > 0.9:
		mi.rotation_degrees = Vector3(90, 0, 0)
	elif absf(axis.x) > 0.9:
		mi.rotation_degrees = Vector3(0, 0, 90)
	mi.layers = layer
	mi.material_override = _mat(colour)
	parent.add_child(mi)
	return mi


## Points round a rounded rectangle at z, counter-clockwise seen from +Z.
static func _rr_ring(width: float, y0: float, y1: float, radius: float,
		arc_seg: int, z: float) -> Array:
	var hw := width * 0.5
	var r := clampf(radius, 0.0, minf(hw, (y1 - y0) * 0.5))
	var corners := [Vector2(hw - r, y0 + r), Vector2(hw - r, y1 - r),
			Vector2(-hw + r, y1 - r), Vector2(-hw + r, y0 + r)]
	var start := [-PI * 0.5, 0.0, PI * 0.5, PI]
	var pts: Array = []
	for c in 4:
		for i in arc_seg + 1:
			var a: float = float(start[c]) + (PI * 0.5) * float(i) / float(arc_seg)
			var p: Vector2 = corners[c] + Vector2(cos(a), sin(a)) * r
			pts.append(Vector3(p.x, p.y, z))
	return pts


## Add a triangle whose front face points along `out`. Godot's front face
## normal is -(b - a) x (c - a), so the winding is chosen to match.
static func _tri_out(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3,
		out: Vector3) -> void:
	var n := -(b - a).cross(c - a)
	if n.dot(out) < 0.0:
		var t := b
		b = c
		c = t
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)


func _finish(st: SurfaceTool, colour: String) -> MeshInstance3D:
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.layers = layer
	mi.material_override = _mat(colour)
	return mi


## A flat ring between two closed rings of equal point count, facing `out`.
func _annulus(outer: Array, inner: Array, out: Vector3, colour: String) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var n := outer.size()
	for i in n:
		var j := (i + 1) % n
		_tri_out(st, outer[i], outer[j], inner[j], out)
		_tri_out(st, outer[i], inner[j], inner[i], out)
	return _finish(st, colour)


## A tube between rings; faces point inward (towards the ring's centre) when
## `inward`, which is what a gasket's inner return wants.
func _tube(rings: Array, colour: String, inward: bool) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	for r in rings.size() - 1:
		var a: Array = rings[r]
		var b: Array = rings[r + 1]
		var centre := Vector3.ZERO
		for p in a:
			centre += p
		centre /= float(a.size())
		var n := a.size()
		for i in n:
			var j := (i + 1) % n
			var m: Vector3 = (a[i] + a[j]) * 0.5
			var out := Vector3(m.x - centre.x, m.y - centre.y, 0.0).normalized()
			if inward:
				out = -out
			_tri_out(st, a[i], b[i], b[j], out)
			_tri_out(st, a[i], b[j], a[j], out)
	return _finish(st, colour)


## Extrude a closed profile given as (distance back from front, height) across
## the cab from x0 to x1, with end caps. Flat shaded: these are moulded panels
## with crisp edges.
func _extrude(prof: PackedVector2Array, x0: float, x1: float,
		colour: String) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	# Orientation of the profile, so edge normals point out of it.
	var area := 0.0
	for i in prof.size():
		var p := prof[i]
		var q := prof[(i + 1) % prof.size()]
		area += p.x * q.y - q.x * p.y
	var ccw := area > 0.0
	var to3 := func(p: Vector2, x: float) -> Vector3:
		return Vector3(x, p.y, _front + p.x)
	for i in prof.size():
		var p := prof[i]
		var q := prof[(i + 1) % prof.size()]
		var e := q - p
		var n2 := Vector2(e.y, -e.x) if ccw else Vector2(-e.y, e.x)
		var out := Vector3(0, n2.y, n2.x)
		var a: Vector3 = to3.call(p, x0)
		var b: Vector3 = to3.call(q, x0)
		var c: Vector3 = to3.call(q, x1)
		var d: Vector3 = to3.call(p, x1)
		_tri_out(st, a, b, c, out)
		_tri_out(st, a, c, d, out)
	var tris := Geometry2D.triangulate_polygon(prof)
	for k in range(0, tris.size(), 3):
		for side in [[x0, Vector3(-1, 0, 0)], [x1, Vector3(1, 0, 0)]]:
			_tri_out(st, to3.call(prof[tris[k]], side[0]),
					to3.call(prof[tris[k + 1]], side[0]),
					to3.call(prof[tris[k + 2]], side[0]), side[1])
	return _finish(st, colour)
