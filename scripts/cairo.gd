## The Cairo set pieces on the Nile, all low-poly PS2 style (see giza_map.gd for where they go):
##   The Nile: green-brown water with drifting ripples, down between stone quays, and white-sailed
##     feluccas tacking up and down it.
##   Gezira island: gardens, and the Cairo Tower - the 1961 lattice tower, a concrete shaft in a
##     diamond lattice opening out at the top into a lotus flower round the viewing deck.
##   Bridges: every wide road over the river - a deck on piers, railings, lamp posts; Qasr al-Nil
##     also gets its painted steel arches, and its four bronze lions on granite plinths.
##   Nahdet Masr (Egypt's Renaissance), Mokhtar's granite statue on the west bank: a peasant
##     woman lifting her veil, her hand on a rising sphinx.
extends Node3D

const PS2 := preload("res://scripts/ps2.gd")

const TILE := 250.0
const FAR := 1600.0
const STONE := Color(0.72, 0.64, 0.5)
const STONE_TOP := Color(0.82, 0.76, 0.64)
const CONCRETE := Color(0.62, 0.6, 0.56)
const RAIL := Color(0.24, 0.3, 0.3)
const STEEL := Color(0.3, 0.4, 0.38)       # Qasr al-Nil's green-grey paint
const BRONZE := Color(0.46, 0.4, 0.27)
const GRANITE := Color(0.7, 0.52, 0.48)    # Aswan pink granite
const LAMP := Color(0.95, 0.88, 0.6)
const FELUCCAS := 8

var map: Node3D

var _tiles := {}               # Vector2i -> SurfaceTool (vertex-coloured, flat shaded)
var _body := StaticBody3D.new()
var _boats: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 1961
	add_child(_body)
	_water()
	_island()
	_quays()
	_bridges()
	_tower(map.cairo_spots["tower"])
	for l in map.cairo_spots.get("lions", []):
		_lion(l[0], l[1])
	_statue(map.cairo_spots["statue"])
	_commit()
	for i in FELUCCAS:
		_boats.append(_felucca())


# --- Water and banks --------------------------------------------------------------------------

func _water() -> void:
	var far: float = map.half + 3000.0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var z := -far
	while z < far:
		var z2 := minf(z + 20.0, far)
		for side in [-1.0, 1.0]:
			# From the island's shore (or the middle) out to the bank, each side.
			var ia: float = map.nile_x(z) + side * map.island_half(z)
			var ib: float = map.nile_x(z2) + side * map.island_half(z2)
			var oa: float = map.nile_x(z) + side * map.NILE_W * 0.5
			var ob: float = map.nile_x(z2) + side * map.NILE_W * 0.5
			var quad := [Vector2(ia, z), Vector2(oa, z), Vector2(ob, z2), Vector2(ia, z), Vector2(ob, z2), Vector2(ib, z2)]
			for v in quad:
				st.set_normal(Vector3.UP)
				st.add_vertex(Vector3(v.x, map.WATER_Y, v.y))
		z = z2
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/nile.gdshader")
	var noise := FastNoiseLite.new()
	noise.seed = 77
	noise.frequency = 0.06
	var img := noise.get_seamless_image(64, 64)
	mat.set_shader_parameter("ripples", ImageTexture.create_from_image(img))
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


## Gezira: the island's lawn at street level, with the water lapping below its stone edge.
func _island() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var z: float = map.ISLAND_Z.x
	while z < map.ISLAND_Z.y:
		var z2 := minf(z + 10.0, map.ISLAND_Z.y)
		var la: float = map.nile_x(z) - map.island_half(z)
		var ra: float = map.nile_x(z) + map.island_half(z)
		var lb: float = map.nile_x(z2) - map.island_half(z2)
		var rb: float = map.nile_x(z2) + map.island_half(z2)
		for v in [Vector2(la, z), Vector2(ra, z), Vector2(rb, z2), Vector2(la, z), Vector2(rb, z2), Vector2(lb, z2)]:
			st.set_normal(Vector3.UP)
			st.set_uv(v / 24.0)
			st.add_vertex(Vector3(v.x, 0.0, v.y))
		z = z2
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = PS2.ground_material(Color(0.6, 0.7, 0.42), PS2.sand_texture(), false, 1.0, 0.6)
	add_child(mi)


