class_name Protection
extends RefCounted
## Onboard train protection: TBL1+ and ETCS Level 2.
##
## Both are modelled from primary sources, and the difference between them is
## the point. TBL1+ is a **spot** system: it transmits the aspect of one signal
## and reacts at that signal, with no curve, no target speed and no distance.
## ETCS L2 is **continuous**: it supervises against a movement authority and a
## braking curve, and intervenes progressively.
##
## Getting that distinction wrong is the classic simulator error. A TBL1+ that
## draws a braking curve is not TBL1+; an ETCS that only reacts at a balise is
## not ETCS L2. The two are therefore separate state machines here, sharing only
## the balise position table.
##
## TBL1+ rules, all VERIFIED from SG_TBL1+ Rel 3.4
## ------------------------------------------------
##   - codes are two hex digits; the second is the aspect (TAB 5)
##   - 00 red                      -> FU (emergency) at once
##   - 01 approach to a closed sig -> CVR: 40 km/h cap, FU if exceeded
##   - 02 two yellows              -> vigilance check: acknowledge in 4 s or FU
##   - 04 one green                -> gong only, no action
##   - acknowledgement is a **hold-and-release**, not a tap
##   - an FU cannot be cancelled for 20 s, then a press-and-release of BAC
##   - intervention is emergency braking only; there is no service-brake stage
##   - CVR is latched until a clear signal or an explicit release
##
## ETCS L2 rules, from the SRS and Infrabel's national requirements
## ---------------------------------------------------------------
##   - continuous supervision against the movement authority end
##   - service brake (SBI) on predicted overspeed, emergency (EBI) beyond
##   - Q_NVSBTSMPERM = No: the service brake is not permitted to suppress the
##     target, so the curve is computed to the authority end and nothing else
##   - the intervention curve uses the train's own brake build-up, not a
##     constant: a train that takes 0.9 s to apply needs that distance

enum Mode { NONE, TBL1PLUS, ETCS }

# --- TBL1+ constants (VERIFIED) ---------------------------------------------
const CVR_LIMIT := 40.0 / 3.6          ## 40 km/h, the fixed onboard constant
const ACK_WINDOW := 4.0                ## 4 s, +0.2 / -0.8
const FU_LOCKOUT := 20.0               ## FU cannot be cancelled for 20 s
const PROCESSING_DELAY := 0.5          ## <= 500 ms from demand to brake

# --- ETCS constants (DERIVED from the SRS intervention model) --------------
## Warning when the predicted stopping point is this close to the authority
## end. 5 s of travel is the usual driver-aid lead.
const ETCS_WARNING_TIME := 5.0
## Emergency intervention margin beyond the authority end, metres.
const ETCS_EB_MARGIN := 5.0

var mode := Mode.TBL1PLUS

# --- TBL1+ state ------------------------------------------------------------
## "NCV" (no speed control), "CVR" (40 km/h active), "FU" (emergency demanded).
var tbl_state := "NCV"
var ack_pending := false
var ack_timer := 0.0
var ack_held := false
var fu_timer := 0.0
var lamp_memor := false        ## LGLJM
var lamp_memor_flash := false
var lamp_cvr := false          ## LCVR
var lamp_fu := false           ## LRLM
var last_code := ""
var last_ack_result := ""

# --- ETCS state -------------------------------------------------------------
var ma_end := 0.0
var target_speed := 0.0
var permitted_speed := 0.0
var intervention := "none"     ## "none", "warning", "sbi", "ebi"
var etcs_level := 2
var etcs_active := false

# --- shared -----------------------------------------------------------------
var emergency_demanded := false
var message := ""
var _message_timer := 0.0
var _signal_plan: SignalPlan


func setup(plan: SignalPlan, start_mode: Mode) -> void:
	_signal_plan = plan
	mode = start_mode
	etcs_active = start_mode == Mode.ETCS
	reset()


func reset() -> void:
	tbl_state = "NCV"
	ack_pending = false
	ack_timer = 0.0
	ack_held = false
	fu_timer = 0.0
	lamp_memor = false
	lamp_memor_flash = false
	lamp_cvr = false
	lamp_fu = false
	last_code = ""
	last_ack_result = ""
	intervention = "none"
	emergency_demanded = false
	message = ""
	_message_timer = 0.0


func _say(text: String, seconds := 2.5) -> void:
	message = text
	_message_timer = seconds


# --- driver controls --------------------------------------------------------

## BAC. The gesture depends on which case the driver is in, which is the detail
## most simulators miss: in normal service the driver holds BAC *before* the
## signal and releases it after capture; in deferred service they press and
## release within the window.
func acknowledge(pressed: bool) -> void:
	if mode == Mode.ETCS:
		return
	if fu_timer > 0.0:
		# Inside the lockout, BAC does nothing at all (VERIFIED).
		_say("TBL1+: acknowledgement locked out")
		return
	if tbl_state == "FU" and fu_timer <= 0.0:
		# Releasing an intervention: a full press-and-release cycle.
		if pressed:
			ack_held = true
		elif ack_held:
			ack_held = false
			_release_fu()
		return
	if pressed:
		ack_held = true
		if not ack_pending:
			lamp_memor = true
			lamp_memor_flash = false
		return
	# Released.
	ack_held = false
	if ack_pending:
		if ack_timer > 0.0:
			ack_pending = false
			lamp_memor_flash = false
			lamp_memor = true
			last_ack_result = "acknowledged"
			_say("TBL1+: aspect acknowledged")
		else:
			last_ack_result = "late"
			_demand_fu("Acknowledgement too late")


