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
const Siren := preload("res://scripts/siren.gd")
const PS2 := preload("res://scripts/ps2.gd")

## Police: a share of the traffic are white patrol cars with a light bar. Speed past one (or ram
## it) and the lights and siren come on and it comes after you, joined by any others nearby,
## driving straight at you through the traffic. Lose them (get far enough away for long enough)
## or stop and let them catch you, and they give up.
signal pursuit(state: String)     # "start", "escaped", "caught"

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
const JAM_GIVEUP := 25.0       # ...even when close by, after this long (gridlock breaker)
# Self-regulation, so a jam never locks up for good: held up by a stopped car, a driver first
# squeezes round it (any gap in the next lane or the oncoming one will do), and if that's no
# good either, after a while just noses through (traffic cars don't collide with each other).
const LOD_DIST := 130.0        # cars further than this from the player think only every...
const LOD_EVERY := 3           # ...this many ticks (their bodies keep the last velocity between)
const SQUEEZE_AFTER := 3.0     # s stopped behind a car before pulling round it
const NOSE_AFTER := 9.0        # s stopped before nosing through regardless
const UTURN_AFTER := 6.0       # s stopped in a queue before giving up on this street and turning round
const JAM_LOOK := 25.0         # m into a street a driver looks to see if it's backed up
const NOSE_TIME := 2.5
const RECKLESS_SHARE := 0.15
const RECKLESS_MAX_SPEED := 22.0      # ~80 km/h
const PASS_CLEAR := 40.0              # free road an overtaker wants ahead in the other lane
const CUT_IN_ROOM := 2.5              # ...and how little room it leaves when it cuts back in
const KNOCK_DV := 1.4                 # m/s off what it was told to do = something hit it
const KNOCK_SPIN := 0.7               # rad/s likewise
const WRECK_WAIT := Vector2(3.0, 8.0) # s it sits after coming to rest, before driving on
const COPS := 16                      # patrol cars among the traffic
const CHASE_SPEED_MPH := 150.0        # go faster than this...
const CHASE_SPEED_KMH := CHASE_SPEED_MPH * 1.609344
const COP_NEAR := 18.0                # m: ...this close to a cop and it comes after you
const COP_JOIN := 90.0                # other cops this close join in
const MAX_CHASERS := 2
const CHASE_GRACE := 3.0              # s a cop sits with its siren on, sizing you up, before it pulls out
const CHASE_SPEED := 30.0             # m/s top speed of a chasing cop (~108 km/h): you can outrun them
const CHASE_TURN := 2.6               # rad/s
const SIGHT := 160.0                  # m: how far a patrol car can pick you out, given a clear line of sight
const LOSE_DIST := 110.0              # m: further than this from every chaser, or out of all their sight...
const LOSE_TIME := 5.0                # ...for this long and you've lost them
const SIREN_NEAR := 12.0              # m: siren at full volume inside this...
const SIREN_FAR := 260.0              # m: ...fading smoothly to silence by this (past LOSE_DIST)
const SIREN_DB := -3.0
const CATCH_DIST := 14.0              # stopped this close to a chaser...
const CATCH_TIME := 2.5               # ...for this long and you're caught

var player: Node3D
var walkers: Array[Vector2] = []   # people out in the carriageway (street_life fills it): brake for them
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
var _tick := 0
var _walk_grid := {}           # Vector2i cell -> walkers in it, rebuilt each tick
var _fresh := {}
var _fresh_pos: Array[Vector2] = []               # Vector2i cell -> cars placed there since the last rebuild
var _filled := false
var _player_honking := false
var _siren := Siren.new()
var _chase := false
var _lose_t := 0.0
var _last_known := Vector2.ZERO        # where a chaser last had eyes on the player
var _catch_t := 0.0
var _civ_models: Array[int] = []  # CarModels.TRAFFIC entries ordinary traffic may use (everything but police cars)
var _cop_models: Array[int] = []  # ...and the ones reserved for the police
var _flash_t := 0.0
var _cooldown := 0.0              # s after a chase before another can start


