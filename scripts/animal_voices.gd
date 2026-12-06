## Dog and cat voices, synthesised the way an animal's voice works.
##
## Source: a glottal pulse train (a smooth open phase and a quick snap shut, differentiated by
## the mouth) whose pitch wobbles cycle to cycle (jitter), whose loudness wobbles too (shimmer),
## and which can fall into period doubling (alternate cycles longer and weaker: the rasp of a
## growl or a hoarse bark), plus breath noise strongest while the glottis is open and a short
## noise burst at the onset (the "tick" that makes a bark a bark). It goes through three resonant
## band-pass filters (the throat and mouth formants), each following its own contour over time.
## Cat trills ("mrrp", "prrt") are the pulse train chopped at ~30 Hz.
##
## Every sound is built from a description (contours as a few evenly spaced values) and then
## randomly varied (pitch, length, formants, contour) so each take differs. `build()` returns
## sets of AudioStreamWAV to pick from at random:
##   "bark": [voice 0..4] -> [singles, doubles, triples...]   big woof, ruff, yap, hoarse street
##                                                            dog, "wuff"
##   "growl", "whine" (whines and yelps), "meow" (six kinds), "yowl", "hiss": [streams]
## `build_pigeon()` is the pigeons' bank: "coo": [streams] ("roo-cu-cooo" and "coo-coo").
extends RefCounted

const RATE := 22050
const TP := 0.42                 # glottal pulse: fraction of the cycle spent opening...
const TN := 0.16                 # ...and closing (the rest it is shut)
const GAINS := [1.0, 0.65, 0.35]
const QS := [5.0, 7.0, 9.0]

const DEFAULTS := {
	"jit": 0.012, "shim": 0.06, "breath": 0.1, "sub": 0.0, "burst": 0.0, "burst_len": 0.01,
	"vib": Vector2.ZERO, "am": Vector2.ZERO, "am_end": 0.0, "attack": 0.008, "rel": 0.6,
	"dk": 0.0, "swell": 0.0,
}


## The whole voice bank. Takes a second or two: call it off the main thread.
static func build() -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = 909
	var out := {}
	var barks := []
	for v in 5:
		var base := _dog(v)
		var set := []
		for k in 3:
			set.append(_wav(_synth(_vary(base, rng), rng)))
		for k in 2:
			set.append(_wav(_run(base, 2, rng)))
		set.append(_wav(_run(base, 3, rng)))
		barks.append(set)
	out["bark"] = barks
	var growl := []
	for k in 3:
		growl.append(_wav(_synth(_vary(_growl(), rng), rng)))
	out["growl"] = growl
	var whine := []
	for k in 3:
		whine.append(_wav(_synth(_vary(_whine(), rng), rng)))
		whine.append(_wav(_synth(_vary(_yelp(), rng), rng)))
	out["whine"] = whine
	var meow := []
	for m in [[_meow_long(), 3], [_meow_short(), 3], [_meow_kitten(), 2], [_meow_maow(), 3], [_meow_mrrp(), 2], [_meow_chirp(), 2]]:
		for k in int(m[1]):
			meow.append(_wav(_synth(_vary(m[0], rng), rng)))
	out["meow"] = meow
	var yowl := []
	for k in 3:
		yowl.append(_wav(_synth(_vary(_yowl(), rng), rng)))
	out["yowl"] = yowl
	var hiss := []
	for k in 3:
		hiss.append(_wav(_hiss(rng.randf_range(0.5, 0.9), rng.randf_range(4800.0, 6800.0), rng)))
	out["hiss"] = hiss
	return out