## Stone quays along both banks and round the island: a wall from below the waterline up to a
## waist-high parapet, solid, broken only where a bridge goes over.
func _quays() -> void:
	var lim: float = map.half
	var step := 8.0
	for side in [-1.0, 1.0]:
		var z := -lim
		while z < lim:
			var z2 := minf(z + step, lim)
			var a := Vector2(map.nile_x(z) + side * (map.NILE_W * 0.5 + 0.4), z)
			var b := Vector2(map.nile_x(z2) + side * (map.NILE_W * 0.5 + 0.4), z2)
			_quay(a, b)
			z = z2
		# Round the island.
		var zi: float = map.ISLAND_Z.x
		while zi < map.ISLAND_Z.y:
			var zi2 := minf(zi + step, map.ISLAND_Z.y)
			var a := Vector2(map.nile_x(zi) + side * (map.island_half(zi) - 0.4), zi)
			var b := Vector2(map.nile_x(zi2) + side * (map.island_half(zi2) - 0.4), zi2)
			_quay(a, b)
			zi = zi2


func _quay(a: Vector2, b: Vector2) -> void:
	var m := a.lerp(b, 0.5)
	if map.on_bridge(m, 1.5) or map.on_bridge(a, 1.5) or map.on_bridge(b, 1.5):
		return
	var d := b - a
	var yaw := atan2(-d.y, d.x)
	var l := d.length() + 0.15
	var wy: float = map.WATER_Y
	_box(Vector3(m.x, (wy - 0.6 + 0.0) * 0.5, m.y), Vector3(l, -wy + 0.6, 0.8), STONE, yaw)          # the wall face
	_box(Vector3(m.x, 0.45, m.y), Vector3(l, 0.9, 0.55), STONE, yaw)                                # parapet
	_box(Vector3(m.x, 0.94, m.y), Vector3(l, 0.08, 0.7), STONE_TOP, yaw)                            # coping
	_collider(Vector3(m.x, 0.6, m.y), Vector3(l, 1.4, 0.7), yaw)


# --- Bridges ----------------------------------------------------------------------------------

func _bridges() -> void:
	var lamp_t := {}
	for br in map.bridges:
		var a: Vector2 = br[0]
		var b: Vector2 = br[1]
		var hw: float = br[2]
		var qan: bool = br[3] == map.qasr_al_nil
		var m := a.lerp(b, 0.5)
		var d := (b - a).normalized()
		var right := Vector2(-d.y, d.x)
		var yaw := atan2(-d.y, d.x)
		var l := a.distance_to(b) + 0.1
		# Deck slab under the asphalt, its edges showing.
		_box(Vector3(m.x, -0.42, m.y), Vector3(l, 0.9, hw * 2.0 + 1.4), CONCRETE.darkened(0.1), yaw)
		for s in [-1.0, 1.0]:
			var e: Vector2 = m + right * s * (hw + 0.45)
			_box(Vector3(e.x, 0.1, e.y), Vector3(l, 0.25, 0.5), CONCRETE, yaw)                       # kerb
			_box(Vector3(e.x, 0.85, e.y), Vector3(l, 0.08, 0.12), RAIL, yaw)                         # handrail
			_box(Vector3(e.x, 0.5, e.y), Vector3(l, 0.06, 0.06), RAIL, yaw)
			_collider(Vector3(e.x, 0.6, e.y), Vector3(l, 1.2, 0.4), yaw)
			if qan:
				# Painted steel arch ribs below the deck, one arch per 40 m span.
				# Deep at the piers, shallow mid-span: an arch.
				var along := fposmod(_arc(m, br[3]), 40.0) / 40.0
				var drop := (1.0 - sin(along * PI)) * 1.1
				var f: Vector2 = m + right * s * (hw + 0.2)
				_box(Vector3(f.x, -0.95 - drop * 0.5, f.y), Vector3(l, 0.35 + drop, 0.3), STEEL, yaw)
		# Railing posts every 4 m; piers and lamp posts further apart (by distance along the road).
		var arc := _arc(a, br[3])
		for s in [-1.0, 1.0]:
			var e: Vector2 = a + right * s * (hw + 0.45)
			_box(Vector3(e.x, 0.5, e.y), Vector3(0.12, 0.8, 0.12), RAIL, yaw)
		if fposmod(arc, 40.0) < 4.0:
			_box(Vector3(m.x, (map.WATER_Y - 1.0 - 0.9) * 0.5, m.y), Vector3(2.4, -map.WATER_Y + 0.1, hw * 2.0 + 0.6), CONCRETE.darkened(0.2), yaw)
		var lamp_every := 20.0 if qan else 32.0
		if fposmod(arc, lamp_every) < 4.0:
			var key := "%d_%d" % [br[3], int(arc / lamp_every)]
			if not lamp_t.has(key):
				lamp_t[key] = true
				for s in [-1.0, 1.0]:
					var e: Vector2 = m + right * s * (hw + 0.45)
					_lamp(e, -right * s, qan)


