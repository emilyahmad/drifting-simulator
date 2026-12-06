## Giza map: the real streets and buildings of the pyramids plateau, Nazlet El-Semman and Al Haram.
## Roads come from OpenStreetMap; footprints from OSM, Google Open Buildings and Microsoft ML
## buildings (via Overture Maps), with the gaps in the satellite data filled plot by plot along
## the real blocks. All of it is baked by tools/bake_giza.py into data/giza_map.json.
## Data (c) OpenStreetMap contributors, Overture Maps Foundation, ODbL.
## Exposes the same small interface the old desert terrain had (height_at, a StaticBody3D child
## for the ground, which must stay the first physics body child).
extends Node3D

const PS2 := preload("res://scripts/ps2.gd")
const DATA := "res://data/giza_map.json"
const StreetDressing := preload("res://scripts/street_dressing.gd")

const ROAD_Y := 0.05
const GROUND_TOP := 0.04       # collision surface: a hair under the asphalt, invisible but flicker-free
const ASPHALT := Color(0.2, 0.2, 0.22)
const CHUNK := 250.0           # building tiles (the bake sorts buildings by tile; keep in step)
const PAVEMENT := Color(0.62, 0.58, 0.52)
# Past these distances a tile isn't drawn: the 640x448 picture and the dust fog hide the cut.
const FAR_BUILDINGS := 1700.0
const FAR_ROADS := 1400.0

var half := 2300.0             # playable half-size (m)
var spawn := Vector2.ZERO
var spawn_yaw := 0.0
var plateau := Vector2.ZERO
var landmarks: Array = []      # {id, name, ar, pos: Vector2, r}
var _occ := PackedByteArray()  # baked bitmap: one bit per cell where a building stands
var _occ_cell := 4.0
var _occ_n := 0
var _roads: Array = []
var _buildings: Array = []
var _road_tiles := {}
var _pave_tiles := {}
var _rng := RandomNumberGenerator.new()


func height_at(_x: float, _z: float) -> float:
	return 0.0


func _ready() -> void:
	_rng.seed = 2929
	_load()
	_ground()
	_build_roads()
	_build_buildings()
	var dressing := StreetDressing.new()
	dressing.roads = _roads
	dressing.landmarks = landmarks
	dressing.half = half
	dressing.blocked = is_occupied
	dressing.spawn = spawn
	add_child(dressing)
	_palms()
	_pyramid(landmarks[0].pos, 230.0, 139.0, 0.0)
	_pyramid(landmarks[1].pos, 215.0, 136.0, 0.0)
	_pyramid(landmarks[2].pos, 103.0, 65.0, 0.0)
	_sphinx(landmarks[3].pos)


func _load() -> void:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	half = d["half"]
	spawn = Vector2(d["spawn"][0], d["spawn"][1])
	spawn_yaw = d["spawn_yaw"]
	plateau = Vector2(d["plateau"][0], d["plateau"][1])
	_roads = d["roads"]
	_buildings = d["buildings"]
	_road_tiles = d["road_tiles"]
	_pave_tiles = d["pave_tiles"]
	_occ = Marshalls.base64_to_raw(d["occ"])
	_occ_cell = d["occ_cell"]
	_occ_n = d["occ_n"]
	for lm in d["landmarks"]:
		landmarks.append({"id": lm["id"], "name": lm["name"], "ar": lm["ar"],
				"pos": Vector2(lm["x"], lm["z"]), "r": lm["r"]})


## The road centrelines ({"w", "p", "o"}), for the street dressing and the traffic.
func get_roads() -> Array:
	return _roads


## True if a building stands on p (to the nearest 4 m cell).
func is_occupied(p: Vector2) -> bool:
	var i := floori((p.x + half) / _occ_cell)
	var j := floori((p.y + half) / _occ_cell)
	if i < 0 or j < 0 or i >= _occ_n or j >= _occ_n:
		return false
	var k := j * _occ_n + i
	return (_occ[k >> 3] >> (k & 7)) & 1 == 1


