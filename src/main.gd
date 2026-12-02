extends Node3D
## Entry point. Wires the systems together and owns the fixed-timestep loop.
##
## Everything is constructed here in code rather than in a large .tscn, so the
## dependency graph is explicit and readable in one place, and so the whole
## simulation can be started headless for tests.
##
## Command line (after `--`):
##   --selftest            run the physics and data acceptance tests, then quit
##   --screenshot=PATH     render a few frames, save a PNG, then quit
##   --route=DIR           route directory (default routes/kortrijk-gent-brussels)
##   --start-km=N          start chainage in km (default 0)
##   --autodrive           hold power until line speed, for screenshots
##   --no-hud              hide the driving overlay, for cab screenshots

const SIM_DT := 1.0 / 120.0
const MAX_FRAME_DELTA := 0.25

const DEFAULT_ROUTE := "res://routes/kortrijk-deinze"
const DEFAULT_TRAIN := "res://data/trains/ms96.json"

var track: TrackData
var physics: TrainPhysics
var config: TrainConfig
var train_root: Node3D
var visual: TrainVisual
var cameras: CameraRig
var hud: DrivingHud
var controls: DriveControls
var sleeper_node: MeshInstance3D
var signal_plan: SignalPlan
var signal_mesh: SignalMesh
var protection: Protection
var loading: LoadingScreen
var audio: TrainAudio
var opposing_plan: SignalPlan
var opposing_mesh: SignalMesh
var speed_signage: SpeedSignage
var _player_boards: Array = []
## Until when the cab's horn lever is shown pushed, for the horn sound.
var _horn_until_ms := 0
var traffic: AiTraffic
var weather := Weather.Preset.OVERCAST
## Real weather, when the session asks for it. See `world/live_weather.gd`.
var live_weather: LiveWeather
## Aerial photographs on the ground. See `world/ortho_photo.gd`.
var ortho: OrthoPhoto
## The real timetable, today's services, and the one the player is driving.
var timetable: Timetable
var player_service: Dictionary = {}
var _day_services: Array = []
## Timetabled AI services not yet on the route, soonest first.
var _pending_services: Array = []
var _route_dir := ""
var _env: Environment
var _sun: DirectionalLight3D
var rain: RainFX
## The instant being shown, in Unix time. Advanced by the frame time times the
## session's time scale, so a run can be set at any hour and a long run watches
## the light change.
var _sim_unix := 0.0
## Local time is UTC plus this, in seconds. Held rather than recomputed because
## a run does not cross a summer-time boundary and recomputing per frame would
## mean calling into the calendar every tick.
var _local_offset := 3600.0
var _sun_timer := 0.0
var _ai_root: Node3D
var _ai_nodes: Array = []
var session: SessionConfig
var menu: MenuScreen
var paused := false
## True once the world exists. `_process` runs from the very first frame, but
## the title screen builds nothing: the train, the camera rig and the HUD all
## arrive after the player chooses a run. Driving the frame loop before that
## point writes transforms into nodes that are still null.
var _world_ready := false

var _balise_groups: Array = []
var _next_balise := 0
var _signal_aspect_timer := 0.0
var _last_protection_state := ""

var _accum := 0.0
var _last_sleeper_s := -1e9
var _clock_s := 8.0 * 3600.0
var _args: Dictionary = {}
var _autodrive := false
var _screenshot_path := ""
var _screenshot_frames := 0
var _frame_count := 0
var _finished := false