## Distance of p along road ri from its start (for spacing things along a bridge).
func _arc(p: Vector2, ri: int) -> float:
	var pts: Array = map.get_roads()[ri]["p"]
	var s := 0.0
	var best := INF
	var best_s := 0.0
	for i in range(1, pts.size()):
		var a := Vector2(pts[i - 1][0], pts[i - 1][1])
		var b := Vector2(pts[i][0], pts[i][1])
		var q := Geometry2D.get_closest_point_to_segment(p, a, b)
		var dd := q.distance_to(p)
		if dd < best:
			best = dd
			best_s = s + a.distance_to(q)
		s += a.distance_to(b)
	return best_s


func _lamp(p: Vector2, toward: Vector2, ornate: bool) -> void:
	var col := RAIL if ornate else Color(0.5, 0.5, 0.52)
	_box(Vector3(p.x, 3.0, p.y), Vector3(0.18, 6.0, 0.18), col, 0.0)
	if ornate:
		# Cast-iron post: a fluted base and a crossbar with two lanterns.
		_box(Vector3(p.x, 0.6, p.y), Vector3(0.4, 1.2, 0.4), col, 0.0)
		var yaw := atan2(-toward.y, toward.x)
		_box(Vector3(p.x, 5.7, p.y), Vector3(1.6, 0.1, 0.1), col, yaw)
		for s in [-0.75, 0.75]:
			var q: Vector2 = p + Vector2(toward.y, -toward.x) * s
			_box(Vector3(q.x, 5.5, q.y), Vector3(0.3, 0.45, 0.3), LAMP, yaw)
			_box(Vector3(q.x, 5.8, q.y), Vector3(0.36, 0.08, 0.36), col, yaw)
	else:
		var tip := p + toward * 1.4
		_box(Vector3((p.x + tip.x) * 0.5, 6.0, (p.y + tip.y) * 0.5), Vector3(1.5, 0.1, 0.1), col, atan2(-toward.y, toward.x))
		_box(Vector3(tip.x, 5.9, tip.y), Vector3(0.7, 0.14, 0.35), LAMP, atan2(-toward.y, toward.x))


# --- The Cairo Tower -------------------------------------------------------------------------