# --- Ground ------------------------------------------------------------------------

func _ground() -> void:
	var size := half * 2.0 + 6000.0     # runs on past the playable square, swallowed by fog
	var pm := PlaneMesh.new()
	pm.size = Vector2(size, size)
	var mi := MeshInstance3D.new()
	mi.mesh = pm
	mi.material_override = PS2.ground_material(Color(0.93, 0.8, 0.58), PS2.sand_texture(), false, size / 24.0, 0.6)
	add_child(mi)
	var body := StaticBody3D.new()
	add_child(body)
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(half * 2.0 + 40.0, 4.0, half * 2.0 + 40.0)
	cs.shape = box
	cs.position.y = GROUND_TOP - 2.0
	body.add_child(cs)
	# Invisible walls round the playable square.
	for w in [[Vector3(half + 2, 50, 0), Vector3(4, 100, half * 2)], [Vector3(-half - 2, 50, 0), Vector3(4, 100, half * 2)],
			[Vector3(0, 50, half + 2), Vector3(half * 2, 100, 4)], [Vector3(0, 50, -half - 2), Vector3(half * 2, 100, 4)]]:
		var wcs := CollisionShape3D.new()
		var wb := BoxShape3D.new()
		wb.size = w[1]
		wcs.shape = wb
		wcs.position = w[0]
		body.add_child(wcs)


# --- Roads -------------------------------------------------------------------------

## The baked road surface: every road merged (clean junctions and bends) and the pavements of the
## city streets beside them, one indexed mesh per tile, loaded straight from the baked arrays.
func _build_roads() -> void:
	var asphalt := PS2.ground_material(ASPHALT)
	var concrete := PS2.ground_material(PAVEMENT)
	for pair in [[_road_tiles, asphalt, ROAD_Y], [_pave_tiles, concrete, ROAD_Y + 0.004]]:
		var tiles: Dictionary = pair[0]
		for key in tiles:
			var verts: PackedVector3Array = Marshalls.base64_to_raw(tiles[key][0]).to_vector3_array()
			var normals := PackedVector3Array()
			normals.resize(verts.size())
			normals.fill(Vector3.UP)
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = verts
			arrays[Mesh.ARRAY_NORMAL] = normals
			arrays[Mesh.ARRAY_INDEX] = Marshalls.base64_to_raw(tiles[key][1]).to_int32_array()
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			mi.material_override = pair[1]
			mi.position.y = pair[2]
			mi.visibility_range_end = FAR_ROADS
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)
	_road_tiles.clear()
	_pave_tiles.clear()


# --- Palms along the main roads ------------------------------------------------------------
# Date palms from res://palm-tree.glb: a pack of palm variants laid out side by side. A few upright
# ones are picked out, each drawn as trunk + leaf MultiMeshes per 250 m tile so far tiles cull.

const PALM_SCENE := "res://palm-tree.glb"
const PALM_VARIANTS := ["M_Palm_P2_31", "M_Palm_P2_30", "M_Palm_P2_15", "M_Palm_P2_13", "M_Palm_P2_5", "M_Palm_P2_2"]
const PALM_SPACING := 24.0        # along each side of a main road
const PALM_SPACING_SMALL := 40.0  # smaller streets: only where there's open ground beside them
const PALM_GAP := 9.0             # min distance between two palms
const PALM_ROAD_CLEAR := 1.3      # trunk at least this far outside any road's edge
const FAR_PALMS := 0.0

