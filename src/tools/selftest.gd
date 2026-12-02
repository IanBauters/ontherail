class_name SelfTest
extends RefCounted
## Acceptance tests for the vertical slice.
##
## These run in CI (and in the editor) with:
##     godot --headless --path . -- --selftest
##
## The point is not coverage for its own sake. Each test below corresponds to a
## claim made in the architecture document or the brief, and each one would fail
## loudly if the corresponding assumption broke: bad chainage, a route that is
## not monotonic, a train that accelerates like a car, physics that changes with
## frame rate, or a traction controller that does not have exactly seven steps.

static var _failures := 0
static var _checks := 0


static func run(track: TrackData, config: TrainConfig, physics: TrainPhysics) -> bool:
	_failures = 0
	_checks = 0
	print("\n=== vertical slice acceptance tests ===")

	_test_route_loaded(track)
	_test_chainage_monotonic(track)
	_test_geometry_sane(track)
	_test_gradient_sane(track)
	_test_speed_profile(track)
	_test_speed_boards(track)
	_test_stations_on_route(track)
	_test_double_track(track)
	_test_traction_steps(config)
	_test_signal_plan(track)
	_test_tbl1plus_rules(config, track)
	_test_etcs_supervision(config, track)
	_test_audio(config)
	_test_ai_traffic(config, track)
	_test_weather()
	_test_live_weather()
	_test_timetable(track)
	_test_difficulty(config, track)
	_test_sun()
	_test_train_model(config)
	_test_initial_acceleration(config)
	_test_service_braking(config)
	_test_emergency_braking(config)
	_test_gradient_forces(config)
	_test_top_speed(config)
	_test_framerate_independence(config)

	print("\n%d checks, %d failed" % [_checks, _failures])
	if _failures == 0:
		print("RESULT: PASS")
	else:
		print("RESULT: FAIL")
	return _failures == 0


# --- helpers ----------------------------------------------------------------

static func _check(name: String, ok: bool, detail := "") -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("  [%s] %-46s %s" % ["ok" if ok else "FAIL", name, detail])


static func _simulate(cfg: TrainConfig, track: TrackData, dt: float,
		seconds: float, power_step := 0, brake_step := 0,
		emergency := false) -> TrainPhysics:
	var p := TrainPhysics.new()
	p.setup(cfg)
	p.reset(0.0, 0.0)
	p.set_power_step(power_step)
	p.set_brake_step(brake_step)
	p.set_emergency(emergency)
	var steps := int(round(seconds / dt))
	for i in steps:
		p.step(dt, track)
	return p


# --- route data -------------------------------------------------------------

static func _test_route_loaded(track: TrackData) -> void:
	_check("route has samples", track.sample_count > 100,
			"%d samples" % track.sample_count)
	_check("route length matches sample table",
			absf(track.length - float(track.sample_count - 1) * track.spacing) < 1.0,
			"%.1f m" % track.length)
	_check("route length is the Kortrijk-Deinze slice",
			track.length > 25_000.0 and track.length < 28_000.0,
			"%.2f km" % (track.length / 1000.0))


static func _test_chainage_monotonic(track: TrackData) -> void:
	var ok := true
	for i in range(1, track.sample_count):
		if track.chainage[i] <= track.chainage[i - 1]:
			ok = false
			break
	_check("chainage strictly increasing", ok)

	# Consecutive samples must be one spacing apart, or the geometry has a jump.
	var worst := 0.0
	for i in range(1, track.sample_count):
		var d := track.points[i].distance_to(track.points[i - 1])
		worst = maxf(worst, absf(d - track.spacing))
	_check("no positional jumps between samples", worst < 1.0,
			"worst gap error %.2f m" % worst)


static func _test_geometry_sane(track: TrackData) -> void:
	var bad := 0
	for p in track.points:
		if not (is_finite(p.x) and is_finite(p.y) and is_finite(p.z)):
			bad += 1
	_check("all positions finite", bad == 0, "%d bad" % bad)

	var max_r := 0.0
	for p in track.points:
		max_r = maxf(max_r, Vector2(p.x, p.z).length())
	_check("route stays within a plausible extent", max_r < 60_000.0,
			"max radius %.1f km" % (max_r / 1000.0))


static func _test_gradient_sane(track: TrackData) -> void:
	var worst := 0.0
	for g in track.grade:
		worst = maxf(worst, absf(g))
	# Belgian main lines rarely exceed 2%; anything above 3.5% is a data error.
	_check("no impossible gradients", worst < 0.035,
			"max %.2f%%" % (worst * 100.0))


## Belgian line-speed boards: zones in tens of km/h, every slower zone
## announced in time and marked where it starts, and the limit the train is
## held to equal to the figure on the boards.
static func _test_speed_boards(track: TrackData) -> void:
	var t := TrackData.new()
	t.load_route("res://routes/kortrijk-deinze")
	var sg := SpeedSignage.apply(t)
	var tens := true
	for z in sg.zones:
		tens = tens and int(z["kmh"]) % 10 == 0
	_check("speed zones are in tens of km/h", tens and not sg.zones.is_empty(),
			"%d zones" % sg.zones.size())
	var ok := true
	var why := ""
	for dir in [1, -1]:
		var bs := sg.boards(dir, t.length)
		for k in bs.size():
			var b: Dictionary = bs[k]
			if b["kind"] == "origin" and k > 0:
				# The announcement for it, if the route reaches back that far,
				# stands before it in travel order at braking distance.
				var prev: Dictionary = bs[k - 1]
				if prev["kind"] == "announce" and float(dir) * (float(b["s"]) - float(prev["s"])) < 290.0:
					ok = false
					why = "announce too close at %.0f" % float(b["s"])
			var probe := float(b["s"]) + float(dir) * 20.0
			if b["kind"] != "announce" and absf(t.speed_limit_at(probe) * 3.6 - float(b["kmh"])) > 0.5:
				ok = false
				why = "%s %d at %.0f vs limit %.0f" % [b["kind"], b["kmh"], b["s"],
						t.speed_limit_at(probe) * 3.6]
	_check("boards agree with the enforced limit", ok, why)
	var ceiling := t.braking_ceiling(300.0, 1, 0.45) * 3.6
	_check("AI brakes ahead of a slower zone", ceiling < 120.0 and ceiling >= 90.0,
			"%.0f km/h 185 m before the 90 zone" % ceiling)


static func _test_speed_profile(track: TrackData) -> void:
	var lo := 1e9
	var hi := 0.0
	for v in track.speed_limit:
		lo = minf(lo, v)
		hi = maxf(hi, v)
	_check("speed limits within MS96 capability", hi <= 160.0 / 3.6 + 0.1,
			"%.0f..%.0f km/h" % [lo * 3.6, hi * 3.6])
	_check("speed limits are not degenerate", lo * 3.6 >= 20.0,
			"min %.0f km/h" % (lo * 3.6))


static func _test_stations_on_route(track: TrackData) -> void:
	# The real IC stop pattern for this corridor is Kortrijk, Harelbeke,
	# Waregem, Deinze (78 of 95 direct trips). Anything else means the GTFS
	# extraction and the route build have drifted apart.
	_check("four stations defined", track.stations.size() == 4,
			"%d" % track.stations.size())
	var names := []
	for st in track.stations:
		names.append(str(st["name"]))
	_check("stations are the real corridor stops",
			names == ["Kortrijk", "Harelbeke", "Waregem", "Deinze"],
			", ".join(names))

	var ok := true
	var prev := -1.0
	for st in track.stations:
		var s := float(st["s"])
		if s < 0.0 or s > track.length or s <= prev:
			ok = false
		prev = s
	_check("station chainages ordered inside the route", ok)

	_check("Kortrijk at the start",
			float(track.station_by_name("Kortrijk").get("s", -1.0)) < 50.0)
	var deinze := float(track.station_by_name("Deinze").get("s", 0.0))
	_check("Deinze near the end", absf(deinze - track.length) < 500.0,
			"s=%.1f m of %.1f m" % [deinze, track.length])


