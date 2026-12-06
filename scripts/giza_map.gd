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
const Cairo := preload("res://scripts/cairo.gd")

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

# --- The Nile ------------------------------------------------------------------------------
# Not where the real one is (that's 8 km east): a squeezed-up, played-up Cairo is brought in on
# the east side of the map - the river winding north-south, Gezira island in the middle of it
# with the Cairo Tower, the real roads that cross it turned into bridges (Qasr al-Nil, with its
# lions, among them), stone quays along the banks and the Nahdet Masr statue on the west bank.
const NILE_X := 1050.0
const NILE_W := 230.0
const WATER_Y := -1.3
const ISLAND_Z := Vector2(-400.0, 420.0)
const ISLAND_W := 78.0         # half-width at its widest
const BRIDGE_MIN_W := 7.5      # roads at least this wide that cross the river become bridges
var bridges: Array = []        # bridge spans over the water: [a: Vector2, b: Vector2, half width, road index]
var qasr_al_nil := -1          # the road whose bridge gets the lions
var cairo_spots := {}          # "tower", "lions": [[pos, dir], ...], "statue": Vector2
var _bridge_grid := {}         # 16 m cell -> bridge spans near it
var _seg_grid := {}            # 32 m cell -> [a, b, half width] road segments (for clearances)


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
	var cairo := Cairo.new()
	cairo.map = self
	add_child(cairo)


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
	_river_roads()
	_cairo_spots()


## Roads meet the river: the wide ones that cross it become bridges (kept whole, their spans over
## the water noted); every other road stops at the quay.
func _river_roads() -> void:
	var kept := []
	for ri in _roads.size():
		var r: Dictionary = _roads[ri]
		var pts: Array = r["p"]
		var crossing := float(r["w"]) >= BRIDGE_MIN_W and _links_land(pts)
		if crossing:
			var idx := kept.size()
			kept.append(r)
			for i in range(1, pts.size()):
				var a := Vector2(pts[i - 1][0], pts[i - 1][1])
				var b := Vector2(pts[i][0], pts[i][1])
				var n := maxi(1, ceili(a.distance_to(b) / 4.0))
				for k in n:
					var pa := a.lerp(b, float(k) / n)
					var pb := a.lerp(b, float(k + 1) / n)
					# (Starting a few metres back on land, so the railings overlap the quay walls.)
					if in_water(pa.lerp(pb, 0.5), 3.0):
						bridges.append([pa, pb, float(r["w"]) * 0.5, idx])
			continue
		# Cut the road where it runs into the water (checked every 4 m, so a segment hopping from
		# a bank to the island is caught too); keep the pieces on land.
		var cur: Array = []
		if not in_water(Vector2(pts[0][0], pts[0][1])):
			cur.append([pts[0][0], pts[0][1]])
		for i in range(1, pts.size()):
			var a := Vector2(pts[i - 1][0], pts[i - 1][1])
			var b := Vector2(pts[i][0], pts[i][1])
			var n := maxi(1, ceili(a.distance_to(b) / 4.0))
			var prev := a
			for k in range(1, n + 1):
				var p := a.lerp(b, float(k) / n)
				if in_water(prev) != in_water(p):
					var lo := 0.0
					var hi := 1.0
					for it in 10:
						var m := (lo + hi) * 0.5
						if in_water(prev.lerp(p, m)) == in_water(prev):
							lo = m
						else:
							hi = m
					var edge := prev.lerp(p, lo if not in_water(prev) else hi)
					if in_water(p):
						cur.append([edge.x, edge.y])
						_keep_piece(kept, r, cur)
						cur = []
					else:
						cur = [[edge.x, edge.y]]
				prev = p
			if not in_water(b):
				cur.append([b.x, b.y])
		_keep_piece(kept, r, cur)
	_roads = kept
	for br in bridges:
		var lo: Vector2 = (br[0] as Vector2).min(br[1]) - Vector2.ONE * (float(br[2]) + 2.0)
		var hi: Vector2 = (br[0] as Vector2).max(br[1]) + Vector2.ONE * (float(br[2]) + 2.0)
		for cx in range(floori(lo.x / 16.0), floori(hi.x / 16.0) + 1):
			for cz in range(floori(lo.y / 16.0), floori(hi.y / 16.0) + 1):
				var k := Vector2i(cx, cz)
				if not _bridge_grid.has(k):
					_bridge_grid[k] = []
				_bridge_grid[k].append(br)


## Which bit of land p is on: -1 west bank, 0 Gezira island, 1 east bank (2 if it's in the water).
func _land_side(p: Vector2) -> int:
	if in_water(p):
		return 2
	var dx := p.x - nile_x(p.y)
	if absf(dx) < island_half(p.y):
		return 0
	return -1 if dx < 0.0 else 1


## Does this road run from one bit of land to a different one across water (bank to bank, or
## bank to the island and on)? Those become bridges; roads that only dip in and out are cut.
func _links_land(pts: Array) -> bool:
	var before := 2
	var wet := false
	for i in range(1, pts.size()):
		var a := Vector2(pts[i - 1][0], pts[i - 1][1])
		var b := Vector2(pts[i][0], pts[i][1])
		var n := maxi(1, ceili(a.distance_to(b) / 4.0))
		for k in n + (1 if i == pts.size() - 1 else 0):
			var side := _land_side(a.lerp(b, float(k) / n))
			if side == 2:
				wet = true
			else:
				if wet and before != 2 and side != before:
					return true
				wet = false
				before = side
	return false


## Is p on a bridge deck (within `margin` of its edge)?
func on_bridge(p: Vector2, margin := 0.6) -> bool:
	var cell = _bridge_grid.get(Vector2i(floori(p.x / 16.0), floori(p.y / 16.0)))
	if cell == null:
		return false
	for br in cell:
		if p.distance_to(Geometry2D.get_closest_point_to_segment(p, br[0], br[1])) < float(br[2]) + margin:
			return true
	return false


func _keep_piece(kept: Array, r: Dictionary, pts: Array) -> void:
	if pts.size() < 2:
		return
	var l := 0.0
	for i in range(1, pts.size()):
		l += Vector2(pts[i][0], pts[i][1]).distance_to(Vector2(pts[i - 1][0], pts[i - 1][1]))
	if l < 6.0:
		return
	var piece := r.duplicate()
	piece["p"] = pts
	kept.append(piece)


## How far p is from the nearest road edge (up to 40 m).
func _road_clearance(p: Vector2) -> float:
	if _seg_grid.is_empty():
		for r in _roads:
			var pts: Array = r["p"]
			var hw: float = r["w"] * 0.5
			for i in range(1, pts.size()):
				var a := Vector2(pts[i - 1][0], pts[i - 1][1])
				var b := Vector2(pts[i][0], pts[i][1])
				var lo := a.min(b)
				var hi := a.max(b)
				for cx in range(floori(lo.x / 32.0), floori(hi.x / 32.0) + 1):
					for cz in range(floori(lo.y / 32.0), floori(hi.y / 32.0) + 1):
						var k := Vector2i(cx, cz)
						if not _seg_grid.has(k):
							_seg_grid[k] = []
						_seg_grid[k].append([a, b, hw])
	var best := 40.0
	var c := Vector2i(floori(p.x / 32.0), floori(p.y / 32.0))
	for dx in range(-2, 3):
		for dz in range(-2, 3):
			for sg in _seg_grid.get(Vector2i(c.x + dx, c.y + dz), []):
				best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, sg[0], sg[1])) - float(sg[2]))
	return best