func _ready() -> void:
	# The root must keep receiving input while the tree is paused, or Escape
	# would open the pause menu and then never close it.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_parse_args()
	session = SessionConfig.from_args(_args)

	config = TrainConfig.load_from_file(DEFAULT_TRAIN)
	physics = TrainPhysics.new()
	physics.setup(config)

	track = TrackData.new()
	# The probes and the acceptance tests need the route immediately, before any
	# menu exists. Interactive play picks its route in the title screen, so the
	# load happens after that choice instead.
	var route_dir: String = session.route_dir if not session.skip_menu \
			else str(_args.get("route", DEFAULT_ROUTE))
	if not track.load_route(route_dir):
		push_error("route load failed: %s" % track.get_error())
		get_tree().quit(1)
		return

	if _args.has("selftest"):
		var ok := SelfTest.run(track, config, physics)
		_finished = true
		get_tree().quit(0 if ok else 1)
		return

	if _args.has("probe"):
		_probe_world()
		_finished = true
		get_tree().quit(0)
		return

	if _args.has("probe-track"):
		_probe_track()
		_finished = true
		get_tree().quit(0)
		return

	if _args.has("probe-traffic"):
		_probe_traffic()
		_finished = true
		get_tree().quit(0)
		return

	if _args.has("probe-colour"):
		_probe_colour()
		_finished = true
		get_tree().quit(0)
		return

	# A screenshot of the title screen itself. Nothing else is built, so this is
	# cheap and does not need a world.
	if _args.has("menu-shot"):
		# Nothing is built yet, so the frame loop must not run: `_process` would
		# drive a train, a camera rig and a rain system that do not exist.
		_finished = true
		_screenshot_path = str(_args.get("screenshot", "menu.png"))
		menu = MenuScreen.new()
		add_child(menu)
		menu.build(session, "title")
		for i in 6:
			await get_tree().process_frame
		var mr: Control = menu.get_node_or_null("Menu")
		print("menu-shot: layer=%d visible=%s root=%s children=%d" % [
			menu.layer, menu.visible, str(mr.size) if mr else "MISSING",
			mr.get_child_count() if mr else -1])
		_save_screenshot()
		return

	# Title screen. Skipped for screenshots, tests and probes, and when the
	# player asked to go straight to the cab.
	if not session.skip_menu:
		var show_menu := await _run_title_menu()
		if not show_menu:
			get_tree().quit(0)
			return
		if session.route_dir != route_dir:
			track = TrackData.new()
			if not track.load_route(session.route_dir):
				push_error("route load failed: %s" % track.get_error())
				get_tree().quit(1)
				return

	physics.reset(session.start_km * 1000.0, 0.0)
	_prev_sim_s = physics.s
	_route_dir = session.route_dir if not session.skip_menu \
			else str(_args.get("route", DEFAULT_ROUTE))
	if session.weather_live and not _args.has("time"):
		session.use_current_time()
	_choose_service()

	# Building the world takes a couple of seconds, nearly all of it the
	# OpenStreetMap scenery. In a window that is worth a loading screen; in a
	# headless run or a screenshot there is nothing to show it to, and an
	# overlay would end up in the image, so those paths stay synchronous.
	var show_loading := DisplayServer.get_name() != "headless" \
			and not _args.has("screenshot")
	if show_loading:
		loading = LoadingScreen.new()
		add_child(loading)
		loading.build()
		loading.step("preparing the route", 0.05)
		await get_tree().process_frame

	_build_environment()
	_build_track()
	if show_loading:
		loading.step("building the train", 0.85)
		await get_tree().process_frame
	_build_train()
	_apply_solo_filter()
	if show_loading:
		loading.close()
		loading = null

	hud = DrivingHud.new()
	add_child(hud)
	hud.build()
	hud.service = player_service
	hud.camera_requested.connect(_on_camera_requested)
	hud.emergency_toggled.connect(_on_emergency_toggled)
	hud.doors_changed.connect(_on_doors_changed)
	hud.pause_requested.connect(func() -> void: _set_paused(true))
	hud.acknowledge.connect(func(held: bool) -> void: protection.acknowledge(held))
	hud.horn_pressed.connect(func() -> void:
		if audio:
			audio.horn()
			_horn_until_ms = Time.get_ticks_msec() + 900)
	hud.set_camera_name(cameras.current_name())
	hud.apply_difficulty(session.difficulty)
	# `--no-hud` hides the driving overlay. Screenshots of the cab are the
	# reason it exists: the overlay covers the bottom third of the frame, which
	# is exactly where the desk and console are.
	if _args.has("no-hud"):
		hud.visible = false

	controls = DriveControls.new()
	add_child(controls)
	controls.build()
	if _args.has("no-hud"):
		controls.visible = false
	controls.brake_changed.connect(func(f: float) -> void: physics.set_brake_demand(f))
	controls.power_changed.connect(func(step: int) -> void: physics.set_power_step(step))
	# EB on the master controller is the emergency brake; leaving EB releases it.
	controls.emergency_changed.connect(func(on: bool) -> void:
		if on != physics.emergency:
			_on_emergency_toggled())

	protection = Protection.new()
	protection.setup(signal_plan, session.protection_mode)
	_update_signal_aspects(true)

	_autodrive = session.autodrive
	_screenshot_path = str(_args.get("screenshot", ""))
	if _screenshot_path != "":
		_screenshot_frames = int(_args.get("frames", "45"))

	# No audio device in a headless run; building the generator there would only
	# produce warnings and a null playback handle.
	if DisplayServer.get_name() != "headless":
		audio = TrainAudio.new()
		audio.name = "TrainAudio"
		add_child(audio)
		audio.build()

	_sim_unix = session.start_unix_utc()
	# The wall-clock reading the session was set to, minus the instant, is the
	# zone offset for this run.
	_local_offset = SunPosition.unix_utc(session.date_year, session.date_month,
			session.date_day, session.start_hour) - _sim_unix
	_update_sun()

	# Aerial photographs on the ground. --no-ortho turns them off; --ortho-test
	# uses generated tiles that show the track's own line, to check alignment
	# without the network.
	if not _args.has("no-ortho"):
		ortho = OrthoPhoto.new()
		ortho.name = "OrthoPhoto"
		ortho.synthetic = _args.has("ortho-test")
		add_child(ortho)
		ortho.setup(track)

	_world_ready = true
	_apply_train_transform()
	# Debug: --top-view=H looks straight down from H metres over the train,
	# for checking that the aerial photo lies under the track.
	# Debug: --signal-view looks at the next signal from a few metres in front
	# of it, beside the line, for checking how signals look.
	if _args.has("signal-view"):
		var sig := signal_plan.next_signal(physics.s)
		if sig != null:
			var cam := Camera3D.new()
			cam.name = "SignalView"
			add_child(cam)
			var at := track.position_at(sig.s - 9.0) + Vector3.UP * 3.4 \
					+ track.left_at(sig.s) * 1.2
			var target := track.position_at(sig.s) + Vector3.UP * 3.5 \
					+ track.left_at(sig.s) * track.outer_side(0) * SignalPlan.MAST_OFFSET
			cam.global_position = at
			cam.look_at(target, Vector3.UP)
			cam.fov = 40.0
			cam.make_current.call_deferred()
	# Debug: --board-view looks at the next speed board on the player's line.
	if _args.has("board-view"):
		for b in _player_boards:
			var bs := float(b.get("placed_s", b["s"]))
			if bs > physics.s + 5.0:
				var cam := Camera3D.new()
				cam.name = "BoardView"
				add_child(cam)
				var side := track.left_at(bs) * track.outer_side(0)
				cam.global_position = track.position_at(bs - 8.0) + Vector3.UP * 2.3 \
						+ side * 0.6
				cam.look_at(track.position_at(bs) + Vector3.UP * 2.05 \
						+ side * SpeedBoardMesh.BOARD_OFFSET, Vector3.UP)
				cam.fov = 40.0
				cam.make_current.call_deferred()
				print("board view: %s %d at %.0f" % [b["kind"], b["kmh"], bs])
				break
	if _args.has("top-view"):
		var top := Camera3D.new()
		top.name = "TopView"
		train_root.add_child(top)
		top.position = Vector3(0, float(_args["top-view"]), -20)
		top.rotation_degrees = Vector3(-90, 0, 0)
		top.far = 4000.0
		top.make_current.call_deferred()
	_update_sleepers(true)
	_refresh_hud()

	# A screenshot of the pause menu over a live world.
	if _args.has("pause-shot"):
		_set_paused(true)

	if _args.has("probe-ray"):
		var spec := str(_args.get("probe-ray", "640,560"))
		var parts := spec.split(",")
		cameras.select(_view_from_name(str(_args.get("view", "cab"))))
		# Screenshot pixels are in window space; `project_ray_*` wants viewport
		# space, and the project stretches 2400x1080 down to the window. Without
		# this scale every probe misses by a factor of 1.875.
		var vp := get_viewport().get_visible_rect().size
		var win := Vector2(get_window().size)
		_probe_ray(Vector2(float(parts[0]), float(parts[1])) * vp / win)
		_finished = true
		get_tree().quit(0)


## Show the title screen and wait for the player to start or quit.
##
## Returns true when the run should begin, false when the player quit. The menu
## is built before the world exists, which is deliberate: the route choice
## decides which world to build, so the menu cannot be an overlay on top of one.
func _run_title_menu() -> bool:
	menu = MenuScreen.new()
	menu.name = "TitleMenu"
	add_child(menu)
	menu.build(session, "title")

	var choice := {"start": false}
	var done := [false]
	menu.start_requested.connect(func() -> void:
		choice["start"] = true
		done[0] = true)
	menu.quit_requested.connect(func() -> void:
		choice["start"] = false
		done[0] = true)

	# `--menu-auto` presses the real Drive button through the real await loop.
	# Without it the interactive path could only be tested by a human clicking,
	# and the wiring between the menu and world construction is exactly the part
	# that is easy to get wrong.
	if _args.has("menu-auto"):
		for i in 3:
			await get_tree().process_frame
		menu._primary.pressed.emit()

	while not done[0]:
		await get_tree().process_frame

	menu.queue_free()
	menu = null
	return choice["start"]