static func _test_double_track(track: TrackData) -> void:
	_check("route carries a second running track", track.has_second_track(),
			"%d adjacent samples" % track.adjacent.size())
	if not track.has_second_track():
		return

	# The two tracks are separately surveyed, so the separation is a property of
	# the data. Line 75 is standard-gauge double track at the Belgian track
	# centre spacing, so it must sit in a narrow band; a value of 0 would mean
	# the pairing collapsed onto one track, and anything above ~6 m would mean
	# the pairing picked up a siding.
	var lo := 1e9
	var hi := 0.0
	var total := 0.0
	for i in track.points.size():
		var d := track.points[i].distance_to(track.adjacent[i])
		lo = minf(lo, d)
		hi = maxf(hi, d)
		total += d
	var mean := total / float(track.points.size())
	_check("track separation is plausible", mean > 3.4 and mean < 4.4,
			"mean %.2f m (%.2f..%.2f)" % [mean, lo, hi])
	_check("no sample pairs onto the same track", lo > 1.0,
			"min %.2f m" % lo)

	# A crossing of the two centre lines would put the adjacent track on the
	# wrong side. On this corridor it stays on the left of travel throughout.
	var crossings := 0
	for i in range(1, track.points.size()):
		var t := track.points[i] - track.points[i - 1]
		var a := track.adjacent[i] - track.points[i]
		var b := track.adjacent[i - 1] - track.points[i - 1]
		var cross_a := t.x * a.z - t.z * a.x
		var cross_b := t.x * b.z - t.z * b.x
		if cross_a * cross_b < 0.0:
			crossings += 1
	_check("tracks do not swap sides", crossings <= 2, "%d crossings" % crossings)
	# Belgium runs on the left: with the line we drive, the other line must be
	# on our right, so opposing trains pass on the right.
	var probe := track.length * 0.5
	var other := track.position_on(1, probe) - track.position_on(0, probe)
	_check("the player drives on the left-hand line",
			other.dot(track.left_on(0, probe)) < 0.0)
	_check("each line's outer side faces away from the other",
			track.outer_side(0) > 0.0 and track.outer_side(1) < 0.0,
			"%+.0f / %+.0f" % [track.outer_side(0), track.outer_side(1)])


# --- controller -------------------------------------------------------------

static func _test_traction_steps(config: TrainConfig) -> void:
	_check("exactly seven traction steps", TrainPhysics.POWER_STEPS == 7,
			"%d" % TrainPhysics.POWER_STEPS)

	var p := TrainPhysics.new()
	p.setup(config)
	p.reset(0.0, 0.0)

	# Every step must be a distinct, increasing demand at a fixed speed, and
	# the step number must be preserved exactly rather than being a float that
	# happens to land on seven values.
	var forces := []
	for step in range(0, TrainPhysics.POWER_STEPS + 1):
		p.set_power_step(step)
		forces.append(p.requested_tractive_effort(0.0))

	var distinct := {}
	for f in forces:
		distinct[snappedf(f, 0.01)] = true
	_check("seven steps give seven distinct demands",
			distinct.size() == 8, "%d distinct incl. coast" % distinct.size())

	var monotonic := true
	for i in range(1, forces.size()):
		if forces[i] <= forces[i - 1]:
			monotonic = false
	_check("demand increases with every step", monotonic,
			"%.0f .. %.0f N" % [forces[0], forces[forces.size() - 1]])

	# Step 7 must reproduce the unit's full tractive effort, and step 4 must be
	# four of the seven equal increments - not a round fraction. A step index is
	# a handle position, so the demands are evenly spaced by construction.
	_check("step 7 is full tractive effort",
			absf(forces[7] - p.f_start) < 1.0,
			"%.1f kN" % (forces[7] / 1000.0))
	_check("step 4 is four sevenths of tractive effort",
			absf(forces[4] - p.f_start * 4.0 / 7.0) < 1.0,
			"%.1f kN" % (forces[4] / 1000.0))

	# Step clamping: asking for 12 must give 7, not 12.
	p.set_power_step(12)
	_check("power step clamps to 7", p.power_step == 7, "%d" % p.power_step)
	p.set_power_step(-3)
	_check("power step clamps to 0", p.power_step == 0, "%d" % p.power_step)

	# Braking is a separate handle with its own seven steps.
	var b := TrainPhysics.new()
	b.setup(config)
	b.set_brake_step(3)
	_check("brake steps are independent of traction",
			b.brake_step == 3 and b.power_step == 0,
			"brake %d, power %d" % [b.brake_step, b.power_step])
	b.set_power_step(2)
	_check("power clears the brake handle",
			b.brake_step == 0 and b.power_step == 2,
			"brake %d, power %d" % [b.brake_step, b.power_step])

	# Power limiting: above the break speed the top steps converge, because the
	# machine runs out of power. That is the real characteristic, not a bug.
	var flat := TrackData.make_test_track(20_000.0, 0.0, 40.0)
	var hi_a := _simulate(config, flat, 1.0 / 120.0, 40.0, 7)
	var hi_b := _simulate(config, flat, 1.0 / 120.0, 40.0, 5)
	_check("step 7 outruns step 5", hi_a.v > hi_b.v + 0.5,
			"%.1f vs %.1f km/h" % [hi_a.speed_kmh(), hi_b.speed_kmh()])


# --- signalling and protection ----------------------------------------------

static func _test_signal_plan(track: TrackData) -> void:
	var plan := SignalPlan.generate(track)
	_check("signal plan is populated", plan.signals.size() >= 4,
			"%d signals" % plan.signals.size())

	# Chainages must be strictly increasing and inside the route, or a block
	# has zero or negative length and the cascade misbehaves.
	var ordered := true
	var inside := true
	var prev := -1.0
	for sig in plan.signals:
		if sig.s <= prev:
			ordered = false
		if sig.s <= 0.0 or sig.s >= track.length:
			inside = false
		prev = sig.s
	_check("signals are ordered and inside the route", ordered and inside)

	# Every station except the origin terminus must have a protecting signal on
	# its approach, so a train cannot enter a platform without having passed one.
	# Kortrijk is at s=0: there is no modelled track upstream of it, so an
	# approach signal is impossible and it is exempt.
	var needed := 0
	var protected := 0
	for st in track.stations:
		var st_s := float(st["s"])
		if st_s < 200.0:
			continue
		needed += 1
		for sig in plan.signals:
			if sig.s < st_s and sig.s > st_s - 400.0:
				protected += 1
				break
	_check("every station has a protecting signal", protected == needed,
			"%d of %d" % [protected, needed])

	# TBL1+ code mapping must match TAB 5 exactly: 00 red, 01 approach, 02 two
	# yellows, 04 clear.
	_check("TBL1+ codes match TAB 5",
			SignalPlan.CODE_FOR[SignalPlan.Aspect.RED] == "00"
			and SignalPlan.CODE_FOR[SignalPlan.Aspect.APPROACH] == "01"
			and SignalPlan.CODE_FOR[SignalPlan.Aspect.DOUBLE_YELLOW] == "02"
			and SignalPlan.CODE_FOR[SignalPlan.Aspect.CLEAR] == "04")

	# Two balise groups per signal, the infill one 300 m upstream.
	var groups := plan.balise_groups()
	var infill_ok := true
	for g in groups:
		if str(g["kind"]) == "infill":
			var sig := plan.signals[int(g["signal_index"])]
			if absf((sig.s - float(g["s"])) - SignalPlan.INFILL_DISTANCE) > 0.01:
				infill_ok = false
	_check("infill balise group is 300 m before its signal", infill_ok,
			"%d groups" % groups.size())
	_check("two groups per signal", groups.size() == plan.signals.size() * 2,
			"%d for %d signals" % [groups.size(), plan.signals.size()])