func _ready() -> void:
	_rng.seed = 4242
	_horns.start()
	_siren.start()
	_index()
	# Police cars are only ever the pack's police models, and nobody else drives those.
	for m in CarModels.TRAFFIC.size():
		if String(CarModels.TRAFFIC[m]["name"]).contains("POLICE"):
			_cop_models.append(m)
		else:
			_civ_models.append(m)
	for i in COUNT:
		if i < COPS and not _cop_models.is_empty():
			var model := _cop_models[i % _cop_models.size()]
			var c := _make(model)
			_police(c, model)
			_cars.append(c)
		else:
			_cars.append(_make(_civ_models[i % _civ_models.size()]))


func _exit_tree() -> void:
	_horns.finish()
	_siren.finish()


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
			"cmd_v": Vector3.ZERO, "cmd_w": 0.0, "knocked": false, "knock_t": 0.0, "wreck": 0.0,
			"cop": false, "chasing": false, "chase_stuck": 0.0, "back_t": 0.0, "lights": null,
			"siren": null, "light": null, "vis": vis, "nose": 0.0,
			"leaving": false, "leave_wait": 0.0, "leave_t": 0.0, "sees": true}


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
		_fresh_pos.append(best[3])
		c.reckless = not c.cop and _rng.randf() < RECKLESS_SHARE
		c.patience = _rng.randf_range(0.15, 0.6) if c.reckless else _rng.randf_range(0.4, 2.2)
		_set_road(c, ri, s, dir)
		c.speed = c.target * 0.5
		c.stuck = 0.0
		c.blocked = 0.0
		c.halt = 0.0
		c.passing = false
		c.leaving = false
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
	if not _filled:           # the first fill: no hash yet
		for o in _cars:
			if not is_same(o, me) and o.road >= 0 and (o.pos as Vector2).distance_squared_to(p) < gap * gap:
				return false
		return true
	var cell := Vector2i(floori(p.x / NEAR_CELL), floori(p.y / NEAR_CELL))
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var bucket = _near.get(Vector2i(cell.x + dx, cell.y + dz))
			if bucket == null:
				continue
			for o in bucket:
				if not is_same(o, me) and o.road >= 0 and (o.pos as Vector2).distance_squared_to(p) < gap * gap:
					return false
	for q in _fresh_pos:
		if q.distance_squared_to(p) < gap * gap:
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
	# Prefer the streets that aren't backed up (a stopped car near the entrance counts for most).
	var weights := []
	var total := 0.0
	for o in options:
		var wgt := 1.0 / (1.0 + _jam_score(o[0], o[1], o[2], c))
		weights.append(wgt)
		total += wgt
	var roll := _rng.randf() * total
	var pick: Array = options[options.size() - 1]
	for k in options.size():
		roll -= weights[k]
		if roll <= 0.0:
			pick = options[k]
			break
	var keep_speed: float = c.speed
	_set_road(c, pick[0], pick[1], pick[2])
	c.speed = minf(keep_speed, c.target)


## How backed-up street `ri` looks from its start `s` heading `dir`: the cars ahead on it around
## JAM_LOOK m in, a stopped one counting four times a moving one.
func _jam_score(ri: int, s: float, dir: int, me: Dictionary) -> float:
	var p: Vector2 = _at(ri, clampf(s + JAM_LOOK * dir, 0.0, _length(ri)))[0]
	var cell := Vector2i(floori(p.x / NEAR_CELL), floori(p.y / NEAR_CELL))
	var score := 0.0
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var bucket = _near.get(Vector2i(cell.x + dx, cell.y + dz))
			if bucket == null:
				continue
			for o in bucket:
				if o.road == ri and not is_same(o, me) and (o.pos as Vector2).distance_to(p) < 30.0:
					score += 2.0 if o.speed < 1.0 else 0.5
	return score


