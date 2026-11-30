class_name SessionConfig
extends RefCounted
## What the player chose in the menu: route, weather, protection system,
## difficulty, starting point.
##
## Kept as a plain object rather than read from `_args` everywhere, because the
## same values arrive from two sources - the command line for headless runs and
## screenshots, and the menu for interactive play - and a single place that
## resolves both is the only way they stay consistent. Command-line values win
## when present, so a screenshot run is reproducible even if the menu was used
## last.

var route_dir := "res://routes/kortrijk-deinze"
var route_name := "Kortrijk – Deinze"
var start_km := 0.0
var weather := Weather.Preset.OVERCAST
## Real weather from Open-Meteo instead of a preset. When set, `weather` is
## only the fallback used until the first answer arrives (clear, per the
## project rules), and the run starts at the current local time.
var weather_live := false
var protection_mode := Protection.Mode.TBL1PLUS
var difficulty := Difficulty.Level.STANDARD
var ai_traffic := true
var autodrive := false
## Local clock time at the start of the run, in hours (8.0 = 08:00). The sun is
## computed from this and the date rather than chosen, so a November evening run
## is dark because it is dark in November, not because a preset says so.
var start_hour := 11.0
var date_year := 2026
var date_month := 11
var date_day := 29
## How many simulated seconds pass per real second. 1 is real time; a large
## value makes a day pass in a few minutes, which is the only way to see the
## light change on a 26 km line.
var time_scale := 1.0
## Straight to the cab, skipping the title. Set by the menu, or by --screenshot.
var skip_menu := false


## Resolve from command-line arguments, falling back to defaults.
static func from_args(args: Dictionary) -> SessionConfig:
	var c := SessionConfig.new()
	c.route_dir = str(args.get("route", c.route_dir))
	c.start_km = float(args.get("start-km", "0"))
	var wname := str(args.get("weather", "live")).to_lower()
	c.weather_live = wname == "live"
	c.weather = Weather.Preset.CLEAR if c.weather_live else Weather.from_string(wname)
	c.difficulty = Difficulty.from_string(str(args.get("difficulty", "standard")))
	c.ai_traffic = not args.has("no-traffic")
	c.autodrive = args.has("autodrive")

	# --time=HH:MM (local), --date=YYYY-MM-DD, --time-scale=N
	c.start_hour = _parse_time(str(args.get("time", "11:00")), c.start_hour)
	var date := _parse_date(str(args.get("date", "")), c.date_year,
			c.date_month, c.date_day)
	c.date_year = date.x
	c.date_month = date.y
	c.date_day = date.z
	c.time_scale = maxf(float(args.get("time-scale", "1")), 0.0)
	match str(args.get("protection", "tbl1+")).to_lower():
		"etcs", "etcs2", "l2":
			c.protection_mode = Protection.Mode.ETCS
		"none", "off":
			c.protection_mode = Protection.Mode.NONE
		_:
			c.protection_mode = Protection.Mode.TBL1PLUS
	# Headless runs and screenshots never show the menu: there is either no
	# display or a fixed frame budget.
	c.skip_menu = args.has("screenshot") or args.has("selftest") \
			or args.has("probe") or args.has("probe-track") \
			or args.has("probe-colour") or args.has("probe-traffic") \
			or args.has("autostart") or DisplayServer.get_name() == "headless"
	return c


## "HH:MM" to hours. Anything unparseable keeps the fallback rather than
## silently becoming midnight.
static func _parse_time(text: String, fallback: float) -> float:
	var parts := text.split(":")
	if parts.size() != 2:
		return fallback
	if not parts[0].is_valid_int() or not parts[1].is_valid_int():
		return fallback
	var h := int(parts[0])
	var m := int(parts[1])
	if h < 0 or h > 23 or m < 0 or m > 59:
		return fallback
	return float(h) + float(m) / 60.0


## "YYYY-MM-DD" to (year, month, day). An empty or malformed string keeps the
## fallback, which is the session's default date.
static func _parse_date(text: String, y0: int, m0: int, d0: int) -> Vector3i:
	var parts := text.split("-")
	if parts.size() != 3:
		return Vector3i(y0, m0, d0)
	for p in parts:
		if not p.is_valid_int():
			return Vector3i(y0, m0, d0)
	var y := int(parts[0])
	var mo := int(parts[1])
	var d := int(parts[2])
	if mo < 1 or mo > 12 or d < 1 or d > 31:
		return Vector3i(y0, m0, d0)
	return Vector3i(y, mo, d)


## Unix time (UTC) for this session's start instant.
##
## Belgium is UTC+1 in winter and UTC+2 in summer. Rather than hard-code the
## rule - which has exceptions and a history - the offset is taken from the
## system's own zone database via Godot's Time, so the run uses the same clock
## the player's phone would.
func start_unix_utc() -> float:
	# The offset depends on the instant, and the instant depends on the offset,
	# so resolve it once from a first guess and once from the result. One step is
	# enough: no transition falls inside a two-hour window at a fixed hour.
	var guess := SunPosition.unix_utc(date_year, date_month, date_day, start_hour)
	var offset := _utc_offset_at(guess - 3600.0)
	return guess - offset


## Seconds east of UTC at an instant, for Belgium.
##
## Godot exposes only the *current* system offset, which is wrong for a run set
## in another season - a November evening chosen in July would be lit as if it
## were summer. The rule itself is unambiguous and has not changed since 1996:
## Europe/Brussels is UTC+1, and UTC+2 from the last Sunday in March at 01:00 UTC
## until the last Sunday in October at 01:00 UTC. Computing it from the rule is
## exact for any date, which reading the clock is not.
##
## A run set before 1996 would be an hour out; the simulator has no reason to
## offer one.
static func _utc_offset_at(unix_utc: float) -> float:
	var parts: Dictionary = Time.get_datetime_dict_from_unix_time(int(unix_utc))
	var year: int = parts["year"]
	var march_end := _last_sunday(year, 3)
	var october_end := _last_sunday(year, 10)
	# 01:00 UTC on the transition day.
	var summer_start := SunPosition.unix_utc(year, 3, march_end, 1.0)
	var summer_end := SunPosition.unix_utc(year, 10, october_end, 1.0)
	if unix_utc >= summer_start and unix_utc < summer_end:
		return 7200.0
	return 3600.0


## Day of month of the last Sunday in a month.
static func _last_sunday(year: int, month: int) -> int:
	# Day of week for the last day, then step back to Sunday. 1970-01-01 was a
	# Thursday, so 0 = Thursday.
	var last := _days_in_month(year, month)
	var days := SunPosition._days_from_civil(year, month, last)
	var dow := posmod(days + 4, 7)   # 0 = Sunday
	return last - dow


static func _days_in_month(year: int, month: int) -> int:
	if month == 2:
		var leap := (year % 4 == 0 and year % 100 != 0) or year % 400 == 0
		return 29 if leap else 28
	if month in [4, 6, 9, 11]:
		return 30
	return 31


func protection_name() -> String:
	match protection_mode:
		Protection.Mode.ETCS:
			return "ETCS Level 2"
		Protection.Mode.NONE:
			return "no protection"
		_:
			return "TBL1+"


func weather_name() -> String:
	return "live" if weather_live else Weather.name_of(weather)


## Live weather only makes sense at the real time of day: start the run now.
func use_current_time() -> void:
	var t := Time.get_datetime_dict_from_system()
	start_hour = float(t["hour"]) + float(t["minute"]) / 60.0
	date_year = int(t["year"])
	date_month = int(t["month"])
	date_day = int(t["day"])


func difficulty_name() -> String:
	return Difficulty.name_of(difficulty)
