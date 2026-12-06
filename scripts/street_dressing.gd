## Street furniture along the baked OSM roads: double-arm lamp posts, kiosks with awnings and
## pedestrian footbridges over the main roads. The roads themselves are plain asphalt, no
## markings. (The vehicles on the streets are the moving traffic, city_traffic.gd.)
extends Node3D

const PS2 := preload("res://scripts/ps2.gd")

var roads: Array = []
var landmarks: Array = []
var half := 2300.0
var blocked := func(_p: Vector2) -> bool: return false   # the map's building test
var spawn := Vector2.ZERO  # kept clear so the car never starts inside a kiosk

var _rng := RandomNumberGenerator.new()
# Everything is built in 250 m tiles that stop drawing past a few hundred metres (tiny at 640x448).
const TILE := 250.0
const FAR_PROPS := 600.0
var _solid := {}         # tile -> SurfaceTool (vertex-coloured props)
var _body := StaticBody3D.new()
var _grid := {}          # 16 m cell -> [[Vector2, half_width, road_index], ...]


func _ready() -> void:
	_rng.seed = 7071
	add_child(_body)
	_index_roads()
	for i in roads.size():
		_furnish(i)
	_commit()


# --- Indexing --------------------------------------------------------------------------

func _pt(r: Dictionary, i: int) -> Vector2:
	return Vector2(r["p"][i][0], r["p"][i][1])


func _index_roads() -> void:
	for idx in roads.size():
		var r: Dictionary = roads[idx]
		var hw: float = r["w"] * 0.5
		for i in range(1, r["p"].size()):
			var a := _pt(r, i - 1)
			var b := _pt(r, i)
			var n := maxi(1, int(a.distance_to(b) / 8.0))
			for k in n + 1:
				var p := a.lerp(b, float(k) / n)
				var key := Vector2i(floori(p.x / 16.0), floori(p.y / 16.0))
				if not _grid.has(key):
					_grid[key] = []
				_grid[key].append([p, hw, idx])


## True if p keeps `extra` metres clear of every road except `own`.
func _clear(p: Vector2, own: int, extra: float) -> bool:
	if p.distance_to(spawn) < 40.0 or absf(p.x) > half - 30.0 or absf(p.y) > half - 30.0:
		return false
	for o in [Vector2.ZERO, Vector2(2.5, 0), Vector2(-2.5, 0), Vector2(0, 2.5), Vector2(0, -2.5)]:
		if blocked.call(p + o):
			return false
	for lm in landmarks:
		if p.distance_to(lm["pos"]) < lm["r"] + 20.0:
			return false
	var c := Vector2i(floori(p.x / 16.0), floori(p.y / 16.0))
	var reach := ceili((8.0 + extra) / 16.0)      # the widest road is 16 m
	for dx in range(-reach, reach + 1):
		for dz in range(-reach, reach + 1):
			var key := Vector2i(c.x + dx, c.y + dz)
			if not _grid.has(key):
				continue
			for e in _grid[key]:
				if e[2] != own and p.distance_to(e[0]) < e[1] + extra:
					return false
	return true


# --- Tiles ------------------------------------------------------------------------------------

func _tile(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / TILE), floori(p.y / TILE))


func _solid_at(pos: Vector3) -> SurfaceTool:
	var t := _tile(Vector2(pos.x, pos.z))
	if not _solid.has(t):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_solid[t] = st
	return _solid[t]


## Calls f(a, b, s0, len) for each segment, s0 being the arc length at its start.
func _along(r: Dictionary, f: Callable) -> void:
	var s := 0.0
	for i in range(1, r["p"].size()):
		var a := _pt(r, i - 1)
		var b := _pt(r, i)
		var l := a.distance_to(b)
		if l > 0.01:
			f.call(a, b, s, l)
		s += l


## A repeating pattern of marks (dash, gap) with a share of them rubbed out.
# --- Furniture and vehicles --------------------------------------------------------------------

