class_name Difficulty
extends RefCounted
## Difficulty presets.
##
## The constraint that shapes this whole file
## ------------------------------------------
## The brief is explicit: **difficulty must not alter the TBL1+ or ETCS rules.**
## That is not a stylistic preference, it is the point of the simulator. A
## "beginner" mode in which a red signal can be passed without an intervention
## is a mode that teaches the wrong thing, and a player who then meets the real
## system has been misled by this program. So no preset here touches
## acknowledgement windows, the CVR limit, the FU lockout, braking curves or the
## movement authority. Those are in `protection.gd` and are the same everywhere.
##
## What difficulty *does* change is what the player is asked to do, and how much
## of the train's own behaviour is taken off their hands. That is a fair axis:
## driving a seven-notch traction controller at 120 km/h with a timetable is
## genuinely harder than being told what to do next.
##
##   ASSIST   Autodrive can be toggled, the HUD explains each aspect in words,
##            and the station stop banner appears from 1500 m.
##   STANDARD The intended experience. HUD shows state, not explanations.
##   REAL     No distance-to-signal readout, no stop countdown, no gradient.
##            You read the line and the signals, as a driver does.

enum Level { ASSIST, STANDARD, REAL }

const NAMES := {
	Level.ASSIST: "assist",
	Level.STANDARD: "standard",
	Level.REAL: "real",
}

## Human-readable description of each preset, shown in the menu.
const DESCRIPTIONS := {
	Level.ASSIST: "Signal explanations and distance readouts.",
	Level.STANDARD: "The intended experience. State only, no explanations.",
	Level.REAL: "No readouts. Read the line and the signals.",
}

## Per-level HUD behaviour. Note that nothing here is a rule: these only decide
## what the HUD *tells* the player, never what the protection *does*.
const SETTINGS := {
	Level.ASSIST: {
		"explain_aspects": true,
		"show_signal_distance": true,
		"show_stop_countdown": true,
		"show_gradient": true,
		"allow_autodrive": true,
	},
	Level.STANDARD: {
		"explain_aspects": false,
		"show_signal_distance": true,
		"show_stop_countdown": true,
		"show_gradient": true,
		"allow_autodrive": false,
	},
	Level.REAL: {
		"explain_aspects": false,
		"show_signal_distance": false,
		"show_stop_countdown": false,
		"show_gradient": false,
		"allow_autodrive": false,
	},
}


static func from_string(text: String) -> int:
	match text.to_lower():
		"assist", "easy", "beginner":
			return Level.ASSIST
		"real", "hard", "expert":
			return Level.REAL
		_:
			return Level.STANDARD


static func name_of(level: int) -> String:
	return NAMES.get(level, "standard")


static func describe(level: int) -> String:
	return DESCRIPTIONS.get(level, "")


static func setting(level: int, key: String, fallback = false):
	var table: Dictionary = SETTINGS.get(level, SETTINGS[Level.STANDARD])
	return table.get(key, fallback)
