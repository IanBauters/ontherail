class_name AiTraffic
extends RefCounted
## Other trains on the line, driven by the signals rather than by a timetable.
##
## Why signal-driven and not scripted
## ----------------------------------
## A scripted AI train - one that runs a fixed speed curve - is what makes a
## simulator feel fake: it passes a red signal, it drives through the train in
## front, and the player's own protection then looks like it is lying. Here the
## AI has no schedule of its own. It reads the same `SignalPlan` the player's
## protection reads, takes its movement authority from the aspect of the next
## signal, and stops at it. Everything that then happens - queueing behind a
## slower train, being held at a junction, the player getting a red because an
## AI train is in the block - is a consequence of the signalling, exactly as on
## the railway.
##
## The one thing the AI does that the player does not is stop at stations, since
## a service train calls at every platform. That is a timetable fact (the stop
## pattern is the real IC/stop-train pattern for the corridor), not a signal.
##
## Performance
## -----------
## The driving model is deliberately coarse: a target speed, a bounded
## acceleration and a bounded deceleration, stepped at the same fixed rate as
## the player. It is not a second copy of `TrainPhysics`, because an AI train
## never needs to be driven precisely - it needs to be *predictable* and to
## respect the same constraints. Full physics for six trains would be a real
## cost on a phone for no visible gain.

## Acceleration and deceleration the AI uses, m/s^2. The service braking rate is
## the MS96's own (1.0 m/s^2, ESTIMATED); acceleration is a little below the
## unit's 0.60 so a departing AI train does not out-accelerate the player's.
const ACCEL := 0.52
const DECEL := 0.95
## How far ahead the AI looks for a reason to slow, metres. Long enough to stop
## from line speed at DECEL with margin.
const LOOKAHEAD := 2500.0
## Dwell at a platform, seconds. The real turnaround/dwell varies by service;
## 25 s is a typical booked dwell and is flagged ESTIMATED.
const DWELL := 25.0
## Stop this far before the signal, so the train is visibly *at* it rather than
## overlapping it.
const SIGNAL_STANDOFF := 18.0
## A train is "in the platform" within this distance of the stop marker.
const ARRIVAL_RADIUS := 1.2
## Slowest speed a train will approach a stop at. Without a floor the braking
## curve to a stop is asymptotic: the target speed falls towards zero as the
## distance falls towards zero, so the train creeps and never arrives. This is
## the same reason a real driver releases the brake and lets the train roll in.
const CREEP := 0.9


class Train extends RefCounted:
	var id := 0
	var track := 0            ## 0 the driving track, 1 the adjacent one
	var dir := 1              ## +1 with increasing chainage, -1 against
	var s := 0.0              ## nose position, chainage
	var v := 0.0              ## m/s, always positive
	var length := 79.2        ## MS96, three cars
	var plan: SignalPlan
	var stops: Array[float] = []      ## chainages of platform stops not yet made
	var dwell := 0.0
	var held_for := ""        ## why it is standing, for the debug view
	var node: Node3D
	## Non-empty when the train is being held for a reason outside the signalling,
	## in which case it does not move at all.
	var hold_reason := ""
	## Timetable: booked departure (seconds after midnight) by stop chainage,
	## rounded to the metre. A train will not leave a platform early.
	var departures: Dictionary = {}
	var wait_until := -1.0
	## "IC 2316 to Gent-Sint-Pieters", for the debug view.
	var label := ""
	## A through train that has left the modelled route. Kept in the list so
	## ids stay stable, but no longer stepped or counted as occupying track.
	var exited := false
	## Through trains run off the end of the route rather than stopping at it.
	var runs_through := false

	## Chainage window the train occupies, for block occupancy. The nose leads,
	## so the tail trails behind in the direction of travel.
	func occupied_from() -> float:
		return minf(s, s - float(dir) * length)

	func occupied_to() -> float:
		return maxf(s, s - float(dir) * length)

	func covers(s0: float, s1: float) -> bool:
		return not exited and occupied_to() > s0 and occupied_from() < s1


var trains: Array[Train] = []
var track: TrackData

## The player's train, as an obstacle. The player is driven by `TrainPhysics`, not
## by this class, but every other train on the line has to see it - otherwise an
## AI service drives straight through the player and the signalling that was
## supposed to prevent it looks broken.
##
## The player always runs with increasing chainage on the driving line, so its
## occupancy is [s - length, s].
var player_active := false
var player_s := 0.0
var player_length := 79.2
## Local time of day in seconds, set by the game every frame. Negative means no
## timetable: trains then leave a platform after the fixed DWELL.
var clock_s := -1.0


func setup(t: TrackData) -> void:
	track = t


## Place a train. `stops` are platform chainages in the order it will reach them.
func add(track_index: int, dir: int, s: float, v_kmh: float,
		plan: SignalPlan, stops: Array[float]) -> Train:
	var t := Train.new()
	t.id = trains.size()
	t.track = track_index
	t.dir = dir
	t.s = s
	t.v = v_kmh / 3.6
	t.plan = plan
	# Only stops still ahead of the train. A train placed part way along the line
	# has already called at everything behind it, and a stale stop at a negative
	# distance would otherwise be "reached" on the first tick and put the train
	# into a dwell in the middle of nowhere.
	for stop_s in stops:
		if float(dir) * (stop_s - s) > 1.0:
			t.stops.append(stop_s)
	trains.append(t)
	return t


