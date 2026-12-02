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
## The driver sits in the middle, as in the MS96. Looking out, from a cab
## render Ian annotated:
##
##   - left wing, turned in: two rows of white switches with the start key,
##     the "3 kV" plate (the 501-547 single-voltage units), lamps and buttons;
##     the TBL1+ receiver stands on top, its yellow key the acknowledgement;
##   - centre panel: traction notch display, catenary voltmeter, square
##     0-170 km/h speedometer and brake-pipe gauge on top; ammeter, buttons and
##     brake-cylinder gauge below; horn lever, red mushroom and switches on the
##     bottom ledge;
##   - right wing, turned in: the warning lamp field, air-conditioning knobs and
##     the GSM-R radio;
##   - on the desk: the reverser on the left, the traction/brake lever right of
##     centre, a teal mushroom far left.
##
## Dial faces are drawn once in 2D (`DialFace`) and baked into textures, so
## they carry real numerals for the cost of a texture; the needles are meshes
## turned every frame. The GSM-R screen is drawn once and baked (`GsmrScreen`).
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
const EYE_X := 0.0
const EYE_Y := 2.72
const EYE_FROM_FRONT := 2.05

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
const SHELF := "#7A8085:cabin"
const PANEL_BODY := "#2A3035:cabin"
const PANEL_FACE := "#30373D:cabin"

## Panel geometry, ESTIMATED from cab pictures: the raked face runs from its
## bottom edge on the desk to its top edge under the glass, as (distance back
## from the front face, height). The wings turn in towards the driver.
const PANEL_BOTTOM := Vector2(0.73, 1.905)
const PANEL_TOP := Vector2(0.45, 2.17)
const CENTRE_W := 0.80
const WING_W := 0.72
const WING_YAW := 24.0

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
var _left_panel: Node3D
var _right_panel: Node3D
var _notch_segments: Array[MeshInstance3D] = []
var _notch_digit := -1
var _horn_lever: Node3D
var _reverser: Node3D
var _tbl_ack: MeshInstance3D
var _tbl_lamp: MeshInstance3D
var _tbl_red_round: MeshInstance3D
## Warning lamp field: Vector2i(col, row) -> {node, hex}.
var _warning := {}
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
	_panels()
	_tbl_unit()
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
	# across the cab: a flat light-grey shelf the driver's hands rest on, a soft
	# front edge, and the knee panel down to the floor. The instrument panels
	# stand on its far half.
	var prof := PackedVector2Array([
		Vector2(SCREEN_D - 0.01, FLOOR_Y),
		Vector2(1.10, FLOOR_Y),
		Vector2(1.10, 1.78),
		Vector2(1.13, 1.84),
		Vector2(1.115, 1.89),
		Vector2(1.07, 1.905),
		Vector2(0.60, 1.905),
		Vector2(SCREEN_D - 0.01, 1.96),
	])
	add_child(_extrude(prof, -hw, hw, SHELF))
	# Knee panel, darker, so the shelf reads as a separate surface.
	_box(self, Vector3(hw * 2.0 - 0.04, 0.62, 0.01),
			Vector3(0, 1.48, _front + 1.106), DESK)
	# Foot well step.
	_box(self, Vector3(1.0, 0.12, 0.35), Vector3(0.0, FLOOR_Y + 0.06,
			_front + 0.82), "#2A2D30:cabin")


# --- instrument panels -------------------------------------------------------

