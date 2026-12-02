class_name SceneryMesh
extends RefCounted
## Real OpenStreetMap scenery along the corridor: buildings, roads, water,
## land use and level crossings.
##
## Why this exists
## ---------------
## Everything else in the world is either surveyed (the track) or invented to a
## documented pattern (the ground profile, the vegetation). Real building
## footprints are the one thing that makes a route read as *this* place rather
## than as generic railway: Kortrijk's town centre, the ribbon development along
## the Waregem road, the sheds at the industrial estates. A cab view of a
## Belgian line is mostly buildings passing close by, and no amount of
## procedural filler reproduces them.
##
## Data
## ----
## `data/raw/osm_corridor.geojson`, produced by tools/fetch_osm.py:
##   © OpenStreetMap contributors, ODbL 1.0.
## Everything is in EPSG:31370 and converted to world space through
## TrackData.world_from_lambert, so it aligns with the surveyed track exactly.
##
## What is derived rather than given
## ---------------------------------
## OSM carries building *footprints*, not heights. Heights here are ESTIMATED
## from the building type using typical Belgian values (a terraced house is
## about 7 m to the eaves, a church tower far more). They are documented in
## docs/04-assumptions.md and are the first thing to replace with the `height`
## and `building:levels` tags if a later extract keeps them.
##
## Ground height comes from the corridor profile, not from a terrain model, so
## a building sits on the same surface the ground mesh draws and cannot float.
##
## Cost
## ----
## ~38,000 buildings is too much for one mesh: a single merged mesh cannot be
## frustum-culled, so the whole corridor would be submitted every frame. The
## geometry is therefore bucketed into 1 km chunks along the route, and the
## renderer culls the ones behind the train.

const CHUNK_M := 1000.0
const DATA_PATH := "res://data/raw/osm_corridor.geojson"

## Typical eave heights by OSM building value, metres. ESTIMATED.
const BUILDING_HEIGHTS := {
	"house": 7.5,
	"detached": 7.5,
	"semidetached_house": 7.5,
	"terrace": 8.5,
	"residential": 11.0,
	"apartments": 13.0,
	"church": 16.0,
	"chapel": 9.0,
	"school": 10.0,
	"industrial": 8.5,
	"warehouse": 8.0,
	"retail": 6.5,
	"commercial": 9.0,
	"farm": 7.0,
	"barn": 7.5,
	"garage": 3.2,
	"garages": 3.0,
	"shed": 3.0,
	"roof": 3.5,
	"service": 4.0,
	"yes": 7.5,
}

## Carriageway half-widths by OSM highway value, metres. ESTIMATED from the
## usual Belgian cross-sections.
const ROAD_HALF_WIDTH := {
	"motorway": 6.0,
	"trunk": 5.0,
	"primary": 4.0,
	"secondary": 3.5,
	"tertiary": 3.2,
	"unclassified": 2.8,
	"residential": 2.6,
	"living_street": 2.4,
	"service": 1.9,
}

## Land-use tints, sRGB. Forest and meadow stay near the ground palette so the
## corridor does not turn into a patchwork quilt; industrial and urban read as
## the pale grey-brown of hard standing.
const LANDUSE_TINTS := {
	"forest": Color(0.24, 0.34, 0.19),
	"wood": Color(0.24, 0.34, 0.19),
	"scrub": Color(0.32, 0.38, 0.22),
	"grassland": Color(0.44, 0.50, 0.30),
	"heath": Color(0.38, 0.36, 0.24),
	"meadow": Color(0.47, 0.54, 0.31),
	"farmland": Color(0.52, 0.51, 0.34),
	"orchard": Color(0.36, 0.44, 0.24),
	"vineyard": Color(0.40, 0.44, 0.24),
	"grass": Color(0.46, 0.52, 0.30),
	"industrial": Color(0.50, 0.50, 0.49),
	"commercial": Color(0.54, 0.53, 0.52),
	"residential": Color(0.44, 0.45, 0.40),
	"quarry": Color(0.55, 0.53, 0.48),
	"cemetery": Color(0.42, 0.46, 0.36),
	"allotments": Color(0.46, 0.48, 0.30),
}