## Is there room to turn round here: the spot 10 m on in the other direction, in this car's lane
## of that carriageway, free of cars?
func _uturn_clear(c: Dictionary) -> bool:
	var d2: int = -int(c.dir)
	var at: Array = _at(c.road, clampf(float(c.s) + 10.0 * d2, 0.0, _length(c.road)))
	var d: Vector2 = (at[1] as Vector2) * d2
	var p: Vector2 = (at[0] as Vector2) + Vector2(-d.y, d.x) * float(c.lane_home)
	return _clear_of_cars(c, p, 7.0)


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
	_police_step(delta, pp, pv)
	var cam := get_viewport().get_camera_3d()
	var cam_f := Vector2.ZERO
	if cam:
		cam_f = Vector2(-cam.global_basis.z.x, -cam.global_basis.z.z).normalized()
	_near.clear()
	_fresh.clear()
	_fresh_pos.clear()
	_walk_grid.clear()
	for wp in walkers:
		var wk := Vector2i(floori(wp.x / NEAR_CELL), floori(wp.y / NEAR_CELL))
		if not _walk_grid.has(wk):
			_walk_grid[wk] = []
		_walk_grid[wk].append(wp)
	for c in _cars:
		if c.road >= 0:
			var k := Vector2i(floori(c.pos.x / NEAR_CELL), floori(c.pos.y / NEAR_CELL))
			if not _near.has(k):
				_near[k] = []
			_near[k].append(c)
	_tick += 1
	for ci in _cars.size():
		var c: Dictionary = _cars[ci]
		if c.road < 0:
			_spawn(c)
			continue
		if c.chasing:
			continue
		if c.leaving:
			_leave_drive(c, delta, pp)
			continue
		var far: bool = (c.pos as Vector2).distance_squared_to(pp) > LOD_DIST * LOD_DIST
		if far and not c.knocked and (_tick + ci) % LOD_EVERY != 0:
			continue
		var dt := delta * LOD_EVERY if far and not c.knocked else delta
		_check_knock(c)
		if c.knocked:
			_wreck_step(c, dt, pp)
			if c.road >= 0 and (c.pos as Vector2).distance_to(pp) > DROP:
				_spawn(c)
			continue
		# Look ahead for the nearest car going the same way (or the player) in this car's path.
		var f := Vector2(-sin(c.yaw), -cos(c.yaw))
		var ahead_info := _corridor(c, f, 0.0, 0.0, FOLLOW, false, pp, pv)
		var gap: float = ahead_info[0]
		var lead: float = ahead_info[1]
		var by_player: bool = ahead_info[2]
		var by_car: bool = gap < FOLLOW and not by_player and ahead_info[3] != null
		if c.nose > 0.0:
			c.nose -= dt
			gap = INF                   # nosing through whatever's stuck in front
		elif by_car and c.stuck > NOSE_AFTER:
			c.nose = NOSE_TIME
		if c.reckless or c.passing or (by_car and c.stuck > SQUEEZE_AFTER):
			_overtake(c, f, ahead_info, pp, pv, dt)
		var want: float = c.target
		# Pulling up to let passengers on and off (main roads), holding up everyone behind.
		if c.halt > 0.0:
			c.halt -= dt
			want = 0.0
		elif not c.reckless and not c.cop and c.speed > 3.0 and _width[c.road] >= MAIN_ROAD and _rng.randf() < PICKUP_RATE * dt:
			c.halt = _rng.randf_range(2.5, 6.0)
		if gap < FOLLOW:
			if c.reckless:     # right on your bumper
				want = minf(want, lead + maxf(gap - 0.8, 0.0) * 1.4)
			else:
				want = minf(want, lead + maxf(gap - 2.5, 0.0) * 0.8)
		var accel := 5.0 if c.reckless else 2.5
		c.speed = move_toward(c.speed, maxf(want, 0.0), (9.0 if want < c.speed else accel) * dt)
		# Ease across to the lane it wants (a reckless driver swerves).
		var lane_rate := 3.2 if c.reckless else 1.2
		var new_lane := move_toward(float(c.lane), float(c.lane_goal), lane_rate * dt)
		c.lane_v = (new_lane - float(c.lane)) / dt
		c.lane = new_lane
		c.stuck = c.stuck + dt if c.speed < 0.3 and c.halt <= 0.0 else 0.0
		# Stuck in a queue on a two-way street for a while: give up and go the other way.
		if by_car and not c.reckless and c.stuck > UTURN_AFTER and c.nose <= 0.0 and not c.passing \
				and _oneway[c.road] == 0 and (c.pos as Vector2).distance_to(pp) > 20.0 and _uturn_clear(c):
			c.dir = -c.dir
			c.lane = c.lane_home
			c.lane_goal = c.lane_home
			c.stuck = 0.0
			c.speed = 0.0
		c.s += c.speed * dt * c.dir
		if c.s > _length(c.road) or c.s < 0.0:
			_turn(c)
			if c.road < 0:
				continue
		_place(c, 1.0 - exp(-8.0 * dt), false, dt)
		var dist := (c.pos as Vector2).distance_to(pp)
		_honk(c, dt, by_player and gap < 12.0 and c.speed < c.target * 0.5, gap < 8.0, dist, can_honk)
		# Recycle when far away, or when jammed somewhere out of sight (one waiting right behind
		# the player just waits).
		var unseen: bool = dist > 80.0 or ((c.pos as Vector2) - pp).dot(cam_f) < -10.0
		if dist > DROP or (not by_player and c.stuck > (STUCK_TIME if unseen else JAM_GIVEUP)):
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
				if is_same(o, c):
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
	if not _walk_grid.is_empty() and (c.pos as Vector2).distance_squared_to(pp) < 140.0 * 140.0:
		for dx in range(-span, span + 1):
			for dz in range(-span, span + 1):
				var wb = _walk_grid.get(Vector2i(cell.x + dx, cell.y + dz))
				if wb == null:
					continue
				for wp in wb:
					var wrel: Vector2 = (wp as Vector2) - (c.pos as Vector2)
					var wg: float = wrel.dot(f) - float(c.len) * 0.5 - 1.0
					if wg > -0.5 and wg < reach and wg < gap and absf(wrel.dot(r) - shift) < 2.0:
						gap = maxf(wg, 0.0)
						lead = 0.0
						by_player = false
						obj = null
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
		var squeezing: bool = float(c.stuck) > SQUEEZE_AFTER
		if clear[0] > PASS_CLEAR or (clear[0] > 12.0 and clear[1] > 0.0) or (squeezing and clear[0] > 8.0):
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


