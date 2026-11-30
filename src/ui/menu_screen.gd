class_name MenuScreen
extends CanvasLayer
## Title screen and pause menu.
##
## Design
## ------
## The same visual language as the driving HUD: translucent dark panels, a thin
## light rule, small type in the corners. A menu in a completely different style
## from the cab is the usual sign of a project assembled from parts.
##
## Input
## -----
## Everything is a Button, so mouse and touch work with no extra code, and the
## project sets `emulate_touch_from_mouse` so a desktop click behaves like a tap.
## Rows are wide and short - 54 px tall - because a finger is not a cursor, and
## a 24 px row is unusable on a phone held in a cab-shaped grip.
##
## Options are cycled rather than listed
## -------------------------------------
## Each setting is one row that steps through its values. With four settings
## and up to five values each, a column of cycling rows fits on a phone in
## landscape; a grid of option lists does not, and a scroll view inside a game
## menu is a worse experience than three taps on the same row.

signal start_requested
signal quit_requested
signal resume_requested
signal abandon_requested
signal setting_changed

const COL_TEXT := Color(0.96, 0.96, 0.95)
const COL_DIM := Color(0.70, 0.73, 0.76)
const COL_FAINT := Color(0.55, 0.58, 0.61)
const COL_ACCENT := Color(0.98, 0.80, 0.28)

## Column width. 760 of the 2400 px viewport is a third of the screen, which is
## the widest a settings column can be and still read as a column rather than as
## a page.
const COL_W := 760.0

var config: SessionConfig
## "title" or "pause".
var mode := "title"

var _root: Control
var _buttons: Array[Button] = []
## Value labels, keyed by setting, so cycling a setting updates the text in
## place instead of rebuilding the row.
var _values := {}
var _primary: Button
var _status: Label