## Pause. The simulation stops entirely rather than continuing with an overlay:
## a train that keeps rolling while the player reads the menu is a train the
## player has lost control of, and the brief asks for a pause, not a dimming.
func _set_paused(value: bool) -> void:
	if paused == value:
		return
	paused = value
	get_tree().paused = value
	if value:
		menu = MenuScreen.new()
		menu.name = "PauseMenu"
		menu.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(menu)
		menu.build(session, "pause")
		menu.resume_requested.connect(func() -> void: _set_paused(false))
		menu.abandon_requested.connect(func() -> void:
			get_tree().paused = false
			get_tree().quit(0))
	else:
		if menu:
			menu.queue_free()
			menu = null
		if audio:
			audio.process_mode = Node.PROCESS_MODE_INHERIT


## Android's back gesture pauses the run, like Escape on a keyboard.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and _world_ready:
		_set_paused(not paused)


## The `--view=` name as the rig's enum.
func _view_from_name(want: String) -> CameraRig.View:
	if want == "front":
		return CameraRig.View.FRONT_EXTERIOR
	if want == "rear":
		return CameraRig.View.REAR_EXTERIOR
	return CameraRig.View.CAB


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--"):
			var body := a.substr(2)
			var eq := body.find("=")
			if eq == -1:
				_args[body] = "1"
			else:
				_args[body.substr(0, eq)] = body.substr(eq + 1)


# --- construction -----------------------------------------------------------

func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	# The sky's colours belong to Weather, which owns what the sky *is*; this
	# function only builds the machinery. Setting them here as well would leave
	# two places claiming authority over the same value.
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.ground_bottom_color = Color(0.16, 0.18, 0.15)
	sky.sky_material = sky_mat
	env.sky = sky
	# Light the scene the way a camera sees daylight.
	#
	# An earlier version used a flat grey ambient, a linear tone curve and no
	# specular anywhere, which kept authored colours predictable but made every
	# surface read as matte plastic: paint had no sheen, glass had no
	# reflection, nothing had a highlight. That is the look of an early-90s
	# game, and no amount of geometry fixes it.
	#
	# Now: ambient and reflections both come from the sky, so a panel turned
	# towards the sky is lit by it and a glossy one mirrors it; and AgX handles
	# the wider range that brings, rolling highlights off instead of clipping
	# them. The sun is brighter to match (see Weather.SUN_SCALE).
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.6
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.0
	env.tonemap_white = 6.0
	# A little contrast back: AgX is deliberately flat out of the box.
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 1.12
	sky_mat.sky_cover = Weather.cloud_texture()
	sky_mat.use_debanding = true
	# A very light aerial perspective, only to blend the far edge of the ground
	# mesh into the sky. Without it the corridor ends in a hard line at 2 km,
	# which reads as a rendering bug rather than as distance.
	env.fog_enabled = true
	env.fog_sky_affect = 0.0
	env.fog_aerial_perspective = 0.0

	_env = env

	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	# Sun energy and colour are Weather's; the shadow configuration is structural
	# and stays here. 1.2, not 1.55: under linear tone mapping a vertical body
	# panel facing the sun receives roughly (sun * N.L + ambient), and at 1.55 a
	# 0.558-albedo panel clips.
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	# Four cascades: 10 m for the cab (fine enough that shadows on the desk do
	# not step texel to texel as the train moves - that read as flicker), 64 m
	# for the track (rails are 7 cm wide and their shadows need ~3 cm texels,
	# or they stop dead part-way along the line), then the scenery. Blended, so
	# no cascade edge shows as a line across the track.
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 320.0
	sun.directional_shadow_split_1 = 0.03
	sun.directional_shadow_split_2 = 0.20
	sun.directional_shadow_split_3 = 0.50
	sun.directional_shadow_blend_splits = true
	add_child(sun)
	_sun = sun

	# Weather is a preset applied over the machinery above, so it can be swapped
	# without rebuilding the world.
	# From the session, not from `_args`: the menu and the command line both
	# resolve into `SessionConfig`, and reading `_args` here as well meant the
	# weather picked in the menu was silently ignored.
	weather = session.weather
	Weather.apply(weather, _env, _sun)

	if session.weather_live:
		live_weather = LiveWeather.new()
		live_weather.name = "LiveWeather"
		add_child(live_weather)
		live_weather.updated.connect(_on_live_weather)
		live_weather.setup(_route_weather_points())

	rain = RainFX.new()
	rain.name = "Rain"
	add_child(rain)
	rain.build(Weather.rain_amount(weather))
	# The streaks live in a box around the viewer, so they follow the camera
	# rather than the train; a box anchored to the train would leave the rear
	# camera looking at clear air.
	rain.top_level = true


func _build_track() -> void:
	# Line speed in Belgian zones of 10 km/h, before anything reads the limit.
	speed_signage = SpeedSignage.apply(track)
	var root := Node3D.new()
	root.name = "PermanentWay"
	add_child(root)
	TrackMesh.build_static(track, root)
	# Extra tracks (third tracks, yards) from OSM, before the platforms, which
	# widen into island platforms where one runs alongside.
	SideTracks.load_route(_route_dir if _route_dir != "" else DEFAULT_ROUTE)
	SideTracks.build(track, root)
	TrackMesh.build_ground(track, root)
	TrackMesh.build_catenary(track, root)
	Vegetation.build(track, root)
	StationMesh.build(track, root)
	if not _args.has("no-scenery"):
		SceneryMesh.build(track, root)

	# One plan per running line. A double-track railway is two signalled lines,
	# not one, so the opposing line gets its own signals facing the other way and
	# its own block occupancy.
	signal_plan = SignalPlan.generate(track, 1, 0)
	opposing_plan = SignalPlan.generate(track, -1, 1)
	var sig_root := Node3D.new()
	sig_root.name = "Signals"
	root.add_child(sig_root)
	signal_mesh = SignalMesh.new()
	signal_mesh.build(signal_plan, track, sig_root)
	opposing_mesh = SignalMesh.new()
	opposing_mesh.build(opposing_plan, track, sig_root)
	_player_boards = SpeedBoardMesh.build(speed_signage, track, signal_plan, sig_root)
	SpeedBoardMesh.build(speed_signage, track, opposing_plan, sig_root)
	_balise_groups = signal_plan.balise_groups()
	_skip_balises_behind(physics.s)

	# AI traffic is a menu choice. With it off the line is empty and the player
	# drives an unopposed path, which is the right way to learn a route.
	if session.ai_traffic:
		_build_traffic(root)


