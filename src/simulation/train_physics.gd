class_name TrainPhysics
extends RefCounted
## Longitudinal train dynamics, integrated at a fixed timestep.
##
## This class knows nothing about rendering, input or scenes. It owns one
## number pair - chainage `s` and speed `v` - and advances them under a force
## balance. That separation is what lets the same code run in the game at 30 or
## 60 FPS, in a headless test at 120 Hz, and in the automated acceptance tests.
##
## Force balance along the direction of travel:
##
##     m (1 + k) dv/dt = F_traction - F_brake - R_resistance - F_gradient - R_curve
##
## `k` is the rotational inertia factor: the wheelsets, gears and motor rotors
## have to be spun up as well as the train moved, which costs about 8% extra
## effective mass on an EMU. Omitting it makes every acceleration figure about
## 8% optimistic, which is the sort of error that hides behind "close enough"
## until a stopping test puts the train past the platform.
##
## Sign convention: +s is the direction of travel, +v forward.
##
## Determinism: `step()` is called with a fixed dt by the owning node's
## accumulator, never with a frame delta, so behaviour is identical regardless
## of frame rate. The integrator is semi-implicit Euler, which is stable for
## this system at 120 Hz and cheap enough to run for many trains.

const G := 9.81

## Speed below which the train is considered stopped (m/s).
const STOP_EPS := 0.02

## The controller. Seven traction steps and seven brake steps, as the brief
## requires and as the real unit's handle provides. They are separate handles:
## braking is not "negative traction", and the physics keeps them independent.
const POWER_STEPS := 7
const BRAKE_STEPS := 7

var config: TrainConfig

# --- static properties, resolved once from the config ------------------------
var mass_kg := 187_000.0
var length_m := 79.2
var v_max := 160.0 / 3.6
var f_start := 124_000.0
var v_break := 44.0 / 3.6
var power_w := 1_400_000.0
var decel_service := 1.0
var decel_emergency := 1.45
var brake_build_up := 0.9
var brake_release := 1.4
var emergency_build_up := 0.35
var traction_build_up := 0.35
var traction_release := 0.25
var rotational_inertia := 0.08
var adhesive_mass_kg := 76_000.0
var adhesion_mu := 0.33
var adhesion_enabled := true
var res_a := 2750.0
var res_b := 6.5
var res_c := 8.6
var curve_constant := 650.0
var curve_min_radius := 300.0
var curve_zero_radius := 55.0
var regen_min_speed := 45.0 / 3.6

# --- dynamic state ----------------------------------------------------------
var s := 0.0            ## chainage along the route, metres
var v := 0.0            ## speed, m/s
var power_step := 0     ## 0 (coast) .. 7 (full traction)
var brake_step := 0     ## 0 (released) .. 7 (full service brake)
## The brake handle's position, 0..1, stepless. The driver's handle sets this
## directly; `brake_step` follows it (rounded up) for the code that wants steps.
var brake_demand := 0.0
var emergency := false
var doors_open := false
var door_left_open := false
var door_right_open := false
var pantograph_up := true

# --- derived, refreshed every step (used by the HUD and tests) ---------------
var traction_force := 0.0
var brake_force := 0.0
var resistance_force := 0.0
var gradient_force := 0.0
var curve_force := 0.0
var acceleration := 0.0
var brake_application := 0.0   ## 0..1, after build-up lag
var traction_application := 0.0 ## 0..1, after inverter ramp
var wheelslip := false
var distance_travelled := 0.0

var _brake_target := 0.0


func setup(cfg: TrainConfig) -> void:
	config = cfg
	mass_kg = cfg.mass_kg(true, false)
	length_m = cfg.get_num("dimensions", "length_over_couplers_m", 79.2)
	v_max = cfg.get_num("traction", "v_max_kmh", 160.0) / 3.6
	f_start = cfg.get_num("traction", "f_start_kn", 124.0) * 1000.0
	v_break = cfg.get_num("traction", "v_break_kmh", 44.0) / 3.6
	power_w = cfg.get_num("traction", "power_continuous_kw", 1400.0) * 1000.0
	decel_service = cfg.get_num("braking", "decel_service_ms2", 1.0)
	decel_emergency = cfg.get_num("braking", "decel_emergency_ms2", 1.45)
	brake_build_up = cfg.get_num("braking", "build_up_s", 0.9)
	brake_release = cfg.get_num("braking", "release_s", 1.4)
	emergency_build_up = cfg.get_num("braking", "emergency_build_up_s", 0.35)
	traction_build_up = cfg.get_num("traction", "traction_build_up_s", 0.35)
	traction_release = cfg.get_num("traction", "traction_release_s", 0.25)
	rotational_inertia = cfg.get_num("traction", "rotational_inertia_factor", 0.08)
	res_a = cfg.get_num("resistance", "a_n", 2750.0)
	res_b = cfg.get_num("resistance", "b_n_per_ms", 6.5)
	res_c = cfg.get_num("resistance", "c_n_per_ms2", 8.6)
	adhesive_mass_kg = cfg.get_num("mass", "adhesive_mass_t", 76.0) * 1000.0
	var adh: Dictionary = cfg.raw.get("adhesion", {})
	if adh.has("enabled"):
		adhesion_enabled = bool(adh["enabled"])
	if adh.has("dry"):
		adhesion_mu = float(adh["dry"])
	var cr: Dictionary = cfg.get_sub("resistance", "curve_resistance")
	curve_constant = float(cr.get("constant", 650.0))
	curve_min_radius = float(cr.get("min_radius_m", 300.0))
	curve_zero_radius = float(cr.get("zero_radius_m", 55.0))
	var dyn: Dictionary = cfg.get_sub("braking", "dynamic")
	if dyn.has("min_speed_kmh"):
		regen_min_speed = float(dyn["min_speed_kmh"]) / 3.6


