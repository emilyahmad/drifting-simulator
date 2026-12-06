## Car bodies.
##
## PLAYER: the two cars you can drive, from "70 muscle car" (https://sketchfab.com/3d-models/
## 70-muscle-car-31c9bfbf27d14f96aaec46a0d4d99bd4) by Wardster, CC BY 4.0. Both sit in one file,
## side by side; each is pulled out with its own interior, separate wheels and glass.
##
## TRAFFIC: the cars that drive around the city: the procedural white jeep plus the cars from
## "PS2 car pack" (https://skfb.ly/pHUTV) by the soppy prisma models .- , CC BY 4.0
## (http://creativecommons.org/licenses/by/4.0/). Changes: re-scaled, re-centred, re-shaded.
##
## Car space: nose toward -Z, x to the right of the driver, ground at GROUND_Y.
extends RefCounted

const PS2 := preload("res://scripts/ps2.gd")
const PACK_PATH := "res://assets/models/ps2_car_pack.glb"
const MUSCLE_PATH := "res://muscle-car.glb"
const SCALE := 0.14          # pack units -> metres
const GROUND_Y := -0.83      # car-local height of the ground at rest suspension

const CREDIT := "\"70 muscle car\" (sketchfab.com/3d-models/70-muscle-car-31c9bfbf27d14f96aaec46a0d4d99bd4) by Wardster; \"PS2 car pack\" (skfb.ly/pHUTV) by the soppy prisma models .-; \"Realistic Palm Tree 2 Free\" by Next Spring. All CC BY 4.0 (creativecommons.org/licenses/by/4.0). Models re-scaled and re-shaded."

## "body": the muscle car's body node in the file (the rest of its parts are found by position).
const PLAYER := [
	{"name": "YELLOW 70 MUSCLE", "ar": "عضلية صفراء ٧٠", "body": "body"},
	{"name": "WHITE 70 MUSCLE", "ar": "عضلية بيضاء ٧٠", "body": "body_002"},
]

## Traffic bodies: "" = the procedural white jeep, otherwise a mesh name in the PS2 pack.
const TRAFFIC := [
	{"name": "WHITE JEEP", "mesh": ""},
	{"name": "RED WAGON", "mesh": "Object_2"},
	{"name": "NAVY SEDAN", "mesh": "Object_3"},
	{"name": "MAROON SEDAN", "mesh": "Object_4"},
	{"name": "SILVER WAGON", "mesh": "Object_5"},
	{"name": "GREEN HATCH", "mesh": "Object_6"},
	{"name": "BLUE WAGON", "mesh": "Object_7"},
	{"name": "BLUE VAN", "mesh": "Object_8"},
	{"name": "CLASSIC SEDAN", "mesh": "Object_9"},
	{"name": "POLICE CRUISER", "mesh": "Object_10"},
	{"name": "YELLOW TAXI", "mesh": "Object_11"},
	{"name": "RUST BUCKET", "mesh": "Object_12"},
	{"name": "TEAL WRECK", "mesh": "Object_13"},
	{"name": "PURPLE WRECK", "mesh": "Object_14"},
]

static var _meshes := {}
static var _muscle_cache := {}


static func _load_pack() -> void:
	if not _meshes.is_empty():
		return
	var root: Node = load(PACK_PATH).instantiate()
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		_meshes[String(mi.name)] = mi.mesh
	root.free()


# --- Traffic ---------------------------------------------------------------------------

