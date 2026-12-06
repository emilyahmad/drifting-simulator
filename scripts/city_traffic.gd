## City traffic: the white jeep and the PS2-pack cars (CarModels.TRAFFIC) driving the real Giza
## streets. Each keeps to the right-hand lane of its street (one-way streets only one way), turns
## onto a connecting street at the end of it (a U-turn at a dead end), slows for whatever is ahead
## of it, the player included, and is recycled around the player so the streets nearby stay busy
## (Cairo-busy: bumper to bumper). Sit in a car's way and it honks at you, every car its own horn
## and rhythm, some more patient than others; honk at the cars around you and they honk back. Kinematic bodies on physics layer 5: ramming them
## bounces you off.
extends Node3D

const CarModels := preload("res://scripts/car_models.gd")
const NpcHorns := preload("res://scripts/npc_horns.gd")

const COUNT := 220
const START_NEAR := 14.0       # the first fill starts right around the player...
const SPAWN_NEAR := 150.0      # ...later ones between these distances (out of the way)...
const SPAWN_FAR := 260.0
const DROP := 300.0            # ...and recycled once further away than this
const SPAWN_GAP := 8.0         # bumper room needed to drop a car in
const MAIN_ROAD := 8.5         # most of the traffic piles onto roads at least this wide
const MAIN_SHARE := 0.8
const SEE_RANGE := 320.0
const PICKUP_RATE := 0.012     # per s: chance a car on a main road pulls up for passengers
const NEAR_CELL := 24.0        # spatial hash for the cars, to find the one ahead
const HONK_RANGE := 90.0
const REPLY_RANGE := 45.0      # honk and the cars this close honk back...
const REPLY_MAX := 4           # ...the nearest few of them
const LAYER := 16              # physics layer 5 (the player car's mask includes it)
const MIN_WIDTH := 6.0         # no traffic on service lanes and alleys
const CELL := 16.0
const JOIN := 3.0              # a street's end joins another street within this distance
const FOLLOW := 22.0           # m ahead it looks for a car to slow down for
const STUCK_TIME := 8.0        # s stopped before it gives up and is placed elsewhere
const JAM_GIVEUP := 40.0       # ...even when close by, after this long (gridlock breaker)

var player: Node3D
var roads: Array = []          # the map's roads: {"w", "p": [[x, z], ...], "o": 1 if one-way}

var _pts: Array[PackedVector2Array] = []
var _cum: Array[PackedFloat32Array] = []      # arc length at each point
var _width := PackedFloat32Array()
var _oneway := PackedByteArray()
var _grid := {}                # Vector2i cell -> Array of Vector2i(road, segment)
var _cars: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()
var _horns := NpcHorns.new()
var _near := {}                # Vector2i cell -> Array of cars, rebuilt each tick
var _filled := false
var _player_honking := false


func _ready() -> void:
	_rng.seed = 4242
	_horns.start()
	_index()
	for i in COUNT:
		_cars.append(_make(i % CarModels.TRAFFIC.size()))


func _exit_tree() -> void:
	_horns.finish()


# --- Road network ------------------------------------------------------------------------

func _index() -> void:
	for ri in roads.size():
		var r: Dictionary = roads[ri]
		var pts := PackedVector2Array()
		var cum := PackedFloat32Array()
		var acc := 0.0
		for i in r["p"].size():
			var p := Vector2(r["p"][i][0], r["p"][i][1])
			if i > 0:
				acc += p.distance_to(pts[i - 1])
			pts.append(p)
			cum.append(acc)
		_pts.append(pts)
		_cum.append(cum)
		_width.append(r["w"])
		_oneway.append(1 if r.get("o", 0) == 1 else 0)
		if r["w"] < MIN_WIDTH:
			continue
		for k in pts.size() - 1:
			var a := pts[k]
			var b := pts[k + 1]
			var n := maxi(1, int(a.distance_to(b) / (CELL * 0.5)))
			var seen := {}
			for t in n + 1:
				var c := _cell(a.lerp(b, float(t) / n))
				if seen.has(c):
					continue
				seen[c] = true
				if not _grid.has(c):
					_grid[c] = []
				_grid[c].append(Vector2i(ri, k))


func _cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / CELL), floori(p.y / CELL))


func _length(ri: int) -> float:
	return _cum[ri][_cum[ri].size() - 1]