func _palms() -> void:
	var variants := _palm_variants()
	if variants.is_empty():
		return
	# Spots: on the pavement along the main roads, both sides, and in open ground beside the
	# smaller streets; never on any road (junctions and bends included), in a building, or by
	# the monuments, and not bunched up.
	var road_grid := _road_grid()
	var taken := {}         # 8 m cell -> [Vector2]
	var by_tile := {}       # Vector2i -> [[Vector2 spot, int variant], ...]
	var n := 0
	for r in _roads:
		var w: float = r["w"]
		if w < 6.0:
			continue
		var main := w >= 8.5
		var hw := w * 0.5
		var step := PALM_SPACING if main else PALM_SPACING_SMALL
		var off := hw + (1.7 if main else 3.5)
		var pts: Array = r["p"]
		for side in [1.0, -1.0]:
			var next := _rng.randf_range(4.0, step)
			var acc := 0.0
			for i in range(1, pts.size()):
				var a := Vector2(pts[i - 1][0], pts[i - 1][1])
				var b := Vector2(pts[i][0], pts[i][1])
				var l := a.distance_to(b)
				if l < 0.01:
					continue
				var dir := (b - a) / l
				var nrm: Vector2 = Vector2(-dir.y, dir.x) * side
				while next <= acc + l:
					var at := a + dir * (next - acc)
					next += step * _rng.randf_range(0.8, 1.2)
					var p: Vector2 = at + nrm * off
					if _palm_ok(p, road_grid, taken):
						var t := Vector2i(floori(p.x / CHUNK), floori(p.y / CHUNK))
						if not by_tile.has(t):
							by_tile[t] = []
						by_tile[t].append([p, n % variants.size()])
						n += 1
				acc += l
	for t in by_tile:
		var spots: Array = by_tile[t]
		for vi in variants.size():
			var v: Dictionary = variants[vi]
			var xforms: Array[Transform3D] = []
			for e in spots:
				if e[1] != vi:
					continue
				var p: Vector2 = e[0]
				var k: int = xforms.size() + vi * 31 + t.x * 7 + t.y * 13
				var height := 9.0 + float(posmod(k * 7919, 100)) / 100.0 * 4.0     # 9-13 m
				var basis := Basis(Vector3.UP, float(posmod(k * 2654435761, 628)) / 100.0).scaled(Vector3.ONE * (height / v["height"]))
				xforms.append(Transform3D(basis, Vector3(p.x, 0, p.y)) * v["local"])
			if xforms.is_empty():
				continue
			for part in v["parts"]:
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.mesh = part[0]
				mm.instance_count = xforms.size()
				for k in xforms.size():
					mm.set_instance_transform(k, xforms[k])
				var mmi := MultiMeshInstance3D.new()
				mmi.multimesh = mm
				mmi.material_override = part[1]
				mmi.visibility_range_end = FAR_PALMS
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				add_child(mmi)


## Road segments by 16 m cell: [a, b, half-width], for keeping the palms off every road.
func _road_grid() -> Dictionary:
	var grid := {}
	for r in _roads:
		var hw: float = r["w"] * 0.5
		var pts: Array = r["p"]
		for i in range(1, pts.size()):
			var a := Vector2(pts[i - 1][0], pts[i - 1][1])
			var b := Vector2(pts[i][0], pts[i][1])
			var lo := a.min(b) - Vector2.ONE * (hw + 4.0)
			var hi := a.max(b) + Vector2.ONE * (hw + 4.0)
			for cx in range(floori(lo.x / 16.0), floori(hi.x / 16.0) + 1):
				for cz in range(floori(lo.y / 16.0), floori(hi.y / 16.0) + 1):
					var k := Vector2i(cx, cz)
					if not grid.has(k):
						grid[k] = []
					grid[k].append([a, b, hw])
	return grid


func _palm_ok(p: Vector2, road_grid: Dictionary, taken: Dictionary) -> bool:
	if p.abs().x > half - 20.0 or p.abs().y > half - 20.0 or _near_landmark(p, 20.0):
		return false
	# The trunk and a little room around it clear of buildings.
	for o in [Vector2.ZERO, Vector2(1.2, 0), Vector2(-1.2, 0), Vector2(0, 1.2), Vector2(0, -1.2)]:
		if is_occupied(p + o):
			return false
	var segs = road_grid.get(Vector2i(floori(p.x / 16.0), floori(p.y / 16.0)))
	if segs != null:
		for sg in segs:
			var q := Geometry2D.get_closest_point_to_segment(p, sg[0], sg[1])
			if p.distance_to(q) < float(sg[2]) + PALM_ROAD_CLEAR:
				return false
	var c := Vector2i(floori(p.x / 8.0), floori(p.y / 8.0))
	for dx in range(-2, 3):
		for dz in range(-2, 3):
			for o in taken.get(Vector2i(c.x + dx, c.y + dz), []):
				if p.distance_to(o) < PALM_GAP:
					return false
	if not taken.has(c):
		taken[c] = []
	taken[c].append(p)
	return true