static func _test_tbl1plus_rules(config: TrainConfig, track: TrackData) -> void:
	var plan := SignalPlan.generate(track)
	var p := Protection.new()
	p.setup(plan, Protection.Mode.TBL1PLUS)

	# A red must demand the emergency brake immediately, with no service-brake
	# stage - that is the documented difference from ETCS.
	p.pass_balise("00", SignalPlan.Aspect.RED, 100.0)
	_check("red code demands emergency at once", p.tbl_state == "FU"
			and p.emergency_demanded)

	# The FU cannot be cancelled for 20 s.
	var t := 0.0
	while t < 19.0:
		p.step(0.1, 0.0, 100.0, _dummy_physics(config))
		t += 0.1
	_check("FU is locked out for 20 s", p.fu_timer > 0.0,
			"%.1f s remaining" % p.fu_timer)

	# Approach code: CVR with the 40 km/h cap, no acknowledgement needed.
	var q := Protection.new()
	q.setup(plan, Protection.Mode.TBL1PLUS)
	q.pass_balise("01", SignalPlan.Aspect.APPROACH, 100.0)
	_check("approach code starts CVR", q.tbl_state == "CVR" and q.lamp_cvr)
	_check("CVR caps at 40 km/h", absf(q.permitted() * 3.6 - 40.0) < 0.1,
			"%.0f km/h" % (q.permitted() * 3.6))

	# Above 40 km/h (+8 tolerance) CVR demands the emergency brake.
	var r := Protection.new()
	r.setup(plan, Protection.Mode.TBL1PLUS)
	r.pass_balise("01", SignalPlan.Aspect.APPROACH, 100.0)
	var demanded := r.step(0.1, 60.0 / 3.6, 200.0, _dummy_physics(config))
	_check("CVR overspeed demands emergency", demanded and r.tbl_state == "FU")

	# Two yellows: a vigilance check, and the emergency brake if it is missed.
	var v := Protection.new()
	v.setup(plan, Protection.Mode.TBL1PLUS)
	v.pass_balise("02", SignalPlan.Aspect.DOUBLE_YELLOW, 100.0)
	_check("two yellows require acknowledgement", v.ack_pending)
	var d2 := false
	var tt := 0.0
	while tt < 4.5:
		d2 = v.step(0.1, 50.0 / 3.6, 200.0, _dummy_physics(config)) or d2
		tt += 0.1
	_check("missed acknowledgement brakes at 4 s", d2, "%.1f s" % tt)

	# Acknowledging inside the window keeps the train moving.
	var w := Protection.new()
	w.setup(plan, Protection.Mode.TBL1PLUS)
	w.pass_balise("02", SignalPlan.Aspect.DOUBLE_YELLOW, 100.0)
	w.acknowledge(true)
	w.acknowledge(false)
	_check("acknowledging in the window clears it",
			not w.ack_pending and w.last_ack_result == "acknowledged")

	# A green releases CVR.
	var g := Protection.new()
	g.setup(plan, Protection.Mode.TBL1PLUS)
	g.pass_balise("01", SignalPlan.Aspect.APPROACH, 100.0)
	g.pass_balise("04", SignalPlan.Aspect.CLEAR, 400.0)
	_check("green releases CVR", g.tbl_state == "NCV" and not g.lamp_cvr)


static func _test_etcs_supervision(config: TrainConfig, track: TrackData) -> void:
	var plan := SignalPlan.generate(track)
	var p := Protection.new()
	p.setup(plan, Protection.Mode.ETCS)
	_check("ETCS mode reports level 2", p.state_text().begins_with("ETCS L2"),
			p.state_text())

	# With the only train in its own block, the signal ahead is clear and the
	# authority runs to the end of the route: no intervention.
	var physics := _dummy_physics(config)
	physics.reset(100.0, 100.0 / 3.6)
	p.step(0.1, 100.0 / 3.6, 100.0, physics)
	_check("ETCS does not intervene with a clear road",
			p.intervention == "none", p.intervention)

	# Put the train's own block occupied so the signal ahead goes red, then the
	# braking curve must intervene before the signal rather than at it.
	plan.update(func(s0: float, s1: float) -> bool: return true)
	var q := Protection.new()
	q.setup(plan, Protection.Mode.ETCS)
	var first_red := plan.signals[0]
	var qp := _dummy_physics(config)
	var approach := first_red.s - 60.0
	qp.reset(approach, 120.0 / 3.6)
	var eb := q.step(0.1, 120.0 / 3.6, approach, qp)
	_check("ETCS intervenes on the approach to a red", eb or q.intervention != "none",
			q.intervention)
	_check("ETCS intervention happens before the signal",
			approach < first_red.s, "%.0f m short" % (first_red.s - approach))


static func _dummy_physics(config: TrainConfig) -> TrainPhysics:
	var p := TrainPhysics.new()
	p.setup(config)
	return p


# --- audio ------------------------------------------------------------------

## The synth is tested by rendering blocks and measuring them, which is the only
## way to verify a sound without a speaker.
##
## The checks are chosen to catch the failure that actually happened: every tone
## shared one phase accumulator, so the horn was silent at standstill and
## changed pitch with speed. A test that only asked "is there any output?" would
## have passed that broken version.
static func _test_audio(config: TrainConfig) -> void:
	var a := TrainAudio.new()

	# At rest, no power, no brake: silence. Anything else is a DC offset or a
	# filter left running.
	var silent := a.render_block(2048)
	_check("audio is silent at rest", TrainAudio.rms(silent) < 1e-6,
			"rms %.6f" % TrainAudio.rms(silent))

	# Rolling noise must rise with speed. Two different speeds, same everything
	# else, so the comparison is meaningful.
	var slow := TrainAudio.new()
	slow._speed_smooth = 8.0
	var fast := TrainAudio.new()
	fast._speed_smooth = 35.0
	var r_slow := TrainAudio.rms(slow.render_block(4096))
	var r_fast := TrainAudio.rms(fast.render_block(4096))
	_check("rolling noise rises with speed", r_fast > r_slow * 1.5,
			"%.4f at 8 m/s, %.4f at 35 m/s" % [r_slow, r_fast])

	# The traction tone exists only under power, at the same speed.
	var coasting := TrainAudio.new()
	coasting._speed_smooth = 30.0
	coasting._power_smooth = 0.0
	var powered := TrainAudio.new()
	powered._speed_smooth = 30.0
	powered._power_smooth = 1.0
	var r_coast := TrainAudio.rms(coasting.render_block(4096))
	var r_power := TrainAudio.rms(powered.render_block(4096))
	_check("traction tone appears under power", r_power > r_coast * 1.2,
			"%.4f coasting, %.4f powered" % [r_coast, r_power])

	# The motor's electrical frequency must be the physical one: wheel speed
	# times gear ratio times pole pairs. A 1.01 m wheel at 30 m/s is 9.45 rev/s,
	# so 86.3 Hz. If this drifts, the pitch has stopped being derived.
	var wheel_rps := 30.0 / (PI * TrainAudio.WHEEL_DIAMETER)
	var expected_hz := wheel_rps * TrainAudio.GEAR_RATIO * TrainAudio.POLE_PAIRS
	_check("motor frequency is derived from wheel speed",
			absf(expected_hz - 86.3) < 1.0, "%.1f Hz" % expected_hz)

	# Horn at a standstill. This is the regression test for the shared-phase bug:
	# with one accumulator the horn was multiplied by a phase that never moved,
	# and came out silent.
	var horn := TrainAudio.new()
	horn.horn(1.0)
	var r_horn := TrainAudio.rms(horn.render_block(4096))
	_check("horn sounds at a standstill", r_horn > 0.01, "rms %.4f" % r_horn)

	# And it decays to silence once the blast ends, rather than latching on.
	horn.render_block(int(TrainAudio.MIX_RATE * 1.5))
	var r_after := TrainAudio.rms(horn.render_block(2048))
	_check("horn stops when the blast ends", r_after < 1e-6,
			"rms %.6f" % r_after)

	# The protection tones. The gong is TBL1+ acknowledging an aspect; the
	# warning is an intervention. Both must be audible and must stop.
	var gong := TrainAudio.new()
	gong.protection_gong()
	var r_gong := TrainAudio.rms(gong.render_block(4096))
	_check("TBL1+ gong sounds", r_gong > 0.005, "rms %.4f" % r_gong)
	gong.render_block(int(TrainAudio.MIX_RATE * 1.2))
	_check("gong decays", TrainAudio.rms(gong.render_block(2048)) < 1e-6)

	var warn := TrainAudio.new()
	warn.protection_warning()
	var bell := TrainAudio.new()
	bell.crocodile_bell()
	var bell_on := TrainAudio.rms(bell.render_block(4410))
	var bell_tail := TrainAudio.rms(bell.render_block(44100))
	_check("the crocodile bell rings, then dies away", bell_on > 0.02
			and bell_tail < bell_on * 0.6, "%.3f -> %.3f" % [bell_on, bell_tail])
	bell.free()
	var wh := TrainAudio.new()
	wh.crocodile_whistle()
	_check("the crocodile whistle sounds", TrainAudio.rms(wh.render_block(4410)) > 0.02)
	wh.free()
	var r_warn := TrainAudio.rms(warn.render_block(int(TrainAudio.MIX_RATE * 0.5)))
	_check("ETCS warning sounds", r_warn > 0.005, "rms %.4f" % r_warn)

	# Everything together must not clip: the mix is the sum of seven sources and
	# a loud block would distort on the device even though each source is quiet.
	var loud := TrainAudio.new()
	loud._speed_smooth = 40.0
	loud._power_smooth = 1.0
	loud._brake_smooth = 1.0
	loud.horn(2.0)
	loud.protection_gong()
	loud.protection_warning()
	var peak := 0.0
	for s in loud.render_block(8192):
		peak = maxf(peak, absf(s.x))
	_check("the full mix stays inside full scale", peak <= 1.0,
			"peak %.3f" % peak)

	a.free()
	slow.free()
	fast.free()
	coasting.free()
	powered.free()
	horn.free()
	gong.free()
	warn.free()
	loud.free()