## Wall finishes of Flemish streets, sRGB, with the shader class they use
## (see building.gdshader). Mostly red and brown brick, some yellow brick, and
## a share of painted render - picked per building by footprint hash.
const HOUSE_WALLS := [
	[Color(0.56, 0.27, 0.19), 1.0],    # red brick
	[Color(0.60, 0.32, 0.21), 1.0],    # orange-red brick
	[Color(0.46, 0.28, 0.21), 1.0],    # brown brick
	[Color(0.52, 0.24, 0.18), 1.0],    # dark red brick
	[Color(0.70, 0.58, 0.42), 1.0],    # yellow brick
	[Color(0.62, 0.40, 0.30), 1.0],    # pale red brick
	[Color(0.88, 0.87, 0.83), 0.75],   # white render
	[Color(0.80, 0.77, 0.70), 0.75],   # cream render
	[Color(0.62, 0.62, 0.60), 0.75],   # grey render
]
## Roof colours: anthracite tiles dominate, then red, brown and slate.
const ROOF_TINTS := [
	Color(0.20, 0.21, 0.23), Color(0.22, 0.22, 0.24), Color(0.17, 0.18, 0.19),
	Color(0.25, 0.26, 0.28), Color(0.19, 0.19, 0.20),
	Color(0.40, 0.19, 0.14), Color(0.34, 0.17, 0.13),
	Color(0.30, 0.22, 0.18), Color(0.26, 0.28, 0.31),
]
## Industrial cladding: grey, blue-grey, green-grey and off-white panels.
const SHED_WALLS := [
	Color(0.66, 0.68, 0.69), Color(0.44, 0.50, 0.54), Color(0.50, 0.55, 0.48),
	Color(0.78, 0.78, 0.75), Color(0.56, 0.58, 0.60), Color(0.36, 0.40, 0.44),
]
## Building types that get a pitched roof when the footprint allows it.
const PITCHED := ["house", "detached", "semidetached_house", "terrace", "yes",
		"farm", "barn", "church", "chapel", "school", "residential", "farm_auxiliary"]
## Building types clad as sheds.
const SHEDS := ["industrial", "warehouse", "retail", "commercial", "service",
		"hangar", "manufacture", "garages", "roof"]


class MeshBuffer:
	## Raw triangle accumulator.
	##
	## SurfaceTool costs roughly a microsecond per vertex, and the corridor is
	## 1.2 million vertices, so building the scenery through it took 2.5 s of
	## the startup - a visible stall before the first frame on a phone. Writing
	## straight into PackedArrays and committing once through ArrayMesh is the
	## same geometry for a fraction of the cost.
	##
	## Winding follows TrackMesh._tri_facing: Godot treats a triangle as
	## front-facing when its vertices read clockwise from the viewer, so a
	## triangle whose normal is `n` must be emitted as a, c, b.
	var positions := PackedVector3Array()
	var normals := PackedVector3Array()
	var colours := PackedColorArray()
	## Only filled by the building emitter; other layers leave it empty.
	var uvs := PackedVector2Array()

	func tri(a: Vector3, b: Vector3, c: Vector3, n: Vector3,
			tint: Color) -> void:
		positions.push_back(a)
		positions.push_back(c)
		positions.push_back(b)
		for i in 3:
			normals.push_back(n)
			colours.push_back(tint)
		if not uvs.is_empty():
			for i in 3:
				uvs.push_back(Vector2.ZERO)

	## Triangle with surface coordinates for the building shader.
	func tri_uv(a: Vector3, b: Vector3, c: Vector3, n: Vector3, tint: Color,
			ua: Vector2, ub: Vector2, uc: Vector2) -> void:
		if uvs.size() < positions.size():
			uvs.resize(positions.size())
		positions.push_back(a)
		positions.push_back(c)
		positions.push_back(b)
		uvs.push_back(ua)
		uvs.push_back(uc)
		uvs.push_back(ub)
		for i in 3:
			normals.push_back(n)
			colours.push_back(tint)

	## Wall quad from a-b at the foot to the given heights, facing `n`, with
	## (along, height) coordinates; `u0` is where along the wall it starts.
	func wall_uv(a: Vector3, b: Vector3, ya: float, yb: float, n: Vector3,
			tint: Color, u0: float, ground: float) -> void:
		var len := Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z))
		var qa := Vector3(a.x, ya, a.z)
		var qb := Vector3(b.x, yb, b.z)
		var A := Vector2(u0, a.y - ground)
		var B := Vector2(u0 + len, b.y - ground)
		var QA := Vector2(u0, ya - ground)
		var QB := Vector2(u0 + len, yb - ground)
		tri_uv(a, b, qb, n, tint, A, B, QB)
		tri_uv(a, qb, qa, n, tint, A, QB, QA)

	## Quad whose front face points along `n`.
	func quad_n(a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3,
			tint: Color) -> void:
		tri(a, b, c, n, tint)
		tri(a, c, d, n, tint)

	## Quad whose front face points up, flipping the order if the geometric
	## normal points down. The two flanks of a mirrored ribbon come out with
	## opposite winding, so this cannot be assumed.
	func quad_up(a: Vector3, b: Vector3, c: Vector3, d: Vector3,
			tint: Color) -> void:
		var n := (b - a).cross(d - a)
		if n.y < 0.0:
			quad_n(a, d, c, b, -n.normalized(), tint)
		else:
			quad_n(a, b, c, d, n.normalized(), tint)

	## Quad whose front face points away from `centre`.
	func quad_outward(a: Vector3, b: Vector3, c: Vector3, d: Vector3,
			centre: Vector3, tint: Color) -> void:
		var n := (b - a).cross(d - a).normalized()
		if n.dot((a + c) * 0.5 - centre) < 0.0:
			quad_n(a, d, c, b, -n, tint)
		else:
			quad_n(a, b, c, d, n, tint)

	func is_empty() -> bool:
		return positions.is_empty()

	func commit() -> ArrayMesh:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = positions
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colours
		if not uvs.is_empty():
			if uvs.size() < positions.size():
				uvs.resize(positions.size())
			arrays[Mesh.ARRAY_TEX_UV] = uvs
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return mesh


