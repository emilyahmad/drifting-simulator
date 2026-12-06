## A set of one-shot honks for the city traffic, all different: one-tone and two-tone horns from
## a deep 280 Hz to a little 700 Hz beeper, honked in different rhythms (one long blast,
## beep-beep, rapid toots, long-short...) at different tempos. Built in the background at load
## time from the player horn's tone; `sounds` fills in as they finish.
extends RefCounted

const Horn := preload("res://scripts/horn.gd")

const RATE := 22050
const COUNT := 14
const ATTACK := 0.008
const RELEASE := 0.03

# Horn pitches: [low, high] for a two-tone horn, [f] for a single tone.
const VOICES := [[280, 350], [310], [350, 440], [400, 500], [420, 530], [470], [480, 600],
		[520, 655], [560], [600, 760], [700, 880], [330, 415]]
# Rhythms: [sound, silence] pairs in seconds, before the tempo is applied.
const PATTERNS := [
	[[0.9, 0.0]],                                          # one long blast
	[[0.16, 0.12], [0.16, 0.0]],                           # beep-beep
	[[0.1, 0.08], [0.1, 0.08], [0.1, 0.0]],                # three quick ones
	[[0.5, 0.14], [0.14, 0.0]],                            # long-short
	[[0.14, 0.12], [0.65, 0.0]],                           # short-long
	[[0.07, 0.06], [0.07, 0.06], [0.07, 0.06], [0.07, 0.06], [0.07, 0.0]],   # rapid toots
	[[0.12, 0.1], [0.12, 0.1], [0.12, 0.1], [0.55, 0.0]],  # da-da-da daaa
	[[0.3, 0.2], [0.3, 0.2], [0.3, 0.0]],                  # three steady ones
	[[1.4, 0.0]],                                          # leaning on it
]

var sounds: Array[AudioStreamWAV] = []
var _task := -1


func start() -> void:
	Horn._build_table()
	_task = WorkerThreadPool.add_task(func():
		var rng := RandomNumberGenerator.new()
		rng.seed = 777
		for i in COUNT:
			var voice: Array = VOICES[i % VOICES.size()]
			var pattern: Array = PATTERNS[rng.randi() % PATTERNS.size()]
			var tempo := rng.randf_range(0.75, 1.35)
			_add.call_deferred(_build(voice, pattern, tempo)))


## Wait for the builder thread (call before freeing the owner).
func finish() -> void:
	if _task != -1:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


func _add(wav: AudioStreamWAV) -> void:
	sounds.append(wav)


static func _build(voice: Array, pattern: Array, tempo: float) -> AudioStreamWAV:
	var total := 0.0
	for seg in pattern:
		total += (seg[0] + seg[1]) * tempo
	var frames := int((total + RELEASE) * RATE)
	var data := PackedByteArray()
	data.resize(frames * 2)
	var table := Horn._table
	var tn := table.size()
	# Each note doubled slightly sharp for the shimmer of a real horn's two diaphragms.
	var voices := []
	for k in voice.size():
		voices.append([float(voice[k]), 0.5 if k == 0 else 0.42])
		voices.append([float(voice[k]) * 1.004, 0.32 if k == 0 else 0.28])
	var t0 := 0.0
	var spans := []
	for seg in pattern:
		spans.append([t0, t0 + seg[0] * tempo])
		t0 += (seg[0] + seg[1]) * tempo
	for i in frames:
		var t := float(i) / RATE
		var env := 0.0
		for sp in spans:
			if t >= sp[0] and t < sp[1] + RELEASE:
				var a := clampf((t - sp[0]) / ATTACK, 0.0, 1.0)
				var r := clampf(1.0 - (t - sp[1]) / RELEASE, 0.0, 1.0) if t > sp[1] else 1.0
				env = maxf(env, a * r)
		if env <= 0.0:
			continue
		var s := 0.0
		for v in voices:
			var ph := fmod(t * float(v[0]), 1.0)
			s += table[int(ph * tn) % tn] * float(v[1])
		data.encode_s16(i * 2, int(tanh(s * 0.7) * 0.5 * env * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = data
	return wav
