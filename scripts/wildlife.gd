## Desert wildlife and the birds of Cairo (low-poly, PS2 style):
##   Camels: tourist camels by the pyramids in bright tasselled saddles (some kneeling, some led
##     about by their camel men), a camel train plodding single file across the plateau behind its
##     driver, and a few loose ones grazing. Speed at one and it lumbers off at a grumbling trot.
##   Black kites circling high over the city, wings held flat, a flap now and then.
##   Pigeon flocks wheeling over the rooftops - Cairo's pigeon towers let them out to fly.
##   Pigeons on the pavements along the streets: strutting with a bobbing head, pecking, looking
##     about, cooing now and then. A car comes (yours or anyone's), and the whole lot burst up in
##     a clatter of wings and scatter.
##   White egrets standing on the Nile quays; they lift off and cross the river if you come by.
## All of it lives around the player and is recycled as you drive.
extends Node3D

const PS2 := preload("res://scripts/ps2.gd")
const AnimalVoices := preload("res://scripts/animal_voices.gd")

const SEE := 260.0
const KITES := 8
const FLOCKS := 5
const FLOCK_SIZE := 12
const PECKERS := 12             # groups of pigeons on the ground...
const PECK_SIZE := 7            # ...this many in each
const PAVE_STEP := 16.0         # m between candidate pavement spots along a street
const PAVE_CELL := 48.0
const COO_RANGE := 45.0         # m: ground pigeons only coo when you're this close
const EGRETS := 12
const CAMELS_LOOSE := 7
const CAMEL_TRAIN := 5
const TOURIST_CAMELS := 8
const NEAR := 30.0              # ground pigeons appear this far out...
const FAR := 120.0              # ...to this
const FLUSH := 10.0             # m: a moving car this close sends them up
const CAMEL_SPOOK := 14.0

var map: Node3D
var player: Node3D
var traffic: Node

var _rng := RandomNumberGenerator.new()
var _mats := {}
var _boxes := {}
var _t := 0.0
var _kites: Array[Dictionary] = []
var _flocks: Array[Dictionary] = []
var _peckers: Array[Dictionary] = []
var _egrets: Array[Dictionary] = []
var _camels: Array[Dictionary] = []
var _train := {}
var _flap_sfx: AudioStreamWAV
var _coos: Array = []
var _pave := {}                  # Vector2i cell -> PackedVector2Array of pavement spots beside streets


func _ready() -> void:
	_rng.seed = 3131
	_flap_sfx = _flap_sound()
	_coos = AnimalVoices.build_pigeon()["coo"]
	_build_pavements()
	for i in KITES:
		var b := _bird("kite")
		_kites.append({"b": b, "centre": Vector2.ZERO, "r": _rng.randf_range(30.0, 70.0), "h": _rng.randf_range(45.0, 90.0),
				"speed": _rng.randf_range(0.12, 0.22) * (1.0 if _rng.randf() < 0.5 else -1.0), "ang": _rng.randf() * TAU, "live": false})
	for f in FLOCKS:
		var birds: Array = []
		for i in FLOCK_SIZE:
			birds.append({"b": _bird("pigeon"), "off": Vector3(_rng.randf_range(-6, 6), _rng.randf_range(-2.5, 2.5), _rng.randf_range(-6, 6)),
					"ph": _rng.randf() * TAU})
		_flocks.append({"birds": birds, "centre": Vector2.ZERO, "r": _rng.randf_range(35.0, 60.0), "h": _rng.randf_range(22.0, 40.0),
				"ang": _rng.randf() * TAU, "speed": _rng.randf_range(0.2, 0.3) * (1.0 if _rng.randf() < 0.5 else -1.0), "live": false})
	for g in PECKERS:
		var birds: Array = []
		for i in PECK_SIZE:
			birds.append({"b": _pigeon(), "pos": Vector3.ZERO, "vel": Vector3.ZERO, "yaw": 0.0, "ph": _rng.randf() * TAU,
					"mode": "peck", "mt": _rng.randf_range(0.2, 2.0), "gait": _rng.randf() * TAU})
		var sfx := AudioStreamPlayer3D.new()
		sfx.stream = _flap_sfx
		sfx.unit_size = 5.0
		sfx.max_distance = 50.0
		add_child(sfx)
		var coo := AudioStreamPlayer3D.new()
		coo.unit_size = 4.0
		coo.max_distance = COO_RANGE
		coo.volume_db = -7.0
		add_child(coo)
		_peckers.append({"birds": birds, "centre": Vector2.ZERO, "state": "off", "t": 0.0, "sfx": sfx,
				"coo": coo, "coo_t": _rng.randf_range(2.0, 8.0)})
	for i in EGRETS:
		_egrets.append({"b": _bird("egret"), "pos": Vector3.ZERO, "state": "off", "t": 0.0, "from": Vector3.ZERO, "to": Vector3.ZERO, "yaw": 0.0})
	_build_camels()


# --- Birds --------------------------------------------------------------------------------------

