## City traffic: the PS2-pack cars (CarModels.TRAFFIC) driving the real Giza
## streets. Each keeps to the right-hand lane of its street (one-way streets only one way), turns
## onto a connecting street at the end of it (a U-turn at a dead end), slows for whatever is ahead
## of it, the player included, and is recycled around the player so the streets nearby stay busy
## (Cairo-busy: bumper to bumper). Some drivers are a menace: much faster than the rest, glued to
## the bumper ahead, swerving out to overtake (into oncoming traffic on a two-way street, if it's
## clear enough) and cutting back in just ahead of whoever they passed, you included. Sit in a car's way and it honks at you, every car its own horn
## and rhythm, some more patient than others; honk at the cars around you and they honk back. Kinematic bodies on physics layer 5: ramming them
## bounces you off: they are real 1-1.5 t bodies, steered along their lane by velocity, and
## anything that knocks one off its line (you, or another wreck) leaves it skidding, spinning and
## bouncing off walls and other cars until it comes to rest; after a moment it pulls back into
## its lane.
extends Node3D

const CarModels := preload("res://scripts/car_models.gd")
const NpcHorns := preload("res://scripts/npc_horns.gd")

const COUNT := 300
const START_NEAR := 14.0       # the first fill starts right around the player...
const SPAWN_NEAR := 150.0      # ...later ones between these distances (out of the way)...
const SPAWN_FAR := 260.0
const DROP := 300.0            # ...and recycled once further away than this
const SPAWN_GAP := 8.0         # bumper room needed to drop a car in
const MAIN_ROAD := 8.5         # most of the traffic piles onto roads at least this wide
const MAIN_SHARE := 0.6
const SPAWN_CANDIDATES := 8    # spots tried per spawn; the emptiest stretch of road wins
const SEE_RANGE := 320.0
const PICKUP_RATE := 0.012     # per s: chance a car on a main road pulls up for passengers
const NEAR_CELL := 24.0        # spatial hash for the cars, to find the one ahead
const HONK_RANGE := 90.0
const REPLY_RANGE := 45.0      # honk and the cars this close honk back...
const REPLY_MAX := 4           # ...the nearest few of them
const LAYER := 16              # physics layer 5 (the player car's mask includes it)
const PLAYER_LAYER := 32       # layer 6: the player car. Both sides must scan each other or Jolt
                               # treats the one that doesn't as immovable (a wall).
const MIN_WIDTH := 6.0         # no traffic on service lanes and alleys
const CELL := 16.0
const JOIN := 3.0              # a street's end joins another street within this distance
const FOLLOW := 22.0           # m ahead it looks for a car to slow down for
const STUCK_TIME := 8.0        # s stopped before it gives up and is placed elsewhere
const JAM_GIVEUP := 40.0       # ...even when close by, after this long (gridlock breaker)
const RECKLESS_SHARE := 0.15
const RECKLESS_MAX_SPEED := 22.0      # ~80 km/h
const PASS_CLEAR := 40.0              # free road an overtaker wants ahead in the other lane
const CUT_IN_ROOM := 2.5              # ...and how little room it leaves when it cuts back in
const KNOCK_DV := 1.4                 # m/s off what it was told to do = something hit it
const KNOCK_SPIN := 0.7               # rad/s likewise
const WRECK_WAIT := Vector2(3.0, 8.0) # s it sits after coming to rest, before driving on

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
var _fresh := {}               # Vector2i cell -> cars placed there since the last rebuild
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
	var body := RigidBody3D.new()
	body.mass = 900.0 + 120.0 * size.z
	body.gravity_scale = 0.0
	body.can_sleep = false
	body.axis_lock_linear_y = true
	body.axis_lock_angular_x = true
	body.axis_lock_angular_z = true
	body.collision_layer = LAYER
	body.collision_mask = PLAYER_LAYER   # driving: only the player hits them
	var pm := PhysicsMaterial.new()
	pm.friction = 0.5
	pm.bounce = 0.15
	body.physics_material_override = pm
	var vis: Node3D = built["node"]
	for gi in [vis] + vis.find_children("*", "GeometryInstance3D", true, false):
		if gi is GeometryInstance3D:
			gi.visibility_range_end = SEE_RANGE
	body.add_child(vis)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(size.x * 0.95, maxf(size.y - 0.3, 0.8), size.z * 0.97)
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
			"blocked": 0.0, "next_honk": 0.0, "halt": 0.0, "reply": -1.0,
			"reckless": false, "lane_home": 0.0, "lane_goal": 0.0, "lane_v": 0.0, "passing": false,
			"pass_obj": null, "pass_t": 0.0,
			"cmd_v": Vector3.ZERO, "cmd_w": 0.0, "knocked": false, "knock_t": 0.0, "wreck": 0.0}