## Point and unit direction (along the road's drawing order) at arc length s.
func _at(ri: int, s: float) -> Array:
	var cum := _cum[ri]
	var pts := _pts[ri]
	s = clampf(s, 0.0, cum[cum.size() - 1])
	var k := clampi(cum.bsearch(s) - 1, 0, pts.size() - 2)
	var seg := cum[k + 1] - cum[k]
	var t := 0.0 if seg < 0.001 else (s - cum[k]) / seg
	return [pts[k].lerp(pts[k + 1], t), (pts[k + 1] - pts[k]).normalized()]


# --- Cars --------------------------------------------------------------------------------

func _make(model: int) -> Dictionary:
	var built := CarModels.build_traffic(model)
	var size: Vector3 = built["size"]
	var body := AnimatableBody3D.new()
	body.sync_to_physics = false
	body.collision_layer = LAYER
	body.collision_mask = 0
	var vis: Node3D = built["node"]
	for gi in [vis] + vis.find_children("*", "GeometryInstance3D", true, false):
		if gi is GeometryInstance3D:
			gi.visibility_range_end = SEE_RANGE
	body.add_child(vis)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(size.x * 0.95, maxf(size.y - 0.3, 0.8), size.z * 0.95)
	cs.shape = bs
	cs.position.y = CarModels.GROUND_Y + 0.25 + bs.size.y * 0.5
	body.add_child(cs)
	var horn := AudioStreamPlayer3D.new()
	horn.position = Vector3(0, 0, -size.z * 0.45)
	horn.unit_size = 10.0
	horn.max_distance = HONK_RANGE
	horn.volume_db = -6.0
	horn.pitch_scale = _rng.randf_range(0.94, 1.07)
	body.add_child(horn)
	add_child(body)
	body.visible = false
	return {"body": body, "len": size.z, "road": -1, "s": 0.0, "dir": 1, "lane": 0.0,
			"speed": 0.0, "target": 10.0, "pos": Vector2.ZERO, "yaw": 0.0, "stuck": 0.0,
			"horn": horn, "honk_id": _rng.randi(), "patience": _rng.randf_range(0.4, 2.2),
			"blocked": 0.0, "next_honk": 0.0, "halt": 0.0, "reply": -1.0}


## Put a car on a random street between SPAWN_NEAR and SPAWN_FAR from the player.
func _spawn(c: Dictionary) -> bool:
	var pp := _player_xz()
	var near := START_NEAR if not _filled else SPAWN_NEAR
	for attempt in 30:
		var ang := _rng.randf() * TAU
		var p := pp + Vector2(cos(ang), sin(ang)) * sqrt(_rng.randf_range(near * near, SPAWN_FAR * SPAWN_FAR))
		var cell := _cell(p)
		if not _grid.has(cell):
			continue
		var opts: Array = _grid[cell]
		var e: Vector2i = opts[_rng.randi() % opts.size()]
		var ri := e.x
		if _width[ri] < MAIN_ROAD and _rng.randf() < MAIN_SHARE:
			continue
		var s: float = lerpf(_cum[ri][e.y], _cum[ri][e.y + 1], _rng.randf())
		var dir := 1 if _oneway[ri] == 1 or _rng.randf() < 0.5 else -1
		var at: Array = _at(ri, s)
		if (at[0] as Vector2).distance_to(pp) < near * 0.8 or not _clear_of_cars(c, at[0], SPAWN_GAP):
			continue
		_set_road(c, ri, s, dir)
		c.speed = c.target * 0.5
		c.stuck = 0.0
		c.blocked = 0.0
		c.halt = 0.0
		_place(c, 1.0, true)
		c.body.visible = true
		return true
	c.road = -1
	c.body.visible = false
	return false


func _set_road(c: Dictionary, ri: int, s: float, dir: int) -> void:
	var w := _width[ri]
	c.road = ri
	c.s = s
	c.dir = dir
	# Right-hand traffic. Wide roads get two lanes each way (inner and outer), narrower ones the
	# middle of the right half; one-way streets a little right of centre.
	if _oneway[ri] == 1:
		c.lane = _rng.randf_range(-w * 0.15, w * 0.25)
	elif w >= 12.0:
		c.lane = w * (0.14 if _rng.randf() < 0.5 else 0.36)
	else:
		c.lane = w * 0.25
	if w >= 12.0:
		c.target = _rng.randf_range(9.0, 13.5)       # ~30-50 km/h: busy
	elif w >= MAIN_ROAD:
		c.target = _rng.randf_range(7.0, 10.5)
	else:
		c.target = _rng.randf_range(5.0, 8.0)        # ~20-30 km/h in the side streets