## Put other trains on the line, and give each one its own consist.
##
## The pattern is the corridor's real one: a stopping service on the other line
## running towards Kortrijk, and one train ahead of the player on the same line
## running the same way, so the block cascade actually means something. Both are
## driven by their line's signals, not by a script.
func _build_traffic(root: Node3D) -> void:
	traffic = AiTraffic.new()
	traffic.setup(track)
	_ai_root = Node3D.new()
	_ai_root.name = "AiTraffic"
	root.add_child(_ai_root)

	if not _day_services.is_empty():
		_build_timetabled_traffic()
		return

	# Stops in the order each train will reach them. Chainage always increases
	# along the route, so a train running against it meets the platforms in
	# reverse.
	var stops_down: Array[float] = []
	var stops_up: Array[float] = []
	for st in track.stations:
		stops_up.append(float(st["s"]))
	for i in range(stops_up.size() - 1, -1, -1):
		stops_down.append(stops_up[i])

	# Placed relative to where the player starts, not at fixed chainages: a run
	# that begins at 10 km with the other train at 9 km would otherwise start
	# with the traffic already behind it.
	var start := physics.s
	var ahead := clampf(start + 2600.0, 0.0, track.length - 400.0)
	# Opposing service, already on its way towards the player.
	traffic.add(1, -1, clampf(start + 9000.0, 600.0, track.length - 200.0), 95.0,
			opposing_plan, stops_down)
	# A train ahead on the player's own line, far enough that the player meets it
	# as a red signal rather than as a collision, and given the same stops so it
	# dwells in the platforms.
	traffic.add(0, 1, ahead, 90.0, signal_plan, stops_up)

	for t in traffic.trains:
		var mi := ConsistMesh.build(_ai_root, "AiTrain%d" % t.id)
		_ai_nodes.append(mi)
	_update_traffic_transforms()


## Today's real services, other than the player's. Those the timetable puts on
## the route now are placed where it says; the rest enter at their booked time.
func _build_timetabled_traffic() -> void:
	# The world is built before the sim clock starts, so take the time from the
	# session, which is what the clock will start from.
	traffic.clock_s = session.start_hour * 3600.0
	var now := traffic.clock_s
	for svc in _day_services:
		if svc == player_service:
			continue
		var io := timetable.entry_exit(svc)
		# Only the next three hours: a run rarely lasts longer, and a long
		# queue of future trains is just memory.
		if io.y < now or io.x > now + 3.0 * 3600.0:
			continue
		var pos := timetable.position_at(svc, now)
		if pos.is_empty():
			_pending_services.append(svc)
		else:
			_spawn_service(svc, float(pos["s"]), bool(pos["standing"]))
	_pending_services.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return timetable.entry_exit(a).x < timetable.entry_exit(b).x)
	_update_traffic_transforms()


## Put one timetabled service on the line at chainage `at`.
func _spawn_service(svc: Dictionary, at: float, standing: bool) -> void:
	var dir := int(svc["dir"])
	var stops: Array[float] = []
	var deps := {}
	for c in svc["calls"]:
		if bool(c.get("stop", true)):
			stops.append(float(c["s"]))
			deps[int(round(float(c["s"])))] = float(c["dep"])
	# A train standing at a call is placed just short of it, so it "arrives"
	# at once and then waits for its booked departure.
	var s0 := at - float(dir) * (2.0 if standing else 0.0)
	var t := traffic.add(0 if dir > 0 else 1, dir, s0,
			0.0 if standing else 90.0, signal_plan if dir > 0 else opposing_plan,
			stops)
	t.departures = deps
	t.runs_through = true
	t.label = Timetable.title(svc)
	var mi := ConsistMesh.build(_ai_root, "AiTrain%d" % t.id)
	_ai_nodes.append(mi)


## Bring in timetabled trains whose time has come, once their entry block is
## clear - a train never appears on top of another.
func _spawn_due_services() -> void:
	if traffic == null or _pending_services.is_empty():
		return
	var now := traffic.clock_s
	while not _pending_services.is_empty():
		var svc: Dictionary = _pending_services[0]
		if timetable.entry_exit(svc).x > now:
			break
		var dir := int(svc["dir"])
		var at := 0.0 if dir > 0 else track.length
		var lo := at - 50.0
		var hi := at + 400.0 if dir > 0 else at + 50.0
		if dir < 0:
			lo = at - 400.0
		if traffic.occupied_on(0 if dir > 0 else 1, lo, hi):
			break
		_pending_services.pop_front()
		_spawn_service(svc, at, false)


## Pick the player's service from the real timetable, and start the clock a
## minute before it leaves. `--no-timetable` runs without one.
func _choose_service() -> void:
	if _args.has("no-timetable"):
		return
	timetable = Timetable.load_route(_route_dir, track.length)
	if timetable == null:
		return
	_day_services = timetable.services_on(session.date_year, session.date_month,
			session.date_day)
	if _day_services.is_empty():
		return
	player_service = timetable.pick_player_service(_day_services,
			session.start_hour * 3600.0)
	if player_service.is_empty():
		return
	var dep := float(player_service["calls"][0]["dep"])
	if session.start_km < 0.5 and not _args.has("time"):
		session.start_hour = fposmod(dep - 60.0, 86400.0) / 3600.0


func _local_day_seconds() -> float:
	return fposmod(_sim_unix + _local_offset, 86400.0)


func _update_traffic_transforms() -> void:
	if traffic == null:
		return
	for t in traffic.trains:
		if t.id >= _ai_nodes.size():
			continue
		var node: MeshInstance3D = _ai_nodes[t.id]
		node.visible = not t.exited
		if t.exited:
			continue
		var nose := traffic.nose_position(t)
		# Heading from two points a bogie-spacing apart, not the 5 m sample
		# the nose happens to be on, so the consist turns smoothly.
		var behind := track.position_on(t.track, t.s - float(t.dir) * 18.7)
		var dirv := (nose - behind).normalized() if nose.distance_to(behind) > 1.0 \
				else traffic.nose_tangent(t)
		# The consist mesh is centred on its middle and points along +Z, so the
		# body sits half a train behind the nose.
		var centre := nose - dirv * (t.length * 0.5)
		node.global_position = centre
		node.look_at(centre + dirv, Vector3.UP)


func _build_train() -> void:
	train_root = Node3D.new()
	train_root.name = "Train"
	add_child(train_root)

	visual = TrainVisual.new()
	visual.name = "MS96"
	train_root.add_child(visual)
	visual.build(config)
	if not player_service.is_empty():
		visual.set_destination(str(player_service.get("headsign", "")))
	elif not track.stations.is_empty():
		visual.set_destination(str(track.stations.back().get("name", "")))

	cameras = CameraRig.new()
	cameras.name = "Cameras"
	train_root.add_child(cameras)
	cameras.build(visual)


