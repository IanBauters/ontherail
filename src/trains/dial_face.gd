class_name DialFace
extends Control
## The printed face of an analogue cab gauge, drawn once into a texture.
##
## Each gauge in the cab is a SubViewport that renders one of these a single
## time; the 3D needle turns in front of it. Drawing the face in 2D gives real
## numerals and tick marks for the cost of one small texture, where modelling
## them would be thousands of triangles.
##
## Scale convention: the sweep runs clockwise from `start_deg` through
## `sweep_deg`, measured in screen space (y down) from +x. 135 / 270 is the
## classic speedometer layout: zero at bottom-left, full scale at bottom-right.

var v_min := 0.0
var v_max := 160.0
var major := 20.0
var minor := 10.0
var start_deg := 135.0
var sweep_deg := 270.0
var caption := "km/h"
var caption2 := ""
## Optional coloured arc: [from, to, Color].
var bands: Array = []
var face_colour := Color(0.055, 0.060, 0.066)
var ink := Color(0.93, 0.93, 0.90)
var label_every := 1
var decimals := 0
## Square instrument (MS96 voltmeter, speedometer, ammeter) instead of round.
var square := false


func value_angle(v: float) -> float:
	var t := clampf((v - v_min) / (v_max - v_min), 0.0, 1.0)
	return deg_to_rad(start_deg + sweep_deg * t)


func _draw() -> void:
	var s := size.x
	var c := Vector2(s, s) * 0.5
	var r := s * 0.5
	var font := ThemeDB.fallback_font
	# Face and a thin inner rim.
	if square:
		draw_rect(Rect2(Vector2.ZERO, Vector2(s, s)), Color(0.02, 0.02, 0.02))
		draw_rect(Rect2(Vector2(s, s) * 0.025, Vector2(s, s) * 0.95), face_colour)
	else:
		draw_circle(c, r, Color(0.02, 0.02, 0.02))
		draw_circle(c, r * 0.965, face_colour)
		draw_arc(c, r * 0.94, 0, TAU, 96, Color(0.25, 0.26, 0.27), s * 0.006, true)

	for band in bands:
		var a0 := value_angle(float(band[0]))
		var a1 := value_angle(float(band[1]))
		draw_arc(c, r * 0.80, a0, a1, 48, band[2], s * 0.035, true)

	# Ticks.
	var n_minor := int(round((v_max - v_min) / minor))
	for i in n_minor + 1:
		var v := v_min + float(i) * minor
		var a := value_angle(v)
		var dir := Vector2(cos(a), sin(a))
		var is_major := absf(fmod(v - v_min + 0.0001, major)) < 0.01
		var r0 := r * (0.72 if is_major else 0.79)
		draw_line(c + dir * r0, c + dir * r * 0.87, ink,
				s * (0.014 if is_major else 0.007), true)

	# Numerals, inside the ticks.
	var n_major := int(floor((v_max - v_min) / major + 0.001))
	var fs := int(s * 0.085)
	for i in n_major + 1:
		if i % label_every != 0:
			continue
		var v := v_min + float(i) * major
		var a := value_angle(v)
		var dir := Vector2(cos(a), sin(a))
		var txt := ("%." + str(decimals) + "f") % v
		var w := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_CENTER, -1, fs).x
		var p := c + dir * r * 0.56
		draw_string(font, p + Vector2(-w * 0.5, fs * 0.36), txt,
				HORIZONTAL_ALIGNMENT_LEFT, -1, fs, ink)

	# Unit captions, below the pivot.
	var cs := int(s * 0.07)
	var cw := font.get_string_size(caption, HORIZONTAL_ALIGNMENT_CENTER, -1, cs).x
	draw_string(font, c + Vector2(-cw * 0.5, r * 0.42), caption,
			HORIZONTAL_ALIGNMENT_LEFT, -1, cs, ink * Color(1, 1, 1, 0.85))
	if caption2 != "":
		var cw2 := font.get_string_size(caption2, HORIZONTAL_ALIGNMENT_CENTER, -1, cs).x
		draw_string(font, c + Vector2(-cw2 * 0.5, -r * 0.30), caption2,
				HORIZONTAL_ALIGNMENT_LEFT, -1, cs, ink * Color(1, 1, 1, 0.7))