## Pigeon coos: a soft, breathy "oo" vowel, a purr-like onset and a long falling note.
static func build_pigeon() -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4545
	var coos := []
	for k in 4:      # "roo-cu-cooo"
		var roo := _vary(_mk([380, 470, 450], [320, 380, 360], [760, 850, 820], [2400, 2400, 2400], 0.16,
				{"breath": 0.15, "jit": 0.02, "am": Vector2(24, 0.5), "am_end": 1.0, "attack": 0.02, "rel": 0.55}), rng)
		var cu := _vary(_mk([520, 610], [380, 420], [900, 1000], [2400, 2400], 0.08,
				{"breath": 0.12, "attack": 0.01, "rel": 0.5}), rng)
		var coo := _vary(_mk([440, 520, 500, 420, 380], [350, 420, 400, 360, 330], [800, 900, 860, 800, 760], [2400, 2400, 2400, 2400, 2400], 0.55,
				{"breath": 0.12, "jit": 0.015, "sub": 0.05, "vib": Vector2(5, 0.02), "attack": 0.05, "rel": 0.6, "swell": 0.25}), rng)
		coos.append(_wav(_sequence([roo, cu, coo], [0.05, 0.04], rng)))
	for k in 4:      # "coo-coo"
		var a := _vary(_mk([430, 510, 470, 390], [350, 410, 380, 340], [800, 880, 830, 780], [2400, 2400, 2400, 2400], 0.38,
				{"breath": 0.12, "jit": 0.015, "vib": Vector2(5, 0.02), "attack": 0.04, "rel": 0.6, "swell": 0.3}), rng)
		var b := _vary(_mk([400, 480, 440, 360], [340, 400, 370, 330], [780, 860, 810, 760], [2400, 2400, 2400, 2400], 0.45,
				{"breath": 0.14, "jit": 0.018, "vib": Vector2(5, 0.02), "attack": 0.04, "rel": 0.62, "swell": 0.3}), rng)
		coos.append(_wav(_sequence([a, b], [0.1], rng)))
	return {"coo": coos}


# --- Voice descriptions -------------------------------------------------------------------

static func _mk(f0: Array, f1: Array, f2: Array, f3: Array, dur: float, o := {}) -> Dictionary:
	var d := DEFAULTS.duplicate()
	d["f0"] = f0
	d["f1"] = f1
	d["f2"] = f2
	d["f3"] = f3
	d["dur"] = dur
	d.merge(o, true)
	return d


static func _dog(v: int) -> Dictionary:
	match v:
		0:   # big dog: a deep, chesty "woof"
			return _mk([105, 150, 130, 85], [450, 720, 650, 480], [950, 1150, 1050, 850], [2300, 2400, 2300, 2100], 0.30,
				{"breath": 0.4, "jit": 0.03, "shim": 0.12, "sub": 0.15, "burst": 0.8, "burst_len": 0.012, "attack": 0.004, "rel": 0.45, "dk": 2.2})
		1:   # medium dog: "ruff"
			return _mk([220, 310, 270, 170], [600, 880, 800, 560], [1350, 1650, 1500, 1250], [2700, 2800, 2700, 2500], 0.20,
				{"breath": 0.4, "jit": 0.035, "shim": 0.12, "sub": 0.1, "burst": 0.9, "burst_len": 0.008, "attack": 0.004, "rel": 0.45, "dk": 2.5})
		2:   # small dog: a sharp "yap"
			return _mk([430, 640, 600, 380], [850, 1150, 1050, 800], [2000, 2400, 2250, 1900], [3300, 3500, 3300, 3100], 0.13,
				{"breath": 0.25, "jit": 0.02, "shim": 0.08, "burst": 0.6, "burst_len": 0.006, "attack": 0.003, "rel": 0.5, "dk": 2.0})
		3:   # hoarse street dog: breathy, raspy
			return _mk([170, 260, 210, 130], [520, 820, 740, 500], [1200, 1500, 1350, 1100], [2500, 2600, 2500, 2300], 0.24,
				{"breath": 0.6, "jit": 0.07, "shim": 0.2, "sub": 0.4, "burst": 1.0, "burst_len": 0.014, "attack": 0.004, "rel": 0.45, "dk": 2.0})
		_:   # "wuff": the mouth opens through the bark
			return _mk([190, 260, 230, 150], [380, 560, 850, 700], [850, 1050, 1350, 1200], [2300, 2400, 2600, 2500], 0.26,
				{"breath": 0.35, "jit": 0.03, "shim": 0.1, "sub": 0.2, "burst": 0.7, "burst_len": 0.01, "attack": 0.005, "rel": 0.5, "dk": 1.8})