## Axis-aligned-in-local-space box, yawed, with the flat shading the blocks use.
func _box(pos: Vector3, size: Vector3, col: Color, yaw: float, collide := false) -> void:
	var basis := Basis(Vector3.UP, yaw)
	var h := size * 0.5
	var faces := [
		[Vector3.UP, [Vector3(-1, 1, -1), Vector3(-1, 1, 1), Vector3(1, 1, 1), Vector3(1, 1, -1)], 1.0],
		[Vector3.RIGHT, [Vector3(1, -1, 1), Vector3(1, -1, -1), Vector3(1, 1, -1), Vector3(1, 1, 1)], 0.85],
		[Vector3.LEFT, [Vector3(-1, -1, -1), Vector3(-1, -1, 1), Vector3(-1, 1, 1), Vector3(-1, 1, -1)], 0.8],
		[Vector3.BACK, [Vector3(-1, -1, 1), Vector3(1, -1, 1), Vector3(1, 1, 1), Vector3(-1, 1, 1)], 0.9],
		[Vector3.FORWARD, [Vector3(1, -1, -1), Vector3(-1, -1, -1), Vector3(-1, 1, -1), Vector3(1, 1, -1)], 0.75],
	]
	var solid := _solid_at(pos)
	for f in faces:
		var n: Vector3 = basis * f[0]
		var shade := Color(col.r * f[2], col.g * f[2], col.b * f[2])
		var w: Array = []
		for q in f[1]:
			w.append(pos + basis * Vector3(q.x * h.x, q.y * h.y, q.z * h.z))
		for tri in [[0, 1, 2], [0, 2, 3]]:
			var vs := [w[tri[0]], w[tri[1]], w[tri[2]]]
			if (vs[1] - vs[0]).cross(vs[2] - vs[0]).dot(n) > 0.0:
				vs = [vs[0], vs[2], vs[1]]
			for v in vs:
				solid.set_color(shade)
				solid.set_normal(n)
				solid.set_uv(Vector2(0.03, 0.03))
				solid.add_vertex(v)
	if collide:
		_collider(pos, size, yaw)


func _collider(pos: Vector3, size: Vector3, yaw: float) -> void:
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	cs.transform = Transform3D(Basis(Vector3.UP, yaw), pos)
	_body.add_child(cs)


func _furnish(idx: int) -> void:
	var r: Dictionary = roads[idx]
	var w: float = r["w"]
	var hw := w * 0.5
	var segs: Array = []
	_along(r, func(a: Vector2, b: Vector2, s0: float, l: float) -> void:
		segs.append([a, b, s0, l]))
	if segs.is_empty():
		return
	var total: float = segs[-1][2] + segs[-1][3]
	var at := func(s: float) -> Array:         # [point, unit direction] at arc length s
		for sg in segs:
			if s <= sg[2] + sg[3]:
				var d: Vector2 = (sg[1] - sg[0]).normalized()
				return [sg[0] + d * (s - sg[2]), d]
		var last: Array = segs[-1]
		return [last[1], (last[1] - last[0]).normalized()]

	# Lamp posts on the main roads, alternating sides.
	if w >= 8.5 and w < 13.0:
		var side := 1.0
		var s := 20.0
		while s < total:
			var e: Array = at.call(s)
			var d: Vector2 = e[1]
			var n := Vector2(-d.y, d.x) * side
			var p: Vector2 = e[0] + n * (hw + 1.4)
			if _clear(p, idx, 3.0):
				_lamp(p, -n)
			side = -side
			s += 55.0

	# Kiosks on the side streets.
	var s2 := 25.0
	while s2 < total:
		var e: Array = at.call(s2)
		var d: Vector2 = e[1]
		var roll := _rng.randf()
		var side := 1.0 if _rng.randf() < 0.5 else -1.0
		var n := Vector2(-d.y, d.x) * side
		var yaw := atan2(-d.y, d.x)
		if roll >= 0.32 and roll < 0.4 and w < 10.0:
			var p: Vector2 = e[0] + n * (hw + 3.2)
			if _clear(p, idx, 4.0):
				_kiosk(p, yaw)
		s2 += _rng.randf_range(45.0, 90.0) if w >= 8.5 else _rng.randf_range(80.0, 170.0)

	# A footbridge over the bigger roads.
	if w >= 9.5 and w < 13.0 and total > 250.0 and _rng.randf() < 0.6:
		var e: Array = at.call(total * _rng.randf_range(0.35, 0.65))
		if _clear(e[0], idx, hw + 25.0):
			_footbridge(e[0], e[1], hw)


