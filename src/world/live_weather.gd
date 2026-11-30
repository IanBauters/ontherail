class_name LiveWeather
extends Node
## Real weather for the line, from Open-Meteo, refreshed every hour.
##
## ## What it does
##
## On start and then once an hour it asks Open-Meteo for the current
## conditions at every weather point the route lists (`weather_points` in
## route.json - for Kortrijk-Deinze that is Kortrijk, Waregem and Deinze), in
## one request. Each answer is turned into a `Conditions` record: cloud cover,
## rain, fog, and the preset that best describes it. The world asks
## `conditions_at(s)` for the point nearest the train, so the weather changes
## as you drive from one end of the line to the other when it really differs.
##
## ## Offline
##
## Every good answer is written to `user://weather_cache.json`. If the network
## is down the cache is used while it is less than `CACHE_MAX_AGE_H` old; after
## that the sim falls back to a clear sky, as the project rules require - it
## never invents random weather.
##
## ## Source and licence
##
## Open-Meteo (https://open-meteo.com), free for non-commercial use with
## attribution, data CC BY 4.0. No API key. These are model nowcasts (the
## "current" block), not station observations, and the HUD says so.
##
## Android needs the INTERNET permission in the export preset for this to work.

signal updated

const ENDPOINT := "https://api.open-meteo.com/v1/forecast"
const REFRESH_S := 3600.0
## A cached answer is good enough for this long when offline.
const CACHE_MAX_AGE_H := 6.0
const CACHE_PATH := "user://weather_cache.json"

## [{name, lat, lon, s}] along the route.
var points: Array = []
## Parallel to `points`: the latest conditions at each, or empty.
var conditions: Array = []
## Unix time of the data in use, and where it came from: "live", "cache",
## or "none".
var fetched_unix := 0.0
var source := "none"
var last_error := ""

var _http: HTTPRequest
var _timer: Timer


func setup(route_points: Array) -> void:
	points = route_points
	conditions = []
	for _p in points:
		conditions.append({})
	_load_cache()
	if source == "cache":
		updated.emit.call_deferred()
	if is_inside_tree():
		_start()
	else:
		ready.connect(_start, CONNECT_ONE_SHOT)


func _start() -> void:
	_http = HTTPRequest.new()
	_http.timeout = 12.0
	add_child(_http)
	_http.request_completed.connect(_on_response)
	_timer = Timer.new()
	_timer.wait_time = REFRESH_S
	_timer.autostart = true
	add_child(_timer)
	_timer.timeout.connect(refresh)
	refresh()


func refresh() -> void:
	if points.is_empty() or _http == null:
		return
	if _http.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		return
	var err := _http.request(request_url(points))
	if err != OK:
		last_error = "request failed (%d)" % err


static func request_url(pts: Array) -> String:
	var lats: PackedStringArray = []
	var lons: PackedStringArray = []
	for p in pts:
		lats.append("%.4f" % float(p["lat"]))
		lons.append("%.4f" % float(p["lon"]))
	return ENDPOINT + "?latitude=" + ",".join(lats) + "&longitude=" + \
			",".join(lons) + "&current=temperature_2m,precipitation,rain," + \
			"showers,snowfall,weather_code,cloud_cover,visibility," + \
			"wind_speed_10m,is_day&timezone=Europe%2FBrussels"