# --- Police -------------------------------------------------------------------------------

## Turn a traffic car into a patrol car: washed white, a blue stripe down each side, a light bar.
## Marks a car as a patrol car: it's one of the pack's own police models, left exactly as it is
## (no repaint, stripes or extra light bar), plus a siren and a flashing light for pursuits.
func _police(c: Dictionary, model: int) -> void:
	c.cop = true
	c.lights = []
	var vis: MeshInstance3D = c.vis
	var size: Vector3 = Vector3(vis.get_aabb().size.x, vis.get_aabb().size.z, vis.get_aabb().size.y) * vis.basis.get_scale().x
	var b: RigidBody3D = c.body
	var top := CarModels.GROUND_Y + size.y - 0.05
	var siren := AudioStreamPlayer3D.new()
	siren.pitch_scale = _rng.randf_range(0.97, 1.03)
	siren.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_PHYSICS_STEP
	# Loudness is set from distance each tick in _siren_fade(); the 3D player still pans and
	# muffles it (high frequencies roll off with distance).
	siren.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	siren.attenuation_filter_db = -18.0
	siren.max_distance = SIREN_FAR
	siren.volume_db = -80.0
	siren.position.y = top
	b.add_child(siren)
	c.siren = siren
	var light := OmniLight3D.new()
	light.omni_range = 9.0
	light.light_energy = 0.0
	light.position = Vector3(0, top + 0.5, 0)
	light.shadow_enabled = false
	b.add_child(light)
	c.light = light


