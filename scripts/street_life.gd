## Street life around the player: people walking the pavements (and the edges of the side streets,
## which have none), street dogs and cats.
##   People: PS2-era low-poly Arab men, women and kids - tapered 6-8 sided limbs, shaped heads with
##     chunky hand-painted face textures (eyes, brows, mustaches, beards). Men in white thobes or
##     Egyptian galabeyas, or shirt and trousers; red-and-white shemaghs or white ghutras under a
##     black agal, white kufis, the white turban of Upper Egypt. Women in black abayas (some with a
##     niqab) or long skirts, in hijabs of every colour. They walk their street, stop for a chat
##     now and then, and jump out of the way, arms up, when a car comes at them.
##   Dogs: lean baladi street dogs in tans, browns and black; some sleep, some roam in little packs,
##     and they love chasing a car, barking all the way.
##   Cats: tabby, ginger, black, white; they sit by the walls, wander, and bolt from a car.
## Everything is placed around the player and recycled as you drive, like the traffic.
##
## Your own models: drop .glb files in res://assets/models/street_life/people, /dogs or /cats and
## they're used instead of the built-in figures (scaled to size, facing -Z; the first animation in
## the file, if any, loops - name one "walk"/"run" and that one's used).
extends Node3D

const PS2 := preload("res://scripts/ps2.gd")

const PEOPLE := 120
const DOGS := 22
const CATS := 30
const START_NEAR := 12.0       # first fill starts right around the player...
const SPAWN_NEAR := 90.0       # ...later ones out here...
const SPAWN_FAR := 150.0
const DROP := 175.0            # ...and recycled past this
const SEE := 170.0
const ANIM_RANGE := 70.0       # legs only swing this close (no one can tell further out)
const CELL := 32.0
const MODEL_DIR := "res://assets/models/street_life/"

var player: Node3D
var roads: Array = []
var blocked := func(_p: Vector2) -> bool: return false   # the map's building test

var _segs := {}                # cell -> [[a, b, road index], ...]
var _people: Array[Dictionary] = []
var _dogs: Array[Dictionary] = []
var _cats: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()
var _mats := {}
var _boxes := {}
var _barks: Array[AudioStreamWAV] = []
var _filled := false
var _custom := {"people": [], "dogs": [], "cats": []}

# Egyptian skin tones, and what people wear.
const SKIN := [Color(0.72, 0.53, 0.4), Color(0.62, 0.44, 0.32), Color(0.54, 0.37, 0.26), Color(0.8, 0.62, 0.48), Color(0.45, 0.31, 0.22)]
const HAIR := [Color(0.06, 0.05, 0.05), Color(0.12, 0.09, 0.07), Color(0.2, 0.15, 0.11), Color(0.55, 0.53, 0.5)]
const THOBE := Color(0.95, 0.95, 0.93)
const GALABEYA := [Color(0.9, 0.9, 0.86), Color(0.62, 0.62, 0.6), Color(0.45, 0.36, 0.28), Color(0.3, 0.38, 0.5), Color(0.55, 0.6, 0.55), Color(0.78, 0.72, 0.6)]
const SHIRTS := [Color(0.85, 0.85, 0.82), Color(0.3, 0.4, 0.6), Color(0.6, 0.25, 0.22), Color(0.25, 0.25, 0.27), Color(0.55, 0.6, 0.45), Color(0.9, 0.8, 0.55)]
const TROUSERS := [Color(0.18, 0.2, 0.28), Color(0.25, 0.23, 0.2), Color(0.4, 0.38, 0.33), Color(0.12, 0.12, 0.13)]
const ABAYA := [Color(0.08, 0.08, 0.09), Color(0.12, 0.12, 0.16), Color(0.2, 0.15, 0.13), Color(0.28, 0.22, 0.3)]
const HIJAB := [Color(0.08, 0.08, 0.09), Color(0.75, 0.35, 0.4), Color(0.3, 0.45, 0.65), Color(0.85, 0.8, 0.7), Color(0.45, 0.55, 0.4), Color(0.6, 0.3, 0.5), Color(0.9, 0.9, 0.88)]
const DOG_COATS := [Color(0.76, 0.6, 0.4), Color(0.68, 0.5, 0.32), Color(0.45, 0.32, 0.22), Color(0.12, 0.1, 0.09), Color(0.85, 0.78, 0.66), Color(0.58, 0.46, 0.36)]
const CAT_COATS := [Color(0.85, 0.55, 0.25), Color(0.5, 0.45, 0.4), Color(0.1, 0.1, 0.1), Color(0.92, 0.9, 0.86), Color(0.62, 0.5, 0.38), Color(0.4, 0.4, 0.42)]


func _ready() -> void:
	_rng.seed = 5150
	_index()
	_load_custom()
	_build_barks()
	for i in PEOPLE:
		_people.append(_make_person())
	for i in DOGS:
		_dogs.append(_make_animal("dogs"))
	for i in CATS:
		_cats.append(_make_animal("cats"))


# --- Where to put them -----------------------------------------------------------------------

func _index() -> void:
	for ri in roads.size():
		var pts: Array = roads[ri]["p"]
		for i in range(1, pts.size()):
			var a := Vector2(pts[i - 1][0], pts[i - 1][1])
			var b := Vector2(pts[i][0], pts[i][1])
			var k := _cell((a + b) * 0.5)
			if not _segs.has(k):
				_segs[k] = []
			_segs[k].append([a, b, ri])


func _cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / CELL), floori(p.y / CELL))


func _player_xz() -> Vector2:
	return Vector2(player.global_position.x, player.global_position.z)


