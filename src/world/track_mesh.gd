class_name TrackMesh
extends RefCounted
## Builds the visible permanent way from the route sample table.
##
## Three separate concerns, because they have different lifetimes:
##
##   ballast + rails  static, whole route, split into chunks so the renderer can
##                    cull what is behind the train
##   sleepers         only within a window around the train, rebuilt as it moves;
##                    a 41 km route needs ~69,000 sleepers and there is no
##                    reason to keep the far ones in memory
##   platform edges   static, at stations
##
## Geometry is built in the track's own frame (tangent / left / up), so a curve
## is followed exactly rather than being approximated by straight chords.

const CHUNK_M := 750.0
const SLEEPER_WINDOW_M := 400.0
const SLEEPER_REBUILD_M := 120.0

const GAUGE := 1.435
const RAIL_HEAD_HALF := 0.035
const RAIL_HEIGHT := 0.172
const BALLAST_HALF_WIDTH := 2.4
const BALLAST_DROP := 0.32


static func build_static(track: TrackData, parent: Node3D) -> void:
	var track_count := 2 if track.has_second_track() else 1
	var chunks := int(ceil(track.length / CHUNK_M))
	for ti in track_count:
		for c in chunks:
			var s0 := c * CHUNK_M
			var s1 := minf(track.length, s0 + CHUNK_M)
			if s1 - s0 < 2.0:
				continue
			var ballast := _ribbon(track, ti, s0, s1, BALLAST_HALF_WIDTH,
					-BALLAST_DROP)
			var mi := MeshInstance3D.new()
			mi.name = "Ballast%d_%d" % [ti, c]
			mi.mesh = ballast
			mi.material_override = Materials.ballast()
			parent.add_child(mi)

			for side in [-1.0, 1.0]:
				var rail := _rail_prism(track, ti, s0, s1, side * GAUGE * 0.5)
				var ri := MeshInstance3D.new()
				ri.name = "Rail%d_%d_%d" % [ti, c, int(side)]
				ri.mesh = rail
				ri.material_override = Materials.rail()
				parent.add_child(ri)


## Sleepers within a window around `centre_s`. Returns the node so the caller
## can free and rebuild it as the train moves.
##
## Both running tracks are included: on a double-track line the sleeper ends
## reach out to the cess on the outer side, and a second track with no sleepers
## under it is the single most obvious "this is not finished" detail in a cab
## view looking across at the other line.
static func build_sleepers(track: TrackData, centre_s: float) -> MeshInstance3D:
	var s0 := maxf(0.0, centre_s - SLEEPER_WINDOW_M)
	var s1 := minf(track.length, centre_s + SLEEPER_WINDOW_M)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var spacing := 0.63
	var half_len := 1.25
	var half_w := 0.13
	var top := 0.02
	var track_count := 2 if track.has_second_track() else 1
	for ti in track_count:
		var s := s0
		while s < s1:
			var c := track.position_on(ti, s)
			var l := track.left_on(ti, s)
			var t := track.tangent_on(ti, s)
			var a := c - l * half_len + t * half_w
			var b := c + l * half_len + t * half_w
			var d := c + l * half_len - t * half_w
			var e := c - l * half_len - t * half_w
			_quad_up(st, a + Vector3.UP * top, b + Vector3.UP * top,
					d + Vector3.UP * top, e + Vector3.UP * top)
			s += spacing
	var mi := MeshInstance3D.new()
	mi.name = "Sleepers"
	mi.mesh = st.commit()
	mi.material_override = Materials.sleeper()
	return mi


