class_name DriveControls
extends CanvasLayer
## The driver's master controller, Hmmsim-style: one big combined handle on the
## right edge of the screen, like the real MS96's single handle.
##
## From the top: seven traction notches P7 ... P1, a firm neutral N, then the
## brake - which has no notches at all: the further down you slide, the harder
## it brakes, and you judge it by feel and by the train, not by a number. At
## the very bottom, past a gate, is EB, the emergency brake; sliding back out
## of EB releases it.
##
## The whole strip is the touch target, so a thumb can land anywhere on it and
## slide.

signal power_changed(step: int)
signal brake_changed(fraction: float)
signal emergency_changed(on: bool)

## Canvas units (the project's design canvas is 1280 x 576).
const WIDTH := 150.0
const MARGIN := 10.0

var controller: MasterController


class MasterController extends Control:
	signal changed(power: int, brake: float, eb: bool)

	var max_power := 7
	## Current handle state: one of power > 0, brake > 0, eb, or neutral.
	var power := 0
	var brake := 0.0
	var eb := false
	var _dragging := false

	## Positions along the strip, 0 at the top of the travel, 1 at the bottom.
	const POWER_TOP := 0.00
	const POWER_BOTTOM := 0.36
	const NEUTRAL := 0.445
	const BRAKE_START := 0.50
	const BRAKE_FULL := 0.88
	const EB_GATE := 0.925
	const EB_POS := 0.985

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventScreenTouch:
			_dragging = event.pressed
			if event.pressed:
				_set_from_y(event.position.y)
			accept_event()
		elif event is InputEventScreenDrag and _dragging:
			_set_from_y(event.position.y)
			accept_event()
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			_dragging = event.pressed
			if event.pressed:
				_set_from_y(event.position.y)
			accept_event()
		elif event is InputEventMouseMotion and _dragging:
			_set_from_y(event.position.y)
			accept_event()

	func _top() -> float:
		return 52.0

	func _bottom() -> float:
		return size.y - 20.0

	func _y_of(t: float) -> float:
		return lerpf(_top(), _bottom(), t)

	func _power_t(n: int) -> float:
		# P7 at the top, P1 at POWER_BOTTOM.
		return lerpf(POWER_TOP, POWER_BOTTOM, float(max_power - n) / float(max_power - 1))

	func _set_from_y(y: float) -> void:
		var t := clampf((y - _top()) / maxf(_bottom() - _top(), 1.0), 0.0, 1.0)
		var p := 0
		var b := 0.0
		var e := false
		if t < (POWER_BOTTOM + NEUTRAL) * 0.5:
			var f := clampf((t - POWER_TOP) / (POWER_BOTTOM - POWER_TOP), 0.0, 1.0)
			p = max_power - int(round(f * float(max_power - 1)))
		elif t < BRAKE_START:
			pass  # neutral detent
		elif t < EB_GATE:
			b = clampf((t - BRAKE_START) / (BRAKE_FULL - BRAKE_START), 0.0, 1.0)
		else:
			e = true
		set_state(p, b, e)

	func set_state(p: int, b: float, e: bool, emit := true) -> void:
		if p == power and absf(b - brake) < 0.004 and e == eb:
			return
		power = p
		brake = b
		eb = e
		if emit:
			changed.emit(power, brake, eb)
		queue_redraw()

	func _handle_t() -> float:
		if eb:
			return EB_POS
		if power > 0:
			return _power_t(power)
		if brake > 0.0:
			return lerpf(BRAKE_START, BRAKE_FULL, brake)
		return NEUTRAL

	func _draw() -> void:
		var w := size.x
		var h := size.y
		var font := ThemeDB.fallback_font
		draw_rect(Rect2(0, 0, w, h), Color(0.03, 0.04, 0.06, 0.50))
		draw_rect(Rect2(0, 0, w, h), Color(1, 1, 1, 0.14), false, 2.0)
		var slot_x := w * 0.62

		# Traction notches, labelled.
		var green := Color(0.55, 0.92, 0.6)
		for n in range(max_power, 0, -1):
			var y := _y_of(_power_t(n))
			var a := 0.95 if n == power else 0.55
			draw_string(font, Vector2(8, y + 7), "P%d" % n, HORIZONTAL_ALIGNMENT_LEFT,
					-1, 19, Color(green, a))
			draw_line(Vector2(slot_x - 20, y), Vector2(slot_x - 8, y), Color(green, 0.5), 2.0)
		# Neutral.
		var ny := _y_of(NEUTRAL)
		draw_string(font, Vector2(8, ny + 8), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 24,
				Color(1, 1, 1, 0.95 if (power == 0 and brake == 0.0 and not eb) else 0.6))
		draw_line(Vector2(slot_x - 24, ny), Vector2(slot_x + 24, ny), Color(1, 1, 1, 0.6), 3.0)

		# Brake: a stepless wedge, deepening in colour, no numbers.
		var y0 := _y_of(BRAKE_START)
		var y1 := _y_of(BRAKE_FULL)
		var steps := 24
		for i in steps:
			var f0 := float(i) / float(steps)
			var c := Color(1.0, 0.85, 0.45).lerp(Color(1.0, 0.45, 0.15), f0)
			var ya := lerpf(y0, y1, f0)
			var yb := lerpf(y0, y1, float(i + 1) / float(steps))
			var half := lerpf(3.0, 13.0, f0)
			draw_rect(Rect2(slot_x - half, ya, half * 2.0, yb - ya + 0.5), Color(c, 0.55))
		draw_string(font, Vector2(8, (y0 + y1) * 0.5 + 8), "B", HORIZONTAL_ALIGNMENT_LEFT,
				-1, 22, Color(1.0, 0.7, 0.35, 0.8))

		# EB gate.
		var gy := _y_of(EB_GATE)
		draw_line(Vector2(6, gy), Vector2(w - 6, gy), Color(1.0, 0.35, 0.32, 0.7), 2.0)
		draw_string(font, Vector2(8, _y_of(EB_POS) + 8), "EB", HORIZONTAL_ALIGNMENT_LEFT,
				-1, 22, Color(1.0, 0.35, 0.32, 0.95 if eb else 0.65))

		# Handle.
		var hy := _y_of(_handle_t())
		var accent := Color(1, 1, 1)
		if power > 0:
			accent = Color(0.45, 0.95, 0.55)
		elif eb:
			accent = Color(1.0, 0.3, 0.28)
		elif brake > 0.0:
			accent = Color(1.0, 0.85, 0.45).lerp(Color(1.0, 0.45, 0.15), brake)
		var grip := Rect2(slot_x - 44, hy - 20, 88, 40)
		draw_rect(grip, Color(0.06, 0.07, 0.09, 0.95))
		draw_rect(grip, accent, false, 3.0)
		for k in 3:
			var gyy := hy - 8.0 + float(k) * 8.0
			draw_line(Vector2(slot_x - 30, gyy), Vector2(slot_x + 30, gyy), Color(accent, 0.6), 2.0)

		# Where the handle is, big, at the top - no number for the brake.
		var txt := "N"
		if power > 0:
			txt = "P%d" % power
		elif eb:
			txt = "EB"
		elif brake > 0.0:
			txt = "BRAKE"
		draw_string(font, Vector2(0, 36), txt, HORIZONTAL_ALIGNMENT_CENTER, w,
				26 if txt.length() < 4 else 22, accent)