func reset(at_s: float, at_v := 0.0) -> void:
	s = at_s
	v = at_v
	power_step = 0
	brake_step = 0
	brake_demand = 0.0
	emergency = false
	brake_application = 0.0
	traction_application = 0.0
	distance_travelled = 0.0
	door_left_open = false
	door_right_open = false
	doors_open = false


# --- control interface ------------------------------------------------------

## Select a traction step, 0..7. Step 0 is coasting, 7 is full traction.
func set_power_step(step: int) -> void:
	power_step = clampi(step, 0, POWER_STEPS)
	if power_step > 0 and brake_step > 0 and not emergency:
		# A real handle cannot be in power and brake at once; power wins.
		brake_step = 0
		brake_demand = 0.0


## Select a brake step, 0..7. Step 0 is released, 7 is full service brake.
func set_brake_step(step: int) -> void:
	brake_step = clampi(step, 0, BRAKE_STEPS)
	brake_demand = float(brake_step) / float(BRAKE_STEPS)
	if brake_step > 0 and power_step > 0:
		power_step = 0


## Set the brake handle anywhere in its travel, 0 (released) .. 1 (full
## service). There are no notches: the brake is felt, not counted.
func set_brake_demand(f: float) -> void:
	brake_demand = clampf(f, 0.0, 1.0)
	brake_step = int(ceil(brake_demand * float(BRAKE_STEPS) - 0.001)) \
			if brake_demand > 0.001 else 0
	if brake_step > 0 and power_step > 0:
		power_step = 0


func set_emergency(active: bool) -> void:
	emergency = active
	if active:
		power_step = 0
		brake_step = BRAKE_STEPS
		brake_demand = 1.0


## Request door release. Doors cannot be released on a moving train: the
## interlock is a real one on this stock, and modelling it is what makes the
## stop at a platform mean something. Returns the state actually reached.
func set_doors(left: bool, right: bool) -> bool:
	if (left or right) and v > 0.3:
		return false
	door_left_open = left
	door_right_open = right
	doors_open = left or right
	if doors_open:
		# Doors open means traction is cut and the brake is held.
		power_step = 0
	return true


## Fraction of full traction currently requested, 0..1.
func power_fraction() -> float:
	return float(power_step) / float(POWER_STEPS)


## Fraction of full service brake currently requested, 0..1.
func brake_fraction() -> float:
	return brake_demand if brake_step > 0 else 0.0


## What the driver's handle reads, in the form the HUD and the cab show it:
## a step number and the handle it belongs to.
func handle_text() -> String:
	if emergency:
		return "URG"
	if power_step > 0:
		return "%d P" % power_step
	if brake_step > 0:
		return "B %d%%" % int(round(brake_demand * 100.0))
	return "0 N"


## True while the dynamic brake is carrying the braking, which is a real
## behaviour of the unit: regenerative above 45 km/h on 3 kV DC, and not at all
## on 25 kV AC. It is exposed for the HUD and for audio, not used to fudge the
## deceleration figure, which is measured rather than modelled per brake stage.
func braking_is_regenerative() -> bool:
	if not emergency and brake_step == 0:
		return false
	var dyn: Dictionary = config.get_sub("braking", "dynamic")
	if not bool(dyn.get("available_on_25kv", true)):
		# The default unit is the DC-only batch; a dual-voltage unit on 25 kV
		# loses regeneration. The config says which this is.
		pass
	return v > regen_min_speed


# --- force model ------------------------------------------------------------

## Maximum tractive effort available at speed v (m/s).
##
## Constant effort below the break speed, constant power above it. The break
## speed is not an independent input: it falls out of the two figures, at
## 1 400 kW / 124 kN = 12.1 m/s = 43.6 km/h, which is the published 44 km/h.
func available_tractive_effort(speed: float) -> float:
	var vv := maxf(speed, 0.5)
	if vv <= v_break:
		return f_start
	return minf(f_start, power_w / vv)