## Cross-section of the corridor terrain: offset from the track centre (m) and
## height below the formation (m).
##
## Two hard constraints, both learned the hard way:
##
## **It must not reach far.** The route's tightest curve is 530 m, and offsetting
## a curve outward by more than its radius inverts the offset: the outer ring
## folds through itself and pokes up out of the ground. Every offset here stays
## inside that radius, which is why the profile stops at 380 m.
##
## **It must not plunge.** The earlier version ended at a shallow 2 km skirt and
## relied on a giant distant plane to fill the rest of the world; the plane and
## the skirt fought for the same pixels along the whole horizon and the plane
## won, so the fields rendered as a pale sheet with the corridor visible only as
## a wedge near the track. Replacing that with a steep plunge fixed the plane but
## produced a bright band across the horizon, because a steep downward slope is
## fully lit and reads as a wall. Levelling off instead lets the ground fall away
## gently and meet the sky at the true horizon.
##
## Looking along the route, the corridor ground runs the full 41 km, so it reaches
## the horizon on its own; the profile's outer edge is only visible out of the
## side windows.
##
## This is invented terrain, not surveyed. It is a shallow cutting/embankment
## profile of the right order for the Flemish plain; Phase 6 replaces it with
## DHMV II elevation data. Everything that needs to know where the ground is -
## the corridor mesh and the vegetation placement - reads this one table, so the
## two can never disagree and leave trees floating.
const GROUND_PROFILE := [
	[BALLAST_HALF_WIDTH, BALLAST_DROP],
	[7.4, 2.70],
	[60.0, 5.00],
	[200.0, 7.40],
	[380.0, 9.20],
	[450.0, 9.60],
]


## Absolute world height of the corridor ground at a lateral offset.
##
## Linear interpolation across GROUND_PROFILE. Offsets beyond the last entry are
## clamped to it, which only matters for a caller asking about ground past the
## horizon - the mesh itself never goes there.
static func ground_y_at(route_y: float, offset: float) -> float:
	var off := absf(offset)
	var prev_off: float = GROUND_PROFILE[0][0]
	var prev_drop: float = GROUND_PROFILE[0][1]
	for i in range(1, GROUND_PROFILE.size()):
		var entry: Array = GROUND_PROFILE[i]
		var o: float = entry[0]
		var d: float = entry[1]
		if off <= o:
			var t := clampf((off - prev_off) / maxf(o - prev_off, 0.001), 0.0, 1.0)
			return route_y - lerpf(prev_drop, d, t)
		prev_off = o
		prev_drop = d
	var last: Array = GROUND_PROFILE[GROUND_PROFILE.size() - 1]
	return route_y - float(last[1])


## Ground either side of the formation, following the route elevation.
##
## Winding is forced upward per quad rather than assumed. A ribbon whose left
## and right flanks are mirrored has opposite winding on each side, and the
## first version of this function produced a corridor where only one side was
## visible - the other was backface-culled.
static func build_ground(track: TrackData, parent: Node3D) -> void:
	var step := 20.0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var s := 0.0
	var prev_l := PackedVector3Array()
	var prev_r := PackedVector3Array()
	var first := true
	while s <= track.length:
		var c := track.position_at(s)
		var l := track.left_at(s)
		var row_l := PackedVector3Array()
		var row_r := PackedVector3Array()
		for entry in GROUND_PROFILE:
			var off: float = entry[0]
			var y := ground_y_at(c.y, off)
			row_l.append(Vector3(c.x + l.x * off, y, c.z + l.z * off))
			row_r.append(Vector3(c.x - l.x * off, y, c.z - l.z * off))
		if not first:
			for i in GROUND_PROFILE.size() - 1:
				var mid_l := (prev_l[i] + row_l[i + 1]) * 0.5
				var mid_r := (prev_r[i] + row_r[i + 1]) * 0.5
				_quad_up(st, prev_l[i], prev_l[i + 1], row_l[i + 1], row_l[i],
						_ground_tint(mid_l))
				_quad_up(st, prev_r[i], row_r[i], row_r[i + 1], prev_r[i + 1],
						_ground_tint(mid_r))
		prev_l = row_l
		prev_r = row_r
		first = false
		s += step
	var mi := MeshInstance3D.new()
	mi.name = "Ground"
	mi.mesh = st.commit()
	mi.material_override = Materials.ground()
	parent.add_child(mi)