## The three raked panels, as on the MS96: a centre panel straight ahead of the
## driver with the gauges, and a wing each side turned in towards the driver -
## switches and the TBL1+ unit on the left, warning lamps and the GSM-R radio
## on the right.
func _panels() -> void:
	var c := PANEL_BOTTOM
	var d := PANEL_TOP
	var up := Vector3(0, d.y - c.y, d.x - c.x).normalized()
	var normal := Vector3.RIGHT.cross(up)
	var mid := Vector3(0, (c.y + d.y) * 0.5, _front + (c.x + d.x) * 0.5)
	var face_len := c.distance_to(d)
	var half := CENTRE_W * 0.5
	var rake := Basis(Vector3.RIGHT, up, normal)

	_console = _panel("Console", Transform3D(rake, mid), CENTRE_W, face_len)
	_centre_instruments()

	var yaw := deg_to_rad(WING_YAW)
	var lt := Transform3D(Basis(Vector3.UP, yaw) * rake,
			Vector3(-half, mid.y, mid.z) + Basis(Vector3.UP, yaw) * Vector3(-WING_W * 0.5, 0, 0))
	_left_panel = _panel("ConsoleLeft", lt, WING_W, face_len)
	_left_instruments()

	var rt := Transform3D(Basis(Vector3.UP, -yaw) * rake,
			Vector3(half, mid.y, mid.z) + Basis(Vector3.UP, -yaw) * Vector3(WING_W * 0.5, 0, 0))
	_right_panel = _panel("ConsoleRight", rt, WING_W, face_len)
	_right_instruments()


## One raked panel: a body behind the face, a face plate, and a node in the
## face's own frame (x across, y up the face, z out of it) to build on.
func _panel(node_name: String, xf: Transform3D, w: float, face_len: float) -> Node3D:
	var p := Node3D.new()
	p.name = node_name
	p.transform = xf
	add_child(p)
	# Body: deep enough to reach down into the desk and forward under the glass,
	# so its top surface is the panel's top cover.
	_box(p, Vector3(w, face_len, 0.32), Vector3(0, 0, -0.162), PANEL_BODY)
	_box(p, Vector3(w - 0.03, face_len - 0.03, 0.006), Vector3(0, 0, 0.0), PANEL_FACE)
	# A slim lip along the top edge.
	_box(p, Vector3(w, 0.014, 0.03), Vector3(0, face_len * 0.5, 0.012), PANEL_BODY)
	return p