## A bird: body, head, tail and two wing pivots; faces -Z, origin at its middle.
func _bird(kind: String) -> Dictionary:
	var n := Node3D.new()
	n.visible = false
	add_child(n)
	var body: Color
	var wing: Color
	var head: Color
	var k := 1.0
	match kind:
		"kite":
			body = Color(0.4, 0.3, 0.22)
			wing = Color(0.3, 0.22, 0.17)
			head = Color(0.6, 0.52, 0.42)
			k = 2.4
		"egret":
			body = Color(0.96, 0.96, 0.94)
			wing = Color(0.92, 0.92, 0.9)
			head = Color(0.96, 0.96, 0.94)
			k = 1.6
		_:
			var grey := _rng.randf_range(0.85, 1.1)
			body = Color(0.5, 0.52, 0.58) * grey
			wing = Color(0.62, 0.64, 0.7) * grey
			head = Color(0.36, 0.4, 0.46) * grey
	_box(n, Vector3(0.12, 0.11, 0.3) * k, Vector3.ZERO, body)
	_box(n, Vector3(0.08, 0.08, 0.09) * k, Vector3(0, 0.05, -0.17) * k, head)
	_box(n, Vector3(0.1, 0.02, 0.12) * k, Vector3(0, 0, 0.2) * k, wing.darkened(0.2))
	if kind == "egret":
		_box(n, Vector3(0.03, 0.03, 0.1) * k, Vector3(0, 0.05, -0.26) * k, Color(0.9, 0.75, 0.2))     # bill
		_box(n, Vector3(0.05, 0.2, 0.05) * k, Vector3(0, 0.1, -0.13) * k, body)                        # neck
	var legs: Array = []
	if kind != "kite":
		for s in [-0.03, 0.03]:
			legs.append(_box(n, Vector3(0.015, 0.12, 0.015) * k, Vector3(s * k, -0.1 * k, 0.02), Color(0.7, 0.35, 0.35) if kind == "pigeon" else Color(0.15, 0.15, 0.15)))
	var wings: Array = []
	for s in [-1.0, 1.0]:
		var pv := Node3D.new()
		pv.position = Vector3(s * 0.05 * k, 0.03 * k, 0)
		n.add_child(pv)
		_box(pv, Vector3(0.24, 0.015, 0.14) * k, Vector3(s * 0.12 * k, 0, 0), wing)
		_box(pv, Vector3(0.18, 0.015, 0.09) * k, Vector3(s * 0.32 * k, 0, 0.02 * k), wing.darkened(0.25))
		wings.append(pv)
	return {"node": n, "wings": wings, "legs": legs, "k": k}


## A ground pigeon, the same rig as _bird (wings, legs) but properly built: plump breast, glossy
## neck, a head on its own pivot (it bobs and pecks), beak and eyes, barred wings folded on its
## back (swapped for spread ones in flight), tail and pink feet. Mostly blue-grey, some dark,
## pale or brown.
func _pigeon() -> Dictionary:
	var n := Node3D.new()
	n.visible = false
	n.scale = Vector3.ONE * 1.15
	add_child(n)
	var roll := _rng.randf()
	var body: Color
	var wing: Color
	var head: Color
	var bar: Color
	var neck: Color
	if roll < 0.6:
		body = Color(0.52, 0.55, 0.62)
		wing = Color(0.6, 0.63, 0.7)
		head = Color(0.4, 0.43, 0.5)
		bar = Color(0.2, 0.21, 0.25)
		neck = Color(0.22, 0.5, 0.42)
	elif roll < 0.75:
		body = Color(0.26, 0.27, 0.3)
		wing = Color(0.3, 0.31, 0.35)
		head = Color(0.2, 0.21, 0.24)
		bar = Color(0.12, 0.12, 0.14)
		neck = Color(0.3, 0.4, 0.35)
	elif roll < 0.87:
		body = Color(0.86, 0.86, 0.84)
		wing = Color(0.7, 0.7, 0.72)
		head = Color(0.8, 0.8, 0.78)
		bar = Color(0.45, 0.45, 0.5)
		neck = Color(0.5, 0.6, 0.55)
	else:
		body = Color(0.5, 0.34, 0.28)
		wing = Color(0.58, 0.4, 0.32)
		head = Color(0.4, 0.28, 0.24)
		bar = Color(0.3, 0.2, 0.17)
		neck = Color(0.4, 0.45, 0.35)
	var g := _rng.randf_range(0.92, 1.08)
	body *= g
	wing *= g
	_box(n, Vector3(0.13, 0.12, 0.26), Vector3.ZERO, body)
	_box(n, Vector3(0.12, 0.13, 0.1), Vector3(0, 0.02, -0.11), body.lightened(0.08))          # puffed breast
	_box(n, Vector3(0.09, 0.02, 0.14), Vector3(0, -0.01, 0.2), bar)                            # tail
	_box(n, Vector3(0.075, 0.09, 0.07), Vector3(0, 0.075, -0.14), neck)                        # glossy neck
	var hp := Node3D.new()                                                                       # head pivot
	hp.position = Vector3(0, 0.115, -0.17)
	n.add_child(hp)
	_box(hp, Vector3(0.06, 0.055, 0.07), Vector3(0, 0, -0.01), head)
	_box(hp, Vector3(0.016, 0.014, 0.035), Vector3(0, -0.005, -0.055), Color(0.25, 0.22, 0.2))  # beak
	_box(hp, Vector3(0.02, 0.018, 0.012), Vector3(0, 0.004, -0.04), Color(0.9, 0.9, 0.88))      # cere
	for s in [-1.0, 1.0]:
		_box(hp, Vector3(0.012, 0.014, 0.014), Vector3(s * 0.031, 0.008, -0.02), Color(0.95, 0.5, 0.1))   # eyes
	var legs: Array = []
	for s in [-0.03, 0.03]:
		var leg := _box(n, Vector3(0.016, 0.1, 0.016), Vector3(s, -0.1, 0.02), Color(0.78, 0.32, 0.34))
		_box(leg, Vector3(0.04, 0.01, 0.05), Vector3(0, -0.055, -0.015), Color(0.78, 0.32, 0.34))
		legs.append(leg)
	# Folded wings along the back (barred), and spread ones for flight.
	var folded := Node3D.new()
	n.add_child(folded)
	for s in [-1.0, 1.0]:
		_box(folded, Vector3(0.04, 0.06, 0.2), Vector3(s * 0.062, 0.012, 0.04), wing)
		_box(folded, Vector3(0.042, 0.062, 0.012), Vector3(s * 0.062, 0.012, 0.0), bar)
		_box(folded, Vector3(0.042, 0.062, 0.012), Vector3(s * 0.062, 0.012, 0.055), bar)
	var wings: Array = []
	for s in [-1.0, 1.0]:
		var pv := Node3D.new()
		pv.position = Vector3(s * 0.05, 0.03, 0)
		pv.visible = false
		n.add_child(pv)
		_box(pv, Vector3(0.24, 0.015, 0.14), Vector3(s * 0.12, 0, 0), wing)
		_box(pv, Vector3(0.18, 0.015, 0.09), Vector3(s * 0.32, 0, 0.02), wing.darkened(0.25))
		_box(pv, Vector3(0.24, 0.016, 0.02), Vector3(s * 0.12, 0, 0.02), bar)
		wings.append(pv)
	return {"node": n, "wings": wings, "legs": legs, "k": 1.15, "head": hp, "folded": folded}