## Returns {"node": Node3D, "size": Vector3 (w, h, l) in metres} for a traffic car, in car space
## (wheels on GROUND_Y, nose toward -Z).
static func build_traffic(index: int) -> Dictionary:
	if TRAFFIC[index]["mesh"] == "":
		return {"node": build_jeep(), "size": Vector3(1.9, 2.25, 4.5)}
	_load_pack()
	var mesh: Mesh = _meshes[TRAFFIC[index]["mesh"]]
	var aabb := mesh.get_aabb()
	# Pack is Z-up: raw (x, y, z) -> car space (x, z, -y).
	var b := Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0)).scaled(Vector3.ONE * SCALE)
	var c := aabb.get_center()
	var bottom_centre := Vector3(c.x, c.y, aabb.position.z)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.transform = Transform3D(b, Vector3(0, GROUND_Y, 0) - b * bottom_centre)
	var src := mesh.surface_get_material(0) as BaseMaterial3D
	mi.material_override = PS2.material(Color.WHITE, src.albedo_texture if src else null, false, 1.0, 0.7)
	return {"node": mi, "size": Vector3(aabb.size.x, aabb.size.z, aabb.size.y) * SCALE}


## Boxy white desert 4x4, after assets/design-references/white-jeep.png, wheels included.
static func build_jeep() -> Node3D:
	var root := Node3D.new()
	var mats := {}
	var part := func(size: Vector3, pos: Vector3, col: Color) -> void:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = size
		mi.mesh = bm
		mi.position = pos
		if not mats.has(col):
			mats[col] = PS2.material(col)
		mi.material_override = mats[col]
		root.add_child(mi)
	var cyl := func(radius: float, length: float, pos: Vector3, col: Color, rot: Vector3, segments: int) -> void:
		var mi := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = radius
		cm.bottom_radius = radius
		cm.height = length
		cm.radial_segments = segments
		cm.rings = 1
		mi.mesh = cm
		mi.position = pos
		mi.rotation = rot
		if not mats.has(col):
			mats[col] = PS2.material(col)
		mi.material_override = mats[col]
		root.add_child(mi)
	var paint := Color(0.96, 0.96, 0.95)
	var glass := Color(0.07, 0.09, 0.12)
	var dark := Color(0.08, 0.08, 0.09)
	var chrome := Color(0.72, 0.73, 0.75)
	part.call(Vector3(1.9, 0.86, 4.4), Vector3(0, 0.3, -0.1), paint)            # main body
	part.call(Vector3(1.84, 0.64, 3.05), Vector3(0, 1.05, 0.65), paint)         # cabin (wagon roof)
	part.call(Vector3(1.76, 0.05, 2.9), Vector3(0, 1.39, 0.65), Color(0.85, 0.84, 0.8))
	part.call(Vector3(1.62, 0.48, 0.06), Vector3(0, 1.05, -0.86), glass)        # windshield
	part.call(Vector3(1.4, 0.4, 0.04), Vector3(0, 1.07, 2.19), glass)           # rear window
	for z in [-0.35, 0.65, 1.65]:
		part.call(Vector3(1.87, 0.42, 0.82), Vector3(0, 1.07, z), glass)        # side windows
	part.call(Vector3(1.86, 0.06, 1.25), Vector3(0, 0.76, -1.55), Color(0.88, 0.87, 0.83))
	part.call(Vector3(0.86, 0.36, 0.06), Vector3(0, 0.45, -2.21), dark)         # grille
	for k in 7:
		part.call(Vector3(0.04, 0.34, 0.04), Vector3(-0.36 + k * 0.12, 0.45, -2.24), chrome)
	for s in [-1.0, 1.0]:
		part.call(Vector3(0.34, 0.32, 0.05), Vector3(s * 0.64, 0.46, -2.22), chrome)
		cyl.call(0.12, 0.04, Vector3(s * 0.64, 0.46, -2.25), Color(1.0, 0.96, 0.8), Vector3(PI * 0.5, 0, 0), 8)
		part.call(Vector3(0.12, 0.12, 0.05), Vector3(s * 0.88, 0.62, -2.21), Color(1.0, 0.55, 0.1))
		part.call(Vector3(0.1, 0.34, 0.05), Vector3(s * 0.86, 0.55, 2.21), Color(0.85, 0.08, 0.05))
		part.call(Vector3(0.1, 0.12, 0.16), Vector3(s * 1.0, 0.98, -0.72), dark)
		part.call(Vector3(0.12, 0.06, 1.7), Vector3(s * 0.98, -0.1, -0.05), dark)
		for wz in [-1.38, 1.28]:
			part.call(Vector3(0.1, 0.12, 1.05), Vector3(s * 0.97, 0.36, wz), Color(0.8, 0.79, 0.76))
			cyl.call(0.42, 0.32, Vector3(s * 0.86, -0.41, wz), dark, Vector3(0, 0, PI * 0.5), 10)
			cyl.call(0.24, 0.34, Vector3(s * 0.86, -0.41, wz), Color(0.9, 0.9, 0.88), Vector3(0, 0, PI * 0.5), 6)
	part.call(Vector3(2.0, 0.2, 0.22), Vector3(0, 0.0, -2.28), chrome)          # bumpers
	part.call(Vector3(2.0, 0.2, 0.2), Vector3(0, 0.0, 2.26), chrome)
	cyl.call(0.4, 0.26, Vector3(0, 0.55, 2.34), dark, Vector3(PI * 0.5, 0, 0), 10)   # spare wheel
	cyl.call(0.22, 0.28, Vector3(0, 0.55, 2.34), paint, Vector3(PI * 0.5, 0, 0), 6)
	return root