## Centre panel: traction notch display, catenary voltmeter, speedometer and
## brake-pipe gauge on top; ammeter, buttons and brake-cylinder gauge below;
## horn lever, a red mushroom and small switches along the bottom ledge.
func _centre_instruments() -> void:
	# (10) Traction notch indicator: red figures in a black window.
	_cbox(Vector3(0.06, 0.10, 0.02), Vector3(-0.335, 0.085, 0.010), DARK)
	_cbox(Vector3(0.042, 0.07, 0.004), Vector3(-0.335, 0.085, 0.021), "#050506:screen")
	# A seven-segment digit, slanted like an LCD/LED display font: every
	# segment is there, the unlit ones faintly visible as on the real unit.
	_notch_segments = _seven_segment(_console, Vector3(-0.335, 0.085, 0.028), 0.056)
	_set_digit(0)

	# (11) Catenary voltmeter, 0-4 kV.
	_gauge("kv", Vector2(-0.215, 0.088), 0.062,
			{"v_max": 4.0, "major": 1.0, "minor": 0.5, "caption": "kV",
			"square": true, "bands": [[3.6, 4.0, Color(0.8, 0.1, 0.1)]]}, true)
	_needle("kv", Vector2(-0.215, 0.088), 0.052, "#F3F1E8:needle")
	# (12) Speedometer, square, 0-170 with figures to 160.
	_gauge("speed", Vector2(0.0, 0.068), 0.095,
			{"v_max": 170.0, "major": 20.0, "minor": 5.0, "caption": "km/h",
			"square": true}, true)
	_needle("speed", Vector2(0.0, 0.068), 0.085, "#F6F3EA:needle")
	# (13) Brake pipe pressure, round.
	_gauge("bp", Vector2(0.215, 0.092), 0.056,
			{"v_max": 10.0, "major": 1.0, "minor": 0.5, "caption": "bar",
			"caption2": "CG", "label_every": 2})
	_needle("bp", Vector2(0.215, 0.092), 0.048, "#E0241B:needle")
	# (14) Traction ammeter, square.
	_gauge("amp", Vector2(-0.215, -0.072), 0.058,
			{"v_min": -1000.0, "v_max": 1000.0, "major": 500.0, "minor": 250.0,
			"caption": "A", "label_every": 2, "square": true}, true)
	_needle("amp", Vector2(-0.215, -0.072), 0.050, "#F3F1E8:needle")
	# (15) Buttons: black, black, red, black, black.
	for i in 5:
		var bx := -0.09 + float(i) * 0.045
		if i == 2:
			_cbox(Vector3(0.028, 0.028, 0.014), Vector3(bx, -0.085, 0.008), "#B3161B:cabin_dark")
		else:
			_cdisc(Vector3(bx, -0.085, 0.008), 0.014, 0.012, "#151617:cabin_dark")
	# (16) Brake cylinder pressure, small round.
	_gauge("bc", Vector2(0.215, -0.068), 0.040,
			{"v_max": 6.0, "major": 1.0, "minor": 0.5, "caption": "bar",
			"caption2": "CF"})
	_needle("bc", Vector2(0.215, -0.068), 0.034, "#E0241B:needle")

	# Bottom ledge, a lighter strip.
	_cbox(Vector3(CENTRE_W - 0.04, 0.05, 0.008), Vector3(0, -0.165, 0.006), "#4E565D:cabin")
	# (17) Horn lever: forward high tone, back low tone.
	_cdisc(Vector3(-0.33, -0.165, 0.012), 0.016, 0.008, METAL)
	_horn_lever = Node3D.new()
	_horn_lever.position = Vector3(-0.33, -0.165, 0.014)
	_console.add_child(_horn_lever)
	var stem := _box(_horn_lever, Vector3(0.008, 0.008, 0.05), Vector3(0, 0, 0.025), METAL)
	stem.name = "HornStem"
	_box(_horn_lever, Vector3(0.016, 0.016, 0.022), Vector3(0, 0, 0.055), "#1A1C1E:cabin_dark")
	# (18) Red mushroom.
	_cdisc(Vector3(-0.255, -0.165, 0.012), 0.014, 0.010, "#2A2D30:cabin_dark")
	_cdisc(Vector3(-0.255, -0.165, 0.024), 0.022, 0.012, "#C8161B:cabin_dark")
	# (19) Small switches and knobs.
	for i in 8:
		var sx := -0.15 + float(i) * 0.06
		if i % 3 == 1:
			_cdisc(Vector3(sx, -0.165, 0.016), 0.012, 0.018, "#151617:cabin_dark")
		else:
			_cdisc(Vector3(sx, -0.165, 0.011), 0.010, 0.006, METAL)
			var t := _cbox(Vector3(0.007, 0.007, 0.03), Vector3(sx, -0.158, 0.026),
					"#151617:cabin_dark")
			t.rotation_degrees.x = 25.0


## Left wing: the white switch block and the start key, the 3 kV plate, lamps
## and buttons; the TBL1+ unit stands on top of it.
func _left_instruments() -> void:
	var p := _left_panel
	# (4) Switch block: two rows of seven white rocker switches with a white
	# legend strip between them.
	_box(p, Vector3(0.27, 0.15, 0.012), Vector3(0.03, 0.088, 0.006), "#202427:cabin_dark")
	_box(p, Vector3(0.25, 0.022, 0.004), Vector3(0.03, 0.088, 0.017), "#D8DADB:cabin")
	for row in [0.135, 0.040]:
		for i in 7:
			var sw := _box(p, Vector3(0.022, 0.036, 0.016),
					Vector3(-0.075 + float(i) * 0.035, float(row), 0.020), "#E4E6E6:cabin")
			sw.rotation_degrees.x = -10.0
	# (5) The key that switches the unit on.
	_cyl_on(p, Vector3(0.235, 0.125, 0.010), 0.024, 0.012, METAL)
	_cyl_on(p, Vector3(0.235, 0.125, 0.018), 0.012, 0.008, "#151617:cabin_dark")
	var key := _box(p, Vector3(0.060, 0.012, 0.010), Vector3(0.265, 0.125, 0.026), "#2B2E31:cabin_dark")
	key.rotation_degrees.z = 8.0
	# (3) The voltage plate: these are the 3 kV single-voltage units (501-547).
	_box(p, Vector3(0.13, 0.095, 0.010), Vector3(-0.235, -0.085, 0.006), "#0B0C0D:cabin_dark")
	var kv := Label3D.new()
	kv.text = "3 kV"
	kv.font_size = 128
	kv.pixel_size = 0.036 / (128.0 * 0.72)
	kv.modulate = Color(0.95, 0.95, 0.95)
	kv.outline_modulate = Color(0.95, 0.95, 0.95)
	kv.outline_size = 8
	kv.shaded = true
	kv.double_sided = false
	kv.layers = layer
	kv.position = Vector3(-0.235, -0.085, 0.017)
	p.add_child(kv)
	# (6) Lamp row: red, a dark legend strip, then red, green, yellow.
	_box(p, Vector3(0.040, 0.022, 0.008), Vector3(-0.10, -0.030, 0.006), "#9C1A16:cabin_dark")
	_box(p, Vector3(0.11, 0.016, 0.006), Vector3(-0.015, -0.030, 0.005), "#121314:cabin_dark")
	var cols := ["#9C1A16", "#1C7A34", "#B88A12"]
	for i in 3:
		_box(p, Vector3(0.030, 0.022, 0.008), Vector3(0.07 + float(i) * 0.04, -0.030, 0.006),
				cols[i] + ":cabin_dark")
	# (7) Three small white push buttons.
	for i in 3:
		_box(p, Vector3(0.034, 0.022, 0.010), Vector3(-0.09 + float(i) * 0.042, -0.085, 0.007),
				"#D9DBDC:cabin")