func _clear_of_cars(me: Dictionary, p: Vector2, gap: float) -> bool:
	for o in _cars:
		if o != me and o.road >= 0 and (o.pos as Vector2).distance_to(p) < gap:
			return false
	return true


func _player_xz() -> Vector2:
	return Vector2(player.global_position.x, player.global_position.z)


## At the end of its street: carry on along a street that meets this end (a U-turn if none).
func _turn(c: Dictionary) -> void:
	var ri: int = c.road
	var end_s := _length(ri) if c.dir > 0 else 0.0
	var e: Vector2 = _at(ri, end_s)[0]
	var options := []
	var seen := {}
	var cc := _cell(e)
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var key := Vector2i(cc.x + dx, cc.y + dz)
			if not _grid.has(key):
				continue
			for sg in _grid[key]:
				var rj: int = sg.x
				if rj == ri or seen.has(rj):
					continue
				var a := _pts[rj][sg.y]
				var b := _pts[rj][sg.y + 1]
				var q := Geometry2D.get_closest_point_to_segment(e, a, b)
				if q.distance_to(e) > JOIN:
					continue
				seen[rj] = true
				var sj := _cum[rj][sg.y] + a.distance_to(q)
				if sj < _length(rj) - 6.0:
					options.append([rj, sj, 1])
				if sj > 6.0 and _oneway[rj] == 0:
					options.append([rj, sj, -1])
	if options.is_empty():
		if _oneway[ri] == 1:
			_spawn(c)                    # one-way dead end: off it goes, somewhere else
		else:
			c.dir = -c.dir               # U-turn
			c.s = end_s
		return
	var pick: Array = options[_rng.randi() % options.size()]
	var keep_speed: float = c.speed
	_set_road(c, pick[0], pick[1], pick[2])
	c.speed = minf(keep_speed, c.target)


## Move the body to the car's spot on its road; `blend` eases it there (smooths junction hops).
func _place(c: Dictionary, blend: float, snap := false) -> void:
	var at: Array = _at(c.road, c.s)
	var d: Vector2 = (at[1] as Vector2) * c.dir
	var right := Vector2(-d.y, d.x)
	var goal: Vector2 = (at[0] as Vector2) + right * float(c.lane)
	var yaw := atan2(-d.x, -d.y)
	if snap:
		c.pos = goal
		c.yaw = yaw
	else:
		c.pos = (c.pos as Vector2).lerp(goal, blend)
		c.yaw = lerp_angle(c.yaw, yaw, blend)
	var b: AnimatableBody3D = c.body
	b.global_transform = Transform3D(Basis(Vector3.UP, c.yaw), Vector3(c.pos.x, -CarModels.GROUND_Y + 0.02, c.pos.y))
	if snap:
		b.reset_physics_interpolation()