class GroundIndex:	## Nearest-track-sample lookup on a grid, so a building can be seated on the
	## same ground surface the corridor mesh draws, and so its chunk is known
	## without a linear scan.
	##
	## This started as a per-feature strided scan over the sample table. With
	## 28,542 buildings that cost 8.7 s of load time, which on a phone is a
	## visible stall before the first frame. One grid serves both the ground
	## height and the chunk assignment, so each feature costs a handful of
	## distance tests instead of a few hundred.
	var cell := 100.0
	var grid := {}
	var points: PackedVector3Array
	var spacing := 5.0
	## Memoised per-cell answers. The corridor is 23 km2, which at 100 m cells is
	## about 2,300 cells for 28,000 buildings: resolving each cell once instead of
	## once per building is most of the load time.
	var _cell_cache := {}

	func _init(track: TrackData) -> void:
		points = track.points
		spacing = maxf(track.spacing, 0.1)
		for i in points.size():
			var p := points[i]
			var key := Vector2i(int(floor(p.x / cell)), int(floor(p.z / cell)))
			if not grid.has(key):
				grid[key] = PackedInt32Array()
			var arr: PackedInt32Array = grid[key]
			arr.append(i)
			grid[key] = arr

	## Nearest track sample to a world XZ position: {index, offset}. Searches
	## outward in rings and stops at the first ring that finds anything, which
	## is correct because a ring of empty cells cannot hold a nearer sample.
	##
	## Answers are cached per 100 m cell. The cell is coarser than the feature,
	## so a building at the edge of a cell gets the cell's answer; at this scale
	## that is a sub-metre error in ground height, which is far below anything
	## visible, and it turns a per-feature search into a per-cell one.
	func nearest(x: float, z: float) -> Dictionary:
		var cx := int(floor(x / cell))
		var cz := int(floor(z / cell))
		var key := Vector2i(cx, cz)
		if _cell_cache.has(key):
			return _cell_cache[key]
		var result := _search(cx, cz, x, z)
		_cell_cache[key] = result
		return result

	func _search(cx: int, cz: int, x: float, z: float) -> Dictionary:
		var best_i := -1
		var best_d2 := INF
		for r in range(0, 10):
			for dx in range(-r, r + 1):
				for dz in range(-r, r + 1):
					if r > 0 and absi(dx) != r and absi(dz) != r:
						continue
					var key := Vector2i(cx + dx, cz + dz)
					if not grid.has(key):
						continue
					for idx in grid[key]:
						var p := points[idx]
						var d2 := (p.x - x) * (p.x - x) + (p.z - z) * (p.z - z)
						if d2 < best_d2:
							best_d2 = d2
							best_i = idx
			if best_i >= 0:
				break
		if best_i < 0:
			return {"index": -1, "offset": INF}
		return {"index": best_i, "offset": sqrt(best_d2)}

	## Ground height and lateral offset for a world XZ position.
	func ground_at(x: float, z: float) -> Dictionary:
		var n := nearest(x, z)
		var idx: int = n["index"]
		if idx < 0:
			return {"y": 0.0, "offset": INF, "index": -1}
		return {
			"y": TrackMesh.ground_y_at(points[idx].y, float(n["offset"])),
			"offset": float(n["offset"]),
			"index": idx,
		}

	## Which 1 km scenery chunk a sample index belongs to.
	func chunk_of(idx: int) -> int:
		if idx < 0:
			return 0
		return int(float(idx) * spacing / CHUNK_M)


