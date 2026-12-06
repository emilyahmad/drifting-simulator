## Distant Egypt on the horizon: Cairo's skyline (apartment slabs, domed mosques with minarets,
## the Cairo Tower) to the east and north, limestone desert escarpment to the west and south.
## Follows the car at 90% so the ring creeps closer as you drive towards it.
extends Node3D

const PS2 := preload("res://scripts/ps2.gd")

var follow: Node3D
var _mats := {}
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 1912
	_escarpment()
	_city()
	_cairo_tower(deg_to_rad(-25.0), 1500.0)


func _process(_d: float) -> void:
	if follow:
		position = Vector3(follow.global_position.x * 0.9, 0.0, follow.global_position.z * 0.9)


func _polar(angle: float, dist: float) -> Vector3:
	return Vector3(cos(angle) * dist, 0.0, sin(angle) * dist)


## Flat-topped limestone ridges, low and broad, with a few stepped mesas.
func _escarpment() -> void:
	var col := Color(0.72, 0.55, 0.38)
	var a := deg_to_rad(95.0)
	while a < deg_to_rad(330.0):
		var d := _rng.randf_range(1750.0, 2050.0)
		var w := _rng.randf_range(260.0, 520.0)
		var h := _rng.randf_range(35.0, 85.0)
		var p := _polar(a, d)
		var ridge := _box(Vector3(w, h, 90.0), p + Vector3(0, h * 0.5 - 4.0, 0), col.lerp(Color(0.85, 0.68, 0.48), _rng.randf()))
		ridge.rotation.y = -a + PI * 0.5
		if _rng.randf() < 0.5:
			var step := _box(Vector3(w * 0.5, h * 0.6, 70.0), p + Vector3(0, h + h * 0.3 - 4.0, 0), col)
			step.rotation.y = ridge.rotation.y
		a += w / d


## The city side: slabs and mosques around an arc from south-east round to north-west.
func _city() -> void:
	var a := deg_to_rad(-120.0)
	while a < deg_to_rad(95.0):
		var d := _rng.randf_range(1350.0, 1950.0)
		var p := _polar(a, d)
		var roll := _rng.randf()
		if roll < 0.12:
			_mosque(p)
			a += 70.0 / d
		else:
			var w := _rng.randf_range(35.0, 70.0)
			var h := _rng.randf_range(35.0, 120.0) if roll > 0.85 else _rng.randf_range(20.0, 55.0)
			var tone := Color(0.84, 0.76, 0.64).lerp(Color(0.95, 0.9, 0.82), _rng.randf())
			if _rng.randf() < 0.18:
				tone = Color(0.74, 0.5, 0.38)     # unfinished red-brick block
			var b := _box(Vector3(w, h, w * _rng.randf_range(0.6, 1.0)), p + Vector3(0, h * 0.5, 0), tone)
			b.rotation.y = -a
			if _rng.randf() < 0.4:
				var tank := _box(Vector3(6, 5, 6), p + Vector3(0, h + 2.5, 0), Color(0.55, 0.56, 0.6))
				tank.rotation.y = -a
			a += (w * 0.9) / d


func _mosque(p: Vector3) -> void:
	var stone := Color(0.9, 0.85, 0.74)
	var green := Color(0.3, 0.6, 0.5)
	_box(Vector3(50, 24, 50), p + Vector3(0, 12, 0), stone)
	var dome := SphereMesh.new()
	dome.radius = 19.0
	dome.height = 30.0
	dome.radial_segments = 12
	dome.rings = 6
	_place(dome, p + Vector3(0, 28, 0), green)
	for s in [-1, 1]:
		var q := p + Vector3(s * 30.0, 0, 22.0)
		_cyl(2.6, 3.2, 85.0, q + Vector3(0, 42.5, 0), stone, 8)
		_cyl(4.6, 4.6, 1.8, q + Vector3(0, 62.0, 0), Color(0.75, 0.68, 0.55), 8)
		_cyl(0.0, 3.8, 14.0, q + Vector3(0, 92.0, 0), green, 8)


## Cairo Tower: a tapering lotus-lattice shaft, a revolving-restaurant drum and a spire.
func _cairo_tower(a: float, d: float) -> void:
	var p := _polar(a, d)
	var concrete := Color(0.82, 0.78, 0.7)
	_cyl(9.0, 17.0, 120.0, p + Vector3(0, 60, 0), concrete, 10)
	_cyl(6.0, 9.0, 40.0, p + Vector3(0, 140, 0), concrete, 10)
	_cyl(20.0, 20.0, 9.0, p + Vector3(0, 163, 0), Color(0.45, 0.55, 0.62), 12)
	_cyl(21.0, 11.0, 3.0, p + Vector3(0, 169.5, 0), concrete, 12)
	_cyl(0.6, 1.8, 28.0, p + Vector3(0, 185, 0), Color(0.6, 0.6, 0.62), 6)


func _box(size: Vector3, pos: Vector3, col: Color) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = size
	return _place(b, pos, col)


func _cyl(top: float, bottom: float, h: float, pos: Vector3, col: Color, segments: int) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = h
	c.radial_segments = segments
	c.rings = 1
	return _place(c, pos, col)


func _place(m: Mesh, pos: Vector3, col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.position = pos
	if not _mats.has(col):
		_mats[col] = PS2.material(col, null, false, 1.0, 0.0)
	mi.material_override = _mats[col]
	add_child(mi)
	return mi
