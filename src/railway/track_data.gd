class_name TrackData
extends RefCounted
## Loads a route's binary track and exposes it in track coordinates.
##
## A route is a directed path sampled at a fixed spacing. Every train position
## is one number, `s` in metres from the route origin, and every other quantity
## (position, heading, gradient, curvature, speed limit) is a lookup into that
## sample table. This is what keeps a train from ever jumping between
## geographically close but operationally separate tracks: there is exactly one
## path, and a train is on it or not on it.
##
## **Both running tracks are carried in the file**, because line 75 is double
## track for its whole length and the second track is surveyed geometry rather
## than an offset. `points` is the driving track - the one every position lookup
## in the simulation uses - and `adjacent` is the neighbouring running track,
## used for rendering and for traffic. They are sampled at the same chainages,
## so `adjacent[i]` is the point beside `points[i]`.
##
## File layout (little endian), written by tools/build_route.py:
##
##   char[8]   magic "BTSTRK02"
##   u32       format version (2)
##   u32       sample count n
##   f64 f64   Lambert 72 origin easting, northing
##   f32       sample spacing (m)
##   f32       grid convergence (deg)
##   f32       route length (m)
##   u32       station count
##   u32       track count (2)
##   per track: f32[n] easting, f32[n] northing, f32[n] elevation
##   f32[n]    chainage  (m)
##   f32[n]    gradient  (rise/run, signed)
##   f32[n]    curvature (1/m, signed, positive = left)
##   f32[n]    speed limit (m/s)
##   then per station: u16 name length, utf8 name, f32 s, f32 offset, u16 index, u16 flags

const MAGIC := "BTSTRK02"
const FORMAT_VERSION := 2
const MAX_SAMPLES := 2_000_000

## Positions in Godot world space, one per sample: the driving track.
var points := PackedVector3Array()
## The neighbouring running track, at the same chainages. Empty on a single
## track route or a test track.
var adjacent := PackedVector3Array()
## True when the two lines were swapped on load to give left-hand running.
var swapped_for_left_running := false
## Chainage in metres, one per sample.
var chainage := PackedFloat32Array()
var grade := PackedFloat32Array()
var curvature := PackedFloat32Array()
var speed_limit := PackedFloat32Array()
## Where the stepped line speed changes, and the speed from there (m/s), in
## chainage order. Filled by SpeedSignage; empty on test tracks.
var limit_change_s := PackedFloat32Array()
var limit_change_v := PackedFloat32Array()

var sample_count := 0
var spacing := 5.0
var length := 0.0
var origin := Vector2.ZERO
var grid_convergence_deg := 0.0
var stations: Array[Dictionary] = []

var _load_error := ""


func get_error() -> String:
	return _load_error


func load_route(dir: String) -> bool:
	var path := dir.path_join("track.bin")
	if not FileAccess.file_exists(path):
		_load_error = "track.bin not found at %s" % path
		return false
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		_load_error = "track.bin is empty at %s" % path
		return false
	return load_from_bytes(bytes)