# --- Player muscle cars -------------------------------------------------------------------

## Builds a drivable muscle car. Returns:
##   body: Node3D, every exterior and interior part except the ones below (car space)
##   glass: Array[MeshInstance3D] under body (dark from outside; hidden from inside)
##   wheels: 4 x {"mesh": Mesh, "xform": Transform3D hub-relative, "hub": Vector3}  (FL, FR, RL, RR)
##   wheel_radius: float
##   steering: {"mesh": Mesh, "xform": Transform3D car space, "material": Material}
##   seats: Array[MeshInstance3D] of the front seats (kept out of the rear-view mirror)
##   panes: glass panes for the cockpit dust layer: [{name, center, yaw, pitch, size}]
##   anchors: {eye, wheel_centre, wheel_tilt, mirror, dash_face, floor_y}
##   size: Vector3 (w, h, l)
static func build_player(index: int) -> Dictionary:
	var scene: Node3D = load(MUSCLE_PATH).instantiate()
	var parts := _muscle_parts(scene, PLAYER[index]["body"])
	var mats := {}
	var out := {"glass": [], "wheels": [], "seats": [], "panes": []}
	var body := Node3D.new()
	var glass_mat := PS2.material(Color(0.07, 0.09, 0.12))
	var lo := Vector3.INF
	var hi := -Vector3.INF
	var wheel_slots := {"frontWheel_Left": 0, "frontWheel_Right": 1, "rearWheel_Left": 2, "rearWheel_Right": 3}
	var wheels := [null, null, null, null]
	for p in parts:
		var mi: MeshInstance3D = p["mi"]
		var xf: Transform3D = p["xform"]
		var base: String = p["base"]
		var aabb := xf * mi.mesh.get_aabb()
		var src: Material = p["src"]
		if base == "steeringwheel":
			out["steering"] = {"mesh": mi.mesh, "xform": xf, "material": _ps2_mat(src, mats)}
			continue
		if wheel_slots.has(base):
			var hub := aabb.get_center()
			wheels[wheel_slots[base]] = {"mesh": mi.mesh, "xform": Transform3D(Basis(), -hub) * xf,
					"hub": hub, "material": _ps2_mat(src, mats)}
			out["wheel_radius"] = aabb.size.y * 0.5
			continue
		var node := MeshInstance3D.new()
		node.mesh = mi.mesh
		node.transform = xf
		if src is BaseMaterial3D and (src as BaseMaterial3D).transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			node.material_override = glass_mat
			out["glass"].append(node)
			out["panes"].append_array(_panes_for(base, aabb))
		else:
			node.material_override = _ps2_mat(src, mats)
		if base.begins_with("frontSeats"):
			out["seats"].append(node)
		body.add_child(node)
		lo = lo.min(aabb.position)
		hi = hi.max(aabb.end)
		if base == "instrumentCustler":
			out["dash"] = aabb
		# The passenger seat is posed the same in both cars (the white car's driver seat is
		# folded forward in the file), so the driver's seat is found by mirroring it.
		if base == "frontSeats_Right":
			out["seat"] = AABB(Vector3(-aabb.end.x, aabb.position.y, aabb.position.z), aabb.size)
		if base == "windShielf":
			out["windshield"] = aabb
		if base == "interiorCapsule":
			out["cabin"] = aabb
	scene.free()
	out["body"] = body
	out["wheels"] = wheels
	out["size"] = hi - lo
	# Driver's eye: over the left front seat (mirrored from the right one), a hand's width ahead of the backrest, head height.
	var seat: AABB = out["seat"]
	var dash: AABB = out["dash"]
	var ws: AABB = out["windshield"]
	var sw: Transform3D = out["steering"]["xform"]
	var sw_aabb: AABB = sw * (out["steering"]["mesh"] as Mesh).get_aabb()
	# The rim is the driver-side end of the wheel mesh (its column runs forward into the dash).
	var rim_centre := Vector3(sw_aabb.get_center().x, sw_aabb.end.y - 0.14, sw_aabb.end.z - 0.05)
	out["anchors"] = {
		"eye": Vector3(seat.get_center().x, seat.end.y + 0.1, seat.end.z - 0.1),
		"wheel_centre": rim_centre,
		"wheel_tilt": deg_to_rad(-20.0),
		"mirror": Vector3(0, ws.end.y - 0.09, ws.end.z - 0.06),
		"dash_face": Vector3(dash.get_center().x, dash.position.y, dash.end.z),
		"floor_y": out["cabin"].position.y,
	}
	return out


