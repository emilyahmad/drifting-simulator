## Street life around the player: people walking the pavements (and the edges of the side streets,
## which have none), street dogs and cats.
##   People: PS2-era low-poly Arab men, women and kids - tapered 6-8 sided limbs, shaped heads with
##     chunky hand-painted face textures (eyes, brows, mustaches, beards). Men in white thobes or
##     Egyptian galabeyas, or shirt and trousers; red-and-white shemaghs or white ghutras under a
##     black agal, white kufis, the white turban of Upper Egypt. Women in black abayas (some with a
##     niqab) or long skirts, in hijabs of every colour. They walk their street, stop for a chat,
##     wander across the road through the traffic (which brakes for them), and when any car comes
##     at them they flinch, sprint clear leaning into it, arms pumping, then turn and glare (or
##     shake a fist) before walking back.
##   Dogs: lean baladi street dogs in tans, browns and black, each with its own bark; some sleep,
##     some roam, they trot across the road, and they love chasing your car, barking all the way.
##   Cats: tabby, ginger, black, white; they sit by the walls, meow, wander, and from a car they
##     jump, maybe hiss, and bolt low and fast, tail up.
##   They keep to the town: most spawn on streets lined with buildings, on the built-up side,
##     turn back where the buildings give out to open desert, and some step over to stand by a
##     shopfront or doorway for a while.
##   Figures have knees, elbows, sloping shoulders and a head that turns to look about; faces
##     are painted at 256x128 (eye sockets, irises, lids, lips, stubble, beards, age lines) and
##     clothes have folds, pin-stripes and checks.
## Anything in a car's path - yours or the traffic's - gets out of it: a startled hop, then a
## gallop (animals) or a sprint (people) off to the side.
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
const NEAR := 45.0             # small details (hands, feet, noses, ears) only drawn this close
const ANIM_RANGE := 70.0       # legs only swing this close (no one can tell further out)
const CELL := 32.0
const THREAT_CELL := 40.0      # cars binned this coarse: a 3x3 block covers any threat horizon
const MODEL_DIR := "res://assets/models/street_life/"

var player: Node3D
var traffic: Node            # city_traffic: its cars to dodge, and it brakes for people crossing
var roads: Array = []
var blocked := func(_p: Vector2) -> bool: return false   # the map's building test

var _segs := {}                # cell -> [[a, b, road index], ...]
var _people: Array[Dictionary] = []
var _dogs: Array[Dictionary] = []
var _cats: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()
var _mats := {}
var _boxes := {}
var _sfx := {}                 # "bark0".."bark2" (+ "_2" double), "meow0".., "hiss": AudioStreamWAV
var _sfx_task := -1
var _filled := false
var _built := {}               # segment -> how built-up each side is (see _frontage)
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
	_sfx_task = WorkerThreadPool.add_task(func(): _sounds_ready.call_deferred(_build_sounds()))
	for i in PEOPLE:
		_people.append(_make_person())
	for i in DOGS:
		_dogs.append(_make_animal("dogs"))
	for i in CATS:
		_cats.append(_make_animal("cats"))


# --- Where to put them -----------------------------------------------------------------------

func _exit_tree() -> void:
	if _sfx_task != -1:
		WorkerThreadPool.wait_for_task_completion(_sfx_task)
		_sfx_task = -1


func _sounds_ready(d: Dictionary) -> void:
	_sfx = d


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
## `town` (0..1) is how strongly it has to be lined with buildings: people want streets with
## shops and flats along them, the cats like walls, the dogs go anywhere.
func _random_seg(town := 0.0) -> Array:
	var pp := _player_xz()
	var near := START_NEAR if not _filled else SPAWN_NEAR
	for attempt in 30:
		var ang := _rng.randf() * TAU
		var p := pp + Vector2(cos(ang), sin(ang)) * sqrt(_rng.randf_range(near * near, SPAWN_FAR * SPAWN_FAR))
		var k := _cell(p)
		if not _segs.has(k):
			continue
		var opts: Array = _segs[k]
		var seg: Array = opts[_rng.randi() % opts.size()]
		if town > 0.0:
			var f := _frontage(seg)
			var built := maxf(f.x, f.y)
			# Open desert road: hardly anyone. Built-up both sides: everyone's welcome.
			var keep := lerpf(1.0, clampf(0.02 + built * 2.5, 0.0, 1.0), town)
			if _rng.randf() > keep:
				continue
		return seg
	return []


## How built-up each side of a street segment is, 0 (open desert) .. 1 (a solid street wall):
## the share of spots just back from the kerb with a building on them. x is the side
## `_person_spot` calls +1, y the -1 side. Worked out once per segment.
func _frontage(seg: Array) -> Vector2:
	var a: Vector2 = seg[0]
	var b: Vector2 = seg[1]
	var key := Vector4(a.x, a.y, b.x, b.y)
	if _built.has(key):
		return _built[key]
	var d := (b - a).normalized()
	var n := Vector2(-d.y, d.x)
	var hw: float = roads[seg[2]]["w"] * 0.5
	var steps := clampi(int(a.distance_to(b) / 7.0), 1, 8)
	var f := Vector2.ZERO
	for i in steps:
		var c := a.lerp(b, (i + 0.5) / steps)
		for off in [3.5, 7.0, 12.0, 18.0]:
			if blocked.call(c + n * (hw + off)):
				f.x += 1.0
			if blocked.call(c - n * (hw + off)):
				f.y += 1.0
	f /= steps * 2.0          # two hits of four back from the kerb already counts as fully built
	f = f.clamp(Vector2.ZERO, Vector2.ONE)
	_built[key] = f
	return f


## Which side of the segment to walk: the one with the buildings on it, mostly.
func _pick_side(seg: Array) -> float:
	var f := _frontage(seg)
	if f.x + f.y < 0.01:
		return 1.0 if _rng.randf() < 0.5 else -1.0
	return 1.0 if _rng.randf() < (f.x + 0.05) / (f.x + f.y + 0.1) else -1.0


## Somewhere to stand by the buildings on our side: just off a wall or shopfront, found by
## stepping out from the kerb. Vector2.INF if there's no wall within reach.
func _wall_spot(p: Dictionary) -> Vector2:
	var a: Vector2 = p.a
	var b: Vector2 = p.b
	var d := (b - a).normalized()
	var n := Vector2(-d.y, d.x) * float(p.side)
	var base: Vector2 = a.lerp(b, clampf(p.t, 0.0, 1.0)) + d * p.dir * _rng.randf_range(0.0, 3.0)
	var hw: float = roads[p.road]["w"] * 0.5
	var s := hw + 0.5
	while s < hw + 16.0:
		if blocked.call(base + n * s):
			var spot: Vector2 = base + n * maxf(s - _rng.randf_range(0.9, 1.6), hw + 0.6)
			return Vector2.INF if blocked.call(spot) else spot
		s += 1.0
	return Vector2.INF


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
			"pos": Vector2.ZERO, "yaw": 0.0, "legs": [], "arms": [], "anim": null,
			"state": "path", "goal": Vector2.ZERO, "timer": 0.0, "startle": 0.0, "look": Vector2.ZERO,
			"run": 5.0, "body": null, "man": true, "old": false, "knees": [], "elbows": [], "head": null,
			"look_off": randf() * TAU, "long": false}
	return p