func load_from_bytes(bytes: PackedByteArray) -> bool:
	var size := bytes.size()
	if size < 48:
		_load_error = "track.bin is too short (%d bytes)" % size
		return false

	var magic := bytes.slice(0, 8).get_string_from_ascii()
	if magic != MAGIC:
		_load_error = "bad magic %s (expected %s)" % [magic, MAGIC]
		return false
	var version := bytes.decode_u32(8)
	if version != FORMAT_VERSION:
		_load_error = "unsupported format version %d" % version
		return false
	var n := bytes.decode_u32(12)
	if n < 2 or n > MAX_SAMPLES:
		_load_error = "implausible sample count %d" % n
		return false

	origin = Vector2(bytes.decode_double(16), bytes.decode_double(24))
	spacing = bytes.decode_float(32)
	grid_convergence_deg = bytes.decode_float(36)
	length = bytes.decode_float(40)
	var station_count := bytes.decode_u32(44)
	var track_count := bytes.decode_u32(48)
	sample_count = n
	if track_count < 1 or track_count > 4:
		_load_error = "implausible track count %d" % track_count
		return false

	# `track_count` position tables of n*3 floats, then four shared profiles.
	var table := 52
	var need := table + track_count * n * 4 * 3 + n * 4 * 4
	if size < need:
		_load_error = "track.bin is truncated: %d bytes, need %d" % [size, need]
		return false

	var track_positions: Array[PackedVector3Array] = []
	for t in track_count:
		var base := table + t * n * 4 * 3
		var east := _decode_floats(bytes, base, n)
		var north := _decode_floats(bytes, base + n * 4, n)
		var elev := _decode_floats(bytes, base + n * 8, n)
		track_positions.append(_to_world(east, north, elev))

	table += track_count * n * 4 * 3
	chainage = _decode_floats(bytes, table, n)
	grade = _decode_floats(bytes, table + n * 4, n)
	curvature = _decode_floats(bytes, table + n * 8, n)
	speed_limit = _decode_floats(bytes, table + n * 12, n)

	points = track_positions[0]
	adjacent = track_positions[1] if track_count > 1 else PackedVector3Array()
	# Belgium runs on the left. The route packages store the two running lines
	# in whatever order the source data had them; if the line we drive (with
	# increasing chainage) has its neighbour on its left, we are on the
	# right-hand track - wrong-line running - and opposing trains would pass on
	# the wrong side. Swap so the player is on the left-hand line.
	if has_second_track() and _neighbour_on_left():
		var tmp := points
		points = adjacent
		adjacent = tmp
		swapped_for_left_running = true

	stations.clear()
	var pos := need
	for i in station_count:
		if pos + 2 > size:
			break
		var name_len := bytes.decode_u16(pos)
		pos += 2
		var name := bytes.slice(pos, pos + name_len).get_string_from_utf8()
		pos += name_len
		if pos + 12 > size:
			break
		var s := bytes.decode_float(pos)
		var offset := bytes.decode_float(pos + 4)
		var index := bytes.decode_u16(pos + 8)
		var flags := bytes.decode_u16(pos + 10)
		pos += 12
		stations.append({
			"name": name,
			"s": s,
			"offset": offset,
			"index": index,
			"flags": flags,
		})
	_load_error = ""
	return true


## Decode `count` little-endian float32 values starting at `offset`.
## PackedByteArray.slice + to_float32_array is markedly faster than
## per-element decode_float in GDScript, which matters at load time on a phone.
static func _decode_floats(bytes: PackedByteArray, offset: int,
		count: int) -> PackedFloat32Array:
	return bytes.slice(offset, offset + count * 4).to_float32_array()


## Lambert 72 -> Godot world metres.
##
## Godot uses -Z as forward, so Lambert northing maps to -Z and Lambert easting
## to +X. The rotation by grid convergence makes true north, not grid north,
## point along -Z, so headings, sun azimuth and weather lookups agree.
## Convert a Lambert 72 position to this route's world space, using the same
## convergence rotation and origin as the track samples. Anything placed from
## geodata - scenery, signals, platforms - must go through this, or it lands
## beside the track instead of on it.
func world_from_lambert(east: float, north: float, elev: float) -> Vector3:
	var conv := deg_to_rad(grid_convergence_deg)
	var c := cos(conv)
	var sn := sin(conv)
	var dx := east - origin.x
	var dy := north - origin.y
	return Vector3(dx * c + dy * sn, elev, -(dy * c - dx * sn))


## The same conversion with the rotation precomputed, for bulk use.
##
## `world_from_lambert` recomputes the cosine and sine of the grid convergence
## on every call, which is invisible for a signal and is 181,000 pairs of trig
## calls when placing the scenery - it was most of the remaining build time.
## Callers doing more than a handful of conversions should take the basis once.
func lambert_basis() -> Dictionary:
	var conv := deg_to_rad(grid_convergence_deg)
	return {"c": cos(conv), "s": sin(conv), "ox": origin.x, "oy": origin.y}