## Put a car on a random street between SPAWN_NEAR and SPAWN_FAR from the player.
func _spawn(c: Dictionary) -> bool:
	var pp := _player_xz()
	var near := START_NEAR if not _filled else SPAWN_NEAR
	# Try a few spots and take the one with the fewest cars around it, so the traffic spreads
	# out evenly instead of bunching up.
	var best: Array = []
	var best_n := 1 << 30
	var found := 0
	for attempt in 40:
		if found >= SPAWN_CANDIDATES:
			break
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
		found += 1
		var crowd := _crowd(at[0])
		if crowd < best_n:
			best_n = crowd
			best = [ri, s, dir, at[0]]
	if not best.is_empty():
		var ri: int = best[0]
		var s: float = best[1]
		var dir: int = best[2]
		var k := Vector2i(floori(best[3].x / NEAR_CELL), floori(best[3].y / NEAR_CELL))
		_fresh[k] = int(_fresh.get(k, 0)) + 1
		c.reckless = _rng.randf() < RECKLESS_SHARE
		c.patience = _rng.randf_range(0.15, 0.6) if c.reckless else _rng.randf_range(0.4, 2.2)
		_set_road(c, ri, s, dir)
		c.speed = c.target * 0.5
		c.stuck = 0.0
		c.blocked = 0.0
		c.halt = 0.0
		c.passing = false
		_unknock(c)
		_place(c, 1.0, true)
		c.body.visible = true
		return true
	c.road = -1
	c.body.visible = false
	return false


## How many cars are in the 3x3 cells around p (counting ones just placed this tick).
func _crowd(p: Vector2) -> int:
	var cell := Vector2i(floori(p.x / NEAR_CELL), floori(p.y / NEAR_CELL))
	var n := 0
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var k := Vector2i(cell.x + dx, cell.y + dz)
			var bucket = _near.get(k)
			if bucket != null:
				n += (bucket as Array).size()
			n += int(_fresh.get(k, 0))
	return n


func _set_road(c: Dictionary, ri: int, s: float, dir: int) -> void:
	var w := _width[ri]
	c.road = ri
	c.s = s
	c.dir = dir
	c.passing = false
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
	if c.reckless:
		c.target = minf(c.target * _rng.randf_range(1.45, 1.8), RECKLESS_MAX_SPEED)
	c.lane_home = c.lane
	c.lane_goal = c.lane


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


