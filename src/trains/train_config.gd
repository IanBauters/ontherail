class_name TrainConfig
extends RefCounted
## Typed access to a train configuration file, with provenance kept intact.
##
## Configurations are JSON so they can be edited without touching code, and so
## every field can carry a `_confidence` note next to it. The simulator reads
## only the numeric values; the confidence strings are surfaced in the
## diagnostics screen and the docs, never silently dropped.

var id := ""
var name := ""
var raw: Dictionary = {}


static func load_from_file(path: String) -> TrainConfig:
	var cfg := TrainConfig.new()
	if not FileAccess.file_exists(path):
		push_error("train config not found: %s" % path)
		return cfg
	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("train config is not a JSON object: %s" % path)
		return cfg
	cfg.raw = parsed
	cfg.id = str(parsed.get("id", ""))
	cfg.name = str(parsed.get("name", ""))
	return cfg


func get_num(section: String, key: String, fallback := 0.0) -> float:
	var s: Variant = raw.get(section, {})
	if typeof(s) != TYPE_DICTIONARY:
		return fallback
	var v: Variant = s.get(key, fallback)
	return float(v) if typeof(v) in [TYPE_INT, TYPE_FLOAT] else fallback


func get_sub(section: String, key: String) -> Dictionary:
	var s: Variant = raw.get(section, {})
	if typeof(s) != TYPE_DICTIONARY:
		return {}
	var v: Variant = s.get(key, {})
	return v if typeof(v) == TYPE_DICTIONARY else {}


func get_str(section: String, key: String, fallback := "") -> String:
	var s: Variant = raw.get(section, {})
	if typeof(s) != TYPE_DICTIONARY:
		return fallback
	return str(s.get(key, fallback))


## Mass in kilograms used by the physics.
##
## Defaults to normal load with passengers, because that is the mass at which
## the published 0.60 m/s^2 acceleration figure holds. Tare is used only when
## the caller explicitly asks for an empty train.
func mass_kg(loaded := true, dual_voltage := false) -> float:
	var key := "normal_load_dual_t" if dual_voltage else "normal_load_dc_t"
	if not loaded:
		key = "tare_dual_t" if dual_voltage else "tare_dc_t"
	return get_num("mass", key, 187.0) * 1000.0