## Overhead line equipment: one mast roughly every 55 m, alternating sides,
## with a cantilever arm reaching over the track and a contact wire above it.
##
## This is not decoration. On a route with no buildings, masts are what give the
## eye a sense of speed and distance; without them the corridor is a featureless
## ribbon and 120 km/h looks like standing still. Spacing and height are typical
## Belgian 3 kV DC values; the exact structures are a Phase 6 modelling task.
##
## The contact wire is staggered - it zig-zags across the track between masts,
## as a real one does. Without stagger a single straight wire sits directly
## overhead and reads as a black bar across the screen.
static func build_catenary(track: TrackData, parent: Node3D) -> void:
	const SPACING := 55.0
	const MAST_OFFSET := 3.35
	const MAST_HEIGHT := 7.4
	const WIRE_HEIGHT := 5.35
	const STAGGER := 0.22
	const WIRE_THICKNESS := 0.035

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var track_count := 2 if track.has_second_track() else 1

	# Masts stand on the outside of the formation, so on double track each track
	# has its own row and neither row sits between the rails. Which side is
	# "outside" comes from the data: compare the adjacent track against the
	# driving track's left vector rather than assuming a hand.
	var adjacent_on_left := true
	if track_count > 1:
		var probe := minf(1000.0, track.length * 0.5)
		var l := track.left_on(0, probe)
		var d := track.position_on(1, probe) - track.position_on(0, probe)
		adjacent_on_left = d.dot(l) > 0.0

	for ti in track_count:
		# Outer side of this track: right for track 0, left for track 1 when the
		# neighbour is on the left, and mirrored when it is not.
		var outer := -1.0 if ti == 0 else 1.0
		if not adjacent_on_left:
			outer = -outer
		# Offset the two mast rows so they do not read as one row of double
		# masts, which is what happens when they line up across the formation.
		var s := 15.0 + float(ti) * SPACING * 0.5
		var prev_wire := Vector3.ZERO
		var have_wire := false
		while s < track.length:
			var c := track.position_on(ti, s)
			var l := track.left_on(ti, s)
			var t := track.tangent_on(ti, s)
			var base := c + l * (MAST_OFFSET * outer) + Vector3.DOWN * 0.35

			# Mast: a slim vertical post.
			_box_at(st, base + Vector3.UP * MAST_HEIGHT * 0.5,
					Vector3(0.20, MAST_HEIGHT, 0.20), l, t)

			# Cantilever arm reaching over the running line. `_box_at` puts size.x
			# along `left` and size.z along the tangent, so the length belongs on x:
			# with it on z the arm ran 3.35 m *along the track* instead of across it,
			# and hung in the air beside the mast with nothing attached to either end.
			var arm_len := MAST_OFFSET
			var arm_mid := base + Vector3.UP * (WIRE_HEIGHT + 0.60) \
					- l * (arm_len * 0.5 * outer)
			_box_at(st, arm_mid, Vector3(arm_len, 0.09, 0.09), l, t)

			# Registration arm dropping to the contact wire height.
			_box_at(st, base + Vector3.UP * (WIRE_HEIGHT + 0.30) - l * (arm_len * outer),
					Vector3(0.06, 0.60, 0.06), l, t)

			# Contact wire, staggered to the mast side at this support.
			var wire := c + l * (STAGGER * outer) + Vector3.UP * WIRE_HEIGHT
			if have_wire:
				# A thin crossed bar rather than a ribbon: it must be visible from
				# below as well as from the side, and a single-sided ribbon is
				# culled when the camera passes underneath it.
				_box_at_between(st, prev_wire, wire, WIRE_THICKNESS)
			prev_wire = wire
			have_wire = true

			s += SPACING

	var mi := MeshInstance3D.new()
	mi.name = "Catenary"
	mi.mesh = st.commit()
	mi.material_override = Materials.catenary()
	parent.add_child(mi)