## A random road segment somewhere in the ring around the player: [a, b, road index] or [].
func _random_seg() -> Array:
	var pp := _player_xz()
	var near := START_NEAR if not _filled else SPAWN_NEAR
	for attempt in 20:
		var ang := _rng.randf() * TAU
		var p := pp + Vector2(cos(ang), sin(ang)) * sqrt(_rng.randf_range(near * near, SPAWN_FAR * SPAWN_FAR))
		var k := _cell(p)
		if not _segs.has(k):
			continue
		var opts: Array = _segs[k]
		return opts[_rng.randi() % opts.size()]
	return []


## How far from the centreline someone walks: the pavement on the main roads, the very edge of
## the carriageway on side streets (no pavement there).
func _walk_off(ri: int) -> float:
	var w: float = roads[ri]["w"]
	return w * 0.5 + 1.3 if w >= 8.5 else w * 0.5 - 0.3


# --- People ----------------------------------------------------------------------------------

func _make_person() -> Dictionary:
	var node := Node3D.new()
	node.visible = false
	add_child(node)
	var p := {"node": node, "road": -1, "a": Vector2.ZERO, "b": Vector2.ZERO, "t": 0.0, "dir": 1, "side": 1.0,
			"speed": 0.0, "walk": 1.3, "pause": 0.0, "dodge": 0.0, "dodge_dir": 0.0, "phase": 0.0,
			"pos": Vector2.ZERO, "yaw": 0.0, "legs": [], "arms": [], "anim": null}
	return p