## Where the Cairo set pieces stand, and their landmark entries.
func _cairo_spots() -> void:
	# The bridges that reach the island, south to north: the first is Qasr al-Nil.
	var island_roads := {}
	for br in bridges:
		var m: Vector2 = (br[0] as Vector2).lerp(br[1], 0.5)
		if m.y > ISLAND_Z.x and m.y < ISLAND_Z.y:
			island_roads[br[3]] = minf(island_roads.get(br[3], INF), m.y)
	var order := island_roads.keys()
	order.sort_custom(func(x, y): return island_roads[x] < island_roads[y])
	qasr_al_nil = order[0] if not order.is_empty() else -1
	# Lions: where Qasr al-Nil (and its twin carriageway, if it has one) leaves the east bank and
	# lands on the island, on the outer side of the road.
	var lions := []
	var span_roads: Array = order.slice(0, 2) if order.size() > 1 and absf(island_roads[order[1]] - island_roads[order[0]]) < 60.0 else order.slice(0, 1)
	var centre_z := 0.0
	for ri in span_roads:
		centre_z += island_roads[ri] / span_roads.size()
	for ri in span_roads:
		var pts: Array = _roads[ri]["p"]
		var hw: float = _roads[ri]["w"] * 0.5
		for i in range(1, pts.size()):
			var a := Vector2(pts[i - 1][0], pts[i - 1][1])
			var b := Vector2(pts[i][0], pts[i][1])
			for k in 2:
				# k 0: east quay; k 1: the island's east shore.
				var edge := func(q: Vector2) -> float:
					var dx := q.x - nile_x(q.y)
					return dx - NILE_W * 0.5 if k == 0 else dx - island_half(q.y)
				var ea: float = edge.call(a)
				var eb: float = edge.call(b)
				if ea * eb >= 0.0:
					continue
				var at := a.lerp(b, ea / (ea - eb))
				var d := (b - a).normalized()
				var side := Vector2(-d.y, d.x)
				if side.y * (at.y - centre_z) < 0.0:
					side = -side
				if span_roads.size() == 1:
					lions.append([at + side * (hw + 2.6), d * (1.0 if k == 0 else -1.0)])
					lions.append([at - side * (hw + 2.6), d * (1.0 if k == 0 else -1.0)])
				else:
					lions.append([at + side * (hw + 2.6), d * (1.0 if k == 0 else -1.0)])
	cairo_spots["lions"] = lions
	if not lions.is_empty():
		var c := Vector2.ZERO
		for l in lions:
			c += l[0]
		landmarks.append({"id": "qasr_al_nil", "name": "QASR AL-NIL BRIDGE", "ar": "كوبري قصر النيل",
				"pos": c / lions.size(), "r": 45.0})
	# The tower: the clearest spot on the middle of the island.
	var best := Vector2(nile_x(10.0), 10.0)
	var best_c := -INF
	for zi in 9:
		for xi in 5:
			var z := -80.0 + zi * 20.0
			var p := Vector2(nile_x(z) + (xi - 2) * 12.0, z)
			if absf(p.x - nile_x(z)) > island_half(z) - 20.0:
				continue
			var cl := _road_clearance(p)
			if cl > best_c:
				best_c = cl
				best = p
	cairo_spots["tower"] = best
	landmarks.append({"id": "cairo_tower", "name": "CAIRO TOWER", "ar": "برج القاهرة", "pos": best, "r": 55.0})
	# Nahdet Masr on the west bank, off the west end of the second island bridge.
	var anchor := Vector2(nile_x(150.0) - NILE_W * 0.5, 150.0)
	var spot := anchor + Vector2(-50.0, 0.0)
	var spot_c := -INF
	for k in 40:
		var ang := TAU * k / 40.0
		for rr in [30.0, 55.0, 80.0]:
			var p: Vector2 = anchor + Vector2(-rr * 0.8 - 15.0, 0.0) + Vector2(cos(ang), sin(ang)) * rr * 0.4
			if in_water(p) or p.x > nile_x(p.y) - NILE_W * 0.5 - 15.0:
				continue
			var cl := _road_clearance(p)
			if cl > spot_c:
				spot_c = cl
				spot = p
			if cl > 16.0:
				break
		if spot_c > 16.0:
			break
	cairo_spots["statue"] = spot
	landmarks.append({"id": "nahdet_masr", "name": "NAHDET MASR", "ar": "تمثال نهضة مصر", "pos": spot, "r": 35.0})


## The road centrelines ({"w", "p", "o"}), for the street dressing and the traffic.
func get_roads() -> Array:
	return _roads


## River centreline x at z.
func nile_x(z: float) -> float:
	return NILE_X + 90.0 * sin(z / 700.0) + 40.0 * sin(z / 260.0 + 1.0)


## Half-width of Gezira island at z (0 off its ends): a long lens in the middle of the river.
func island_half(z: float) -> float:
	var mid := (ISLAND_Z.x + ISLAND_Z.y) * 0.5
	var u := (z - mid) / ((ISLAND_Z.y - ISLAND_Z.x) * 0.5)
	if absf(u) >= 1.0:
		return 0.0
	return ISLAND_W * pow(1.0 - u * u, 0.6)


func in_water(p: Vector2, margin := 0.0) -> bool:
	var dx := absf(p.x - nile_x(p.y))
	return dx < NILE_W * 0.5 + margin and dx >= island_half(p.y) - margin


## True if a building stands on p (to the nearest 4 m cell), or it's in the river.
func is_occupied(p: Vector2) -> bool:
	if in_water(p):
		return true
	var i := floori((p.x + half) / _occ_cell)
	var j := floori((p.y + half) / _occ_cell)
	if i < 0 or j < 0 or i >= _occ_n or j >= _occ_n:
		return false
	var k := j * _occ_n + i
	return (_occ[k >> 3] >> (k & 7)) & 1 == 1


# --- Ground ------------------------------------------------------------------------

func _ground() -> void:
	# Runs on past the playable square, swallowed by fog; the Nile's channel is left out of it
	# (the water sits lower, behind the quay walls).
	var far := half + 3000.0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var quad := func(x0a: float, x1a: float, za: float, x0b: float, x1b: float, zb: float) -> void:
		for v in [Vector2(x0a, za), Vector2(x1a, za), Vector2(x1b, zb), Vector2(x0a, za), Vector2(x1b, zb), Vector2(x0b, zb)]:
			st.set_normal(Vector3.UP)
			st.set_uv(v / 24.0)
			st.add_vertex(Vector3(v.x, 0, v.y))
	var step := 20.0
	var z := -far
	while z < far:
		var z2 := minf(z + step, far)
		var la := nile_x(z) - NILE_W * 0.5
		var lb := nile_x(z2) - NILE_W * 0.5
		var ra := nile_x(z) + NILE_W * 0.5
		var rb := nile_x(z2) + NILE_W * 0.5
		quad.call(-far, la, z, -far, lb, z2)
		quad.call(ra, far, z, rb, far, z2)
		z = z2
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = PS2.ground_material(Color(0.93, 0.8, 0.58), PS2.sand_texture(), false, 1.0, 0.6)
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
			var idx: PackedInt32Array = Marshalls.base64_to_raw(tiles[key][1]).to_int32_array()
			idx = _cull_water(verts, idx)
			if idx.is_empty():
				continue
			var normals := PackedVector3Array()
			normals.resize(verts.size())
			normals.fill(Vector3.UP)
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = verts
			arrays[Mesh.ARRAY_NORMAL] = normals
			arrays[Mesh.ARRAY_INDEX] = idx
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