## Placeholder vegetation: hedgerows and tree belts on both sides of the
## corridor, so the eye has something to judge speed and distance by.
##
## Deliberately abstract and deliberately not uniform. Real Flemish lineside is
## not a wall of trees: it is hedgerows in some stretches, open fields in others,
## and clusters of poplars where a farm boundary runs. Three generators produce
## that mix - hedgerow runs, tree clusters, and the occasional lone tree - rather
## than one clump every N metres, which reads as a fence.
##
## Placement reads GROUND_PROFILE through `ground_y_at`, so a clump can never
## float above or sink into the corridor mesh.
static func build_vegetation(track: TrackData, parent: Node3D) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var rng := RandomNumberGenerator.new()
	# Fixed seed: the scene must be identical every run, so a screenshot is a
	# regression test and not a lottery.
	rng.seed = 20261129

	# Hedgerows: runs of low clumps close to the line. These are what give the
	# strongest speed cue, because they pass the cab window quickly.
	var s := 0.0
	while s < track.length:
		if rng.randf() < 0.45:
			# A gap: open field on this side for a while.
			s += rng.randf_range(60.0, 220.0)
			continue
		var run := rng.randf_range(40.0, 260.0)
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		# Hedges stay at least 13 m out. Closer than that and an exterior camera
		# sitting beside the track ends up inside one, which fills the frame with
		# a dark blob.
		var off := rng.randf_range(15.0, 26.0)
		var run_end := minf(track.length, s + run)
		var hs := s
		while hs < run_end:
			var c := track.position_at(hs)
			var l := track.left_at(hs)
			var t := track.tangent_at(hs)
			# Follow the offset with a slow wander, so the hedge is not a
			# perfect line - real ones follow field boundaries.
			var wob := off + sin(hs * 0.013) * 1.6
			var y := ground_y_at(c.y, wob)
			var base := Vector3(c.x + l.x * wob * side, y, c.z + l.z * wob * side)
			_belt_clump(st, base, rng.randf_range(1.8, 3.4),
					rng.randf_range(3.0, 5.5), rng.randf_range(3.0, 6.5), l, t, rng)
			hs += rng.randf_range(3.5, 7.0)
		s = run_end + rng.randf_range(20.0, 90.0)

	# Tree clusters further out: what gives the horizon a shape and the fields
	# a sense of scale.
	s = 0.0
	while s < track.length:
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var cluster_off := rng.randf_range(45.0, 185.0)
		var centre_s := s
		var count := rng.randi_range(3, 7)
		for i in count:
			var cs := clampf(centre_s + rng.randf_range(-22.0, 22.0), 0.0, track.length)
			var c := track.position_at(cs)
			var l := track.left_at(cs)
			var t := track.tangent_at(cs)
			var o := clampf(cluster_off + rng.randf_range(-14.0, 14.0), 40.0, 195.0)
			var y := ground_y_at(c.y, o)
			var base := Vector3(c.x + l.x * o * side, y, c.z + l.z * o * side)
			_belt_clump(st, base, rng.randf_range(9.0, 17.0),
					rng.randf_range(5.5, 11.0), rng.randf_range(5.5, 11.0), l, t, rng)
		s += rng.randf_range(70.0, 260.0)

	var mi := MeshInstance3D.new()
	mi.name = "Vegetation"
	mi.mesh = st.commit()
	mi.material_override = Materials.foliage()
	parent.add_child(mi)