func build(cfg: SessionConfig, as_mode := "title") -> void:
	config = cfg
	mode = as_mode
	layer = 90

	_root = Control.new()
	_root.name = "Menu"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	_backdrop()

	# On the pause menu the column sits over live scenery, and thin light text
	# over a track and catenary is unreadable. A panel behind it is the
	# difference between a menu and a mess.
	# The title column is taller than the pause one, because it carries five
	# settings rows. Sizing both the same left a wide empty band under the pause
	# menu that read as a layout bug.
	var col_h := 560.0 if mode == "title" else 300.0
	if mode != "title":
		var panel := Panel.new()
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.03, 0.04, 0.06, 0.88)
		sb.border_color = Color(1, 1, 1, 0.10)
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(14)
		panel.add_theme_stylebox_override("panel", sb)
		DrivingHud._place(panel, 0.5, 0.5, -COL_W * 0.5 - 26,
				-col_h * 0.5 - 26, COL_W + 52, col_h + 52)
		_root.add_child(panel)

	var col := VBoxContainer.new()
	col.name = "Column"
	col.add_theme_constant_override("separation", 10)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	if mode == "title":
		# On a phone in landscape the title column is taller than the screen,
		# so it scrolls: swipe up to reach Drive.
		var scroll := ScrollContainer.new()
		scroll.name = "Scroll"
		scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		_root.add_child(scroll)
		var holder := Control.new()
		holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		holder.custom_minimum_size = Vector2(0, col_h + 140.0)
		holder.mouse_filter = Control.MOUSE_FILTER_PASS
		scroll.add_child(holder)
		DrivingHud._place(col, 0.5, 0.0, -COL_W * 0.5, 20, COL_W, col_h + 100.0)
		holder.add_child(col)
	else:
		DrivingHud._place(col, 0.5, 0.5, -COL_W * 0.5, -col_h * 0.5, COL_W, col_h)
		_root.add_child(col)

	# --- heading ------------------------------------------------------------
	var title := Label.new()
	title.text = "Belgian Train Simulator" if mode == "title" else "Paused"
	title.add_theme_font_size_override("font_size", 34 if mode == "title" else 28)
	title.add_theme_color_override("font_color", COL_TEXT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)

	var sub := Label.new()
	sub.text = "Line 75  ·  SNCB/NMBS MS96" if mode == "title" \
			else "Line 75  ·  " + config.route_name
	sub.add_theme_font_size_override("font_size", 16)
	sub.add_theme_color_override("font_color", COL_DIM)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(sub)

	var rule := ColorRect.new()
	rule.color = Color(COL_ACCENT.r, COL_ACCENT.g, COL_ACCENT.b, 0.55)
	rule.custom_minimum_size = Vector2(0, 2)
	rule.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	rule.custom_minimum_size.x = 96
	col.add_child(rule)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 16)
	col.add_child(spacer)

	if mode == "title":
		_add_setting(col, "route", "Route", _route_text(), _cycle_route)
		_add_setting(col, "weather", "Weather", _weather_text(), _cycle_weather)
		_add_setting(col, "protection", "Protection", _protection_text(),
				_cycle_protection)
		_add_setting(col, "difficulty", "Difficulty", _difficulty_text(),
				_cycle_difficulty)
		_add_setting(col, "traffic", "AI traffic", _traffic_text(), _cycle_traffic)

		# The difficulty description goes on its own line rather than inside the
		# row: a sentence in a value column either overflows or truncates, and
		# neither tells the player what the setting does.
		var desc := Label.new()
		desc.name = "DifficultyNote"
		desc.text = Difficulty.describe(config.difficulty)
		desc.add_theme_font_size_override("font_size", 13)
		desc.add_theme_color_override("font_color", COL_FAINT)
		desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(desc)
	else:
		_status = Label.new()
		_status.text = "%s  ·  %s  ·  %s" % [config.protection_name(),
				config.weather_name(), config.difficulty_name()]
		_status.add_theme_font_size_override("font_size", 15)
		_status.add_theme_color_override("font_color", COL_DIM)
		_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(_status)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 14)
	col.add_child(gap)

	# --- primary action -----------------------------------------------------
	_primary = _row(col, "Drive" if mode == "title" else "Resume", true)
	_primary.add_theme_font_size_override("font_size", 21)
	_primary.add_theme_color_override("font_color", COL_ACCENT)
	_primary.add_theme_color_override("font_hover_color", COL_ACCENT)
	_primary.pressed.connect(func() -> void:
		if mode == "title":
			start_requested.emit()
		else:
			resume_requested.emit())

	if mode == "title":
		var quit := _row(col, "Quit", true)
		quit.pressed.connect(func() -> void: quit_requested.emit())
	else:
		var abandon := _row(col, "End run", true)
		abandon.add_theme_color_override("font_color", Color(0.95, 0.55, 0.50))
		abandon.add_theme_color_override("font_hover_color", Color(0.95, 0.55, 0.50))
		abandon.pressed.connect(func() -> void: abandon_requested.emit())

	# --- footer -------------------------------------------------------------
	var foot := Label.new()
	foot.text = "W/S power   E/D brake   Space emergency   C camera   O doors   H horn" \
			if mode == "title" else "Esc resumes"
	foot.add_theme_font_size_override("font_size", 13)
	foot.add_theme_color_override("font_color", Color(0.60, 0.63, 0.66))
	foot.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	foot.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(foot)

	if mode == "title":
		var credit := Label.new()
		# Attribution is not decoration: the scenery is OpenStreetMap data and
		# the licence requires the credit to be visible to the user.
		credit.text = "Scenery © OpenStreetMap contributors, ODbL 1.0"
		credit.add_theme_font_size_override("font_size", 11)
		credit.add_theme_color_override("font_color", Color(0.48, 0.51, 0.54))
		credit.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(credit)


## The backdrop is a vertical gradient rather than a flat fill: a flat rectangle
## of alpha reads as a bug, a gradient reads as a fade to black, which is what a
## title screen is.
func _backdrop() -> void:
	# Title is opaque - the world is not built yet, so there is nothing behind
	# it. Pause must show the world, because a paused driver still wants to see
	# where the train stopped, so there the veil is only a dim.
	var title := mode == "title"
	var base := ColorRect.new()
	base.color = Color(0.05, 0.06, 0.08) if title \
			else Color(0.03, 0.04, 0.06, 0.55)
	base.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(base)

	if title:
		var grad := Gradient.new()
		grad.set_color(0, Color(0.04, 0.05, 0.07, 0.86))
		grad.set_color(1, Color(0.01, 0.02, 0.03, 0.96))
		grad.add_point(0.55, Color(0.02, 0.03, 0.05, 0.90))

		var tex := GradientTexture2D.new()
		tex.gradient = grad
		tex.fill_from = Vector2(0, 0)
		tex.fill_to = Vector2(0, 1)
		tex.width = 4
		tex.height = 256

		var veil := TextureRect.new()
		veil.texture = tex
		veil.stretch_mode = TextureRect.STRETCH_SCALE
		veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_root.add_child(veil)