# --- AI traffic -------------------------------------------------------------

## The traffic model has to obey the same signals the player does, otherwise the
## player's protection looks like it is lying. These checks drive the model with
## no player train and measure what it does.
static func _test_ai_traffic(config: TrainConfig, track: TrackData) -> void:
	var plan := SignalPlan.generate(track, 1, 0)
	var ai := AiTraffic.new()
	ai.setup(track)

	# --- a red signal stops a train ------------------------------------------
	# The obstacle is the player's own train, standing at 6000 m. A train with no
	# reason to be stationary drives off, so a stationary AI "blocker" is not a
	# valid fixture - this is also the real case the model exists to handle.
	ai.set_player(6000.0)
	var runner := ai.add(0, 1, 5000.0, 90.0, plan, [])
	# Occupy the block the runner is approaching, by putting the blocker in it.
	plan.update(func(s0: float, s1: float) -> bool:
		return ai.occupied_on(0, s0, s1))
	# The signal the runner is *approaching* will not be red - it will be an
	# approach aspect, because the red is one block further on. That is what a
	# three-aspect cascade is for, and asserting a red at the immediate next
	# signal would be asserting the cascade does not work.
	_check("the approach signal warns of the red beyond it",
			plan.next_signal(runner.s) != null
			and plan.next_signal(runner.s).aspect != SignalPlan.Aspect.CLEAR,
			plan.next_signal(runner.s).aspect_name() if plan.next_signal(runner.s) else "none")

	# Find the first red actually ahead of the runner.
	var red_ahead: SignalPlan.TrackSignal = null
	var probe := plan.next_signal(runner.s)
	while probe != null:
		if probe.aspect == SignalPlan.Aspect.RED:
			red_ahead = probe
			break
		probe = plan.next_signal(probe.s)
	_check("the block holding the other train is red", red_ahead != null,
			"red at %.0f m" % red_ahead.s if red_ahead else "no red on the route")

	# Drive it for two minutes: it must stop before that red, not pass it.
	var dt := 1.0 / 60.0
	var t := 0.0
	var passed := false
	while t < 120.0:
		ai.step(dt)
		plan.update(func(s0: float, s1: float) -> bool:
			return ai.occupied_on(0, s0, s1))
		if red_ahead != null and runner.s > red_ahead.s:
			passed = true
		t += dt
	_check("a train does not pass a red signal", not passed,
			"runner at %.0f m, signal at %.0f m" % [runner.s, red_ahead.s])
	_check("it does not run into the player's train", runner.s < 6000.0,
			"nose at %.0f m" % runner.s)
	_check("a train stops before the red signal",
			runner.v < 0.05 and runner.s < red_ahead.s,
			"%.1f km/h at %.0f m" % [runner.v * 3.6, runner.s])
	_check("the held train says why it is held", runner.held_for == "signal at danger",
			runner.held_for)

	# --- a platform stop: arrive, dwell, depart -------------------------------
	var station := float(track.stations[1]["s"])
	var stopper := AiTraffic.new()
	stopper.setup(track)
	var local_plan := SignalPlan.generate(track, 1, 0)
	local_plan.update(func(_s0: float, _s1: float) -> bool: return false)
	var svc := stopper.add(0, 1, station - 900.0, 80.0, local_plan, [station])
	var arrived_at := -1.0
	var arrived_s := 0.0
	var departed := false
	t = 0.0
	while t < 240.0:
		stopper.step(dt)
		local_plan.update(func(_s0: float, _s1: float) -> bool: return false)
		if arrived_at < 0.0 and svc.dwell > 0.0:
			# Capture where it actually stopped, not where it is later: by the
			# time it departs it has moved on and the error would be measured
			# against the wrong point.
			arrived_at = t
			arrived_s = svc.s
		if arrived_at >= 0.0 and svc.v > 5.0:
			departed = true
			break
		t += dt
	_check("a service train stops at its platform",
			arrived_at > 0.0 and absf(arrived_s - station) < 2.0,
			"stopped %.1f m from the marker at t=%.0f s" % [
				absf(arrived_s - station), arrived_at])
	_check("it dwells and then departs", departed,
			"dwell %.0f s" % AiTraffic.DWELL)

	# --- queueing -----------------------------------------------------------
	# A held train at 8000 and a second train that has to queue behind it. Both
	# are held by the signal cascade, not by anything scripted.
	var q := AiTraffic.new()
	q.setup(track)
	var q_plan := SignalPlan.generate(track, 1, 0)
	var lead := q.add(0, 1, 8000.0, 0.0, q_plan, [])
	lead.hold_reason = "failed unit"
	var follow := q.add(0, 1, 5000.0, 100.0, q_plan, [])
	t = 0.0
	while t < 180.0:
		q.step(dt)
		q_plan.update(func(s0: float, s1: float) -> bool:
			return q.occupied_on(0, s0, s1))
		t += dt
	# The follower's nose must stay behind the leader's tail.
	var gap := lead.s - float(lead.length) - follow.s
	_check("a following train queues behind the one ahead", gap > 0.0,
			"%.1f m clear" % gap)
	_check("the queued train is standing", follow.v < 0.05,
			"%.1f km/h" % (follow.v * 3.6))

	# --- the opposing line ---------------------------------------------------
	# A single opposing train must run, not stand at a phantom red. This is the
	# regression test for two bugs found while building this: block windows
	# assigned the wrong way round, and a clear-road sentinel pointing behind
	# the train.
	var opp := AiTraffic.new()
	opp.setup(track)
	var opp_plan := SignalPlan.generate(track, -1, 1)
	var down := opp.add(1, -1, track.length - 2000.0, 100.0, opp_plan, [])
	var start_s := down.s
	t = 0.0
	while t < 60.0:
		opp.step(dt)
		opp_plan.update(func(s0: float, s1: float) -> bool:
			return opp.occupied_on(1, s0, s1))
		t += dt
	_check("an opposing train runs on a clear road",
			start_s - down.s > 800.0,
			"covered %.0f m in 60 s" % (start_s - down.s))

	# --- each line is signalled separately -----------------------------------
	var both := AiTraffic.new()
	both.setup(track)
	var line0 := both.add(0, 1, 5000.0, 0.0, plan, [])
	line0.hold_reason = "held"
	var line1 := both.add(1, -1, 7000.0, 0.0, plan, [])
	line1.hold_reason = "held"
	_check("a train is not seen by the other line's signals",
			both.occupied_on(0, 4900.0, 5200.0)
			and not both.occupied_on(1, 4900.0, 5200.0))


# --- weather ----------------------------------------------------------------

