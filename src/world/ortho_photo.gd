class_name OrthoPhoto
extends Node
## Real aerial photographs on the ground, from the Flemish government's
## orthophoto mosaic.
##
## ## Source
##
## Informatie Vlaanderen / Digitaal Vlaanderen, "Orthofotomozaïek,
## middenschalig, winteropnamen, kleur" (WMS https://geo.api.vlaanderen.be/omw/
## wms, layer OMWRGB25VL = winter 2025). Open data under the Modellicentie
## Gratis Hergebruik: free reuse with attribution, which the credits carry.
## Requested in EPSG:31370 - Belgian Lambert 72 - which is the system the route
## is already built in, so the photo lines up with the track without any
## reprojection.
##
## ## How it works
##
## The corridor is cut into 1 km x 1 km Lambert tiles, each fetched once as a
## 1000 x 1000 JPEG (1 m per pixel, about 250 kB) and kept in
## `user://ortho/`. A route is about 50 tiles, roughly 15 MB, downloaded once,
## nearest to the train first. After that the game never needs the network for
## the ground.
##
## Around the train, the 3 x 3 tiles centred on the one it is in are assembled
## into a 3000 x 3000 window texture that the ground shader samples by world
## position. When the train crosses into another tile the window is rebuilt.
##
## ## Offline and failures
##
## A missing tile is black in the window, which the shader treats as "no
## photo" and shows the ground's own colour instead. Nothing blocks on the
## network.

signal progress(done: int, total: int)

const WMS := "https://geo.api.vlaanderen.be/omw/wms"
const LAYER := "OMWRGB25VL"
const TILE_M := 1000
const TILE_PX := 1000
const CACHE_DIR := "user://ortho"
## Tiles further than this from the track are not fetched.
const CORRIDOR_M := 700.0
## Window: WINDOW_TILES x WINDOW_TILES tiles round the train.
const WINDOW_TILES := 3

var track: TrackData
## Every tile the route needs, as Vector2i Lambert tile indices.
var corridor: Array[Vector2i] = []
## Fill tiles from a generator instead of the network (test mode).
var synthetic := false:
	set(v):
		synthetic = v
		cache_dir = CACHE_DIR + "_test" if v else CACHE_DIR
var cache_dir := CACHE_DIR

var _basis: Dictionary
var _queue: Array[Vector2i] = []
var _http: HTTPRequest
var _fetching := Vector2i(-99999, -99999)
var _window_tile := Vector2i(-99999, -99999)
var _decoded: Dictionary = {}
var _decoded_order: Array = []
var _texture: ImageTexture
var _failed: Dictionary = {}


func setup(t: TrackData) -> void:
	track = t
	_basis = track.lambert_basis()
	corridor = corridor_tiles(track)
	DirAccess.make_dir_recursive_absolute(cache_dir)
	_http = HTTPRequest.new()
	_http.timeout = 30.0
	add_child(_http)
	_http.request_completed.connect(_on_tile)
	_queue = corridor.duplicate()


## Called every frame with the train's chainage.
func update(s: float) -> void:
	if track == null:
		return
	var here := tile_of_world(track.position_at(s))
	if here != _window_tile:
		_window_tile = here
		_prioritise(here)
		_rebuild_window()
	_pump()


# --- tile maths (static, so the tests can use it) -------------------------------

## Lambert 72 easting/northing of a world point on this route.
static func lambert_of(basis: Dictionary, p: Vector3) -> Vector2:
	var X := p.x
	var Y := -p.z
	var c := float(basis["c"])
	var sn := float(basis["s"])
	var dx := X * c - Y * sn
	var dy := X * sn + Y * c
	return Vector2(float(basis["ox"]) + dx, float(basis["oy"]) + dy)


func tile_of_world(p: Vector3) -> Vector2i:
	var l := lambert_of(_basis, p)
	return Vector2i(int(floor(l.x / TILE_M)), int(floor(l.y / TILE_M)))


static func corridor_tiles(t: TrackData) -> Array[Vector2i]:
	var basis := t.lambert_basis()
	var seen := {}
	var out: Array[Vector2i] = []
	var s := 0.0
	while s <= t.length:
		var l := lambert_of(basis, t.position_at(s))
		for ox in [-CORRIDOR_M, 0.0, CORRIDOR_M]:
			for oy in [-CORRIDOR_M, 0.0, CORRIDOR_M]:
				var k := Vector2i(int(floor((l.x + ox) / TILE_M)),
						int(floor((l.y + oy) / TILE_M)))
				if not seen.has(k):
					seen[k] = true
					out.append(k)
		s += 100.0
	return out


static func tile_url(k: Vector2i) -> String:
	var x0 := k.x * TILE_M
	var y0 := k.y * TILE_M
	return WMS + "?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetMap&LAYERS=" + LAYER + \
			"&STYLES=&CRS=EPSG:31370&BBOX=%d,%d,%d,%d" % [x0, y0, x0 + TILE_M,
			y0 + TILE_M] + "&WIDTH=%d&HEIGHT=%d&FORMAT=image/jpeg" % [TILE_PX, TILE_PX]


static func tile_path_in(dir: String, k: Vector2i) -> String:
	return dir.path_join("%s_%d_%d.jpg" % [LAYER, k.x, k.y])


func tile_path(k: Vector2i) -> String:
	return tile_path_in(cache_dir, k)