## The picked variants: {parts: [[mesh, material], ...], local: mesh space -> metres with the trunk
## base at the origin, height: top of the crown in metres}.
func _palm_variants() -> Array:
	var packed: PackedScene = load(PALM_SCENE)
	if packed == null:
		push_warning("palm model missing: " + PALM_SCENE)
		return []
	var scene := packed.instantiate()
	var mats := {}          # source material -> PS2 material, shared across variants
	var out := []
	for vname in PALM_VARIANTS:
		var node := scene.find_child(vname, true, false)
		if node == null:
			continue
		var parts := []
		var local := Transform3D()
		var top := 0.0
		for c in node.get_children():
			if not c is MeshInstance3D:
				continue
			var mi: MeshInstance3D = c
			# Mesh -> scene root, without the variant's spot in the pack (its translation).
			var xf := mi.transform
			var up: Node = mi.get_parent()
			while up != scene and up is Node3D:
				xf = (up as Node3D).transform * xf
				up = up.get_parent()
			local = Transform3D(xf.basis, Vector3.ZERO)
			var aabb := local * mi.mesh.get_aabb()
			top = maxf(top, aabb.end.y)
			var src: Material = mi.get_active_material(0)
			if not mats.has(src):
				var tex: Texture2D = src.albedo_texture if src is BaseMaterial3D else null
				if tex == null:
					mats[src] = PS2.material(Color(0.45, 0.33, 0.22))
				elif src.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
					mats[src] = PS2.foliage_material(PS2.shrink(tex, 256))
				else:
					mats[src] = PS2.material(Color.WHITE, PS2.shrink(tex, 128), false, 1.0, 0.0)
			parts.append([mi.mesh, mats[src]])
		if not parts.is_empty() and top > 0.5:
			out.append({"parts": parts, "local": local, "height": top})
	scene.free()
	return out


func _near_landmark(c: Vector2, margin: float) -> bool:
	for lm in landmarks:
		if c.distance_to(lm["pos"]) < lm["r"] + margin:
			return true
	return false


# --- Buildings: real footprints extruded --------------------------------------------------------

## Plastered walls in sand, cream and dusty pastels, and lots of the bare red brick and grey
## concrete frame that most of Giza's blocks are left in.
const WALLS := [Color(0.9, 0.82, 0.68), Color(0.95, 0.9, 0.8), Color(0.82, 0.7, 0.55), Color(0.86, 0.78, 0.7),
		Color(0.74, 0.76, 0.78), Color(0.93, 0.8, 0.62), Color(0.88, 0.74, 0.66), Color(0.8, 0.84, 0.76)]
const BRICK := [Color(0.7, 0.4, 0.3), Color(0.64, 0.36, 0.27), Color(0.76, 0.47, 0.35)]
const STONE := Color(0.84, 0.74, 0.56)
const ROOF_SHADE := 0.82
const MOSQUE_GREEN := Color(0.3, 0.62, 0.5)

# The tile being built: plain member arrays, appended to in place, flushed into a mesh and a
# collision shape whenever the (tile-sorted) buildings move on to the next tile.
var _v := PackedVector3Array()
var _n := PackedVector3Array()
var _c := PackedColorArray()
var _uv := PackedVector2Array()
var _f := PackedVector3Array()
var _mat: ShaderMaterial
var _body: StaticBody3D