## Right wing: the warning-lamp field, the air-conditioning knobs and the GSM-R
## radio.
func _right_instruments() -> void:
	var p := _right_panel
	# (22) Warning lamps. Some are live (see update_instruments); the rest are
	# drawn unlit in their own colour.
	var grid := [
		["R", "R", "R", "-", "W", "W"],
		["Y", "Y", "Y", "R", "-", "-"],
		["R", "Y", "W", "R", "Y", "R"],
		["R", "Y", "R", "Y", "-", "W"],
	]
	var hexes := {"R": "#C41E16", "Y": "#E3A514", "W": "#E8E8E2"}
	_box(p, Vector3(0.20, 0.135, 0.008), Vector3(-0.19, 0.105, 0.005), "#16181A:cabin_dark")
	for r in grid.size():
		for k in 6:
			var code: String = grid[r][k]
			if code == "-":
				continue
			var lamp := _box(p, Vector3(0.024, 0.024, 0.010),
					Vector3(-0.265 + float(k) * 0.03, 0.150 - float(r) * 0.03, 0.012),
					_dim(hexes[code]))
			_warning[Vector2i(k, r)] = {"node": lamp, "hex": hexes[code]}
	# (21) Air-conditioning knobs.
	for i in 2:
		var kx := -0.26 + float(i) * 0.06
		_cyl_on(p, Vector3(kx, -0.075, 0.008), 0.020, 0.010, "#2A2D30:cabin_dark")
		_cyl_on(p, Vector3(kx, -0.075, 0.020), 0.013, 0.016, "#151617:cabin_dark")
	_cyl_on(p, Vector3(-0.17, -0.075, 0.008), 0.006, 0.006, "#2E6FFF:lamp")
	# (23) GSM-R cab radio: housing, a red LED display, a red call button, the
	# screen, and soft keys down the left and along the bottom.
	var gx := 0.135
	_box(p, Vector3(0.26, 0.33, 0.035), Vector3(gx, -0.005, 0.016), "#1A1D20:cabin_dark")
	_box(p, Vector3(0.08, 0.026, 0.004), Vector3(gx - 0.05, 0.135, 0.035), "#2A0705:screen")
	_cyl_on(p, Vector3(gx + 0.085, 0.135, 0.036), 0.020, 0.010, "#7A1010:cabin_dark")
	_cyl_on(p, Vector3(gx + 0.085, 0.135, 0.042), 0.014, 0.006, "#D21A16:cabin_dark")
	for i in 6:
		_box(p, Vector3(0.016, 0.018, 0.008), Vector3(gx - 0.105, 0.075 - float(i) * 0.035, 0.036),
				"#3A3F44:cabin")
	for i in 5:
		_box(p, Vector3(0.022, 0.014, 0.008), Vector3(gx - 0.05 + float(i) * 0.03, -0.150, 0.036),
				"#3A3F44:cabin")
	var vp := SubViewport.new()
	vp.size = Vector2i(320, 400)
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	var gs := GsmrScreen.new()
	gs.size = Vector2(320, 400)
	vp.add_child(gs)
	add_child(vp)
	var scr := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.15, 0.19)
	scr.mesh = q
	scr.position = Vector3(gx + 0.015, -0.010, 0.039)
	scr.layers = layer
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.albedo_texture = vp.get_texture()
	sm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	scr.material_override = sm
	p.add_child(scr)
	_bake_later(vp, sm)