static func build(track: TrackData, parent: Node3D) -> Dictionary:
	if not FileAccess.file_exists(DATA_PATH):
		push_warning("scenery: %s missing, skipping" % DATA_PATH)
		return {"buildings": 0}

	var t_read0 := Time.get_ticks_msec()
	var text := FileAccess.get_file_as_string(DATA_PATH)
	if text.is_empty():
		push_warning("scenery: %s empty" % DATA_PATH)
		return {"buildings": 0}
	var parsed = JSON.parse_string(text)
	if parsed == null or not (parsed is Dictionary):
		push_warning("scenery: %s did not parse" % DATA_PATH)
		return {"buildings": 0}

	var t_parsed := Time.get_ticks_msec()
	var ground := GroundIndex.new(track)
	var basis := track.lambert_basis()
	var features: Array = parsed.get("features", [])

	# One SurfaceTool per chunk per kind-class. Buildings and the flat layers
	# use different materials, so they cannot share a mesh.
	var buckets := {}   # "kind|chunk" -> MeshBuffer (bulk) or SurfaceTool (detail)
	var counts := {"building": 0, "road": 0, "water": 0, "landuse": 0,
			"level_crossing": 0, "platform": 0, "waterway": 0, "barrier": 0,
			"power": 0}

	for ft in features:
		var props: Dictionary = ft.get("properties", {})
		var kind := str(props.get("kind", ""))
		var geom: Dictionary = ft.get("geometry", {})
		if geom.is_empty():
			continue
		match kind:
			"building":
				if _emit_building(ft, props, geom, track, basis, ground, buckets):
					counts["building"] += 1
			"road":
				if _emit_road(ft, props, geom, track, basis, ground, buckets):
					counts["road"] += 1
			"water":
				var gtype := str(geom.get("type", ""))
				if gtype == "LineString":
					# Canals, rivers and streams: the Leie is the reason this
					# corridor looks the way it does, and a waterway missing from
					# the scene is a hole in the landscape.
					if _emit_waterway(ft, props, geom, track, basis, ground, buckets):
						counts["waterway"] += 1
				elif _emit_flat(ft, props, geom, track, basis, ground, buckets, "water",
						Color(0.30, 0.40, 0.46), -0.35):
					counts["water"] += 1
			"landuse":
				var val := str(props.get("landuse", props.get("natural", "meadow")))
				var tint: Color = LANDUSE_TINTS.get(val, Color(0.46, 0.52, 0.31))
				if _emit_flat(ft, props, geom, track, basis, ground, buckets, "landuse",
						tint, -0.25):
					counts["landuse"] += 1
			"barrier":
				if _emit_barrier(ft, props, geom, track, basis, ground, buckets):
					counts["barrier"] += 1
			"power":
				if str(geom.get("type", "")) == "LineString" \
						and _emit_power(ft, props, geom, track, basis, ground, buckets):
					counts["power"] += 1
			"level_crossing":
				# The deck is already there as the road that crosses the track.
				# What is missing is the railway's own furniture: the barrier
				# posts and the St Andrew's cross, which is what makes a crossing
				# read as a crossing rather than as a road over rails.
				if _emit_crossing_furniture(ft, geom, track, basis, ground, buckets):
					counts["level_crossing"] += 1
			"platform":
				# Station platforms are built by StationMesh from the route data;
				# the OSM ones are unordered points and would double up.
				counts["platform"] += 1
			_:
				pass

	var t_emitted := Time.get_ticks_msec()
	var meshes := 0
	var triangles := 0
	for key in buckets.keys():
		var parts: PackedStringArray = key.split("|")
		var kind := parts[0]
		var entry = buckets[key]
		var mesh: ArrayMesh
		if entry is MeshBuffer:
			if entry.is_empty():
				continue
			mesh = entry.commit()
		else:
			mesh = (entry as SurfaceTool).commit()
		if mesh == null or mesh.get_surface_count() == 0:
			continue
		var mi := MeshInstance3D.new()
		mi.name = "Scenery_%s_%s" % [kind, parts[1]]
		mi.mesh = mesh
		mi.material_override = _material_for(kind)
		# Scenery never needs to cast shadows: 38,000 building shadows would
		# cost more than they add, and the corridor already reads correctly
		# with the sun's ambient fill.
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mi)
		meshes += 1
		triangles += mesh.get_faces().size() / 3

	print("scenery: %d buildings, %d roads, %d water, %d waterways, %d landuse,"
			% [counts["building"], counts["road"], counts["water"],
			counts["waterway"], counts["landuse"]])
	print("scenery: %d barriers, %d power lines, %d level crossings"
			% [counts["barrier"], counts["power"], counts["level_crossing"]])
	var t_committed := Time.get_ticks_msec()
	# Kept as a permanent diagnostic: this is the single largest load cost in the
	# project, and when it grows it should be obvious rather than felt.
	print("scenery timings: read+parse %d ms, emit %d ms, commit %d ms"
			% [t_parsed - t_read0, t_emitted - t_parsed, t_committed - t_emitted])
	print("scenery: %d meshes, %d triangles" % [meshes, triangles])
	return counts


# --- feature emitters -------------------------------------------------------

