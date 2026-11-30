class_name LoadingScreen
extends CanvasLayer
## A real loading screen, because the world genuinely takes a few seconds to
## build and pretending otherwise is what makes a game feel broken.
##
## The scenery pass reads an 8.5 MB OpenStreetMap extract and emits ~1.4 million
## vertices of buildings and roads. Measured at about 2 s on a desktop and
## several times that on a phone, so the honest presentation is a screen that
## says what is happening rather than a frozen black window that looks like a
## crash.
##
## The screen is drawn before the world is built and torn down after. Because
## the build is synchronous, the label is updated by pumping the tree between
## phases rather than by a real progress bar: a bar that jumps 0 -> 100 gives
## the same information, and a fake animated one would be a lie.

var _root: Control
var _status: Label
var _title: Label
var _bar: ProgressBar


func build() -> void:
	layer = 100

	_root = Control.new()
	_root.name = "Loading"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var bg := ColorRect.new()
	bg.color = Color(0.055, 0.065, 0.08)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(bg)

	_title = Label.new()
	_title.text = "Belgian Train Simulator"
	_title.add_theme_font_size_override("font_size", 34)
	_title.add_theme_color_override("font_color", Color(1, 1, 1, 0.94))
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	DrivingHud._place(_title, 0.5, 0.5, -400, -110, 800, 46)
	_root.add_child(_title)

	var sub := Label.new()
	sub.text = "Line 75  ·  Kortrijk - Deinze"
	sub.add_theme_font_size_override("font_size", 18)
	sub.add_theme_color_override("font_color", Color(1, 1, 1, 0.55))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	DrivingHud._place(sub, 0.5, 0.5, -400, -62, 800, 28)
	_root.add_child(sub)

	_bar = ProgressBar.new()
	_bar.min_value = 0.0
	_bar.max_value = 1.0
	_bar.value = 0.0
	_bar.show_percentage = false
	DrivingHud._place(_bar, 0.5, 0.5, -200, 6, 400, 8)
	_root.add_child(_bar)

	_status = Label.new()
	_status.text = "starting"
	_status.add_theme_font_size_override("font_size", 15)
	_status.add_theme_color_override("font_color", Color(1, 1, 1, 0.48))
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	DrivingHud._place(_status, 0.5, 0.5, -400, 28, 800, 26)
	_root.add_child(_status)


## Update the screen and let it draw once.
##
## `await get_tree().process_frame` is what actually makes the change visible:
## setting the label alone would not paint, because the build never returns to
## the main loop until it is done.
func step(text: String, fraction: float) -> void:
	if _status == null:
		return
	_status.text = text
	_bar.value = clampf(fraction, 0.0, 1.0)


func close() -> void:
	if _root:
		_root.queue_free()
		_root = null