## Steer the body to the car's spot on its road; `blend` eases it there (smooths junction hops
## and the drive back into lane after a crash). The body is moved by setting its velocity, so
## collisions with it are real.
func _place(c: Dictionary, blend: float, snap := false, delta := 1.0 / 60.0) -> void:
	var at: Array = _at(c.road, c.s)
	var d: Vector2 = (at[1] as Vector2) * c.dir
	var right := Vector2(-d.y, d.x)
	var goal: Vector2 = (at[0] as Vector2) + right * float(c.lane)
	# Turned into a lane change a little, the way a car really moves sideways.
	var yaw := atan2(-d.x, -d.y) - atan2(float(c.lane_v), maxf(float(c.speed), 2.0))
	var b: RigidBody3D = c.body
	if snap:
		c.pos = goal
		c.yaw = yaw
		b.global_transform = Transform3D(Basis(Vector3.UP, yaw), Vector3(goal.x, -CarModels.GROUND_Y + 0.02, goal.y))
		b.linear_velocity = Vector3.ZERO
		b.angular_velocity = Vector3.ZERO
		c.cmd_v = Vector3.ZERO
		c.cmd_w = 0.0
		b.reset_physics_interpolation()
		return
	c.pos = (c.pos as Vector2).lerp(goal, blend)
	c.yaw = lerp_angle(c.yaw, yaw, blend)
	var bp := b.global_position
	var v := Vector3(c.pos.x - bp.x, 0, c.pos.y - bp.z) / delta
	if v.length() > 40.0:
		v = v.normalized() * 40.0
	var w := clampf(wrapf(c.yaw - b.global_rotation.y, -PI, PI) / delta, -6.0, 6.0)
	b.linear_velocity = v
	b.angular_velocity = Vector3(0, w, 0)
	c.cmd_v = v
	c.cmd_w = w


## Has something shoved this car off the velocity it was given? Then it's a free body for a while.
func _check_knock(c: Dictionary) -> void:
	var b: RigidBody3D = c.body
	if c.knocked:
		return
	var dv := (b.linear_velocity - (c.cmd_v as Vector3)).length()
	var dw := absf(b.angular_velocity.y - float(c.cmd_w))
	if dv > KNOCK_DV or dw > KNOCK_SPIN:
		c.knocked = true
		c.knock_t = 0.0
		c.wreck = 0.0
		c.passing = false
		b.collision_mask = 1 | LAYER | PLAYER_LAYER    # now it bounces off walls and other cars too
		b.linear_damp = 1.1              # tyres scrubbing
		b.angular_damp = 2.2


func _unknock(c: Dictionary) -> void:
	var b: RigidBody3D = c.body
	c.knocked = false
	c.wreck = 0.0
	b.collision_mask = PLAYER_LAYER
	b.linear_damp = 0.0
	b.angular_damp = 0.0


## A knocked car: let physics have it until it stops, sit a moment, then rejoin the road where
## it ended up and drive back into its lane.
func _wreck_step(c: Dictionary, delta: float, pp: Vector2) -> void:
	var b: RigidBody3D = c.body
	c.pos = Vector2(b.global_position.x, b.global_position.z)
	c.yaw = b.global_rotation.y
	var f := Vector2(-sin(c.yaw), -cos(c.yaw))
	c.speed = maxf(Vector2(b.linear_velocity.x, b.linear_velocity.z).dot(f), 0.0)
	c.knock_t += delta
	var still := b.linear_velocity.length() < 0.6 and absf(b.angular_velocity.y) < 0.3
	if c.knock_t > 1.0 and still:
		if c.wreck <= 0.0:
			c.wreck = _rng.randf_range(WRECK_WAIT.x, WRECK_WAIT.y)
		c.wreck -= delta
		if c.wreck <= 0.0:
			_rejoin(c)
	if c.knock_t > 20.0 and (c.pos as Vector2).distance_to(pp) > 60.0:
		_spawn(c)


func _rejoin(c: Dictionary) -> void:
	var pts := _pts[c.road]
	var best := INF
	var best_s := 0.0
	var best_d := Vector2.ZERO
	for k in pts.size() - 1:
		var q := Geometry2D.get_closest_point_to_segment(c.pos, pts[k], pts[k + 1])
		var dd := q.distance_to(c.pos)
		if dd < best:
			best = dd
			best_s = _cum[c.road][k] + pts[k].distance_to(q)
			best_d = (pts[k + 1] - pts[k]).normalized()
	if best > 25.0:
		_spawn(c)
		return
	c.s = best_s
	# Facing back the way it came (spun round)? Drive that way, if the street allows.
	var f := Vector2(-sin(c.yaw), -cos(c.yaw))
	if _oneway[c.road] == 0 and f.dot(best_d * c.dir) < -0.3:
		c.dir = -c.dir
	c.lane = c.lane_home
	c.lane_goal = c.lane_home
	c.speed = 0.0
	c.stuck = 0.0
	_unknock(c)