## Debug aid: hide everything except one permanent-way mesh, or hide the
## permanent way and keep the train.
##
## Kept in the build rather than thrown away, because "which mesh am I actually
## looking at" is the question that cost the most time on this scene, and a
## one-flag answer is worth the twenty lines. Usage:
##
##   --solo=Ground        only the corridor ground
##   --solo=Vegetation    only the vegetation
##   --solo=train         the train, against empty sky
##   --solo=aabb          print every permanent-way mesh's bounding box
##   --solo=paint         paint the permanent way unshaded magenta, culling off
##
## `paint` is the one that settled the winding convention: with culling disabled
## a mesh that is invisible because it is inside-out appears immediately, which
## separates a shading bug from a geometry bug in one frame.
func _apply_solo_filter() -> void:
	if not _args.has("solo"):
		return
	var wanted := str(_args.get("solo", ""))
	var pw := get_node_or_null("PermanentWay")
	if wanted == "aabb":
		# Debug aid: report each permanent-way mesh's bounding box in world
		# space, which says whether a mesh is empty, tiny, or simply somewhere
		# other than where it was intended.
		if pw != null:
			for m in pw.get_children():
				if m is MeshInstance3D:
					var mi := m as MeshInstance3D
					if mi.mesh == null:
						continue
					var box := mi.mesh.get_aabb()
					print("  %-14s aabb pos=%s size=%s" % [mi.name, box.position, box.size])
		return
	if wanted == "paint":
		# Debug aid: repaint every permanent-way mesh unshaded in a saturated
		# colour. If a mesh that was invisible now appears, the problem was
		# shading; if it still does not, the problem is geometry or culling.
		if pw != null:
			for m in pw.get_children():
				if m is MeshInstance3D:
					var mat := StandardMaterial3D.new()
					mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
					mat.cull_mode = BaseMaterial3D.CULL_DISABLED
					mat.albedo_color = Color(1.0, 0.1, 0.9)
					(m as MeshInstance3D).material_override = mat
		print("solo: permanent way painted unshaded magenta, culling off")
		return
	if wanted == "train":
		# Hide the permanent way, keep the train, so a stray part of the model is
		# visible against empty sky.
		if pw != null:
			(pw as Node3D).visible = false
		print("solo: showing only the train")
		return
	if train_root != null:
		# Hide the train's *visuals*, not `train_root` itself: the cameras are
		# children of `train_root`, and hiding it takes the camera with it.
		var vis := train_root.get_node_or_null("MS96")
		if vis is Node3D:
			(vis as Node3D).visible = false
	if pw != null:
		for m in pw.get_children():
			if m is MeshInstance3D:
				(m as MeshInstance3D).visible = (m as MeshInstance3D).name == wanted
	print("solo: showing only '%s'" % wanted)


# --- per-frame --------------------------------------------------------------

func _process(delta: float) -> void:
	if _finished or not _world_ready:
		return
	# The screenshot countdown runs while paused, because a screenshot of the
	# pause menu is a thing worth having and would otherwise never be taken.
	if _screenshot_path != "":
		_frame_count += 1
		if _frame_count >= _screenshot_frames:
			_save_screenshot()
			return
	if paused:
		return
	var frame := minf(delta, MAX_FRAME_DELTA)
	_clock_s += frame
	_sim_unix += frame * session.time_scale
	# A quarter of a degree of solar motion is the point at which the change in
	# shadow direction starts to be visible.
	_sun_timer += frame * session.time_scale
	if _sun_timer > 60.0:
		_sun_timer = 0.0
		_update_sun()

	if _autodrive:
		_autodrive_step()
	if ortho != null:
		ortho.update(physics.s)
	if traffic != null and not _day_services.is_empty():
		traffic.clock_s = _local_day_seconds()
		_spawn_due_services()
	if hud != null:
		hud.clock_s = _local_day_seconds()

	_accum += frame
	var steps := 0
	while _accum >= SIM_DT and steps < 600:
		_prev_sim_s = physics.s
		physics.step(SIM_DT, track)
		_check_balise_crossings()
		_check_signal_passed()
		_apply_protection(SIM_DT)
		_protection_audio()
		if traffic:
			traffic.step(SIM_DT)
		_accum -= SIM_DT
		steps += 1

	_signal_aspect_timer += frame
	if _signal_aspect_timer > 0.25:
		_signal_aspect_timer = 0.0
		_update_signal_aspects(false)

	_apply_train_transform()
	_station_light_timer += frame
	if _station_light_timer > 0.5:
		_station_light_timer = 0.0
		StationMesh.update_lights(train_root.global_position, _darkness)
		# Windows light up from dusk, as the station lamps do.
		Materials.buildings().set_shader_parameter("night", smoothstep(0.15, 0.6, _darkness))
	_update_sleepers(false)
	_update_traffic_transforms()
	_update_weather_fx()

	if audio:
		audio.update_from(physics)

	_refresh_hud()

	if _screenshot_path != "":
		# Optional view selection, so the same run can capture the exterior
		# cameras without a second code path. Done once, on the second frame, so
		# the camera rig has been positioned by a real update first.
		var want := str(_args.get("view", "cab"))
		if _frame_count == 1 and want != "cab":
			cameras.select(_view_from_name(want))
			hud.set_camera_name(cameras.current_name())


## Push the simulation's state into the HUD. Split out because it also has to
## run once at start-up: without that the cab opens showing the HUD's placeholder
## text for a frame, and pausing on that first frame would freeze the
## placeholders on screen.
func _refresh_hud() -> void:
	if hud == null:
		return
	hud.protection_chainage = physics.s
	hud.update_from(physics, track, _clock_text())
	hud.update_protection(protection, signal_plan)
	_update_cab()


## Drive the cab's own instruments: speedometer, brake gauge, controller, DMI.
func _update_cab() -> void:
	if visual == null or visual.cab == null:
		return
	var limit := track.speed_limit_at(physics.s) * 3.6
	var tgt_v := -1.0
	var tgt_d := -1.0
	var nxt := track.next_restriction(physics.s)
	if not nxt.is_empty():
		tgt_v = float(nxt.get("limit", 0.0)) * 3.6
		tgt_d = float(nxt.get("s", physics.s)) - physics.s
	var sys := "ETCS" if session.protection_mode == Protection.Mode.ETCS else "TBL1+"
	visual.cab.update_instruments(physics.speed_kmh(), limit, physics.power_step,
			physics.brake_fraction(), physics.emergency, physics.traction_force,
			physics.v, physics.doors_open, _clock_text(), tgt_v, tgt_d, sys, "",
			protection != null and protection.ack_pending,
			protection != null and protection.tbl_state == "FU",
			1 if Time.get_ticks_msec() < _horn_until_ms else 0)


## Screenshot helper: hold power up to the line speed, then coast. Only used
## for automated visual checks, never in normal play.
func _autodrive_step() -> void:
	var limit := track.braking_ceiling(physics.s, 1, 0.45)
	# Stop short of a red signal rather than driving through it, so an automated
	# run exercises the protection instead of fighting it.
	var sig := signal_plan.next_signal(physics.s)
	var brake_for_signal := false
	if sig != null and sig.aspect == SignalPlan.Aspect.RED:
		var to_signal := sig.s - physics.s
		brake_for_signal = to_signal < 600.0
	if brake_for_signal:
		physics.set_power_step(0)
		physics.set_brake_step(5)
	elif physics.speed_kmh() < limit * 0.95:
		physics.set_power_step(6)
	else:
		physics.set_power_step(0)
		physics.set_brake_step(2)
	if controls:
		controls.sync(physics.power_step, physics.brake_fraction(), physics.emergency)