## The TBL1+ receiver unit, a black box standing on top of the left panel,
## upright and turned towards the driver. Its yellow key is the one pressed to
## acknowledge a restrictive aspect.
func _tbl_unit() -> void:
	var base := Vector3(-0.66, PANEL_TOP.y + 0.058, _front + PANEL_TOP.x + 0.06)
	var u := Node3D.new()
	u.name = "TBL1Plus"
	u.position = base
	var to_eye := Vector3(EYE_X, base.y, _front + EYE_FROM_FRONT) - base
	u.rotation.y = atan2(to_eye.x, to_eye.z)
	add_child(u)
	_box(u, Vector3(0.24, 0.115, 0.10), Vector3.ZERO, "#141618:cabin_dark")
	# Top row: a red push button, a round indicator, a small white key.
	_tbl_red_round = _cyl_on(u, Vector3(-0.065, 0.028, 0.052), 0.014, 0.008, "#8E1512:cabin_dark")
	_tbl_lamp = _cyl_on(u, Vector3(-0.005, 0.028, 0.052), 0.014, 0.006, "#2B2D2F:cabin_dark")
	_box(u, Vector3(0.024, 0.020, 0.008), Vector3(0.075, 0.028, 0.052), "#E6E6E6:cabin")
	# Bottom row: red, yellow (acknowledge), red, blue, white.
	var keys := ["#B71A14", "#E5B000", "#B71A14", "#1F55C8", "#E6E6E6"]
	for i in keys.size():
		var k := _box(u, Vector3(0.032, 0.026, 0.010),
				Vector3(-0.088 + float(i) * 0.044, -0.024, 0.053), keys[i] + ":cabin_dark")
		if i == 1:
			_tbl_ack = k


## The combined traction / brake controller, on the desk right of centre, and
## the reverser on the left.
func _controller_build() -> void:
	var base := Vector3(CENTRE_W * 0.5 + 0.03, 1.905, _front + 0.86)
	_box(self, Vector3(0.13, 0.03, 0.26), base + Vector3(0, 0.015, 0), "#141618:cabin_dark")
	_box(self, Vector3(0.022, 0.004, 0.22), base + Vector3(0, 0.031, 0), "#050505:cabin_dark")
	_controller = Node3D.new()
	_controller.name = "Controller"
	_controller.position = base + Vector3(0, 0.03, 0)
	add_child(_controller)
	_cylinder(_controller, 0.010, 0.16, Vector3(0, 0.08, 0), METAL, Vector3.UP)
	# Upright grip with a rounded top, as on the MS96.
	_cylinder(_controller, 0.021, 0.12, Vector3(0, 0.215, 0), "#16181A:cabin_dark", Vector3.UP)
	_cylinder(_controller, 0.023, 0.012, Vector3(0, 0.278, 0), "#16181A:cabin_dark", Vector3.UP)

	# (9) Reverser (keersleutel): a short lever in a slotted plate. Forward is
	# away from the driver.
	var rb := Vector3(-CENTRE_W * 0.5 - 0.20, 1.905, _front + 0.80)
	_box(self, Vector3(0.07, 0.012, 0.13), rb + Vector3(0, 0.006, 0), "#141618:cabin_dark")
	_box(self, Vector3(0.012, 0.004, 0.10), rb + Vector3(0, 0.0125, 0), "#050505:cabin_dark")
	_reverser = Node3D.new()
	_reverser.name = "Reverser"
	_reverser.position = rb + Vector3(0, 0.012, 0)
	add_child(_reverser)
	_cylinder(_reverser, 0.006, 0.06, Vector3(0, 0.03, 0), METAL, Vector3.UP)
	_box(_reverser, Vector3(0.022, 0.03, 0.022), Vector3(0, 0.07, 0), "#16181A:cabin_dark")
	_reverser.rotation_degrees.x = -22.0

	# (8) The teal mushroom on the desk, lower left.
	_cylinder(self, 0.022, 0.03, Vector3(-0.98, 1.92, _front + 0.97), "#2A2D30:cabin", Vector3.UP)
	_cylinder(self, 0.036, 0.025, Vector3(-0.98, 1.945, _front + 0.97), "#1E9FA0:cabin", Vector3.UP)


