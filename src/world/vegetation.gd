class_name Vegetation
extends RefCounted
## Lineside trees and hedges, in the patterns of the Flemish countryside:
##
##   hedgerows      low, close to the line, in runs with open gaps
##   broadleaves    oak, ash and beech in clusters and copses further out:
##                  a trunk and a crown of several overlapping lumps
##   poplar rows    tall rows along ditches and field edges, the skyline of
##                  the Leie valley
##   pollard rows   knotwilgen: short thick trunks with a round head, in lines
##                  along the drainage ditches
##
## Placement is invented to that pattern (fixed seed, so every run is the same)
## and reads the corridor ground profile, so nothing floats. Built into 1 km
## chunks so the renderer culls everything behind the train.

const CHUNK_M := 1000.0

const LEAF_GREENS := [
	Color(0.19, 0.29, 0.11), Color(0.23, 0.32, 0.13), Color(0.27, 0.35, 0.15),
	Color(0.21, 0.27, 0.12), Color(0.30, 0.37, 0.17),
]
const POPLAR_GREEN := Color(0.30, 0.38, 0.17)
const WILLOW_GREEN := Color(0.40, 0.45, 0.30)
const HEDGE_GREENS := [Color(0.20, 0.30, 0.12), Color(0.25, 0.33, 0.14), Color(0.18, 0.26, 0.11)]
const BARK := Color(0.24, 0.21, 0.18)
const BARK_POPLAR := Color(0.42, 0.40, 0.36)

static var _material: ShaderMaterial
static var _bark: StandardMaterial3D


static func build(track: TrackData, parent: Node3D) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261202
	var leaves := {}   # chunk -> SurfaceTool
	var trunks := {}
	var place := func(s: float, off: float) -> Vector3:
		var c := track.position_at(s)
		var l := track.left_at(s)
		return Vector3(c.x + l.x * off, TrackMesh.ground_y_at(c.y, absf(off)), c.z + l.z * off)

	# Hedgerows near the line.
	var s := 0.0
	while s < track.length:
		if rng.randf() < 0.45:
			s += rng.randf_range(60.0, 220.0)
			continue
		var run_end := minf(track.length, s + rng.randf_range(40.0, 260.0))
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var off := rng.randf_range(15.0, 26.0)
		var col: Color = HEDGE_GREENS[rng.randi() % HEDGE_GREENS.size()]
		var hs := s
		while hs < run_end:
			var wob := off + sin(hs * 0.013) * 1.6
			var base: Vector3 = place.call(hs, wob * side)
			var h := rng.randf_range(1.6, 3.0)
			_blob(_st(leaves, hs), base + Vector3.UP * h * 0.5,
					Vector3(rng.randf_range(1.8, 2.8), h * 0.5, rng.randf_range(1.8, 2.8)),
					_vary(col, rng), rng)
			hs += rng.randf_range(2.6, 4.2)
		s = run_end + rng.randf_range(20.0, 90.0)

	# Broadleaf clusters, on both sides independently, and now and then a
	# copse of a few dozen trees.
	for side in [-1.0, 1.0]:
		s = rng.randf_range(0.0, 80.0)
		while s < track.length:
			var off := rng.randf_range(24.0, 190.0)
			var copse := rng.randf() < 0.12
			var count := rng.randi_range(18, 40) if copse else rng.randi_range(2, 8)
			var spread := 55.0 if copse else 22.0
			for i in count:
				var cs := clampf(s + rng.randf_range(-spread, spread), 0.0, track.length)
				var o := clampf(off + rng.randf_range(-spread * 0.6, spread * 0.6), 20.0, 198.0)
				var base: Vector3 = place.call(cs, o * side)
				_broadleaf(_st(leaves, cs), _st(trunks, cs), base, rng.randf_range(8.0, 20.0), rng)
			s += rng.randf_range(45.0, 150.0) + (90.0 if copse else 0.0)

	# Verge scrub: young birch, willow and sycamore that seed themselves on
	# railway land, in patches just beyond the cess.
	for side in [-1.0, 1.0]:
		s = rng.randf_range(0.0, 200.0)
		while s < track.length:
			var run_end := minf(track.length, s + rng.randf_range(30.0, 150.0))
			var ps := s
			while ps < run_end:
				var o := rng.randf_range(14.0, 19.0)
				var base: Vector3 = place.call(ps, o * side)
				_broadleaf(_st(leaves, ps), _st(trunks, ps), base, rng.randf_range(4.0, 8.0), rng)
				ps += rng.randf_range(5.0, 14.0)
			s = run_end + rng.randf_range(150.0, 600.0)

	# Poplar rows: perpendicular-ish to the line, along a field boundary.
	s = rng.randf_range(200.0, 600.0)
	while s < track.length:
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var start_off := rng.randf_range(35.0, 90.0)
		var along := rng.randf() < 0.4   # some rows run beside the line
		var n := rng.randi_range(6, 16)
		var gap := rng.randf_range(6.0, 8.5)
		var height := rng.randf_range(18.0, 26.0)
		for i in n:
			var ps := s + (float(i) * gap if along else rng.randf_range(-1.0, 1.0))
			var po := start_off + (0.0 if along else float(i) * gap)
			if ps > track.length or po > 200.0:
				break
			var base: Vector3 = place.call(ps, po * side)
			_poplar(_st(leaves, ps), _st(trunks, ps), base, height * rng.randf_range(0.9, 1.08), rng)
		s += rng.randf_range(500.0, 1400.0)

	# Pollard willow rows along ditches.
	s = rng.randf_range(100.0, 500.0)
	while s < track.length:
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var off := rng.randf_range(28.0, 70.0)
		var n := rng.randi_range(5, 12)
		for i in n:
			var ps := s + float(i) * rng.randf_range(5.5, 7.5)
			if ps > track.length:
				break
			var base: Vector3 = place.call(ps, (off + rng.randf_range(-0.5, 0.5)) * side)
			_pollard(_st(leaves, ps), _st(trunks, ps), base, rng)
		s += rng.randf_range(700.0, 1800.0)

	for key in leaves:
		_commit(parent, "Foliage_%03d" % key, leaves[key], material())
	for key in trunks:
		_commit(parent, "Trunks_%03d" % key, trunks[key], bark())