## Recompute every signal aspect from where every train actually is.
##
## A train occupies the block behind its nose, so the window is its whole length
## rather than a point: a train that has just entered a block leaves its tail in
## the one behind, and both signals must show red. That is the whole reason a
## following train sees a restrictive aspect at all.
##
## Both lines are updated. The player's line reads the player plus the AI train
## ahead of it; the opposing line reads only the opposing train, because a train
## on one running line is not seen by the other's signals.
func _update_signal_aspects(force: bool) -> void:
	if signal_plan == null:
		return
	# One source of truth for occupancy: the traffic model knows about the AI
	# trains and about the player, so the signals and the AI both read the same
	# picture. Two separate occupancy calculations would eventually disagree.
	if traffic:
		traffic.set_player(physics.s)
		signal_plan.update(func(s0: float, s1: float) -> bool:
			return traffic.occupied_on(0, s0, s1))
		opposing_plan.update(func(s0: float, s1: float) -> bool:
			return traffic.occupied_on(1, s0, s1))
	if signal_mesh:
		signal_mesh.update_aspects()
	if opposing_mesh:
		opposing_mesh.update_aspects()


## Pass a balise group: hand the code for the signal's current aspect to the
## onboard equipment.
## The crocodile sits at the signal itself, not at the balises: one bell as
## the train passes a signal showing green, and nothing at any other beacon.
var _last_signal_passed := -1
## Chainage at the previous physics tick, and the blended chainage drawn this
## frame. See `_apply_train_transform`.
var _prev_sim_s := 0.0
var _render_s := 0.0
var _darkness := 0.0
var _station_light_timer := 1.0
var _signal_cursor_ready := false


func _check_signal_passed() -> void:
	if signal_plan == null:
		return
	var sig := signal_plan.last_signal(physics.s)
	var idx := sig.index if sig != null else -2
	if not _signal_cursor_ready:
		# Signals already behind the train at the start were not passed.
		_signal_cursor_ready = true
		_last_signal_passed = idx
		return
	if sig == null or idx == _last_signal_passed:
		return
	_last_signal_passed = idx
	if audio != null and sig.aspect == SignalPlan.Aspect.CLEAR \
			and protection.mode != Protection.Mode.ETCS:
		audio.crocodile_bell()


func _check_balise_crossings() -> void:
	while _next_balise < _balise_groups.size():
		var group: Dictionary = _balise_groups[_next_balise]
		var gs := float(group["s"])
		if physics.s < gs:
			return
		_next_balise += 1
		var idx: int = int(group["signal_index"])
		if idx < 0 or idx >= signal_plan.signals.size():
			continue
		var sig: SignalPlan.TrackSignal = signal_plan.signals[idx]
		protection.pass_balise(sig.code(), sig.aspect, gs)


## Start the balise cursor after every group already behind the train.
##
## Without this, a run that begins part way along the route reads the code of
## every signal it has already passed on the first tick - and because the block
## the train is standing in is red, the first of those is code 00 and the train
## is thrown into an emergency brake before it has moved. A balise is only read
## by crossing it.
func _skip_balises_behind(s: float) -> void:
	_next_balise = 0
	while _next_balise < _balise_groups.size() \
			and float(_balise_groups[_next_balise]["s"]) <= s:
		_next_balise += 1


## Watch the protection state and play its tones when it changes.
##
## TBL1+ has two distinct sounds and they mean different things: a gong for a
## restrictive aspect the driver must acknowledge, and the intervention alarm.
## Playing one sound for both would train the player to ignore it.
func _protection_audio() -> void:
	if audio == null or protection == null:
		return
	var state := protection.state_text()
	if state == _last_protection_state:
		return
	_last_protection_state = state
	if protection.mode == Protection.Mode.TBL1PLUS:
		# Restrictive aspect to acknowledge: the crocodile's whistle, not a
		# bell - the bell means "open", and using it for both was backwards.
		if protection.ack_pending or protection.tbl_state == "CVR":
			audio.crocodile_whistle()
		elif protection.tbl_state == "FU":
			audio.protection_warning()
	elif protection.mode == Protection.Mode.ETCS:
		if protection.intervention != "none":
			audio.protection_warning()


## Feed the protection's brake demand into the train.
func _apply_protection(dt: float) -> void:
	if protection == null:
		return
	var demand := protection.step(dt, physics.v, physics.s, physics)
	if demand and not physics.emergency:
		physics.set_emergency(true)
		controls.sync(physics.power_step, physics.brake_fraction(), physics.emergency)
		if hud:
			hud.show_message("PROTECTION: emergency brake", 3.0)
	elif not demand and physics.emergency and not protection.emergency_demanded:
		# The protection released its intervention; the driver must still
		# release the brake themselves, as on the real equipment.
		pass


## Point the sun where it actually is, and let the weather preset decide how
## bright it is.
##
## The light is only recomputed when the sun has moved about a quarter of a
## degree, which at real time is once a minute and at a fast time scale is
## several times a second. Rebuilding the sky every frame would be wasteful for
## a change too small to see.
func _update_sun() -> void:
	if _sun == null or _env == null:
		return
	var rot := SunPosition.light_rotation(SunPosition.KORTRIJK_LAT,
			SunPosition.KORTRIJK_LON, _sim_unix)
	var dark := SunPosition.darkness(SunPosition.KORTRIJK_LAT,
			SunPosition.KORTRIJK_LON, _sim_unix)
	Weather.apply(weather, _env, _sun, dark, rot, _live_conditions())
	if visual != null:
		visual.set_darkness(dark)
	_darkness = dark


func _live_conditions() -> Dictionary:
	if live_weather == null or physics == null:
		return {}
	return live_weather.conditions_at(physics.s)


## A new hourly answer arrived: relight the sky and set the rain.
func _on_live_weather() -> void:
	_update_sun()
	var c := _live_conditions()
	if rain != null and not c.is_empty():
		rain.set_amount(float(c.get("rain", 0.0)))
	if hud != null and live_weather != null:
		hud.show_message(live_weather.describe(physics.s), 5.0)


## The route's weather sample points, from route.json.
func _route_weather_points() -> Array:
	var path := _route_dir.path_join("route.json")
	if not FileAccess.file_exists(path):
		return []
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary:
		return []
	return (data as Dictionary).get("weather_points", [])


## Keep the rain around whatever the player is looking through, and lean it by
## the train's speed. The box is anchored to the active camera because the rear
## and lineside views would otherwise sit outside a train-anchored box and see
## dry air.
func _update_weather_fx() -> void:
	if rain == null:
		return
	rain.set_train_speed(physics.v)
	var cam := cameras.active_camera()
	if cam != null:
		rain.global_position = cam.global_position