func _dress(p: Dictionary) -> void:
	var node: Node3D = p.node
	for c in node.get_children():
		c.queue_free()
	p.legs = []
	p.arms = []
	p.anim = null
	if not _custom["people"].is_empty() and _rng.randf() < 0.85:
		p.anim = _instance_custom(node, "people", 1.7)
		return
	var si := _rng.randi() % SKIN.size()
	var skin: Color = SKIN[si]
	var kid := _rng.randf() < 0.12
	var woman := _rng.randf() < 0.45
	var old := not kid and _rng.randf() < 0.15
	var hair: Color = HAIR[3] if old else HAIR[_rng.randi() % 3]
	var body := Node3D.new()
	body.scale = Vector3.ONE * (0.66 if kid else _rng.randf_range(0.94, 1.06))
	node.add_child(body)
	# What they're wearing.
	var robe := false           # galabeya / thobe / abaya: one long garment to the ankles
	var top: Color
	var bottom: Color
	var head := "hair"          # hair, kufi, shemagh, ghutra, imma, hijab
	var head_col := Color.WHITE
	var niqab := false
	var facial := 0             # 0 clean-shaven, 1 mustache, 2 beard
	if woman:
		if _rng.randf() < 0.6:
			robe = true
			top = ABAYA[_rng.randi() % ABAYA.size()]
			niqab = not kid and top.v < 0.15 and _rng.randf() < 0.3
		else:
			top = SHIRTS[_rng.randi() % SHIRTS.size()]
			bottom = ABAYA[_rng.randi() % ABAYA.size()]
		head = "hijab" if not kid or _rng.randf() < 0.4 else "hair"
		head_col = Color(0.06, 0.06, 0.07) if niqab else HIJAB[_rng.randi() % HIJAB.size()]
	else:
		if not kid:
			facial = [0, 1, 1, 2, 2][_rng.randi() % 5]
		var r := _rng.randf()
		if not kid and r < 0.22:
			robe = true                    # Gulf-style thobe and headdress
			top = THOBE
			head = "shemagh" if _rng.randf() < 0.55 else "ghutra"
		elif not kid and r < 0.55:
			robe = true                    # Egyptian galabeya
			top = GALABEYA[_rng.randi() % GALABEYA.size()]
			head = ["hair", "kufi", "imma", "imma"][_rng.randi() % 4] if old or _rng.randf() < 0.5 else "hair"
		else:
			top = SHIRTS[_rng.randi() % SHIRTS.size()]
			bottom = TROUSERS[_rng.randi() % TROUSERS.size()]
			head = "kufi" if _rng.randf() < 0.1 else "hair"
	if robe:
		bottom = top
	var shoe := Color(0.14, 0.11, 0.09) if _rng.randf() < 0.6 else Color(0.42, 0.3, 0.2)
	# Legs, pivoting at the hip: trouser legs, or just the shins showing under a robe.
	for sx in [-1.0, 1.0]:
		var hip := Node3D.new()
		hip.position = Vector3(sx * 0.095, 0.9, 0)
		body.add_child(hip)
		_part(hip, _frustum(Vector2(0.085, 0.09), Vector2(0.055, 0.06), 0.82, 6), Vector3.ZERO, bottom)
		_part(hip, _frustum(Vector2(0.055, 0.12), Vector2(0.055, 0.13), 0.07, 6), Vector3(0, -0.81, -0.05), shoe)
		p.legs.append(hip)
	# Torso: a long flared robe, or a shirt over the hips of the trousers (or a long skirt).
	if robe:
		_part(body, _frustum(Vector2(0.2, 0.12), Vector2(0.27, 0.2), 1.38, 8), Vector3(0, 1.47, 0), top)
	else:
		_part(body, _frustum(Vector2(0.2, 0.12), Vector2(0.16, 0.11), 0.58, 8), Vector3(0, 1.47, 0), top)
		if woman:
			_part(body, _frustum(Vector2(0.16, 0.12), Vector2(0.25, 0.2), 0.86, 8), Vector3(0, 0.92, 0), bottom)
		else:
			_part(body, _frustum(Vector2(0.165, 0.115), Vector2(0.17, 0.115), 0.14, 8), Vector3(0, 0.96, 0), bottom)
	# Arms, pivoting at the shoulder: sleeve and hand.
	for sx in [-1.0, 1.0]:
		var sh := Node3D.new()
		sh.position = Vector3(sx * 0.235, 1.41, 0)
		body.add_child(sh)
		_part(sh, _frustum(Vector2(0.06, 0.06), Vector2(0.048, 0.05), 0.58, 6), Vector3.ZERO, top)
		_part(sh, _ellipsoid(Vector3(0.045, 0.06, 0.035), 6, 4), Vector3(0, -0.62, 0), skin)
		p.arms.append(sh)
	# Neck and head, the face painted on.
	_part(body, _frustum(Vector2(0.05, 0.05), Vector2(0.055, 0.055), 0.1, 6), Vector3(0, 1.55, 0), skin)
	var face := MeshInstance3D.new()
	face.mesh = _ellipsoid(Vector3(0.095, 0.12, 0.108), 10, 7)
	face.material_override = _face_mat(si, facial, woman, HAIR.find(hair), head != "hair" or woman)
	face.position = Vector3(0, 1.65, 0)
	face.visibility_range_end = SEE
	face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(face)
	_part(body, _ellipsoid(Vector3(0.014, 0.024, 0.018), 4, 3), Vector3(0, 1.64, -0.1), Color(skin.r * 0.92, skin.g * 0.9, skin.b * 0.9))   # nose
	match head:
		"hair":
			if woman:      # a girl's hair, down her back
				_part(body, _ellipsoid(Vector3(0.105, 0.11, 0.115), 8, 5), Vector3(0, 1.68, 0.02), hair)
				_part(body, _frustum(Vector2(0.09, 0.05), Vector2(0.1, 0.05), 0.25, 6), Vector3(0, 1.66, 0.07), hair)
			else:
				_part(body, _ellipsoid(Vector3(0.1, 0.085, 0.112), 8, 4), Vector3(0, 1.69, 0.012), hair)
		"kufi":
			_part(body, _frustum(Vector2(0.098, 0.105), Vector2(0.1, 0.107), 0.08, 8), Vector3(0, 1.77, 0.005), Color(0.95, 0.94, 0.9))
		"imma":       # Upper Egyptian turban: white cloth wound round and round
			_part(body, _frustum(Vector2(0.13, 0.135), Vector2(0.125, 0.13), 0.06, 8), Vector3(0, 1.8, 0.005), Color(0.96, 0.95, 0.92))
			_part(body, _frustum(Vector2(0.115, 0.12), Vector2(0.13, 0.135), 0.06, 8), Vector3(0, 1.74, 0.005), Color(0.9, 0.89, 0.86))
			_part(body, _ellipsoid(Vector3(0.1, 0.05, 0.105), 8, 3), Vector3(0, 1.8, 0.005), Color(0.96, 0.95, 0.92))
		"shemagh", "ghutra":
			var cloth := MeshInstance3D.new()
			cloth.mesh = _ellipsoid(Vector3(0.118, 0.1, 0.128), 8, 5)
			cloth.material_override = _shemagh_mat() if head == "shemagh" else _mat(Color(0.96, 0.96, 0.94))
			cloth.position = Vector3(0, 1.69, 0.008)
			cloth.visibility_range_end = SEE
			body.add_child(cloth)
			var drape := MeshInstance3D.new()
			drape.mesh = _frustum(Vector2(0.125, 0.08), Vector2(0.21, 0.1), 0.34, 8)
			drape.material_override = cloth.material_override
			drape.position = Vector3(0, 1.72, 0.07)
			drape.visibility_range_end = SEE
			body.add_child(drape)
			_part(body, _frustum(Vector2(0.112, 0.122), Vector2(0.112, 0.122), 0.03, 8), Vector3(0, 1.755, 0.008), Color(0.04, 0.04, 0.05))  # agal
		"hijab":
			_part(body, _ellipsoid(Vector3(0.118, 0.135, 0.12), 8, 5), Vector3(0, 1.66, 0.032), head_col)
			_part(body, _frustum(Vector2(0.11, 0.1), Vector2(0.23, 0.16), 0.22, 8), Vector3(0, 1.58, 0.015), head_col)
			if niqab:
				_part(body, _ellipsoid(Vector3(0.085, 0.07, 0.03), 6, 3), Vector3(0, 1.6, -0.095), head_col)