func _tower(p: Vector2) -> void:
	var base := Vector3(p.x, 0, p.y)
	# Entrance pavilion round the foot.
	_box(base + Vector3(0, 3.0, 0), Vector3(26, 6, 26), Color(0.8, 0.75, 0.66), 0.0)
	_box(base + Vector3(0, 6.2, 0), Vector3(28, 0.4, 28), Color(0.7, 0.66, 0.58), 0.0)
	_box(base + Vector3(0, 2.0, -13.2), Vector3(8, 4, 0.4), Color(0.25, 0.28, 0.3), 0.0)   # doors
	_collider(base + Vector3(0, 3.0, 0), Vector3(26, 6, 26), 0.0)
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 7.5
	cyl.height = 140.0
	cs.shape = cyl
	cs.position = base + Vector3(0, 70.0, 0)
	_body.add_child(cs)
	# The shaft: a 16-sided concrete tube in a diamond lattice, slimming as it rises, then
	# opening out into the lotus.
	var lattice := _lattice_texture()
	var mat := PS2.material(Color.WHITE, lattice, false, 1.0, 0.3)
	var sides := 16
	var rings := [[6.0, 7.6], [30.0, 7.2], [80.0, 6.5], [118.0, 6.1], [126.0, 6.9], [133.0, 8.6]]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ri in range(1, rings.size()):
		var y0: float = rings[ri - 1][0]
		var y1: float = rings[ri][0]
		var r0: float = rings[ri - 1][1]
		var r1: float = rings[ri][1]
		for k in sides:
			var t0 := TAU * k / sides
			var t1 := TAU * (k + 1) / sides
			var n := Vector3(cos((t0 + t1) * 0.5), (r0 - r1) / (y1 - y0), sin((t0 + t1) * 0.5)).normalized()
			var u0 := float(k) / sides * 8.0
			var u1 := float(k + 1) / sides * 8.0
			var q: Array = [[Vector3(cos(t0) * r0, y0, sin(t0) * r0), Vector2(u0, -y0 / 9.0)],
					[Vector3(cos(t1) * r0, y0, sin(t1) * r0), Vector2(u1, -y0 / 9.0)],
					[Vector3(cos(t1) * r1, y1, sin(t1) * r1), Vector2(u1, -y1 / 9.0)],
					[Vector3(cos(t0) * r1, y1, sin(t0) * r1), Vector2(u0, -y1 / 9.0)]]
			for tri in [[0, 1, 2], [0, 2, 3]]:
				var a: Vector3 = q[tri[0]][0]
				var b2: Vector3 = q[tri[1]][0]
				var c2: Vector3 = q[tri[2]][0]
				var order: Array = tri if (b2 - a).cross(c2 - a).dot(n) < 0.0 else [tri[0], tri[2], tri[1]]
				for idx in order:
					st.set_normal(n)
					st.set_uv(q[idx][1])
					st.add_vertex(base + (q[idx][0] as Vector3))
	var shaft := MeshInstance3D.new()
	shaft.mesh = st.commit()
	shaft.material_override = mat
	shaft.visibility_range_end = 3000.0
	add_child(shaft)
	# Viewing deck and revolving restaurant: a drum with a band of dark windows.
	_drum(base, 133.0, 136.0, 9.4, Color(0.85, 0.8, 0.72))
	_drum(base, 136.0, 139.0, 9.6, Color(0.18, 0.22, 0.26))
	_drum(base, 139.0, 140.0, 10.2, Color(0.85, 0.8, 0.72))
	_drum(base, 140.0, 142.5, 9.0, Color(0.2, 0.24, 0.28))
	_drum(base, 142.5, 143.3, 9.6, Color(0.85, 0.8, 0.72))
	# Lotus petals: a crown of slender ribs curling up and out round the deck.
	for k in 16:
		var t := TAU * (k + 0.5) / 16.0
		var out := Vector3(cos(t), 0, sin(t))
		for seg in 3:
			var y := 143.3 + seg * 3.2
			var r := 9.0 + seg * 0.9 + seg * seg * 0.25
			var c := base + out * r + Vector3(0, y + 1.6, 0)
			_tbox(Transform3D(Basis(Vector3.UP, -t).rotated(out.cross(Vector3.UP).normalized(), -0.22 * (seg + 1)), c),
					Vector3(0.7, 3.4, 0.5), Color(0.86, 0.82, 0.74))
	# The top: a slim drum and the mast, banded red and white.
	_drum(base, 143.3, 152.0, 3.4, Color(0.85, 0.8, 0.72))
	for k in 6:
		_drum(base, 152.0 + k * 3.0, 155.0 + k * 3.0, 0.7 - k * 0.07, Color(0.85, 0.15, 0.12) if k % 2 == 0 else Color(0.95, 0.95, 0.95))
	_box(base + Vector3(0, 171.5, 0), Vector3(0.5, 0.5, 0.5), Color(1.0, 0.2, 0.15), 0.0)