func _police_step(delta: float, pp: Vector2, pv: Vector3) -> void:
	_flash_t += delta
	var cam := get_viewport().get_camera_3d()
	if cam and cam.doppler_tracking == Camera3D.DOPPLER_TRACKING_DISABLED:
		cam.doppler_tracking = Camera3D.DOPPLER_TRACKING_PHYSICS_STEP
	var kmh := Vector2(pv.x, pv.z).length() * 3.6
	var rammed := false
	var nearest := INF
	var chasers := 0
	for c in _cars:
		if not c.cop or c.road < 0:
			continue
		var d := (c.pos as Vector2).distance_to(pp)
		if c.chasing:
			chasers += 1
			nearest = minf(nearest, d)
		elif c.knocked and d < 12.0 and c.knock_t < 0.2 and kmh > 15.0:
			rammed = true              # the player just hit a cop
	_cooldown = maxf(_cooldown - delta, 0.0)
	if not _chase and _cooldown <= 0.0:
		var trigger := rammed
		if not trigger and kmh > CHASE_SPEED_KMH and player.get("input_enabled") != false:
			for c in _cars:
				if c.cop and c.road >= 0 and not c.knocked and (c.pos as Vector2).distance_to(pp) < COP_NEAR and _sees_player(c, pp):
					trigger = true
					break
		if trigger:
			_chase = true
			_lose_t = 0.0
			_catch_t = 0.0
			_last_known = pp
			pursuit.emit("start")
	if _chase:
		# Bring in the nearest cops, up to MAX_CHASERS.
		if chasers < MAX_CHASERS:
			var free := []
			for c in _cars:
				if c.cop and c.road >= 0 and not c.chasing:
					var d := (c.pos as Vector2).distance_to(pp)
					if d < COP_JOIN:
						free.append([d, c])
			free.sort_custom(func(a, b): return a[0] < b[0])
			for k in mini(free.size(), MAX_CHASERS - chasers):
				_start_chasing(free[k][1])
				chasers += 1
				nearest = minf(nearest, free[k][0])
		# Who can see you: close enough, with nothing in the way. Nobody for a while and you've lost them.
		var seen := false
		for c in _cars:
			if c.chasing:
				c.sees = _sees_player(c, pp)
				if c.sees:
					seen = true
		if seen:
			_last_known = pp
		_lose_t = _lose_t + delta if (not seen or nearest > LOSE_DIST) else 0.0
		_catch_t = _catch_t + delta if nearest < CATCH_DIST and kmh < 6.0 else 0.0
		if _lose_t > LOSE_TIME or _catch_t > CATCH_TIME or chasers == 0:
			var how := "caught" if _catch_t > CATCH_TIME else "escaped"
			_chase = false
			_cooldown = 10.0
			for c in _cars:
				if c.chasing:
					_stop_chasing(c, pp, how == "caught")
			pursuit.emit(how)
	for c in _cars:
		if c.chasing:
			_chase_drive(c, delta, pp, pv)
			_siren_fade(c, pp)


## Can this patrol car pick the player out: within SIGHT, and no building or wall in between?
func _sees_player(c: Dictionary, pp: Vector2) -> bool:
	var d := (c.pos as Vector2).distance_to(pp)
	if d > SIGHT:
		return false
	if d < 8.0:
		return true
	var b: RigidBody3D = c.body
	var from := Vector3(c.pos.x, b.global_position.y + 1.3, c.pos.y)
	var to := Vector3(pp.x, player.global_position.y + 0.8, pp.y)
	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.collision_mask = 1          # the world: buildings, walls and landmarks
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