static func _emit_building(ft: Dictionary, props: Dictionary, geom: Dictionary,
		track: TrackData, basis: Dictionary, ground: GroundIndex, buckets: Dictionary) -> bool:
	if str(geom.get("type", "")) != "Polygon":
		return false
	var rings: Array = geom.get("coordinates", [])
	if rings.is_empty():
		return false
	var ring: Array = rings[0]
	if ring.size() < 4:
		return false

	# World-space footprint, minus the closing duplicate.
	var poly := PackedVector2Array()
	for i in ring.size() - 1:
		var c: Array = ring[i]
		var w := TrackData.world_from_basis(basis, float(c[0]), float(c[1]), 0.0)
		poly.append(Vector2(w.x, w.z))
	if poly.size() < 3:
		return false

	var centroid := Vector2.ZERO
	for p in poly:
		centroid += p
	centroid /= float(poly.size())

	var g := ground.ground_at(centroid.x, centroid.y)
	var base_y := float(g["y"])
	var off := float(g["offset"])
	# Buildings further out than the corridor profile describes are dropped:
	# they would sit on invented ground that the mesh does not draw.
	if off > 440.0:
		return false

	var btype := str(props.get("building", "yes"))
	var height: float = BUILDING_HEIGHTS.get(btype, 7.5)
	var h := _hash2(centroid)
	height *= 0.88 + float(h % 25) / 100.0

	# Footprint area and its oriented box, along the longest edge.
	var area := 0.0
	var longest := 0.0
	var axis := Vector2.RIGHT
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		area += a.x * b.y - b.x * a.y
		var e := b - a
		if e.length() > longest:
			longest = e.length()
			axis = e.normalized()
	area = absf(area) * 0.5
	var perp := Vector2(-axis.y, axis.x)
	var umin := INF
	var umax := -INF
	var vmin := INF
	var vmax := -INF
	for p in poly:
		var q := p - centroid
		umin = minf(umin, q.dot(axis))
		umax = maxf(umax, q.dot(axis))
		vmin = minf(vmin, q.dot(perp))
		vmax = maxf(vmax, q.dot(perp))
	var box_area := (umax - umin) * (vmax - vmin)
	var rect := area / maxf(box_area, 0.01)

	var shed := btype in SHEDS or (btype == "yes" and area > 600.0)
	var small := btype in ["garage", "garages", "shed"] or area < 22.0
	var pitched := (btype in PITCHED) and not shed and rect > 0.72 \
			and minf(umax - umin, vmax - vmin) < 15.0 and area < 450.0 and not small

	var chunk := ground.chunk_of(int(g["index"]))
	var st := _tool(buckets, "building|%03d" % chunk)
	if st.uvs.is_empty():
		st.uvs.resize(st.positions.size())

	var wall_col: Color
	var wall_cls: float
	if shed:
		wall_col = SHED_WALLS[h % SHED_WALLS.size()]
		wall_cls = 0.25
	elif small:
		var pick: Array = HOUSE_WALLS[h % 6]
		wall_col = pick[0]
		wall_cls = 0.5
	else:
		var pick: Array = HOUSE_WALLS[h % HOUSE_WALLS.size()]
		wall_col = pick[0]
		wall_cls = pick[1]
	var tint := Color(wall_col.r, wall_col.g, wall_col.b, wall_cls)
	var top_y := base_y + height
	var centre3 := Vector3(centroid.x, base_y + height * 0.5, centroid.y)

	# Walls, each facing away from the centroid, with (along, height)
	# coordinates. Windows are centred on each wall.
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		var len := a.distance_to(b)
		if len < 0.05:
			continue
		var pa := Vector3(a.x, base_y, a.y)
		var pb := Vector3(b.x, base_y, b.y)
		# Front face is the side where (b - a) x up points.
		var n := (pb - pa).cross(Vector3.UP).normalized()
		var mid := Vector3((a.x + b.x) * 0.5, centre3.y, (a.y + b.y) * 0.5)
		if n.dot(mid - centre3) < 0.0:
			n = -n
			var t := pa
			pa = pb
			pb = t
		var u0 := -fmod(len, 3.3) * 0.5
		# A wall too short for a window gets none: it is a gable end or a
		# party wall stub.
		var wt := tint
		if len < 2.6 and wall_cls > 0.6:
			wt.a = 0.5 if wall_cls > 0.9 else 0.62
		st.wall_uv(pa, pb, top_y, top_y, n, wt, u0 if len >= 2.6 else 0.0, base_y)

	var roof_col: Color = ROOF_TINTS[(h / 7) % ROOF_TINTS.size()]
	if pitched:
		_pitched_roof(st, centroid, axis, perp, umin, umax, vmin, vmax, top_y,
				base_y, btype, tint, roof_col)
	else:
		# Flat roof: bitumen, with a low parapet look from the darker edge.
		var flat := Color(0.30, 0.30, 0.31, 0.10) if not shed \
				else Color(0.52, 0.53, 0.54, 0.10)
		var n := poly.size()
		for i in n:
			var a2 := poly[i]
			var b2 := poly[(i + 1) % n]
			st.tri_uv(Vector3(centroid.x, top_y, centroid.y),
					Vector3(a2.x, top_y, a2.y),
					Vector3(b2.x, top_y, b2.y),
					Vector3.UP, flat, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
	return true


## A gable roof over the footprint's oriented box, with a small overhang and
## brick gable triangles at the ends.
##
## Which way the ridge runs: along the long side, except on a narrow, deep
## house (a terraced house, front narrower than 8 m), where the ridge runs
## parallel to the street and the gables are the party walls - which is how a
## Flemish row of houses reads from the train.
static func _pitched_roof(st: MeshBuffer, c: Vector2, axis: Vector2, perp: Vector2,
		umin: float, umax: float, vmin: float, vmax: float, eave: float,
		ground: float, btype: String, wall: Color, roof: Color) -> void:
	var lu := umax - umin
	var lv := vmax - vmin
	var ridge_dir := axis
	var across := perp
	var r0 := umin
	var r1 := umax
	var a0 := vmin
	var a1 := vmax
	var terrace_like := minf(lu, lv) < 8.0 and maxf(lu, lv) / maxf(minf(lu, lv), 0.1) > 1.35
	if (terrace_like and lu > lv) or (not terrace_like and lv > lu):
		ridge_dir = perp
		across = axis
		r0 = vmin
		r1 = vmax
		a0 = umin
		a1 = umax
	var half := (a1 - a0) * 0.5
	var pitch := deg_to_rad(52.0 if btype in ["church", "chapel"] else 40.0)
	var rise := minf(half * tan(pitch), 6.0 if btype in ["church", "chapel"] else 4.6)
	var ov := 0.35
	var am := (a0 + a1) * 0.5
	# Corners in (along ridge, across) space, then world.
	var P := func(r: float, a: float, y: float) -> Vector3:
		var q := c + ridge_dir * r + across * a
		return Vector3(q.x, y, q.y)
	var e_lo := eave - ov * tan(pitch) * 0.6
	var ra := r0 - ov * 0.5
	var rb := r1 + ov * 0.5
	var top := eave + rise
	# Two slopes. UV: x along the ridge, y down the slope from the ridge.
	var slope_len := sqrt((half + ov) * (half + ov) + (top - e_lo) * (top - e_lo))
	for side in [-1.0, 1.0]:
		var edge_a: float = am + side * (half + ov)
		var p1: Vector3 = P.call(ra, edge_a, e_lo)
		var p2: Vector3 = P.call(rb, edge_a, e_lo)
		var p3: Vector3 = P.call(rb, am, top)
		var p4: Vector3 = P.call(ra, am, top)
		var u1 := Vector2(0, slope_len)
		var u2 := Vector2(rb - ra, slope_len)
		var u3 := Vector2(rb - ra, 0)
		var u4 := Vector2(0, 0)
		var n := (p2 - p1).cross(p4 - p1)
		if n.y < 0.0:
			# Reverse the winding so the tiles face the sky.
			var tp := p2
			p2 = p4
			p4 = tp
			var tu := u2
			u2 = u4
			u4 = tu
			n = -n
		n = n.normalized()
		var col := Color(roof.r, roof.g, roof.b, 0.0)
		st.tri_uv(p1, p2, p3, n, col, u1, u2, u3)
		st.tri_uv(p1, p3, p4, n, col, u1, u3, u4)
		# Underside of the overhang, so the roof is not paper-thin from below.
		st.tri(p1, p3, p2, -n, Color(0.12, 0.12, 0.12, 0.5))
		st.tri(p1, p4, p3, -n, Color(0.12, 0.12, 0.12, 0.5))
	# Gable triangles at both ends, in the wall's own finish, no windows.
	var gw := Color(wall.r, wall.g, wall.b, 0.5 if wall.a > 0.9 else 0.62)
	for end in [r0, r1]:
		var g1: Vector3 = P.call(end, a0, eave)
		var g2: Vector3 = P.call(end, a1, eave)
		var g3: Vector3 = P.call(end, am, top)
		var ug1 := Vector2(0, eave - ground)
		var ug2 := Vector2(a1 - a0, eave - ground)
		var out := Vector3(ridge_dir.x, 0, ridge_dir.y) * (1.0 if end == r1 else -1.0)
		if (g2 - g1).cross(g3 - g1).dot(out) < 0.0:
			var tg := g1
			g1 = g2
			g2 = tg
			var tu := ug1
			ug1 = ug2
			ug2 = tu
		st.tri_uv(g1, g2, g3, out, gw, ug1, ug2, Vector2(half, top - ground))


static func _emit_flat(ft: Dictionary, props: Dictionary, geom: Dictionary,
		track: TrackData, basis: Dictionary, ground: GroundIndex, buckets: Dictionary,
		kind: String, tint: Color, y_offset: float) -> bool:
	if str(geom.get("type", "")) != "Polygon":
		return false
	var rings: Array = geom.get("coordinates", [])
	if rings.is_empty():
		return false
	var ring: Array = rings[0]
	if ring.size() < 4:
		return false

	var poly := PackedVector2Array()
	for i in ring.size() - 1:
		var c: Array = ring[i]
		var w := TrackData.world_from_basis(basis, float(c[0]), float(c[1]), 0.0)
		poly.append(Vector2(w.x, w.z))
	if poly.size() < 3:
		return false

	var centroid := Vector2.ZERO
	for p in poly:
		centroid += p
	centroid /= float(poly.size())
	var g := ground.ground_at(centroid.x, centroid.y)
	if float(g["offset"]) > 440.0:
		return false

	# The sheet is flat, so seat it at the lowest ground under its outline, not
	# at its centre: an area that reaches the railway would otherwise hang at
	# the height of the fields over the cess and across the platforms.
	var y_min := float(g["y"])
	var stride := maxi(1, poly.size() / 48)
	for i in range(0, poly.size(), stride):
		var gv := ground.ground_at(poly[i].x, poly[i].y)
		if float(gv["offset"]) < 440.0:
			y_min = minf(y_min, float(gv["y"]))
	var y := y_min + y_offset
	var chunk := ground.chunk_of(int(g["index"]))
	var st := _tool(buckets, "%s|%03d" % [kind, chunk])

	# Polygons larger than the chunk are still emitted once, into the chunk
	# their centroid falls in: splitting them would need clipping against the
	# chunk boundary for very little gain.
	# Centroid fan, for the same reason as the roof: no per-feature allocation.
	# Land-use polygons are large and often concave, so the fan is not exact
	# there - but they are flat ground tints under the corridor, seen at a
	# shallow angle, and a small overlap changes nothing.
	var n := poly.size()
	for i in n:
		var a := poly[i]
		var b := poly[(i + 1) % n]
		st.tri(Vector3(centroid.x, y, centroid.y),
				Vector3(a.x, y, a.y),
				Vector3(b.x, y, b.y),
				Vector3.UP, tint)
	return true


static func _emit_road(ft: Dictionary, props: Dictionary, geom: Dictionary,
		track: TrackData, basis: Dictionary, ground: GroundIndex, buckets: Dictionary) -> bool:
	if str(geom.get("type", "")) != "LineString":
		return false
	var coords: Array = geom.get("coordinates", [])
	if coords.size() < 2:
		return false
	var highway := str(props.get("highway", "residential"))
	var half: float = ROAD_HALF_WIDTH.get(highway, 2.5)

	var pts: Array[Vector3] = []
	for c in coords:
		var arr: Array = c
		var w := TrackData.world_from_basis(basis, float(arr[0]), float(arr[1]), 0.0)
		pts.append(w)

	# Emit in runs of 120 m so a road crossing a chunk boundary contributes to
	# both chunks instead of being culled with the far one.
	var run := 0.0
	var i := 0
	while i < pts.size() - 1:
		var a := pts[i]
		var b := pts[i + 1]
		var seg := a.distance_to(b)
		if seg < 0.01:
			i += 1
			continue
		var dir := (b - a) / seg
		var side := Vector3(dir.z, 0.0, -dir.x).normalized()
		var mid := (a + b) * 0.5
		var g := ground.ground_at(mid.x, mid.z)
		if float(g["offset"]) > 440.0:
			i += 1
			continue
		var y := float(g["y"]) - 0.06
		var chunk := ground.chunk_of(int(g["index"]))
		var st := _tool(buckets, "road|%03d" % chunk)
		var tint := Color(0.30, 0.30, 0.31) if highway in ["motorway", "trunk",
				"primary", "secondary"] else Color(0.36, 0.36, 0.36)
		st.quad_up(Vector3(a.x, y, a.z) - side * half,
				Vector3(a.x, y, a.z) + side * half,
				Vector3(b.x, y, b.z) + side * half,
				Vector3(b.x, y, b.z) - side * half, tint)
		run += seg
		i += 1
	return true


# --- helpers ----------------------------------------------------------------

static func _tool(buckets: Dictionary, key: String) -> MeshBuffer:
	if not buckets.has(key):
		buckets[key] = MeshBuffer.new()
	return buckets[key]


## Small-detail buckets stay on SurfaceTool: the box helpers already exist for
## it, and power lines and crossing furniture are a few dozen features, so the
## per-vertex cost that made the bulk path slow does not matter here.
static func _st_tool(buckets: Dictionary, key: String) -> SurfaceTool:
	if not buckets.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		buckets[key] = st
	return buckets[key]


static func _hash2(v: Vector2) -> int:
	var h := int(round(v.x * 7.0)) * 73856093
	h = h ^ (int(round(v.y * 7.0)) * 19349663)
	return absi(h)


static func _emit_waterway(ft: Dictionary, props: Dictionary, geom: Dictionary,
		track: TrackData, basis: Dictionary, ground: GroundIndex, buckets: Dictionary) -> bool:
	var coords: Array = geom.get("coordinates", [])
	if coords.size() < 2:
		return false
	var wtype := str(props.get("waterway", "stream"))
	var half := 9.0 if wtype == "canal" else (6.0 if wtype == "river" else 1.6)
	var pts: Array[Vector3] = []
	for c in coords:
		var arr: Array = c
		var w := TrackData.world_from_basis(basis, float(arr[0]), float(arr[1]), 0.0)
		pts.append(w)

	for i in pts.size() - 1:
		var a := pts[i]
		var b := pts[i + 1]
		var seg := a.distance_to(b)
		if seg < 0.01:
			continue
		var dir := (b - a) / seg
		var side := Vector3(dir.z, 0.0, -dir.x).normalized()
		var mid := (a + b) * 0.5
		var g := ground.ground_at(mid.x, mid.z)
		if float(g["offset"]) > 440.0:
			continue
		var y := float(g["y"]) - 0.30
		var st := _tool(buckets, "waterway|%03d" % ground.chunk_of(int(g["index"])))
		st.quad_up(Vector3(a.x, y, a.z) - side * half,
				Vector3(a.x, y, a.z) + side * half,
				Vector3(b.x, y, b.z) + side * half,
				Vector3(b.x, y, b.z) - side * half,
				Color(0.30, 0.40, 0.46))
	return true


## Hedges, fences and walls along field boundaries. These matter more than they
## sound: they are what separates a Flemish field from the next one, and without
## them the countryside is a single green sheet.
static func _emit_barrier(ft: Dictionary, props: Dictionary, geom: Dictionary,
		track: TrackData, basis: Dictionary, ground: GroundIndex, buckets: Dictionary) -> bool:
	var coords: Array = geom.get("coordinates", [])
	if coords.size() < 2:
		return false
	var btype := str(props.get("barrier", "hedge"))
	var height := 1.8 if btype == "hedge" else (1.4 if btype == "wall" else 1.1)
	var tint := Color(0.26, 0.34, 0.20) if btype == "hedge" \
			else Color(0.48, 0.47, 0.44)
	var thickness := 0.7 if btype == "hedge" else 0.25

	var pts: Array[Vector3] = []
	for c in coords:
		var arr: Array = c
		var w := TrackData.world_from_basis(basis, float(arr[0]), float(arr[1]), 0.0)
		pts.append(w)

	for i in pts.size() - 1:
		var a := pts[i]
		var b := pts[i + 1]
		var seg := a.distance_to(b)
		if seg < 0.1:
			continue
		var dir := (b - a) / seg
		var side := Vector3(dir.z, 0.0, -dir.x).normalized() * (thickness * 0.5)
		var mid := (a + b) * 0.5
		var g := ground.ground_at(mid.x, mid.z)
		if float(g["offset"]) > 440.0:
			continue
		var y := float(g["y"])
		var st := _tool(buckets, "barrier|%03d" % ground.chunk_of(int(g["index"])))
		var centre := Vector3(mid.x, y + height * 0.5, mid.z)
		var a0 := Vector3(a.x, y, a.z) - side
		var a1 := Vector3(a.x, y, a.z) + side
		var b1 := Vector3(b.x, y, b.z) + side
		var b0 := Vector3(b.x, y, b.z) - side
		var t0 := a0 + Vector3.UP * height
		var t1 := a1 + Vector3.UP * height
		var t2 := b1 + Vector3.UP * height
		var t3 := b0 + Vector3.UP * height
		st.quad_outward(a0, a1, t1, t0, centre, tint)
		st.quad_outward(b0, b1, t2, t3, centre, tint)
		st.quad_up(t0, t1, t2, t3, tint)
	return true


## Overhead power lines: a catenary of thin wire between pylons. Only the wire
## is drawn; pylons are sparse enough that a missing one is not noticed, and
## adding them would double the geometry for no reading gain.
static func _emit_power(ft: Dictionary, props: Dictionary, geom: Dictionary,
		track: TrackData, basis: Dictionary, ground: GroundIndex, buckets: Dictionary) -> bool:
	var coords: Array = geom.get("coordinates", [])
	if coords.size() < 2:
		return false
	var pts: Array[Vector3] = []
	for c in coords:
		var arr: Array = c
		var w := TrackData.world_from_basis(basis, float(arr[0]), float(arr[1]), 0.0)
		pts.append(w)
	for i in pts.size() - 1:
		var a := pts[i]
		var b := pts[i + 1]
		var mid := (a + b) * 0.5
		var g := ground.ground_at(mid.x, mid.z)
		if float(g["offset"]) > 440.0:
			continue
		var ga := ground.ground_at(a.x, a.z)
		var gb := ground.ground_at(b.x, b.z)
		var ya := float(ga["y"]) + 12.0
		var yb := float(gb["y"]) + 12.0
		var st := _st_tool(buckets, "power|%03d" % ground.chunk_of(int(g["index"])))
		TrackMesh._box_at_between(st,
				Vector3(a.x, ya, a.z), Vector3(b.x, yb, b.z), 0.05)
	return true


## Level crossing furniture: barrier posts on both approaches and the
## St Andrew's cross. The road deck itself is the road that crosses the track.
static func _emit_crossing_furniture(ft: Dictionary, geom: Dictionary,
		track: TrackData, basis: Dictionary, ground: GroundIndex, buckets: Dictionary) -> bool:
	var coords: Array = geom.get("coordinates", [])
	if coords.size() < 2:
		return false
	var w := TrackData.world_from_basis(basis, float(coords[0]), float(coords[1]), 0.0)
	var pos := Vector2(w.x, w.z)
	var g := ground.ground_at(pos.x, pos.y)
	if float(g["offset"]) > 60.0:
		return false
	var idx: int = g["index"]
	if idx < 0:
		return false
	var st := _st_tool(buckets, "crossing|%03d" % ground.chunk_of(idx))
	var y := float(g["y"])
	# Two barrier posts, one either side of the track, 4 m out.
	var l := track.left_at(float(idx) * track.spacing)
	var t := track.tangent_at(float(idx) * track.spacing)
	for sgn in [-1.0, 1.0]:
		var base: Vector3 = Vector3(pos.x, y, pos.y) + l * (4.2 * sgn)
		TrackMesh._box_at(st, base + Vector3.UP * 1.5,
				Vector3(0.16, 3.0, 0.16), l, t)
		# Barrier arm, lowered across the road when closed. Drawn raised here:
		# a crossing with no train in sight has its barriers up.
		TrackMesh._box_at(st, base + Vector3.UP * 2.85,
				Vector3(0.10, 0.10, 4.0), l, t)
	return true


static func _material_for(kind: String) -> Material:
	match kind:
		"building":
			return Materials.buildings()
		"road":
			return Materials.road()
		"water", "waterway":
			return Materials.water()
		"barrier":
			return Materials.landuse()
		"power", "crossing":
			return Materials.catenary()
		_:
			return Materials.landuse()