## Mesh helpers (cached): a tapered prism hanging down from its top, and a low-poly ellipsoid
## with UVs wrapped round it (u = 0.5 at the front, -Z).
func _frustum(r_top: Vector2, r_bot: Vector2, h: float, sides: int) -> ArrayMesh:
	var key := "f%s%s%.3f%d" % [r_top, r_bot, h, sides]
	if _boxes.has(key):
		return _boxes[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in sides:
		var t0 := TAU * k / sides
		var t1 := TAU * (k + 1) / sides
		var a := Vector3(cos(t0) * r_top.x, 0, sin(t0) * r_top.y)
		var b := Vector3(cos(t1) * r_top.x, 0, sin(t1) * r_top.y)
		var c := Vector3(cos(t1) * r_bot.x, -h, sin(t1) * r_bot.y)
		var d := Vector3(cos(t0) * r_bot.x, -h, sin(t0) * r_bot.y)
		var n := Vector3(cos((t0 + t1) * 0.5), 0.0, sin((t0 + t1) * 0.5))
		for v in [a, c, b, a, d, c]:
			st.set_normal(n)
			st.add_vertex(v)
		for v in [Vector3.ZERO, b, a]:
			st.set_normal(Vector3.UP)
			st.add_vertex(v)
		for v in [Vector3(0, -h, 0), d, c]:
			st.set_normal(Vector3.DOWN)
			st.add_vertex(v)
	var m := st.commit()
	_boxes[key] = m
	return m


func _ellipsoid(r: Vector3, segs: int, rings: int) -> ArrayMesh:
	var key := "e%s%d%d" % [r, segs, rings]
	if _boxes.has(key):
		return _boxes[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pt := func(si: int, ri: int) -> Array:
		var t := TAU * si / segs
		var ph := PI * ri / rings
		var unit := Vector3(-sin(t) * sin(ph), cos(ph), cos(t) * sin(ph))
		return [unit * r, unit, Vector2(float(si) / segs, float(ri) / rings)]
	for ri in rings:
		for si in segs:
			var q: Array = [pt.call(si, ri), pt.call(si + 1, ri), pt.call(si + 1, ri + 1), pt.call(si, ri + 1)]
			for idx in [0, 2, 1, 0, 3, 2]:
				st.set_normal(q[idx][1])
				st.set_uv(q[idx][2])
				st.add_vertex(q[idx][0])
	var m := st.commit()
	_boxes[key] = m
	return m


func _part(parent: Node3D, mesh: Mesh, pos: Vector3, col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat(col)
	mi.position = pos
	mi.visibility_range_end = SEE
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _mat(col: Color) -> Material:
	var ck := col.to_html()
	if not _mats.has(ck):
		_mats[ck] = PS2.material(col)
	return _mats[ck]


## Chunky low-res face, PS2 style: skin, eyes and brows, a mouth, cheek shading, maybe a mustache
## or a beard, and hair round the back and top when the head is bare.
func _face_mat(skin_i: int, facial: int, woman: bool, hair_i: int, covered: bool) -> Material:
	var key := "face%d_%d_%s_%d_%s" % [skin_i, facial, woman, hair_i, covered]
	if _mats.has(key):
		return _mats[key]
	var n := 64
	var skin: Color = SKIN[skin_i]
	var hair: Color = HAIR[maxi(hair_i, 0)]
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(skin)
	# (angle from the front in degrees, height 0 top .. 1 chin) -> pixel
	var put := func(deg: float, v: float, col: Color, w := 1, h := 1) -> void:
		var x := int(n * 0.5 + deg / 360.0 * n)
		var y := int(v * n)
		for dx in w:
			for dy in h:
				img.set_pixel(posmod(x + dx, n), clampi(y + dy, 0, n - 1), col)
	var shade := Color(skin.r * 0.82, skin.g * 0.8, skin.b * 0.8)
	for y in n:
		for x in n:
			var deg := (float(x) / n - 0.5) * 360.0
			var v := float(y) / n
			if absf(deg) > 55.0 and v > 0.35:
				img.set_pixel(x, y, shade)                         # sides of the face, in shade
			if not covered and (v < 0.3 or (absf(deg) > 70.0 and v < 0.62)):
				img.set_pixel(x, y, hair)                          # hair: top and back
	for sgn in [-1.0, 1.0]:
		put.call(sgn * 15.0 - 3.0, 0.41, Color(0.92, 0.9, 0.86), 2, 1)   # eye whites
		put.call(sgn * 15.0 - 1.0, 0.41, Color(0.12, 0.08, 0.06), 1, 1)  # pupils
		put.call(sgn * 15.0 - 4.0, 0.36, hair if not woman else Color(0.1, 0.08, 0.07), 3, 1)   # brows
	put.call(-5.0, 0.62, Color(skin.r * 0.62, skin.g * 0.42, skin.b * 0.38), 3, 1)               # mouth
	if woman:
		put.call(-17.0, 0.52, Color(skin.r * 1.05, skin.g * 0.85, skin.b * 0.82), 2, 1)
		put.call(13.0, 0.52, Color(skin.r * 1.05, skin.g * 0.85, skin.b * 0.82), 2, 1)
	if facial >= 1:
		put.call(-11.0, 0.58, hair, 6, 1)                                   # mustache
	if facial == 2:
		for y in range(int(0.6 * n), int(0.8 * n)):
			for x in range(int(n * 0.5 - 0.085 * n), int(n * 0.5 + 0.085 * n)):
				if not (y == int(0.62 * n) and absf(x - n * 0.5 + 1) < 2):   # leave the mouth
					img.set_pixel(x, y, hair)
		for sgn in [-1.0, 1.0]:
			put.call(sgn * 32.0 - 2.0, 0.42, hair, 3, 12)                    # sideburns into the beard
	var tex := ImageTexture.create_from_image(img)
	var m := PS2.material(Color.WHITE, tex, false, 1.0, 0.5)
	_mats[key] = m
	return m


## Red-and-white checked shemagh cloth.
func _shemagh_mat() -> Material:
	if _mats.has("shemagh"):
		return _mats["shemagh"]
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	for y in 16:
		for x in 16:
			var red := (x / 2 + y / 2) % 2 == 0 or (x % 4 == 0 and y % 4 == 0)
			img.set_pixel(x, y, Color(0.78, 0.12, 0.12) if red else Color(0.95, 0.94, 0.9))
	var m := PS2.material(Color.WHITE, ImageTexture.create_from_image(img), false, 3.0, 0.5)
	_mats["shemagh"] = m
	return m


func _spawn_person(p: Dictionary) -> void:
	var seg := _random_seg()
	if seg.is_empty():
		p.road = -1
		(p.node as Node3D).visible = false
		return
	_dress(p)
	p.road = seg[2]
	p.a = seg[0]
	p.b = seg[1]
	p.t = _rng.randf()
	p.dir = 1 if _rng.randf() < 0.5 else -1
	p.side = 1.0 if _rng.randf() < 0.5 else -1.0
	p.walk = _rng.randf_range(1.0, 1.55)
	p.speed = p.walk
	p.pause = _rng.randf_range(2.0, 12.0) if _rng.randf() < 0.25 else 0.0
	p.dodge = 0.0
	p.phase = _rng.randf() * TAU
	var spot := _person_spot(p)
	if blocked.call(spot) or (_filled and spot.distance_to(_player_xz()) < SPAWN_NEAR * 0.8):
		p.road = -1
		(p.node as Node3D).visible = false
		return
	p.pos = spot
	(p.node as Node3D).visible = true


func _person_spot(p: Dictionary) -> Vector2:
	var a: Vector2 = p.a
	var b: Vector2 = p.b
	var d := (b - a).normalized()
	var off: float = _walk_off(p.road) * p.side + p.dodge
	return a.lerp(b, p.t) + Vector2(-d.y, d.x) * off


func _update_person(p: Dictionary, delta: float, pp: Vector2, pv: Vector2) -> void:
	var a: Vector2 = p.a
	var b: Vector2 = p.b
	var seg_len := maxf(a.distance_to(b), 0.1)
	var d := (b - a) / seg_len
	var right := Vector2(-d.y, d.x)
	# A car coming at us? Step out of its way, arms up.
	var to_me: Vector2 = (p.pos as Vector2) - pp
	var car_speed := pv.length()
	var threat := false
	if car_speed > 3.0 and to_me.length() < 9.0:
		var along := to_me.dot(pv / car_speed)
		var across := absf(to_me.cross(pv / car_speed))
		threat = along > -1.0 and across < 2.4
	if threat:
		if p.dodge_dir == 0.0:
			# Away from the car's line, toward the wall side if we can.
			var side_sign := signf(to_me.dot(right) + 0.001)
			p.dodge_dir = side_sign
		p.dodge = move_toward(p.dodge, p.dodge_dir * 3.0, 9.0 * delta)
	else:
		p.dodge = move_toward(p.dodge, 0.0, 1.0 * delta)
		if absf(p.dodge) < 0.05:
			p.dodge_dir = 0.0
	# Walk along, now and then stopping for a chat.
	if p.pause > 0.0:
		p.pause -= delta
		p.speed = move_toward(p.speed, 0.0, 3.0 * delta)
	else:
		p.speed = move_toward(p.speed, p.walk, 2.0 * delta)
		if _rng.randf() < 0.012 * delta:
			p.pause = _rng.randf_range(3.0, 14.0)
	p.t += p.speed * delta * p.dir / seg_len
	if p.t > 1.0 or p.t < 0.0:
		_next_segment(p)
	var goal := _person_spot(p)
	if blocked.call(goal):
		p.dodge = move_toward(p.dodge, 0.0, 6.0 * delta)
		goal = _person_spot(p)
	p.pos = (p.pos as Vector2).lerp(goal, 1.0 - exp(-10.0 * delta))
	var fwd: Vector2 = d * p.dir
	if threat:
		fwd = -to_me.normalized() if to_me.length() > 0.1 else fwd
	p.yaw = lerp_angle(p.yaw, atan2(-fwd.x, -fwd.y), 1.0 - exp(-6.0 * delta))
	var node: Node3D = p.node
	node.position = Vector3(p.pos.x, 0.05, p.pos.y)
	node.rotation.y = p.yaw
	if (p.pos as Vector2).distance_to(pp) > ANIM_RANGE:
		return
	if p.anim != null:
		(p.anim as AnimationPlayer).speed_scale = clampf(p.speed / 1.3, 0.0, 2.5)
		return
	p.phase += p.speed * delta * 4.2
	var swing := clampf(p.speed / 1.3, 0.0, 1.4) * 0.55
	var legs: Array = p.legs
	var arms: Array = p.arms
	for i in legs.size():
		(legs[i] as Node3D).rotation.x = sin(p.phase + PI * i) * swing
	for i in arms.size():
		var arm: Node3D = arms[i]
		if absf(p.dodge) > 0.6:
			arm.rotation.x = lerpf(arm.rotation.x, 2.7, 0.3)          # hands up!
		elif p.pause > 0.0 and i == 1:
			arm.rotation.x = 0.5 + sin(p.phase * 0.3 + p.pause) * 0.4   # talking with his hands
		else:
			arm.rotation.x = -sin(p.phase + PI * i) * swing * 0.8


## Carry on onto the next bit of the same street, or turn round at its end.
func _next_segment(p: Dictionary) -> void:
	var pts: Array = roads[p.road]["p"]
	var a: Vector2 = p.a
	var b: Vector2 = p.b
	var idx := -1
	for i in range(1, pts.size()):
		if Vector2(pts[i - 1][0], pts[i - 1][1]).is_equal_approx(a) and Vector2(pts[i][0], pts[i][1]).is_equal_approx(b):
			idx = i
			break
	if p.t > 1.0:
		if idx >= 1 and idx + 1 < pts.size():
			p.a = b
			p.b = Vector2(pts[idx + 1][0], pts[idx + 1][1])
			p.t = 0.0
		else:
			p.t = 1.0
			p.dir = -1
	else:
		if idx >= 2:
			p.b = a
			p.a = Vector2(pts[idx - 2][0], pts[idx - 2][1])
			p.t = 1.0
		else:
			p.t = 0.0
			p.dir = 1


# --- Dogs and cats ---------------------------------------------------------------------------

func _make_animal(kind: String) -> Dictionary:
	var node := Node3D.new()
	node.visible = false
	add_child(node)
	var bark: AudioStreamPlayer3D = null
	if kind == "dogs":
		bark = AudioStreamPlayer3D.new()
		bark.unit_size = 6.0
		bark.max_distance = 60.0
		bark.volume_db = -4.0
		bark.pitch_scale = _rng.randf_range(0.85, 1.2)
		node.add_child(bark)
	return {"kind": kind, "node": node, "live": false, "pos": Vector2.ZERO, "home": Vector2.ZERO,
			"target": Vector2.ZERO, "yaw": 0.0, "speed": 0.0, "state": "idle", "timer": 0.0,
			"phase": 0.0, "legs": [], "body": null, "tail": null, "bark": bark, "next_bark": 0.0,
			"cool": 0.0, "anim": null, "resting": false}


func _build_animal(a: Dictionary) -> void:
	var node: Node3D = a.node
	for c in node.get_children():
		if c != a.bark:
			c.queue_free()
	a.legs = []
	a.anim = null
	var dog: bool = a.kind == "dogs"
	if not _custom[a.kind].is_empty() and _rng.randf() < 0.85:
		a.anim = _instance_custom(node, a.kind, 0.62 if dog else 0.3)
		a.body = null
		return
	var body := Node3D.new()
	node.add_child(body)
	a.body = body
	if dog:
		var coat: Color = DOG_COATS[_rng.randi() % DOG_COATS.size()]
		var k := _rng.randf_range(0.9, 1.12)
		body.scale = Vector3.ONE * k
		var dark := Color(coat.r * 0.6, coat.g * 0.6, coat.b * 0.6)
		_box(body, Vector3(0.26, 0.26, 0.72), Vector3(0, 0.52, 0), coat)                  # body
		_box(body, Vector3(0.12, 0.16, 0.16), Vector3(0, 0.66, -0.38), coat, Vector3(0.6, 0, 0))   # neck
		_box(body, Vector3(0.2, 0.2, 0.24), Vector3(0, 0.76, -0.48), coat)                 # head
		_box(body, Vector3(0.11, 0.1, 0.16), Vector3(0, 0.72, -0.66), dark)                # muzzle
		_box(body, Vector3(0.06, 0.13, 0.05), Vector3(-0.07, 0.91, -0.44), dark, Vector3(0, 0, -0.2))
		_box(body, Vector3(0.06, 0.13, 0.05), Vector3(0.07, 0.91, -0.44), dark, Vector3(0, 0, 0.2))
		var tail := Node3D.new()
		tail.position = Vector3(0, 0.6, 0.36)
		body.add_child(tail)
		_box(tail, Vector3(0.06, 0.06, 0.34), Vector3(0, 0.08, 0.15), coat, Vector3(-0.6, 0, 0))
		a.tail = tail
		for hip in [Vector3(-0.09, 0.42, -0.26), Vector3(0.09, 0.42, -0.26), Vector3(-0.09, 0.42, 0.28), Vector3(0.09, 0.42, 0.28)]:
			var pv := Node3D.new()
			pv.position = hip
			body.add_child(pv)
			_box(pv, Vector3(0.08, 0.42, 0.09), Vector3(0, -0.2, 0), coat)
			a.legs.append(pv)
	else:
		var coat: Color = CAT_COATS[_rng.randi() % CAT_COATS.size()]
		var dark := Color(coat.r * 0.7, coat.g * 0.7, coat.b * 0.7)
		_box(body, Vector3(0.13, 0.13, 0.36), Vector3(0, 0.22, 0), coat)
		_box(body, Vector3(0.13, 0.12, 0.12), Vector3(0, 0.32, -0.21), coat)
		_box(body, Vector3(0.035, 0.06, 0.03), Vector3(-0.04, 0.4, -0.2), dark)
		_box(body, Vector3(0.035, 0.06, 0.03), Vector3(0.04, 0.4, -0.2), dark)
		var tail := Node3D.new()
		tail.position = Vector3(0, 0.26, 0.17)
		body.add_child(tail)
		_box(tail, Vector3(0.03, 0.03, 0.3), Vector3(0, 0.1, 0.12), dark, Vector3(-0.9, 0, 0))
		a.tail = tail
		for hip in [Vector3(-0.045, 0.16, -0.13), Vector3(0.045, 0.16, -0.13), Vector3(-0.045, 0.16, 0.13), Vector3(0.045, 0.16, 0.13)]:
			var pv := Node3D.new()
			pv.position = hip
			body.add_child(pv)
			_box(pv, Vector3(0.04, 0.16, 0.04), Vector3(0, -0.08, 0), coat)
			a.legs.append(pv)


func _spawn_animal(a: Dictionary) -> void:
	var seg := _random_seg()
	a.live = false
	(a.node as Node3D).visible = false
	if seg.is_empty():
		return
	var ri: int = seg[2]
	var w: float = roads[ri]["w"]
	var ab: Vector2 = (seg[1] as Vector2) - (seg[0] as Vector2)
	var d := ab.normalized()
	var side := 1.0 if _rng.randf() < 0.5 else -1.0
	# Cats keep to the walls; dogs lie about anywhere along the edge of the road.
	var off := w * 0.5 + (2.0 if a.kind == "cats" else _rng.randf_range(-0.5, 1.8))
	var p: Vector2 = (seg[0] as Vector2).lerp(seg[1], _rng.randf()) + Vector2(-d.y, d.x) * side * off
	if blocked.call(p) or (_filled and p.distance_to(_player_xz()) < SPAWN_NEAR * 0.8):
		return
	_build_animal(a)
	a.pos = p
	a.home = p
	a.target = p
	a.yaw = _rng.randf() * TAU
	a.speed = 0.0
	a.cool = 0.0
	a.resting = _rng.randf() < (0.35 if a.kind == "dogs" else 0.55)
	a.state = "rest" if a.resting else "idle"
	a.timer = _rng.randf_range(3.0, 15.0)
	a.live = true
	(a.node as Node3D).visible = true


func _update_animal(a: Dictionary, delta: float, pp: Vector2, pv: Vector2) -> void:
	var dog: bool = a.kind == "dogs"
	var pos: Vector2 = a.pos
	var to_car := pp - pos
	var dist := to_car.length()
	var car_speed := pv.length()
	var want_speed := 0.0
	var heading := Vector2.ZERO
	a.cool = maxf(a.cool - delta, 0.0)
	a.timer -= delta
	# What's happening.
	if dog and a.state != "chase" and a.cool <= 0.0 and car_speed > 4.0 and dist < 28.0 and _rng.randf() < 0.6:
		a.state = "chase"
		a.timer = _rng.randf_range(4.0, 8.0)
	elif not dog and dist < 11.0 and car_speed > 1.5 and a.state != "flee":
		a.state = "flee"
		a.timer = _rng.randf_range(1.5, 3.0)
		var away := -to_car.normalized()
		a.target = pos + away.rotated(_rng.randf_range(-0.7, 0.7)) * 9.0
	elif dog and a.state != "chase" and dist < 5.0 and car_speed > 2.0:
		a.state = "flee"
		a.timer = 1.2
		a.target = pos - to_car.normalized() * 6.0
	match a.state:
		"chase":
			# Run alongside the car (just off its flank), barking.
			var side := Vector2(-pv.y, pv.x).normalized() if car_speed > 0.5 else Vector2.RIGHT
			if side.dot(pos - pp) < 0.0:
				side = -side
			var spot := pp + side * 2.6 - (pv.normalized() if car_speed > 0.5 else Vector2.ZERO) * 1.5
			heading = (spot - pos).normalized()
			want_speed = minf(9.5, maxf(spot.distance_to(pos) * 2.0, 3.0))
			a.next_bark -= delta
			if a.next_bark <= 0.0 and a.bark != null and not _barks.is_empty():
				var player_3d: AudioStreamPlayer3D = a.bark
				player_3d.stream = _barks[_rng.randi() % _barks.size()]
				player_3d.play()
				a.next_bark = _rng.randf_range(0.35, 0.9)
			if a.timer <= 0.0 or pos.distance_to(a.home) > 70.0:
				a.state = "home"
				a.cool = _rng.randf_range(8.0, 20.0)
		"flee":
			heading = ((a.target as Vector2) - pos).normalized()
			want_speed = 7.5 if dog else 5.5
			if a.timer <= 0.0 or pos.distance_to(a.target) < 0.8:
				a.state = "idle"
				a.home = pos
				a.timer = _rng.randf_range(2.0, 6.0)
		"home":
			heading = ((a.home as Vector2) - pos).normalized()
			want_speed = 2.2
			if pos.distance_to(a.home) < 2.0:
				a.state = "idle"
				a.timer = _rng.randf_range(3.0, 10.0)
		"walk":
			heading = ((a.target as Vector2) - pos).normalized()
			want_speed = 1.2 if dog else 0.6
			if pos.distance_to(a.target) < 0.6 or a.timer <= 0.0:
				a.state = "idle"
				a.timer = _rng.randf_range(3.0, 12.0)
		"rest":
			if a.timer <= 0.0:
				a.state = "idle"
				a.timer = 2.0
		_:    # idle: stand about, then wander a bit, or lie down
			if a.timer <= 0.0:
				var r := _rng.randf()
				if r < 0.25:
					a.state = "rest"
					a.timer = _rng.randf_range(10.0, 30.0)
				else:
					a.state = "walk"
					var ang := _rng.randf() * TAU
					a.target = (a.home as Vector2) + Vector2(cos(ang), sin(ang)) * _rng.randf_range(1.0, 7.0)
					a.timer = 12.0
	a.speed = move_toward(a.speed, want_speed, (14.0 if want_speed > a.speed else 6.0) * delta)
	if heading != Vector2.ZERO:
		a.yaw = rotate_toward(a.yaw, atan2(-heading.x, -heading.y), delta * 7.0)
	var step: Vector2 = Vector2(-sin(a.yaw), -cos(a.yaw)) * a.speed * delta
	var next: Vector2 = pos + step
	if not blocked.call(next):
		pos = next
	elif a.state == "walk" or a.state == "flee":
		a.state = "idle"
		a.timer = 1.0
	a.pos = pos
	var node: Node3D = a.node
	node.position = Vector3(pos.x, 0.05, pos.y)
	node.rotation.y = a.yaw
	if dist > ANIM_RANGE:
		return
	if a.anim != null:
		(a.anim as AnimationPlayer).speed_scale = clampf(a.speed / 1.5, 0.0, 4.0)
		return
	# Poses: lying down (dogs) / sitting (cats) at rest; leg swing when moving.
	var body: Node3D = a.body
	var resting: bool = a.state == "rest" or (a.state == "idle" and not dog)
	if dog:
		body.position.y = lerpf(body.position.y, -0.3 if resting else 0.0, 0.2)
	else:
		body.rotation.x = lerpf(body.rotation.x, 0.55 if resting else 0.0, 0.2)
		body.position.y = lerpf(body.position.y, -0.05 if resting else 0.0, 0.2)
	a.phase += a.speed * delta * (5.0 if dog else 9.0)
	var swing := clampf(a.speed / 2.0, 0.0, 1.0) * 0.7
	var legs: Array = a.legs
	for i in legs.size():
		var leg: Node3D = legs[i]
		if resting:
			leg.rotation.x = lerpf(leg.rotation.x, -1.45 if i < 2 else 1.45, 0.2) if dog else 0.0
		else:
			leg.rotation.x = sin(a.phase + (PI if i == 1 or i == 2 else 0.0)) * swing
	var tail: Node3D = a.tail
	tail.rotation.y = sin(Time.get_ticks_msec() * 0.012) * (0.6 if a.state == "chase" else 0.25)


# --- Frame -----------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if player == null:
		return
	var pp := _player_xz()
	var v3: Vector3 = player.linear_velocity if player is RigidBody3D else Vector3.ZERO
	var pv := Vector2(v3.x, v3.z)
	for p in _people:
		if p.road < 0:
			_spawn_person(p)
			continue
		_update_person(p, delta, pp, pv)
		if (p.pos as Vector2).distance_to(pp) > DROP:
			_spawn_person(p)
	for group in [_dogs, _cats]:
		for a in group:
			if not a.live:
				_spawn_animal(a)
				continue
			_update_animal(a, delta, pp, pv)
			if (a.pos as Vector2).distance_to(pp) > DROP and a.state != "chase":
				_spawn_animal(a)
	_filled = true


# --- Building blocks -------------------------------------------------------------------------

func _box(parent: Node3D, size: Vector3, pos: Vector3, col: Color, rot := Vector3.ZERO) -> MeshInstance3D:
	var key := "%.3f,%.3f,%.3f" % [size.x, size.y, size.z]
	if not _boxes.has(key):
		var b := BoxMesh.new()
		b.size = size
		_boxes[key] = b
	var ck := col.to_html()
	if not _mats.has(ck):
		_mats[ck] = PS2.material(col)
	var mi := MeshInstance3D.new()
	mi.mesh = _boxes[key]
	mi.material_override = _mats[ck]
	mi.position = pos
	mi.rotation = rot
	mi.visibility_range_end = SEE
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


## Your own models, if any: every .glb (or .gltf / .tscn) in the folder.
func _load_custom() -> void:
	for kind in _custom.keys():
		var dir := DirAccess.open(MODEL_DIR + kind)
		if dir == null:
			continue
		for f in dir.get_files():
			var file := f.trim_suffix(".remap").trim_suffix(".import")
			if file.get_extension() in ["glb", "gltf", "tscn"] and not _custom[kind].has(MODEL_DIR + kind + "/" + file):
				var res = load(MODEL_DIR + kind + "/" + file)
				if res is PackedScene:
					_custom[kind].append(res)


## Puts one of the dropped-in models under `parent`, scaled to `height` m, feet on the ground;
## returns its AnimationPlayer (looping its walk) or null.
func _instance_custom(parent: Node3D, kind: String, height: float) -> AnimationPlayer:
	var scenes: Array = _custom[kind]
	var inst: Node3D = (scenes[_rng.randi() % scenes.size()] as PackedScene).instantiate()
	parent.add_child(inst)
	var box := AABB()
	var first := true
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = mi
		m.visibility_range_end = SEE
		var gb: AABB = inst.global_transform.affine_inverse() * m.global_transform * m.get_aabb()
		box = gb if first else box.merge(gb)
		first = false
	if not first and box.size.y > 0.001:
		var k := height / box.size.y
		inst.scale = Vector3.ONE * k
		inst.position = Vector3(-box.get_center().x * k, -box.position.y * k, -box.get_center().z * k)
	var players := inst.find_children("*", "AnimationPlayer", true, false)
	if players.is_empty():
		return null
	var ap: AnimationPlayer = players[0]
	var names := ap.get_animation_list()
	if names.is_empty():
		return null
	var pick: String = names[0]
	for n in names:
		var low := String(n).to_lower()
		if low.contains("walk") or low.contains("run"):
			pick = n
			break
	ap.get_animation(pick).loop_mode = Animation.LOOP_LINEAR
	ap.play(pick)
	return ap


## A few short barks: a falling, growly tone with a breathy edge, each a little different.
func _build_barks() -> void:
	var rate := 22050
	for v in 4:
		var dur := 0.16 + v * 0.03
		var f0 := 520.0 + v * 70.0
		var frames := int(dur * rate)
		var data := PackedByteArray()
		data.resize(frames * 2)
		var ph := 0.0
		var noise := RandomNumberGenerator.new()
		noise.seed = 40 + v
		for i in frames:
			var t := float(i) / rate
			var x := t / dur
			var f := f0 * (1.15 - 0.55 * x)
			ph += f / rate
			var env := minf(t / 0.008, 1.0) * pow(1.0 - x, 1.6)
			var s := sin(ph * TAU) * 0.6 + sin(ph * TAU * 2.0) * 0.3 + sin(ph * TAU * 3.0) * 0.18
			s = tanh(s * 2.2) * 0.8 + noise.randf_range(-1.0, 1.0) * 0.22
			data.encode_s16(i * 2, int(clampf(s * env, -1.0, 1.0) * 0.8 * 32767.0))
		var wav := AudioStreamWAV.new()
		wav.format = AudioStreamWAV.FORMAT_16_BITS
		wav.mix_rate = rate
		wav.data = data
		_barks.append(wav)