## Fades a chaser's siren out with distance: full volume up close, a steep (cubic) falloff
## so it thins out quickly, then silence at SIREN_FAR instead of a hard cut.
func _siren_fade(c: Dictionary, pp: Vector2) -> void:
	var d := (c.pos as Vector2).distance_to(pp)
	var t := clampf((d - SIREN_NEAR) / (SIREN_FAR - SIREN_NEAR), 0.0, 1.0)
	var amp := pow(1.0 - t, 3.0)
	(c.siren as AudioStreamPlayer3D).volume_db = SIREN_DB + linear_to_db(maxf(amp, 0.0001))


func _start_chasing(c: Dictionary) -> void:
	c.chasing = true
	c.grace = CHASE_GRACE
	c.sees = false
	c.leaving = false
	c.chase_stuck = 0.0
	c.back_t = 0.0
	c.halt = 0.0
	c.passing = false
	_unknock(c)
	var b: RigidBody3D = c.body
	b.collision_mask = 1 | LAYER | PLAYER_LAYER        # walls, traffic and you
	var sp: AudioStreamPlayer3D = c.siren
	_siren_fade(c, _player_xz())
	if _siren.stream:
		sp.stream = _siren.stream
		sp.play(_rng.randf() * 8.0)        # each car somewhere else in the cycle


func _stop_chasing(c: Dictionary, pp: Vector2, caught := false) -> void:
	c.chasing = false
	(c.siren as AudioStreamPlayer3D).stop()
	(c.light as OmniLight3D).light_energy = 0.0
	if (c.pos as Vector2).distance_to(pp) > 120.0:
		_spawn(c)
	else:
		# Pull up, sit a moment (longer if it just stopped you), then drive off: see _leave_drive.
		c.leaving = true
		c.leave_wait = 2.5 if caught else 0.6
		c.leave_t = 0.0
		c.back_t = 0.0
		c.chase_stuck = 0.0
		_nearest_road(c)


## A cop that's done with you: wait, then steer out onto the nearest street, turned to face away
## from the player (a proper U-turn if it has to, backing up when boxed in), and once it's lined
## up in its lane hand it back to the ordinary traffic driving, which takes it off down the road.
func _leave_drive(c: Dictionary, delta: float, pp: Vector2) -> void:
	var b: RigidBody3D = c.body
	c.pos = Vector2(b.global_position.x, b.global_position.z)
	c.yaw = b.global_rotation.y
	var f := Vector2(-sin(c.yaw), -cos(c.yaw))
	var real_speed := Vector2(b.linear_velocity.x, b.linear_velocity.z).dot(f)
	if c.leave_wait > 0.0:
		c.leave_wait -= delta
		b.linear_velocity = b.linear_velocity.lerp(Vector3.ZERO, 1.0 - exp(-3.0 * delta))
		b.angular_velocity = Vector3.ZERO
		c.speed = maxf(real_speed, 0.0)
		if c.leave_wait <= 0.0:
			_leave_pick_road(c, pp)
			if c.road < 0:
				return
		return
	c.leave_t += delta
	# Where it is along its street, and how far off its lane.
	var near := _project(c.road, c.pos)
	var s_now: float = near[0]
	var at: Array = _at(c.road, s_now)
	var d: Vector2 = (at[1] as Vector2) * c.dir
	var right := Vector2(-d.y, d.x)
	var off := ((c.pos as Vector2) - (at[0] as Vector2)).dot(right)
	var road_yaw := atan2(-d.x, -d.y)
	var head_err := wrapf(road_yaw - float(c.yaw), -PI, PI)
	if absf(head_err) < 0.3 and absf(off - float(c.lane_home)) < 1.2:
		# Lined up: carry on as ordinary traffic from right here.
		c.leaving = false
		c.s = s_now
		c.lane = off
		c.lane_goal = c.lane_home
		c.lane_v = 0.0
		c.speed = clampf(real_speed, 0.0, float(c.target))
		c.stuck = 0.0
		c.halt = 0.0
		c.cmd_v = b.linear_velocity
		c.cmd_w = b.angular_velocity.y
		_unknock(c)
		return
	if c.leave_t > 12.0:          # hopelessly boxed in: give up and go elsewhere
		_spawn(c)
		c.leaving = false
		return
	# Aim at a spot in its lane a little way down the street.
	var aim_at: Array = _at(c.road, s_now + float(c.dir) * 9.0)
	var ad: Vector2 = (aim_at[1] as Vector2) * c.dir
	var aim: Vector2 = (aim_at[0] as Vector2) + Vector2(-ad.y, ad.x) * float(c.lane_home)
	var to := aim - (c.pos as Vector2)
	var err := wrapf(atan2(-to.x, -to.y) - float(c.yaw), -PI, PI)
	var turn := clampf(err * 3.0, -CHASE_TURN, CHASE_TURN)
	var want := 7.0 * clampf(1.0 - absf(err) / PI * 0.8, 0.35, 1.0)
	if c.back_t > 0.0:
		c.back_t -= delta
		want = -4.0
		turn = -turn
	elif real_speed < 0.5:
		c.chase_stuck += delta
		if c.chase_stuck > 1.2:
			c.chase_stuck = 0.0
			c.back_t = 1.0
	else:
		c.chase_stuck = maxf(float(c.chase_stuck) - delta, 0.0)
	c.speed = move_toward(float(c.speed), want, 6.0 * delta)
	var cmd := Vector3(f.x, 0, f.y) * float(c.speed)
	b.linear_velocity = b.linear_velocity.lerp(cmd, 1.0 - exp(-6.0 * delta))
	b.angular_velocity = Vector3(0, turn * clampf(absf(real_speed) / 4.0, 0.4, 1.0) * (1.0 if want >= 0.0 else -1.0), 0)