func _physics_process(delta: float) -> void:
	if player == null:
		return
	var pp := _player_xz()
	var pv: Vector3 = player.linear_velocity if player is RigidBody3D else Vector3.ZERO
	var can_honk: bool = player.get("input_enabled") != false and not _horns.sounds.is_empty()
	_answer_player(pp, can_honk)
	_near.clear()
	_fresh.clear()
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
		_check_knock(c)
		if c.knocked:
			_wreck_step(c, delta, pp)
			if c.road >= 0 and (c.pos as Vector2).distance_to(pp) > DROP:
				_spawn(c)
			continue
		# Look ahead for the nearest car going the same way (or the player) in this car's path.
		var f := Vector2(-sin(c.yaw), -cos(c.yaw))
		var ahead_info := _corridor(c, f, 0.0, 0.0, FOLLOW, false, pp, pv)
		var gap: float = ahead_info[0]
		var lead: float = ahead_info[1]
		var by_player: bool = ahead_info[2]
		if c.reckless:
			_overtake(c, f, ahead_info, pp, pv, delta)
		var want: float = c.target
		# Pulling up to let passengers on and off (main roads), holding up everyone behind.
		if c.halt > 0.0:
			c.halt -= delta
			want = 0.0
		elif not c.reckless and c.speed > 3.0 and _width[c.road] >= MAIN_ROAD and _rng.randf() < PICKUP_RATE * delta:
			c.halt = _rng.randf_range(3.0, 9.0)
		if gap < FOLLOW:
			if c.reckless:     # right on your bumper
				want = minf(want, lead + maxf(gap - 0.8, 0.0) * 1.4)
			else:
				want = minf(want, lead + maxf(gap - 2.5, 0.0) * 0.8)
		var accel := 5.0 if c.reckless else 2.5
		c.speed = move_toward(c.speed, maxf(want, 0.0), (9.0 if want < c.speed else accel) * delta)
		# Ease across to the lane it wants (a reckless driver swerves).
		var lane_rate := 3.2 if c.reckless else 1.2
		var new_lane := move_toward(float(c.lane), float(c.lane_goal), lane_rate * delta)
		c.lane_v = (new_lane - float(c.lane)) / delta
		c.lane = new_lane
		c.stuck = c.stuck + delta if c.speed < 0.3 and c.halt <= 0.0 else 0.0
		c.s += c.speed * delta * c.dir
		if c.s > _length(c.road) or c.s < 0.0:
			_turn(c)
			if c.road < 0:
				continue
		_place(c, 1.0 - exp(-8.0 * delta), false, delta)
		var dist := (c.pos as Vector2).distance_to(pp)
		_honk(c, delta, by_player and gap < 12.0 and c.speed < c.target * 0.5, gap < 8.0, dist, can_honk)
		# Recycle when far away, or when jammed somewhere out of sight (one waiting right behind
		# the player just waits).
		if dist > DROP or (not by_player and c.stuck > (STUCK_TIME if dist > 80.0 else JAM_GIVEUP)):
			_spawn(c)
	_filled = true


