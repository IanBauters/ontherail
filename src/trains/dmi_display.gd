class_name DmiDisplay
extends Control
## The cab's driver-machine interface screen, in the layout of an ETCS DMI.
##
## This follows the general arrangement of the ERA DMI specification - a dark
## blue screen, a circular speed dial with the permitted speed drawn as a band
## round its edge, the current speed in the hub, a distance-to-target bar on
## the left - so it reads as the screen a Belgian driver looks at. It is a
## *display* of the simulator's own state, not an implementation of the ETCS
## onboard: the protection logic lives in `simulation/protection.gd`.

const BG := Color("031122")          ## ETCS "dark blue"
const GREY := Color("c3c3c3")
const MID := Color("969696")
const DARK_GREY := Color("555555")
const WHITE := Color("ffffff")
const ORANGE := Color("ea9100")
const RED := Color("bf0002")
const YELLOW := Color("dfdf00")

var speed_kmh := 0.0
var permitted_kmh := 120.0
var target_kmh := -1.0
var target_dist_m := -1.0
var clock := "--:--"
var mode := "FS"
var level := "L1"
var system := "ETCS"
var message := ""

const V_MAX := 180.0


func set_state(v: float, permitted: float, tgt_v: float, tgt_d: float,
		time_text: String, sys: String, msg: String) -> void:
	var changed := absf(v - speed_kmh) > 0.15 or permitted != permitted_kmh \
			or tgt_d != target_dist_m or time_text != clock or msg != message \
			or sys != system
	speed_kmh = v
	permitted_kmh = permitted
	target_kmh = tgt_v
	target_dist_m = tgt_d
	clock = time_text
	system = sys
	message = msg
	if changed:
		queue_redraw()


func _ang(v: float) -> float:
	# 0 at the bottom-left (about 7 o'clock), full scale at 5 o'clock.
	return deg_to_rad(126.0 + 288.0 * clampf(v / V_MAX, 0.0, 1.0))


func _draw() -> void:
	var w := size.x
	var h := size.y
	var font := ThemeDB.fallback_font
	draw_rect(Rect2(Vector2.ZERO, size), BG)

	# --- distance to target (left column, area A) ----------------------
	var ax := w * 0.02
	var aw := w * 0.11
	draw_rect(Rect2(ax, h * 0.06, aw, h * 0.64), Color(0, 0, 0, 0.25))
	if target_dist_m >= 0.0:
		var frac := clampf(target_dist_m / 1000.0, 0.0, 1.0)
		var bar_h := h * 0.55 * frac
		draw_rect(Rect2(ax + aw * 0.55, h * 0.66 - bar_h, aw * 0.30, bar_h), GREY)
		var dtxt := "%d" % int(round(target_dist_m / 10.0) * 10.0)
		draw_string(font, Vector2(ax, h * 0.05 + 16), dtxt,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 16, GREY)
	for i in 6:
		var y := h * 0.66 - h * 0.55 * float(i) / 5.0
		draw_line(Vector2(ax + aw * 0.30, y), Vector2(ax + aw * 0.50, y), MID, 1.0)

	# --- speed dial (area B) --------------------------------------------
	var c := Vector2(w * 0.47, h * 0.42)
	var r := h * 0.36
	# Permitted-speed band round the outside.
	var over := speed_kmh > permitted_kmh + 0.5
	var band_col := ORANGE if over else MID
	if speed_kmh > permitted_kmh + 5.0:
		band_col = RED
	draw_arc(c, r * 1.04, _ang(0), _ang(permitted_kmh), 64, DARK_GREY, r * 0.09)
	draw_arc(c, r * 1.04, _ang(maxf(permitted_kmh - 1.5, 0.0)),
			_ang(permitted_kmh), 4, band_col, r * 0.20)
	if target_kmh >= 0.0 and target_kmh < permitted_kmh:
		draw_arc(c, r * 1.04, _ang(target_kmh), _ang(permitted_kmh), 32,
				YELLOW if target_dist_m < 400.0 else WHITE, r * 0.05)
	# Ticks and numerals.
	var v := 0.0
	while v <= V_MAX + 0.1:
		var a := _ang(v)
		var d := Vector2(cos(a), sin(a))
		var big := int(v) % 20 == 0
		draw_line(c + d * r * (0.82 if big else 0.88), c + d * r * 0.95, WHITE,
				2.0 if big else 1.0, true)
		if big and int(v) % 40 == 0:
			var t := "%d" % int(v)
			var fs := int(r * 0.15)
			var tw := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			draw_string(font, c + d * r * 0.66 + Vector2(-tw * 0.5, fs * 0.35), t,
					HORIZONTAL_ALIGNMENT_LEFT, -1, fs, WHITE)
		v += 10.0
	# Needle.
	var na := _ang(speed_kmh)
	var nd := Vector2(cos(na), sin(na))
	var np := Vector2(-nd.y, nd.x)
	var needle_col := ORANGE if over else GREY
	if speed_kmh > permitted_kmh + 5.0:
		needle_col = RED
	draw_colored_polygon(PackedVector2Array([
			c + np * r * 0.05, c + nd * r * 0.92, c - np * r * 0.05]), needle_col)
	# Hub with the current speed.
	draw_circle(c, r * 0.24, needle_col)
	var st := "%d" % int(round(speed_kmh))
	var sfs := int(r * 0.24)
	var sw := font.get_string_size(st, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs).x
	draw_string(font, c + Vector2(-sw * 0.5, sfs * 0.36), st,
			HORIZONTAL_ALIGNMENT_LEFT, -1, sfs, Color.BLACK)

	# --- right column: mode, level, clock ------------------------------
	var rx := w * 0.82
	draw_rect(Rect2(rx, h * 0.06, w * 0.16, h * 0.12), Color(0, 0, 0, 0.3))
	draw_string(font, Vector2(rx + 8, h * 0.06 + 24), mode,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 22, GREY)
	draw_rect(Rect2(rx, h * 0.20, w * 0.16, h * 0.12), Color(0, 0, 0, 0.3))
	draw_string(font, Vector2(rx + 8, h * 0.20 + 24), system,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 16, GREY)
	draw_string(font, Vector2(rx + 8, h * 0.66), clock,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 20, GREY)

	# --- message line (area E) --------------------------------------------
	draw_rect(Rect2(w * 0.02, h * 0.82, w * 0.96, h * 0.15), Color(0, 0, 0, 0.3))
	if message != "":
		draw_string(font, Vector2(w * 0.04, h * 0.82 + 26), message,
				HORIZONTAL_ALIGNMENT_LEFT, w * 0.9, 18, YELLOW)