## Head pose: `dip` 0..1 is a peck, `bob` the forward-and-back strut of a walking pigeon.
func _head(b: Dictionary, dip: float, bob: float) -> void:
	var hp: Node3D = b.get("head")
	if hp == null:
		return
	hp.rotation.x = -dip * 0.9
	hp.position = Vector3(0, 0.115 - dip * 0.05, -0.17 - dip * 0.04 + bob)


func _flap(b: Dictionary, amount: float, rate: float, ph: float) -> void:
	_spread(b, true)
	var a := sin(_t * rate + ph) * amount
	(b.wings[0] as Node3D).rotation.z = a
	(b.wings[1] as Node3D).rotation.z = -a


## Detailed pigeons swap between folded wings (on the ground) and spread ones (in the air).
func _spread(b: Dictionary, on: bool) -> void:
	var f: Node3D = b.get("folded")
	if f == null or f.visible != on:
		return
	f.visible = not on
	for w in b.wings:
		(w as Node3D).visible = on


func _fold(b: Dictionary) -> void:
	_spread(b, false)
	_head(b, 0.0, 0.0)
	(b.wings[0] as Node3D).rotation.z = -0.25
	(b.wings[1] as Node3D).rotation.z = 0.25


func _set_legs(b: Dictionary, on: bool) -> void:
	for l in b.legs:
		(l as Node3D).visible = on


func _ring_spot(pp: Vector2, lo: float, hi: float) -> Vector2:
	var a := _rng.randf() * TAU
	return pp + Vector2(cos(a), sin(a)) * _rng.randf_range(lo, hi)


func _update_kites(delta: float, pp: Vector2) -> void:
	for k in _kites:
		if not k.live or (k.centre as Vector2).distance_to(pp) > 380.0:
			k.centre = _ring_spot(pp, 40.0, 300.0)
			k.live = true
			(k.b.node as Node3D).visible = true
		k.ang += k.speed * delta
		var ang: float = k.ang
		var p: Vector2 = (k.centre as Vector2) + Vector2(cos(ang), sin(ang)) * float(k.r)
		var node: Node3D = k.b.node
		node.position = Vector3(p.x, k.h + sin(ang * 2.0) * 3.0, p.y)
		var tangent := Vector2(-sin(ang), cos(ang)) * signf(k.speed)
		node.rotation = Vector3(0, atan2(-tangent.x, -tangent.y), -0.3 * signf(k.speed))
		# Soaring: wings flat with the tips raised a touch, now and then a few slow beats.
		if fmod(_t * 0.4 + ang, 5.0) < 0.9:
			_flap(k.b, 0.45, 6.0, 0.0)
		else:
			(k.b.wings[0] as Node3D).rotation.z = 0.08
			(k.b.wings[1] as Node3D).rotation.z = -0.08