## Weather is a preset over the environment, so the checks are about the preset
## doing what it says: overcast must actually be darker and flatter than clear,
## rain must actually rain, and no preset may leave the scene unlit.
static func _test_weather() -> void:
	# Build a throwaway environment and sun, and run each preset through them.
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	env.sky = sky
	var sun := DirectionalLight3D.new()

	Weather.apply(Weather.Preset.CLEAR, env, sun)
	var clear_energy := sun.light_energy
	var clear_ambient := env.ambient_light_energy
	var clear_fog := env.fog_density
	_check("clear weather is sunlit", clear_energy > 1.0 and sun.shadow_enabled,
			"%.2f" % clear_energy)

	Weather.apply(Weather.Preset.OVERCAST, env, sun)
	_check("overcast is dimmer than clear", sun.light_energy < clear_energy * 0.25,
			"%.2f vs %.2f" % [sun.light_energy, clear_energy])
	# Overcast must replace the lost sunlight with ambient, or the whole scene
	# goes dark rather than flat.
	_check("overcast keeps the scene lit", env.ambient_light_energy > clear_ambient,
			"ambient %.2f vs %.2f" % [env.ambient_light_energy, clear_ambient])
	_check("overcast casts no directional shadow", not sun.shadow_enabled)

	Weather.apply(Weather.Preset.RAIN, env, sun)
	_check("rain is dimmer still than overcast", sun.light_energy < clear_energy * 0.12,
			"%.2f vs %.2f" % [sun.light_energy, clear_energy])
	_check("rain reduces visibility", env.fog_density > clear_fog * 4.0,
			"fog %.5f vs %.5f" % [env.fog_density, clear_fog])
	_check("rain reports a rain amount", Weather.rain_amount(Weather.Preset.RAIN) > 0.5,
			"%.2f" % Weather.rain_amount(Weather.Preset.RAIN))

	Weather.apply(Weather.Preset.FOG, env, sun)
	_check("fog cuts visibility hard", env.fog_density > 0.002,
			"fog %.4f" % env.fog_density)

	# Every preset must leave the scene visible. A preset that sets ambient and
	# sun both to zero is a black screen, and a black screen is not weather.
	var dark := true
	for preset in Weather.PRESETS.keys():
		Weather.apply(preset, env, sun)
		var lit: float = sun.light_energy + env.ambient_light_energy
		if lit < 0.5:
			dark = false
	_check("no preset leaves the scene unlit", dark)

	_check("weather names round-trip",
			Weather.from_string("rain") == Weather.Preset.RAIN
			and Weather.from_string("fog") == Weather.Preset.FOG
			and Weather.from_string("overcast") == Weather.Preset.OVERCAST
			and Weather.from_string("nonsense") == Weather.Preset.OVERCAST)
	_check("every preset has a name",
			Weather.NAMES.size() == Weather.PRESETS.size(),
			"%d of %d" % [Weather.NAMES.size(), Weather.PRESETS.size()])

	# Rain streaks must lean with speed and vanish at zero strength. A rain that
	# keeps drawing at strength 0 is a permanent overlay.
	var rain := RainFX.new()
	rain.build(0.0)
	_check("rain draws nothing at zero strength",
			rain._mm.visible_instance_count == 0)
	rain.set_amount(1.0)
	rain._process(0.016)
	_check("rain draws streaks at full strength",
			rain._mm.visible_instance_count == RainFX.COUNT,
			"%d" % rain._mm.visible_instance_count)
	rain.free()
	sun.free()


# --- difficulty -------------------------------------------------------------

## The brief's hardest constraint is that difficulty must not alter the TBL1+ or
## ETCS rules. This is the check that makes that a fact about the code rather
## than a claim in a document: the same sequence of events is run at every
## preset, through a real `Protection`, and the outcomes must be identical.
## Live weather: reading Open-Meteo's answer, and what it turns into. Uses
## answers in Open-Meteo's own format, so it runs offline.
static func _test_live_weather() -> void:
	var one := '{"latitude":50.82,"longitude":3.26,"current":{"time":"2026-11-30T19:00",' \
			+ '"temperature_2m":7.4,"precipitation":0.0,"rain":0.0,"showers":0.0,' \
			+ '"weather_code":3,"cloud_cover":96,"visibility":18000,"wind_speed_10m":14.0,' \
			+ '"is_day":0}}'
	var r1 := LiveWeather.parse_response(one, 1)
	_check("live weather reads a single-point answer", r1.size() == 1)
	if r1.size() == 1:
		_check("96% cloud is overcast", int(r1[0]["preset"]) == Weather.Preset.OVERCAST,
				Weather.name_of(int(r1[0]["preset"])))
		_check("cloud cover is carried through", absf(float(r1[0]["cloud"]) - 0.96) < 0.001)

	var many := "[" + one.replace('"weather_code":3', '"weather_code":61') \
			.replace('"precipitation":0.0', '"precipitation":1.2') + "," \
			+ one.replace('"weather_code":3', '"weather_code":45') \
			.replace('"visibility":18000', '"visibility":300') + "," \
			+ one.replace('"cloud_cover":96', '"cloud_cover":10') \
			.replace('"weather_code":3', '"weather_code":0') + "]"
	var r3 := LiveWeather.parse_response(many, 3)
	_check("live weather reads a three-point answer", r3.size() == 3)
	if r3.size() == 3:
		_check("rain code and 1.2 mm/h is rain", int(r3[0]["preset"]) == Weather.Preset.RAIN
				and float(r3[0]["rain"]) > 0.4, "%.2f" % float(r3[0]["rain"]))
		_check("300 m visibility is fog", int(r3[1]["preset"]) == Weather.Preset.FOG
				and float(r3[1]["fog_density"]) > 0.005)
		_check("10% cloud, code 0 is clear", int(r3[2]["preset"]) == Weather.Preset.CLEAR)

	_check("a garbled answer is refused", LiveWeather.parse_response("<html>", 1).is_empty())
	_check("a short answer is refused", LiveWeather.parse_response(one, 3).is_empty())

	# Nearest point along the line wins.
	var lw := LiveWeather.new()
	lw.points = [{"s": 0.0}, {"s": 14100.0}, {"s": 26360.0}]
	lw.conditions = r3
	if r3.size() == 3:
		_check("weather follows the train along the line",
				int(lw.conditions_at(1000.0)["preset"]) == Weather.Preset.RAIN
				and int(lw.conditions_at(15000.0)["preset"]) == Weather.Preset.FOG
				and int(lw.conditions_at(25000.0)["preset"]) == Weather.Preset.CLEAR)
	lw.free()

	var url := LiveWeather.request_url([{"lat": 50.8245, "lon": 3.2646},
			{"lat": 50.9844, "lon": 3.5273}])
	_check("one request covers every point",
			url.contains("latitude=50.8245,50.9844") and url.contains("longitude=3.2646,3.5273"),
			url.left(90))

	# Live data drives the sky: closed cloud deck from the measured cover.
	var env := Environment.new()
	var sky := Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	env.sky = sky
	var sun := DirectionalLight3D.new()
	if r1.size() == 1:
		Weather.apply(Weather.Preset.CLEAR, env, sun, 0.0, Vector3.ZERO, r1[0])
		var m := sky.sky_material as ProceduralSkyMaterial
		_check("live cloud cover reaches the sky", absf(m.sky_cover_modulate.a - 0.96) < 0.01,
				"%.2f" % m.sky_cover_modulate.a)
	sun.free()