## One triangle into the current tile, wound so its front face points along `n`; optionally solid.
func _ctri(n: Vector3, a: Vector3, b: Vector3, c: Vector3, col: Color,
		ua: Vector2, ub: Vector2, uc: Vector2, solid: bool) -> void:
	if (b - a).cross(c - a).dot(n) > 0.0:
		var t := b
		b = c
		c = t
		var tu := ub
		ub = uc
		uc = tu
	_v.push_back(a)
	_v.push_back(b)
	_v.push_back(c)
	_n.push_back(n)
	_n.push_back(n)
	_n.push_back(n)
	_c.push_back(col)
	_c.push_back(col)
	_c.push_back(col)
	_uv.push_back(ua)
	_uv.push_back(ub)
	_uv.push_back(uc)
	if solid:
		_f.push_back(a)
		_f.push_back(b)
		_f.push_back(c)


func _flush_tile() -> void:
	if _v.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _v
	arrays[Mesh.ARRAY_NORMAL] = _n
	arrays[Mesh.ARRAY_COLOR] = _c
	arrays[Mesh.ARRAY_TEX_UV] = _uv
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat
	mi.visibility_range_end = FAR_BUILDINGS
	mi.visibility_range_end_margin = 100.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	if not _f.is_empty():
		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision = true
		shape.set_faces(_f)
		var cs := CollisionShape3D.new()
		cs.shape = shape
		_body.add_child(cs)
	_v = PackedVector3Array()
	_n = PackedVector3Array()
	_c = PackedColorArray()
	_uv = PackedVector2Array()
	_f = PackedVector3Array()


func _shade(col: Color, k: float) -> Color:
	return Color(col.r * k, col.g * k, col.b * k)


## Wall light: brightest facing the low winter sun in the south-west, darkest facing north-east.
func _wall_shade(n: Vector2) -> float:
	return 0.74 + 0.2 * (n.dot(Vector2(-0.6, 0.8)) * 0.5 + 0.5)


## An axis-aligned box (rooftop tanks, minaret parts) in plain colour, no collision.
func _cbox(pos: Vector3, size: Vector3, col: Color, solid := false) -> void:
	var h := size * 0.5
	var plain := Vector2(0.03, 0.03)
	var c := [Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, -h.y, h.z), Vector3(-h.x, -h.y, h.z)]
	for k in 4:
		var a: Vector3 = pos + c[k]
		var b: Vector3 = pos + c[(k + 1) % 4]
		var n := Vector3(b.z - a.z, 0, a.x - b.x).normalized()
		if n.dot(a + b - pos * 2.0) < 0.0:
			n = -n
		var col2 := _shade(col, _wall_shade(Vector2(n.x, n.z)))
		var up := Vector3(0, size.y, 0)
		_ctri(n, a, b, b + up, col2, plain, plain, plain, solid)
		_ctri(n, a, b + up, a + up, col2, plain, plain, plain, solid)
	var t := [pos + Vector3(-h.x, h.y, -h.z), pos + Vector3(h.x, h.y, -h.z), pos + Vector3(h.x, h.y, h.z), pos + Vector3(-h.x, h.y, h.z)]
	_ctri(Vector3.UP, t[0], t[1], t[2], col, plain, plain, plain, solid)
	_ctri(Vector3.UP, t[0], t[2], t[3], col, plain, plain, plain, solid)