func _drum(base: Vector3, y0: float, y1: float, r: float, col: Color) -> void:
	var sides := 16
	var st := _st_at(base)
	for k in sides:
		var t0 := TAU * k / sides
		var t1 := TAU * (k + 1) / sides
		var a := base + Vector3(cos(t0) * r, y0, sin(t0) * r)
		var b := base + Vector3(cos(t1) * r, y0, sin(t1) * r)
		var c := base + Vector3(cos(t1) * r, y1, sin(t1) * r)
		var d := base + Vector3(cos(t0) * r, y1, sin(t0) * r)
		var n := Vector3(cos((t0 + t1) * 0.5), 0, sin((t0 + t1) * 0.5))
		var shade := 0.8 + 0.2 * (n.dot(Vector3(-0.6, 0, 0.8)) * 0.5 + 0.5)
		_tri(st, [a, c, b, a, d, c], n, Color(col.r * shade, col.g * shade, col.b * shade))
		_tri(st, [base + Vector3(0, y1, 0), d, c], Vector3.UP, col)
		_tri(st, [base + Vector3(0, y0, 0), b, a], Vector3.DOWN, col.darkened(0.3))


func _lattice_texture() -> ImageTexture:
	var n := 32
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var a := posmod(x + y, n)
			var b := posmod(x - y, n)
			var line := a < 3 or b < 3 or absi(a - n / 2) < 2 or absi(b - n / 2) < 2
			var v := 0.93 + 0.07 * float((x * 7 + y * 13) % 5) / 4.0
			img.set_pixel(x, y, Color(0.82 * v, 0.77 * v, 0.67 * v) if line else Color(0.42, 0.38, 0.34))
	return ImageTexture.create_from_image(img)


# --- Lions and the statue ---------------------------------------------------------------------

## A recumbent bronze lion on a granite plinth, facing `dir` (along the road, out over the river).
func _lion(p: Vector2, dir: Vector2) -> void:
	var yaw := atan2(-dir.x, -dir.y)
	var b := Basis(Vector3.UP, yaw)
	var o := Vector3(p.x, 0, p.y)
	_tbox(Transform3D(b, o + Vector3(0, 1.4, 0)), Vector3(2.6, 2.8, 5.0), GRANITE)        # plinth
	_tbox(Transform3D(b, o + Vector3(0, 2.95, 0)), Vector3(3.0, 0.3, 5.4), GRANITE.lightened(0.1))
	_collider(o + Vector3(0, 1.5, 0), Vector3(2.8, 3.0, 5.2), yaw)
	var top := o + Vector3(0, 3.1, 0)
	var k := 1.35          # a bit larger than life, so they read from the road
	var lb := func(pos: Vector3, size: Vector3, tilt: float) -> void:
		_tbox(Transform3D(b * Basis(Vector3.RIGHT, tilt), top + b * (pos * k)), size * k, BRONZE)
	lb.call(Vector3(0, 0.55, 0.4), Vector3(1.3, 1.1, 2.6), 0.0)      # body, lying down
	lb.call(Vector3(0, 0.5, 1.6), Vector3(1.5, 1.0, 1.2), 0.0)       # haunches
	lb.call(Vector3(0, 1.25, -0.9), Vector3(1.6, 1.7, 1.2), -0.15)   # mane
	lb.call(Vector3(0, 1.35, -1.55), Vector3(0.9, 0.95, 0.8), 0.0)   # face
	lb.call(Vector3(0, 1.1, -1.95), Vector3(0.55, 0.45, 0.35), 0.0)  # muzzle
	for s in [-0.4, 0.4]:
		lb.call(Vector3(s, 0.2, -1.6), Vector3(0.38, 0.4, 1.5), 0.0)  # forepaws stretched out
		lb.call(Vector3(s * 1.6, 0.35, 1.5), Vector3(0.3, 0.7, 1.0), 0.0)   # hind legs tucked
	lb.call(Vector3(0.75, 0.12, 2.1), Vector3(0.18, 0.18, 1.2), 0.0)  # tail
	_box(top + b * (Vector3(0.75, 0.12, 2.75) * k), Vector3(0.4, 0.4, 0.4), BRONZE.darkened(0.2), yaw)
	# The mane's ruff round the face, a shade darker.
	lb.call(Vector3(0, 1.3, -1.35), Vector3(1.25, 1.35, 0.35), 0.0)