## Settle a leaving cop on the nearest street, driving away from the player (one-way streets
## only one way), in its proper lane at that street's speed.
func _leave_pick_road(c: Dictionary, pp: Vector2) -> void:
	_nearest_road(c)
	var near := _project(c.road, c.pos)
	if near[1] > 25.0:
		_spawn(c)
		c.leaving = false
		return
	var dir := 1
	if _oneway[c.road] == 0:
		var t: Vector2 = _at(c.road, near[0])[1]
		var away := (c.pos as Vector2) - pp
		if away.length() < 3.0:            # right beside you: keep the way it's facing
			away = Vector2(-sin(c.yaw), -cos(c.yaw))
		dir = 1 if t.dot(away) >= 0.0 else -1
	_set_road(c, c.road, near[0], dir)
	c.back_t = 0.0
	c.chase_stuck = 0.0


## [distance along road ri of the point nearest p, how far p is from it].
func _project(ri: int, p: Vector2) -> Array:
	var pts := _pts[ri]
	var best := INF
	var best_s := 0.0
	for k in pts.size() - 1:
		var q := Geometry2D.get_closest_point_to_segment(p, pts[k], pts[k + 1])
		var dd := q.distance_to(p)
		if dd < best:
			best = dd
			best_s = _cum[ri][k] + pts[k].distance_to(q)
	return [best_s, best]


## Point a car's road at whichever street is nearest it (after it went off chasing).
func _nearest_road(c: Dictionary) -> void:
	var cell := _cell(c.pos)
	var best := INF
	for dx in range(-2, 3):
		for dz in range(-2, 3):
			var key := Vector2i(cell.x + dx, cell.y + dz)
			if not _grid.has(key):
				continue
			for sg in _grid[key]:
				var q := Geometry2D.get_closest_point_to_segment(c.pos, _pts[sg.x][sg.y], _pts[sg.x][sg.y + 1])
				var d := q.distance_to(c.pos)
				if d < best:
					best = d
					c.road = sg.x