static func _growl() -> Dictionary:
	return _mk([75, 85, 70, 80, 65], [380, 420, 360, 400, 340], [800, 900, 850, 820, 780], [2000, 2100, 2000, 2050, 1950], 0.9,
		{"breath": 0.45, "jit": 0.08, "shim": 0.25, "sub": 0.7, "am": Vector2(26, 0.55), "am_end": 1.0, "attack": 0.06, "rel": 0.75})


static func _whine() -> Dictionary:
	return _mk([650, 900, 1150, 1000, 820], [700, 800, 900, 800, 700], [1900, 2200, 2600, 2400, 2000], [3200, 3400, 3600, 3400, 3200], 0.8,
		{"breath": 0.08, "jit": 0.008, "shim": 0.03, "vib": Vector2(6, 0.035), "attack": 0.05, "rel": 0.6, "swell": 0.3})


static func _yelp() -> Dictionary:
	return _mk([700, 1300, 1100, 800], [800, 1100, 1000, 800], [2100, 2600, 2400, 2000], [3400, 3600, 3400, 3200], 0.16,
		{"breath": 0.12, "jit": 0.02, "attack": 0.005, "rel": 0.5, "dk": 1.5})


static func _meow_long() -> Dictionary:   # a long "mi-aaa-ow"
	return _mk([400, 520, 640, 620, 560, 380], [350, 500, 900, 880, 600, 430], [2400, 2000, 1550, 1500, 1100, 850],
		[3000, 2900, 2700, 2650, 2550, 2500], 0.95,
		{"breath": 0.1, "jit": 0.012, "vib": Vector2(5.5, 0.02), "attack": 0.05, "rel": 0.72, "swell": 0.3})


static func _meow_short() -> Dictionary:  # a short "mew"
	return _mk([500, 680, 720, 540], [450, 800, 850, 600], [2300, 1800, 1600, 1100], [3000, 2800, 2700, 2500], 0.38,
		{"breath": 0.1, "attack": 0.03, "rel": 0.55, "swell": 0.35})


static func _meow_kitten() -> Dictionary:
	return _mk([850, 1150, 1250, 950], [500, 850, 950, 700], [2800, 2400, 2200, 1800], [3600, 3500, 3400, 3200], 0.42,
		{"breath": 0.08, "jit": 0.01, "vib": Vector2(7, 0.015), "attack": 0.03, "rel": 0.6, "swell": 0.3})


static func _meow_maow() -> Dictionary:   # a complaining, demanding "maow"
	return _mk([350, 480, 520, 420, 300], [600, 850, 950, 750, 520], [1600, 1450, 1350, 1100, 900], [2700, 2600, 2600, 2500, 2400], 0.72,
		{"breath": 0.25, "jit": 0.03, "shim": 0.12, "sub": 0.1, "attack": 0.04, "rel": 0.65, "swell": 0.3})


static func _meow_mrrp() -> Dictionary:   # "mrrp?": a trill into a rising note
	return _mk([380, 400, 430, 520, 600], [500, 550, 650, 800, 850], [1200, 1300, 1450, 1700, 1800], [2600, 2650, 2700, 2750, 2800], 0.38,
		{"jit": 0.015, "am": Vector2(26, 0.75), "am_end": 0.45, "attack": 0.02, "rel": 0.6})


static func _meow_chirp() -> Dictionary:  # "prrt": a quick greeting trill
	return _mk([430, 500, 560, 520], [550, 700, 800, 700], [1500, 1700, 1900, 1700], [2700, 2800, 2900, 2800], 0.26,
		{"am": Vector2(32, 0.7), "am_end": 0.8, "attack": 0.015, "rel": 0.6})


static func _yowl() -> Dictionary:        # a long, harsh, wavering cry
	return _mk([450, 560, 680, 660, 600, 420], [650, 800, 900, 850, 780, 550], [1250, 1350, 1250, 1150, 1050, 900],
		[2500, 2550, 2500, 2450, 2400, 2300], 1.2,
		{"breath": 0.22, "jit": 0.025, "shim": 0.1, "sub": 0.15, "vib": Vector2(5, 0.045), "attack": 0.08, "rel": 0.75, "swell": 0.25})


