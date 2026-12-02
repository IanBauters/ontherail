class_name DrivingHud
extends CanvasLayer
## Driving information, kept to what a driver needs and nothing more.
##
## Layout follows Hmmsim on a phone, with no text strip at the top:
##
##   top left      the two door keys (left / right release)
##   left column   horn and the TBL1+ acknowledge key
##   top right     camera and pause
##   top centre    the stop marker, only on the approach to a booked stop
##   bottom centre speed and limit, exterior views only (the cab has dials)
##   right edge    the master controller (DriveControls)
##
## Everything is placed with explicit anchors and offsets. Setting `position`
## after an anchor preset silently does nothing in Godot 4, which is how the
## first render ended up with an invisible speedometer.
##
## The panel widths leave the outer 190 px of each side free for the handles,
## so the two systems cannot overlap on a narrow screen.

signal camera_requested
signal emergency_toggled
signal horn_pressed
signal doors_changed(left: bool, right: bool)
signal acknowledge(held: bool)
signal pause_requested

const COL_TEXT := Color(1, 1, 1, 0.96)
const COL_DIM := Color(1, 1, 1, 0.62)
const COL_WARN := Color(1.0, 0.78, 0.25)
const COL_DANGER := Color(1.0, 0.35, 0.32)
const COL_OK := Color(0.55, 0.92, 0.55)

## Height reserved on each side for the driving handles.
const LEVER_GUTTER := 190.0

var _speed_label: Label
## The big speed and limit boxes. Hidden in the cab view, where the cab's own
## speedometer and DMI show the same thing, as in Hmmsim.
var _speed_panel: Control
var _limit_panel: Control
var _unit_label: Label
var _limit_label: Label
var _next_limit_label: Label
var _station_label: Label
## The player's timetabled service, or empty. Set by the game.
var service: Dictionary = {}
## Local time of day in seconds, for running late. Set by the game.
var clock_s := -1.0
var _distance_label: Label
var _time_label: Label
var _grade_label: Label
var _camera_button: Button
var _emergency_button: Button
var _horn_button: Button
var _door_left_button: DoorKey
var _door_right_button: DoorKey
var _stop_banner: Label
var _message_label: Label
var _prot_label: Label
var _ack_button: Button
## Assist-level explanation of the next aspect, in words. Hidden on the other
## levels and empty otherwise; it is a teaching aid, never a rule.
var _explain_label: Label
var _message_timer := 0.0
var _door_left := false
var _door_right := false