## True when any train occupies the chainage window. Fed to SignalPlan.update.
func occupied(s0: float, s1: float) -> bool:
	for t in trains:
		if t.covers(s0, s1):
			return true
	return false


## True when any train on running line `track_index` occupies the window. Each
## running line is signalled separately, so a signal on one must not see a train
## on the other - otherwise every opposing train would turn the player's line
## red all the way down the route.
func occupied_on(track_index: int, s0: float, s1: float) -> bool:
	for t in trains:
		if t.track == track_index and t.covers(s0, s1):
			return true
	if track_index == 0 and player_active:
		return s1 > player_s - player_length and s0 < player_s
	return false


## Tell the traffic model where the player is. Called every tick.
func set_player(s: float, active := true) -> void:
	player_active = active
	player_s = s


## Advance every AI train by `dt`.
func step(dt: float) -> void:
	for t in trains:
		if not t.exited:
			_step_one(t, dt)


func _step_one(t: Train, dt: float) -> void:
	# A train that is itself the obstacle - a failed unit, or a test fixture -
	# does not move, and says so.
	if t.hold_reason != "":
		t.v = 0.0
		t.held_for = t.hold_reason
		return

	# Standing at a platform.
	if t.dwell > 0.0:
		t.dwell -= dt
		t.v = 0.0
		t.held_for = "in platform"
		return
	# Doors closed but not yet the booked departure time.
	if clock_s >= 0.0 and t.wait_until > clock_s:
		t.v = 0.0
		t.held_for = "booked departure"
		return
	# Unloading the last stop: the train has arrived and holds there.
	if t.stops.is_empty() and t.v <= 0.01 and t.dwell <= 0.0 and _at_end(t):
		t.held_for = "terminated"
		return

	# Brake for a slower zone from its announcement board, as a driver does.
	var vmax := track.braking_ceiling(t.s, t.dir, 0.45)
	var target := vmax
	t.held_for = ""

	# --- next station stop ---------------------------------------------------
	if not t.stops.is_empty():
		var stop_s := t.stops[0]
		var to_stop := float(t.dir) * (stop_s - t.s)
		if to_stop <= ARRIVAL_RADIUS:
			# Arrived. The booked dwell starts here - but only if the train was
			# actually coming into it. A stop it is already standing past is
			# discarded, which is the case when a train is placed mid-line.
			t.stops.remove_at(0)
			if to_stop > -8.0:
				t.dwell = DWELL
				t.wait_until = float(t.departures.get(int(round(stop_s)), -1.0))
				t.v = 0.0
				t.held_for = "in platform"
				return
		# Braking distance to the stop, with the creep floor so the last few
		# metres are actually covered.
		var stop_target := sqrt(maxf(0.0,
				2.0 * DECEL * maxf(0.0, to_stop - ARRIVAL_RADIUS)))
		stop_target = maxf(stop_target, CREEP)
		target = minf(target, stop_target)

	# --- movement authority --------------------------------------------------
	var authority := t.plan.movement_authority_end(t.s) if t.plan != null else track.length
	var to_authority := float(t.dir) * (authority - t.s)
	if to_authority < SIGNAL_STANDOFF:
		# At or past the end of the authority. Hold, which is what a red signal
		# does to a train; the aspect will clear when the block does.
		t.v = maxf(0.0, t.v - DECEL * dt)
		if t.v < 0.05:
			t.v = 0.0
			t.held_for = "signal at danger"
		_advance(t, dt)
		return
	var curve := sqrt(maxf(0.0, 2.0 * DECEL * maxf(0.0, to_authority - SIGNAL_STANDOFF)))
	target = minf(target, curve)

	# --- integrate -----------------------------------------------------------
	if t.v < target:
		t.v = minf(t.v + ACCEL * dt, target)
	elif t.v > target:
		t.v = maxf(t.v - DECEL * dt, target)
	_advance(t, dt)


func _advance(t: Train, dt: float) -> void:
	var next_s := t.s + float(t.dir) * t.v * dt
	# A train cannot run off the modelled route. The end of the line is a buffer
	# stop; without this an AI train would sail past the last sample.
	if t.runs_through and (next_s < -t.length or next_s > track.length + t.length):
		t.exited = true
		t.v = 0.0
		t.held_for = "left the route"
		return
	if not t.runs_through and (next_s < 0.0 or next_s > track.length):
		t.s = clampf(next_s, 0.0, track.length)
		t.v = 0.0
		t.held_for = "end of line"
		return
	t.s = next_s


func _at_end(t: Train) -> bool:
	return t.dir > 0 and t.s > track.length - 5.0 \
			or t.dir < 0 and t.s < 5.0


## Where a train's nose is in world space, for rendering.
func nose_position(t: Train) -> Vector3:
	return track.position_on(t.track, t.s)


func nose_tangent(t: Train) -> Vector3:
	var tan := track.tangent_on(t.track, t.s)
	# An opposing train faces the other way along the route.
	return tan * float(t.dir)


## Summary for the diagnostics view.
func describe() -> String:
	var parts: PackedStringArray = []
	for t in trains:
		if t.exited:
			continue
		parts.append("#%d T%d %+.1f km  %.0f km/h  %s  %s" % [
			t.id, t.track, t.s / 1000.0, t.v * 3.6, t.held_for, t.label])
	return "\n".join(parts)