## A single clump: a low-poly blob sitting on the ground.
##
## Built as a squashed UV sphere rather than a tapered box. A box, however
## jittered, reads as a flat wedge from a distance because it has no rounded
## silhouette; a 6x4 sphere costs about 40 triangles and reads as a tree or a
## bush at any distance the corridor uses.
static func _belt_clump(st: SurfaceTool, base: Vector3, height: float,
		width: float, depth: float, left: Vector3, tangent: Vector3,
		rng: RandomNumberGenerator) -> void:
	var yaw := rng.randf_range(-PI, PI)
	var ax := (left * cos(yaw) + tangent * sin(yaw)).normalized()
	var az := (tangent * cos(yaw) - left * sin(yaw)).normalized()

	const SEGMENTS := 8
	const RINGS := 5
	var hw := width * 0.5
	var hd := depth * 0.5
	# Centre of the blob, lifted so the bottom sits at the base point.
	var centre := base + Vector3.UP * height * 0.5
	var squash := height * 0.5

	var rings: Array = []
	for r in RINGS + 1:
		var phi := PI * float(r) / RINGS
		var y := cos(phi)
		var radius := sin(phi)
		# Lumpy, not spherical: a per-ring wobble makes a cluster read as
		# foliage rather than as a beach ball.
		var wobble := 1.0 + rng.randf_range(-0.14, 0.14)
		var ring: Array = []
		for i in SEGMENTS:
			var theta := TAU * float(i) / SEGMENTS
			# Per-vertex jitter, so the silhouette is ragged rather than
			# a faceted polygon - the giveaway that these are placeholders.
			var j := 1.0 + rng.randf_range(-0.10, 0.10)
			var dir := ax * (cos(theta) * radius * hw * wobble * j) \
					+ az * (sin(theta) * radius * hd * wobble * j)
			var yj := y * squash * (1.0 + rng.randf_range(-0.06, 0.06))
			ring.append(centre + dir + Vector3.UP * yj)
		rings.append(ring)

	for r in RINGS:
		var upper: Array = rings[r]
		var lower: Array = rings[r + 1]
		for i in SEGMENTS:
			var j := (i + 1) % SEGMENTS
			var a: Vector3 = lower[i]
			var b: Vector3 = lower[j]
			var c: Vector3 = upper[j]
			var d: Vector3 = upper[i]
			if a.distance_squared_to(b) < 1e-6:
				continue
			_quad_outward(st, a, b, c, d, centre)

	# A dark disc at the base. Without it a blob on a bright field reads as
	# floating even when it is correctly grounded - the eye needs the contact
	# shadow to accept the contact. Skipped for small clumps, where it would
	# just be noise on the grass.
	if width > 5.0:
		_shadow_disc(st, base, hw * 1.02, hd * 1.02, ax, az)


## A flat dark disc used as a fake contact shadow.
## Cheap, and works identically on every renderer, unlike a real shadow map.
static func _shadow_disc(st: SurfaceTool, base: Vector3, rx: float, rz: float,
		ax: Vector3, az: Vector3) -> void:
	const N := 10
	var centre := base + Vector3.UP * 0.03
	for i in N:
		var t0 := TAU * float(i) / N
		var t1 := TAU * float(i + 1) / N
		var p0 := centre + ax * (cos(t0) * rx) + az * (sin(t0) * rz)
		var p1 := centre + ax * (cos(t1) * rx) + az * (sin(t1) * rz)
		var n := Vector3.UP
		for p in [centre, p0, p1]:
			st.set_normal(n)
			st.set_color(Color(0.5, 0.5, 0.5))
			st.add_vertex(p)


## Emit a quad whose front face points away from `centre`.
##
## Vegetation side faces are the one place where getting the winding wrong is
## invisible from outside and obvious from inside - a reversed clump renders as
## a black spike. Rather than reason about handedness per face, this checks the
## normal against the direction to the centre and reverses the vertex order if
## the face would be back-facing.
static func _quad_outward(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3,
		d: Vector3, centre: Vector3, tint := Color.WHITE) -> void:
	var n := (b - a).cross(d - a).normalized()
	if n.dot((a + c) * 0.5 - centre) < 0.0:
		n = -n
		var tmp := b
		b = d
		d = tmp
	_tri_facing(st, a, b, c, n, tint)
	_tri_facing(st, a, c, d, n, tint)


