extends SceneTree
var _f := 0
var _main: Node
var _life: Node
var _cam: Camera3D
const OUT := "/private/tmp/claude-501/s/638357984225/scratchpad/perf/"
func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
func _process(_d: float) -> bool:
	_f += 1
	if _f == 20:
		_main._start_playing()
		for n in _main.get_children():
			if n is CanvasLayer:
				n.visible = false
			if n.get_script() and n.get_script().resource_path.ends_with("street_life.gd"):
				_life = n
		var base: Vector3 = _main.car.global_position + Vector3(0, 400, 0)
		var floor_m := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(40, 40)
		floor_m.mesh = pm
		root.add_child(floor_m)
		floor_m.global_position = base
		_life._rng.seed = 77
		for k in 12:
			var p: Dictionary = _life._make_person()
			_life._dress(p)
			var n: Node3D = p.node
			n.visible = true
			n.global_position = base + Vector3((k % 6) * 0.9 - 2.25, 0, (k / 6) * 1.6)
			n.rotation.y = 0.0
		_cam = Camera3D.new()
		root.add_child(_cam)
		_cam.fov = 40
		_cam.global_position = base + Vector3(0, 1.5, -7.5)
		_cam.look_at(base + Vector3(0, 1.0, 0.8))
		_cam.make_current()
	if _f == 30 or _f == 45 or _f == 60:
		_main.car.set_cockpit_view(false)
		_cam.make_current()
	if _f == 40:
		root.get_viewport().get_texture().get_image().save_png(OUT + "people_front.png")
		var base: Vector3 = _main.car.global_position + Vector3(0, 400, 0)
		_cam.global_position = base + Vector3(-0.3, 1.65, -2.4)
		_cam.look_at(base + Vector3(-0.3, 1.5, 0))
	if _f == 55:
		root.get_viewport().get_texture().get_image().save_png(OUT + "people_close.png")
		var base: Vector3 = _main.car.global_position + Vector3(0, 400, 0)
		_cam.global_position = base + Vector3(0, 1.8, 9.5)
		_cam.look_at(base + Vector3(0, 1.0, 0.8))
	if _f == 70:
		root.get_viewport().get_texture().get_image().save_png(OUT + "people_back.png")
		return true
	return false