## A fresh take of a description: pitch, length, formants and contour all nudged at random.
static func _vary(d: Dictionary, rng: RandomNumberGenerator, amt := 1.0) -> Dictionary:
	var v := d.duplicate()
	var pf := exp(rng.randfn(0.0, 0.06 * amt))
	var ff := exp(rng.randfn(0.0, 0.05 * amt))
	v["dur"] = float(d["dur"]) * exp(rng.randfn(0.0, 0.1 * amt))
	for key in ["f0", "f1", "f2", "f3"]:
		var scale_all := pf if key == "f0" else ff
		var arr := []
		for val in d[key]:
			arr.append(float(val) * scale_all * exp(rng.randfn(0.0, 0.035 * amt)))
		v[key] = arr
	v["breath"] = clampf(float(d["breath"]) * exp(rng.randfn(0.0, 0.2 * amt)), 0.0, 0.9)
	return v


## Several sounds one after another, with the given gaps (s) between them.
static func _sequence(parts: Array, gaps: Array, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for k in parts.size():
		if k > 0:
			out.append_array(PackedFloat32Array(range(int(float(gaps[k - 1]) * RATE)).map(func(_i): return 0.0)))
		out.append_array(_synth(parts[k], rng))
	return out


## A run of `count` barks: each its own take, each a little lower and shorter than the last.
static func _run(base: Dictionary, count: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for k in count:
		var d := _vary(base, rng, 1.3)
		var drop := pow(0.96, k)
		d["f0"] = (d["f0"] as Array).map(func(x): return float(x) * drop)
		d["dur"] = float(d["dur"]) * pow(0.92, k)
		if k > 0:
			out.append_array(PackedFloat32Array(range(int(rng.randf_range(0.07, 0.16) * RATE)).map(func(_i): return 0.0)))
		out.append_array(_synth(d, rng))
	return out


# --- Synthesis ----------------------------------------------------------------------------

## Piecewise-smooth value of a contour (values spread evenly over x = 0..1).
static func _curve(pts: PackedFloat32Array, x: float) -> float:
	var n := pts.size() - 1
	var p := clampf(x, 0.0, 1.0) * n
	var i := mini(int(p), n - 1)
	return lerpf(pts[i], pts[i + 1], smoothstep(0.0, 1.0, p - i))


static func _synth(d: Dictionary, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var dur: float = d["dur"]
	var n := int(dur * RATE)
	var f0 := PackedFloat32Array(d["f0"])
	var jit: float = d["jit"]
	var shim: float = d["shim"]
	var breath: float = d["breath"]
	var sub: float = d["sub"]
	var burst: float = d["burst"]
	var burst_len: float = d["burst_len"]
	var vib: Vector2 = d["vib"]
	var am: Vector2 = d["am"]
	var am_end: float = d["am_end"]
	var src := PackedFloat32Array()
	src.resize(n)
	var ph := 0.0
	var f_cycle := 1.0
	var a_cycle := 1.0
	var cyc := 0
	var prev_g := 0.0
	for i in n:
		var x := float(i) / n
		var t := float(i) / RATE
		var f := _curve(f0, x)
		if vib.y > 0.0:
			f *= 1.0 + vib.y * sin(TAU * vib.x * t)
		f *= f_cycle
		ph += f / RATE
		if ph >= 1.0:
			ph -= 1.0
			cyc += 1
			f_cycle = 1.0 + rng.randfn(0.0, jit)
			a_cycle = maxf(1.0 + rng.randfn(0.0, shim), 0.2)
			if sub > 0.0 and cyc % 2 == 1:      # period doubling: every other cycle longer and weaker
				f_cycle *= 1.0 - sub * 0.3
				a_cycle *= 1.0 - sub * 0.5
		var g := 0.0
		if ph < TP:
			g = 0.5 * (1.0 - cos(PI * ph / TP))
		elif ph < TP + TN:
			g = cos(PI * 0.5 * (ph - TP) / TN)
		var voiced := (g - prev_g) * (RATE / maxf(f, 40.0)) * 0.15 * a_cycle
		prev_g = g
		var s := voiced * (1.0 - breath * 0.6) + rng.randf_range(-1.0, 1.0) * breath * (0.3 + 0.7 * g)
		if burst > 0.0 and t < burst_len * 3.0:
			s += rng.randf_range(-1.0, 1.0) * burst * exp(-t / burst_len)
		if am.y > 0.0 and x < am_end:
			var fade := 1.0 - smoothstep(maxf(am_end - 0.12, 0.0), am_end, x)
			s *= 1.0 - am.y * fade * (0.5 + 0.5 * sin(TAU * am.x * t))
		src[i] = s
	var res := PackedFloat32Array()
	res.resize(n)
	var keys := ["f1", "f2", "f3"]
	for k in 3:
		var fc := PackedFloat32Array(d[keys[k]])
		var q: float = QS[k]
		var gain: float = GAINS[k]
		var x1 := 0.0
		var x2 := 0.0
		var y1 := 0.0
		var y2 := 0.0
		var b0 := 0.0
		var a0 := 1.0
		var a1 := 0.0
		var a2 := 0.0
		for i in n:
			if i % 16 == 0:
				var w0 := TAU * minf(_curve(fc, float(i) / n), RATE * 0.45) / RATE
				var al := sin(w0) / (2.0 * q)
				b0 = al
				a0 = 1.0 + al
				a1 = -2.0 * cos(w0)
				a2 = 1.0 - al
			var xin := src[i]
			var y := (b0 * xin - b0 * x2 - a1 * y1 - a2 * y2) / a0
			x2 = x1
			x1 = xin
			y2 = y1
			y1 = y
			res[i] += y * gain
	return _finish(res, d)


## Envelope, DC removal and normalising.
static func _finish(res: PackedFloat32Array, d: Dictionary) -> PackedFloat32Array:
	var n := res.size()
	var dur: float = d["dur"]
	var attack: float = d["attack"]
	var rel: float = d["rel"]
	var dk: float = d["dk"]
	var swell: float = d["swell"]
	var peak := 0.001
	var hp_x := 0.0
	var hp_y := 0.0
	for i in n:
		var x := float(i) / n
		var env := minf(x * dur / attack, 1.0) * (1.0 - smoothstep(rel, 1.0, x)) * exp(-dk * x)
		env *= (1.0 - swell) + swell * sin(PI * x)
		var s := res[i] * env
		hp_y = s - hp_x + 0.995 * hp_y
		hp_x = s
		res[i] = hp_y
		peak = maxf(peak, absf(hp_y))
	var tail := mini(int(0.004 * RATE), n)
	for i in n:
		var s := tanh(res[i] / peak * 1.3) * 0.8
		if i >= n - tail:
			s *= float(n - i) / tail
		res[i] = s
	return res


## A cat's hiss: band-passed noise with an initial spit, a ragged sustain and a fade.
static func _hiss(dur: float, centre: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var res := PackedFloat32Array()
	res.resize(n)
	var flutter_ph := rng.randf() * TAU
	var flutter_hz := rng.randf_range(6.0, 11.0)
	for k in 2:
		var q := 1.2
		var w0 := TAU * (centre if k == 0 else centre * 1.5) / RATE
		var al := sin(w0) / (2.0 * q)
		var b0 := al
		var a0 := 1.0 + al
		var a1 := -2.0 * cos(w0)
		var a2 := 1.0 - al
		var x1 := 0.0
		var x2 := 0.0
		var y1 := 0.0
		var y2 := 0.0
		for i in n:
			var xin := rng.randf_range(-1.0, 1.0)
			var y := (b0 * xin - b0 * x2 - a1 * y1 - a2 * y2) / a0
			x2 = x1
			x1 = xin
			y2 = y1
			y1 = y
			res[i] += y * (1.0 if k == 0 else 0.6)
	var peak := 0.001
	for i in n:
		var x := float(i) / n
		var t := float(i) / RATE
		var env := minf(t / 0.02, 1.0) * (1.0 - smoothstep(0.55, 1.0, x))
		env *= 1.0 + 0.5 * exp(-t / 0.04)          # the spit at the start
		env *= 0.75 + 0.25 * sin(flutter_ph + TAU * flutter_hz * t)
		res[i] *= env
		peak = maxf(peak, absf(res[i]))
	for i in n:
		res[i] = res[i] / peak * 0.7
	return res


static func _wav(buf: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(buf.size() * 2)
	for i in buf.size():
		data.encode_s16(i * 2, int(clampf(buf[i], -1.0, 1.0) * 32000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.data = data
	return wav