## A thin square-section bar between two points, used for the contact wire.
## Built as two crossed quads so it is visible from any angle at negligible
## cost, rather than as a full box per span.
##
## Each quad is emitted **twice, facing both ways**. The two quads are
## perpendicular - one horizontal, one vertical - and a vertical face has no
## "up" to orient it by, so any single-winding choice is culled from one side.
## A wire that disappears when the camera passes under it is worse than eight
## triangles instead of four.
static func _box_at_between(st: SurfaceTool, a: Vector3, b: Vector3,
		thickness: float) -> void:
	var axis := (b - a)
	if axis.length_squared() < 1e-6:
		return
	axis = axis.normalized()
	var side := axis.cross(Vector3.UP)
	if side.length_squared() < 1e-6:
		side = Vector3.RIGHT
	side = side.normalized()
	var up := side.cross(axis).normalized()
	var h := thickness * 0.5

	for n in [up, side]:
		var o: Vector3 = (n as Vector3) * h
		var p0 := a - o
		var p1 := a + o
		var p2 := b + o
		var p3 := b - o
		_tri_facing(st, p0, p1, p2, n)
		_tri_facing(st, p0, p2, p3, n)
		_tri_facing(st, p0, p2, p1, -n)
		_tri_facing(st, p0, p3, p2, -n)


## Add an axis-aligned box to a SurfaceTool, oriented by the track frame.
## Used for structures, where a swept ribbon would be overkill.
static func _box_at(st: SurfaceTool, centre: Vector3, size: Vector3,
		left: Vector3, tangent: Vector3) -> void:
	# `left_at` returns UP x tangent, so the up vector is tangent x left. Getting
	# this backwards produces inside-out boxes, which render as dark slabs.
	var up := tangent.cross(left).normalized()
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	# Local axes: x along `left`, y along `up`, z along `tangent`.
	var ax := left * hx
	var ay := up * hy
	var az := tangent * hz

	var corners := []
	for sz in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sx in [-1.0, 1.0]:
				corners.append(centre + ax * sx + ay * sy + az * sz)

	# Faces by corner index, in the order produced above.
	#   bit 2 = z, bit 1 = y, bit 0 = x
	var faces := [
		[0, 1, 3, 2], [4, 6, 7, 5],   # z- and z+
		[0, 4, 5, 1], [2, 3, 7, 6],   # y- and y+
		[0, 2, 6, 4], [1, 5, 7, 3],   # x- and x+
	]
	for f in faces:
		var a: Vector3 = corners[f[0]]
		var b: Vector3 = corners[f[1]]
		var c2: Vector3 = corners[f[2]]
		var d: Vector3 = corners[f[3]]
		var n := (b - a).cross(d - a).normalized()
		# Orient every face away from the box centre rather than trusting the
		# corner ordering. Reversed faces are backface-culled, which renders a
		# solid mast as a thin dark sliver - the symptom that led here.
		if n.dot(a - centre) < 0.0:
			n = -n
			var tmp := b
			b = d
			d = tmp
		_tri_facing(st, a, b, c2, n)
		_tri_facing(st, a, c2, d, n)


# --- geometry helpers -------------------------------------------------------

## Emit one triangle whose front face points along `n`.
##
## Godot treats a triangle as front-facing when its vertices appear **clockwise**
## from the viewer, which is the opposite of the right-hand rule. So a triangle
## given in counter-clockwise order - the order the geometric normal `n` implies -
## has to be emitted as `a, c, b` to be visible from the side `n` points to.
##
## This is the single place that convention is encoded. Getting it wrong is
## invisible on a closed convex shape (a box drawn inside-out still fills its
## silhouette, showing the far interior walls) and only shows up on an open
## surface - a ribbon, a ground sheet - which silently vanishes. That is exactly
## how the ballast came to be missing while the masts looked fine.
static func _tri_facing(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3,
		n: Vector3, tint := Color.WHITE) -> void:
	for p in [a, c, b]:
		st.set_color(tint)
		st.set_normal(n)
		st.add_vertex(p)