## A gauge on the console: bezel, printed face, glass, hub.
func _gauge(key: String, at: Vector2, r: float, spec: Dictionary,
		square := false) -> void:
	if square:
		_cbox(Vector3(r * 2.0 + 0.022, r * 2.0 + 0.022, 0.014),
				Vector3(at.x, at.y, 0.007), "#1B1E21:cabin_dark")
	else:
		_cdisc(Vector3(at.x, at.y, 0.006), r + 0.012, 0.014, METAL)
		_cdisc(Vector3(at.x, at.y, 0.012), r + 0.004, 0.004, "#0A0B0C:cabin_dark")
	var face := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(r * 2.0, r * 2.0)
	face.mesh = q
	# 6 mm in front of the bezel: closer layers flicker while driving, because
	# 18 km from the world origin a 32-bit position is only good to ~2 mm.
	face.position = Vector3(at.x, at.y, 0.020)
	face.layers = layer
	face.material_override = _dial_material(key, 512 if key == "speed" else 256,
			spec)
	_console.add_child(face)
	_faces[key] = face
	_cdisc(Vector3(at.x, at.y, 0.032), r * 0.09, 0.008, "#202224:cabin_dark")


func _needle(key: String, at: Vector2, length: float, colour: String,
		width := 0.006, tail := 0.22) -> void:
	var pivot := Node3D.new()
	pivot.position = Vector3(at.x, at.y, 0.027)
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
	pivot.position = Vector3(at.x, at.y, 0.026)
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
	# Matt: a glossy face mirrors the sky, and on every curve the reflection
	# sweeps across the figures.
	m.roughness = 0.85
	m.metallic_specular = 0.08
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


## Segments a..g, lit for each figure.
const SEGMENTS := {
	0: "abcdef", 1: "bc", 2: "abdeg", 3: "abcdg", 4: "bcfg",
	5: "acdfg", 6: "acdefg", 7: "abc", 8: "abcdefg", 9: "abcdfg",
}


## A seven-segment digit `h` tall on `parent`, centred at `at` (in the parent's
## face frame), returned as segments a..g. Leaning 8 degrees forward like the
## usual LCD and LED display faces.
func _seven_segment(parent: Node3D, at: Vector3, h: float) -> Array[MeshInstance3D]:
	var w := h * 0.52
	var t := h * 0.13
	var lean := tan(deg_to_rad(8.0))
	var half := h * 0.5
	# Centre and size of each segment in the upright digit.
	var spec := {
		"a": [Vector2(0, half - t * 0.5), Vector2(w - t, t)],
		"g": [Vector2(0, 0), Vector2(w - t, t)],
		"d": [Vector2(0, -half + t * 0.5), Vector2(w - t, t)],
		"f": [Vector2(-w * 0.5 + t * 0.5, half * 0.5), Vector2(t, half - t)],
		"b": [Vector2(w * 0.5 - t * 0.5, half * 0.5), Vector2(t, half - t)],
		"e": [Vector2(-w * 0.5 + t * 0.5, -half * 0.5), Vector2(t, half - t)],
		"c": [Vector2(w * 0.5 - t * 0.5, -half * 0.5), Vector2(t, half - t)],
	}
	var out: Array[MeshInstance3D] = []
	for key in ["a", "b", "c", "d", "e", "f", "g"]:
		var c: Vector2 = spec[key][0]
		var sz: Vector2 = spec[key][1]
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		# Slightly short of the corners so the segments read as separate bars.
		bm.size = Vector3(sz.x * (0.82 if sz.x > sz.y else 1.0),
				sz.y * (0.86 if sz.y > sz.x else 1.0), 0.002)
		mi.mesh = bm
		mi.layers = layer
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = at + Vector3(c.x + c.y * lean, c.y, 0)
		# Vertical bars lean with the face; horizontal ones only shift.
		if sz.y > sz.x:
			mi.transform.basis = Basis(Vector3(1, 0, 0), Vector3(lean, 1, 0).normalized(), Vector3(0, 0, 1))
		parent.add_child(mi)
		out.append(mi)
	return out