func _build_buildings() -> void:
	var plain := Vector2(0.03, 0.03)
	_mat = PS2.material(Color.WHITE, PS2.facade_texture(), true, 1.0, 0.0)
	_body = StaticBody3D.new()
	_body.name = "Buildings"
	add_child(_body)
	var tile := Vector2i(1 << 30, 0)
	for bi in _buildings.size():
		var b: Dictionary = _buildings[bi]
		var flat: Array = b["c"]
		var n_pts := flat.size() / 2
		if n_pts < 3:
			continue
		var poly := PackedVector2Array()
		poly.resize(n_pts)
		var centre := Vector2.ZERO
		var area2 := 0.0
		for i in n_pts:
			poly[i] = Vector2(flat[i * 2], flat[i * 2 + 1])
			centre += poly[i]
		centre /= n_pts
		for i in n_pts:
			area2 += poly[i].cross(poly[(i + 1) % n_pts])
		var ccw := area2 > 0.0
		var h: float = b["h"]
		var ruin: bool = b["k"] == 1
		var hv := (bi * 2654435761) % 1000003
		var wall: Color
		if ruin:
			wall = _shade(STONE, 0.92 + (hv % 9) * 0.02)
		elif hv % 100 < 38:
			wall = BRICK[hv % BRICK.size()]
		else:
			wall = WALLS[hv % WALLS.size()]
		var t_key := Vector2i(floori(centre.x / CHUNK), floori(centre.y / CHUNK))
		if t_key != tile:
			_flush_tile()
			tile = t_key
		# Walls, with one window bay per 4 m of frontage and 3.2 m of height.
		var s := 0.0
		var uy := h / 3.2
		for i in n_pts:
			var a2: Vector2 = poly[i]
			var b2: Vector2 = poly[(i + 1) % n_pts]
			var d := b2 - a2
			var l := d.length()
			if l < 0.05:
				continue
			var n2 := Vector2(d.y, -d.x) / l if ccw else Vector2(-d.y, d.x) / l
			var n := Vector3(n2.x, 0, n2.y)
			var col := _shade(wall, _wall_shade(n2))
			var a := Vector3(a2.x, 0, a2.y)
			var bb := Vector3(b2.x, 0, b2.y)
			var up := Vector3(0, h, 0)
			var u0 := Vector2(s / 4.0, uy) if not ruin else plain
			var u1 := Vector2((s + l) / 4.0, uy) if not ruin else plain
			var u2 := Vector2((s + l) / 4.0, 0) if not ruin else plain
			var u3 := Vector2(s / 4.0, 0) if not ruin else plain
			_ctri(n, a, bb, bb + up, col, u0, u1, u2, true)
			_ctri(n, a, bb + up, a + up, col, u0, u2, u3, true)
			s += l
		# Flat roof.
		var idx := Geometry2D.triangulate_polygon(poly)
		var roof := _shade(wall, ROOF_SHADE)
		for t in range(0, idx.size(), 3):
			var p0: Vector2 = poly[idx[t]]
			var p1: Vector2 = poly[idx[t + 1]]
			var p2: Vector2 = poly[idx[t + 2]]
			_ctri(Vector3.UP, Vector3(p0.x, h, p0.y), Vector3(p1.x, h, p1.y), Vector3(p2.x, h, p2.y), roof, plain, plain, plain, true)
		if ruin or h < 6.0:
			continue
		# Rooftop clutter: water tanks and stair huts; now and then a mosque's dome and minaret.
		var area := absf(area2) * 0.5
		if area > 220.0 and hv % 1000 < 14 and Geometry2D.is_point_in_polygon(centre, poly):
			_rooftop_mosque(poly, centre, h)
		elif hv % 10 < 5 and Geometry2D.is_point_in_polygon(centre, poly):
			var off := Vector3((hv % 7 - 3) * 0.4, 0, (hv % 5 - 2) * 0.4)
			_cbox(Vector3(centre.x, h + 1.0, centre.y) + off, Vector3(2.6, 2.0, 2.6), Color(0.56, 0.56, 0.6))
			if hv % 3 == 0:
				_cbox(Vector3(centre.x - 3.0, h + 0.4, centre.y + 2.0), Vector3(1.4, 0.8, 1.4), Color(0.2, 0.22, 0.25))
	_flush_tile()
	_buildings.clear()