func build() -> void:
	layer = 9
	var root := Control.new()
	root.name = "Controls"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	controller = MasterController.new()
	controller.name = "MasterController"
	controller.max_power = TrainPhysics.POWER_STEPS
	controller.anchor_left = 1.0
	controller.anchor_right = 1.0
	controller.anchor_top = 0.0
	controller.anchor_bottom = 1.0
	controller.offset_left = -WIDTH - MARGIN
	controller.offset_right = -MARGIN
	controller.offset_top = MARGIN
	controller.offset_bottom = -MARGIN
	root.add_child(controller)
	controller.changed.connect(_on_changed)


var _was_eb := false


func _on_changed(p: int, b: float, eb: bool) -> void:
	if eb != _was_eb:
		_was_eb = eb
		emergency_changed.emit(eb)
	if eb:
		return
	if p > 0:
		brake_changed.emit(0.0)
		power_changed.emit(p)
	else:
		power_changed.emit(0)
		brake_changed.emit(b)


## Put the handle at neutral without emitting.
func reset() -> void:
	if controller:
		controller.set_state(0, 0.0, false, false)
		_was_eb = false


## Reflect what the physics set by itself (emergency brake, autodrive), so the
## handle never disagrees with the machine.
func sync(power_step: int, brake_fraction: float, emergency := false) -> void:
	if controller == null:
		return
	_was_eb = emergency
	if emergency:
		controller.set_state(0, 0.0, true, false)
	elif power_step > 0:
		controller.set_state(power_step, 0.0, false, false)
	else:
		controller.set_state(0, brake_fraction, false, false)