func _release_fu() -> void:
	tbl_state = "NCV"
	lamp_fu = false
	lamp_memor = false
	lamp_memor_flash = false
	emergency_demanded = false
	last_ack_result = "released"
	_say("TBL1+: intervention released")


func _demand_fu(reason: String) -> void:
	if tbl_state == "FU":
		return
	tbl_state = "FU"
	lamp_fu = true
	lamp_memor_flash = true
	emergency_demanded = true
	fu_timer = FU_LOCKOUT
	last_ack_result = reason
	_say("TBL1+: EMERGENCY - " + reason, 4.0)


# --- balise passage ---------------------------------------------------------

## Called when the train crosses a balise group. `code` is the two-digit TBL1+
## field; `aspect` is the aspect of the signal the group belongs to.
func pass_balise(code: String, aspect: int, s: float) -> void:
	if mode != Mode.TBL1PLUS:
		return
	if tbl_state == "FU":
		# A red still re-demands, but nothing overrides the intervention.
		return
	last_code = code
	match code:
		"00":
			_demand_fu("Signal at danger")
		"01":
			# CVR: 40 km/h from here. Above it, FU at once.
			lamp_cvr = true
			tbl_state = "CVR"
			_say("TBL1+: V<40 active")
		"02":
			# Vigilance check. No speed cap.
			ack_pending = true
			ack_timer = ACK_WINDOW
			lamp_memor_flash = true
			lamp_memor = false
			_say("TBL1+: acknowledge the restrictive aspect")
		"04", "05":
			# Clear. Releases CVR and clears the memorisation lamps.
			if tbl_state == "CVR":
				tbl_state = "NCV"
			lamp_cvr = false
			lamp_memor = false
			lamp_memor_flash = false
			ack_pending = false
			_say("TBL1+: voie libre")
		_:
			pass


# --- per-step supervision ---------------------------------------------------

## Advance the protection state by `dt` and return the emergency-brake demand.
## `v` is the train speed in m/s.
func step(dt: float, v: float, s: float, physics: TrainPhysics) -> bool:
	if _message_timer > 0.0:
		_message_timer -= dt
		if _message_timer <= 0.0:
			message = ""

	if mode == Mode.TBL1PLUS:
		return _step_tbl1plus(dt, v)
	return _step_etcs(dt, v, s, physics)


func _step_tbl1plus(dt: float, v: float) -> bool:
	if fu_timer > 0.0:
		fu_timer -= dt
		# LRLM flashes for the whole lockout.
		lamp_fu = true
		return true

	if tbl_state == "FU":
		# Lockout expired; the driver can now release, but the brake holds
		# until they do.
		return true

	if ack_pending:
		ack_timer -= dt
		if ack_timer <= 0.0:
			ack_pending = false
			_demand_fu("No acknowledgement within 4 s")
			return true

	# CVR supervision: 40 km/h, tolerance -0/+8 km/h (VERIFIED). Above the
	# upper tolerance the intervention is immediate.
	if tbl_state == "CVR" and v > CVR_LIMIT + 8.0 / 3.6:
		_demand_fu("V<40 exceeded")
		return true

	return false


func _step_etcs(dt: float, v: float, s: float, physics: TrainPhysics) -> bool:
	if _signal_plan == null:
		return false
	ma_end = _signal_plan.movement_authority_end(s)
	var to_end := ma_end - s

	# Target speed is zero at the authority end unless the authority reaches
	# the end of the line, in which case the line speed applies. "End of the
	# line" is direction-dependent: chainage 0 for a train running against it.
	var clear_to_end := ma_end >= _signal_plan.length - 1.0 \
			or ma_end <= 1.0
	if clear_to_end:
		target_speed = 0.0
		permitted_speed = INF
		intervention = "none"
		return false

	# Braking curve to the authority end. The deceleration used is the train's
	# own full service brake, and the build-up distance is added because a
	# brake that takes 0.9 s to apply does not start slowing the train yet.
	var decel := maxf(physics.decel_service, 0.1)
	var build_up_distance := v * physics.brake_build_up
	var curve := build_up_distance + (v * v) / (2.0 * decel)
	var margin := to_end - curve

	if margin < -ETCS_EB_MARGIN:
		intervention = "ebi"
		_say("ETCS: emergency brake - authority exceeded", 4.0)
		return true
	if margin < 0.0:
		intervention = "sbi"
		_say("ETCS: service brake intervention", 2.0)
		# The service brake is not the emergency brake: the physics applies the
		# full service brake and the driver can still take over.
		physics.set_brake_step(TrainPhysics.BRAKE_STEPS)
		physics.set_power_step(0)
		return false
	if margin < v * ETCS_WARNING_TIME:
		intervention = "warning"
		permitted_speed = sqrt(maxf(0.0, 2.0 * decel * maxf(0.0, to_end))) 
		return false

	intervention = "none"
	permitted_speed = INF
	return false


## Speed the protection currently allows, m/s, or INF when unrestricted. Used by
## the HUD to show the supervised ceiling.
func permitted() -> float:
	if mode == Mode.ETCS:
		return permitted_speed
	if tbl_state == "CVR":
		return CVR_LIMIT
	if tbl_state == "FU":
		return 0.0
	return INF


func state_text() -> String:
	if mode == Mode.ETCS:
		match intervention:
			"ebi":
				return "ETCS L%d  EBI" % etcs_level
			"sbi":
				return "ETCS L%d  SBI" % etcs_level
			"warning":
				return "ETCS L%d  warning" % etcs_level
			_:
				return "ETCS L%d  supervised" % etcs_level
	match tbl_state:
		"FU":
			return "TBL1+  FU"
		"CVR":
			return "TBL1+  V<40"
		_:
			return "TBL1+  NCV"