func _update_flocks(delta: float, pp: Vector2) -> void:
	for f in _flocks:
		if not f.live or (f.centre as Vector2).distance_to(pp) > 320.0:
			f.centre = _ring_spot(pp, 40.0, 220.0)
			f.live = true
			for e in f.birds:
				(e.b.node as Node3D).visible = true
		f.ang += f.speed * delta
		var ang: float = f.ang
		# A wheeling loop that wanders, the whole flock banking together.
		var r: float = f.r * (1.0 + 0.3 * sin(ang * 0.7))
		var c := (f.centre as Vector2) + Vector2(cos(ang), sin(ang * 2.0) * 0.6) * r
		var tangent := Vector2(-sin(ang), cos(ang * 2.0) * 1.2).normalized() * signf(f.speed)
		var yaw := atan2(-tangent.x, -tangent.y)
		var basis := Basis(Vector3.UP, yaw)
		for e in f.birds:
			var off: Vector3 = e.off
			var wob := Vector3(sin(_t * 1.3 + e.ph), sin(_t * 1.7 + e.ph) * 0.5, cos(_t * 1.1 + e.ph)) * 1.2
			var node: Node3D = e.b.node
			node.position = Vector3(c.x, f.h, c.y) + basis * (off + wob)
			node.rotation = Vector3(0, yaw, -0.4 * signf(f.speed))
			_flap(e.b, 0.7, 16.0, e.ph)


func _update_peckers(delta: float, pp: Vector2, cars: Array) -> void:
	for g in _peckers:
		var c: Vector2 = g.centre
		match g.state:
			"off":
				var spot := _pavement_spot(pp, NEAR, FAR) if _rng.randf() < 0.8 else Vector2.INF
				if spot == Vector2.INF:
					spot = _ring_spot(pp, NEAR, FAR)
				if not map.is_occupied(spot) and absf(spot.x) < map.half - 30.0 and absf(spot.y) < map.half - 30.0:
					g.centre = spot
					g.state = "ground"
					g.coo_t = _rng.randf_range(2.0, 9.0)
					for e in g.birds:
						var o := Vector2(_rng.randf_range(-2.5, 2.5), _rng.randf_range(-2.5, 2.5))
						e.pos = Vector3(spot.x + o.x, 0.18, spot.y + o.y)
						e.yaw = _rng.randf() * TAU
						var node: Node3D = e.b.node
						node.visible = true
						node.position = e.pos
						node.rotation = Vector3(0, e.yaw, 0)
						_fold(e.b)
						_set_legs(e.b, true)
			"ground":
				# Pottering about: each one pecks, struts a few steps (head bobbing) or looks around.
				for e in g.birds:
					_pigeon_step(e, g, delta)
				g.coo_t -= delta
				if g.coo_t <= 0.0:
					g.coo_t = _rng.randf_range(5.0, 14.0)
					var cp: AudioStreamPlayer3D = g.coo
					if c.distance_to(pp) < COO_RANGE and not cp.playing and not _coos.is_empty():
						var who: Dictionary = g.birds[_rng.randi() % g.birds.size()]
						cp.global_position = who.pos
						cp.stream = _coos[_rng.randi() % _coos.size()]
						cp.pitch_scale = _rng.randf_range(0.9, 1.12)
						cp.play()
				var spooked := false
				for cv in cars:
					if (cv[0] as Vector2).distance_to(c) < FLUSH + (cv[1] as Vector2).length() * 0.4 and (cv[1] as Vector2).length() > 2.0:
						spooked = true
						break
				if spooked:
					g.state = "flush"
					g.t = 0.0
					(g.sfx as AudioStreamPlayer3D).global_position = Vector3(c.x, 0.5, c.y)
					(g.sfx as AudioStreamPlayer3D).pitch_scale = _rng.randf_range(0.9, 1.15)
					(g.sfx as AudioStreamPlayer3D).play()
					var away := Vector2.from_angle(_rng.randf() * TAU)
					for e in g.birds:
						var dir := away.rotated(_rng.randf_range(-1.2, 1.2))
						e.vel = Vector3(dir.x * _rng.randf_range(4.0, 7.0), _rng.randf_range(4.5, 7.5), dir.y * _rng.randf_range(4.0, 7.0))
						e.yaw = atan2(-e.vel.x, -e.vel.z)
						_set_legs(e.b, false)
						_head(e.b, 0.0, 0.0)
				elif c.distance_to(pp) > FAR + 60.0:
					_hide_group(g)
			"flush":
				g.t += delta
				for e in g.birds:
					var v: Vector3 = e.vel
					v.y = maxf(v.y - 2.0 * delta, 1.2)       # climbing out, levelling off
					e.vel = v
					e.pos = (e.pos as Vector3) + v * delta
					var node: Node3D = e.b.node
					node.position = e.pos
					node.rotation = Vector3(-0.35, e.yaw, 0)
					_flap(e.b, 0.9, 22.0, e.ph)
				if g.t > 6.0:
					_hide_group(g)


## One ground pigeon for a frame: pick a new thing to do now and then, then do it.
func _pigeon_step(e: Dictionary, g: Dictionary, delta: float) -> void:
	var node: Node3D = e.b.node
	e.mt -= delta
	if e.mt <= 0.0:
		var r := _rng.randf()
		e.mode = "peck" if r < 0.5 else ("walk" if r < 0.85 else "look")
		e.mt = _rng.randf_range(1.0, 2.6)
		if e.mode == "walk":
			var goal: Vector2 = (g.centre as Vector2) + Vector2(_rng.randf_range(-3.5, 3.5), _rng.randf_range(-3.5, 3.5))
			var d := goal - Vector2(e.pos.x, e.pos.z)
			e.yaw = atan2(-d.x, -d.y)
		elif e.mode == "look":
			e.yaw += _rng.randf_range(-1.6, 1.6)
	node.rotation.y = lerp_angle(node.rotation.y, e.yaw, 1.0 - exp(-8.0 * delta))
	match e.mode:
		"peck":
			var dip := pow(maxf(sin(_t * 7.0 + e.ph), 0.0), 2.0)
			_head(e.b, dip, 0.0)
		"walk":
			e.gait += delta * 9.0
			var fwd := Vector3(-sin(e.yaw), 0.0, -cos(e.yaw))
			e.pos = (e.pos as Vector3) + fwd * 0.55 * delta
			node.position = e.pos
			_head(e.b, 0.0, 0.03 * sin(e.gait))
		_:
			_head(e.b, 0.0, 0.0)


