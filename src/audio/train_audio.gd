class_name TrainAudio
extends Node
## Procedural sound for the MS96: traction, rolling noise, braking, horn and the
## protection system's own tones.
##
## Why synthesised rather than sampled
## -----------------------------------
## A sampled EMU needs a licensed recording of *this* unit, and there is no such
## recording available to this project under a usable licence. Rather than ship
## a placeholder that sounds like a different train, every sound here is
## generated from the physical quantity that causes it:
##
##   traction   the inverter and motor whine is a tone at the motor's electrical
##              frequency, which is wheel speed x gear ratio x pole pairs. That
##              is why an EMU rises in pitch with speed and why it is not a
##              generic engine loop: the frequency is derived, not tuned.
##   rolling    broadband noise, brighter with speed, because the dominant
##              source is rail/wheel roughness excited faster as speed rises.
##   braking    air release plus a low squeal while the brake is applied and the
##              train is nearly stopped.
##   horn       two-tone, the interval used on Belgian stock.
##   protection the TBL1+ gong and the ETCS warning tone.
##
## Every level is an ESTIMATE. They are set so the mix is legible at a normal
## device volume, not to a measured sound-pressure level.
##
## Each source owns its own phase accumulator. Sharing one, as an earlier
## version did, ties every tone to the motor's pitch: the horn would only sound
## while power was applied, and would change note with speed.

const MIX_RATE := 22050.0
const BUFFER_SECONDS := 0.12

## MS96 drive train, from data/trains/ms96.json.
const WHEEL_DIAMETER := 1.01
const GEAR_RATIO := 4.565
const POLE_PAIRS := 2

## Horn: two tones a major third apart, in Hz. ESTIMATED - the actual MS96 horn
## is a two-tone air horn, but no measured frequencies are published.
const HORN_LOW_HZ := 311.0
const HORN_HIGH_HZ := 392.0

## TBL1+ gong: a short decaying tone pair. ESTIMATED.
const GONG_HZ := 620.0

## Crocodile bell: the ping when the train passes an open (green) signal. A
## struck bell, so inharmonic partials (the classic 1 : 2.76 : 5.40 ratios of a
## bar or small bell) each dying away at its own rate. ESTIMATED by ear.
const BELL_HZ := 1320.0
const BELL_PARTIALS := [[1.0, 1.0, 1.10], [2.76, 0.45, 0.55], [5.40, 0.22, 0.28]]
const BELL_SECONDS := 1.8

## Crocodile whistle: the restrictive-aspect warning the driver acknowledges.
## A shrill two-tone whistle. ESTIMATED.
const WHISTLE_HZ := 1750.0
const WHISTLE_SECONDS := 1.4

## ETCS warning: a repeating two-tone beep, 880/660 Hz. ESTIMATED.
const WARNING_HZ_A := 880.0
const WARNING_HZ_B := 660.0
const WARNING_BEEP_PERIOD := 0.5
const WARNING_BEEP_LENGTH := 0.22

var _player: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback

# One accumulator per source, all in cycles.
var _traction_phase := 0.0
var _carrier_phase := 0.0
var _squeal_phase := 0.0
var _horn_phase := 0.0
var _gong_phase := 0.0
var _warning_phase := 0.0

# One-pole noise filters for the rolling sound.
var _noise_low := 0.0
var _noise_mid := 0.0

var _horn_left := 0.0
var _gong_left := 0.0
var _warning_left := 0.0
var _bell_t := -1.0
var _whistle_left := 0.0
var _whistle_phase := 0.0

## Smoothed inputs, so a lever moved in one frame does not click.
var _power_smooth := 0.0
var _brake_smooth := 0.0
var _speed_smooth := 0.0

var master_volume := 0.85


func build() -> void:
	_player = AudioStreamPlayer.new()
	_player.name = "Synth"
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = MIX_RATE
	gen.buffer_length = BUFFER_SECONDS
	_player.stream = gen
	_player.volume_db = linear_to_db(master_volume)
	add_child(_player)
	_player.play()
	_playback = _player.get_stream_playback() as AudioStreamGeneratorPlayback


