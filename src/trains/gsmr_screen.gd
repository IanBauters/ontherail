class_name GsmrScreen
extends Control
## The GSM-R cab radio's screen: the idle page a driver sees all trip, network
## registered and the train's functional number. Drawn once and baked.

var train_number := "----"


func _draw() -> void:
	var font := ThemeDB.fallback_font
	var w := size.x
	var h := size.y
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.05, 0.09, 0.14))
	# Header: system name, network and signal strength.
	draw_rect(Rect2(0, 0, w, h * 0.13), Color(0.10, 0.20, 0.32))
	var fs := int(h * 0.075)
	draw_string(font, Vector2(w * 0.04, h * 0.095), "GSM-R", HORIZONTAL_ALIGNMENT_LEFT,
			-1, fs, Color(0.92, 0.95, 1.0))
	draw_string(font, Vector2(w * 0.40, h * 0.095), "Infrabel", HORIZONTAL_ALIGNMENT_LEFT,
			-1, fs, Color(0.75, 0.85, 0.95))
	for i in 4:
		var bh := h * (0.025 + 0.018 * float(i))
		draw_rect(Rect2(w * (0.82 + 0.04 * float(i)), h * 0.11 - bh, w * 0.025, bh),
				Color(0.6, 0.95, 0.6))
	# Body: registration state and functional number.
	var big := int(h * 0.11)
	draw_string(font, Vector2(w * 0.06, h * 0.36), "Geregistreerd", HORIZONTAL_ALIGNMENT_LEFT,
			-1, int(h * 0.075), Color(0.6, 0.95, 0.6))
	draw_string(font, Vector2(w * 0.06, h * 0.52), "Trein", HORIZONTAL_ALIGNMENT_LEFT,
			-1, int(h * 0.065), Color(0.70, 0.78, 0.86))
	draw_string(font, Vector2(w * 0.06, h * 0.66), train_number, HORIZONTAL_ALIGNMENT_LEFT,
			-1, big, Color(0.95, 0.97, 1.0))
	# Soft-key captions along the bottom.
	var keys := ["Oproep", "Lijst", "Nood", "Menu"]
	for i in keys.size():
		var x := w * (0.02 + 0.245 * float(i))
		draw_rect(Rect2(x, h * 0.84, w * 0.23, h * 0.13), Color(0.14, 0.22, 0.32))
		draw_string(font, Vector2(x + w * 0.02, h * 0.935), keys[i],
				HORIZONTAL_ALIGNMENT_LEFT, -1, int(h * 0.06),
				Color(1.0, 0.55, 0.45) if keys[i] == "Nood" else Color(0.88, 0.92, 0.96))