## Spots on the pavements beside the streets, bucketed in PAVE_CELL squares.
func _build_pavements() -> void:
	for r in map.get_roads():
		var w: float = r["w"]
		if w < 6.0:
			continue
		var pts: Array = r["p"]
		for i in pts.size() - 1:
			var a := Vector2(pts[i][0], pts[i][1])
			var b := Vector2(pts[i + 1][0], pts[i + 1][1])
			var seg_len := a.distance_to(b)
			if seg_len < 1.0:
				continue
			var d := (b - a) / seg_len
			var nrm := Vector2(-d.y, d.x)
			var steps := maxi(1, int(seg_len / PAVE_STEP))
			for k in steps:
				var p := a + d * (seg_len * (float(k) + _rng.randf()) / steps)
				p += nrm * (1.0 if _rng.randf() < 0.5 else -1.0) * (w * 0.5 + _rng.randf_range(0.9, 2.6))
				var key := Vector2i(floori(p.x / PAVE_CELL), floori(p.y / PAVE_CELL))
				var cell: PackedVector2Array = _pave.get(key, PackedVector2Array())
				cell.append(p)
				_pave[key] = cell


## A random pavement spot between lo and hi from pp (Vector2.INF if there's none to be had).
func _pavement_spot(pp: Vector2, lo: float, hi: float) -> Vector2:
	var ring := _ring_spot(pp, lo, hi)
	var cell := Vector2i(floori(ring.x / PAVE_CELL), floori(ring.y / PAVE_CELL))
	var best := Vector2.INF
	for attempt in 6:
		var key := Vector2i(cell.x + _rng.randi_range(-1, 1), cell.y + _rng.randi_range(-1, 1))
		if not _pave.has(key):
			continue
		var list: PackedVector2Array = _pave[key]
		if list.is_empty():
			continue
		var p := list[_rng.randi() % list.size()]
		var d := p.distance_to(pp)
		if d >= lo and d <= hi and not map.is_occupied(p):
			best = p
			break
	return best


func _hide_group(g: Dictionary) -> void:
	g.state = "off"
	for e in g.birds:
		(e.b.node as Node3D).visible = false


## Egrets on the Nile quays: they stand about on the parapet; disturbed, they fly across the
## river to the other bank and settle there.
func _update_egrets(delta: float, pp: Vector2, cars: Array) -> void:
	var river_near := absf(pp.x - map.nile_x(pp.y)) < 600.0
	for e in _egrets:
		var node: Node3D = e.b.node
		match e.state:
			"off":
				if not river_near:
					continue
				var z := pp.y + _rng.randf_range(-250.0, 250.0)
				var side := 1.0 if _rng.randf() < 0.5 else -1.0
				var p := Vector3(map.nile_x(z) + side * (map.NILE_W * 0.5 + 0.35), 1.12, z)
				if map.on_bridge(Vector2(p.x, p.z), 3.0):
					continue
				e.pos = p
				e.state = "stand"
				e.yaw = atan2(side, 0.0) + _rng.randf_range(-0.6, 0.6)
				node.visible = true
				node.position = p
				node.rotation = Vector3(0, e.yaw, 0)
				_fold(e.b)
				_set_legs(e.b, true)
			"stand":
				node.rotation.x = maxf(sin(_t * 0.7 + float(e.yaw) * 3.0), 0.0) * 0.25
				var p: Vector3 = e.pos
				var spooked := false
				for cv in cars:
					if (cv[0] as Vector2).distance_to(Vector2(p.x, p.z)) < 14.0 and (cv[1] as Vector2).length() > 1.5:
						spooked = true
						break
				if spooked:
					e.state = "fly"
					e.t = 0.0
					e.from = p
					var side := signf(p.x - map.nile_x(p.z))
					var z2 := p.z + _rng.randf_range(-60.0, 60.0)
					e.to = Vector3(map.nile_x(z2) - side * (map.NILE_W * 0.5 + 0.35), 1.12, z2)
					var d: Vector3 = (e.to as Vector3) - p
					e.yaw = atan2(-d.x, -d.z)
					_set_legs(e.b, false)
				elif Vector2(p.x, p.z).distance_to(pp) > 400.0:
					e.state = "off"
					node.visible = false
			"fly":
				# A slow, rowing flight in a low arc over the water.
				e.t += delta
				var from: Vector3 = e.from
				var to: Vector3 = e.to
				var dur := from.distance_to(to) / 7.0
				var k := clampf(e.t / dur, 0.0, 1.0)
				var pos := from.lerp(to, k) + Vector3(0, sin(k * PI) * 9.0, 0)
				node.position = pos
				node.rotation = Vector3(0, e.yaw, 0)
				_flap(e.b, 0.75, 7.0, 0.0)
				if k >= 1.0:
					e.state = "stand"
					e.pos = to
					e.yaw += PI
					node.rotation = Vector3(0, e.yaw, 0)
					_fold(e.b)
					_set_legs(e.b, true)


