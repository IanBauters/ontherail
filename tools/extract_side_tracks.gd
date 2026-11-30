extends SceneTree
## Build-time tool: find the extra tracks along a route (third tracks, loops,
## sidings) in the OSM corridor data, and store them in the route package as
## (chainage, lateral offset) pairs relative to the driven line.
##
##   godot --headless --path . -s tools/extract_side_tracks.gd -- res://routes/kortrijk-deinze
##
## A way counts as an extra track where it runs within 40 m of the line and is
## more than 2.4 m from both main lines - so the main lines themselves, which
## OSM also maps, are not drawn twice.

const MAX_OFFSET := 40.0
const CLEAR_OF_MAIN := 2.4
const STEP := 5.0


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var route := args[0] if args.size() > 0 else "res://routes/kortrijk-deinze"
	var t := TrackData.new()
	if not t.load_route(route):
		push_error("cannot load " + route)
		quit(1)
		return
	var b := t.lambert_basis()
	var g: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(
			"res://data/raw/osm_corridor.geojson"))
	# Coarse spatial index of track samples, 100 m buckets.
	var buckets := {}
	for i in t.points.size():
		var k := Vector2i(int(floor(t.points[i].x / 100.0)), int(floor(t.points[i].z / 100.0)))
		if not buckets.has(k):
			buckets[k] = []
		buckets[k].append(i)

	var out: Array = []
	for f in g["features"]:
		var props: Dictionary = f["properties"]
		if props.get("kind", "") != "rail" or props.get("railway", "") != "rail":
			continue
		var coords: Array = f["geometry"]["coordinates"]
		# Densify to ~STEP metres so curves follow.
		var pts: Array = []
		for j in coords.size():
			var w := TrackData.world_from_basis(b, float(coords[j][0]), float(coords[j][1]), 0.0)
			if j > 0:
				var prev: Vector3 = pts[pts.size() - 1]
				var n := int(ceil(prev.distance_to(w) / STEP))
				for k in range(1, n):
					pts.append(prev.lerp(w, float(k) / float(n)))
			pts.append(w)
		var run: Array = []
		for w in pts:
			var best := 1e18
			var bi := -1
			var key := Vector2i(int(floor(w.x / 100.0)), int(floor(w.z / 100.0)))
			for dx in [-1, 0, 1]:
				for dz in [-1, 0, 1]:
					for i in buckets.get(key + Vector2i(dx, dz), []):
						var d := Vector2(t.points[i].x - w.x, t.points[i].z - w.z).length_squared()
						if d < best:
							best = d
							bi = i
			var keep := false
			var s := 0.0
			var off := 0.0
			if bi >= 0 and bi < t.points.size() - 1:
				s = float(bi) * t.spacing
				# Project onto the sample segment for a finer chainage.
				var a := t.points[bi]
				var tan := t.tangent_at(s)
				s += clampf((w - a).dot(tan), 0.0, t.spacing)
				var l := t.left_at(s)
				off = (w - t.position_at(s)).dot(l)
				var adj := (t.position_on(1, s) - t.position_at(s)).dot(l) \
						if t.has_second_track() else 1e9
				keep = absf(off) < MAX_OFFSET and absf(off) > CLEAR_OF_MAIN \
						and absf(off - adj) > CLEAR_OF_MAIN
			if keep:
				run.append([snappedf(s, 0.1), snappedf(off, 0.01)])
			elif run.size() >= 3:
				out.append(run)
				run = []
			else:
				run = []
		if run.size() >= 3:
			out.append(run)
	# Sort each run by chainage.
	for r in out:
		r.sort_custom(func(a, c): return a[0] < c[0])
	var path := route.path_join("side_tracks.json")
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify({
		"source": "OpenStreetMap contributors, ODbL - railway=rail ways along the route",
		"note": "Each run is [chainage m, lateral offset m (+ = left of the driven line)].",
		"tracks": out,
	}))
	print("side tracks: %d runs written to %s" % [out.size(), path])
	quit()