## A neighbourhood mosque on the roof line: a green dome over the middle and a stepped minaret
## (square shaft, octagon-ish balcony, slim top, cone cap) rising from a corner of the building.
func _rooftop_mosque(poly: PackedVector2Array, centre: Vector2, h: float) -> void:
	var plain := Vector2(0.03, 0.03)
	var stone := Color(0.9, 0.84, 0.72)
	# Dome: a drum and a low-poly hemisphere.
	_cbox(Vector3(centre.x, h + 1.0, centre.y), Vector3(9.0, 2.0, 9.0), stone)
	var segs := 8
	var rings := 3
	var rad := 4.6
	var base := h + 2.0
	for ri in rings:
		var a0 := PI * 0.5 * ri / rings
		var a1 := PI * 0.5 * (ri + 1) / rings
		for si in segs:
			var t0 := TAU * si / segs
			var t1 := TAU * (si + 1) / segs
			var p00 := Vector3(centre.x + cos(t0) * cos(a0) * rad, base + sin(a0) * rad, centre.y + sin(t0) * cos(a0) * rad)
			var p10 := Vector3(centre.x + cos(t1) * cos(a0) * rad, base + sin(a0) * rad, centre.y + sin(t1) * cos(a0) * rad)
			var p01 := Vector3(centre.x + cos(t0) * cos(a1) * rad, base + sin(a1) * rad, centre.y + sin(t0) * cos(a1) * rad)
			var p11 := Vector3(centre.x + cos(t1) * cos(a1) * rad, base + sin(a1) * rad, centre.y + sin(t1) * cos(a1) * rad)
			var mid := (p00 + p11) * 0.5
			var n := (mid - Vector3(centre.x, base, centre.y)).normalized()
			var col := _shade(MOSQUE_GREEN, 0.8 + 0.2 * n.y)
			_ctri(n, p00, p10, p11, col, plain, plain, plain, false)
			if ri < rings - 1:
				_ctri(n, p00, p11, p01, col, plain, plain, plain, false)
	# Minaret over the corner nearest the street-ward first vertex, pulled in so it sits on the roof.
	var m2 := poly[0].lerp(centre, 0.25)
	var m := Vector3(m2.x, h, m2.y)
	_cbox(m + Vector3(0, 9.0, 0), Vector3(2.6, 18.0, 2.6), stone, true)
	_cbox(m + Vector3(0, 14.0, 0), Vector3(3.8, 0.6, 3.8), Color(0.75, 0.68, 0.55))
	_cbox(m + Vector3(0, 21.0, 0), Vector3(1.8, 6.0, 1.8), stone)
	_cbox(m + Vector3(0, 24.3, 0), Vector3(2.6, 0.5, 2.6), Color(0.75, 0.68, 0.55))
	var top := m + Vector3(0, 28.5, 0)
	var r := 1.1
	var cb := [m + Vector3(-r, 24.6, -r), m + Vector3(r, 24.6, -r), m + Vector3(r, 24.6, r), m + Vector3(-r, 24.6, r)]
	for k in 4:
		var a: Vector3 = cb[k]
		var b: Vector3 = cb[(k + 1) % 4]
		var n := (b - a).cross(top - a).normalized()
		if n.dot(a + b - (m + Vector3(0, 24.6, 0)) * 2.0) < 0.0:
			n = -n
		_ctri(n, a, b, top, MOSQUE_GREEN, plain, plain, plain, false)



## Faces carry window-bay UVs on the walls (one bay per 4 m x 3.2 m floor); roofs sample plain wall.
func _add_box(st: SurfaceTool, pos: Vector3, size: Vector3, col: Color, windows := false) -> void:
	var h := size * 0.5
	var faces := [
		[Vector3.UP, [Vector3(-1, 1, -1), Vector3(-1, 1, 1), Vector3(1, 1, 1), Vector3(1, 1, -1)], 1.0, 0.0],
		[Vector3.RIGHT, [Vector3(1, -1, 1), Vector3(1, -1, -1), Vector3(1, 1, -1), Vector3(1, 1, 1)], 0.85, size.z],
		[Vector3.LEFT, [Vector3(-1, -1, -1), Vector3(-1, -1, 1), Vector3(-1, 1, 1), Vector3(-1, 1, -1)], 0.8, size.z],
		[Vector3.BACK, [Vector3(-1, -1, 1), Vector3(1, -1, 1), Vector3(1, 1, 1), Vector3(-1, 1, 1)], 0.9, size.x],
		[Vector3.FORWARD, [Vector3(1, -1, -1), Vector3(-1, -1, -1), Vector3(-1, 1, -1), Vector3(1, 1, -1)], 0.75, size.x],
	]
	for f in faces:
		var q: Array = f[1]
		var shade := Color(col.r * f[2], col.g * f[2], col.b * f[2])
		var w: Array = []
		var uv: Array = []
		for k in 4:
			w.append(pos + Vector3(q[k].x * h.x, q[k].y * h.y, q[k].z * h.z))
			if windows and f[3] > 0.0:
				var ux: float = f[3] / 4.0
				var uy: float = size.y / 3.2
				var t: float = q[k].z if absf(f[0].x) > 0.5 else q[k].x
				uv.append(Vector2(ux if t > 0.0 else 0.0, uy if q[k].y < 0.0 else 0.0))
			else:
				uv.append(Vector2(0.03, 0.03))
		_tri(st, f[0], w[0], w[1], w[2], shade, [uv[0], uv[1], uv[2]])
		_tri(st, f[0], w[0], w[2], w[3], shade, [uv[0], uv[2], uv[3]])