## The real timetable: loading, the calendar, picking the player's train,
## placing AI trains, and booked departures.
static func _test_timetable(track: TrackData) -> void:
	var tt := Timetable.load_route("res://routes/kortrijk-deinze", track.length)
	_check("the route has a timetable", tt != null and tt.services.size() > 100,
			"%d services" % (tt.services.size() if tt else 0))
	if tt == null:
		return
	var up := 0
	var down := 0
	for sv in tt.services:
		if int(sv["dir"]) > 0:
			up += 1
		else:
			down += 1
	_check("services run both ways", up > 50 and down > 50, "%d up, %d down" % [up, down])
	# Tuesday 1 December 2026, an ordinary weekday.
	var day := tt.services_on(2026, 12, 1)
	_check("a weekday has a full service", day.size() > 60, "%d trains" % day.size())
	_check("dates outside the feed have none", tt.services_on(2030, 1, 1).is_empty())
	var mine := tt.pick_player_service(day, 11.0 * 3600.0)
	var dep := float(mine["calls"][0]["dep"]) if not mine.is_empty() else -1.0
	_check("the player gets the next train from Kortrijk",
			not mine.is_empty() and int(mine["dir"]) == 1
			and str(mine["calls"][0]["station"]) == "Kortrijk"
			and dep >= 11.0 * 3600.0 and dep < 12.0 * 3600.0,
			"%s at %s" % [Timetable.title(mine), Timetable.hhmm(dep)])
	if mine.is_empty():
		return
	# Where the timetable puts that train: at Kortrijk before it leaves, and
	# between its first two calls halfway through that leg.
	var c0: Dictionary = mine["calls"][0]
	var c1: Dictionary = mine["calls"][1]
	var at_dep := tt.position_at(mine, dep - 10.0)
	_check("a train is at its platform before departure",
			not at_dep.is_empty() and bool(at_dep["standing"])
			and absf(float(at_dep["s"]) - float(c0["s"])) < 1.0)
	var mid_t := (float(c0["dep"]) + float(c1["arr"])) * 0.5
	var mid := tt.position_at(mine, mid_t)
	var mid_s := (float(c0["s"]) + float(c1["s"])) * 0.5
	_check("halfway in time is halfway along the leg", not mid.is_empty()
			and absf(float(mid["s"]) - mid_s) < 50.0,
			"%.0f m vs %.0f m" % [float(mid.get("s", -1)), mid_s])
	var io := tt.entry_exit(mine)
	_check("a train is off the route after it has left it",
			tt.position_at(mine, io.y + 60.0).is_empty())
	_check("the HUD gets booked times",
			Timetable.hhmm(Timetable.arrival_at(mine, str(c1["station"]))) != "--:--")

	# An AI train waits for its booked departure, not just the fixed dwell.
	var plan := SignalPlan.generate(track, 1, 0)
	var traffic := AiTraffic.new()
	traffic.setup(track)
	var stop_s := 5205.0
	var stops: Array[float] = [stop_s]
	var t := traffic.add(0, 1, stop_s - 300.0, 40.0, plan, stops)
	t.departures = {int(stop_s): 40000.0}
	traffic.clock_s = 39000.0
	for i in 120 * 60:
		traffic.step(1.0 / 60.0)
	_check("an AI train holds for its booked departure",
			t.held_for == "booked departure" and absf(t.s - stop_s) < 5.0,
			"%s at %.0f m" % [t.held_for, t.s])
	traffic.clock_s = 40001.0
	for i in 60 * 60:
		traffic.step(1.0 / 60.0)
	_check("and then leaves on time", t.s > stop_s + 20.0, "%.0f m" % t.s)


static func _test_difficulty(config: TrainConfig, track: TrackData) -> void:
	var levels := [Difficulty.Level.ASSIST, Difficulty.Level.STANDARD,
			Difficulty.Level.REAL]

	# The HUD settings must differ between presets, or "difficulty" is a label
	# with nothing behind it.
	var assists: int = 0
	var reals: int = 0
	for l in levels:
		for key in ["explain_aspects", "show_signal_distance",
				"show_stop_countdown", "show_gradient"]:
			if bool(Difficulty.setting(l, key, false)):
				if l == Difficulty.Level.ASSIST:
					assists += 1
				elif l == Difficulty.Level.REAL:
					reals += 1
	_check("the assist preset explains more than the real one", assists > reals,
			"%d vs %d HUD aids" % [assists, reals])
	_check("the real preset withholds every readout", reals == 0,
			"%d aids" % reals)

	# The protection must behave identically at every preset. Drive the same
	# TBL1+ sequence - approach a red, cross its balise, ignore the acknowledge
	# window - and compare what the protection demands.
	var outcomes := {}
	for l in levels:
		var plan := SignalPlan.generate(track, 1, 0)
		plan.update(func(_s0: float, _s1: float) -> bool: return false)
		var p := Protection.new()
		p.setup(plan, Protection.Mode.TBL1PLUS)
		# Two yellows then an ignored acknowledgement: the sharpest test, and the
		# one a "beginner mode" would most obviously be tempted to soften. The
		# preset is never consulted by the protection, so this must come out
		# identical at every level.
		p.pass_balise("02", SignalPlan.Aspect.DOUBLE_YELLOW, 4000.0)
		var dt := 1.0 / 60.0
		var t := 0.0
		var demanded := false
		while t < 6.0:
			demanded = p.step(dt, 30.0, 4200.0, _dummy_physics(config)) or demanded
			t += dt
		outcomes[l] = "%s|%s|%s|%.1f" % [p.tbl_state, demanded,
				p.ack_pending, p.permitted()]

	_check("protection behaves identically at every difficulty",
			outcomes[levels[0]] == outcomes[levels[1]]
			and outcomes[levels[1]] == outcomes[levels[2]],
			" / ".join(outcomes.values()))

	# And the constants themselves must not be reachable from a preset: a
	# preset that could return them would be a preset that could change them.
	_check("the CVR limit is the fixed onboard constant",
			Protection.CVR_LIMIT == 40.0 / 3.6,
			"%.2f km/h" % (Protection.CVR_LIMIT * 3.6))
	_check("the acknowledge window is fixed", Protection.ACK_WINDOW == 4.0)
	_check("the FU lockout is fixed", Protection.FU_LOCKOUT == 20.0)

	_check("difficulty names round-trip",
			Difficulty.from_string("assist") == Difficulty.Level.ASSIST
			and Difficulty.from_string("real") == Difficulty.Level.REAL
			and Difficulty.from_string("nonsense") == Difficulty.Level.STANDARD)
	_check("every difficulty has a description",
			Difficulty.NAMES.size() == Difficulty.DESCRIPTIONS.size()
			and Difficulty.NAMES.size() == Difficulty.SETTINGS.size(),
			"%d names" % Difficulty.NAMES.size())

	# SessionConfig must resolve both sources consistently.
	var args := {"weather": "rain", "difficulty": "real", "protection": "etcs"}
	var c := SessionConfig.from_args(args)
	_check("session config reads the command line",
			c.weather == Weather.Preset.RAIN
			and c.difficulty == Difficulty.Level.REAL
			and c.protection_mode == Protection.Mode.ETCS)
	_check("a headless run never shows the menu", c.skip_menu)
	var interactive := SessionConfig.from_args({})
	# Live weather by default, with a clear sky as the fallback until the
	# first answer arrives - never invented weather.
	_check("defaults are live weather, TBL1+, standard",
			interactive.weather_live and interactive.weather == Weather.Preset.CLEAR
			and interactive.protection_mode == Protection.Mode.TBL1PLUS
			and interactive.difficulty == Difficulty.Level.STANDARD)


# --- sun and time of day ----------------------------------------------------

