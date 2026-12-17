extends Node
## All sounds are synthesised at start-up; no recorded audio is shipped.

const RATE := 22050
var hum := AudioStreamPlayer.new()
var roll := AudioStreamPlayer.new()
var horn := AudioStreamPlayer.new()
var clack := AudioStreamPlayer.new()
var joint := 0.0

func _ready() -> void:
	hum.stream = _make(1.0, true, func(t): return 0.5 * sin(TAU * 55 * t) + 0.25 * sin(TAU * 110 * t) + 0.12 * sin(TAU * 437 * t))
	var rng := RandomNumberGenerator.new()
	var low := [0.0]
	roll.stream = _make(2.0, true, func(_t):
		low[0] = low[0] * 0.92 + rng.randf_range(-1.0, 1.0) * 0.08
		return low[0] * 2.5)
	horn.stream = _make(1.4, false, func(t):
		var env := minf(1.0, t * 12.0) * minf(1.0, (1.4 - t) * 6.0)
		return env * 0.33 * (signf(sin(TAU * 311 * t)) * 0.4 + sin(TAU * 370 * t) + sin(TAU * 466 * t)))
	clack.stream = _make(0.09, false, func(t): return rng.randf_range(-1.0, 1.0) * exp(-t * 55.0) + sin(TAU * 140 * t) * exp(-t * 35.0))
	for p in [hum, roll, horn, clack]:
		add_child(p)
	hum.volume_db = -20
	roll.volume_db = -60
	clack.volume_db = -12
	hum.play()
	roll.play()

func _make(secs: float, loop: bool, f: Callable) -> AudioStreamWAV:
	var n := int(secs * RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i in n:
		bytes.encode_s16(i * 2, int(clampf(f.call(float(i) / RATE), -1.0, 1.0) * 30000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.data = bytes
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_end = n
	return w

func update(v: float, throttle: int, moved: float) -> void:
	hum.pitch_scale = 0.8 + v / 35.0
	hum.volume_db = -24.0 + throttle * 1.4
	roll.volume_db = linear_to_db(clampf(v / 35.0, 0.001, 1.0)) - 6.0
	joint += moved
	if joint > 26.0:
		joint = fmod(joint, 26.0)
		clack.pitch_scale = randf_range(0.9, 1.1)
		clack.play()

func sound_horn() -> void:
	horn.play()