## Nahdet Masr: on a tall granite base, the sphinx rising on its forelegs, and the peasant woman
## beside it, one hand on its head, the other lifting the veil from her face.
func _statue(p: Vector2) -> void:
	var o := Vector3(p.x, 0, p.y)
	# The roundabout's plaza and the pedestal.
	_drum(o, 0.0, 0.12, 16.0, Color(0.68, 0.64, 0.58))
	_drum(o, 0.12, 0.6, 12.0, Color(0.48, 0.58, 0.36))
	_box(o + Vector3(0, 2.6, 0), Vector3(9.0, 5.0, 4.4), GRANITE.darkened(0.1), 0.0)
	_box(o + Vector3(0, 5.3, 0), Vector3(9.6, 0.5, 5.0), GRANITE, 0.0)
	_collider(o + Vector3(0, 2.8, 0), Vector3(9.6, 5.6, 5.0), 0.0)
	var top := o + Vector3(0, 5.55, 0)
	var g := GRANITE.lightened(0.05)
	# Sphinx (on the right), lion body lying, chest raised, head in the nemes headdress.
	var sx := 1.9
	_box(top + Vector3(sx, 0.7, 0.4), Vector3(2.0, 1.4, 3.6), g, 0.0)
	_tbox(Transform3D(Basis(Vector3.RIGHT, -0.5), top + Vector3(sx, 1.8, -1.2)), Vector3(1.8, 2.2, 1.2), g)
	_box(top + Vector3(sx, 3.0, -1.6), Vector3(1.0, 1.2, 1.0), g, 0.0)                       # face
	_tbox(Transform3D(Basis(Vector3.RIGHT, 0.1), top + Vector3(sx, 3.1, -1.4)), Vector3(1.7, 1.5, 0.9), g.darkened(0.12))   # nemes
	for s in [-0.45, 0.45]:
		_box(top + Vector3(sx + s, 0.35, -1.8), Vector3(0.45, 0.7, 1.6), g, 0.0)
	# The woman (on the left), standing tall in her robe.
	var wx := -1.6
	_frustum_at(top + Vector3(wx, 0, 0), 5.2, 1.0, 0.55, g)            # robe, narrowing to the shoulders
	_box(top + Vector3(wx, 5.4, 0), Vector3(0.5, 0.4, 0.5), g, 0.0)    # neck
	_box(top + Vector3(wx, 5.95, 0), Vector3(0.75, 0.9, 0.8), g, 0.0)  # head
	# The veil she lifts, and her arm up to it; the other arm reaching to the sphinx's head.
	_tbox(Transform3D(Basis(Vector3.FORWARD, -0.6), top + Vector3(wx - 0.8, 5.6, 0.0)), Vector3(0.38, 1.9, 0.38), g)
	_tbox(Transform3D(Basis(Vector3.FORWARD, 0.15), top + Vector3(wx - 0.55, 5.95, -0.2)), Vector3(0.9, 1.6, 0.25), g.darkened(0.08))
	_tbox(Transform3D(Basis(Vector3.FORWARD, 1.05), top + Vector3(wx + 1.15, 4.1, -0.6)), Vector3(0.34, 2.3, 0.34), g)


func _frustum_at(base: Vector3, h: float, r0: float, r1: float, col: Color) -> void:
	var st := _st_at(base)
	var sides := 8
	for k in sides:
		var t0 := TAU * k / sides
		var t1 := TAU * (k + 1) / sides
		var a := base + Vector3(cos(t0) * r0, 0, sin(t0) * r0)
		var b := base + Vector3(cos(t1) * r0, 0, sin(t1) * r0)
		var c := base + Vector3(cos(t1) * r1, h, sin(t1) * r1)
		var d := base + Vector3(cos(t0) * r1, h, sin(t0) * r1)
		var n := Vector3(cos((t0 + t1) * 0.5), 0.1, sin((t0 + t1) * 0.5)).normalized()
		var shade := 0.78 + 0.22 * (n.dot(Vector3(-0.6, 0, 0.8)) * 0.5 + 0.5)
		_tri(st, [a, c, b, a, d, c], n, Color(col.r * shade, col.g * shade, col.b * shade))
		_tri(st, [base + Vector3(0, h, 0), d, c], Vector3.UP, col)


