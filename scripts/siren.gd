## Police siren, the electronic kind on Cairo patrol cars: a slow "wail" (fast rise, long
## fall, 650 <-> 1450 Hz) twice, then a run of quick "yelps". A rounded square wave through a
## horn speaker: high-passed, a resonant peak around 1.6 kHz, driven into soft clipping. Built
## on a worker thread; `stream` is null until it's ready. Loops seamlessly (every cycle ends
## where it started).
extends RefCounted

const RATE := 22050
const WAIL := 3.4                # s per wail cycle
const WAILS := 2
const YELP := 0.3                # s per yelp
const YELPS := 8
const LO := 650.0
const HI := 1450.0

var stream: AudioStreamWAV
var _task := -1


func start() -> void:
	_task = WorkerThreadPool.add_task(func(): _done.call_deferred(_build()))


func finish() -> void:
	if _task != -1:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


func _done(wav: AudioStreamWAV) -> void:
	stream = wav


## Frequency at time t: wail rises in ~35% of its cycle (eased), falls slowly; yelps likewise, fast.
static func _freq(t: float) -> float:
	var wail_len := WAIL * WAILS
	var k: float
	if t < wail_len:
		k = fmod(t, WAIL) / WAIL
	else:
		k = fmod(t - wail_len, YELP) / YELP
	var u: float
	if k < 0.35:
		u = sin(k / 0.35 * PI * 0.5)                # quick spin-up
	else:
		u = pow(1.0 - (k - 0.35) / 0.65, 1.3)       # slower wind-down
	return lerpf(LO, HI, u)


static func _build() -> AudioStreamWAV:
	var total := WAIL * WAILS + YELP * YELPS
	var frames := int(total * RATE)
	var data := PackedByteArray()
	data.resize(frames * 2)
	var ph := 0.0
	# Filters: one-pole high-pass (~350 Hz) and a resonant band-pass (2-pole) for the horn.
	var hp_a := exp(-TAU * 350.0 / RATE)
	var hp_x := 0.0
	var hp_y := 0.0
	var f0 := 1600.0
	var q := 2.2
	var w0 := TAU * f0 / RATE
	var alpha := sin(w0) / (2.0 * q)
	var b0 := alpha
	var a0 := 1.0 + alpha
	var a1 := -2.0 * cos(w0)
	var a2 := 1.0 - alpha
	var x1 := 0.0
	var x2 := 0.0
	var y1 := 0.0
	var y2 := 0.0
	for i in frames:
		var t := float(i) / RATE
		ph = fmod(ph + _freq(t) / RATE, 1.0)
		var raw := tanh(3.5 * sin(ph * TAU))                     # rounded square
		hp_y = hp_a * (hp_y + raw - hp_x)
		hp_x = raw
		var bp := (b0 * hp_y - b0 * x2 - a1 * y1 - a2 * y2) / a0
		x2 = x1
		x1 = hp_y
		y2 = y1
		y1 = bp
		var s := hp_y * 0.55 + bp * 0.9
		data.encode_s16(i * 2, int(tanh(s * 1.6) * 0.5 * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = data
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = frames
	return wav