# --- Camels -------------------------------------------------------------------------------------

func _build_camels() -> void:
	var lms: Array = map.landmarks
	var plateau: Vector2 = map.plateau
	# Tourist camels round the Great Pyramid and the Sphinx: half kneeling in a line, waiting.
	for i in TOURIST_CAMELS:
		var lm: Dictionary = lms[0] if i % 2 == 0 else lms[3]
		var spot := _clear_spot(lm.pos, float(lm.r) + 25.0, float(lm.r) + 70.0)
		var c := _camel(true)
		c.home = spot
		c.pos = spot
		c.kneel = i % 3 != 0
		c.fold = 1.0 if c.kneel else 0.0
		c.roam = 25.0
		_camels.append(c)
	# Loose camels grazing out on the plateau.
	for i in CAMELS_LOOSE:
		var spot := _clear_spot(plateau, 100.0, 520.0)
		var c := _camel(false)
		c.home = spot
		c.pos = spot
		c.roam = 70.0
		_camels.append(c)
	# The camel train: a camel man on foot leading a string of camels across the plateau.
	var start := _clear_spot(plateau, 150.0, 400.0)
	var lead := _camel_man()
	var members: Array = []
	for i in CAMEL_TRAIN:
		var c := _camel(i == 0)
		c.pos = start
		c.train = true
		members.append(c)
		_camels.append(c)
	_train = {"man": lead, "pos": start, "yaw": 0.0, "target": start, "trail": [start], "members": members, "phase": 0.0}


## Somewhere open between lo and hi metres from c (not in a building, the river or a pyramid).
func _clear_spot(c: Vector2, lo: float, hi: float) -> Vector2:
	for attempt in 60:
		var p := c + Vector2.from_angle(_rng.randf() * TAU) * _rng.randf_range(lo, hi)
		if _open(p):
			return p
	return c + Vector2(lo, 0)


func _open(p: Vector2) -> bool:
	if map.is_occupied(p) or absf(p.x) > map.half - 30.0 or absf(p.y) > map.half - 30.0:
		return false
	for lm in map.landmarks:
		if lm.id in ["great_pyramid", "khafre", "menkaure", "sphinx"] and p.distance_to(lm.pos) < float(lm.r) * 0.85:
			return false
	return true


func _camel(saddled: bool) -> Dictionary:
	var root := Node3D.new()
	add_child(root)
	var body := Node3D.new()
	root.add_child(body)
	var fur := Color(0.78, 0.6, 0.4).lerp(Color(0.62, 0.45, 0.29), _rng.randf())
	_box(body, Vector3(0.85, 0.8, 1.9), Vector3(0, 1.75, 0), fur)
	_box(body, Vector3(0.7, 0.55, 0.9), Vector3(0, 2.3, 0.1), fur.lightened(0.04))             # hump
	_box(body, Vector3(0.45, 0.3, 0.6), Vector3(0, 2.62, 0.1), fur.lightened(0.04))
	var neck := _box(body, Vector3(0.3, 1.15, 0.36), Vector3(0, 2.2, -1.1), fur)
	neck.rotation.x = -0.65
	var head := Node3D.new()
	head.position = Vector3(0, 2.72, -1.55)
	body.add_child(head)
	_box(head, Vector3(0.3, 0.32, 0.62), Vector3.ZERO, fur)
	_box(head, Vector3(0.22, 0.2, 0.14), Vector3(0, -0.06, -0.34), fur.darkened(0.2))
	for s in [-1.0, 1.0]:
		_box(head, Vector3(0.06, 0.14, 0.06), Vector3(s * 0.12, 0.22, 0.15), fur.darkened(0.15))
	var tail := _box(body, Vector3(0.08, 0.6, 0.08), Vector3(0, 1.55, 0.98), fur.darkened(0.2))
	tail.rotation.x = 0.3
	if saddled:
		# A tourist saddle: a bright blanket with tassels, the wooden frame on top.
		var cloth: Color = [Color(0.8, 0.15, 0.15), Color(0.15, 0.35, 0.75), Color(0.9, 0.65, 0.1), Color(0.2, 0.55, 0.3)][_rng.randi() % 4]
		_box(body, Vector3(1.0, 0.08, 1.3), Vector3(0, 2.62, 0.1), cloth)
		for s in [-1.0, 1.0]:
			_box(body, Vector3(0.06, 0.55, 1.2), Vector3(s * 0.5, 2.35, 0.1), cloth)
			for t in 4:
				_box(body, Vector3(0.05, 0.14, 0.05), Vector3(s * 0.52, 2.0, -0.4 + t * 0.33), [Color(0.95, 0.85, 0.2), Color(0.95, 0.95, 0.95)][t % 2])
		_box(body, Vector3(0.12, 0.5, 0.12), Vector3(0, 2.95, -0.3), Color(0.45, 0.3, 0.18))
		_box(body, Vector3(0.12, 0.4, 0.12), Vector3(0, 2.9, 0.5), Color(0.45, 0.3, 0.18))
		_box(head, Vector3(0.34, 0.05, 0.05), Vector3(0, -0.05, -0.1), cloth)                  # bridle
	var legs: Array = []
	for hip in [Vector3(-0.3, 1.45, -0.7), Vector3(0.3, 1.45, -0.7), Vector3(-0.3, 1.45, 0.7), Vector3(0.3, 1.45, 0.7)]:
		var pv := Node3D.new()
		pv.position = hip
		root.add_child(pv)
		_box(pv, Vector3(0.17, 0.75, 0.17), Vector3(0, -0.37, 0), fur)
		var knee := Node3D.new()
		knee.position = Vector3(0, -0.75, 0)
		pv.add_child(knee)
		_box(knee, Vector3(0.15, 0.7, 0.15), Vector3(0, -0.35, 0), fur)
		_box(knee, Vector3(0.24, 0.06, 0.28), Vector3(0, -0.68, -0.03), fur.darkened(0.35))
		legs.append(pv)
	root.visible = false
	return {"node": root, "body": body, "legs": legs, "head": head, "pos": Vector2.ZERO, "home": Vector2.ZERO,
			"target": Vector2.ZERO, "yaw": _rng.randf() * TAU, "speed": 0.0, "timer": _rng.randf_range(0.0, 8.0),
			"phase": _rng.randf() * TAU, "kneel": false, "roam": 40.0, "train": false, "spook": 0.0, "fold": 0.0}