func _lamp(p: Vector2, toward_road: Vector2) -> void:
	var grey := Color(0.5, 0.5, 0.52)
	_box(Vector3(p.x, 4.5, p.y), Vector3(0.22, 9.0, 0.22), grey, 0.0)
	var yaw := atan2(-toward_road.y, toward_road.x)
	var tip := p + toward_road * 1.8
	_box(Vector3((p.x + tip.x) * 0.5, 9.0, (p.y + tip.y) * 0.5), Vector3(1.9, 0.14, 0.14), grey, yaw)
	_box(Vector3(tip.x, 8.85, tip.y), Vector3(1.0, 0.18, 0.45), Color(0.95, 0.9, 0.7), yaw)


## Roadside kiosk: a small box with a striped awning sticking out over the pavement.
func _kiosk(p: Vector2, yaw: float) -> void:
	var c := Vector3(p.x, 0, p.y)
	var basis := Basis(Vector3.UP, yaw)
	var awn := [Color(0.8, 0.2, 0.18), Color(0.2, 0.45, 0.75), Color(0.2, 0.6, 0.35), Color(0.9, 0.7, 0.15)]
	_box(c + basis * Vector3(0, 1.3, 0), Vector3(2.6, 2.6, 2.4), Color(0.78, 0.74, 0.66), yaw, true)
	_box(c + basis * Vector3(0, 2.7, 0.9), Vector3(2.9, 0.12, 2.0), awn[_rng.randi() % awn.size()], yaw)
	_box(c + basis * Vector3(0, 1.4, 1.22), Vector3(1.8, 0.9, 0.1), Color(0.2, 0.22, 0.26), yaw)


## Pedestrian bridge: deck high over the road with a pier and stair block on each side.
func _footbridge(p: Vector2, d: Vector2, hw: float) -> void:
	var yaw := atan2(-d.y, d.x)
	var basis := Basis(Vector3.UP, yaw)
	var c := Vector3(p.x, 0, p.y)
	var concrete := Color(0.62, 0.6, 0.57)
	var span := hw * 2.0 + 7.0
	_box(c + Vector3(0, 6.2, 0), Vector3(3.0, 0.45, span), concrete, yaw)
	for side in [1.0, -1.0]:
		var o := basis * Vector3(0, 0, side * (hw + 2.4))
		_box(c + o + Vector3(0, 3.1, 0), Vector3(1.2, 6.2, 1.2), concrete, yaw, true)
		_box(c + o + basis * Vector3(0, 0, side * 2.0) + Vector3(0, 0.9, 0), Vector3(3.0, 1.8, 3.0), concrete, yaw, true)
		_box(c + basis * Vector3(0, 7.0, side * (span * 0.5 - 0.1)), Vector3(3.0, 1.0, 0.15), Color(0.5, 0.52, 0.55), yaw)


# --- Commit ----------------------------------------------------------------------------------------

func _commit() -> void:
	var prop_mat := PS2.material(Color.WHITE, PS2.facade_texture(), true, 1.0, 0.0)
	for t in _solid:
		var pm := MeshInstance3D.new()
		pm.mesh = _solid[t].commit()
		pm.material_override = prop_mat
		pm.visibility_range_end = FAR_PROPS
		add_child(pm)
	_solid.clear()