## Place the train for this frame.
##
## Two things keep this smooth. First, the physics runs on a fixed 120 Hz tick
## and the screen does not, so the drawn position is blended between the last
## two ticks rather than snapping to whichever tick ran last (which judders on
## a 90 or 120 Hz phone). Second, the train is not one rigid body hung off the
## nose: each car is placed by its own two bogies on the track, so it follows
## curves and gradients, and its heading changes continuously instead of in a
## step every 5 m track sample.
func _apply_train_transform() -> void:
	var alpha := clampf(_accum / SIM_DT, 0.0, 1.0)
	var s := lerpf(_prev_sim_s, physics.s, alpha)
	if absf(physics.s - _prev_sim_s) > 50.0:
		s = physics.s  # a jump (reset, start): do not blend across it
	_render_s = s
	var half_bc := TrainVisual.BOGIE_CENTRES * 0.5
	# The root follows the leading car's bogies, so the cab camera is smooth.
	train_root.global_transform = _car_frame(s, s - TrainVisual.CAR_LENGTH * 0.5,
			half_bc, true)
	if visual != null:
		for i in visual.cars.size():
			var centre_s := s - TrainVisual.CAR_LENGTH * (float(i) + 0.5)
			visual.cars[i].global_transform = _car_frame(centre_s, centre_s,
					half_bc, false)


## The world transform for a car whose bogies sit `half_bc` either side of
## chainage `centre_s`. With `at_nose`, the origin is put at chainage `s` (the
## train root's convention) instead of at the car centre.
func _car_frame(s: float, centre_s: float, half_bc: float, at_nose: bool) -> Transform3D:
	var pf := track.position_at(centre_s + half_bc)
	var pr := track.position_at(centre_s - half_bc)
	var fwd := pf - pr
	if fwd.length_squared() < 1e-8:
		fwd = track.tangent_at(centre_s)
	fwd = fwd.normalized()
	var right := fwd.cross(Vector3.UP)
	if right.length_squared() < 1e-8:
		right = Vector3.RIGHT
	right = right.normalized()
	var up := (-fwd).cross(right).normalized()
	var basis := Basis(right, up, -fwd)
	var origin := (pf + pr) * 0.5
	if at_nose:
		origin += fwd * (s - centre_s)
	return Transform3D(basis, origin)


func _update_sleepers(force: bool) -> void:
	if not force and absf(physics.s - _last_sleeper_s) < TrackMesh.SLEEPER_REBUILD_M:
		return
	_last_sleeper_s = physics.s
	if sleeper_node and is_instance_valid(sleeper_node):
		sleeper_node.queue_free()
	sleeper_node = TrackMesh.build_sleepers(track, physics.s)
	add_child(sleeper_node)


## Local clock time for the cab display. This is the real time the run is set
## at, not a counter from zero: the HUD clock reading 08:00 while the sun is
## overhead was the sort of mismatch that makes a simulator feel like a toy.
func _clock_text() -> String:
	var local := _sim_unix + _local_offset
	var day := fposmod(local, 86400.0)
	var h := int(day / 3600.0)
	var m := int(fposmod(day, 3600.0) / 60.0)
	return "%02d:%02d" % [h, m]


# --- interaction ------------------------------------------------------------

func _on_camera_requested() -> void:
	cameras.cycle()
	hud.set_camera_name(cameras.current_name())


func _on_emergency_toggled() -> void:
	physics.set_emergency(not physics.emergency)
	controls.sync(physics.power_step, physics.brake_fraction(), physics.emergency)
	if physics.emergency:
		hud.show_message("EMERGENCY BRAKE APPLIED", 4.0)
	else:
		hud.show_message("Emergency brake released", 2.5)


func _on_doors_changed(left: bool, right: bool) -> void:
	if not physics.set_doors(left, right):
		hud.set_door_state(physics.door_left_open, physics.door_right_open)
		hud.show_message("Door interlock: the train is still moving", 2.5)
		return
	controls.sync(physics.power_step, physics.brake_fraction(), physics.emergency)
	if physics.doors_open:
		hud.show_message("Doors released - traction isolated", 2.0)


## Keyboard driving, for desktop testing and for the accessibility case where
## a player cannot use two thumbs. The mapping mirrors the on-screen layout:
## power on the left hand's keys, brake on the right hand's.
##
##   W / S   power step up / down          E / D   brake step up / down
##   Space   emergency brake               C       cycle camera
##   O       toggle the left-hand doors    H       horn
func _unhandled_input(event: InputEvent) -> void:
	# The title screen owns the keyboard until a run starts: Escape there must
	# not open a pause menu, and W/E must not move levers on a train that has
	# not been built.
	if not _world_ready:
		return
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	if key.keycode == KEY_ESCAPE:
		if not session.skip_menu:
			_set_paused(not paused)
		return
	if paused:
		return
	match key.keycode:
		KEY_W:
			physics.set_power_step(physics.power_step + 1)
		KEY_S:
			physics.set_power_step(physics.power_step - 1)
		KEY_E:
			physics.set_brake_step(physics.brake_step + 1)
		KEY_D:
			physics.set_brake_step(physics.brake_step - 1)
		KEY_SPACE:
			_on_emergency_toggled()
			return
		KEY_C:
			_on_camera_requested()
			return
		KEY_O:
			_on_doors_changed(not physics.door_left_open, physics.door_right_open)
			return
		KEY_H:
			if audio:
				audio.horn()
				_horn_until_ms = Time.get_ticks_msec() + 900
			return
		_:
			return
	controls.sync(physics.power_step, physics.brake_fraction(), physics.emergency)


## Builds the world and reports timing. Used to isolate where time goes when a
## route is large, without opening a window.
## Drive the traffic model with no player train and report what it does. Used to
## check that AI trains respect signals and station stops without having to
## watch a window, which is the only way to see a failure that happens at
## minute six.
func _probe_traffic() -> void:
	var start := float(_args.get("start-km", "0")) * 1000.0
	physics.reset(start, 0.0)
	_prev_sim_s = physics.s
	_build_track()
	var seconds := float(_args.get("seconds", "240"))
	var dt := 1.0 / 60.0
	var elapsed := 0.0
	var next_report := 0.0
	while elapsed < seconds:
		traffic.step(dt)
		signal_plan.update(func(s0: float, s1: float) -> bool:
			return traffic.occupied_on(0, s0, s1))
		opposing_plan.update(func(s0: float, s1: float) -> bool:
			return traffic.occupied_on(1, s0, s1))
		elapsed += dt
		if elapsed >= next_report:
			next_report += 30.0
			print("--- t=%3.0f s" % elapsed)
			print(traffic.describe())
		# A train that has neither moved nor been held for a reason is a stall,
		# and a stall that is never noticed is how a dead AI looks normal.
		for t in traffic.trains:
			if t.v <= 0.001 and t.held_for.is_empty():
				print("STALL: train %d at %.0f m" % [t.id, t.s])
	_finished = true


func _probe_world() -> void:
	var t0 := Time.get_ticks_msec()
	_build_environment()
	print("probe: environment      %d ms" % (Time.get_ticks_msec() - t0))
	t0 = Time.get_ticks_msec()
	_build_track()
	print("probe: track meshes     %d ms" % (Time.get_ticks_msec() - t0))
	t0 = Time.get_ticks_msec()
	_build_train()
	print("probe: train            %d ms" % (Time.get_ticks_msec() - t0))
	t0 = Time.get_ticks_msec()
	var sn := TrackMesh.build_sleepers(track, 5000.0)
	print("probe: sleepers         %d ms" % (Time.get_ticks_msec() - t0))
	sn.free()