## Flat out at the player: aim a little ahead of where they're going, steer at a fixed rate,
## brake for hard turns, back up and swing round when stuck on a wall.
func _chase_drive(c: Dictionary, delta: float, pp: Vector2, pv: Vector3) -> void:
	var b: RigidBody3D = c.body
	c.pos = Vector2(b.global_position.x, b.global_position.z)
	c.yaw = b.global_rotation.y
	var f := Vector2(-sin(c.yaw), -cos(c.yaw))
	var dist := (c.pos as Vector2).distance_to(pp)
	var aim := pp + Vector2(pv.x, pv.z) * clampf(dist / 40.0, 0.0, 1.2)
	if not c.sees:
		# Lost sight of you: go to where you were last seen (and slow to a crawl on arrival).
		aim = _last_known
	var to := aim - (c.pos as Vector2)
	var want_yaw := atan2(-to.x, -to.y)
	var err := wrapf(want_yaw - float(c.yaw), -PI, PI)
	var real_speed := Vector2(b.linear_velocity.x, b.linear_velocity.z).dot(f)
	var turn := clampf(err * 3.0, -CHASE_TURN, CHASE_TURN)
	var want := CHASE_SPEED * clampf(1.15 - absf(err) / PI * 1.4, 0.3, 1.0)
	if float(c.get("grace", 0.0)) > 0.0:
		c.grace = float(c.grace) - delta
		want = 0.0
		turn = 0.0
	if not c.sees:
		want = minf(want, maxf(to.length() * 0.5, 0.0))
	elif dist < 18.0:
		want = minf(want, Vector2(pv.x, pv.z).length() * (0.85 if dist < 8.0 else 1.0) + maxf(dist - 8.0, 0.0) * 0.6)   # don't plough through you
	# Stuck against something: reverse out, wheels turned the other way.
	if c.back_t > 0.0:
		c.back_t -= delta
		want = -8.0
		turn = -turn
	elif float(c.speed) > 6.0 and real_speed < 2.0 or (real_speed < 1.0 and want > 5.0):
		c.chase_stuck += delta
		if c.chase_stuck > 1.0:
			c.chase_stuck = 0.0
			c.back_t = 1.1
	else:
		c.chase_stuck = maxf(float(c.chase_stuck) - delta, 0.0)
	c.speed = move_toward(float(c.speed), want, (14.0 if want < float(c.speed) else 6.0) * delta)
	# Keep the momentum it really has after a hit (blend toward the command, don't snap).
	var cmd := Vector3(f.x, 0, f.y) * float(c.speed)
	b.linear_velocity = b.linear_velocity.lerp(cmd, 1.0 - exp(-6.0 * delta))
	b.angular_velocity = Vector3(0, turn * clampf(absf(real_speed) / 6.0, 0.3, 1.0) * (1.0 if want >= 0.0 else -1.0), 0)
	# Lights: red and blue flashing in turn.
	var phase := fmod(_flash_t * 3.2, 1.0)
	var red_on := phase < 0.5
	var light: OmniLight3D = c.light
	light.light_color = Color(1.0, 0.15, 0.1) if red_on else Color(0.2, 0.35, 1.0)
	light.light_energy = 2.5 if dist < 120.0 else 0.0


## Traffic within r of p, for the street life to get out of the way of: [[pos, velocity], ...].
func cars_near(p: Vector2, r: float) -> Array:
	var out := []
	var span := ceili(r / NEAR_CELL)
	var cell := Vector2i(floori(p.x / NEAR_CELL), floori(p.y / NEAR_CELL))
	for dx in range(-span, span + 1):
		for dz in range(-span, span + 1):
			var bucket = _near.get(Vector2i(cell.x + dx, cell.y + dz))
			if bucket == null:
				continue
			for c in bucket:
				if (c.pos as Vector2).distance_squared_to(p) < r * r:
					var v: Vector3 = (c.body as RigidBody3D).linear_velocity
					if v.x * v.x + v.z * v.z > 6.0:          # only moving ones can run anyone over
						out.append([c.pos, Vector2(v.x, v.z)])
	return out