## Drop the road triangles over the water, except the bridges' decks.
func _cull_water(verts: PackedVector3Array, idx: PackedInt32Array) -> PackedInt32Array:
	var lo := INF
	var hi := -INF
	for v in verts:
		lo = minf(lo, v.x)
		hi = maxf(hi, v.x)
	if hi < NILE_X - NILE_W * 0.5 - 140.0 or lo > NILE_X + NILE_W * 0.5 + 140.0:
		return idx
	var out := PackedInt32Array()
	for t in range(0, idx.size(), 3):
		var c := (verts[idx[t]] + verts[idx[t + 1]] + verts[idx[t + 2]]) / 3.0
		var p := Vector2(c.x, c.z)
		var keep := not in_water(p)
		if not keep:
			keep = on_bridge(p)
		if keep:
			out.append(idx[t])
			out.append(idx[t + 1])
			out.append(idx[t + 2])
	return out


# --- Palms along the main roads ------------------------------------------------------------
# Date palms from res://palm-tree.glb: a pack of palm variants laid out side by side. A few upright
# ones are picked out, each drawn as trunk + leaf MultiMeshes per 250 m tile so far tiles cull.

const PALM_SCENE := "res://palm-tree.glb"
const PALM_VARIANTS := ["M_Palm_P2_31", "M_Palm_P2_30", "M_Palm_P2_15", "M_Palm_P2_13", "M_Palm_P2_5", "M_Palm_P2_2"]
# Palms grow in groves: a slow noise field says where. Inside a grove they stand close along the
# roads, in clumps of two to four, and fill open ground nearby; between groves the roads are bare
# or have the odd lone palm.
const PALM_SPACING := 9.0         # along a road, deep in a grove
const PALM_SPACING_BARE := 60.0   # along a road, between groves
const PALM_GAP := 3.2             # min distance between two palms
const GROVES := 320               # tries at a grove in open ground
const SHRUBS_PER_TILE := 1400     # tries at a desert plant per 250 m tile
const FAR_SHRUBS := 260.0
const PALM_ROAD_CLEAR := 1.3      # trunk at least this far outside any road's edge
const FAR_PALMS := 450.0

func _palms() -> void:
	var variants := _palm_variants()
	if variants.is_empty():
		return
	# Spots: along the roads and in open ground, thick in the groves and sparse between them;
	# never on any road (junctions and bends included), in a building, or by the monuments.
	var road_grid := _road_grid()
	var grove := FastNoiseLite.new()
	grove.seed = 4141
	grove.frequency = 1.0 / 170.0
	grove.fractal_octaves = 2
	var density := func(p: Vector2) -> float:     # 0 bare .. 1 deep in a grove
		return smoothstep(0.05, 0.4, grove.get_noise_2d(p.x, p.y))
	var taken := {}         # 8 m cell -> [Vector2]
	var by_tile := {}       # Vector2i -> [[Vector2 spot, int variant], ...]
	var all: Array[Vector2] = []
	var put := func(p: Vector2) -> bool:
		if not _palm_ok(p, road_grid, taken):
			return false
		var t := Vector2i(floori(p.x / CHUNK), floori(p.y / CHUNK))
		if not by_tile.has(t):
			by_tile[t] = []
		by_tile[t].append([p, _rng.randi() % variants.size()])
		all.append(p)
		return true
	# A clump: the palm and up to three more leaning in around it.
	var clump := func(p: Vector2, extra: int) -> void:
		if not put.call(p):
			return
		for k in extra:
			var a := _rng.randf() * TAU
			put.call(p + Vector2(cos(a), sin(a)) * _rng.randf_range(3.4, 6.0))
	for r in _roads:
		var w: float = r["w"]
		if w < 6.0:
			continue
		var main := w >= 8.5
		var hw := w * 0.5
		var pts: Array = r["p"]
		for side in [1.0, -1.0]:
			var next := _rng.randf_range(2.0, PALM_SPACING)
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
					var g: float = density.call(at)
					next += lerpf(PALM_SPACING_BARE, PALM_SPACING, g) * _rng.randf_range(0.6, 1.4)
					if g < 0.15 and not main:
						continue
					var off := hw + (1.7 if main else 3.5) + (_rng.randf_range(0.0, 2.5) if g > 0.5 else 0.0)
					var extra := 0
					if g > 0.45 and _rng.randf() < 0.55:
						extra = 1 + _rng.randi() % 3
					clump.call(at + nrm * off, extra)
				acc += l
	# Groves in open ground: a ragged patch of clumps where the field is thick.
	for gi in GROVES:
		var c := Vector2(_rng.randf_range(-half, half), _rng.randf_range(-half, half))
		var g: float = density.call(c)
		if g < 0.5:
			continue
		for k in 3 + int(g * 9.0):
			var a := _rng.randf() * TAU
			clump.call(c + Vector2(cos(a), sin(a)) * _rng.randf_range(0.0, 26.0), _rng.randi() % 3)
	_shrubs(road_grid, density, all)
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


## Desert plants, PS2 low-poly: dusty green bushes, dry camel-thorn mounds, yellow grass tufts
## and spiky aloes. Thick round the palm groves and on the road verges inside them, a scattering
## everywhere else there's open ground.
func _shrubs(road_grid: Dictionary, density: Callable, palms: Array[Vector2]) -> void:
	var kinds := [_shrub_mesh(0), _shrub_mesh(1), _shrub_mesh(2), _shrub_mesh(3)]
	var per_tile := {}      # Vector2i -> [Array[Transform3D] per kind]
	var add := func(p: Vector2, kind: int) -> void:
		if p.abs().x > half - 20.0 or p.abs().y > half - 20.0 or _near_landmark(p, 10.0) or is_occupied(p):
			return
		var segs = road_grid.get(Vector2i(floori(p.x / 16.0), floori(p.y / 16.0)))
		if segs != null:
			for sg in segs:
				var q := Geometry2D.get_closest_point_to_segment(p, sg[0], sg[1])
				if p.distance_to(q) < float(sg[2]) + 0.8:
					return
		var t := Vector2i(floori(p.x / CHUNK), floori(p.y / CHUNK))
		if not per_tile.has(t):
			per_tile[t] = [[], [], [], []]
		var sc := _rng.randf_range(0.9, 1.7)
		var b := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(sc, sc * _rng.randf_range(0.8, 1.2), sc))
		per_tile[t][kind].append(Transform3D(b, Vector3(p.x, 0, p.y)))
	var pick := func(g: float) -> int:          # greener in the groves, drier out of them
		var r := _rng.randf()
		if g > 0.4:
			return 0 if r < 0.45 else (2 if r < 0.75 else (3 if r < 0.9 else 1))
		return 1 if r < 0.4 else (2 if r < 0.8 else (0 if r < 0.9 else 3))
	# Round the foot of the palms.
	for p in palms:
		for k in _rng.randi() % 4:
			var a := _rng.randf() * TAU
			add.call(p + Vector2(cos(a), sin(a)) * _rng.randf_range(1.0, 3.5), pick.call(1.0))
	# Everywhere else: tried at random, kept by how green the spot is.
	var tiles := ceili(half * 2.0 / CHUNK)
	for tx in tiles:
		for tz in tiles:
			for k in SHRUBS_PER_TILE:
				var p := Vector2(-half + (tx + _rng.randf()) * CHUNK, -half + (tz + _rng.randf()) * CHUNK)
				var g: float = density.call(p)
				if _rng.randf() > 0.08 + 0.5 * g:
					continue
				add.call(p, pick.call(g))
	var mat := PS2.material(Color.WHITE, null, true, 1.0, 0.0)
	var n := 0
	for t in per_tile:
		for kind in 4:
			var xs: Array = per_tile[t][kind]
			if xs.is_empty():
				continue
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = kinds[kind]
			mm.instance_count = xs.size()
			for k in xs.size():
				mm.set_instance_transform(k, xs[k])
			n += xs.size()
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.material_override = mat
			mmi.visibility_range_end = FAR_SHRUBS
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mmi)
	print("desert plants: ", n)