## The meshes of one of the two cars in the file, each with its transform into car space.
## The cars are told apart by position: a part belongs to the car whose body it sits closest to.
static func _muscle_parts(scene: Node3D, body_name: String) -> Array:
	var all := []
	var bodies := {}
	for mi in scene.find_children("*", "MeshInstance3D", true, false):
		var holder: Node = mi.get_parent()
		var name := String(holder.name)
		if name.begins_with("Plano") or name.begins_with("materials3") or name.begins_with("carMainCustomCollider"):
			continue        # showroom floor, swatches and the physics proxy
		var g := _to_root(mi, scene)
		all.append({"mi": mi, "global": g, "name": name})
		if name == "body" or name == "body_002":
			bodies[name] = g
	# Car space: the yellow car's frame (nose +Z in the file), turned to face -Z, with the axle
	# midpoint at the origin and the tyres on GROUND_Y.
	# Sort the parts between the two cars. The white car is posed with its doors open, so some
	# of its door parts stray nearer the yellow car: where two parts on one side share a name,
	# the one nearer that car's centre is the real one.
	var sides := [{}, {}]      # [yellow, white]: base name -> {mi, global, d}
	for p in all:
		var g: Transform3D = p["global"]
		var c: Vector3 = g * (p["mi"] as MeshInstance3D).mesh.get_aabb().get_center()
		var dy := c.distance_to(bodies["body"].origin)
		var dw := c.distance_to(bodies["body_002"].origin)
		var side: Dictionary = sides[0 if dy < dw else 1]
		var base := _base_name(p["name"])
		var d := minf(dy, dw)
		if side.has(base) and side[base]["d"] <= d:
			continue
		side[base] = {"mi": p["mi"], "global": g, "d": d}
	# Both cars are built on the yellow car's layout, everything closed up. The white car keeps
	# its own mesh where it is the same shape; a part posed open in its mesh (door trims, the
	# door window, the tipped-forward seat) is the yellow car's part in the white car's paint.
	var yellow: Dictionary = sides[0]
	var white: Dictionary = sides[1]
	var parts := []
	for base in yellow:
		var y: Dictionary = yellow[base]
		var ymesh: Mesh = (y["mi"] as MeshInstance3D).mesh
		var part := {"mi": y["mi"], "base": base, "xform": y["global"], "src": ymesh.surface_get_material(0)}
		if body_name != "body" and white.has(base):
			var wmesh: Mesh = (white[base]["mi"] as MeshInstance3D).mesh
			part["src"] = wmesh.surface_get_material(0)
			var ya := ymesh.get_aabb()
			var wa := wmesh.get_aabb()
			var tol := 0.01 * ya.size.length()
			if (ya.size - wa.size).length() < tol and (ya.position - wa.position).length() < tol:
				part["mi"] = white[base]["mi"]
		parts.append(part)
	# Axle midpoint and ground from the wheels.
	var zs := []
	var ground := INF
	for p in parts:
		if p["base"].ends_with("Wheel_Left") or p["base"].ends_with("Wheel_Right"):
			var a: AABB = (p["xform"] as Transform3D) * (p["mi"] as MeshInstance3D).mesh.get_aabb()
			zs.append(a.get_center().z)
			ground = minf(ground, a.position.y)
	var mid: float = (zs.min() + zs.max()) * 0.5
	var to_car := Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO) * Transform3D(Basis(), Vector3(0, GROUND_Y - ground, -mid))
	for p in parts:
		p["xform"] = to_car * (p["xform"] as Transform3D)
	return parts