## The nearest thing in a strip of road beside or ahead of car c: the strip is `shift` m to its
## right of where it is now, up to `reach` m ahead of its nose. Cars going the
## same way count, and the player (a thing counts until its front is `back` m behind this car's
## rear); with `oncoming`, so do cars coming the other way (their speed
## counted as negative: they close in). Returns [gap, lead speed, is it the player, the car (or
## null for the player / nothing)].
func _corridor(c: Dictionary, f: Vector2, shift: float, back: float, reach: float, oncoming: bool, pp: Vector2, pv: Vector3) -> Array:
	var r := Vector2(-f.y, f.x)
	var gap := INF
	var lead := 0.0
	var by_player := false
	var obj = null
	var span := ceili(reach / NEAR_CELL)
	var cell := Vector2i(floori(c.pos.x / NEAR_CELL), floori(c.pos.y / NEAR_CELL))
	for dx in range(-span, span + 1):
		for dz in range(-span, span + 1):
			var bucket = _near.get(Vector2i(cell.x + dx, cell.y + dz))
			if bucket == null:
				continue
			for o in bucket:
				if o == c:
					continue
				var rel: Vector2 = (o.pos as Vector2) - (c.pos as Vector2)
				var g: float = rel.dot(f) - (c.len + o.len) * 0.5
				if g < -back - float(c.len) - float(o.len) or g >= reach or absf(rel.dot(r) - shift) >= 2.2:
					continue
				var same := Vector2(-sin(o.yaw), -cos(o.yaw)).dot(f)
				var spd: float = o.speed
				if same < 0.3:
					if not oncoming or same > -0.7:
						continue        # crossing traffic, or oncoming when it doesn't matter
					spd = -spd
				if g < gap:
					gap = g
					lead = spd
					by_player = false
					obj = o
	var prel := pp - (c.pos as Vector2)
	var pg: float = prel.dot(f) - (c.len + 4.6) * 0.5
	if pg > -back - float(c.len) - 4.6 and pg < reach and absf(prel.dot(r) - shift) < 2.6 and pg < gap:
		gap = pg
		lead = Vector2(pv.x, pv.z).dot(f)
		by_player = true
		obj = null
	return [gap, lead, by_player, obj]


## A reckless driver stuck behind something slow pulls out to pass (the other lane its way, or
## the oncoming one on a two-way street) if the road there looks clear enough, and cuts back in
## as soon as there is a car's length of room, never mind whose.
func _overtake(c: Dictionary, f: Vector2, ahead: Array, pp: Vector2, pv: Vector3, delta: float) -> void:
	var w := _width[c.road]
	var lane: float = c.lane
	if not c.passing:
		var gap: float = ahead[0]
		if gap > 18.0 or ahead[1] > c.target * 0.8 or absf(float(c.lane_goal) - float(c.lane_home)) > 0.1:
			return
		var alt: float
		if _oneway[c.road] == 1:
			alt = c.lane_home - w * 0.3 if c.lane_home > 0.0 else c.lane_home + w * 0.3
		elif w >= 12.0:
			alt = w * 0.14 if c.lane_home > w * 0.25 else w * 0.36
		else:
			alt = -w * 0.25            # out into the oncoming lane
		var clear := _corridor(c, f, alt - lane, c.len, PASS_CLEAR + 15.0, true, pp, pv)
		if clear[0] > PASS_CLEAR or (clear[0] > 12.0 and clear[1] > 0.0):
			c.lane_goal = alt
			c.passing = true
			c.pass_t = 0.0
			c.pass_obj = "player" if ahead[2] else ahead[3]
		return
	c.pass_t += delta
	# Whatever it's passing: is its front behind our rear bumper yet?
	var target_pos: Vector2 = pp
	var target_len := 4.6
	if c.pass_obj is Dictionary:
		target_pos = c.pass_obj.pos
		target_len = c.pass_obj.len
	var past: bool = (target_pos - (c.pos as Vector2)).dot(f) + target_len * 0.5 < -c.len * 0.5 - 0.5
	# Then straight back in with barely any room, unless something's coming at it head on first.
	var here := _corridor(c, f, 0.0, 0.0, 25.0, true, pp, pv)
	var head_on: bool = here[0] < 12.0 and here[1] < 0.0
	if past or head_on or c.pass_t > 8.0:
		var home := _corridor(c, f, float(c.lane_home) - lane, 0.5, CUT_IN_ROOM + 3.0, false, pp, pv)
		if home[0] > CUT_IN_ROOM or head_on or c.pass_t > 8.0:
			c.lane_goal = c.lane_home
			c.passing = false
			c.pass_obj = null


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