func build() -> void:
	layer = 10

	var root := Control.new()
	root.name = "Root"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# Layout, in the 1280 x 576 design canvas (which the phone scales up about
	# 1.9x). Thumb targets are at least 76 units tall (~7 mm on a Pixel 8), and
	# no text is smaller than 18 units (~1.8 mm). The master controller owns
	# the right edge (DriveControls); the left edge is a column of big buttons;
	# the top is one slim strip of information.
	var right_gutter := DriveControls.WIDTH + DriveControls.MARGIN * 2.0

	# --- doors, top left: Hmmsim's two keys, left and right release ----------
	# White when closed, amber when released; the chevron outside each key
	# says which side it opens.
	var bx := 10.0
	_door_left_button = DoorKey.new()
	_door_left_button.left_side = true
	_place(_door_left_button, 0.0, 0.0, bx, 10, DoorKey.W, DoorKey.H)
	root.add_child(_door_left_button)
	_door_left_button.pressed.connect(func() -> void: _toggle_doors(true, not _door_left))
	_door_right_button = DoorKey.new()
	_door_right_button.left_side = false
	_place(_door_right_button, 0.0, 0.0, bx + DoorKey.W + 6, 10, DoorKey.W, DoorKey.H)
	root.add_child(_door_right_button)
	_door_right_button.pressed.connect(func() -> void: _toggle_doors(false, not _door_right))

	# --- left column below: horn, acknowledge --------------------------------
	var bw := 128.0
	var bh := 86.0
	_horn_button = _button(root, "HORN", bw, bh, COL_TEXT)
	_place(_horn_button, 0.0, 0.0, bx, 112, bw, bh)
	_horn_button.pressed.connect(func() -> void: horn_pressed.emit())

	_ack_button = _button(root, "ACK", bw, bh, COL_WARN)
	_place(_ack_button, 0.0, 0.0, bx, 112 + bh + 10, bw, bh)
	# The acknowledgement is a hold-and-release gesture on the real equipment,
	# not a tap: button_down and button_up are the two halves of it.
	_ack_button.button_down.connect(func() -> void: acknowledge.emit(true))
	_ack_button.button_up.connect(func() -> void: acknowledge.emit(false))

	# --- top right: camera and pause. No text strip: the cab has its own
	# clock, speedometer and DMI, and the line has its boards. ---------------
	_camera_button = _button(root, "Cab", 96, 56, COL_TEXT)
	_place(_camera_button, 1.0, 0.0, -right_gutter - 96 - 8 - 70 - 8, 10, 96, 56)
	_camera_button.pressed.connect(func() -> void: camera_requested.emit())

	var pause := _button(root, "II", 70, 56, COL_TEXT)
	_place(pause, 1.0, 0.0, -right_gutter - 70 - 8, 10, 70, 56)
	pause.pressed.connect(func() -> void: pause_requested.emit())

	# --- stop marker, Hmmsim-style: distance to the stop mark ----------------
	_stop_banner = _label(root, "", 30, COL_WARN)
	_place(_stop_banner, 0.5, 0.0, -340, 18, 600, 40)
	_stop_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	# --- transient message, centre --------------------------------------------
	_message_label = _label(root, "", 26, COL_WARN)
	_place(_message_label, 0.5, 0.0, -340, 64, 600, 36)
	_message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	# --- speed, bottom centre: exterior views only (the cab has its dials) ----
	var speed_panel := _panel(root)
	_speed_panel = speed_panel
	_place(speed_panel, 0.5, 1.0, -170, -96, 200, 86)
	_speed_label = _label(speed_panel, "0", 54, COL_TEXT)
	_place(_speed_label, 0.0, 0.0, 0, 0, 140, 86)
	_speed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_speed_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_unit_label = _label(speed_panel, "km/h", 18, COL_DIM)
	_place(_unit_label, 0.0, 0.0, 128, 50, 70, 24)

	var limit_panel := _panel(root)
	_limit_panel = limit_panel
	_place(limit_panel, 0.5, 1.0, 40, -96, 96, 86)
	_limit_label = _label(limit_panel, "120", 40, COL_OK)
	_place(_limit_label, 0.0, 0.0, 0, 0, 96, 86)
	_limit_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_limit_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER


## Anchor a control to a fractional point of its parent and give it a size.
## Both anchors of each axis are set to the same fraction, so the control does
## not resize with the viewport - a HUD element should keep its pixel size on
## every screen, which is what makes the layout predictable on a phone.
static func _place(c: Control, ax: float, ay: float, ox: float, oy: float,
		w: float, h: float) -> void:
	c.anchor_left = ax
	c.anchor_right = ax
	c.anchor_top = ay
	c.anchor_bottom = ay
	c.offset_left = ox
	c.offset_right = ox + w
	c.offset_top = oy
	c.offset_bottom = oy + h


func _panel(parent: Control) -> Panel:
	var p := Panel.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.05, 0.07, 0.58)
	sb.corner_radius_top_left = 10
	sb.corner_radius_top_right = 10
	sb.corner_radius_bottom_left = 10
	sb.corner_radius_bottom_right = 10
	p.add_theme_stylebox_override("panel", sb)
	parent.add_child(p)
	return p