## Update the synthesiser's inputs. Called every frame with the live physics.
func update_from(physics: TrainPhysics) -> void:
	_power_smooth = lerpf(_power_smooth, physics.power_fraction(), 0.12)
	_brake_smooth = lerpf(_brake_smooth, physics.brake_application, 0.12)
	_speed_smooth = lerpf(_speed_smooth, physics.v, 0.10)


func horn(seconds := 1.2) -> void:
	_horn_left = seconds


func protection_gong() -> void:
	_gong_left = 0.9
	_gong_phase = 0.0


## The ping for an open signal, as the crocodile gives it.
func crocodile_bell() -> void:
	_bell_t = 0.0


## The whistle for a restrictive signal.
func crocodile_whistle() -> void:
	_whistle_left = WHISTLE_SECONDS
	_whistle_phase = 0.0


func protection_warning() -> void:
	_warning_left = 1.6
	_warning_phase = 0.0


func _process(_delta: float) -> void:
	if _playback == null:
		return
	var frames := _playback.get_frames_available()
	if frames <= 0:
		return
	var block := render_block(frames)
	for i in block.size():
		_playback.push_frame(block[i])


## Generate `frames` stereo samples from the current inputs.
##
## Split out of `_process` so the synthesis can be exercised and measured
## without an audio device. A sound that cannot be tested is a sound that is
## assumed to work, and this project has already been bitten once by a renderer
## path that was never actually drawn.
func render_block(frames: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(frames)

	var v := _speed_smooth
	# Motor electrical frequency: wheel revolutions per second, times the gear
	# ratio, times pole pairs.
	var wheel_rps := v / (PI * WHEEL_DIAMETER)
	var motor_hz := wheel_rps * GEAR_RATIO * POLE_PAIRS
	# The inverter's carrier adds a second, higher tone that climbs faster.
	var carrier_hz := motor_hz * 4.7

	# Rolling noise level: silent at rest, rising with speed.
	var roll := clampf(v / 40.0, 0.0, 1.0)
	var roll_gain := 0.16 * roll

	# Traction tone is present only while power is applied, but its pitch tracks
	# speed whether or not power is on - a coasting EMU still sings.
	var tract := _power_smooth
	var tract_gain := 0.20 * tract

	# Brake: air hiss while applying, squeal near standstill.
	var brake := _brake_smooth
	var air_gain := 0.05 * brake * clampf(1.0 - v / 12.0, 0.0, 1.0)
	var squeal_gain := 0.0
	if brake > 0.05 and v < 4.0 and v > 0.05:
		squeal_gain = 0.045 * brake

	var inv_rate := 1.0 / MIX_RATE

	# One-pole coefficients are constant across the block.
	var k_low := clampf(0.02 + 0.10 * roll, 0.01, 0.5)
	var k_mid := clampf(0.05 + 0.30 * roll, 0.01, 0.8)

	for i in frames:
		# --- rolling: two one-pole low-passes at different cutoffs, mixed so the
		# spectrum brightens with speed. White noise alone reads as a hiss; real
		# rolling stock is dominated by low frequencies at low speed.
		var white := randf() * 2.0 - 1.0
		_noise_low += (white - _noise_low) * k_low
		_noise_mid += (white - _noise_mid) * k_mid
		var rolling := (_noise_low * 0.7 + _noise_mid * 0.3) * roll_gain

		# --- traction: fundamental plus odd harmonics, which is what gives an
		# inverter-fed motor its edge rather than a pure sine.
		var tone := 0.0
		if tract_gain > 0.0005 and motor_hz > 1.0:
			_traction_phase = fmod(_traction_phase + motor_hz * inv_rate, 1.0)
			_carrier_phase = fmod(_carrier_phase + carrier_hz * inv_rate, 1.0)
			tone = sin(_traction_phase * TAU) * 0.62 \
					+ sin(_traction_phase * TAU * 3.0) * 0.22 \
					+ sin(_traction_phase * TAU * 5.0) * 0.10
			tone += sin(_carrier_phase * TAU) * 0.18
			tone *= tract_gain

		# --- brake air
		var air := (randf() * 2.0 - 1.0) * air_gain

		# --- brake squeal, on its own accumulator so it is not modulated by the
		# motor's phase
		var squeal := 0.0
		if squeal_gain > 0.0:
			_squeal_phase = fmod(_squeal_phase + 1150.0 * inv_rate, 1.0)
			squeal = sin(_squeal_phase * TAU) * squeal_gain

		# --- horn: two fixed tones, independent of the drivetrain
		var horn := 0.0
		if _horn_left > 0.0:
			_horn_left = maxf(_horn_left - inv_rate, 0.0)
			# 80 ms release at the end of the blast, so it does not cut off.
			var env := clampf(_horn_left / 0.08, 0.0, 1.0)
			_horn_phase = fmod(_horn_phase + HORN_LOW_HZ * inv_rate, 1.0)
			horn = (sin(_horn_phase * TAU)
					+ sin(_horn_phase * TAU * (HORN_HIGH_HZ / HORN_LOW_HZ)) * 0.8
					) * 0.16 * env

		# --- TBL1+ gong: a short decaying tone pair
		var gong := 0.0
		if _gong_left > 0.0:
			_gong_left = maxf(_gong_left - inv_rate, 0.0)
			_gong_phase = fmod(_gong_phase + GONG_HZ * inv_rate, 1.0)
			var env := clampf(_gong_left / 0.9, 0.0, 1.0)
			gong = (sin(_gong_phase * TAU)
					+ sin(_gong_phase * TAU * 1.5) * 0.4) * 0.13 * env * env

		# --- ETCS warning: a repeating two-tone beep. The phase advances in
		# seconds, and the oscillator is driven from a per-beep phase so the
		# frequency change does not step the waveform and click.
		var warn := 0.0
		if _warning_left > 0.0:
			_warning_left = maxf(_warning_left - inv_rate, 0.0)
			_warning_phase += inv_rate
			var cycle := fmod(_warning_phase, WARNING_BEEP_PERIOD)
			if cycle < WARNING_BEEP_LENGTH:
				var f := WARNING_HZ_A if fmod(_warning_phase, WARNING_BEEP_PERIOD * 2.0) \
						< WARNING_BEEP_PERIOD else WARNING_HZ_B
				warn = sin(cycle * TAU * f) * 0.10

		# --- crocodile bell: struck, each partial decaying on its own
		var bell := 0.0
		if _bell_t >= 0.0:
			for pt in BELL_PARTIALS:
				var f: float = BELL_HZ * float(pt[0])
				bell += sin(_bell_t * TAU * f) * float(pt[1]) * exp(-_bell_t / float(pt[2]))
			# A few milliseconds of attack so the strike does not click.
			bell *= 0.16 * clampf(_bell_t / 0.004, 0.0, 1.0)
			_bell_t += inv_rate
			if _bell_t > BELL_SECONDS:
				_bell_t = -1.0

		# --- crocodile whistle: two close tones warbling against each other
		var whistle := 0.0
		if _whistle_left > 0.0:
			_whistle_left = maxf(_whistle_left - inv_rate, 0.0)
			_whistle_phase += inv_rate
			var wenv := clampf(_whistle_left / 0.06, 0.0, 1.0) \
					* clampf(_whistle_phase / 0.03, 0.0, 1.0)
			whistle = (sin(_whistle_phase * TAU * WHISTLE_HZ)
					+ sin(_whistle_phase * TAU * WHISTLE_HZ * 1.19) * 0.6) * 0.08 * wenv

		var s := rolling + tone + air + squeal + horn + gong + warn + bell + whistle
		out[i] = Vector2(clampf(s, -1.0, 1.0), clampf(s, -1.0, 1.0))
	return out


## Root-mean-square of a rendered block, for tests and diagnostics.
static func rms(block: PackedVector2Array) -> float:
	if block.is_empty():
		return 0.0
	var sum := 0.0
	for s in block:
		sum += s.x * s.x
	return sqrt(sum / float(block.size()))