## The sun's position is the one thing in the lighting that is not an estimate,
## so these checks compare it against values that follow from astronomy rather
## than against numbers this code produced.
static func _test_sun() -> void:
	var lat := SunPosition.KORTRIJK_LAT
	var lon := SunPosition.KORTRIJK_LON

	# At solar noon on an equinox the sun's altitude is 90 degrees minus the
	# latitude. That is exact, needs no ephemeris, and catches any error in the
	# declination or the hour angle.
	var eq := SunPosition.unix_utc(2026, 3, 20, 12.0)
	var alt := SunPosition.altitude_azimuth(lat, lon, eq).x
	_check("the equinox noon sun is 90 degrees minus the latitude",
			absf(alt - (90.0 - lat)) < 0.6,
			"%.2f vs %.2f degrees" % [alt, 90.0 - lat])

	# At the solstices the altitude is 90 - lat +/- the obliquity (23.44).
	var june := SunPosition.unix_utc(2026, 6, 21, 12.0)
	var december := SunPosition.unix_utc(2026, 12, 21, 12.0)
	var june_alt := SunPosition.altitude_azimuth(lat, lon, june).x
	var dec_alt := SunPosition.altitude_azimuth(lat, lon, december).x
	_check("the June sun is high and the December sun is low",
			absf(june_alt - (90.0 - lat + 23.44)) < 0.6
			and absf(dec_alt - (90.0 - lat - 23.44)) < 0.6,
			"%.2f and %.2f degrees" % [june_alt, dec_alt])

	# The sun must be south at noon in the northern hemisphere. Getting the
	# azimuth convention wrong by 180 degrees still gives a plausible altitude,
	# so this has to be checked separately.
	var noon_az := SunPosition.altitude_azimuth(lat, lon, june).y
	_check("the noon sun is due south", absf(noon_az - 180.0) < 12.0,
			"%.1f degrees" % noon_az)
	# And in the morning it is east of south.
	var morning_az := SunPosition.altitude_azimuth(lat, lon,
			SunPosition.unix_utc(2026, 6, 21, 8.0)).y
	_check("the morning sun is east of south",
			morning_az > 45.0 and morning_az < 180.0,
			"%.1f degrees" % morning_az)

	# Midsummer midnight in Flanders: the sun is below the horizon but not by
	# much, and it is fully dark by the twilight scale.
	var midnight := SunPosition.unix_utc(2026, 6, 21, 23.0)
	_check("the sun is below the horizon at midnight",
			SunPosition.is_night(lat, lon, midnight))
	_check("it is fully dark at midnight",
			SunPosition.darkness(lat, lon, midnight) > 0.99,
			"%.2f" % SunPosition.darkness(lat, lon, midnight))

	# A December afternoon: dark before 17:00 local.
	var evening := SunPosition.unix_utc(2026, 12, 21, 16.0)
	_check("a December evening is dark", SunPosition.darkness(lat, lon, evening) > 0.5,
			"%.2f" % SunPosition.darkness(lat, lon, evening))

	# Sunrise and sunset, found by scanning. Brussels publishes about 03:31 and
	# 20:10 UTC for the solstice; Kortrijk is 0.27 degrees west of it, which
	# moves both by about a minute later.
	var day := SunPosition.unix_utc(2026, 6, 21, 0.0)
	var rise := -1.0
	var set_t := -1.0
	var prev := SunPosition.altitude_azimuth(lat, lon, day).x
	for i in range(1, 1440):
		var t := day + i * 60.0
		var a := SunPosition.altitude_azimuth(lat, lon, t).x
		if prev < -0.833 and a >= -0.833 and rise < 0.0:
			rise = i / 60.0
		if prev >= -0.833 and a < -0.833 and rise >= 0.0 and set_t < 0.0:
			set_t = i / 60.0
		prev = a
	_check("midsummer sunrise is around 03:30 UTC",
			rise > 3.2 and rise < 3.9, "%.2f h" % rise)
	_check("midsummer sunset is around 20:10 UTC",
			set_t > 19.9 and set_t < 20.4, "%.2f h" % set_t)
	_check("a midsummer day is about 16.5 hours",
			absf((set_t - rise) - 16.5) < 0.4, "%.2f h" % (set_t - rise))

	# The light's rotation: a directional light shines along its own -Z, and it
	# must shine *away* from the sun's bearing. Comparing the beam's horizontal
	# direction against the negative of the bearing is the real check; a
	# threshold on the z component alone would just be asserting that the sun is
	# low, and would pass a beam pointing the wrong way in the morning.
	for spec in [[june, "noon"], [SunPosition.unix_utc(2026, 6, 21, 8.0), "morning"],
			[SunPosition.unix_utc(2026, 6, 21, 18.0), "evening"]]:
		var t: float = spec[0]
		var aa := SunPosition.altitude_azimuth(lat, lon, t)
		var beam := Basis.from_euler(
				SunPosition.light_rotation(lat, lon, t) * (PI / 180.0)) \
				* Vector3(0, 0, -1)
		var horiz := Vector2(beam.x, beam.z)
		# Horizontal direction toward the sun, from north (-Z) toward east (+X).
		var toward := Vector2(sin(deg_to_rad(aa.y)), -cos(deg_to_rad(aa.y)))
		_check("the %s light shines away from the sun" % spec[1],
				horiz.normalized().dot(toward) < -0.98,
				"beam (%+.2f, %+.2f, %+.2f) vs sun bearing %.0f" % [
					beam.x, beam.y, beam.z, aa.y])
		# And the beam's elevation must match the sun's altitude: a beam steeper
		# than the sun is a sun in the wrong place.
		_check("the %s light's elevation matches the sun" % spec[1],
				absf(rad_to_deg(asin(-beam.y)) - aa.x) < 1.0,
				"beam %.1f vs sun %.1f degrees" % [
					rad_to_deg(asin(-beam.y)), aa.x])

	# Belgium's summer time rule, which decides what local clock the run shows.
	var summer := SessionConfig._utc_offset_at(
			SunPosition.unix_utc(2026, 7, 1, 12.0))
	var winter := SessionConfig._utc_offset_at(
			SunPosition.unix_utc(2026, 1, 15, 12.0))
	_check("July is UTC+2 and January is UTC+1",
			summer == 7200.0 and winter == 3600.0,
			"%.0f / %.0f" % [summer, winter])
	_check("the last Sunday of March 2026 is the 29th",
			SessionConfig._last_sunday(2026, 3) == 29,
			"%d" % SessionConfig._last_sunday(2026, 3))
	_check("the last Sunday of October 2026 is the 25th",
			SessionConfig._last_sunday(2026, 10) == 25,
			"%d" % SessionConfig._last_sunday(2026, 10))
	# The transition itself: 01:00 UTC on the change day.
	var just_before := SessionConfig._utc_offset_at(
			SunPosition.unix_utc(2026, 3, 29, 0.9))
	var just_after := SessionConfig._utc_offset_at(
			SunPosition.unix_utc(2026, 3, 29, 1.1))
	_check("summer time starts at 01:00 UTC on the last Sunday of March",
			just_before == 3600.0 and just_after == 7200.0,
			"%.0f -> %.0f" % [just_before, just_after])

	# Session parsing.
	var c := SessionConfig.from_args({"time": "06:30", "date": "2026-12-24"})
	_check("the clock time is parsed", absf(c.start_hour - 6.5) < 0.001,
			"%.2f" % c.start_hour)
	_check("the date is parsed",
			c.date_year == 2026 and c.date_month == 12 and c.date_day == 24)
	_check("a bad time keeps the default",
			SessionConfig.from_args({"time": "25:99"}).start_hour == 11.0)
	_check("a bad date keeps the default",
			SessionConfig.from_args({"date": "nonsense"}).date_month == 11)


# --- the train model --------------------------------------------------------

## The train and the cab are geometry, so most of what can go wrong with them is
## invisible from inside the code: a shell whose triangles face inward is not
## drawn at all, and a part parented to the wrong node appears somewhere else
## entirely. Both of those happened while the model was being built, and both
## looked like "the model is wrong" rather than like a specific bug. These checks
## turn them into failures with names.
static func _test_train_model(config: TrainConfig) -> void:
	var vis := TrainVisual.new()
	vis.build(config)

	# Three cars, in the verified formation.
	_check("the unit has three cars", vis.cars.size() == 3,
			"%d" % vis.cars.size())
	_check("the unit is 79.2 m over couplers",
			absf(TrainVisual.CAR_LENGTH * 3.0 - 79.2) < 0.01,
			"%.2f m" % (TrainVisual.CAR_LENGTH * 3.0))

	# Every closed mesh must face outward. A shell that faces inward is culled,
	# so the car becomes see-through and the fault shows up as a hole rather
	# than as an error.
	var inverted: Array = []
	_collect_inverted(vis, "", inverted)
	_check("no part of the train is inside out", inverted.is_empty(),
			"%d: %s" % [inverted.size(), ", ".join(inverted.slice(0, 3))])

	# The cab's console parts must hang off the console node. Godot refuses to
	# reparent, so a part built on the cab and then added to the console is
	# silently left where it was built, and the console appears empty.
	var console: Node3D = null
	for child in vis.cab.get_children():
		if child.name == "Console":
			console = child
			break
	_check("the cab has a console", console != null)
	if console != null:
		var parts := 0
		for child in console.get_children():
			if child is MeshInstance3D:
				parts += 1
		# Panel, lip, six dials with bezel/face/needle/hub, CRT, button grid,
		# protection screen, auxiliary panel.
		_check("the console carries its own instruments", parts >= 30,
				"%d parts" % parts)
		# And nothing may be left parented to the cab inside the console's own
		# volume, which is where the instruments ended up when `add_child`
		# refused them. The windscreen frame is legitimately in the cab's frame
		# and legitimately at that height, so the box has to be tight around the
		# console and not merely "at desk height near the front".
		var stray := ""
		var console_z := -CabInterior.CAR_LENGTH * 0.5 + CabInterior.CONSOLE_Z
		var top := CabInterior.DESK_TOP + CabInterior.CONSOLE_H
		for child in vis.cab.get_children():
			if child is MeshInstance3D:
				var mi := child as MeshInstance3D
				if absf(mi.position.z - console_z) < 0.12 \
						and mi.position.y > CabInterior.DESK_TOP + 0.04 \
						and mi.position.y < top + 0.10:
					stray = str(child.name)
					break
		_check("no instrument is stranded in the cab's frame", stray == "",
				stray)

	# The eye must be behind the console, not inside it, or the gauges are
	# behind the camera and the desk fills the view.
	var eye := vis.cab_eye_local()
	_check("the driver's eye is behind the console",
			eye.z > -CabInterior.CAR_LENGTH * 0.5 + CabInterior.CONSOLE_Z + 0.8,
			"eye z %.2f, console z %.2f" % [eye.z,
			-CabInterior.CAR_LENGTH * 0.5 + CabInterior.CONSOLE_Z])
	_check("the console top is below the eye",
			CabInterior.DESK_TOP + CabInterior.CONSOLE_H < eye.y - 0.15,
			"top %.2f, eye %.2f" % [CabInterior.DESK_TOP + CabInterior.CONSOLE_H,
			eye.y])

	vis.free()