## Emit a quad whose front face points up.
##
## The two flanks of the corridor ground, and the ground against the ballast,
## are handed opposite ways. Rather than reason about each call site, the
## geometric normal decides: if it points down, swap two vertices so the quad
## faces up, then emit through `_tri_facing`.
static func _quad_up(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3,
		d: Vector3, tint := Color.WHITE) -> void:
	var n := (b - a).cross(d - a).normalized()
	if n.y < 0.0:
		n = -n
		var tmp := b
		b = d
		d = tmp
	_tri_facing(st, a, b, c, n, tint)
	_tri_facing(st, a, c, d, n, tint)


## A cheap deterministic tint for a patch of ground, so a single material does
## not read as a flat sheet of plastic. Computed rather than noise-textured: no
## texture memory, no sampling cost, and it survives the Compatibility renderer
## unchanged.
##
## **It must be continuous in world position.** The tint is applied per quad, and
## near the camera one quad is tens of metres across - so a value that jumps
## between neighbouring quads shows up as a hard-edged blotch rather than as
## texture. An earlier version hashed the quad centre (`sin(...) * 43758.5`,
## fract) which is exactly that: pseudo-random per quad, with a 20% brightness
## swing, which painted a dark parallelogram across the near field of every
## exterior view. Two long-wavelength sines instead: neighbours differ by
## fractions of a percent, and the variation reads as a gentle change in the
## land rather than as a patch.
##
## The result multiplies the material albedo, so it is centred on 1.0. Keep the
## range narrow for the same reason.
static func _ground_tint(p: Vector3) -> Color:
	# Wavelengths of roughly 300 m and 1.1 km: large enough to be a field
	# boundary, small enough to break up a 40 km corridor.
	var a := sin(p.x * 0.0210 + p.z * 0.0173)
	var b := sin(p.x * -0.0057 + p.z * 0.0061 + 1.7)
	var v := 1.0 + 0.035 * a + 0.018 * b
	var warm := 1.0 + 0.020 * b
	return Color(v * warm, v, v * (1.0 - (warm - 1.0)))


static func _ribbon(track: TrackData, track_index: int, s0: float, s1: float,
		half_width: float, y_offset: float, step := 2.0) -> ArrayMesh:
	if step <= 0.01:
		push_error("_ribbon: step must be positive")
		step = 2.0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var s := s0
	var prev_l := Vector3.ZERO
	var prev_r := Vector3.ZERO
	var first := true
	while s <= s1:
		var c := track.position_on(track_index, s)
		var l := track.left_on(track_index, s)
		var pl := c + l * half_width + Vector3.UP * y_offset
		var pr := c - l * half_width + Vector3.UP * y_offset
		if not first:
			# Through `_quad_up`, not a hand-written vertex order. Emitting the
			# six vertices directly produced a back-facing ribbon that the
			# renderer culled, so the ballast was simply not there - the track
			# looked like two rails lying on the grass.
			_quad_up(st, prev_l, prev_r, pr, pl)
		prev_l = pl
		prev_r = pr
		first = false
		s += step
	return st.commit()


## A simplified rail: a rectangular prism swept along the track.
static func _rail_prism(track: TrackData, track_index: int, s0: float, s1: float,
		offset: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var step := 2.0
	var prev := _rail_section(track, track_index, s0, offset)
	var s := s0
	while s < s1:
		s = minf(s + step, s1)
		var cur := _rail_section(track, track_index, s, offset)
		for i in 4:
			var j := (i + 1) % 4
			_tri(st, prev[i], prev[j], cur[j])
			_tri(st, prev[i], cur[j], cur[i])
		prev = cur
	st.generate_normals()
	return st.commit()


static func _rail_section(track: TrackData, track_index: int, s: float,
		offset: float) -> Array:
	var c := track.position_on(track_index, s)
	var l := track.left_on(track_index, s)
	var base := c + l * offset
	var top := base + Vector3.UP * RAIL_HEIGHT
	var hw := RAIL_HEAD_HALF
	return [
		top - l * hw,
		top + l * hw,
		base + l * hw,
		base - l * hw,
	]


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)