## The man leading the camel train: galabeya, white turban, a stick over his shoulder.
func _camel_man() -> Dictionary:
	var n := Node3D.new()
	add_child(n)
	var robe: Color = [Color(0.62, 0.62, 0.6), Color(0.45, 0.36, 0.28), Color(0.3, 0.38, 0.5)][_rng.randi() % 3]
	var skin := Color(0.55, 0.38, 0.27)
	var legs: Array = []
	for s in [-1.0, 1.0]:
		var hip := Node3D.new()
		hip.position = Vector3(s * 0.1, 0.85, 0)
		n.add_child(hip)
		_box(hip, Vector3(0.12, 0.85, 0.14), Vector3(0, -0.42, 0), robe)
		legs.append(hip)
	_box(n, Vector3(0.44, 0.75, 0.3), Vector3(0, 1.22, 0), robe)
	_box(n, Vector3(0.55, 0.6, 0.38), Vector3(0, 0.62, 0), robe)
	_box(n, Vector3(0.2, 0.24, 0.22), Vector3(0, 1.72, 0), skin)
	_box(n, Vector3(0.28, 0.12, 0.28), Vector3(0, 1.86, 0), Color(0.95, 0.94, 0.9))
	var stick := _box(n, Vector3(0.04, 0.04, 1.4), Vector3(0.2, 1.5, 0.1), Color(0.4, 0.28, 0.15))
	stick.rotation.x = 0.5
	n.visible = true
	return {"node": n, "legs": legs}


func _update_camels(delta: float, pp: Vector2, pv: Vector2) -> void:
	for c in _camels:
		if c.train:
			continue
		var node: Node3D = c.node
		var pos: Vector2 = c.pos
		var d := pos.distance_to(pp)
		node.visible = d < SEE
		if d > SEE + 50.0:
			continue
		var want := 0.0
		var heading := Vector2.ZERO
		c.spook = maxf(float(c.spook) - delta, 0.0)
		# Too close, too fast: up off its knees if need be, and away at a lumbering trot.
		if d < CAMEL_SPOOK and pv.length() > 3.0:
			c.spook = 3.0
			c.kneel = false
		if c.spook > 0.0:
			heading = (pos - pp).normalized()
			want = 4.5 if c.fold < 0.1 else 0.0
		elif c.kneel:
			want = 0.0
		else:
			c.timer -= delta
			if c.timer <= 0.0:
				c.timer = _rng.randf_range(6.0, 16.0)
				var t := (c.home as Vector2) + Vector2.from_angle(_rng.randf() * TAU) * _rng.randf() * float(c.roam)
				c.target = t if _open(t) else c.home
			if pos.distance_to(c.target) > 1.5:
				heading = ((c.target as Vector2) - pos).normalized()
				want = 1.1
		c.speed = move_toward(c.speed, want, 2.0 * delta)
		if heading != Vector2.ZERO:
			c.yaw = rotate_toward(c.yaw, atan2(-heading.x, -heading.y), delta * 1.8)
		var step := Vector2(-sin(c.yaw), -cos(c.yaw)) * float(c.speed) * delta
		if _open(pos + step):
			pos += step
		c.pos = pos
		c.fold = move_toward(c.fold, 1.0 if c.kneel else 0.0, delta * 0.8)
		_pose_camel(c, delta)


## Legs swing in a pace (both legs of a side together, the camel's own gait); kneeling folds them
## and lowers the body to the ground. The head nods with each stride.
func _pose_camel(c: Dictionary, delta: float) -> void:
	var node: Node3D = c.node
	var pos: Vector2 = c.pos
	node.position = Vector3(pos.x, 0.0, pos.y)
	node.rotation.y = c.yaw
	var fold: float = c.fold
	c.phase += float(c.speed) * delta * 2.4
	var swing := clampf(float(c.speed) / 1.2, 0.0, 1.0) * (0.42 if c.speed < 2.5 else 0.6)
	var legs: Array = c.legs
	for i in legs.size():
		var leg: Node3D = legs[i]
		var side := 0.0 if i % 2 == 0 else PI
		leg.rotation.x = lerpf(sin(c.phase + side) * swing, -1.5 if i < 2 else 1.5, fold)
		(leg.get_child(1) as Node3D).rotation.x = lerpf(maxf(-sin(c.phase + side), 0.0) * swing * 0.8, 2.9 if i < 2 else -2.9, fold)
		leg.position.y = lerpf(1.45, 0.6, fold)
	(c.body as Node3D).position.y = lerpf(0.0, -0.85, fold)
	(c.head as Node3D).rotation.x = sin(c.phase * 2.0) * 0.08 * swing - fold * 0.2