static func _st(table: Dictionary, s: float) -> SurfaceTool:
	var k := int(s / CHUNK_M)
	if not table.has(k):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		table[k] = st
	return table[k]


static func _commit(parent: Node3D, node_name: String, st: SurfaceTool, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)


static func _vary(c: Color, rng: RandomNumberGenerator) -> Color:
	var k := rng.randf_range(0.88, 1.12)
	return Color(c.r * k * rng.randf_range(0.95, 1.05), c.g * k, c.b * k * rng.randf_range(0.9, 1.1))


## An oak, ash or beech: a trunk, a few limbs' worth of height, and a crown of
## three to five overlapping lumps.
static func _broadleaf(leaf: SurfaceTool, wood: SurfaceTool, base: Vector3, h: float,
		rng: RandomNumberGenerator) -> void:
	var trunk_h := h * rng.randf_range(0.30, 0.42)
	var crown_r := h * rng.randf_range(0.26, 0.36)
	_trunk(wood, base, trunk_h + crown_r * 0.6, h * 0.025 + 0.15, BARK)
	var col := _vary(LEAF_GREENS[rng.randi() % LEAF_GREENS.size()], rng)
	var centre := base + Vector3.UP * (trunk_h + crown_r * 0.95)
	_blob(leaf, centre, Vector3(crown_r, crown_r * 0.85, crown_r), col, rng)
	for i in rng.randi_range(2, 4):
		var a := rng.randf_range(0.0, TAU)
		var r := crown_r * rng.randf_range(0.45, 0.7)
		var o := Vector3(cos(a) * crown_r * 0.55, rng.randf_range(-0.25, 0.35) * crown_r,
				sin(a) * crown_r * 0.55)
		_blob(leaf, centre + o, Vector3(r, r * 0.85, r), _vary(col, rng), rng)


## A Canadian poplar: tall, a pale trunk, a long ragged crown.
static func _poplar(leaf: SurfaceTool, wood: SurfaceTool, base: Vector3, h: float,
		rng: RandomNumberGenerator) -> void:
	_trunk(wood, base, h * 0.55, 0.28, BARK_POPLAR)
	var col := _vary(POPLAR_GREEN, rng)
	var w := rng.randf_range(2.4, 3.6)
	_blob(leaf, base + Vector3.UP * h * 0.62, Vector3(w, h * 0.36, w), col, rng)
	_blob(leaf, base + Vector3.UP * h * 0.45 + Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)),
			Vector3(w * 0.8, h * 0.2, w * 0.8), _vary(col, rng), rng)


## A pollard willow: a thick trunk cut at head height and a round, grey-green
## head of young shoots.
static func _pollard(leaf: SurfaceTool, wood: SurfaceTool, base: Vector3,
		rng: RandomNumberGenerator) -> void:
	var th := rng.randf_range(2.0, 2.8)
	_trunk(wood, base, th + 0.4, 0.32, BARK)
	var r := rng.randf_range(1.8, 2.6)
	_blob(leaf, base + Vector3.UP * (th + r * 0.7), Vector3(r, r * 0.9, r), _vary(WILLOW_GREEN, rng), rng)