## Node name without the copy suffix ("door_Left_002" -> "door_Left", "skirt_001" -> "skirt").
static func _base_name(n: String) -> String:
	var i := n.rfind("_")
	if i > 0 and n.substr(i + 1).is_valid_int():
		return n.substr(0, i)
	return n


static func _to_root(n: Node3D, root: Node3D) -> Transform3D:
	var xf := n.transform
	var up := n.get_parent()
	while up != root and up is Node3D:
		xf = (up as Node3D).transform * xf
		up = up.get_parent()
	return xf


static func _ps2_mat(src: Material, cache: Dictionary) -> Material:
	if cache.has(src):
		return cache[src]
	var tex: Texture2D = (src as BaseMaterial3D).albedo_texture if src is BaseMaterial3D else null
	var col: Color = (src as BaseMaterial3D).albedo_color if src is BaseMaterial3D else Color.WHITE
	var m := PS2.material(col if tex == null else Color.WHITE, PS2.shrink(tex, 512) if tex else null, false, 1.0, 0.4)
	cache[src] = m
	return m


## Cockpit dust panes for a window, from its car-space bounds. The windshield and rear window
## are raked (pitched), the side windows upright.
static func _panes_for(base: String, a: AABB) -> Array:
	var c := a.get_center()
	match base:
		"windShielf":
			# Bottom edge forward (-Z), top edge back toward the driver: tip the pane's top to +Z.
			return [{"name": "front", "center": c, "yaw": 0.0, "pitch": atan2(a.size.z, a.size.y),
					"size": Vector2(a.size.x, Vector2(a.size.y, a.size.z).length())}]
		"rearWindow":
			return [{"name": "rear", "center": c, "yaw": PI, "pitch": atan2(a.size.z, a.size.y),
					"size": Vector2(a.size.x, Vector2(a.size.y, a.size.z).length())}]
		"doorWindow_Left", "doorWindow_Right":
			return [{"name": "side", "center": c, "yaw": signf(c.x) * PI * 0.5, "pitch": 0.0,
					"size": Vector2(a.size.z, a.size.y)}]
		"lateralWindow":
			# One mesh for both rear quarter windows.
			var out := []
			for sx in [-1.0, 1.0]:
				out.append({"name": "side", "center": Vector3(sx * (a.size.x * 0.5 - 0.04), c.y, c.z),
						"yaw": sx * PI * 0.5, "pitch": 0.0, "size": Vector2(a.size.z, a.size.y)})
			return out
	return []