func _dress(p: Dictionary) -> void:
	var node: Node3D = p.node
	for c in node.get_children():
		c.queue_free()
	p.legs = []
	p.arms = []
	p.anim = null
	p.body = null
	p.knees = []
	p.elbows = []
	p.head = null
	if not _custom["people"].is_empty() and _rng.randf() < 0.85:
		p.anim = _instance_custom(node, "people", 1.7)
		p.run = _rng.randf_range(4.3, 5.6)
		return
	var si := _rng.randi() % SKIN.size()
	var skin: Color = SKIN[si]
	var kid := _rng.randf() < 0.12
	var woman := _rng.randf() < 0.45
	var old := not kid and _rng.randf() < 0.15
	var hi := 3 if old else _rng.randi() % 3
	var hair: Color = HAIR[hi]
	var body := Node3D.new()
	# Everyone a bit different: height, and how broad or slight they're built.
	var tall := 0.66 if kid else (_rng.randf_range(0.92, 1.02) if woman else _rng.randf_range(0.95, 1.07))
	body.scale = Vector3.ONE * tall
	var g := 0.95 if kid else snappedf(_rng.randf_range(0.9, 1.16) + (0.06 if old else 0.0), 0.04)
	node.add_child(body)
	p.body = body
	p.man = not woman
	p.old = old
	p.run = 3.0 if old else (4.2 if kid else _rng.randf_range(4.4, 5.8))
	# What they're wearing.
	var robe := false           # galabeya / thobe / abaya: one long garment to the ankles
	p.long = false
	var top: Color
	var bottom: Color
	var head := "hair"          # hair, kufi, shemagh, ghutra, imma, hijab
	var head_col := Color.WHITE
	var niqab := false
	var facial := 0             # 0 clean-shaven, 1 mustache, 2 beard, 3 stubble
	var top_tex := "cloth"      # cloth, stripe, check
	var short_sleeves := false
	var tucked := false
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
			facial = [0, 1, 1, 2, 2, 3, 3][_rng.randi() % 7]
		var r := _rng.randf()
		if not kid and r < 0.22:
			robe = true                    # Gulf-style thobe and headdress
			top = THOBE
			head = "shemagh" if _rng.randf() < 0.55 else "ghutra"
		elif not kid and r < 0.55:
			robe = true                    # Egyptian galabeya, plain or pin-striped
			top = GALABEYA[_rng.randi() % GALABEYA.size()]
			top_tex = "stripe" if _rng.randf() < 0.3 else "cloth"
			head = ["hair", "kufi", "imma", "imma"][_rng.randi() % 4] if old or _rng.randf() < 0.5 else "hair"
		else:
			top = SHIRTS[_rng.randi() % SHIRTS.size()]
			bottom = TROUSERS[_rng.randi() % TROUSERS.size()]
			head = "kufi" if _rng.randf() < 0.1 else "hair"
			top_tex = ["cloth", "cloth", "cloth", "stripe", "check"][_rng.randi() % 5]
			short_sleeves = _rng.randf() < 0.4
			tucked = not kid and _rng.randf() < 0.5
	top = _vary(top, 0.04)
	p.long = robe or woman      # robe or a long skirt: shorter steps
	if robe:
		bottom = top
	else:
		bottom = _vary(bottom, 0.04)
	var low_tex := top_tex if robe else "cloth"
	var shoe := Color(0.14, 0.11, 0.09) if _rng.randf() < 0.6 else Color(0.42, 0.3, 0.2)
	var shade_skin := Color(skin.r * 0.9, skin.g * 0.86, skin.b * 0.85)
	# Legs, pivoting at the hip, bending at the knee: thigh, shin, a foot pointing forward.
	# Under a robe only the shins and feet ever show.
	var hip_x := 0.1 if woman else 0.092
	p.knees = []
	for sx in [-1.0, 1.0]:
		var hip := Node3D.new()
		hip.position = Vector3(sx * hip_x * g, 0.93, 0)
		body.add_child(hip)
		_part(hip, _frustum(Vector2(0.085, 0.09) * g, Vector2(0.06, 0.066), 0.47, 7), Vector3.ZERO, bottom, low_tex)
		var knee := Node3D.new()
		knee.position = Vector3(0, -0.46, 0)
		hip.add_child(knee)
		_part(knee, _frustum(Vector2(0.06, 0.064), Vector2(0.042, 0.046), 0.42, 7), Vector3.ZERO, bottom, low_tex)
		_part(knee, _ellipsoid(Vector3(0.05, 0.036, 0.118), 6, 4), Vector3(0, -0.43, -0.05), shoe, "", NEAR)
		p.legs.append(hip)
		p.knees.append(knee)
	# Torso: hips, a waist, a chest broader at the shoulders, rounded off at the shoulders.
	var chest_w := (0.18 if woman else 0.2) * g
	var waist := Vector2(0.15, 0.105) * g
	var hips := Vector2(0.175 if woman else 0.16, 0.115) * g
	_part(body, _frustum(Vector2(0.11, 0.085) * g, Vector2(chest_w, 0.11 * g), 0.09, 10), Vector3(0, 1.53, 0), top, top_tex)   # sloping shoulders, the collar
	_part(body, _frustum(Vector2(chest_w, 0.11 * g), waist * 1.08, 0.17, 10), Vector3(0, 1.44, 0), top, top_tex)
	if woman and not robe:
		_part(body, _ellipsoid(Vector3(0.14 * g, 0.075, 0.12 * g), 8, 4), Vector3(0, 1.3, -0.012), top, "weave", NEAR)
	if robe:
		var hem := Vector2(0.27, 0.22) if woman else Vector2(0.25, 0.2)
		_part(body, _frustum(waist * 1.08, hem * g, 1.22, 10), Vector3(0, 1.27, 0), top, top_tex + "_hem")
	else:
		var shirt_end := 1.02 if tucked else 0.94
		_part(body, _frustum(waist * 1.08, (hips + Vector2(0.008, 0.008)) if not tucked else waist * 1.04, 1.27 - shirt_end, 10), Vector3(0, 1.27, 0), top, top_tex)
		if woman:      # long skirt to the ankles
			_part(body, _frustum(waist * 1.03, Vector2(0.26, 0.21) * g, 1.0, 10), Vector3(0, 1.06, 0), bottom, "cloth_hem")
		else:
			_part(body, _frustum(waist * 1.03, hips, 0.15, 10), Vector3(0, 1.06, 0), bottom, "cloth")
			if tucked:
				_part(body, _frustum(waist * 1.06, waist * 1.06, 0.035, 10), Vector3(0, 1.045, 0), Color(0.16, 0.11, 0.08), "", NEAR)
	# Arms, pivoting at the shoulder, bending at the elbow: sleeve, forearm, hand.
	p.elbows = []
	var sh_x := chest_w + 0.015
	for sx in [-1.0, 1.0]:
		_part(body, _ellipsoid(Vector3(0.064, 0.055, 0.064), 6, 4), Vector3(sx * (sh_x - 0.025), 1.415, 0), top, "weave", NEAR)
		var sh := Node3D.new()
		sh.position = Vector3(sx * sh_x, 1.425, 0)
		sh.rotation.z = sx * 0.06              # arms hang a little out from the body
		body.add_child(sh)
		_part(sh, _frustum(Vector2(0.058, 0.06), Vector2(0.046, 0.048), 0.3, 7), Vector3.ZERO, top, top_tex)
		var elbow := Node3D.new()
		elbow.position = Vector3(0, -0.29, 0)
		sh.add_child(elbow)
		if robe:           # loose robe sleeves, widening to the wrist
			_part(elbow, _frustum(Vector2(0.05, 0.05), Vector2(0.062, 0.058), 0.25, 7), Vector3.ZERO, top, top_tex)
		else:
			_part(elbow, _frustum(Vector2(0.046, 0.047), Vector2(0.036, 0.034), 0.25, 7), Vector3.ZERO, skin if short_sleeves else top, "" if short_sleeves else top_tex)
		_part(elbow, _ellipsoid(Vector3(0.038, 0.075, 0.022), 6, 4), Vector3(0, -0.31, -0.005), shade_skin, "", NEAR)
		p.arms.append(sh)
		p.elbows.append(elbow)
	# Neck, and the head on top of it (its own node, so it can turn and look about).
	_part(body, _frustum(Vector2(0.05, 0.048), Vector2(0.058, 0.055), 0.13, 7), Vector3(0, 1.6, 0.005), shade_skin)
	var hd := Node3D.new()
	hd.position = Vector3(0, 1.56, 0)
	if kid:
		hd.scale = Vector3.ONE * 1.18      # kids: bigger heads for their size
	body.add_child(hd)
	p.head = hd
	var bald := old and not woman and head == "hair" and _rng.randf() < 0.5
	var face := MeshInstance3D.new()
	face.mesh = _ellipsoid(Vector3(0.088, 0.118, 0.104), 14, 9)
	face.material_override = _face_mat(si, facial, woman, hi, head != "hair" or (woman and head == "hijab"), old, bald)
	face.position = Vector3(0, 0.09, 0)
	face.visibility_range_end = SEE
	face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	hd.add_child(face)
	# A nose that stands out from the face, and ears unless something's over them.
	_part(hd, _frustum(Vector2(0.007, 0.006), Vector2(0.017, 0.017), 0.048, 4), Vector3(0, 0.128, -0.1), skin, "", NEAR)
	if head in ["hair", "kufi", "imma"] and not woman:
		for sx in [-1.0, 1.0]:
			_part(hd, _ellipsoid(Vector3(0.013, 0.03, 0.02), 5, 3), Vector3(sx * 0.087, 0.085, 0.012), shade_skin, "", NEAR)
	var hair_k := _rng.randf_range(1.0, 1.07)
	match head:
		"hair":
			if woman:      # a girl's hair, tied back down her back
				_part(hd, _ellipsoid(Vector3(0.096, 0.1, 0.11) * hair_k, 8, 5), Vector3(0, 0.12, 0.012), hair)
				_part(hd, _frustum(Vector2(0.075, 0.045), Vector2(0.05, 0.035), 0.24, 6), Vector3(0, 0.08, 0.085), hair, "", NEAR)
			elif not bald:
				_part(hd, _ellipsoid(Vector3(0.093, 0.078, 0.106) * hair_k, 10, 5), Vector3(0, 0.13, 0.01), hair)
		"kufi":
			_part(hd, _frustum(Vector2(0.092, 0.1), Vector2(0.094, 0.102), 0.075, 10), Vector3(0, 0.228, 0.008), Color(0.95, 0.94, 0.9), "cloth")
		"imma":       # Upper Egyptian turban: white cloth wound round and round
			_part(hd, _frustum(Vector2(0.122, 0.128), Vector2(0.118, 0.124), 0.06, 10), Vector3(0, 0.27, 0.008), Color(0.96, 0.95, 0.92), "cloth")
			_part(hd, _frustum(Vector2(0.108, 0.114), Vector2(0.122, 0.128), 0.06, 10), Vector3(0, 0.21, 0.008), Color(0.9, 0.89, 0.86), "cloth")
			_part(hd, _ellipsoid(Vector3(0.095, 0.05, 0.1), 8, 3), Vector3(0, 0.27, 0.008), Color(0.96, 0.95, 0.92))
		"shemagh", "ghutra":
			var cloth := MeshInstance3D.new()
			cloth.mesh = _ellipsoid(Vector3(0.11, 0.1, 0.122), 10, 5)
			cloth.material_override = _shemagh_mat() if head == "shemagh" else _mat(Color(0.96, 0.96, 0.94), "weave")
			cloth.position = Vector3(0, 0.15, 0.028)    # set back: the face shows under it
			cloth.visibility_range_end = SEE
			hd.add_child(cloth)
			var drape := MeshInstance3D.new()
			drape.mesh = _frustum(Vector2(0.118, 0.08), Vector2(0.2, 0.1), 0.34, 10)
			drape.material_override = cloth.material_override
			drape.position = Vector3(0, 0.18, 0.075)
			drape.visibility_range_end = SEE
			hd.add_child(drape)
			_part(hd, _frustum(Vector2(0.105, 0.116), Vector2(0.105, 0.116), 0.03, 10), Vector3(0, 0.215, 0.02), Color(0.04, 0.04, 0.05))  # agal
		"hijab":
			_part(hd, _ellipsoid(Vector3(0.11, 0.13, 0.115), 10, 6), Vector3(0, 0.1, 0.03), head_col, "weave")
			_part(hd, _frustum(Vector2(0.1, 0.095), Vector2(0.22, 0.155), 0.22, 10), Vector3(0, 0.02, 0.015), head_col, "cloth")
			if niqab:
				_part(hd, _ellipsoid(Vector3(0.08, 0.068, 0.03), 8, 3), Vector3(0, 0.04, -0.092), head_col)