# --- Feluccas ------------------------------------------------------------------------------------

func _felucca() -> Dictionary:
	var node := Node3D.new()
	add_child(node)
	var hull_col: Color = [Color(0.92, 0.9, 0.84), Color(0.25, 0.45, 0.65), Color(0.85, 0.75, 0.3), Color(0.6, 0.25, 0.2)][_rng.randi() % 4]
	var parts := Node3D.new()
	node.add_child(parts)
	var mk := func(size: Vector3, pos: Vector3, col: Color, rot: Vector3) -> void:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = size
		mi.mesh = bm
		mi.position = pos
		mi.rotation = rot
		mi.material_override = PS2.material(col)
		mi.visibility_range_end = 900.0
		parts.add_child(mi)
	mk.call(Vector3(2.2, 0.8, 7.0), Vector3(0, 0.2, 0), hull_col, Vector3.ZERO)
	mk.call(Vector3(1.6, 0.7, 1.6), Vector3(0, 0.35, -3.6), hull_col, Vector3(0, PI * 0.25, 0))   # bow
	mk.call(Vector3(2.0, 0.1, 6.0), Vector3(0, 0.62, 0), Color(0.55, 0.4, 0.28), Vector3.ZERO)    # deck
	mk.call(Vector3(0.18, 8.0, 0.18), Vector3(0, 4.4, -1.6), Color(0.4, 0.3, 0.2), Vector3.ZERO)  # mast
	# The lateen sail: a big tilted triangle on a long yard.
	var sail := MeshInstance3D.new()
	var am := ArrayMesh.new()
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	var tip := Vector3(0, 11.5, -5.0)
	var low := Vector3(0, 1.4, 3.6)
	var clew := Vector3(0, 1.2, -2.0)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([tip, low, clew, tip, clew, low])
	arr[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.RIGHT, Vector3.RIGHT, Vector3.RIGHT, Vector3.LEFT, Vector3.LEFT, Vector3.LEFT])
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	sail.mesh = am
	sail.material_override = PS2.material(Color(0.97, 0.95, 0.9))
	sail.visibility_range_end = 900.0
	sail.position.x = 0.15
	parts.add_child(sail)
	mk.call(Vector3(0.12, 0.12, 9.5), tip.lerp(low, 0.5) + Vector3(0.12, 0, 0), Color(0.4, 0.3, 0.2), Vector3(atan2(tip.y - low.y, low.z - tip.z), 0, 0))
	var z := _rng.randf_range(-map.half + 200.0, map.half - 200.0)
	var b := {"node": node, "parts": parts, "z": z, "dir": 1.0 if _rng.randf() < 0.5 else -1.0,
			"speed": _rng.randf_range(1.2, 2.6), "lane": _rng.randf_range(0.25, 0.85), "side": 1.0 if _rng.randf() < 0.5 else -1.0,
			"phase": _rng.randf() * TAU}
	return b


func _process(delta: float) -> void:
	var t := Time.get_ticks_msec() * 0.001
	for b in _boats:
		b.z += b.dir * b.speed * delta
		if absf(b.z) > map.half - 120.0:
			b.dir = -signf(b.z)
		var z: float = b.z
		# Keep to a lane between the island (or the middle) and the bank.
		var inner: float = map.island_half(z) + 12.0
		var outer: float = map.NILE_W * 0.5 - 14.0
		var x: float = map.nile_x(z) + b.side * lerpf(inner, outer, b.lane)
		var ahead: float = map.nile_x(z + b.dir * 6.0) + b.side * lerpf(map.island_half(z + b.dir * 6.0) + 12.0, outer, b.lane)
		var node: Node3D = b.node
		node.position = Vector3(x, map.WATER_Y + 0.05 + sin(t * 1.3 + b.phase) * 0.08, z)
		node.rotation.y = atan2(-(ahead - x), -(b.dir * 6.0))
		(b.parts as Node3D).rotation = Vector3(sin(t * 0.9 + b.phase) * 0.03, 0, sin(t * 0.7 + b.phase) * 0.06 + 0.08 * b.side)