func _set_digit(n: int) -> void:
	if n == _notch_digit or _notch_segments.is_empty():
		return
	_notch_digit = n
	var on: String = SEGMENTS.get(n, "")
	var keys := "abcdefg"
	for i in 7:
		var lit := on.contains(keys[i])
		_notch_segments[i].material_override = _mat("#FF2A14:lamp") if lit else _mat("#220504:screen")


## An unlit lamp: its own colour, much darker.
static func _dim(hex: String) -> String:
	return Color(hex).darkened(0.62).to_html(false).insert(0, "#") + ":cabin_dark"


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
func update_instruments(kmh: float, _limit_kmh: float, power: int, brake: float,
		emergency: bool, traction_n: float, v_ms: float, doors_open: bool,
		_clock: String, _tgt_kmh := -1.0, _tgt_dist := -1.0, _sys := "TBL1+",
		_msg := "", ack_pending := false, tbl_fu := false, horn := 0) -> void:
	if _console == null:
		return
	var bp := 0.0 if emergency else 5.0 - 1.5 * brake
	var bc := 3.8 if emergency else 3.8 * brake
	var amps := traction_n * maxf(v_ms, 1.5) / 3000.0 * (1.0 if power > 0 else 0.0)
	_set_needle("speed", kmh, 0.0, 170.0)
	_set_needle("bp", bp, 0.0, 10.0)
	_set_needle("bc", bc, 0.0, 6.0)
	_set_needle("kv", 3.25, 0.0, 4.0)
	_set_needle("amp", clampf(amps, -1000.0, 1000.0), -1000.0, 1000.0)
	_set_digit(clampi(power, 0, 9))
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
	if _horn_lever != null:
		_horn_lever.rotation_degrees.x = -25.0 * float(horn)
	# TBL1+ unit: the yellow key flashes while an acknowledgement is due, the
	# red button lights after an emergency intervention.
	var blink := fmod(Time.get_ticks_msec() / 1000.0, 0.6) < 0.35
	_set_lamp(_tbl_ack, ack_pending and blink, "#FFC21A", "#E5B000")
	_set_lamp(_tbl_lamp, ack_pending, "#FFB000", "#2B2D2F")
	_set_lamp(_tbl_red_round, tbl_fu, "#FF2A1A", "#8E1512")
	# Warning lamps: pantograph up (always, the unit is energised), brakes
	# applied once there is pressure in the cylinders, doors released.
	_set_warning(Vector2i(0, 1), true)
	_set_warning(Vector2i(0, 0), bc > 0.3)
	_set_warning(Vector2i(3, 1), doors_open)
	_set_warning(Vector2i(2, 2), emergency)


func _set_lamp(mi: MeshInstance3D, on: bool, lit: String, unlit: String) -> void:
	if mi == null:
		return
	var key := lit if on else unlit
	if mi.get_meta("lamp", "") == key:
		return
	mi.set_meta("lamp", key)
	mi.material_override = _mat(lit + ":lamp") if on else _mat(unlit + ":cabin_dark")


func _set_warning(cell: Vector2i, on: bool) -> void:
	var w: Dictionary = _warning.get(cell, {})
	if w.is_empty():
		return
	var mi: MeshInstance3D = w["node"]
	var key := "on" if on else "off"
	if mi.get_meta("lamp", "") == key:
		return
	mi.set_meta("lamp", key)
	mi.material_override = _mat(str(w["hex"]) + ":lamp") if on else _mat(_dim(str(w["hex"])))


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