## A colour nudged a little lighter or darker and warmer or cooler, so no two people match.
## (In steps, so they still share a handful of materials.)
func _vary(c: Color, amount: float) -> Color:
	var k := 1.0 + snappedf(_rng.randf_range(-amount, amount), amount * 0.5)
	var warm := snappedf(_rng.randf_range(-amount, amount), amount * 0.5) * 0.5
	return Color(clampf(c.r * k + warm, 0.0, 1.0), clampf(c.g * k, 0.0, 1.0), clampf(c.b * k - warm, 0.0, 1.0))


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
		var n0 := Vector3(cos(t0), 0.0, sin(t0))
		var n1 := Vector3(cos(t1), 0.0, sin(t1))
		var u0 := float(k) / sides
		var u1 := float(k + 1) / sides
		# Smooth normals round the sides (rounded limbs, not facets), u round, v down.
		for q in [[a, n0, Vector2(u0, 0)], [c, n1, Vector2(u1, 1)], [b, n1, Vector2(u1, 0)],
				[a, n0, Vector2(u0, 0)], [d, n0, Vector2(u0, 1)], [c, n1, Vector2(u1, 1)]]:
			st.set_normal(q[1])
			st.set_uv(q[2])
			st.add_vertex(q[0])
		for v in [Vector3.ZERO, b, a]:
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(0.5, 0.02))
			st.add_vertex(v)
		for v in [Vector3(0, -h, 0), d, c]:
			st.set_normal(Vector3.DOWN)
			st.set_uv(Vector2(0.5, 0.98))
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