## Shader `window` uniform for a window whose centre tile is `centre`.
static func window_uniform(basis: Dictionary, centre: Vector2i) -> Vector4:
	var half := WINDOW_TILES / 2
	var x0 := float((centre.x - half) * TILE_M) - float(basis["ox"])
	var y0 := float((centre.y - half) * TILE_M) - float(basis["oy"])
	return Vector4(x0, y0, float(WINDOW_TILES * TILE_M), 1.0)


func tiles_cached() -> int:
	var n := 0
	for k in corridor:
		if FileAccess.file_exists(tile_path(k)):
			n += 1
	return n


# --- download -------------------------------------------------------------------

func _prioritise(centre: Vector2i) -> void:
	_queue.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return (a - centre).length_squared() < (b - centre).length_squared())


func _pump() -> void:
	if _http == null or _fetching.x != -99999:
		return
	while not _queue.is_empty():
		var k: Vector2i = _queue.pop_front()
		if FileAccess.file_exists(tile_path(k)) or _failed.has(k):
			continue
		if synthetic:
			_synthesise(k).save_jpg(tile_path(k), 0.9)
			_tile_arrived(k)
			continue
		_fetching = k
		_http.download_file = tile_path(k) + ".part"
		if _http.request(tile_url(k)) != OK:
			_failed[k] = true
			_fetching = Vector2i(-99999, -99999)
			continue
		return


func _on_tile(result: int, code: int, headers: PackedStringArray,
		_body: PackedByteArray) -> void:
	var k := _fetching
	_fetching = Vector2i(-99999, -99999)
	var part := tile_path(k) + ".part"
	var is_image := false
	for h in headers:
		if h.to_lower().begins_with("content-type:") and h.to_lower().contains("image/"):
			is_image = true
	if result == HTTPRequest.RESULT_SUCCESS and code == 200 and is_image:
		DirAccess.rename_absolute(part, tile_path(k))
		_tile_arrived(k)
	else:
		DirAccess.remove_absolute(part)
		# Try again later in the session, but not in a tight loop.
		_failed[k] = true
	progress.emit(tiles_cached(), corridor.size())


func _tile_arrived(k: Vector2i) -> void:
	var d := k - _window_tile
	if absi(d.x) <= WINDOW_TILES / 2 and absi(d.y) <= WINDOW_TILES / 2:
		_rebuild_window()


# --- window ---------------------------------------------------------------------

func _tile_image(k: Vector2i) -> Image:
	if _decoded.has(k):
		return _decoded[k]
	var path := tile_path(k)
	if not FileAccess.file_exists(path):
		return null
	var img := Image.load_from_file(path)
	if img == null or img.is_empty():
		DirAccess.remove_absolute(path)
		return null
	if img.get_width() != TILE_PX or img.get_height() != TILE_PX:
		img.resize(TILE_PX, TILE_PX)
	img.convert(Image.FORMAT_RGB8)
	_decoded[k] = img
	_decoded_order.append(k)
	while _decoded_order.size() > 16:
		_decoded.erase(_decoded_order.pop_front())
	return img


func _rebuild_window() -> void:
	var n := WINDOW_TILES
	var half := n / 2
	var img := Image.create(n * TILE_PX, n * TILE_PX, false, Image.FORMAT_RGB8)
	var any := false
	for row in n:
		for col in n:
			var k := Vector2i(_window_tile.x - half + col, _window_tile.y + half - row)
			var t := _tile_image(k)
			if t != null:
				img.blit_rect(t, Rect2i(0, 0, TILE_PX, TILE_PX),
						Vector2i(col * TILE_PX, row * TILE_PX))
				any = true
	if not any:
		Materials.ortho_set_window(null, Vector4.ZERO, _basis)
		return
	img.generate_mipmaps()
	if _texture == null or _texture.get_width() != img.get_width():
		_texture = ImageTexture.create_from_image(img)
	else:
		_texture.update(img)
	Materials.ortho_set_window(_texture, window_uniform(_basis, _window_tile), _basis)


# --- test mode ------------------------------------------------------------------

## A stand-in tile, drawn from the track's own coordinates: a grey grid every
## 100 m and the track in white. Rendered in-game, the white line must fall
## under the rails - that proves the Lambert placement without the network.
func _synthesise(k: Vector2i) -> Image:
	var img := Image.create(TILE_PX, TILE_PX, false, Image.FORMAT_RGB8)
	img.fill(Color(0.30, 0.42, 0.22))
	for i in range(0, TILE_PX, 100):
		img.fill_rect(Rect2i(i, 0, 2, TILE_PX), Color(0.5, 0.5, 0.5))
		img.fill_rect(Rect2i(0, i, TILE_PX, 2), Color(0.5, 0.5, 0.5))
	var x0 := float(k.x * TILE_M)
	var y0 := float(k.y * TILE_M)
	var s := 0.0
	while s <= track.length:
		# 25 m left of the track, so the line is visible beside the ballast
		# rather than hidden under it: it must show as a parallel line 25 m off.
		var p := track.position_at(s) + track.left_at(s) * 25.0
		var l := lambert_of(_basis, p)
		var px := int((l.x - x0) / TILE_M * TILE_PX)
		var py := int((1.0 - (l.y - y0) / TILE_M) * TILE_PX)
		if px >= 1 and py >= 1 and px < TILE_PX - 1 and py < TILE_PX - 1:
			img.fill_rect(Rect2i(px - 1, py - 1, 3, 3), Color(1, 0.1, 0.1))
		s += 0.5
	return img