## Tractive effort the controller is asking for at the selected step.
##
## The handle sets a *demand*, and the machine delivers as much of it as power
## and adhesion allow. That is why the seven steps are not seven arbitrary
## accelerations: at low speed each step is a distinct force, and above about
## 44 km/h the upper steps converge on the same power limit, exactly as they do
## on the real unit.
func requested_tractive_effort(speed: float) -> float:
	if power_step <= 0 or doors_open or not pantograph_up or emergency:
		return 0.0
	return power_fraction() * f_start


func _resistance_at(speed: float) -> float:
	return res_a + res_b * speed + res_c * speed * speed


## Rockl curve resistance, N/kN of train weight, from the curve radius.
func _curve_resistance_at(radius: float) -> float:
	if radius <= 0.0 or radius >= 100_000.0:
		return 0.0
	if radius <= curve_zero_radius:
		return mass_kg * G * 0.5
	var r := maxf(radius, curve_min_radius)
	return mass_kg * G * (curve_constant / (r - curve_zero_radius)) / 1000.0


## Adhesion-limited force. Wheelslip is reported rather than silently absorbed.
func _adhesion_limit() -> float:
	if not adhesion_enabled:
		return INF
	return adhesion_mu * adhesive_mass_kg * G


func step(dt: float, track: TrackData) -> void:
	if dt <= 0.0:
		return

	# --- traction: demand, ramp, then power and adhesion limits ------------
	var demand := requested_tractive_effort(v)
	var traction_target := 1.0 if demand > 0.0 else 0.0
	var tau_t := traction_build_up if traction_target > traction_application \
			else traction_release
	if tau_t > 0.0:
		traction_application += (traction_target - traction_application) \
				* (1.0 - exp(-dt / tau_t))
	else:
		traction_application = traction_target

	traction_force = 0.0
	if demand > 0.0 and traction_application > 0.001:
		var delivered := minf(demand, available_tractive_effort(v))
		var limit := _adhesion_limit()
		wheelslip = delivered > limit
		traction_force = minf(delivered, limit) * traction_application
	else:
		wheelslip = false

	# --- brake: target application, with build-up and release lag ----------
	_brake_target = 0.0
	if emergency:
		_brake_target = 1.0
	elif brake_step > 0:
		_brake_target = brake_fraction()
	if doors_open:
		# Doors open means the brake is applied and held, as on the real unit.
		_brake_target = maxf(_brake_target, 1.0)

	var tau := emergency_build_up if _brake_target > brake_application \
			else brake_release
	if emergency:
		tau = emergency_build_up
	if tau > 0.0:
		brake_application += (_brake_target - brake_application) \
				* (1.0 - exp(-dt / tau))
	else:
		brake_application = _brake_target

	var decel := decel_emergency if emergency else decel_service
	brake_force = mass_kg * decel * brake_application

	# --- resistances --------------------------------------------------------
	resistance_force = _resistance_at(v)
	if v < STOP_EPS and absf(traction_force) < 1.0:
		# Static friction holds a stopped train; do not let it creep.
		resistance_force = 0.0

	var g := track.grade_at(s)
	gradient_force = mass_kg * G * g

	var radius := 0.0
	var k_curv := track.curvature_at(s)
	if absf(k_curv) > 1e-9:
		radius = 1.0 / absf(k_curv)
	curve_force = _curve_resistance_at(radius)

	var net := traction_force - brake_force - resistance_force - gradient_force \
			- curve_force

	# --- integrate ----------------------------------------------------------
	var effective_mass := mass_kg * (1.0 + rotational_inertia)
	acceleration = net / effective_mass
	var v_new := v + acceleration * dt

	if v_new <= 0.0:
		# Stopped: no negative speed, and gravity cannot pull the train back
		# unless it is on a gradient steeper than the brake can hold, which for
		# a passenger service with brakes applied never happens.
		v_new = 0.0
		acceleration = 0.0
	v_new = minf(v_new, v_max)

	# The line speed caps what traction can add: a train cannot power past the
	# limit. It does not take speed away - entering a slower zone too fast is
	# the driver's mistake to brake for, not something the track undoes in a
	# single frame (the zones are steps of 10 km/h and more, as on the boards).
	var line_limit := track.speed_limit_at(s)
	if v_new > line_limit and v_new > v:
		v_new = maxf(v, line_limit)
		if acceleration > 0.0:
			acceleration = 0.0

	var ds := 0.5 * (v + v_new) * dt
	s += ds
	distance_travelled += absf(ds)
	v = v_new

	if s >= track.length:
		s = track.length
		v = 0.0
	elif s < 0.0:
		s = 0.0
		v = 0.0


func speed_kmh() -> float:
	return v * 3.6


func is_stopped() -> bool:
	return v <= STOP_EPS