func _update_train(delta: float, pp: Vector2) -> void:
	var tr := _train
	var man: Node3D = tr.man.node
	var pos: Vector2 = tr.pos
	var near := pos.distance_to(pp) < SEE + 100.0
	man.visible = pos.distance_to(pp) < SEE
	# Walk to the next open spot across the plateau, checking the way is clear.
	if pos.distance_to(tr.target) < 3.0:
		for attempt in 12:
			var t := _clear_spot(map.plateau, 80.0, 480.0)
			var ok := true
			for k in 20:
				if not _open(pos.lerp(t, k / 20.0)):
					ok = false
					break
			if ok:
				tr.target = t
				break
	var dir := ((tr.target as Vector2) - pos).normalized()
	var spd := 1.15
	tr.yaw = rotate_toward(tr.yaw, atan2(-dir.x, -dir.y), delta * 1.5)
	pos += Vector2(-sin(tr.yaw), -cos(tr.yaw)) * spd * delta
	tr.pos = pos
	man.position = Vector3(pos.x, 0, pos.y)
	man.rotation.y = tr.yaw
	tr.phase += spd * delta * 4.0
	for i in 2:
		(tr.man.legs[i] as Node3D).rotation.x = sin(tr.phase + PI * i) * 0.5
	# Breadcrumbs: each camel follows the trail a few metres behind the one in front.
	var trail: Array = tr.trail
	if (trail[0] as Vector2).distance_to(pos) > 0.5:
		trail.push_front(pos)
		if trail.size() > 80:
			trail.pop_back()
	if not near:
		for c in tr.members:
			(c.node as Node3D).visible = false
		return
	for i in tr.members.size():
		var c: Dictionary = tr.members[i]
		var want_d: float = 3.5 + i * 4.3
		var acc := 0.0
		var at: Vector2 = trail[trail.size() - 1]
		var ahead: Vector2 = at
		for k in range(1, trail.size()):
			var a: Vector2 = trail[k - 1]
			var b: Vector2 = trail[k]
			var l := a.distance_to(b)
			if acc + l >= want_d:
				at = a.lerp(b, (want_d - acc) / maxf(l, 0.001))
				ahead = a
				break
			acc += l
		var node: Node3D = c.node
		node.visible = pos.distance_to(pp) < SEE
		var moved := (c.pos as Vector2).distance_to(at)
		c.speed = moved / maxf(delta, 0.001)
		c.pos = at
		var d := ahead - at
		if d.length() > 0.01:
			c.yaw = atan2(-d.x, -d.y)
		_pose_camel(c, delta)


# --- Frame -----------------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if player == null:
		return
	_t += delta
	var pp := Vector2(player.global_position.x, player.global_position.z)
	var v3: Vector3 = player.linear_velocity if player is RigidBody3D else Vector3.ZERO
	var pv := Vector2(v3.x, v3.z)
	var cars: Array = traffic.cars_near(pp, FAR + 20.0) if traffic != null else []
	cars.append([pp, pv])
	_update_kites(delta, pp)
	_update_flocks(delta, pp)
	_update_peckers(delta, pp, cars)
	_update_egrets(delta, pp, cars)
	_update_camels(delta, pp, pv)
	_update_train(delta, pp)


# --- Helpers ------------------------------------------------------------------------------------

func _box(parent: Node3D, size: Vector3, pos: Vector3, col: Color) -> MeshInstance3D:
	var key := "%s" % size
	if not _boxes.has(key):
		var bm := BoxMesh.new()
		bm.size = size
		_boxes[key] = bm
	var ck := col.to_html()
	if not _mats.has(ck):
		_mats[ck] = PS2.material(col)
	var mi := MeshInstance3D.new()
	mi.mesh = _boxes[key]
	mi.material_override = _mats[ck]
	mi.position = pos
	mi.visibility_range_end = SEE
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


## A clatter of wings: a dozen quick noise bursts, overlapping and fading.
func _flap_sound() -> AudioStreamWAV:
	var rate := 22050
	var n := int(1.1 * rate)
	var data := PackedByteArray()
	data.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 12
	var starts: Array[float] = []
	for k in 16:
		starts.append(rng.randf_range(0.0, 0.7) * (1.0 if k > 3 else 0.2))
	var lp := 0.0
	for i in n:
		var t := float(i) / rate
		var env := 0.0
		for s in starts:
			var u := (t - s) / 0.045
			if u > 0.0 and u < 1.0:
				env += sin(u * PI) * (1.0 - s)
		var raw := rng.randf_range(-1.0, 1.0)
		lp += (raw - lp) * 0.35
		data.encode_s16(i * 2, int(clampf(lp * env * 0.7, -1.0, 1.0) * 30000.0) * int(t < 1.08))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.data = data
	return wav