## What is actually under a screen pixel.
##
## Reading a colour off a screenshot says a surface is dark; it does not say
## *which* surface. In a cab view that distinction matters, because the desk,
## the sill and the inner shell are all dark grey and all occupy the bottom
## third of the frame. This walks the camera ray against every mesh and names
## the nearest one.
##
##   --probe-ray=640,560 --view=cab --start-km=2
func _probe_ray(screen: Vector2) -> void:
	var cam := cameras.active_camera()
	var origin := cam.project_ray_origin(screen)
	var dir := cam.project_ray_normal(screen)
	# Respect the camera's cull mask. A mesh the active camera cannot render is
	# not what the pixel shows, and in a cab view that matters: the exterior cab
	# cap sits 1.7 m ahead of the eye, so an unfiltered ray hits it first and
	# blames the wrong node.
	var best := {}
	_collect_ray_hits(self, origin, dir, best, cam.cull_mask)
	var keys := best.keys()
	keys.sort_custom(func(a, b) -> bool: return best[a] < best[b])
	for k in keys:
		var node := get_node_or_null(NodePath(k))
		var extra := ""
		if node is MeshInstance3D:
			var mi := node as MeshInstance3D
			var mat := mi.material_override as StandardMaterial3D
			extra = " pos=%s albedo=%s" % [mi.global_position,
					mat.albedo_color if mat != null else "none"]
		print("  HIT %-52s dist=%6.2f m%s" % [k, best[k], extra])
	if keys.is_empty():
		print("  nothing within 60 m of the ray")


func _collect_ray_hits(node: Node, origin: Vector3, dir: Vector3,
		best: Dictionary, mask: int) -> void:
	for child in node.get_children():
		if child is MeshInstance3D:
			var mi := child as MeshInstance3D
			if mi.mesh != null and mi.visible and (mi.layers & mask) != 0:
				var d := _ray_mesh_distance(mi, origin, dir)
				if d >= 0.0 and d < 60.0:
					var key := "%s" % mi.get_path()
					if not best.has(key) or d < best[key]:
						best[key] = d
		_collect_ray_hits(child, origin, dir, best, mask)


## Distance along the ray to the closest triangle of a mesh, or -1 for a miss.
## Brute force over the vertex array: a diagnostic, run once.
func _ray_mesh_distance(mi: MeshInstance3D, origin: Vector3,
		dir: Vector3) -> float:
	var xf := mi.global_transform
	var best := -1.0
	for s in mi.mesh.get_surface_count():
		var arrays := mi.mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var idx = arrays[Mesh.ARRAY_INDEX]
		var indexed: bool = idx != null and idx.size() > 0
		var count: int = idx.size() if indexed else verts.size()
		for i in range(0, count - 2, 3):
			var ia: int = idx[i] if indexed else i
			var ib: int = idx[i + 1] if indexed else i + 1
			var ic: int = idx[i + 2] if indexed else i + 2
			var t := _ray_triangle(origin, dir, xf * verts[ia], xf * verts[ib],
					xf * verts[ic])
			if t >= 0.0 and (best < 0.0 or t < best):
				best = t
	return best


## Moller-Trumbore intersection, both faces.
func _ray_triangle(o: Vector3, d: Vector3, a: Vector3, b: Vector3,
		c: Vector3) -> float:
	var e1 := b - a
	var e2 := c - a
	var p := d.cross(e2)
	var det := e1.dot(p)
	if absf(det) < 1e-9:
		return -1.0
	var inv := 1.0 / det
	var tvec := o - a
	var u := tvec.dot(p) * inv
	if u < 0.0 or u > 1.0:
		return -1.0
	var q := tvec.cross(e1)
	var v := d.dot(q) * inv
	if v < 0.0 or u + v > 1.0:
		return -1.0
	var t := e2.dot(q) * inv
	return t if t > 1e-4 else -1.0


## Prints the frame vectors the train uses, so a wrong orientation is caught by
## numbers rather than by squinting at a render.
func _probe_track() -> void:
	for s in [0.0, 200.0, 5000.0, 20000.0, 41000.0]:
		var p := track.position_at(s)
		var t := track.tangent_at(s)
		var l := track.left_at(s)
		var right := t.cross(Vector3.UP).normalized()
		var up := (-t).cross(right).normalized()
		var basis := Basis(right, up, -t)
		print("s=%7.0f  pos=(%.1f, %.1f, %.1f)  tangent=(%.3f, %.3f, %.3f)  "
				% [s, p.x, p.y, p.z, t.x, t.y, t.z])
		var line := "          left=(%.3f, %.3f, %.3f)  right=(%.3f, %.3f, %.3f)  up=(%.3f, %.3f, %.3f)  det=%.4f"
		print(line % [l.x, l.y, l.z, right.x, right.y, right.z,
				up.x, up.y, up.z, basis.determinant()])


## Reports the lighting inputs, so a washed-out render can be diagnosed from
## numbers instead of from a cycle of guessing at colours.
func _probe_colour() -> void:
	var g := Materials.ground_plain() as StandardMaterial3D
	print("ground albedo (linear)   : ", g.albedo_color)
	print("  as sRGB                : ", g.albedo_color.srgb_to_linear())
	print("  vertex colour as albedo: ", g.vertex_color_use_as_albedo)
	print("environment:")
	for child in get_children():
		if child is WorldEnvironment:
			var e: Environment = (child as WorldEnvironment).environment
			print("  ambient energy         : ", e.ambient_light_energy)
			print("  ambient source         : ", e.ambient_light_source)
			print("  tonemap                : ", e.tonemap_mode, " exposure ", e.tonemap_exposure)
			print("  fog                    : ", e.fog_enabled, " density ", e.fog_density)
		if child is DirectionalLight3D:
			print("  sun energy             : ", (child as DirectionalLight3D).light_energy)


# --- automated visual check -------------------------------------------------
func _save_screenshot() -> void:
	if not player_service.is_empty():
		print("service: %s, dep %s" % [Timetable.title(player_service),
				Timetable.hhmm(float(player_service["calls"][0]["dep"]))])
	if traffic != null:
		print("clock %s  pending %d\n%s" % [_clock_text(), _pending_services.size(),
				traffic.describe()])
	var img := get_viewport().get_texture().get_image()
	# Report a few pixels so a washed-out render is a number, not an impression.
	for probe in [["ground near", 0.52, 0.66], ["ground far", 0.50, 0.47],
			["sky", 0.50, 0.10]]:
		var px := img.get_pixel(int(img.get_width() * float(probe[1])),
				int(img.get_height() * float(probe[2])))
		print("  %-12s sRGB %3d,%3d,%3d" % [probe[0],
				int(px.r * 255), int(px.g * 255), int(px.b * 255)])
	var err := img.save_png(_screenshot_path)
	if err != OK:
		push_error("screenshot save failed: %d" % err)
	print("screenshot written: %s (%dx%d)" % [_screenshot_path, img.get_width(), img.get_height()])
	get_tree().quit(0)
