class_name DriveControls
extends CanvasLayer
## The two driving handles, and nothing else.
##
## Layout follows Hmmsim 2 on iPad, which is the reference the brief names:
##
##   POWER on the LEFT edge, BRAKE on the RIGHT edge, both full height, both
##   stepped rather than continuous, both grabbed anywhere on the bar.
##
## The sides are not arbitrary. A driver's right hand works the brake and the
## left works power on this stock, and every Hmmsim screenshot puts them that
## way round; the earlier version of this file had them mirrored, which is the
## kind of error that feels wrong to anyone who has played the reference but is
## hard to name.
##
## Seven traction steps, seven brake steps, and a neutral position at the
## bottom of each. The step count is the one the physics implements
## (`TrainPhysics.POWER_STEPS`), not a separate UI number, so the two cannot
## drift apart.
##
## Why stepped: a continuous slider cannot be set repeatably with a thumb, and
## the whole task is stopping at a mark. A real handle has detents; so does this.

signal power_changed(step: int)
signal brake_changed(step: int)

const LEVER_WIDTH := 168.0
const LEVER_HEIGHT := 660.0
const EDGE_MARGIN := 22.0

var power_lever: Lever
var brake_lever: Lever


class Lever extends Control:
	signal changed(step: int)

	var step := 0
	var steps := 7
	var label := ""
	var accent := Color(0.40, 0.85, 0.55)
	var _dragging := false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _gui_input(event: InputEvent) -> void:
		# Touch first: on Android this is the only path that matters, and a
		# ScreenTouch that begins inside the bar should grab it immediately
		# rather than needing a separate press-then-drag.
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

	## Set the handle from a point inside the bar. The full bar height maps to
	## the full step range, so a thumb anywhere in the bar can reach every step
	## without having to find a 2 mm tick.
	func _set_from_y(y: float) -> void:
		var top := _track_top()
		var bottom := _track_bottom()
		var t := clampf((bottom - y) / maxf(bottom - top, 1.0), 0.0, 1.0)
		set_step(int(roundf(t * steps)))

	func set_step(new_step: int) -> void:
		var v := clampi(new_step, 0, steps)
		if v == step:
			return
		step = v
		changed.emit(step)
		queue_redraw()

	func _track_top() -> float:
		return 58.0

	func _track_bottom() -> float:
		return size.y - 46.0

	func _draw() -> void:
		var w := size.x
		var h := size.y
		var cx := w * 0.5
		var top := _track_top()
		var bottom := _track_bottom()

		# Backing panel. Deliberately translucent: the reference lets the world
		# show through, and a solid black slab on a phone screen reads as a
		# missing asset rather than as a control.
		draw_rect(Rect2(0, 0, w, h), Color(0.03, 0.04, 0.06, 0.42))
		draw_rect(Rect2(0, 0, w, h), Color(1, 1, 1, 0.10), false, 2.0)

		# Trough.
		var trough := Rect2(cx - 13, top, 26, bottom - top)
		draw_rect(trough, Color(0, 0, 0, 0.35))
		draw_rect(trough, Color(1, 1, 1, 0.14), false, 2.0)

		# Detent ticks, one per step, with the number beside every tick so the
		# player can see which step they are about to select before releasing.
		var font := ThemeDB.fallback_font
		for i in steps + 1:
			var y := lerpf(bottom, top, float(i) / float(steps))
			var major := i == 0 or i == steps
			var tick := 16.0 if major else 10.0
			var col := Color(1, 1, 1, 0.50 if major else 0.26)
			draw_line(Vector2(cx - 13 - tick, y), Vector2(cx - 13, y), col, 2.0)
			draw_line(Vector2(cx + 13, y), Vector2(cx + 13 + tick, y), col, 2.0)
			# Tick numbers live at the far right edge, clear of the centred
			# POWER/BRAKE and STEP labels. Placed at cx+13+tick they collided
			# with both, which made the top of each lever unreadable.
			draw_string(font, Vector2(w - 26, y + 6), str(i),
					HORIZONTAL_ALIGNMENT_RIGHT, 20, 15,
					Color(1, 1, 1, 0.55))

		# Applied portion, from neutral up to the handle.
		var handle_y := lerpf(bottom, top, float(step) / float(steps))
		if step > 0:
			draw_rect(Rect2(cx - 8, handle_y, 16, bottom - handle_y),
					Color(accent, 0.80))

		# Handle: wide enough for a thumb, and taller than the tick spacing so
		# adjacent steps stay distinguishable at a glance.
		var handle := Rect2(4, handle_y - 30, w - 8, 60)
		draw_rect(handle, Color(0.05, 0.06, 0.08, 0.92))
		draw_rect(handle, accent, false, 3.0)
		# Three grip lines, so the handle reads as something to grab.
		for k in 3:
			var gy := handle_y - 10.0 + float(k) * 10.0
			draw_line(Vector2(cx - w * 0.20, gy), Vector2(cx + w * 0.20, gy),
					Color(accent, 0.55), 2.0)

		draw_string(font, Vector2(0, 34), label, HORIZONTAL_ALIGNMENT_CENTER,
				cx + 20, 20, Color(1, 1, 1, 0.86))
		draw_string(font, Vector2(0, h - 12), "STEP %d" % step,
				HORIZONTAL_ALIGNMENT_CENTER, w, 16, Color(1, 1, 1, 0.60))


func build() -> void:
	layer = 9
	var root := Control.new()
	root.name = "Levers"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# POWER, left edge.
	power_lever = Lever.new()
	power_lever.label = "POWER"
	power_lever.steps = TrainPhysics.POWER_STEPS
	power_lever.accent = Color(0.42, 0.88, 0.52)
	DrivingHud._place(power_lever, 0.0, 1.0, EDGE_MARGIN,
			-LEVER_HEIGHT - EDGE_MARGIN, LEVER_WIDTH, LEVER_HEIGHT)
	power_lever.changed.connect(func(s: int) -> void: power_changed.emit(s))
	root.add_child(power_lever)

	# BRAKE, right edge.
	brake_lever = Lever.new()
	brake_lever.label = "BRAKE"
	brake_lever.steps = TrainPhysics.BRAKE_STEPS
	brake_lever.accent = Color(1.0, 0.62, 0.30)
	DrivingHud._place(brake_lever, 1.0, 1.0, -LEVER_WIDTH - EDGE_MARGIN,
			-LEVER_HEIGHT - EDGE_MARGIN, LEVER_WIDTH, LEVER_HEIGHT)
	brake_lever.changed.connect(func(s: int) -> void: brake_changed.emit(s))
	root.add_child(brake_lever)


## Put both handles at neutral without emitting, used after an emergency
## application and at the start of a run.
func reset() -> void:
	for lever in [power_lever, brake_lever]:
		if lever == null:
			continue
		lever.step = 0
		lever.queue_redraw()


## Reflect a step the physics set by itself (emergency brake, autodrive), so
## the handle never disagrees with the machine.
func sync(power_step: int, brake_step: int) -> void:
	if power_lever and power_lever.step != power_step:
		power_lever.step = clampi(power_step, 0, power_lever.steps)
		power_lever.queue_redraw()
	if brake_lever and brake_lever.step != brake_step:
		brake_lever.step = clampi(brake_step, 0, brake_lever.steps)
		brake_lever.queue_redraw()