# --- Mesh helpers ----------------------------------------------------------------------------------

func _st_at(pos: Vector3) -> SurfaceTool:
	var k := Vector2i(floori(pos.x / TILE), floori(pos.z / TILE))
	if not _tiles.has(k):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_tiles[k] = st
	return _tiles[k]


## Triangles (3 vertices each) facing n: wound clockwise seen from that side, Godot's front face.
func _tri(st: SurfaceTool, vs: Array, n: Vector3, col: Color) -> void:
	for i in range(0, vs.size(), 3):
		var a: Vector3 = vs[i]
		var b: Vector3 = vs[i + 1]
		var c: Vector3 = vs[i + 2]
		if (b - a).cross(c - a).dot(n) > 0.0:
			var t := b
			b = c
			c = t
		for v in [a, b, c]:
			st.set_color(col)
			st.set_normal(n)
			st.add_vertex(v)


func _box(pos: Vector3, size: Vector3, col: Color, yaw: float) -> void:
	_tbox(Transform3D(Basis(Vector3.UP, yaw), pos), size, col)


## A box with flat, sun-shaded faces (same light as the buildings).
func _tbox(xf: Transform3D, size: Vector3, col: Color) -> void:
	var st := _st_at(xf.origin)
	var h := size * 0.5
	var faces := [
		[Vector3.UP, [Vector3(-1, 1, -1), Vector3(1, 1, -1), Vector3(1, 1, 1), Vector3(-1, 1, 1)]],
		[Vector3.DOWN, [Vector3(-1, -1, 1), Vector3(1, -1, 1), Vector3(1, -1, -1), Vector3(-1, -1, -1)]],
		[Vector3.RIGHT, [Vector3(1, -1, 1), Vector3(1, 1, 1), Vector3(1, 1, -1), Vector3(1, -1, -1)]],
		[Vector3.LEFT, [Vector3(-1, -1, -1), Vector3(-1, 1, -1), Vector3(-1, 1, 1), Vector3(-1, -1, 1)]],
		[Vector3.BACK, [Vector3(-1, -1, 1), Vector3(-1, 1, 1), Vector3(1, 1, 1), Vector3(1, -1, 1)]],
		[Vector3.FORWARD, [Vector3(1, -1, -1), Vector3(1, 1, -1), Vector3(-1, 1, -1), Vector3(-1, -1, -1)]],
	]
	for f in faces:
		var n: Vector3 = (xf.basis * (f[0] as Vector3)).normalized()
		var shade := 1.0 if n.y > 0.7 else (0.55 if n.y < -0.7 else 0.74 + 0.2 * (Vector2(n.x, n.z).normalized().dot(Vector2(-0.6, 0.8)) * 0.5 + 0.5))
		var c := Color(col.r * shade, col.g * shade, col.b * shade)
		var w: Array = []
		for q in f[1]:
			w.append(xf * Vector3(q.x * h.x, q.y * h.y, q.z * h.z))
		_tri(st, [w[0], w[1], w[2], w[0], w[2], w[3]], n, c)


func _collider(pos: Vector3, size: Vector3, yaw: float) -> void:
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	cs.transform = Transform3D(Basis(Vector3.UP, yaw), pos)
	_body.add_child(cs)


func _commit() -> void:
	var mat := PS2.material(Color.WHITE, null, true, 1.0, 0.0)
	for k in _tiles:
		var mi := MeshInstance3D.new()
		mi.mesh = (_tiles[k] as SurfaceTool).commit()
		mi.material_override = mat
		mi.visibility_range_end = FAR
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
	_tiles.clear()