func _on_response(result: int, code: int, _headers: PackedStringArray,
		body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		last_error = "HTTP %d / result %d" % [code, result]
		return
	var text := body.get_string_from_utf8()
	var parsed := parse_response(text, points.size())
	if parsed.is_empty():
		last_error = "could not read the answer"
		return
	conditions = parsed
	fetched_unix = Time.get_unix_time_from_system()
	source = "live"
	last_error = ""
	_save_cache(text)
	updated.emit()


## Open-Meteo answers one object for one point and an array for several.
## Returns one conditions record per point, or [] if the answer is unusable.
static func parse_response(text: String, n_points: int) -> Array:
	var data: Variant = JSON.parse_string(text)
	if data == null:
		return []
	var items: Array = data if data is Array else [data]
	if items.size() != n_points:
		return []
	var out: Array = []
	for item in items:
		if not item is Dictionary or not (item as Dictionary).has("current"):
			return []
		out.append(from_current(item["current"]))
	return out


## Turn Open-Meteo's `current` block into what the world needs.
##
## Weather codes are WMO 4677 as Open-Meteo reduces them: 0 clear, 1-3 mainly
## clear to overcast, 45/48 fog, 51-57 drizzle, 61-67 rain, 71-77 snow,
## 80-82 showers, 85-86 snow showers, 95-99 thunderstorm.
static func from_current(cur: Dictionary) -> Dictionary:
	var code := int(cur.get("weather_code", 0))
	var cloud := clampf(float(cur.get("cloud_cover", 0.0)) / 100.0, 0.0, 1.0)
	var precip := maxf(float(cur.get("precipitation", 0.0)),
			float(cur.get("rain", 0.0)) + float(cur.get("showers", 0.0)))
	var vis := float(cur.get("visibility", 24000.0))
	var fog := code == 45 or code == 48 or vis < 1000.0
	var wet := precip >= 0.1 or (code >= 51 and code <= 67) \
			or (code >= 80 and code <= 82) or code >= 95
	var preset := Weather.Preset.CLEAR
	if fog:
		preset = Weather.Preset.FOG
	elif wet:
		preset = Weather.Preset.RAIN
	elif cloud >= 0.80:
		preset = Weather.Preset.OVERCAST
	elif cloud >= 0.45 or vis < 8000.0:
		preset = Weather.Preset.HAZY
	# Rain strength from the rate: 0.2 mm/h is a drizzle, 4 mm/h is heavy.
	var rain := 0.0
	if wet:
		rain = clampf(0.25 + 0.75 * sqrt(precip / 4.0), 0.25, 1.0)
	# Visibility to fog density: Koschmieder, 3.912 / V for 2% contrast.
	var fog_density := clampf(3.912 / maxf(vis, 50.0), 0.00007, 0.02)
	return {
		"preset": preset,
		"cloud": cloud,
		"rain": rain,
		"fog_density": fog_density,
		"visibility_m": vis,
		"temp_c": float(cur.get("temperature_2m", 0.0)),
		"wind_kmh": float(cur.get("wind_speed_10m", 0.0)),
		"code": code,
		"time": str(cur.get("time", "")),
	}


## Conditions at chainage `s`: the nearest weather point that has data.
func conditions_at(s: float) -> Dictionary:
	var best := {}
	var best_d := INF
	for i in points.size():
		if i >= conditions.size() or (conditions[i] as Dictionary).is_empty():
			continue
		var d := absf(float(points[i].get("s", 0.0)) - s)
		if d < best_d:
			best_d = d
			best = conditions[i]
	return best


func has_data() -> bool:
	for c in conditions:
		if not (c as Dictionary).is_empty():
			return true
	return false


## One line for the HUD, e.g. "live 14:00 · 9 °C · light rain (Open-Meteo)".
func describe(s: float) -> String:
	var c := conditions_at(s)
	if c.is_empty():
		return "weather: no data, clear sky"
	var when := str(c.get("time", "")).right(5)
	return "%s %s · %d °C · %s · Open-Meteo" % [source, when,
			int(round(float(c.get("temp_c", 0.0)))), Weather.name_of(int(c["preset"]))]


func _save_cache(text: String) -> void:
	var f := FileAccess.open(CACHE_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({
		"fetched_unix": fetched_unix,
		"points": points,
		"body": text,
	}))


func _load_cache() -> void:
	if not FileAccess.file_exists(CACHE_PATH):
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(CACHE_PATH))
	if not data is Dictionary:
		return
	var age_h := (Time.get_unix_time_from_system() -
			float(data.get("fetched_unix", 0.0))) / 3600.0
	if age_h > CACHE_MAX_AGE_H:
		return
	# Only trust a cache made for the same points.
	if JSON.stringify(data.get("points", [])) != JSON.stringify(points):
		return
	var parsed := parse_response(str(data.get("body", "")), points.size())
	if parsed.is_empty():
		return
	conditions = parsed
	fetched_unix = float(data["fetched_unix"])
	source = "cache"