## 0 green bush, 1 dry camel-thorn, 2 grass tuft, 3 aloe. Vertex-coloured, a few dozen tris each.
func _shrub_mesh(kind: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 99 + kind
	var tri := func(a: Vector3, b: Vector3, c: Vector3, col: Color, both: bool) -> void:
		var nrm := (b - a).cross(c - a).normalized()
		if nrm.y < 0.0:
			nrm = -nrm
		for v in ([a, b, c, a, c, b] if both else [a, b, c]):
			st.set_color(col)
			st.set_normal(nrm.lerp(Vector3.UP, 0.5).normalized())
			st.add_vertex(v)
	var lump := func(c: Vector3, r: Vector3, col: Color) -> void:     # a 6-sided low-poly blob
		var ring: Array[Vector3] = []
		for k in 6:
			var t := TAU * k / 6.0
			ring.append(c + Vector3(cos(t) * r.x, 0, sin(t) * r.z))
		var top := c + Vector3(0, r.y, 0)
		var bot := c - Vector3(0, r.y * 0.6, 0)
		for k in 6:
			var a := ring[k]
			var b := ring[(k + 1) % 6]
			var shade := 0.85 + 0.15 * cos(TAU * k / 6.0)
			tri.call(top, b, a, Color(col.r * shade, col.g * shade, col.b * shade), false)
			tri.call(bot, a, b, col.darkened(0.35), false)
	match kind:
		0:
			for k in 3:
				var t := TAU * k / 3.0
				lump.call(Vector3(cos(t) * 0.35, 0.45, sin(t) * 0.35), Vector3(0.55, 0.45, 0.55), Color(0.36, 0.45, 0.22).lerp(Color(0.5, 0.52, 0.28), rng.randf()))
			lump.call(Vector3(0, 0.75, 0), Vector3(0.45, 0.35, 0.45), Color(0.42, 0.5, 0.26))
		1:
			lump.call(Vector3(0, 0.25, 0), Vector3(0.7, 0.3, 0.7), Color(0.55, 0.5, 0.33))
			lump.call(Vector3(0.25, 0.4, 0.1), Vector3(0.4, 0.25, 0.4), Color(0.48, 0.46, 0.3))
		2:
			for k in 9:
				var t := TAU * k / 9.0 + rng.randf() * 0.4
				var out := Vector3(cos(t), 0, sin(t))
				var side := Vector3(-out.z, 0, out.x) * 0.05
				var tip := out * rng.randf_range(0.25, 0.5) + Vector3(0, rng.randf_range(0.5, 0.85), 0)
				tri.call(-side, side, tip, Color(0.72, 0.66, 0.36).lerp(Color(0.55, 0.58, 0.3), rng.randf()), true)
		3:
			for k in 10:
				var t := TAU * k / 10.0 + rng.randf() * 0.3
				var out := Vector3(cos(t), 0, sin(t))
				var side := Vector3(-out.z, 0, out.x) * 0.09
				var tip := out * rng.randf_range(0.45, 0.7) + Vector3(0, rng.randf_range(0.35, 0.75), 0)
				tri.call(-side + Vector3(0, 0.05, 0), side + Vector3(0, 0.05, 0), tip, Color(0.33, 0.48, 0.42).lerp(Color(0.42, 0.52, 0.36), rng.randf()), true)
	return st.commit()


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


func _clear_for_cairo(c: Vector2) -> bool:
	if cairo_spots.has("statue") and c.distance_to(cairo_spots["statue"]) < 32.0:
		return true
	for l in cairo_spots.get("lions", []):
		if c.distance_to(l[0]) < 12.0:
			return true
	return false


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
const FLOOR := 3.2

## Building styles, after what you see on Egypt's streets:
##   BRICK      the unfinished red-brick infill between grey concrete floor slabs, rebar left
##              sticking out of the roof for the next storey (most of Giza's blocks)
##   PLAIN      plastered apartment block: balconies, satellite dishes, shops at street level
##   KHEDIVIAL  downtown Cairo's 19th/early-20th century blocks: ochre and cream, a heavy cornice,
##              a band over the shopfronts, balconies on every floor
##   ISLAMIC    old Cairo house: whitewash, wooden mashrabiya oriels, crenellated parapet
##   ABLAQ      Mamluk striped masonry, courses of red and pale stone, crenellations
##   NUBIAN     low village house of Upper Egypt: bright colours, painted trim, little roof domes
##   MODERN     glass-toned tower with a plant room on top
enum Style { BRICK, PLAIN, KHEDIVIAL, ISLAMIC, ABLAQ, NUBIAN, MODERN }
const KHEDIVIAL := [Color(0.93, 0.82, 0.6), Color(0.9, 0.74, 0.58), Color(0.95, 0.88, 0.72), Color(0.86, 0.7, 0.52), Color(0.88, 0.78, 0.68)]
const NUBIAN := [Color(0.32, 0.52, 0.78), Color(0.95, 0.76, 0.36), Color(0.9, 0.56, 0.5), Color(0.96, 0.95, 0.9), Color(0.55, 0.75, 0.62)]
const NUBIAN_TRIM := [Color(0.96, 0.95, 0.9), Color(0.2, 0.35, 0.7), Color(0.85, 0.35, 0.25), Color(0.95, 0.8, 0.3)]
const WHITEWASH := Color(0.93, 0.9, 0.82)
const WOOD := Color(0.36, 0.23, 0.14)
const ABLAQ_RED := Color(0.68, 0.4, 0.3)
const ABLAQ_PALE := Color(0.9, 0.82, 0.66)
const CONCRETE := Color(0.62, 0.62, 0.6)
const REBAR := Color(0.32, 0.2, 0.15)
const GLASS := [Color(0.42, 0.55, 0.62), Color(0.5, 0.58, 0.6), Color(0.38, 0.46, 0.52)]
const SHOP := Color(0.3, 0.31, 0.33)
const AWNINGS := [Color(0.8, 0.2, 0.18), Color(0.2, 0.45, 0.75), Color(0.2, 0.6, 0.35), Color(0.9, 0.7, 0.15), Color(0.92, 0.9, 0.84)]
const IRON := Color(0.16, 0.16, 0.17)
const DOMES := [MOSQUE_GREEN, Color(0.9, 0.86, 0.76), Color(0.3, 0.55, 0.62), Color(0.78, 0.7, 0.52)]
const FAR_DETAIL := 550.0      # balconies, oriels, dishes, rebar... stop drawing past this

# The tile being built: plain member arrays, appended to in place, flushed into a mesh and a
# collision shape whenever the (tile-sorted) buildings move on to the next tile. Small detail goes
# to a second set (_detail on), drawn only up close and never solid.
var _v := PackedVector3Array()
var _n := PackedVector3Array()
var _c := PackedColorArray()
var _uv := PackedVector2Array()
var _f := PackedVector3Array()
var _dv := PackedVector3Array()
var _dn := PackedVector3Array()
var _dc := PackedColorArray()
var _detail := false
var _mat: ShaderMaterial
var _body: StaticBody3D
const PLAIN_UV := Vector2(0.03, 0.03)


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
	if _detail:
		_dv.push_back(a)
		_dv.push_back(b)
		_dv.push_back(c)
		_dn.push_back(n)
		_dn.push_back(n)
		_dn.push_back(n)
		_dc.push_back(col)
		_dc.push_back(col)
		_dc.push_back(col)
		return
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


var _stat_verts := 0

func _flush_tile() -> void:
	if not _dv.is_empty():
		var uvs := PackedVector2Array()
		uvs.resize(_dv.size())
		uvs.fill(PLAIN_UV)
		_add_mesh(_dv, _dn, _dc, uvs, FAR_DETAIL)
		_dv = PackedVector3Array()
		_dn = PackedVector3Array()
		_dc = PackedColorArray()
	if _v.is_empty():
		return
	_add_mesh(_v, _n, _c, _uv, FAR_BUILDINGS)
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


func _add_mesh(v: PackedVector3Array, n: PackedVector3Array, c: PackedColorArray, uv: PackedVector2Array, far: float) -> void:
	_stat_verts += v.size()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = n
	arrays[Mesh.ARRAY_COLOR] = c
	arrays[Mesh.ARRAY_TEX_UV] = uv
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat
	mi.visibility_range_end = far
	mi.visibility_range_end_margin = 100.0 if far > 1000.0 else 40.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _shade(col: Color, k: float) -> Color:
	return Color(col.r * k, col.g * k, col.b * k)


## Wall light: brightest facing the low winter sun in the south-west, darkest facing north-east.
func _wall_shade(n: Vector2) -> float:
	return 0.74 + 0.2 * (n.dot(Vector2(-0.6, 0.8)) * 0.5 + 0.5)


## An axis-aligned box (rooftop tanks, minaret parts) in plain colour, no collision.
func _cbox(pos: Vector3, size: Vector3, col: Color, solid := false) -> void:
	_obox(pos, Vector3.RIGHT, Vector3.BACK, size, col, solid)


## A box turned to a wall: `u` runs along the wall, `n` points out of it (both level, unit).
## size = (along, up, out), centred on `pos`.
## faces: FULL, LITE (no end faces across u: strips and slabs seen face-on) or FRONT (only the
## outward face along n and the top: things built against a wall). Only thin slabs get a bottom.
enum Faces { FULL, LITE, FRONT }
func _obox(pos: Vector3, u: Vector3, n: Vector3, size: Vector3, col: Color, solid := false, faces := Faces.FULL) -> void:
	var hu := u * size.x * 0.5
	var hn := n * size.z * 0.5
	var hy := Vector3(0, size.y * 0.5, 0)
	var c := [pos - hu - hn, pos + hu - hn, pos + hu + hn, pos - hu + hn]
	var up := Vector3(0, size.y, 0)
	for k in 4:
		if (faces == Faces.LITE and k % 2 == 1) or (faces == Faces.FRONT and k != 2):
			continue
		var a: Vector3 = c[k] - hy
		var b: Vector3 = c[(k + 1) % 4] - hy
		var fn := Vector3(b.z - a.z, 0, a.x - b.x).normalized()
		if fn.dot(a + b - (pos - hy) * 2.0) < 0.0:
			fn = -fn
		var col2 := _shade(col, _wall_shade(Vector2(fn.x, fn.z)))
		_ctri(fn, a, b, b + up, col2, PLAIN_UV, PLAIN_UV, PLAIN_UV, solid)
		_ctri(fn, a, b + up, a + up, col2, PLAIN_UV, PLAIN_UV, PLAIN_UV, solid)
	var t: Array = c.map(func(q): return q + hy)
	_ctri(Vector3.UP, t[0], t[1], t[2], col, PLAIN_UV, PLAIN_UV, PLAIN_UV, solid)
	_ctri(Vector3.UP, t[0], t[2], t[3], col, PLAIN_UV, PLAIN_UV, PLAIN_UV, solid)
	if size.y < 0.3:       # thin slabs (balconies, awnings) are seen from below too
		var bt: Array = c.map(func(q): return q - hy)
		var dark := _shade(col, 0.55)
		_ctri(Vector3.DOWN, bt[0], bt[1], bt[2], dark, PLAIN_UV, PLAIN_UV, PLAIN_UV, false)
		_ctri(Vector3.DOWN, bt[0], bt[2], bt[3], dark, PLAIN_UV, PLAIN_UV, PLAIN_UV, false)


## Thin upright rod (rebar, poles): a three-sided spike, 6 triangles.
func _spike(base: Vector3, height: float, r: float, col: Color) -> void:
	var c := [base + Vector3(r, 0, 0), base + Vector3(-r * 0.5, 0, r * 0.87), base + Vector3(-r * 0.5, 0, -r * 0.87)]
	var up := Vector3(0, height, 0)
	for k in 3:
		var a: Vector3 = c[k]
		var b: Vector3 = c[(k + 1) % 3]
		var fn := ((a + b) * 0.5 - base).normalized()
		_ctri(fn, a, b, b + up, col, PLAIN_UV, PLAIN_UV, PLAIN_UV, false)
		_ctri(fn, a, b + up, a + up, col, PLAIN_UV, PLAIN_UV, PLAIN_UV, false)


## A flat panel facing `n` and its back (railings, dishes): 4 triangles.
func _panel(pos: Vector3, u: Vector3, n: Vector3, w: float, h: float, col: Color) -> void:
	var hu := u * w * 0.5
	var hy := Vector3(0, h * 0.5, 0)
	var q := [pos - hu - hy, pos + hu - hy, pos + hu + hy, pos - hu + hy]
	var back := _shade(col, 0.8)
	for side in [1.0, -1.0]:
		var fn: Vector3 = n * side
		var cc := _shade(col, _wall_shade(Vector2(fn.x, fn.z))) if side > 0.0 else back
		_ctri(fn, q[0], q[1], q[2], cc, PLAIN_UV, PLAIN_UV, PLAIN_UV, false)
		_ctri(fn, q[0], q[2], q[3], cc, PLAIN_UV, PLAIN_UV, PLAIN_UV, false)


## Low-poly dome (hemisphere) standing on `base`.
func _dome(base: Vector3, rad: float, col: Color, segs := 8, rings := 3) -> void:
	for ri in rings:
		var a0 := PI * 0.5 * ri / rings
		var a1 := PI * 0.5 * (ri + 1) / rings
		for si in segs:
			var t0 := TAU * si / segs
			var t1 := TAU * (si + 1) / segs
			var p00 := base + Vector3(cos(t0) * cos(a0), sin(a0), sin(t0) * cos(a0)) * rad
			var p10 := base + Vector3(cos(t1) * cos(a0), sin(a0), sin(t1) * cos(a0)) * rad
			var p01 := base + Vector3(cos(t0) * cos(a1), sin(a1), sin(t0) * cos(a1)) * rad
			var p11 := base + Vector3(cos(t1) * cos(a1), sin(a1), sin(t1) * cos(a1)) * rad
			var n := ((p00 + p11) * 0.5 - base).normalized()
			var c := _shade(col, 0.8 + 0.2 * n.y)
			_ctri(n, p00, p10, p11, c, PLAIN_UV, PLAIN_UV, PLAIN_UV, false)
			if ri < rings - 1:
				_ctri(n, p00, p11, p01, c, PLAIN_UV, PLAIN_UV, PLAIN_UV, false)


## Upright prism (`sides`-sided, radius r) from `base` up `height`, with a cap; or a cone if
## `cone`. For minarets.
func _prism(base: Vector3, r: float, height: float, sides: int, col: Color, cone := false) -> void:
	var top := base + Vector3(0, height, 0)
	for k in sides:
		var t0 := TAU * k / sides
		var t1 := TAU * (k + 1) / sides
		var a := base + Vector3(cos(t0), 0, sin(t0)) * r
		var b := base + Vector3(cos(t1), 0, sin(t1)) * r
		var mid := Vector3(cos((t0 + t1) * 0.5), 0, sin((t0 + t1) * 0.5))
		var c := _shade(col, _wall_shade(Vector2(mid.x, mid.z)))
		if cone:
			var n := (mid * height + Vector3(0, r, 0)).normalized()
			_ctri(n, a, b, top, c, PLAIN_UV, PLAIN_UV, PLAIN_UV, false)
		else:
			_ctri(mid, a, b, b + Vector3(0, height, 0), c, PLAIN_UV, PLAIN_UV, PLAIN_UV, false)
			_ctri(mid, a, b + Vector3(0, height, 0), a + Vector3(0, height, 0), c, PLAIN_UV, PLAIN_UV, PLAIN_UV, false)
			_ctri(Vector3.UP, top, a + Vector3(0, height, 0), b + Vector3(0, height, 0), col, PLAIN_UV, PLAIN_UV, PLAIN_UV, false)


## One band of a wall, z0..z1 high, keeping the window-bay UVs of the whole wall.
func _wall_band(a: Vector3, b: Vector3, n: Vector3, z0: float, z1: float, col: Color, s: float, l: float, h: float, windows: bool) -> void:
	var u0 := Vector2(s / 4.0, (h - z0) / FLOOR) if windows else PLAIN_UV
	var u1 := Vector2((s + l) / 4.0, (h - z0) / FLOOR) if windows else PLAIN_UV
	var u2 := Vector2((s + l) / 4.0, (h - z1) / FLOOR) if windows else PLAIN_UV
	var u3 := Vector2(s / 4.0, (h - z1) / FLOOR) if windows else PLAIN_UV
	var a0 := Vector3(a.x, z0, a.z)
	var b0 := Vector3(b.x, z0, b.z)
	var b1 := Vector3(b.x, z1, b.z)
	var a1 := Vector3(a.x, z1, a.z)
	_ctri(n, a0, b0, b1, col, u0, u1, u2, true)
	_ctri(n, a0, b1, a1, col, u0, u2, u3, true)


func _pick_style(hv: int, h: float) -> int:
	var r := (hv / 7) % 100
	if h < 7.0:
		if r < 34: return Style.NUBIAN
		if r < 46: return Style.ISLAMIC
		if r < 54: return Style.ABLAQ
		if r < 80: return Style.BRICK
		return Style.PLAIN
	if h < 20.0:
		if r < 38: return Style.BRICK
		if r < 55: return Style.KHEDIVIAL
		if r < 66: return Style.ISLAMIC
		if r < 72: return Style.ABLAQ
		return Style.PLAIN
	if h >= 30.0 and r < 30:
		return Style.MODERN
	if r < 55:
		return Style.BRICK
	if r < 65:
		return Style.KHEDIVIAL
	return Style.PLAIN


func _build_buildings() -> void:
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
		if absf(centre.x - nile_x(centre.y)) < NILE_W * 0.5 + 8.0 or _clear_for_cairo(centre):
			continue
		for i in n_pts:
			area2 += poly[i].cross(poly[(i + 1) % n_pts])
		var ccw := area2 > 0.0
		var h: float = b["h"]
		var ruin: bool = b["k"] == 1
		var hv := (bi * 2654435761) % 1000003
		var style := _pick_style(hv, h)
		var wall: Color
		var trim := Color.WHITE
		if ruin:
			wall = _shade(STONE, 0.92 + (hv % 9) * 0.02)
		else:
			match style:
				Style.BRICK: wall = BRICK[hv % BRICK.size()]
				Style.KHEDIVIAL: wall = KHEDIVIAL[hv % KHEDIVIAL.size()]
				Style.ISLAMIC: wall = _shade(WHITEWASH, 0.94 + (hv % 5) * 0.015)
				Style.ABLAQ: wall = ABLAQ_PALE
				Style.NUBIAN:
					wall = NUBIAN[hv % NUBIAN.size()]
					trim = NUBIAN_TRIM[(hv / 5) % NUBIAN_TRIM.size()]
					if trim.is_equal_approx(wall):
						trim = NUBIAN_TRIM[((hv / 5) + 1) % NUBIAN_TRIM.size()]
				Style.MODERN: wall = GLASS[hv % GLASS.size()]
				_: wall = WALLS[hv % WALLS.size()]
		var t_key := Vector2i(floori(centre.x / CHUNK), floori(centre.y / CHUNK))
		if t_key != tile:
			_flush_tile()
			tile = t_key
		var shops := not ruin and h >= 7.0 and (style == Style.KHEDIVIAL or ((style == Style.PLAIN or style == Style.BRICK) and hv % 3 == 0))
		# Walls (window bays of 4 m x 3.2 m from the facade texture), banded by style.
		var s := 0.0
		var walls := []          # [a, b, n, s, l, street-facing] for the details below
		for i in n_pts:
			var a2: Vector2 = poly[i]
			var b2: Vector2 = poly[(i + 1) % n_pts]
			var d := b2 - a2
			var l := d.length()
			if l < 0.05:
				continue
			var n2 := Vector2(d.y, -d.x) / l if ccw else Vector2(-d.y, d.x) / l
			var n := Vector3(n2.x, 0, n2.y)
			var k := _wall_shade(n2)
			var col := _shade(wall, k)
			var a := Vector3(a2.x, 0, a2.y)
			var bb := Vector3(b2.x, 0, b2.y)
			var street := l > 4.0 and not is_occupied((a2 + b2) * 0.5 + n2 * 4.0)
			walls.append([a, bb, n, s, l, street])
			var win := not ruin
			if ruin:
				_wall_band(a, bb, n, 0.0, h, col, s, l, h, false)
			elif style == Style.ABLAQ and h <= 20.0:
				# Alternate courses of red and pale stone.
				var z := 0.0
				var j := 0
				while z < h - 0.01:
					var z1 := minf(z + 0.7, h)
					_wall_band(a, bb, n, z, z1, _shade(ABLAQ_RED if j % 2 == 1 else ABLAQ_PALE, k), s, l, h, win)
					z = z1
					j += 1
			elif style == Style.BRICK and h <= 26.0 and street:
				# Brick infill between the concrete floor slabs.
				var z := 0.0
				while z < h - 0.01:
					var slab := minf(z + 0.3, h)
					_wall_band(a, bb, n, z, slab, _shade(CONCRETE, k), s, l, h, win)
					var top := minf(z + FLOOR, h)
					if top > slab:
						_wall_band(a, bb, n, slab, top, col, s, l, h, win)
					z = top
			elif style == Style.NUBIAN:
				_wall_band(a, bb, n, 0.0, h - 0.55, col, s, l, h, win)
				_wall_band(a, bb, n, h - 0.55, h, _shade(trim, k), s, l, h, false)
			elif shops and street:
				_wall_band(a, bb, n, 0.0, 3.0, _shade(SHOP, k), s, l, h, win)
				_wall_band(a, bb, n, 3.0, h, col, s, l, h, win)
			else:
				_wall_band(a, bb, n, 0.0, h, col, s, l, h, win)
			s += l
		# Flat roof.
		var idx := Geometry2D.triangulate_polygon(poly)
		var roof := _shade(wall if style != Style.MODERN else CONCRETE, ROOF_SHADE)
		for t in range(0, idx.size(), 3):
			var p0: Vector2 = poly[idx[t]]
			var p1: Vector2 = poly[idx[t + 1]]
			var p2: Vector2 = poly[idx[t + 2]]
			_ctri(Vector3.UP, Vector3(p0.x, h, p0.y), Vector3(p1.x, h, p1.y), Vector3(p2.x, h, p2.y), roof, PLAIN_UV, PLAIN_UV, PLAIN_UV, true)
		if ruin:
			continue
		var inside := Geometry2D.is_point_in_polygon(centre, poly)
		var area := absf(area2) * 0.5
		# A neighbourhood mosque now and then (domes and minarets are seen from afar: not detail).
		if h >= 6.0 and area > 220.0 and hv % 1000 < 24 and inside:
			_rooftop_mosque(poly, centre, h, hv)
			continue
		_style_details(style, hv, h, walls, poly, centre, inside, area, shops, wall, trim)
	_flush_tile()
	_buildings.clear()


## The small stuff that makes each style read: drawn into the detail mesh (close range only).
func _style_details(style: int, hv: int, h: float, walls: Array, poly: PackedVector2Array, centre: Vector2,
		inside: bool, area: float, shops: bool, wall: Color, trim: Color) -> void:
	_detail = true
	var floors := int(h / FLOOR)
	var on_street := walls.any(func(w): return w[5])
	# Longest street-facing wall first: that's the front.
	var front := walls.duplicate()
	front.sort_custom(func(x, y): return (float(x[4]) + (100.0 if x[5] else 0.0)) > (float(y[4]) + (100.0 if y[5] else 0.0)))
	match style:
		Style.BRICK:
			# Rebar left sprouting from the columns for the storey that's never built, and a
			# half-built column or two.
			if hv % 3 != 0:
				for k in mini(poly.size(), 2 + hv % 3):
					var p := poly[k].lerp(centre, 0.04)
					_spike(Vector3(p.x - 0.08, h, p.y), 1.3, 0.035, REBAR)
					_spike(Vector3(p.x + 0.08, h, p.y + 0.05), 1.1, 0.035, REBAR)
					if (hv + k) % 4 == 0:
						_obox(Vector3(p.x, h + 0.6, p.y), Vector3.RIGHT, Vector3.BACK, Vector3(0.4, 1.2, 0.4), CONCRETE)
			if inside and hv % 3 == 0:
				_cbox(Vector3(centre.x, h + 1.0, centre.y), Vector3(2.6, 2.0, 2.6), Color(0.56, 0.56, 0.6))
			_dishes(hv, h, poly, centre, 1 + hv % 3)
		Style.PLAIN:
			if on_street and floors >= 2:
				_balconies(front[0], floors, hv, wall, 2, 6)
			_dishes(hv, h, poly, centre, 2 + hv % 4)
			if inside and hv % 2 == 0:
				_cbox(Vector3(centre.x, h + 1.0, centre.y), Vector3(2.6, 2.0, 2.6), Color(0.56, 0.56, 0.6))
		Style.KHEDIVIAL:
			# Heavy cornice all round and a string course over the shopfronts.
			for w in walls:
				_along_wall(w, h - 0.25, 0.5, 0.55, _shade(wall, 1.08))
				if w[5]:
					_along_wall(w, FLOOR + 0.15, 0.3, 0.3, _shade(wall, 1.05))
			if on_street and floors >= 2:
				_balconies(front[0], floors, hv, wall, 1, 8, true)
			_dishes(hv, h, poly, centre, 1 + hv % 2)
		Style.ISLAMIC:
			_crenellate(walls, h, _shade(wall, 1.02))
			var oriels := 0
			for fi in mini(front.size(), 2):
				var w: Array = front[fi]
				if not w[5] or float(w[4]) < 4.5 or floors < 2:
					continue
				# Mashrabiya: projecting wooden lattice oriels on the upper floors.
				var bays := int(float(w[4]) / 4.0)
				for f in range(1, mini(floors, 4)):
					for bay in range(bays):
						if (bay + f + hv) % 2 == 1 or oriels >= 6:
							continue
						oriels += 1
						var t := (bay + 0.5) * 4.0 / float(w[4])
						var at: Vector3 = (w[0] as Vector3).lerp(w[1], t)
						var u: Vector3 = ((w[1] as Vector3) - (w[0] as Vector3)).normalized()
						var n: Vector3 = w[2]
						_obox(at + n * 0.35 + Vector3(0, f * FLOOR + 1.3, 0), u, n, Vector3(1.8, 1.9, 0.7), WOOD, false, Faces.FRONT if (bay + f) % 3 else Faces.FULL)
						_obox(at + n * 0.35 + Vector3(0, f * FLOOR + 0.3, 0), u, n, Vector3(2.0, 0.15, 0.8), _shade(WOOD, 0.8), false, Faces.FRONT)
		Style.ABLAQ:
			_crenellate(walls, h, ABLAQ_PALE)
		Style.NUBIAN:
			# Little mud-brick domes and vaults on the roof.
			if inside and area > 30.0:
				var nd := 1 + hv % 3
				for k in nd:
					var off := Vector2(((hv / (k + 3)) % 5 - 2) * 1.6, ((hv / (k + 7)) % 5 - 2) * 1.6)
					var p := centre + off
					if Geometry2D.is_point_in_polygon(p, poly):
						_dome(Vector3(p.x, h, p.y), 1.3 + (hv % 4) * 0.25, _shade(wall, 1.05), 6, 2)
			# Painted door frame on the front.
			if not front.is_empty():
				var w: Array = front[0]
				var u: Vector3 = ((w[1] as Vector3) - (w[0] as Vector3)).normalized()
				var at: Vector3 = (w[0] as Vector3).lerp(w[1], 0.5) + (w[2] as Vector3) * 0.06
				_obox(at + Vector3(0, 1.1, 0), u, w[2], Vector3(1.6, 2.2, 0.1), trim)
				_obox(at + Vector3(0, 1.0, 0.0) + (w[2] as Vector3) * 0.04, u, w[2], Vector3(1.0, 2.0, 0.1), WOOD)
		Style.MODERN:
			if inside:
				_cbox(Vector3(centre.x, h + 1.8, centre.y), Vector3(minf(sqrt(area) * 0.5, 14.0), 3.6, minf(sqrt(area) * 0.5, 14.0)), CONCRETE)
			for w in walls:
				_along_wall(w, h + 0.4, 0.8, 0.15, _shade(CONCRETE, 1.1))
	if shops:
		# Awnings over the shopfronts on the street.
		var made := 0
		for w in front:
			if not w[5] or made >= 3:
				break
			var u: Vector3 = ((w[1] as Vector3) - (w[0] as Vector3)).normalized()
			var n: Vector3 = w[2]
			var len := minf(float(w[4]) - 1.0, 7.0)
			var at: Vector3 = (w[0] as Vector3).lerp(w[1], 0.5)
			_obox(at + n * 0.7 + Vector3(0, 2.9, 0), u, n, Vector3(len, 0.12, 1.4), AWNINGS[(hv + made) % AWNINGS.size()], false, Faces.FRONT)
			made += 1
	_detail = false


## A strip running the length of wall `w` at height y (centre), out from it by half its depth.
func _along_wall(w: Array, y: float, height: float, depth: float, col: Color) -> void:
	var u: Vector3 = ((w[1] as Vector3) - (w[0] as Vector3)).normalized()
	var n: Vector3 = w[2]
	var at: Vector3 = ((w[0] as Vector3) + (w[1] as Vector3)) * 0.5 + n * depth * 0.5
	_obox(Vector3(at.x, y, at.z), u, n, Vector3(float(w[4]) + depth, height, depth), col, false, Faces.FRONT)


## Balconies on the front, floor after floor: a slab and a railing, every `every` bays.
func _balconies(w: Array, floors: int, hv: int, wall: Color, every: int, cap: int, iron := false) -> void:
	var u: Vector3 = ((w[1] as Vector3) - (w[0] as Vector3)).normalized()
	var n: Vector3 = w[2]
	var bays := int(float(w[4]) / 4.0)
	var made := 0
	for f in range(1, floors):
		for bay in range(bays):
			if (bay + hv) % every != 0 or made >= cap:
				continue
			var t := (bay + 0.5) * 4.0 / float(w[4])
			var at: Vector3 = (w[0] as Vector3).lerp(w[1], t) + Vector3(0, f * FLOOR, 0)
			_obox(at + n * 0.55, u, n, Vector3(2.8, 0.16, 1.1), _shade(wall, 0.95), false, Faces.FRONT)
			var rail := IRON if iron else _shade(wall, 0.88)
			_obox(at + n * 1.08 + Vector3(0, 0.5, 0), u, n, Vector3(2.8, 0.85, 0.05), rail, false, Faces.FRONT)
			made += 1


## Crenellations (merlons) along the parapet of every wall.
func _crenellate(walls: Array, h: float, col: Color) -> void:
	var total := 0.0
	for w in walls:
		total += float(w[4])
	if total > 80.0:
		return
	for w in walls:
		if not w[5]:
			continue
		var l := float(w[4])
		var u: Vector3 = ((w[1] as Vector3) - (w[0] as Vector3)).normalized()
		var n: Vector3 = w[2]
		var count := int(l / 1.6)
		for k in count:
			var at: Vector3 = (w[0] as Vector3) + u * ((k + 0.5) * l / count) - n * 0.2
			_obox(Vector3(at.x, h + 0.35, at.z), u, n, Vector3(0.6, 0.7, 0.35), col, false, Faces.FRONT)


## Satellite dishes: everybody's got one.
func _dishes(hv: int, h: float, poly: PackedVector2Array, centre: Vector2, count: int) -> void:
	for k in count:
		var p := poly[(hv + k * 3) % poly.size()].lerp(centre, 0.2 + 0.1 * (k % 3))
		if not Geometry2D.is_point_in_polygon(p, poly):
			continue
		_spike(Vector3(p.x, h, p.y), 0.8, 0.04, IRON)
		var face := Vector3(-0.6, 0, 0.8)
		_panel(Vector3(p.x, h + 1.05, p.y), Vector3(face.z, 0, -face.x), face, 0.9, 0.8, Color(0.86, 0.86, 0.84))


## A neighbourhood mosque on the roof line: a dome over the middle and a minaret rising from a
## corner of the building, either Mamluk (stepped square and octagonal stages, a bulb on top) or
## Ottoman (one slim round shaft and a tall pencil cone).
func _rooftop_mosque(poly: PackedVector2Array, centre: Vector2, h: float, hv: int) -> void:
	var stone := Color(0.9, 0.84, 0.72)
	var dome_col: Color = DOMES[hv % DOMES.size()]
	var accent := Color(0.75, 0.68, 0.55)
	_cbox(Vector3(centre.x, h + 1.0, centre.y), Vector3(9.0, 2.0, 9.0), stone)
	_dome(Vector3(centre.x, h + 2.0, centre.y), 4.6, dome_col)
	var m2 := poly[0].lerp(centre, 0.25)
	var m := Vector3(m2.x, h, m2.y)
	if hv % 2 == 0:
		# Mamluk.
		_cbox(m + Vector3(0, 9.0, 0), Vector3(2.6, 18.0, 2.6), stone, true)
		_cbox(m + Vector3(0, 18.3, 0), Vector3(3.8, 0.6, 3.8), accent)
		_prism(m + Vector3(0, 18.6, 0), 1.2, 5.5, 8, stone)
		_prism(m + Vector3(0, 24.1, 0), 1.7, 0.5, 8, accent)
		_prism(m + Vector3(0, 24.6, 0), 0.8, 2.6, 8, stone)
		_dome(m + Vector3(0, 27.2, 0), 1.0, dome_col, 6, 2)
	else:
		# Ottoman pencil minaret.
		_prism(m, 1.3, 6.0, 8, stone)
		_prism(m + Vector3(0, 6.0, 0), 1.0, 18.0, 10, stone)
		_prism(m + Vector3(0, 19.0, 0), 1.6, 0.5, 10, accent)
		_prism(m + Vector3(0, 24.0, 0), 0.9, 4.0, 10, stone)
		_prism(m + Vector3(0, 28.0, 0), 1.0, 7.0, 10, dome_col, true)
	# The minaret's shaft is solid, so cars bump into it in the rare case it reaches the street.
	_cbox(m + Vector3(0, 3.0, 0), Vector3(1.8, 6.0, 1.8), stone, true)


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
