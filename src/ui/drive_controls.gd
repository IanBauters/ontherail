class_name DriveControls
extends CanvasLayer
## The driver's master controller, Hmmsim-style: one big combined handle on the
## right edge of the screen.
##
## Like the real MS96 (and like Hmmsim), power and brake are one handle. From
## the top: P7 ... P1, N (neutral), B1 ... B7, and EB at the bottom. Pull the
## handle up for traction, push it down to brake; dragging into EB applies the
## emergency brake, dragging back out of it releases it.
##
## Sized for a thumb on a phone: the whole strip is the touch target, so you can
## put your thumb anywhere on it and slide, without hunting for a small knob.

signal power_changed(step: int)
signal brake_changed(step: int)
signal emergency_changed(on: bool)

## Canvas units (the project's design canvas is 1280 x 576).
const WIDTH := 150.0
const MARGIN := 10.0

var controller: MasterController


class MasterController extends Control:
	signal notch_changed(notch: int)

	## Positive = power step, 0 = neutral, negative = brake step, EB below that.
	var notch := 0
	var max_power := 7
	var max_brake := 7
	var _dragging := false

	func eb_notch() -> int:
		return -(max_brake + 1)

	func count() -> int:
		return max_power + max_brake + 2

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
		return 44.0

	func _bottom() -> float:
		return size.y - 24.0

	## Row index 0 is P7 at the top; the last row is EB.
	func _row_y(row: int) -> float:
		return lerpf(_top(), _bottom(), float(row) / float(count() - 1))

	func _notch_of_row(row: int) -> int:
		return max_power - row

	func _row_of_notch(n: int) -> int:
		return max_power - n

	func _set_from_y(y: float) -> void:
		var f := clampf((y - _top()) / maxf(_bottom() - _top(), 1.0), 0.0, 1.0)
		set_notch(_notch_of_row(int(round(f * float(count() - 1)))))

	func set_notch(n: int) -> void:
		var v := clampi(n, eb_notch(), max_power)
		if v == notch:
			return
		notch = v
		notch_changed.emit(notch)
		queue_redraw()

	static func label_of(n: int, eb: int) -> String:
		if n > 0:
			return "P%d" % n
		if n == 0:
			return "N"
		if n == eb:
			return "EB"
		return "B%d" % -n

	func _draw() -> void:
		var w := size.x
		var h := size.y
		var font := ThemeDB.fallback_font
		draw_rect(Rect2(0, 0, w, h), Color(0.03, 0.04, 0.06, 0.50))
		draw_rect(Rect2(0, 0, w, h), Color(1, 1, 1, 0.14), false, 2.0)
		var slot_x := w * 0.62
		draw_rect(Rect2(slot_x - 7, _top(), 14, _bottom() - _top()), Color(0, 0, 0, 0.45))

		for row in count():
			var n := _notch_of_row(row)
			var y := _row_y(row)
			var col := Color(0.55, 0.92, 0.6) if n > 0 else Color(1, 1, 1)
			if n < 0:
				col = Color(1.0, 0.70, 0.35)
			if n == eb_notch():
				col = Color(1.0, 0.35, 0.32)
			var fs := 22 if (n == 0 or n == eb_notch()) else 18
			var a := 0.95 if n == notch else 0.6
			draw_string(font, Vector2(8, y + fs * 0.36), label_of(n, eb_notch()),
					HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(col, a))
			draw_line(Vector2(slot_x - 18, y), Vector2(slot_x - 9, y), Color(col, 0.5), 2.0)

		# Handle: a wide grip across the strip.
		var hy := _row_y(_row_of_notch(notch))
		var accent := Color(1, 1, 1)
		if notch > 0:
			accent = Color(0.45, 0.95, 0.55)
		elif notch == eb_notch():
			accent = Color(1.0, 0.3, 0.28)
		elif notch < 0:
			accent = Color(1.0, 0.65, 0.3)
		var grip := Rect2(slot_x - 44, hy - 22, 88, 44)
		draw_rect(grip, Color(0.06, 0.07, 0.09, 0.95))
		draw_rect(grip, accent, false, 3.0)
		for k in 3:
			var gy := hy - 9.0 + float(k) * 9.0
			draw_line(Vector2(slot_x - 30, gy), Vector2(slot_x + 30, gy), Color(accent, 0.6), 2.0)

		# The current notch, big, at the top.
		var txt := label_of(notch, eb_notch())
		draw_string(font, Vector2(0, 32), txt, HORIZONTAL_ALIGNMENT_CENTER, w, 28, accent)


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
	controller.max_brake = TrainPhysics.BRAKE_STEPS
	controller.anchor_left = 1.0
	controller.anchor_right = 1.0
	controller.anchor_top = 0.0
	controller.anchor_bottom = 1.0
	controller.offset_left = -WIDTH - MARGIN
	controller.offset_right = -MARGIN
	controller.offset_top = MARGIN
	controller.offset_bottom = -MARGIN
	root.add_child(controller)
	controller.notch_changed.connect(_on_notch)


var _was_eb := false


func _on_notch(n: int) -> void:
	var eb := n == controller.eb_notch()
	if eb != _was_eb:
		_was_eb = eb
		emergency_changed.emit(eb)
	if n > 0:
		brake_changed.emit(0)
		power_changed.emit(n)
	elif n == 0:
		power_changed.emit(0)
		brake_changed.emit(0)
	else:
		power_changed.emit(0)
		brake_changed.emit(mini(-n, controller.max_brake))


## Put the handle at neutral without emitting.
func reset() -> void:
	if controller:
		controller.notch = 0
		_was_eb = false
		controller.queue_redraw()


## Reflect what the physics set by itself (emergency brake, autodrive), so the
## handle never disagrees with the machine.
func sync(power_step: int, brake_step: int, emergency := false) -> void:
	if controller == null:
		return
	var n := 0
	if emergency:
		n = controller.eb_notch()
	elif power_step > 0:
		n = power_step
	elif brake_step > 0:
		n = -brake_step
	_was_eb = emergency
	if controller.notch != n:
		controller.notch = n
		controller.queue_redraw()