## A tapering six-sided trunk.
static func _trunk(st: SurfaceTool, base: Vector3, h: float, r: float, col: Color) -> void:
	const N := 6
	for i in N:
		var a0 := TAU * float(i) / N
		var a1 := TAU * float(i + 1) / N
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		var p0 := base + d0 * r
		var p1 := base + d1 * r
		var q0 := base + Vector3.UP * h + d0 * r * 0.55
		var q1 := base + Vector3.UP * h + d1 * r * 0.55
		_vtx_tri(st, p0, p1, q1, [d0, d1, d1], col, 1.0, base + Vector3.UP * h * 0.5)
		_vtx_tri(st, p0, q1, q0, [d0, d1, d0], col, 1.0, base + Vector3.UP * h * 0.5)


## A lumpy ellipsoid with smooth normals: the building block of every crown
## and hedge. Vertex alpha is 1 on the outside, as the shader expects.
static func _blob(st: SurfaceTool, centre: Vector3, radii: Vector3, col: Color,
		rng: RandomNumberGenerator) -> void:
	const SEG := 9
	const RINGS := 6
	var yaw := rng.randf_range(0.0, TAU)
	var rows: Array = []
	for r in RINGS + 1:
		var phi := PI * float(r) / RINGS
		var row: Array = []
		var wob := 1.0 + rng.randf_range(-0.12, 0.12)
		for i in SEG:
			var th := TAU * float(i) / SEG + yaw
			var j := 1.0 + rng.randf_range(-0.13, 0.13)
			var unit := Vector3(sin(phi) * cos(th), cos(phi), sin(phi) * sin(th))
			var p := centre + Vector3(unit.x * radii.x, unit.y * radii.y, unit.z * radii.z) * wob * j
			row.append(p)
		rows.append(row)
	for r in RINGS:
		var up: Array = rows[r]
		var dn: Array = rows[r + 1]
		# Underside darker: the bottom rings get a lower "outside" value.
		var a_up := clampf(1.0 - float(r) / RINGS * 0.55, 0.35, 1.0)
		var a_dn := clampf(1.0 - float(r + 1) / RINGS * 0.55, 0.35, 1.0)
		for i in SEG:
			var k := (i + 1) % SEG
			var p0: Vector3 = up[i]
			var p1: Vector3 = up[k]
			var p2: Vector3 = dn[k]
			var p3: Vector3 = dn[i]
			var n0 := _sn(p0, centre, radii)
			var n1 := _sn(p1, centre, radii)
			var n2 := _sn(p2, centre, radii)
			var n3 := _sn(p3, centre, radii)
			if r > 0:
				_vtx_tri2(st, p0, p1, p2, n0, n1, n2, col, a_up, a_up, a_dn, centre)
			if r < RINGS - 1:
				_vtx_tri2(st, p0, p2, p3, n0, n2, n3, col, a_up, a_dn, a_dn, centre)


## Ellipsoid surface normal, softened towards straight out from the centre.
static func _sn(p: Vector3, c: Vector3, radii: Vector3) -> Vector3:
	var d := p - c
	var n := Vector3(d.x / (radii.x * radii.x), d.y / (radii.y * radii.y), d.z / (radii.z * radii.z))
	return (n.normalized() + Vector3.UP * 0.25).normalized()


static func _vtx_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, ns: Array,
		col: Color, alpha: float, centre: Vector3) -> void:
	_vtx_tri2(st, a, b, c, ns[0], ns[1], ns[2], col, alpha, alpha, alpha, centre)


## One triangle facing away from `centre`, with per-vertex normals and alpha.
static func _vtx_tri2(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3,
		na: Vector3, nb: Vector3, nc: Vector3, col: Color,
		aa: float, ab: float, ac: float, centre: Vector3) -> void:
	var face := (b - a).cross(c - a)
	if face.length_squared() < 1e-10:
		return
	if face.dot((a + b + c) / 3.0 - centre) < 0.0:
		var t := b; b = c; c = t
		var tn := nb; nb = nc; nc = tn
		var ta := ab; ab = ac; ac = ta
	# Godot front faces read clockwise from the viewer: emit a, c, b.
	for v in [[a, na, aa], [c, nc, ac], [b, nb, ab]]:
		st.set_normal(v[1])
		st.set_color(Color(col.r, col.g, col.b, v[2]))
		st.add_vertex(v[0])


static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = load("res://src/shaders/foliage.gdshader")
	return _material


static func bark() -> StandardMaterial3D:
	if _bark == null:
		_bark = StandardMaterial3D.new()
		_bark.vertex_color_use_as_albedo = true
		_bark.roughness = 1.0
	return _bark