func _label(parent: Control, text: String, size: int, colour: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", colour)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.55))
	l.add_theme_constant_override("outline_size", 4)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


## A flat translucent button. The default Godot theme is a raised grey slab
## that looks nothing like a cab control, and on a dark HUD it reads as a
## missing texture rather than a button.
func _button(parent: Control, text: String, w: float, h: float,
		colour: Color) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(w, h)
	b.add_theme_font_size_override("font_size", 22)
	b.add_theme_color_override("font_color", colour)
	b.add_theme_color_override("font_hover_color", colour)
	b.add_theme_color_override("font_pressed_color", colour)
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(1, 1, 1, 0.07)
	normal.border_color = Color(1, 1, 1, 0.18)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(14)
	normal.bg_color = Color(0.03, 0.04, 0.06, 0.55)
	normal.border_color = Color(colour.r, colour.g, colour.b, 0.45)
	normal.set_border_width_all(2)
	var pressed := normal.duplicate()
	pressed.bg_color = Color(colour.r, colour.g, colour.b, 0.30)
	pressed.border_color = Color(colour.r, colour.g, colour.b, 0.85)
	var hover := normal.duplicate()
	hover.bg_color = Color(1, 1, 1, 0.12)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", pressed)
	parent.add_child(b)
	return b


# --- doors ------------------------------------------------------------------

func _toggle_doors(left: bool, open: bool) -> void:
	if left:
		_door_left = open
	else:
		_door_right = open
	_refresh_door_buttons()
	doors_changed.emit(_door_left, _door_right)


## Reflect door state the simulation refused or forced, so the buttons never
## show a door open that is not.
func set_door_state(left: bool, right: bool) -> void:
	_door_left = left
	_door_right = right
	_refresh_door_buttons()


func _refresh_door_buttons() -> void:
	if _door_left_button and _door_left_button.open != _door_left:
		_door_left_button.open = _door_left
		_door_left_button.queue_redraw()
	if _door_right_button and _door_right_button.open != _door_right:
		_door_right_button.open = _door_right
		_door_right_button.queue_redraw()


# --- per-frame update -------------------------------------------------------

func update_from(physics: TrainPhysics, track: TrackData, _clock_text: String) -> void:
	var kmh := physics.speed_kmh()
	_speed_label.text = "%d" % int(round(kmh))

	var limit := track.speed_limit_at(physics.s) * 3.6
	_limit_label.text = "%d" % int(round(limit))
	var over := kmh > limit + 0.5
	_limit_label.add_theme_color_override("font_color", COL_DANGER if over else COL_OK)

	# Stop marker, Hmmsim-style: only on the last few hundred metres into a
	# booked stop, counting down to the stop mark and green inside the +/- 2 m
	# window where the doors may be released.
	_stop_banner.text = ""
	var st := track.next_station(physics.s - 30.0)
	if not st.is_empty():
		var name := str(st["name"])
		var rem := float(st["s"]) - physics.s
		var calls := service.is_empty() or Timetable.arrival_at(service, name) >= 0.0
		if calls and _wants("show_stop_countdown") and rem < 600.0 and rem > -30.0:
			if absf(rem) <= 2.0:
				_stop_banner.text = "STOP  ✓  %+.1f m" % -rem
				_stop_banner.add_theme_color_override("font_color", COL_OK)
			elif rem < 0.0:
				_stop_banner.text = "overshot  %d m" % int(round(-rem))
				_stop_banner.add_theme_color_override("font_color", COL_DANGER)
			else:
				_stop_banner.text = "stop  %d m" % int(round(rem))
				_stop_banner.add_theme_color_override("font_color", COL_WARN)

	set_door_state(physics.door_left_open, physics.door_right_open)

	if _message_timer > 0.0:
		_message_timer -= get_process_delta_time()
		if _message_timer <= 0.0:
			_message_label.text = ""


func show_message(text: String, seconds := 3.0) -> void:
	_message_label.text = text
	_message_timer = seconds


## Chainage the protection panel reports against. Set by the caller each frame
## so the panel can show distance to the next signal without owning the sim.
var protection_chainage := 0.0

## What the HUD is allowed to tell the player. Set once from the difficulty
## preset. Nothing here changes a rule: `explain_aspects` adds words to a label,
## `show_signal_distance` hides a number, and the protection behaves identically
## either way. See `src/game/difficulty.gd`.
var level := Difficulty.Level.STANDARD


func apply_difficulty(l: int) -> void:
	level = l
	if _grade_label:
		_grade_label.visible = bool(Difficulty.setting(l, "show_gradient", true))
	if _explain_label and not _wants("explain_aspects", false):
		_explain_label.visible = false


func _wants(key: String, fallback := true) -> bool:
	return bool(Difficulty.setting(level, key, fallback))


## Protection state: which system, what it is doing, and the next signal.
##
## The colours follow the cab-lamp convention: green when the system is passive,
## amber when it is asking the driver for something, red when it has
## intervened. A driver should read this without reading the words.
func update_protection(protection: Protection, _plan: SignalPlan) -> void:
	# No status text any more: the ACK key itself asks. It blinks amber while
	# TBL1+ waits for the acknowledgement and turns red after an intervention.
	if protection == null or _ack_button == null:
		return
	var tint := Color.WHITE
	if protection.mode == Protection.Mode.TBL1PLUS:
		if protection.tbl_state == "FU":
			tint = Color(1.6, 0.55, 0.5)
		elif protection.ack_pending:
			var on := fmod(Time.get_ticks_msec() / 1000.0, 0.6) < 0.35
			tint = Color(1.8, 1.5, 0.6) if on else Color(1.0, 0.9, 0.7)
	_ack_button.modulate = tint


## What an aspect asks of the driver, in words. Only shown on the assist level,
## and only ever a description of the same rule the protection is enforcing -
## it is a teaching aid, not a different rule set.
static func _explain_aspect(aspect: int) -> String:
	match aspect:
		SignalPlan.Aspect.RED:
			return "stop before the signal"
		SignalPlan.Aspect.APPROACH:
			return "next signal at danger - TBL1+ caps 40 km/h"
		SignalPlan.Aspect.DOUBLE_YELLOW:
			return "two ahead - expect to acknowledge"
		_:
			return "line clear"


static func _short_aspect(aspect: int) -> String:
	match aspect:
		SignalPlan.Aspect.RED:
			return "RED"
		SignalPlan.Aspect.APPROACH:
			return "DOUBLE YELLOW"
		SignalPlan.Aspect.DOUBLE_YELLOW:
			return "DOUBLE YELLOW"
		_:
			return "GREEN"


func set_camera_name(name: String) -> void:
	_camera_button.text = name
	var in_cab := name.to_lower() == "cab"
	if _speed_panel:
		_speed_panel.visible = not in_cab
	if _limit_panel:
		_limit_panel.visible = not in_cab


func _arrival_for(station_name: String) -> String:
	# The booked arrival from the real timetable; never an invented time.
	var arr := Timetable.arrival_at(service, station_name)
	return Timetable.hhmm(arr) if arr >= 0.0 else "--:--"


## A Hmmsim-style door key: a rounded square with two outward arrows, white
## when the doors on that side are closed and amber when they are released,
## and a chevron outside it pointing to the side it serves.
class DoorKey extends Button:
	const KEY := 76.0
	const CHEVRON := 30.0
	const W := KEY + CHEVRON
	const H := KEY
	var left_side := true
	var open := false

	func _init() -> void:
		focus_mode = Control.FOCUS_NONE
		flat = true
		custom_minimum_size = Vector2(W, H)
		var empty := StyleBoxEmpty.new()
		for k in ["normal", "hover", "pressed", "focus", "disabled", "hover_pressed"]:
			add_theme_stylebox_override(k, empty)
		button_down.connect(queue_redraw)
		button_up.connect(queue_redraw)

	func _draw() -> void:
		var face := Color(1.0, 0.78, 0.18) if open else Color(0.97, 0.97, 0.97)
		var ink := Color(0.45, 0.34, 0.05) if open else Color(0.30, 0.30, 0.30)
		if is_pressed():
			face = face.darkened(0.25)
		var kx := CHEVRON if left_side else 0.0
		var r := Rect2(kx, 0.0, KEY, KEY)
		var sb := StyleBoxFlat.new()
		sb.bg_color = face
		sb.set_corner_radius_all(6)
		sb.shadow_color = Color(0, 0, 0, 0.35)
		sb.shadow_size = 3
		draw_style_box(sb, r)
		# Two small arrows pointing apart: doors sliding open.
		var c := r.get_center()
		var a := 9.0
		var g := 4.0
		draw_colored_polygon(PackedVector2Array([c + Vector2(-g, -a),
				c + Vector2(-g, a), c + Vector2(-g - a * 1.1, 0.0)]), ink)
		draw_colored_polygon(PackedVector2Array([c + Vector2(g, -a),
				c + Vector2(g, a), c + Vector2(g + a * 1.1, 0.0)]), ink)
		# Chevron outside the key, in the key's colour.
		var cy := KEY * 0.5
		var ch := 13.0
		var cw := 9.0
		var cxp := CHEVRON * 0.5 if left_side else KEY + CHEVRON * 0.5
		var pts: PackedVector2Array
		if left_side:
			pts = PackedVector2Array([Vector2(cxp + cw * 0.5, cy - ch),
					Vector2(cxp - cw * 0.5, cy), Vector2(cxp + cw * 0.5, cy + ch)])
		else:
			pts = PackedVector2Array([Vector2(cxp - cw * 0.5, cy - ch),
					Vector2(cxp + cw * 0.5, cy), Vector2(cxp - cw * 0.5, cy + ch)])
		draw_polyline(pts, face, 5.0, true)
