class_name Timetable
extends RefCounted
## The real NMBS timetable for the route, read from routes/<route>/timetable.json
## (built from the GTFS feed by tools/extract_timetable.py).
##
## ## What it gives the game
##
##   - `services_on(date)`: the trains that actually run that day, from the
##     feed's own calendar;
##   - `pick_player_service`: the next train you can drive, departing from the
##     start of the route at or after a given time;
##   - `position_at(service, t)`: where a service should be at a time of day,
##     so the AI trains are placed where the timetable says they are when the
##     run starts, and the ones still to come enter at the right moment.
##
## Times are seconds after local midnight and can exceed 86400 for trains
## that run past midnight, exactly as in GTFS.

## Booked running speed used only where the timetable says nothing: between
## the end of the route and a train's first or last call on it. ESTIMATED.
const LINE_SPEED := 120.0 / 3.6
## How long a train starting its journey at the route's end stands in the
## platform before departure. ESTIMATED.
const ORIGIN_DWELL := 180.0

var services: Array = []
var first_date := ""
var days := 0
var station_positions: Dictionary = {}
var route_length := 0.0
var source := ""


static func load_route(route_dir: String, length: float) -> Timetable:
	var path := route_dir.path_join("timetable.json")
	if not FileAccess.file_exists(path):
		return null
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary:
		return null
	var t := Timetable.new()
	t.services = data.get("services", [])
	t.first_date = str(data.get("first_date", ""))
	t.days = int(data.get("days", 0))
	t.station_positions = data.get("station_positions", {})
	t.source = str(data.get("source", ""))
	t.route_length = length
	return t


## Index into the per-service `days` string for a date, or -1 if outside.
func day_index(y: int, m: int, d: int) -> int:
	if first_date == "":
		return -1
	var p := first_date.split("-")
	var a := Time.get_unix_time_from_datetime_dict({"year": int(p[0]),
			"month": int(p[1]), "day": int(p[2]), "hour": 12})
	var b := Time.get_unix_time_from_datetime_dict({"year": y, "month": m,
			"day": d, "hour": 12})
	var i := int(round((b - a) / 86400.0))
	return i if i >= 0 and i < days else -1


func services_on(y: int, m: int, d: int) -> Array:
	var i := day_index(y, m, d)
	if i < 0:
		return []
	var out: Array = []
	for s in services:
		var mask := str(s.get("days", ""))
		if i < mask.length() and mask[i] == "1":
			out.append(s)
	return out


## The next service running with the route (dir +1) that calls at the start of
## the route, departing at or after `after_s`. Wraps to the first of the day if
## there is none later.
func pick_player_service(day_services: Array, after_s: float) -> Dictionary:
	var best := {}
	var first := {}
	for s in day_services:
		if int(s["dir"]) != 1:
			continue
		var c0: Dictionary = s["calls"][0]
		if float(c0["s"]) > 1.0:
			continue
		var dep := float(c0["dep"])
		if first.is_empty() or dep < float(first["calls"][0]["dep"]):
			first = s
		if dep >= after_s and (best.is_empty() or dep < float(best["calls"][0]["dep"])):
			best = s
	return best if not best.is_empty() else first


## When the service enters and leaves the modelled route, extrapolating at
## LINE_SPEED past its first and last calls.
func entry_exit(s: Dictionary) -> Vector2:
	var calls: Array = s["calls"]
	var dir := int(s["dir"])
	var c0: Dictionary = calls[0]
	var cn: Dictionary = calls[calls.size() - 1]
	var start_s := 0.0 if dir > 0 else route_length
	var end_s := route_length if dir > 0 else 0.0
	var t_in := float(c0["dep"]) - absf(float(c0["s"]) - start_s) / LINE_SPEED
	if _starts_here(s):
		# Starts its journey at the end of the route: it is in the platform a
		# few minutes before it leaves, as trains are.
		t_in = float(c0["dep"]) - ORIGIN_DWELL
	var t_out := float(cn["arr"]) + absf(end_s - float(cn["s"])) / LINE_SPEED
	return Vector2(t_in, t_out)


## Where the timetable puts a service at time `t`: chainage, and whether it is
## standing at a call. Returns {} when it is not on the route at that time.
func position_at(s: Dictionary, t: float) -> Dictionary:
	var io := entry_exit(s)
	if t < io.x or t > io.y:
		return {}
	var calls: Array = s["calls"]
	var dir := int(s["dir"])
	# Before the first call: running in from the end of the route, or standing
	# in the platform if the journey starts there.
	var c0: Dictionary = calls[0]
	if _starts_here(s) and t <= float(c0["dep"]):
		return {"s": float(c0["s"]), "standing": true}
	if t < float(c0["arr"]):
		return {"s": float(c0["s"]) - float(dir) * (float(c0["arr"]) - t) * LINE_SPEED,
				"standing": false}
	for i in calls.size():
		var c: Dictionary = calls[i]
		if t <= float(c["dep"]):
			if t >= float(c["arr"]):
				return {"s": float(c["s"]), "standing": true}
			var p: Dictionary = calls[i - 1]
			var f := (t - float(p["dep"])) / maxf(float(c["arr"]) - float(p["dep"]), 1.0)
			return {"s": lerpf(float(p["s"]), float(c["s"]), clampf(f, 0.0, 1.0)),
					"standing": false}
	var cn: Dictionary = calls[calls.size() - 1]
	return {"s": float(cn["s"]) + float(dir) * (t - float(cn["dep"])) * LINE_SPEED,
			"standing": false}


## True when the service's journey begins at the end of the route it enters by.
func _starts_here(s: Dictionary) -> bool:
	var c0: Dictionary = s["calls"][0]
	var start_s := 0.0 if int(s["dir"]) > 0 else route_length
	return absf(float(c0["s"]) - start_s) < 1.0 \
			and str(s.get("origin", "")) == str(c0["station"])


## Booked arrival of `service` at `station`, or -1.
static func arrival_at(service: Dictionary, station: String) -> float:
	for c in service.get("calls", []):
		if str(c["station"]) == station:
			return float(c["arr"])
	return -1.0


static func departure_at(service: Dictionary, station: String) -> float:
	for c in service.get("calls", []):
		if str(c["station"]) == station:
			return float(c["dep"])
	return -1.0


static func hhmm(t: float) -> String:
	var d := fposmod(t, 86400.0)
	return "%02d:%02d" % [int(d / 3600.0), int(fposmod(d, 3600.0) / 60.0)]


## "IC 2316 to Gent-Sint-Pieters".
static func title(service: Dictionary) -> String:
	if service.is_empty():
		return ""
	return "%s %s to %s" % [service.get("type", ""), service.get("number", ""),
			service.get("headsign", "")]
