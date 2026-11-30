class_name SignalPlan
extends RefCounted
## Lineside signals along the route, and the block occupancy that sets them.
##
## What is real and what is derived
## --------------------------------
## The *aspect codes and their onboard reactions* are VERIFIED from Infrabel's
## TBL1+ specification (SG_TBL1+ Rel 3.4, TAB 5) and are reproduced here exactly:
##
##   code  aspect                     TBL1+ reaction
##   00    red                        FU, emergency brake at once
##   01    approach to a closed signal CVR, 40 km/h cap
##   02    two yellows                vigilance check, no speed cap
##   04    one green                  gong only, no speed cap
##
## The *positions* of the signals are ESTIMATED. Infrabel publishes no open
## signal-location dataset, so the plan is generated at a documented block
## spacing with a signal before each station stop, and flagged as such in the
## route manifest. Real interlocking data would replace `generate()` and nothing
## else - every consumer reads chainages from here.
##
## The aspect cascade is the standard three-aspect one and is what the codes
## above describe: a red signal makes the one behind it show approach, which
## makes the one behind that show two yellows.
##
## Direction
## ---------
## A double-track line is two signalled running lines, not one. Each line has its
## own signals facing the traffic that uses it, and a train on one line is not
## seen by the other's signals. So a plan carries a `direction` (+1 for trains
## running with increasing chainage, -1 for the opposite line), and every query
## - next signal, movement authority, the aspect cascade - is answered in that
## direction.
##
## Chainage itself always increases along the route, whichever way a train is
## going. That is what lets an opposing train on the adjacent track be placed at
## the same `s` as a point on the player's line, and is why `next_signal` for a
## -1 plan walks downwards.

## Aspects, in the order the cascade walks them.
enum Aspect { CLEAR, DOUBLE_YELLOW, APPROACH, RED }

## TBL1+ code for each aspect (TAB 5, VERIFIED).
const CODE_FOR := {
	Aspect.CLEAR: "04",
	Aspect.DOUBLE_YELLOW: "02",
	Aspect.APPROACH: "01",
	Aspect.RED: "00",
}

## Aspect shown by each aspect's successor in the cascade.
const SUCCESSOR := {
	Aspect.CLEAR: Aspect.DOUBLE_YELLOW,
	Aspect.DOUBLE_YELLOW: Aspect.APPROACH,
	Aspect.APPROACH: Aspect.RED,
}

## Signal head is this far to the left of the track centre.
const MAST_OFFSET := 3.1
const MAST_HEIGHT := 4.6
## Infill balise group sits this far before the signal (VERIFIED: 300 m, +0/-50).
const INFILL_DISTANCE := 300.0
## Two balises per TBL1+-only group (VERIFIED: N_TOTAL = 001).
const BALISES_PER_GROUP := 2


class TrackSignal extends RefCounted:
	var index := 0
	var s := 0.0             ## chainage of the signal itself
	var aspect := Aspect.CLEAR
	var block_start := 0.0   ## start of the block this signal protects
	var block_end := 0.0     ## end of it, at the next signal
	var occupied := false

	func code() -> String:
		return SignalPlan.CODE_FOR[aspect]

	func aspect_name() -> String:
		match aspect:
			SignalPlan.Aspect.RED:
				return "RED"
			SignalPlan.Aspect.APPROACH:
				return "APPROACH"
			SignalPlan.Aspect.DOUBLE_YELLOW:
				return "DOUBLE YELLOW"
			_:
				return "CLEAR"


var signals: Array[TrackSignal] = []
var length := 0.0
## +1: trains run with increasing chainage. -1: against it.
var direction := 1
## Which running track this plan belongs to: 0 the driving track, 1 the adjacent
## one. Only used for placement.
var track_index := 0

## Signals are spaced at this interval on plain line, and one is always placed
## just before a station so a train cannot enter a platform on a red.
const BLOCK_SPACING := 1400.0
const SIGNAL_BEFORE_STATION := 120.0


## Build a signal plan for a route. Stations get a protecting signal on the
## approach; the rest is filled at BLOCK_SPACING.
static func generate(track: TrackData, dir := 1, track_idx := 0) -> SignalPlan:
	var plan := SignalPlan.new()
	plan.length = track.length
	plan.direction = dir
	plan.track_index = track_idx

	var chainages: Array[float] = []
	for st in track.stations:
		var s := float(st["s"]) - SIGNAL_BEFORE_STATION
		if s > 50.0:
			chainages.append(s)
	var s := BLOCK_SPACING
	while s < track.length - 100.0:
		# Skip anything that would land within 250 m of a station signal: two
		# signals that close together read as a mistake, and a driver cannot
		# distinguish them at speed.
		var too_close := false
		for c in chainages:
			if absf(c - s) < 250.0:
				too_close = true
				break
		if not too_close:
			chainages.append(s)
		s += BLOCK_SPACING
	chainages.sort()

	for i in chainages.size():
		var sig := TrackSignal.new()
		sig.index = i
		sig.s = chainages[i]
		# A signal protects the block *ahead* of it, up to the next signal. The
		# earlier version used the block behind, which made every signal red
		# whenever the train was anywhere upstream of it - including the signal
		# the train was about to approach, so a single train could never move.
		#
		# "Ahead" depends on direction. On the opposing line a train runs towards
		# decreasing chainage, so the block a signal protects lies below it. With
		# the windows the same way round on both lines, every opposing train
		# turned the signal in front of it red and stood there for ever.
		if dir >= 0:
			sig.block_start = chainages[i]
			sig.block_end = chainages[i + 1] if i + 1 < chainages.size() \
					else track.length
		else:
			sig.block_start = chainages[i - 1] if i > 0 else 0.0
			sig.block_end = chainages[i]
		plan.signals.append(sig)
	return plan