## Mosque: cube hall, green dome and two slender minarets with balconies and cone caps.

## Adds a triangle wound clockwise as seen from the side `normal` points to (Godot's front face).
func _tri(st: SurfaceTool, normal: Vector3, a: Vector3, b: Vector3, c: Vector3, col := Color.WHITE, uvs := []) -> void:
	var vs := [a, b, c]
	var us: Array = uvs if not uvs.is_empty() else [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]
	if (b - a).cross(c - a).dot(normal) > 0.0:
		vs = [a, c, b]
		us = [us[0], us[2], us[1]]
	for k in 3:
		st.set_color(col)
		st.set_normal(normal)
		st.set_uv(us[k])
		st.add_vertex(vs[k])


# --- Pyramids and the Sphinx ----------------------------------------------------------------

func _pyramid(at: Vector2, base: float, height: float, yaw: float) -> void:
	var hb := base * 0.5
	var apex := Vector3(0, height, 0)
	var c := [Vector3(-hb, 0, -hb), Vector3(hb, 0, -hb), Vector3(hb, 0, hb), Vector3(-hb, 0, hb)]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 4:
		var a: Vector3 = c[k]
		var b: Vector3 = c[(k + 1) % 4]
		var n := (b - a).cross(apex - a).normalized()
		if n.dot(a + b) < 0.0:      # keep it pointing outward
			n = -n
		_tri(st, n, a, apex, b, Color.WHITE, [Vector2(0, 0), Vector2(0.5, 1), Vector2(1, 0)])
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = PS2.material(Color(0.86, 0.72, 0.5), PS2.sand_texture(), false, base / 10.0, 0.5)
	mi.position = Vector3(at.x, 0, at.y)
	mi.rotation.y = yaw
	add_child(mi)
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := ConvexPolygonShape3D.new()
	shape.points = PackedVector3Array([c[0], c[1], c[2], c[3], apex])
	cs.shape = shape
	body.add_child(cs)
	body.position = mi.position
	body.rotation.y = yaw
	add_child(body)


## Lion body, paws and a blocky head, looking east down the plateau.
func _sphinx(at: Vector2) -> void:
	var col := Color(0.84, 0.68, 0.46)
	var parts := [
		[Vector3(0, 6, 0), Vector3(57, 12, 19)],            # body
		[Vector3(35, 4, 6), Vector3(16, 8, 5)],             # paws
		[Vector3(35, 4, -6), Vector3(16, 8, 5)],
		[Vector3(18, 17, 0), Vector3(14, 22, 14)],          # head
		[Vector3(18, 30, 0), Vector3(17, 5, 17)],           # headdress
	]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var body := StaticBody3D.new()
	body.position = Vector3(at.x, 0, at.y)
	for p in parts:
		_add_box(st, p[0], p[1], col)
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = p[1]
		cs.shape = bs
		cs.position = p[0]
		body.add_child(cs)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = PS2.material(Color.WHITE, null, true)
	mi.position = body.position
	add_child(mi)
	add_child(body)