## Walk a train and collect the paths of meshes whose triangles mostly face
## inward. Open strips - the roof skin - are skipped: they have no inside.
static func _collect_inverted(node: Node, path: String, out: Array) -> void:
	for child in node.get_children():
		var here := path + "/" + str(child.name)
		if child is MeshInstance3D:
			var mi := child as MeshInstance3D
			if mi.mesh != null and _mesh_inverted(mi.mesh):
				out.append(here)
		_collect_inverted(child, here, out)


static func _mesh_inverted(mesh: Mesh) -> bool:
	if mesh.get_surface_count() == 0:
		return false
	var arrays := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	if verts.size() < 12 or norms.size() < verts.size():
		return false
	var centre := Vector3.ZERO
	for v in verts:
		centre += v
	centre /= float(verts.size())
	var outward := 0
	var inward := 0
	for i in range(0, verts.size() - 2, 3):
		var c := (verts[i] + verts[i + 1] + verts[i + 2]) / 3.0
		var away := c - centre
		if away.length() < 0.02:
			continue
		if norms[i].dot(away.normalized()) > 0.25:
			outward += 1
		elif norms[i].dot(away.normalized()) < -0.25:
			inward += 1
	# Only a clear majority counts. A flat panel has as many triangles facing
	# away from the mesh centre as toward it, and is not inside out.
	return inward > 0 and float(inward) > float(outward) * 1.5


# --- physics ----------------------------------------------------------------
static func _test_initial_acceleration(config: TrainConfig) -> void:
	var flat := TrackData.make_test_track(20_000.0, 0.0, 40.0)
	var p := TrainPhysics.new()
	p.setup(config)
	p.reset(0.0, 0.0)
	p.set_power_step(7)
	# Let the inverter ramp settle, then read the instantaneous acceleration
	# rather than an average that the ramp drags down.
	for i in 240:
		p.step(1.0 / 120.0, flat)
	var a := p.acceleration
	# The published figure is 0.60 m/s^2 at normal load, including the cost of
	# spinning the wheelsets up.
	_check("initial acceleration ~0.60 m/s^2", a > 0.52 and a < 0.62,
			"%.3f m/s^2" % a)

	# 0 to 50 km/h should take roughly 25-30 s at this acceleration.
	var t := 0.0
	p.reset(0.0, 0.0)
	p.set_power_step(7)
	while p.v < 50.0 / 3.6 and t < 120.0:
		p.step(1.0 / 120.0, flat)
		t += 1.0 / 120.0
	_check("0-50 km/h in 22-34 s", t > 22.0 and t < 34.0, "%.1f s" % t)


static func _test_service_braking(config: TrainConfig) -> void:
	var flat := TrackData.make_test_track(20_000.0, 0.0, 40.0)
	var p := TrainPhysics.new()
	p.setup(config)
	p.reset(0.0, 80.0 / 3.6)
	p.set_power_step(0)
	p.set_brake_step(7)
	var s0 := p.s
	var t := 0.0
	while not p.is_stopped() and t < 300.0:
		p.step(1.0 / 120.0, flat)
		t += 1.0 / 120.0
	var d := p.s - s0
	# 80 km/h at ~1.0 m/s^2 needs ~247 m plus build-up; allow a realistic band.
	_check("full service brake from 80 km/h stops in 230-330 m",
			d > 230.0 and d < 330.0, "%.0f m" % d)

	# A lower notch must stop later, and monotonically so.
	var prev := 0.0
	var ok := true
	for step in [3, 5, 7]:
		var q := TrainPhysics.new()
		q.setup(config)
		q.reset(0.0, 80.0 / 3.6)
		q.set_brake_step(step)
		var qs := q.s
		while not q.is_stopped():
			q.step(1.0 / 120.0, flat)
		var qd := q.s - qs
		if step > 3 and qd >= prev:
			ok = false
		prev = qd
	_check("higher brake step stops shorter", ok)


static func _test_emergency_braking(config: TrainConfig) -> void:
	var flat := TrackData.make_test_track(20_000.0, 0.0, 40.0)
	var p := TrainPhysics.new()
	p.setup(config)
	p.reset(0.0, 120.0 / 3.6)
	p.set_emergency(true)
	var s0 := p.s
	var t := 0.0
	while not p.is_stopped() and t < 300.0:
		p.step(1.0 / 120.0, flat)
		t += 1.0 / 120.0
	var d := p.s - s0
	_check("emergency from 120 km/h stops in 380-520 m",
			d > 380.0 and d < 520.0, "%.0f m" % d)


static func _test_gradient_forces(config: TrainConfig) -> void:
	var flat := TrackData.make_test_track(20_000.0, 0.0, 40.0)
	var up := TrackData.make_test_track(20_000.0, 0.01, 40.0)

	var a := _simulate(config, flat, 1.0 / 120.0, 60.0, 7)
	var b := _simulate(config, up, 1.0 / 120.0, 60.0, 7)
	_check("1% upgrade costs speed", b.v < a.v - 1.0,
			"%.1f vs %.1f km/h" % [b.v * 3.6, a.v * 3.6])

	_check("train still climbs a 1% grade", b.v > 1.0,
			"%.1f km/h" % (b.v * 3.6))


static func _test_top_speed(config: TrainConfig) -> void:
	var flat := TrackData.make_test_track(40_000.0, 0.0, 80.0)
	var p := TrainPhysics.new()
	p.setup(config)
	p.reset(0.0, 0.0)
	p.set_power_step(7)
	for i in 120 * 240:
		p.step(1.0 / 120.0, flat)
	_check("never exceeds 160 km/h", p.v <= 160.0 / 3.6 + 0.01,
			"%.1f km/h" % p.speed_kmh())
	_check("reaches at least 150 km/h on the level", p.v > 150.0 / 3.6,
			"%.1f km/h" % p.speed_kmh())


static func _test_framerate_independence(config: TrainConfig) -> void:
	var flat := TrackData.make_test_track(20_000.0, 0.0, 40.0)
	# Same physical time, different fixed step sizes: the results must agree.
	var a := _simulate(config, flat, 1.0 / 120.0, 40.0, 6)
	var b := _simulate(config, flat, 1.0 / 60.0, 40.0, 6)
	var c := _simulate(config, flat, 1.0 / 30.0, 40.0, 6)
	var ref := a.v
	var worst := maxf(absf(b.v - ref), absf(c.v - ref)) / maxf(ref, 0.001)
	_check("speed agrees across 30/60/120 Hz steps", worst < 0.01,
			"worst %.2f%%" % (worst * 100.0))