func _part(parent: Node3D, mesh: Mesh, pos: Vector3, col: Color, tex := "", far := SEE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat(col, tex)
	mi.position = pos
	mi.visibility_range_end = far
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


## A flat colour, or that colour woven into one of the cloth textures (`_cloth_tex`).
func _mat(col: Color, tex := "") -> Material:
	var ck := col.to_html() + tex
	if not _mats.has(ck):
		_mats[ck] = PS2.material(col) if tex == "" else PS2.material(col, _cloth_tex(tex), false, 1.0, 0.5)
	return _mats[ck]


## Greyscale cloth, multiplied by the garment's colour: soft vertical folds and creases, a
## slub in the weave, and on long robes and skirts ("..._hem") a darker dusty hem. "stripe"
## adds thin pin-stripes, "check" a plaid, "weave" is just the slub (for rounded parts).
func _cloth_tex(kind: String) -> Texture2D:
	var key := "tex_" + kind
	if _mats.has(key):
		return _mats[key]
	var n := 32
	var r := RandomNumberGenerator.new()
	r.seed = hash(kind)
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var folds := []
	if not kind.begins_with("weave"):
		for i in 5:
			folds.append([r.randf() * n, r.randf_range(1.5, 3.5), r.randf_range(0.05, 0.11)])
	for y in n:
		for x in n:
			var v := 1.0 - r.randf() * 0.05 - (0.03 if not kind.begins_with("weave") else 0.0)
			for f in folds:
				var dx := absf(x - f[0])
				dx = minf(dx, n - dx)
				v -= f[2] * maxf(0.0, 1.0 - dx / f[1]) * (0.6 + 0.4 * float(y) / n)
			if kind.ends_with("_hem") and y >= n - 2:
				v *= 0.85                                        # hem: dusty, in shadow
			match kind.trim_suffix("_hem"):
				"stripe":
					if x % 6 == 0:
						v *= 0.6
				"check":
					if x % 8 < 2 or y % 8 < 2:
						v *= 0.72
					if x % 8 < 2 and y % 8 < 2:
						v *= 0.8
			img.set_pixel(x, y, Color(v, v, v))
	var t := ImageTexture.create_from_image(img)
	_mats[key] = t
	return t


## The face, painted onto the head (u goes round it, 0.5 at the front; v from the crown 0 to
## under the chin 1): skin shaded down the sides and under the jaw, eye sockets, whites, dark
## irises and a lash line, brows, a nose with its bridge and nostrils, two-tone lips, warm
## cheeks; then whatever they've got: stubble, a mustache, a full beard, crow's feet and a
## lined brow with age, and the hair round the top and back when the head's bare.
func _face_mat(skin_i: int, facial: int, woman: bool, hair_i: int, covered: bool, old := false, bald := false) -> Material:
	var key := "face%d_%d_%s_%d_%s_%s_%s" % [skin_i, facial, woman, hair_i, covered, old, bald]
	if _mats.has(key):
		return _mats[key]
	var r := RandomNumberGenerator.new()
	r.seed = hash(key)
	var skin: Color = SKIN[skin_i]
	var hair: Color = HAIR[maxi(hair_i, 0)]
	var img := Image.create(256, 128, false, Image.FORMAT_RGBA8)
	img.fill(skin)
	var dark := Color(skin.r * 0.55, skin.g * 0.42, skin.b * 0.36)
	var shadow := Color(skin.r * 0.62, skin.g * 0.5, skin.b * 0.46)
	var light := Color(minf(skin.r * 1.18, 1.0), minf(skin.g * 1.16, 1.0), minf(skin.b * 1.14, 1.0))
	var lips := Color(skin.r * 0.86, skin.g * 0.56, skin.b * 0.52)
	# Modelling: sides of the face, temples, under the jaw and chin, lit brow and cheekbones.
	for x in 256:
		var deg := absf((x / 256.0 - 0.5) * 360.0)
		if deg > 42.0:
			_face_area(img, x, x + 1, 0.3, 1.0, Color(shadow, clampf((deg - 42.0) / 70.0, 0.0, 0.45)))
		var jaw := 0.74 - 0.12 * clampf(deg / 50.0, 0.0, 1.0)
		_face_area(img, x, x + 1, jaw, 1.0, Color(shadow, 0.3))
	_face_area(img, _fx(-30), _fx(30), 0.86, 1.0, Color(shadow, 0.35))
	_face_oval(img, 0, 0.29, 26, 0.07, Color(light, 0.25))
	for sg in [-1.0, 1.0]:
		_face_oval(img, sg * 27, 0.5, 9, 0.045, Color(light, 0.22))                 # cheekbones
		_face_oval(img, sg * 22, 0.56, 9, 0.05, Color(skin.r, skin.g * 0.78, skin.b * 0.75, 0.3 if woman else 0.18))
		_face_oval(img, sg * 16, 0.42, 11, 0.05, Color(dark, 0.32))                # eye sockets
	# Facial hair goes under the mouth and eyes.
	if facial == 3:                                                              # a few days' stubble
		_face_beard(img, Color(hair, 0.32), 0.56, 52, r)
	elif facial == 2:                                                            # full beard
		_face_beard(img, hair, 0.55, 54, r)
		for sg in [-1.0, 1.0]:
			_face_area(img, _fx(sg * 48 - (6 if sg > 0 else 0)), _fx(sg * 48 + (0 if sg > 0 else 6)), 0.38, 0.62, hair)
	# Eyes: whites, iris, pupil glint-free (it's a PS2), a lash line over them, lower lid.
	var iris := Color(0.2, 0.12, 0.06) if r.randf() < 0.85 else Color(0.36, 0.28, 0.14)
	for sg in [-1.0, 1.0]:
		var ex: float = sg * 16.0
		_face_oval(img, ex, 0.435, 6.5, 0.022, Color(0.86, 0.83, 0.78))
		_face_oval(img, ex + 0.3, 0.435, 2.6, 0.024, iris)
		_face_area(img, _fx(ex - 0.6), _fx(ex + 0.9), 0.43, 0.442, Color(0.04, 0.03, 0.03))
		var lash := Color(0.07, 0.05, 0.05) if woman else Color(dark, 0.9)
		_face_area(img, _fx(ex - 7 - (2 if woman and sg < 0 else 0)), _fx(ex + 7 + (2 if woman and sg > 0 else 0)), 0.405, 0.42 + (0.008 if woman else 0.0), lash)
		_face_area(img, _fx(ex - 5), _fx(ex + 5), 0.455, 0.463, Color(dark, 0.35))
		# Brows, a little arched: thicker on men.
		var brow := Color(0.08, 0.06, 0.05) if woman else hair
		_face_area(img, _fx(ex - 8 * sg), _fx(ex + 1 * sg), 0.36, 0.36 + (0.014 if woman else 0.024), brow)
		_face_area(img, _fx(ex + 1 * sg), _fx(ex + 9 * sg), 0.355, 0.355 + (0.014 if woman else 0.02), brow)
		if old:   # crow's feet and bags under the eyes
			_face_area(img, _fx(ex - 6), _fx(ex + 6), 0.48, 0.488, Color(dark, 0.4))
			_face_area(img, _fx(sg * 26), _fx(sg * 29), 0.42, 0.45, Color(dark, 0.3))
	if old:
		for v in [0.27, 0.3, 0.33]:
			_face_area(img, _fx(-16), _fx(16), v, v + 0.008, Color(dark, 0.3))
		for sg in [-1.0, 1.0]:      # lines from nose to mouth
			_face_area(img, _fx(sg * 10), _fx(sg * 11.5), 0.54, 0.64, Color(dark, 0.35))
	# Nose: lit bridge, shaded side, the shadow under it, nostrils.
	_face_area(img, _fx(-1.5), _fx(1.5), 0.42, 0.53, Color(light, 0.3))
	_face_area(img, _fx(2.5), _fx(5), 0.44, 0.535, Color(shadow, 0.35))
	_face_area(img, _fx(-5), _fx(5), 0.535, 0.552, Color(dark, 0.4))
	for sg in [-1.0, 1.0]:
		_face_oval(img, sg * 3.2, 0.535, 1.4, 0.01, dark)
	# Mouth: upper lip in shade, the line, a fuller lighter lower lip, the dip under it.
	_face_area(img, _fx(-7), _fx(7), 0.6, 0.613, Color(lips.r * 0.85, lips.g * 0.85, lips.b * 0.85))
	_face_area(img, _fx(-8), _fx(8), 0.613, 0.622, Color(dark.r * 0.7, dark.g * 0.7, dark.b * 0.7))
	_face_oval(img, 0, 0.632, 6.5, 0.014, lips)
	_face_area(img, _fx(-4), _fx(4), 0.652, 0.664, Color(shadow, 0.35))
	if facial == 1 or facial == 2:                                               # mustache
		_face_oval(img, 0, 0.585, 10, 0.024, hair)
		for sg in [-1.0, 1.0]:
			_face_area(img, _fx(sg * 9 - (2 if sg > 0 else 0)), _fx(sg * 9 + (0 if sg > 0 else 2)), 0.585, 0.625, hair)
	# Hair, when nothing's covering the head: round the top and the back, down to the ears,
	# strand by strand a shade lighter or darker. Old men's can be just a fringe round the back.
	if not covered:
		for x in 256:
			var deg := absf((x / 256.0 - 0.5) * 360.0)
			var col := hair * (0.82 if x % 3 == 0 else (1.08 if x % 5 == 0 else 1.0))
			col.a = 1.0
			var top := 0.0 if not bald else (0.3 if deg > 70.0 else 1.0)
			var line := 0.25 + 0.04 * pow(clampf(deg / 55.0, 0.0, 1.0), 2.0)       # hairline
			if deg > 55.0:
				line = 0.5 if deg < 95.0 else 0.72                                   # temples/ears, nape
			if woman:
				line = 0.24 + 0.04 * pow(clampf(deg / 50.0, 0.0, 1.0), 2.0) if deg < 50.0 else (0.62 if deg < 85.0 else 0.95)
			if bald and deg <= 70.0:
				continue
			_face_area(img, x, x + 1, top, line, col)
	var m := PS2.material(Color.WHITE, ImageTexture.create_from_image(img), false, 1.0, 0.5)
	_mats[key] = m
	return m


## Face-painting helpers, in degrees round from the front and v down the head.
func _fx(deg: float) -> int:
	return roundi(128.0 + deg / 360.0 * 256.0)


func _face_area(img: Image, x0: int, x1: int, v0: float, v1: float, col: Color) -> void:
	if x1 < x0:
		var t := x0
		x0 = x1
		x1 = t
	var rect := Rect2i(x0, roundi(v0 * 128.0), maxi(x1 - x0, 1), maxi(roundi(v1 * 128.0) - roundi(v0 * 128.0), 1))
	rect = rect.intersection(Rect2i(0, 0, 256, 128))
	if rect.size.x <= 0 or rect.size.y <= 0:
		return
	if col.a >= 0.999:
		img.fill_rect(rect, col)
		return
	var src := Image.create(rect.size.x, rect.size.y, false, Image.FORMAT_RGBA8)
	src.fill(col)
	img.blend_rect(src, Rect2i(Vector2i.ZERO, rect.size), rect.position)


func _face_oval(img: Image, deg: float, v: float, rdeg: float, rv: float, col: Color) -> void:
	var cx := 128.0 + deg / 360.0 * 256.0
	var cy := v * 128.0
	var rx := rdeg / 360.0 * 256.0
	var ry := maxf(rv * 128.0, 0.5)
	for y in range(floori(cy - ry), ceili(cy + ry) + 1):
		var k := 1.0 - pow((y + 0.5 - cy) / ry, 2.0)
		if k <= 0.0:
			continue
		var hw := rx * sqrt(k)
		var x0 := roundi(cx - hw)
		var x1 := roundi(cx + hw)
		if x1 > x0:
			_face_area(img, x0, x1, y / 128.0, (y + 1) / 128.0, col)


## Beard or stubble over the jaw, chin and the lower cheeks, ragged at the top edge.
func _face_beard(img: Image, col: Color, v0: float, width: float, r: RandomNumberGenerator) -> void:
	for x in range(_fx(-width), _fx(width)):
		var deg := absf((x / 256.0 - 0.5) * 360.0)
		var top := v0 - 0.1 * pow(deg / width, 2.0) + r.randf_range(-0.012, 0.012)
		if deg < 12.0:
			top = maxf(top, 0.6 if col.a < 0.999 else 0.64)    # keep the mouth clear
		var c := col
		if col.a >= 0.999:
			c = col * (0.85 if x % 2 == 0 else 1.0)
			c.a = 1.0
		_face_area(img, x, x + 1, top, 0.92, c)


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
	var seg := _random_seg(1.0)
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
	p.side = _pick_side(seg)
	p.walk = _rng.randf_range(1.0, 1.55)
	p.speed = p.walk
	p.pause = _rng.randf_range(2.0, 12.0) if _rng.randf() < 0.25 else 0.0
	p.dodge = 0.0
	p.phase = _rng.randf() * TAU
	p.state = "path"
	p.startle = 0.0
	var spot := _person_spot(p)
	if blocked.call(spot) or (_filled and spot.distance_to(_player_xz()) < SPAWN_NEAR * 0.8):
		p.road = -1
		(p.node as Node3D).visible = false
		return
	p.pos = spot
	# Some are already standing about by the shops and doorways.
	if _rng.randf() < 0.3:
		var wall := _wall_spot(p)
		if wall != Vector2.INF:
			p.pos = wall
			p.goal = wall
			p.state = "loiter"
			p.timer = _rng.randf_range(4.0, 25.0)
			var d := ((p.b as Vector2) - (p.a as Vector2)).normalized()
			p.yaw = atan2(-d.y * p.side, d.x * p.side) + _rng.randf_range(-0.8, 0.8)   # looking out at the street
	(p.node as Node3D).visible = true


func _person_spot(p: Dictionary) -> Vector2:
	var a: Vector2 = p.a
	var b: Vector2 = p.b
	var d := (b - a).normalized()
	var off: float = _walk_off(p.road) * p.side + p.dodge
	return a.lerp(b, p.t) + Vector2(-d.y, d.x) * off


## The car most about to hit pos, if any: one coming at it fast enough that it's within
## `horizon` s along the car's path and less than `half_w` m off its line. [car pos, car velocity]
## or [].
func _threat(pos: Vector2, cars: Dictionary, horizon: float, half_w: float) -> Array:
	var best: Array = []
	var best_along := INF
	var k := Vector2i(floori(pos.x / THREAT_CELL), floori(pos.y / THREAT_CELL))
	var near: Array = []
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var bucket = cars.get(Vector2i(k.x + dx, k.y + dz))
			if bucket != null:
				near.append_array(bucket)
	for cv in near:
		var v: Vector2 = cv[1]
		var spd := v.length()
		if spd < 2.5:
			continue
		var vn := v / spd
		var rel: Vector2 = pos - (cv[0] as Vector2)
		var along := rel.dot(vn)
		if along < -1.5 or along > spd * horizon + 3.0 or along > best_along:
			continue
		if absf(rel.cross(vn)) < half_w:
			best = cv
			best_along = along
	return best


## Somewhere clear of a car's path: off to whichever side of its line we're already on (the other
## if that's a wall), `dist` m out and a little ahead.
func _escape(pos: Vector2, car: Array, dist: float) -> Vector2:
	var v: Vector2 = car[1]
	var vn := v.normalized()
	var perp := Vector2(-vn.y, vn.x)
	var sgn := signf((pos - (car[0] as Vector2)).dot(perp) + 0.001)
	for k in 3:
		var side := sgn if k != 1 else -sgn
		var reach := dist if k < 2 else dist * 0.5
		var g := pos + perp * side * reach + vn * _rng.randf_range(0.0, 1.5)
		if not blocked.call(g) and not blocked.call(pos.lerp(g, 0.5)):
			return g
	return pos + perp * sgn * dist * 0.4


func _update_person(p: Dictionary, delta: float, pp: Vector2, cars: Dictionary) -> void:
	var a: Vector2 = p.a
	var b: Vector2 = p.b
	var seg_len := maxf(a.distance_to(b), 0.1)
	var d := (b - a) / seg_len
	var right := Vector2(-d.y, d.x)
	var pos: Vector2 = p.pos
	var w: float = roads[p.road]["w"]
	# A car about to hit us? Flinch, then run for it.
	if p.state != "flee":
		var car := _threat(pos, cars, 1.6, 2.5)
		if not car.is_empty():
			p.state = "flee"
			p.goal = _escape(pos, car, _rng.randf_range(4.0, 6.0))
			p.look = car[0]
			p.startle = _rng.randf_range(0.12, 0.25)
			p.pause = 0.0
	var fwd: Vector2 = d * p.dir
	var want := 0.0
	match p.state:
		"flee":
			if p.startle > 0.0:
				p.startle -= delta             # frozen for a split second
				want = 0.0
			else:
				want = p.run
			var to: Vector2 = (p.goal as Vector2) - pos
			if to.length() > 0.05:
				fwd = to.normalized()
			if to.length() < 0.4:
				p.state = "shaken"
				p.timer = _rng.randf_range(1.2, 2.6)
		"shaken":
			# Turn and glare at the car that nearly got us (or shake a fist at it).
			want = 0.0
			var lk: Vector2 = (p.look as Vector2) - pos
			if lk.length() > 0.1:
				fwd = lk.normalized()
			p.timer -= delta
			if p.timer <= 0.0:
				_rejoin_path(p)
		"loiter":
			# Walk over to the wall, then stand there: a look in the window, a chat, a wait.
			var to: Vector2 = (p.goal as Vector2) - pos
			if to.length() > 0.25:
				want = p.walk * 0.8
				fwd = to.normalized()
			else:
				want = 0.0
				var d2: Vector2 = d * float(p.side)
				fwd = Vector2(d2.y, -d2.x).rotated(sin(p.phase * 0.07 + p.timer * 0.2) * 0.6)   # facing the street
				p.timer -= delta
				if p.timer <= 0.0:
					_rejoin_path(p)
		"cross", "rejoin":
			want = p.walk * (1.2 if p.state == "cross" else 1.0)
			var to: Vector2 = (p.goal as Vector2) - pos
			if to.length() > 0.05:
				fwd = to.normalized()
			if to.length() < 0.3:
				if p.state == "cross":
					_rejoin_path(p)
				else:
					p.state = "path"
		_:
			# Walk along, now and then stopping for a chat, or crossing over.
			if p.pause > 0.0:
				p.pause -= delta
				want = 0.0
			else:
				want = p.walk
				if _rng.randf() < 0.02 * delta:
					var wall := _wall_spot(p) if _rng.randf() < 0.6 else Vector2.INF
					if wall != Vector2.INF:
						p.state = "loiter"         # over to a shopfront or doorway for a bit
						p.goal = wall
						p.timer = _rng.randf_range(4.0, 18.0)
					else:
						p.pause = _rng.randf_range(3.0, 14.0)
				elif w <= 16.0 and _rng.randf() < 0.035 * delta and pos.distance_to(pp) > 10.0:
					var other: Vector2 = a.lerp(b, clampf(p.t, 0.0, 1.0)) - right * float(p.side) * _walk_off(p.road)
					other += d * p.dir * _rng.randf_range(1.0, 5.0)
					if not blocked.call(other):
						p.state = "cross"
						p.goal = other
	var accel := 16.0 if p.state == "flee" else 3.0
	p.speed = move_toward(p.speed, want, accel * delta)
	if p.state == "path":
		p.t += p.speed * delta * p.dir / seg_len
		if p.t > 1.0 or p.t < 0.0:
			_next_segment(p)
		var goal := _person_spot(p)
		if blocked.call(goal):
			p.dodge = move_toward(p.dodge, 0.0, 6.0 * delta)
			goal = _person_spot(p)
		pos = pos.lerp(goal, 1.0 - exp(-10.0 * delta))
	else:
		var step := fwd * float(p.speed) * delta
		if not blocked.call(pos + step):
			pos += step
		elif p.state == "flee":
			p.state = "shaken"
			p.timer = 1.0
	p.pos = pos
	# Out in the carriageway: let the traffic know.
	if p.state != "path" and traffic != null:
		var lat := absf((pos - a).dot(right))
		if lat < w * 0.5 + 0.3:
			traffic.walkers.append(pos)
	var turn := 12.0 if p.state == "flee" or p.state == "shaken" else 6.0
	p.yaw = lerp_angle(p.yaw, atan2(-fwd.x, -fwd.y), 1.0 - exp(-turn * delta))
	var node: Node3D = p.node
	node.position = Vector3(pos.x, 0.05, pos.y)
	node.rotation.y = p.yaw
	if pos.distance_to(pp) > ANIM_RANGE:
		return
	if p.anim != null:
		(p.anim as AnimationPlayer).speed_scale = clampf(p.speed / 1.3, 0.0, 3.5)
		return
	# Gait: a walk, or a sprint (longer, faster strides, leaning in, arms pumping, bobbing).
	var run_k := clampf((float(p.speed) - 1.8) / 2.5, 0.0, 1.0)
	p.phase += p.speed * delta * lerpf(4.2, 2.9, run_k)
	var swing := clampf(p.speed / 1.3, 0.0, 1.0) * lerpf(0.55, 1.0, run_k)
	var stride := swing * (lerpf(0.6, 0.85, run_k) if p.long else 1.0)
	var body: Node3D = p.body
	var startled: bool = p.state == "flee" and p.startle > 0.0
	if body:
		body.rotation.x = lerpf(body.rotation.x, -0.3 * run_k + (0.12 if startled else 0.0), 1.0 - exp(-10.0 * delta))
		var hop := 0.12 if startled else 0.0
		body.position.y = lerpf(body.position.y, absf(sin(p.phase)) * 0.08 * run_k + hop, 1.0 - exp(-20.0 * delta))
	var legs: Array = p.legs
	var arms: Array = p.arms
	var knees: Array = p.knees
	var elbows: Array = p.elbows
	var moving := clampf(p.speed / 1.3, 0.0, 1.0)
	for i in legs.size():
		var ph: float = p.phase + PI * i
		(legs[i] as Node3D).rotation.x = sin(ph) * stride + 0.2 * run_k
		if i < knees.size():
			# The knee folds as the leg swings through, more so at a run; locked on the plant.
			var fold := maxf(0.0, cos(ph)) * lerpf(0.75, 1.6, run_k) + 0.08 * run_k
			(knees[i] as Node3D).rotation.x = -fold * moving
	if body:
		body.rotation.y = sin(p.phase) * 0.07 * moving            # hips and shoulders twisting
	var now := Time.get_ticks_msec() * 0.001
	# Head: looking about while stood still, eyes on the car that nearly hit them, or just
	# glancing around now and then as they walk.
	if p.head != null:
		var hd: Node3D = p.head
		var look_yaw := 0.0
		var look_down := 0.0
		if p.state == "shaken" or startled:
			look_yaw = 0.0
		elif _standing(p):
			look_yaw = sin(now * 0.35 + p.look_off) * 0.55 + sin(now * 0.9 + p.look_off * 2.0) * 0.15
			look_down = 0.08 + sin(now * 0.5 + p.look_off) * 0.06
		else:
			look_yaw = sin(now * 0.23 + p.look_off) * 0.3 * clampf(sin(now * 0.11 + p.look_off) * 2.0, 0.0, 1.0)
		look_yaw -= (body.rotation.y if body else 0.0)
		hd.rotation.y = lerpf(hd.rotation.y, look_yaw, 1.0 - exp(-4.0 * delta))
		hd.rotation.x = lerpf(hd.rotation.x, look_down - 0.15 * run_k, 1.0 - exp(-4.0 * delta))
	for i in arms.size():
		var arm: Node3D = arms[i]
		var target: float
		if startled:
			target = 2.5                                           # hands up!
		elif p.state == "shaken":
			if i == 1 and p.man:
				target = 2.4 + sin(now * 22.0) * 0.25              # shaking a fist
			elif i == 1:
				target = 1.0                                       # hand to the chest
			else:
				target = 0.1
		elif p.state == "path" and p.pause > 0.0 and i == 1:
			target = 0.5 + sin(p.phase * 0.3 + p.pause) * 0.4      # talking with his hands
		else:
			target = -sin(p.phase + PI * i) * swing * lerpf(0.8, 1.1, run_k) + 0.35 * run_k
		arm.rotation.x = lerpf(arm.rotation.x, target, 1.0 - exp(-18.0 * delta))
		if i < elbows.size():
			# Elbows: soft and a little bent walking, near a right angle sprinting, raised to
			# shake a fist or gesture while talking.
			var bend := 0.15 + 0.3 * moving * (1.0 - run_k) + 1.35 * run_k
			if startled:
				bend = 1.2
			elif p.state == "shaken" and i == 1:
				bend = 1.3 if p.man else 0.9
			elif p.state == "path" and p.pause > 0.0 and i == 1:
				bend = 1.1
			var el: Node3D = elbows[i]
			el.rotation.x = lerpf(el.rotation.x, bend, 1.0 - exp(-14.0 * delta))


## Standing about: paused for a chat, or stood by a wall.
func _standing(p: Dictionary) -> bool:
	return (p.state == "path" and p.pause > 0.0) or (p.state == "loiter" and ((p.goal as Vector2) - (p.pos as Vector2)).length() <= 0.25)


## Back onto the street after crossing or running: the nearest point of the segment, on
## whichever side we ended up, walked to.
func _rejoin_path(p: Dictionary) -> void:
	var a: Vector2 = p.a
	var b: Vector2 = p.b
	var ab := b - a
	var pos: Vector2 = p.pos
	p.t = clampf((pos - a).dot(ab) / maxf(ab.length_squared(), 0.01), 0.0, 1.0)
	var right := Vector2(-ab.y, ab.x).normalized()
	p.side = 1.0 if (pos - a).dot(right) >= 0.0 else -1.0
	p.dodge = 0.0
	p.state = "rejoin"
	p.goal = _person_spot(p)
	if blocked.call(p.goal):
		p.side = -p.side
		p.goal = _person_spot(p)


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
	# Where the buildings stop and the open desert starts, turn back into town.
	var here := _frontage([a, b, p.road])
	var in_town := maxf(here.x, here.y) > 0.1
	if p.t > 1.0:
		var nb := Vector2(pts[idx + 1][0], pts[idx + 1][1]) if idx >= 1 and idx + 1 < pts.size() else Vector2.INF
		if nb != Vector2.INF and not (in_town and _bare([b, nb, p.road], p.side)):
			p.a = b
			p.b = nb
			p.t = 0.0
		else:
			p.t = 1.0
			p.dir = -1
	else:
		var na := Vector2(pts[idx - 2][0], pts[idx - 2][1]) if idx >= 2 else Vector2.INF
		if na != Vector2.INF and not (in_town and _bare([na, a, p.road], p.side)):
			p.b = a
			p.a = na
			p.t = 1.0
		else:
			p.t = 0.0
			p.dir = 1


## No buildings at all along this side of the segment (or the other).
func _bare(seg: Array, side: float) -> bool:
	var f := _frontage(seg)
	return (f.x if side > 0.0 else f.y) < 0.05 and maxf(f.x, f.y) < 0.1


# --- Dogs and cats ---------------------------------------------------------------------------

func _make_animal(kind: String) -> Dictionary:
	var node := Node3D.new()
	node.visible = false
	add_child(node)
	# Its voice: a dog's bark (big, medium or small dog), a cat's meow and hiss.
	var bark := AudioStreamPlayer3D.new()
	bark.unit_size = 6.0 if kind == "dogs" else 3.5
	bark.max_distance = 60.0 if kind == "dogs" else 30.0
	bark.volume_db = -4.0 if kind == "dogs" else -8.0
	bark.pitch_scale = _rng.randf_range(0.93, 1.08)
	node.add_child(bark)
	return {"kind": kind, "node": node, "live": false, "pos": Vector2.ZERO, "home": Vector2.ZERO,
			"target": Vector2.ZERO, "yaw": 0.0, "speed": 0.0, "state": "idle", "timer": 0.0,
			"phase": 0.0, "legs": [], "body": null, "tail": null, "bark": bark, "next_bark": 0.0,
			"cool": 0.0, "anim": null, "resting": false, "voice": _rng.randi() % 3, "hop": 0.0,
			"hop_len": 0.3, "road_dir": Vector2.RIGHT, "road_w": 8.0, "crossing": false}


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
	var seg := _random_seg(0.6 if a.kind == "cats" else 0.0)
	a.live = false
	(a.node as Node3D).visible = false
	if seg.is_empty():
		return
	var ri: int = seg[2]
	var w: float = roads[ri]["w"]
	var ab: Vector2 = (seg[1] as Vector2) - (seg[0] as Vector2)
	var d := ab.normalized()
	var side := _pick_side(seg) if a.kind == "cats" else (1.0 if _rng.randf() < 0.5 else -1.0)
	# Cats keep to the walls; dogs lie about anywhere along the edge of the road.
	var off := w * 0.5 + (2.0 if a.kind == "cats" else _rng.randf_range(-0.5, 1.8))
	var p: Vector2 = (seg[0] as Vector2).lerp(seg[1], _rng.randf()) + Vector2(-d.y, d.x) * side * off
	a.road_dir = d
	a.road_w = w
	a.crossing = false
	a.hop = 0.0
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


func _update_animal(a: Dictionary, delta: float, pp: Vector2, pv: Vector2, cars: Dictionary) -> void:
	var dog: bool = a.kind == "dogs"
	var pos: Vector2 = a.pos
	var to_car := pp - pos
	var dist := to_car.length()
	var car_speed := pv.length()
	var want_speed := 0.0
	var heading := Vector2.ZERO
	a.cool = maxf(a.cool - delta, 0.0)
	a.timer -= delta
	a.hop = maxf(float(a.hop) - delta, 0.0)
	# What's happening. A car about to run it over (any car) beats everything: a startled jump,
	# then a dash off its line. Cats spook from further, and from you even when you're slow.
	var car := _threat(pos, cars, 1.5 if dog else 2.2, 2.8 if dog else 3.4)
	if car.is_empty() and not dog and dist < 7.0 and car_speed > 1.5:
		car = [pp, pv]
	if not car.is_empty() and a.state != "flee" and not (a.state == "chase" and car[0] == pp):
		a.state = "flee"
		a.timer = _rng.randf_range(1.5, 3.0)
		a.crossing = false
		a.target = _escape(pos, car, _rng.randf_range(6.0, 9.0) if dog else _rng.randf_range(7.0, 11.0))
		a.hop_len = 0.22 if dog else 0.3
		a.hop = a.hop_len
		a.speed = 0.0
		if not dog and (car[0] as Vector2).distance_to(pos) < 9.0 and _rng.randf() < 0.5:
			_say(a, "hiss")
	elif dog and a.state != "chase" and a.state != "flee" and a.cool <= 0.0 and car_speed > 4.0 and dist < 28.0 and _rng.randf() < 0.6:
		a.state = "chase"
		a.timer = _rng.randf_range(4.0, 8.0)
	elif not dog and dist < 25.0 and (a.state == "idle" or a.state == "walk") and _rng.randf() < 0.06 * delta:
		_say(a, "meow%d" % (_rng.randi() % 4))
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
			if a.next_bark <= 0.0:
				_say(a, "bark%d%s" % [a.voice, "_2" if _rng.randf() < 0.35 else ""])
				a.next_bark = _rng.randf_range(0.5, 1.2)
			if a.timer <= 0.0 or pos.distance_to(a.home) > 70.0:
				a.state = "home"
				a.cool = _rng.randf_range(8.0, 20.0)
		"flee":
			heading = ((a.target as Vector2) - pos).normalized()
			want_speed = 0.0 if a.hop > 0.0 else (8.5 if dog else 7.0)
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
			want_speed = (1.2 if dog else 0.6) * (1.6 if a.crossing else 1.0)
			if pos.distance_to(a.target) < 0.6 or a.timer <= 0.0:
				if a.crossing:
					a.home = pos
				a.crossing = false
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
					a.timer = 12.0
					var rd: Vector2 = a.road_dir
					var across := Vector2(-rd.y, rd.x)
					if (pos - (a.home as Vector2)).dot(across) < 0.0:
						across = -across
					var over := pos - across * (float(a.road_w) + _rng.randf_range(2.0, 4.0)) + rd * _rng.randf_range(-3.0, 3.0)
					if r < 0.42 and not blocked.call(over) and dist > 15.0:
						a.target = over                  # off across the road
						a.crossing = true
						a.timer = 20.0
					else:
						var ang := _rng.randf() * TAU
						a.target = (a.home as Vector2) + Vector2(cos(ang), sin(ang)) * _rng.randf_range(1.0, 7.0)
	var accel := 30.0 if a.state == "flee" else 14.0
	a.speed = move_toward(a.speed, want_speed, (accel if want_speed > a.speed else 6.0) * delta)
	if heading != Vector2.ZERO:
		# Whips round on the spot when startled; otherwise turns as it goes.
		var rate := 16.0 if a.state == "flee" else 7.0
		a.yaw = rotate_toward(a.yaw, atan2(-heading.x, -heading.y), delta * rate)
	var step: Vector2 = Vector2(-sin(a.yaw), -cos(a.yaw)) * a.speed * delta
	var next: Vector2 = pos + step
	if not blocked.call(next):
		pos = next
	elif a.state == "walk" or a.state == "flee":
		a.state = "idle"
		a.timer = 1.0
	a.pos = pos
	if (a.crossing or a.state == "flee") and dog and traffic != null:
		traffic.walkers.append(pos)
	var node: Node3D = a.node
	var hop_y := 0.0
	if a.hop > 0.0:
		hop_y = sin((1.0 - a.hop / a.hop_len) * PI) * (0.22 if dog else 0.32)
	node.position = Vector3(pos.x, 0.05 + hop_y, pos.y)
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
	# Gait: a walk/trot (diagonal legs together) blending into a gallop (front pair, then back
	# pair, the spine rocking and the body stretching low) at speed.
	var run_k := clampf((float(a.speed) - 2.5) / 3.0, 0.0, 1.0)
	a.phase += a.speed * delta * (lerpf(5.0, 2.3, run_k) if dog else lerpf(9.0, 3.4, run_k))
	var swing := clampf(a.speed / 2.0, 0.0, 1.0) * lerpf(0.7, 1.05, run_k)
	var legs: Array = a.legs
	for i in legs.size():
		var leg: Node3D = legs[i]
		if resting:
			leg.rotation.x = lerpf(leg.rotation.x, -1.45 if i < 2 else 1.45, 0.2) if dog else 0.0
		elif a.hop > 0.0:
			leg.rotation.x = lerpf(leg.rotation.x, 0.5 if i < 2 else -0.5, 0.4)    # legs splayed mid-jump
		else:
			var trot := PI if i == 1 or i == 2 else 0.0
			var gallop := (0.0 if i < 2 else PI * 0.85) + (0.35 if i % 2 == 1 else 0.0)
			leg.rotation.x = sin(a.phase + lerpf(trot, gallop, run_k)) * swing
	if not resting:
		body.rotation.x = sin(a.phase) * 0.14 * run_k
		var crouch := -0.05 if not dog and a.state == "flee" else 0.0
		body.position.y = absf(sin(a.phase)) * 0.06 * run_k + crouch
	var tail: Node3D = a.tail
	var t := Time.get_ticks_msec() * 0.001
	if a.state == "flee":
		# Dogs tuck the tail; cats carry it straight up, bristling.
		tail.rotation.x = lerpf(tail.rotation.x, 0.9 if dog else -0.8, 0.3)
		tail.rotation.y = 0.0
	else:
		tail.rotation.x = lerpf(tail.rotation.x, 0.0, 0.1)
		tail.rotation.y = sin(t * 12.0) * (0.6 if a.state == "chase" else 0.25)


# --- Frame -----------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if player == null:
		return
	var pp := _player_xz()
	var v3: Vector3 = player.linear_velocity if player is RigidBody3D else Vector3.ZERO
	var pv := Vector2(v3.x, v3.z)
	# Every car near enough to matter: the traffic's and yours.
	var list: Array = traffic.cars_near(pp, 90.0) if traffic != null else []
	if pv.length_squared() > 6.0:
		list.append([pp, pv])
	var cars := {}
	for cv in list:
		var ck := Vector2i(floori(cv[0].x / THREAT_CELL), floori(cv[0].y / THREAT_CELL))
		if not cars.has(ck):
			cars[ck] = []
		cars[ck].append(cv)
	if traffic != null:
		traffic.walkers.clear()
	for p in _people:
		if p.road < 0:
			_spawn_person(p)
			continue
		_update_person(p, delta, pp, cars)
		if (p.pos as Vector2).distance_to(pp) > DROP:
			_spawn_person(p)
	for group in [_dogs, _cats]:
		for a in group:
			if not a.live:
				_spawn_animal(a)
				continue
			_update_animal(a, delta, pp, pv, cars)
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
func _say(a: Dictionary, sound: String) -> void:
	var sp: AudioStreamPlayer3D = a.bark
	if sp == null or not _sfx.has(sound) or (sp.playing and sound != "hiss"):
		return
	sp.stream = _sfx[sound]
	sp.play()


## All the animal sounds, synthesised the way a voice works: a buzzy source (the vocal cords: a
## sawtooth at the pitch, plus breath noise) through two resonant band-pass filters (the throat
## and mouth formants), each with its own pitch and formant contour over time.
##   Barks, three dogs: a deep "woof", a mid "ruff" and a small dog's "yap", each also doubled.
##   Meows: a long plaintive "mi-aaa-ow", a short "mrrp?", a kitten's mew, a complaining "maow".
##   Hiss: breathy noise, high-passed.
static func _build_sounds() -> Dictionary:
	var out := {}
	var rng := RandomNumberGenerator.new()
	rng.seed = 909
	# [f0, duration, F1 start/peak/end, F2, roughness]
	var dogs := [
		[170.0, 0.24, Vector3(420, 650, 480), Vector3(1000, 1250, 1050), 0.35],
		[290.0, 0.17, Vector3(600, 850, 650), Vector3(1350, 1650, 1400), 0.45],
		[520.0, 0.11, Vector3(900, 1150, 950), Vector3(2000, 2400, 2100), 0.3],
	]
	for v in dogs.size():
		var d: Array = dogs[v]
		var one := _voice(func(x: float) -> float:
				return float(d[0]) * (0.85 + 0.4 * sin(minf(x * 3.0, 1.0) * PI * 0.5) - 0.35 * x),
			func(x: float) -> Vector2:
				var f1: Vector3 = d[2]
				var f2: Vector3 = d[3]
				var k := minf(x * 3.0, 1.0)
				var e := clampf((x - 0.33) / 0.67, 0.0, 1.0)
				return Vector2(lerpf(lerpf(f1.x, f1.y, k), f1.z, e), lerpf(lerpf(f2.x, f2.y, k), f2.z, e)),
			d[1], d[4], 0.006, 0.55, rng)
		out["bark%d" % v] = _to_wav(one)
		var two := one.duplicate()
		two.append_array(PackedFloat32Array(range(int(0.11 * 22050)).map(func(_i): return 0.0)))
		var second := _voice(func(x: float) -> float:
				return float(d[0]) * 0.92 * (0.85 + 0.4 * sin(minf(x * 3.0, 1.0) * PI * 0.5) - 0.35 * x),
			func(x: float) -> Vector2:
				var f1: Vector3 = d[2]
				var f2: Vector3 = d[3]
				return Vector2(lerpf(f1.y, f1.z, x), lerpf(f2.y, f2.z, x)),
			float(d[1]) * 0.85, d[4], 0.006, 0.55, rng)
		two.append_array(second)
		out["bark%d_2" % v] = _to_wav(two)
	# Cat vowels: "i" (F1 350, F2 2400), "a" (900, 1500), "u/o" (450, 850).
	var meows := [
		[0.75, Vector3(520, 760, 430), [Vector2(350, 2400), Vector2(900, 1550), Vector2(450, 850)]],   # mi-aaa-ow
		[0.28, Vector3(380, 420, 560), [Vector2(500, 1200), Vector2(800, 1500), Vector2(700, 1700)]],  # mrrp?
		[0.45, Vector3(850, 1000, 780), [Vector2(450, 2600), Vector2(1000, 1900), Vector2(600, 1200)]], # kitten
		[0.6, Vector3(430, 560, 380), [Vector2(600, 1600), Vector2(950, 1400), Vector2(500, 900)]],    # maow
	]
	for m in meows.size():
		var e: Array = meows[m]
		var pc: Vector3 = e[1]
		var vow: Array = e[2]
		var buf := _voice(func(x: float) -> float:
				var p := lerpf(pc.x, pc.y, smoothstep(0.0, 0.35, x)) if x < 0.35 else lerpf(pc.y, pc.z, smoothstep(0.35, 1.0, x))
				return p * (1.0 + 0.02 * sin(x * float(e[0]) * TAU * 6.0)),
			func(x: float) -> Vector2:
				if x < 0.4:
					return (vow[0] as Vector2).lerp(vow[1], smoothstep(0.05, 0.4, x))
				return (vow[1] as Vector2).lerp(vow[2], smoothstep(0.45, 1.0, x)),
			e[0], 0.08, 0.04, 0.3, rng)
		out["meow%d" % m] = _to_wav(buf)
	# Hiss.
	var n := int(0.6 * 22050)
	var hs := PackedFloat32Array()
	hs.resize(n)
	var prev := 0.0
	for i in n:
		var x := float(i) / n
		var raw := rng.randf_range(-1.0, 1.0)
		var hp := raw - prev * 0.85
		prev = raw
		hs[i] = hp * 0.45 * minf(x / 0.04, 1.0) * pow(1.0 - x, 1.2)
	out["hiss"] = _to_wav(hs)
	return out


## One voiced sound: pitch(x) and formants(x) over x = 0..1 of `dur` s; `rough` adds breath and
## pitch jitter (a bark is rough, a meow smooth); `attack` s; `breath` is the share of noise.
static func _voice(pitch: Callable, formants: Callable, dur: float, rough: float, attack: float, breath: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var rate := 22050.0
	var n := int(dur * rate)
	var out := PackedFloat32Array()
	out.resize(n)
	# Source: a sawtooth at the pitch (jittered for roughness) plus breath noise.
	var ph := 0.0
	var f := 100.0
	var jitter := 0.0
	for i in n:
		var x := float(i) / n
		if i % 8 == 0:
			if i % 64 == 0:
				jitter = rng.randf_range(-1.0, 1.0) * rough * 0.08
			f = float(pitch.call(x)) * (1.0 + jitter)
		ph = fmod(ph + f / rate, 1.0)
		out[i] = (2.0 * ph - 1.0) * (1.0 - breath * 0.5) + rng.randf_range(-1.0, 1.0) * breath * (0.4 + rough)
	# Formant filtering in a second pass (fixed-step coefficients every 32 samples).
	var res := PackedFloat32Array()
	res.resize(n)
	for k in 2:
		var x1 := 0.0
		var x2 := 0.0
		var y1 := 0.0
		var y2 := 0.0
		var b0 := 0.0
		var a0 := 1.0
		var a1 := 0.0
		var a2 := 0.0
		var q := 4.5 if k == 0 else 6.0
		var gain := 1.0 if k == 0 else 0.6
		for i in n:
			if i % 32 == 0:
				var fmk: Vector2 = formants.call(float(i) / n)
				var w0 := TAU * minf(fmk[k], rate * 0.45) / rate
				var al := sin(w0) / (2.0 * q)
				b0 = al
				a0 = 1.0 + al
				a1 = -2.0 * cos(w0)
				a2 = 1.0 - al
			var xin := out[i]
			var y := (b0 * xin - b0 * x2 - a1 * y1 - a2 * y2) / a0
			x2 = x1
			x1 = xin
			y2 = y1
			y1 = y
			res[i] += y * gain
	# Envelope, a touch of the raw source for buzz, and normalise.
	var peak := 0.001
	for i in n:
		var x := float(i) / n
		var env := minf(x * dur / attack, 1.0) * (1.0 - smoothstep(0.6, 1.0, x))
		res[i] = (res[i] * 2.5 + out[i] * 0.06) * env
		peak = maxf(peak, absf(res[i]))
	for i in n:
		res[i] = tanh(res[i] / peak * 1.3) * 0.8
	return res


static func _to_wav(buf: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(buf.size() * 2)
	for i in buf.size():
		data.encode_s16(i * 2, int(clampf(buf[i], -1.0, 1.0) * 32000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = 22050
	wav.data = data
	return wav