static func world_from_basis(basis: Dictionary, east: float, north: float,
		elev: float) -> Vector3:
	var dx := east - float(basis["ox"])
	var dy := north - float(basis["oy"])
	var c := float(basis["c"])
	var sn := float(basis["s"])
	return Vector3(dx * c + dy * sn, elev, -(dy * c - dx * sn))


func _to_world(east: PackedFloat32Array, north: PackedFloat32Array,
		elev: PackedFloat32Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	out.resize(east.size())
	var conv := deg_to_rad(grid_convergence_deg)
	var c := cos(conv)
	var sn := sin(conv)
	for i in east.size():
		var dx := east[i] - origin.x
		var dy := north[i] - origin.y
		var rx := dx * c + dy * sn
		var ry := -dx * sn + dy * c
		out[i] = Vector3(rx, elev[i], -ry)
	return out


# --- sampling ---------------------------------------------------------------

func is_valid() -> bool:
	return sample_count >= 2


func clamp_s(s: float) -> float:
	return clampf(s, 0.0, length)


## Sample index and blend factor for a chainage.
func _index_for(s: float) -> Array:
	var f := s / spacing
	var i := int(floor(f))
	if i < 0:
		return [0, 0.0]
	if i >= sample_count - 1:
		return [sample_count - 2, 1.0]
	return [i, f - float(i)]


func position_at(s: float) -> Vector3:
	var r := _index_for(clamp_s(s))
	return points[r[0]].lerp(points[r[0] + 1], r[1])


## True when the route carries a neighbouring running track.
## Whether the adjacent line lies on the left of the driven line, measured at a
## few points along the route (majority vote, so a crossover cannot fool it).
func _neighbour_on_left() -> bool:
	var votes := 0
	var n := points.size()
	for k in 7:
		var i := clampi(int(float(n - 2) * (float(k) + 0.5) / 7.0), 0, n - 2)
		var t := points[i + 1] - points[i]
		var left := Vector3(t.z, 0.0, -t.x)
		votes += 1 if (adjacent[i] - points[i]).dot(left) > 0.0 else -1
	return votes > 0


## Which side of running line `index` (in its own direction of increasing
## chainage) faces away from the other line: +1 its left, -1 its right. On
## single track the field side is taken as the left.
func outer_side(index: int) -> float:
	if not has_second_track():
		return 1.0
	var probe := clampf(length * 0.5, 0.0, length)
	var d := position_on(1 - clampi(index, 0, 1), probe) - position_on(index, probe)
	return -1.0 if d.dot(left_on(index, probe)) > 0.0 else 1.0


func has_second_track() -> bool:
	return adjacent.size() == points.size() and not adjacent.is_empty()


## Position on the adjacent running track at the same chainage. Returns the
## driving-track position when the route is single track, so callers do not
## need a branch.
func adjacent_at(s: float) -> Vector3:
	if not has_second_track():
		return position_at(s)
	var r := _index_for(clamp_s(s))
	return adjacent[r[0]].lerp(adjacent[r[0] + 1], r[1])


## Position on running track `index` at chainage s: 0 is the driving track,
## 1 the adjacent one. The two are sampled at the same chainages, so `s` means
## "opposite the same point of the route" on either.
func position_on(index: int, s: float) -> Vector3:
	if index <= 0 or not has_second_track():
		return position_at(s)
	var r := _index_for(clamp_s(s))
	return adjacent[r[0]].lerp(adjacent[r[0] + 1], r[1])


## Unit tangent of running track `index` at chainage s.
func tangent_on(index: int, s: float) -> Vector3:
	if index <= 0 or not has_second_track():
		return tangent_at(s)
	var r := _index_for(clamp_s(s))
	var t := adjacent[r[0] + 1] - adjacent[r[0]]
	if t.length_squared() < 1e-12:
		return Vector3.FORWARD
	return t.normalized()


## Unit left vector of running track `index`, in the horizontal plane.
func left_on(index: int, s: float) -> Vector3:
	var t := tangent_on(index, s)
	return Vector3(t.z, 0.0, -t.x).normalized()


## Unit tangent (direction of travel) at chainage s.
func tangent_at(s: float) -> Vector3:
	var r := _index_for(clamp_s(s))
	var t := points[r[0] + 1] - points[r[0]]
	if t.length_squared() < 1e-12:
		return Vector3.FORWARD
	return t.normalized()


## Unit left vector, in the horizontal plane.
func left_at(s: float) -> Vector3:
	var t := tangent_at(s)
	return Vector3(t.z, 0.0, -t.x).normalized()


func grade_at(s: float) -> float:
	var r := _index_for(clamp_s(s))
	return lerpf(grade[r[0]], grade[r[0] + 1], r[1])


func curvature_at(s: float) -> float:
	var r := _index_for(clamp_s(s))
	return lerpf(curvature[r[0]], curvature[r[0] + 1], r[1])


func speed_limit_at(s: float) -> float:
	var r := _index_for(clamp_s(s))
	return lerpf(speed_limit[r[0]], speed_limit[r[0] + 1], r[1])


## The highest speed a train at `s` running in `dir` may have now and still
## brake to every lower zone ahead with `decel`. What a driver does with the
## announcement boards; used by the AI trains.
func braking_ceiling(s: float, dir: int, decel: float, horizon := 2500.0) -> float:
	var v := speed_limit_at(s)
	var n := limit_change_s.size()
	for k in n:
		# Entering zone k: at its start going forward, at the start of zone
		# k+1 (its far end) going backward.
		var edge := limit_change_s[k]
		var zone_v := limit_change_v[k]
		if dir < 0:
			if k == 0:
				continue
			zone_v = limit_change_v[k - 1]
		var d := float(dir) * (edge - s)
		if d <= 0.0 or d > horizon:
			continue
		v = minf(v, sqrt(zone_v * zone_v + 2.0 * decel * d))
	return v


## Next speed restriction lower than the current one, as {s, limit} or {}.
func next_restriction(s: float, horizon := 3000.0) -> Dictionary:
	var cur := speed_limit_at(s)
	var i := int(clampf(s / spacing, 0.0, float(sample_count - 1)))
	var end := mini(sample_count - 1, i + int(horizon / spacing))
	for k in range(i + 1, end + 1):
		if speed_limit[k] < cur - 0.5:
			return {"s": chainage[k], "limit": speed_limit[k]}
	return {}


func next_station(s: float) -> Dictionary:
	for st in stations:
		if st["s"] > s + 1.0:
			return st
	return {}


func station_by_name(name: String) -> Dictionary:
	for st in stations:
		if st["name"] == name:
			return st
	return {}


## Straight, level (or constant-grade) test track for the physics tests.
## Built directly in world space so the physics can be exercised without a
## route package on disk.
static func make_test_track(route_length: float, grade := 0.0,
		limit_ms := 40.0, spacing := 5.0) -> TrackData:
	var t := TrackData.new()
	t.spacing = spacing
	t.length = route_length
	t.sample_count = int(route_length / spacing) + 1
	t.points.resize(t.sample_count)
	t.chainage.resize(t.sample_count)
	t.grade.resize(t.sample_count)
	t.curvature.resize(t.sample_count)
	t.speed_limit.resize(t.sample_count)
	for i in t.sample_count:
		var s := i * spacing
		t.points[i] = Vector3(0.0, grade * s, -s)
		t.chainage[i] = s
		t.grade[i] = grade
		t.curvature[i] = 0.0
		t.speed_limit[i] = limit_ms
	return t
