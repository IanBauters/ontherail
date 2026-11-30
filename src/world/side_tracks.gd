class_name SideTracks
extends RefCounted
## The extra tracks along the route - Waregem's third track, the yards at
## Kortrijk and Deinze, sidings - from routes/<route>/side_tracks.json (built
## from OpenStreetMap by tools/extract_side_tracks.gd).
##
## Each run is a list of (chainage, lateral offset) pairs relative to the
## driven line, so it follows the line's height and curvature. Drawn with the
## same ballast, rails and sleepers as the main lines; scenery only - no train
## runs on them.

const STEP := 2.0
const SLEEPER_SPACING := 0.65

## Loaded runs: Array of PackedVector2Array (x = chainage, y = offset).
static var runs: Array = []


static func load_route(route_dir: String) -> void:
	runs.clear()
	var path := route_dir.path_join("side_tracks.json")
	if not FileAccess.file_exists(path):
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary:
		return
	for r in (data as Dictionary).get("tracks", []):
		var pts := PackedVector2Array()
		for p in r:
			pts.append(Vector2(float(p[0]), float(p[1])))
		if pts.size() >= 3 and pts[pts.size() - 1].x - pts[0].x >= 30.0:
			runs.append(pts)


## Lateral offset of the nearest side track on `side` (+1 left, -1 right of
## the driven line) at chainage `s`, or INF if none within `max_off`.
static func nearest_offset(s: float, side: float, max_off := 16.0) -> float:
	var best := INF
	for r in runs:
		var pts: PackedVector2Array = r
		if s < pts[0].x or s > pts[pts.size() - 1].x:
			continue
		var off := _offset_at(pts, s)
		if off * side > 0.0 and absf(off) < max_off and absf(off) < absf(best):
			best = off
	return best


static func _offset_at(pts: PackedVector2Array, s: float) -> float:
	for i in pts.size() - 1:
		if s >= pts[i].x and s <= pts[i + 1].x:
			var span := maxf(pts[i + 1].x - pts[i].x, 0.001)
			return lerpf(pts[i].y, pts[i + 1].y, (s - pts[i].x) / span)
	return pts[pts.size() - 1].y


static func build(track: TrackData, parent: Node3D) -> void:
	if runs.is_empty():
		return
	var ballast := SurfaceTool.new()
	ballast.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rails := SurfaceTool.new()
	rails.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sleepers := SurfaceTool.new()
	sleepers.begin(Mesh.PRIMITIVE_TRIANGLES)

	for r in runs:
		var pts: PackedVector2Array = r
		# Resample the run along the line every STEP metres.
		var centres := PackedVector3Array()
		var s := pts[0].x
		var s_end := pts[pts.size() - 1].x
		while s <= s_end + 0.01:
			var off := _offset_at(pts, s)
			centres.append(track.position_at(s) + track.left_at(s) * off)
			s += STEP
		if centres.size() < 2:
			continue
		var since_sleeper := 0.0
		for i in centres.size() - 1:
			var a := centres[i]
			var b := centres[i + 1]
			var tan := b - a
			var seg := tan.length()
			if seg < 0.01:
				continue
			tan /= seg
			var left := Vector3(tan.z, 0.0, -tan.x).normalized()
			# Ballast bed.
			var hw := TrackMesh.BALLAST_HALF_WIDTH * 0.85
			TrackMesh._quad_up(ballast, a + left * hw, a - left * hw,
					b - left * hw, b + left * hw)
			# Rails: two thin boxes per segment.
			for side in [-1.0, 1.0]:
				var o: Vector3 = left * (float(side) * TrackMesh.GAUGE * 0.5)
				var mid: Vector3 = (a + b) * 0.5 + o + Vector3.UP * 0.20
				TrackMesh._box_at(rails, mid, Vector3(0.07, 0.15, seg + 0.02), left, tan)
			# Sleepers.
			var d := SLEEPER_SPACING - since_sleeper
			while d <= seg:
				var p := a + tan * d + Vector3.UP * 0.06
				TrackMesh._box_at(sleepers, p, Vector3(2.5, 0.16, 0.26), left, tan)
				d += SLEEPER_SPACING
			since_sleeper = seg - (d - SLEEPER_SPACING)

	for pair in [[ballast, Materials.ballast(), "SideBallast"],
			[rails, Materials.rail(), "SideRails"],
			[sleepers, Materials.sleeper(), "SideSleepers"]]:
		var st: SurfaceTool = pair[0]
		st.generate_normals()
		var mi := MeshInstance3D.new()
		mi.name = pair[2]
		mi.mesh = st.commit()
		mi.material_override = pair[1]
		parent.add_child(mi)