func _physics_process(delta: float) -> void:
	if player == null:
		return
	var pp := _player_xz()
	var pv: Vector3 = player.linear_velocity if player is RigidBody3D else Vector3.ZERO
	var can_honk: bool = player.get("input_enabled") != false and not _horns.sounds.is_empty()
	_answer_player(pp, can_honk)
	_near.clear()
	for c in _cars:
		if c.road >= 0:
			var k := Vector2i(floori(c.pos.x / NEAR_CELL), floori(c.pos.y / NEAR_CELL))
			if not _near.has(k):
				_near[k] = []
			_near[k].append(c)
	for c in _cars:
		if c.road < 0:
			_spawn(c)
			continue
		# Look ahead for the nearest car going the same way (or the player) in this car's path.
		var f := Vector2(-sin(c.yaw), -cos(c.yaw))
		var gap := INF
		var lead := 0.0
		var cell := Vector2i(floori(c.pos.x / NEAR_CELL), floori(c.pos.y / NEAR_CELL))
		for dx in range(-1, 2):
			for dz in range(-1, 2):
				var bucket = _near.get(Vector2i(cell.x + dx, cell.y + dz))
				if bucket == null:
					continue
				for o in bucket:
					if o == c:
						continue
					var rel: Vector2 = (o.pos as Vector2) - (c.pos as Vector2)
					var ahead := rel.dot(f)
					if ahead <= 0.0 or ahead >= FOLLOW or absf(rel.cross(f)) >= 2.2:
						continue
					if Vector2(-sin(o.yaw), -cos(o.yaw)).dot(f) < 0.3:
						continue        # oncoming or crossing: not a queue
					var g: float = ahead - (c.len + o.len) * 0.5
					if g < gap:
						gap = g
						lead = o.speed
		var by_player := false
		var prel := pp - (c.pos as Vector2)
		var pa := prel.dot(f)
		if pa > 0.0 and pa < FOLLOW and absf(prel.cross(f)) < 2.6:
			var g: float = pa - (c.len + 4.6) * 0.5
			if g < gap:
				gap = g
				lead = maxf(Vector2(pv.x, pv.z).dot(f), 0.0)
				by_player = true
		var want: float = c.target
		# Pulling up to let passengers on and off (main roads), holding up everyone behind.
		if c.halt > 0.0:
			c.halt -= delta
			want = 0.0
		elif c.speed > 3.0 and _width[c.road] >= MAIN_ROAD and _rng.randf() < PICKUP_RATE * delta:
			c.halt = _rng.randf_range(3.0, 9.0)
		if gap < FOLLOW:
			want = minf(want, lead + maxf(gap - 2.5, 0.0) * 0.8)
		c.speed = move_toward(c.speed, maxf(want, 0.0), (8.0 if want < c.speed else 2.5) * delta)
		c.stuck = c.stuck + delta if c.speed < 0.3 and c.halt <= 0.0 else 0.0
		c.s += c.speed * delta * c.dir
		if c.s > _length(c.road) or c.s < 0.0:
			_turn(c)
			if c.road < 0:
				continue
		_place(c, 1.0 - exp(-8.0 * delta))
		var dist := (c.pos as Vector2).distance_to(pp)
		_honk(c, delta, by_player and gap < 12.0 and c.speed < c.target * 0.5, gap < 8.0, dist, can_honk)
		# Recycle when far away, or when jammed somewhere out of sight (one waiting right behind
		# the player just waits).
		if dist > DROP or (not by_player and c.stuck > (STUCK_TIME if dist > 80.0 else JAM_GIVEUP)):
			_spawn(c)
	_filled = true


## Honking. Held up by the player: a first honk once its patience runs out, then again every
## few seconds for as long as you stay put. Stuck in a jam: now and then, at nobody in particular.
func _honk(c: Dictionary, delta: float, at_player: bool, jammed: bool, dist: float, can_honk: bool) -> void:
	var horn: AudioStreamPlayer3D = c.horn
	if c.reply >= 0.0:
		c.reply -= delta
		if c.reply < 0.0 and can_honk and not horn.playing:
			_play(c)
	if at_player:
		if c.blocked == 0.0:
			c.next_honk = c.patience
		c.blocked += delta
		if c.blocked >= c.next_honk:
			c.next_honk = c.blocked + _rng.randf_range(1.8, 4.5)
			if can_honk and dist < HONK_RANGE and not horn.playing:
				_play(c)
		return
	c.blocked = 0.0
	if jammed and c.stuck > 3.0 and can_honk and dist < 60.0 and not horn.playing \
			and _rng.randf() < 0.015 * delta:
		_play(c)


## When the player starts honking, the nearest cars around answer after a beat (each at its own
## moment, so the replies tumble in rather than land together).
func _answer_player(pp: Vector2, can_honk: bool) -> void:
	var h = player.get("horn")
	var honking: bool = h != null and h.is_honking()
	var started := honking and not _player_honking
	_player_honking = honking
	if not started or not can_honk:
		return
	var close := []
	for c in _cars:
		if c.road >= 0 and c.reply < 0.0 and not (c.horn as AudioStreamPlayer3D).playing:
			var d := (c.pos as Vector2).distance_to(pp)
			if d < REPLY_RANGE:
				close.append([d, c])
	close.sort_custom(func(a, b): return a[0] < b[0])
	for k in mini(close.size(), REPLY_MAX):
		close[k][1].reply = _rng.randf_range(0.3, 1.3) + k * 0.15


func _play(c: Dictionary) -> void:
	var horn: AudioStreamPlayer3D = c.horn
	horn.stream = _horns.sounds[int(c.honk_id) % _horns.sounds.size()]
	horn.play()