## A setting row: dim label on the left, current value on the right, the whole
## row a button. Two labels over an empty button rather than one padded string,
## because a padded string centres itself and the value column then jumps
## sideways as the label lengths differ.
func _add_setting(parent: Control, key: String, label_text: String,
		value_text: String, on_press: Callable) -> Button:
	var b := _row(parent, "", false)
	b.custom_minimum_size = Vector2(COL_W, 52)

	var l := Label.new()
	l.text = label_text
	l.add_theme_font_size_override("font_size", 18)
	l.add_theme_color_override("font_color", COL_DIM)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	l.offset_left = 22
	l.offset_right = -22
	b.add_child(l)

	var v := Label.new()
	v.text = value_text
	v.add_theme_font_size_override("font_size", 18)
	v.add_theme_color_override("font_color", COL_TEXT)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 22
	v.offset_right = -22
	# The value must not run under the label on a long description; clipping is
	# better than an overlap, and the description is capped short enough that
	# this should not happen.
	v.clip_text = true
	b.add_child(v)

	_values[key] = v
	b.pressed.connect(on_press)
	return b


## A button in the menu's own style. The default Godot theme is a raised grey
## slab that looks nothing like a cab control.
func _row(parent: Control, text: String, centred: bool) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(COL_W, 54)
	b.add_theme_font_size_override("font_size", 18)
	b.add_theme_color_override("font_color", COL_TEXT)
	b.add_theme_color_override("font_hover_color", COL_TEXT)
	b.add_theme_color_override("font_pressed_color", COL_ACCENT)
	if centred:
		b.text = text

	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(1, 1, 1, 0.055)
	normal.border_color = Color(1, 1, 1, 0.15)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(9)
	normal.content_margin_left = 22
	normal.content_margin_right = 22
	var hover := normal.duplicate()
	hover.bg_color = Color(1, 1, 1, 0.11)
	hover.border_color = Color(1, 1, 1, 0.28)
	var pressed := normal.duplicate()
	pressed.bg_color = Color(COL_ACCENT.r, COL_ACCENT.g, COL_ACCENT.b, 0.18)
	pressed.border_color = Color(COL_ACCENT.r, COL_ACCENT.g, COL_ACCENT.b, 0.75)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())

	parent.add_child(b)
	_buttons.append(b)
	return b


func _set_value(key: String, text: String) -> void:
	var l: Label = _values.get(key)
	if l != null:
		l.text = text


# --- option cycling ---------------------------------------------------------

const ROUTES := [
	{"dir": "res://routes/kortrijk-deinze", "name": "Kortrijk – Deinze"},
]

func _route_text() -> String:
	return config.route_name

func _cycle_route() -> void:
	var i := 0
	for k in ROUTES.size():
		if str(ROUTES[k]["dir"]) == config.route_dir:
			i = k
			break
	i = (i + 1) % ROUTES.size()
	config.route_dir = str(ROUTES[i]["dir"])
	config.route_name = str(ROUTES[i]["name"])
	_set_value("route", _route_text())
	setting_changed.emit()


func _weather_text() -> String:
	return config.weather_name()

func _cycle_weather() -> void:
	# -1 stands for live weather, first in the list.
	var order := [-1, Weather.Preset.CLEAR, Weather.Preset.HAZY,
			Weather.Preset.OVERCAST, Weather.Preset.RAIN, Weather.Preset.FOG]
	var cur := -1 if config.weather_live else config.weather
	var nxt: int = order[(order.find(cur) + 1) % order.size()]
	config.weather_live = nxt == -1
	config.weather = Weather.Preset.CLEAR if nxt == -1 else nxt
	_set_value("weather", _weather_text())
	setting_changed.emit()


func _protection_text() -> String:
	return config.protection_name()

## The two playable systems only. There is no Memor, no TBL1 and no TBL2: the
## brief names TBL1+ and ETCS L2 as the only protection to model, and offering a
## third would be inventing equipment.
func _cycle_protection() -> void:
	if config.protection_mode == Protection.Mode.TBL1PLUS:
		config.protection_mode = Protection.Mode.ETCS
	else:
		config.protection_mode = Protection.Mode.TBL1PLUS
	_set_value("protection", _protection_text())
	setting_changed.emit()


func _difficulty_text() -> String:
	return config.difficulty_name()

func _cycle_difficulty() -> void:
	var order := [Difficulty.Level.ASSIST, Difficulty.Level.STANDARD,
			Difficulty.Level.REAL]
	var i := order.find(config.difficulty)
	config.difficulty = order[(i + 1) % order.size()]
	_set_value("difficulty", _difficulty_text())
	var note: Label = _root.find_child("DifficultyNote", true, false) as Label
	if note:
		note.text = Difficulty.describe(config.difficulty)
	setting_changed.emit()


func _traffic_text() -> String:
	return "on" if config.ai_traffic else "off"

func _cycle_traffic() -> void:
	config.ai_traffic = not config.ai_traffic
	_set_value("traffic", _traffic_text())
	setting_changed.emit()


## Show or hide the whole menu. Used when the pause menu is toggled.
func set_open(open: bool) -> void:
	visible = open
	if open:
		_root.grab_focus()