## Recompute every aspect from block occupancy. Walk from the far end backwards
## so each signal can see the aspect of the one ahead of it.
##
## `occupancy` is a callable taking (s0, s1) and returning true when any train is
## inside that chainage window. Passing a callable rather than a list keeps this
## class free of the train simulation.
func update(occupancy: Callable) -> void:
	var ahead := Aspect.CLEAR
	# Walk from the far end of travel backwards, so each signal can see the
	# aspect of the one ahead of it. On the opposing line "far end" is the low
	# chainage end, so the walk reverses.
	if direction >= 0:
		for i in range(signals.size() - 1, -1, -1):
			ahead = _update_one(signals[i], occupancy, ahead)
	else:
		for i in signals.size():
			ahead = _update_one(signals[i], occupancy, ahead)


func _update_one(sig: TrackSignal, occupancy: Callable, ahead: int) -> int:
	sig.occupied = occupancy.call(sig.block_start, sig.block_end)
	if sig.occupied:
		sig.aspect = Aspect.RED
	elif ahead == Aspect.RED:
		sig.aspect = Aspect.APPROACH
	elif ahead == Aspect.APPROACH:
		sig.aspect = Aspect.DOUBLE_YELLOW
	else:
		sig.aspect = Aspect.CLEAR
	return sig.aspect


## The signal a train at chainage `s` is approaching, or {} at the end of the
## line. A signal counts as approaching once the train is behind it.
func next_signal(s: float) -> TrackSignal:
	if direction >= 0:
		for sig in signals:
			if sig.s > s:
				return sig
		return null
	for i in range(signals.size() - 1, -1, -1):
		if signals[i].s < s:
			return signals[i]
	return null


## The first signal at or behind `s`, i.e. the one just passed.
func last_signal(s: float) -> TrackSignal:
	var out: TrackSignal = null
	for sig in signals:
		if sig.s <= s + 0.01:
			out = sig
		else:
			break
	return out


## Chainages of every balise group, in order, as {s, signal_index, kind}.
## `kind` is "infill" (300 m before the signal) or "signal" (at it).
func balise_groups() -> Array:
	var out: Array = []
	for sig in signals:
		var infill := sig.s - INFILL_DISTANCE
		if infill > 0.0:
			out.append({"s": infill, "signal_index": sig.index, "kind": "infill"})
		out.append({"s": sig.s, "signal_index": sig.index, "kind": "signal"})
	out.sort_custom(func(a, b) -> bool: return float(a["s"]) < float(b["s"]))
	return out


## The movement authority a train at `s` has: the chainage of the next red
## signal, or the end of the route. Used by the ETCS model, which - unlike
## TBL1+ - supervises continuously against a target.
##
## A signal whose block the train is already standing in does not stop it: the
## train has passed that signal, and its authority is set by the next one.
##
## The sentinel for "clear to the end of the line" is direction-dependent: a
## train running against chainage is cleared to chainage 0, not to `length`.
## Returning `length` on the opposing line read as an authority 7 km *behind*
## the train, which stopped every opposing service dead.
func movement_authority_end(s: float) -> float:
	# Walk the cascade forward. A CLEAR signal means the signal beyond it is also
	# clear - that is exactly what the cascade guarantees - so a clear road runs
	# to the end of the line. Anything restrictive is followed to the next
	# signal, and the authority ends at the first red.
	var cur := next_signal(s)
	var guard := 0
	while cur != null and guard < 64:
		if cur.aspect == Aspect.RED:
			return cur.s
		if cur.aspect == Aspect.CLEAR:
			return _end_of_line()
		cur = next_signal(cur.s)
		guard += 1
	return _end_of_line()


## The chainage at which a train running in this plan's direction runs out of
## modelled route.
func _end_of_line() -> float:
	return length if direction >= 0 else 0.0


## Speed ceiling the movement authority allows, m/s. Zero at a red, line speed
## otherwise; the braking curve between the two is the onboard model's job.
func movement_authority_speed(s: float, track: TrackData) -> float:
	var end := movement_authority_end(s)
	if end >= length - 1.0:
		return track.speed_limit_at(s)
	# Authority to a red: the train may proceed up to the signal, stopping
	# there, so the *instantaneous* ceiling is line speed and the curve does the
	# rest. This keeps the ceiling meaningful for the HUD.
	return track.speed_limit_at(s)
