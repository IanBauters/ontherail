class_name SpeedSignage
extends RefCounted
## Belgian line-speed signage: speed zones in steps of 10 km/h and the boards
## that mark them, as described in the HLT (II.A.7) and NMBS B-TR.2 section 4.
##
## The route's provisional limit is a smooth curve derived from curvature.
## Real boards only ever show tens of km/h, so the curve is turned into zones
## first and the line's limit is replaced by those zones: the board the driver
## reads and the limit the train is held to are then always the same number.
##
## Boards, per running direction:
##   reference   green triangle, point up, white figure: the line's top speed
##               is allowed again from here (refertesnelheidsbord)
##   announce    yellow triangle, point down, black figure: a lower speed
##               begins ahead, brake from here at the latest (aankondigingsbord)
##   origin      white square, figure in a black circle: the lower speed
##               applies from here (oorsprongsbord)
##   end         yellow triangle with a green border: end of the zone, speed
##               may rise to the figure, still below the reference speed
##               (einde-zonebord)

const STEP_KMH := 10
## Zones shorter than this are folded into the slower neighbour, so the line
## is not a picket fence of boards. A short *slower* stretch is kept: that is
## a real restriction, and dropping it would be unsafe.
const MIN_ZONE_M := 400.0
## Deceleration the announcement distance is worked out for, m/s^2. A service
## brake a driver uses without discomfort.
const ANNOUNCE_DECEL := 0.5
const ANNOUNCE_MARGIN_M := 150.0
const ANNOUNCE_MIN_M := 300.0
const ANNOUNCE_MAX_M := 1600.0

## Contiguous zones covering the route: {a, b, kmh}, a < b in chainage.
var zones: Array = []
var reference_kmh := 0


## Turn the track's smooth limit into zones and write the zones back into the
## track, so everything that reads `speed_limit_at` follows the boards.
static func apply(track: TrackData) -> SpeedSignage:
	var sg := SpeedSignage.new()
	if track == null or track.sample_count < 2:
		return sg
	sg.zones = _quantise(track)
	_merge_short(sg.zones)
	for z in sg.zones:
		sg.reference_kmh = maxi(sg.reference_kmh, int(z["kmh"]))
	# Write the stepped profile back, and record the change points for the
	# look-ahead (AI trains brake for a zone before they reach it).
	var changes := PackedFloat32Array()
	var values := PackedFloat32Array()
	for z in sg.zones:
		changes.append(float(z["a"]))
		values.append(float(z["kmh"]) / 3.6)
		var i0 := int(ceil(float(z["a"]) / track.spacing))
		var i1 := int(floor(float(z["b"]) / track.spacing))
		for i in range(maxi(i0, 0), mini(i1, track.sample_count - 1) + 1):
			track.speed_limit[i] = float(z["kmh"]) / 3.6
	track.limit_change_s = changes
	track.limit_change_v = values
	return sg


static func _quantise(track: TrackData) -> Array:
	var runs: Array = []
	for i in track.sample_count:
		# 2 km/h of tolerance, so a curve that sags to 119 km/h for smoothing
		# reasons does not become a 110 board.
		var kmh := int(floor((track.speed_limit[i] * 3.6 + 2.0) / STEP_KMH)) * STEP_KMH
		kmh = maxi(kmh, 30)
		var s := track.chainage[i]
		if runs.is_empty() or int(runs[-1]["kmh"]) != kmh:
			if not runs.is_empty():
				runs[-1]["b"] = s
			runs.append({"a": s, "b": s, "kmh": kmh})
	runs[0]["a"] = 0.0
	runs[-1]["b"] = track.length
	return runs


static func _merge_short(runs: Array) -> void:
	while true:
		var best := -1
		var best_len := MIN_ZONE_M
		for k in runs.size():
			var span := float(runs[k]["b"]) - float(runs[k]["a"])
			if span >= best_len:
				continue
			var lower := _lower_neighbour(runs, k)
			if lower < 0:
				continue    # a slower stretch than both sides: keep it
			best = k
			best_len = span
		if best < 0:
			break
		runs[best]["kmh"] = _lower_neighbour(runs, best)
		# Fold equal neighbours together.
		var k := 0
		while k < runs.size() - 1:
			if int(runs[k]["kmh"]) == int(runs[k + 1]["kmh"]):
				runs[k]["b"] = runs[k + 1]["b"]
				runs.remove_at(k + 1)
			else:
				k += 1


## The faster of the neighbours that are slower than run k, or -1 if none is.
static func _lower_neighbour(runs: Array, k: int) -> int:
	var own := int(runs[k]["kmh"])
	var best := -1
	for j in [k - 1, k + 1]:
		if j < 0 or j >= runs.size():
			continue
		var v := int(runs[j]["kmh"])
		if v < own:
			best = maxi(best, v)
	return best


static func announce_distance(from_kmh: int, to_kmh: int) -> float:
	var v1 := float(from_kmh) / 3.6
	var v2 := float(to_kmh) / 3.6
	var d := (v1 * v1 - v2 * v2) / (2.0 * ANNOUNCE_DECEL) + ANNOUNCE_MARGIN_M
	d = ceil(d / 50.0) * 50.0
	return clampf(d, ANNOUNCE_MIN_M, ANNOUNCE_MAX_M)


## Boards for a train running in `dir` (+1 with chainage, -1 against it), as
## [{s, kind, kmh}] in travel order. `s` is where the board stands.
func boards(dir: int, length: float) -> Array:
	var out: Array = []
	if zones.is_empty():
		return out
	var seq: Array = zones.duplicate()
	if dir < 0:
		seq.reverse()
	var first: Dictionary = seq[0]
	var start := 25.0 if dir > 0 else length - 25.0
	if int(first["kmh"]) == reference_kmh:
		out.append({"s": start, "kind": "reference", "kmh": reference_kmh})
	else:
		out.append({"s": start, "kind": "origin", "kmh": int(first["kmh"])})
	for k in range(1, seq.size()):
		var prev := int(seq[k - 1]["kmh"])
		var next := int(seq[k]["kmh"])
		# The boundary the train meets: the zone's near end in travel order.
		var sb := float(seq[k]["a"]) if dir > 0 else float(seq[k]["b"])
		if next < prev:
			var d := announce_distance(prev, next)
			var sa := sb - float(dir) * d
			# Behind the start of the route (a train starting in the station
			# is below the limit anyway): no board.
			if float(dir) * (sa - start) > 0.0:
				out.append({"s": sa, "kind": "announce", "kmh": next})
			out.append({"s": sb, "kind": "origin", "kmh": next})
		elif next == reference_kmh:
			out.append({"s": sb, "kind": "reference", "kmh": next})
		else:
			out.append({"s": sb, "kind": "end", "kmh": next})
	return out
