extends SceneTree
var _f := 0
var _main: Node
var _life: Node
var _cam: Camera3D
var _t0 := 0
const OUT := "/private/tmp/claude-501/s/638357984225/scratchpad/perf/"
func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
func _process(_d: float) -> bool:
	_f += 1
	var car = _main.car
	if _f == 20:
		_main._start_playing()
		for n in _main.get_children():
			if n is CanvasLayer:
				n.visible = false
			if n.get_script() and n.get_script().resource_path.ends_with("street_life.gd"):
				_life = n
	if _f == 80:
		var pp := Vector2(car.global_position.x, car.global_position.z)
		var best = null
		var bd := INF
		for p in _life._people:
			if p.road >= 0:
				var d := (p.pos as Vector2).distance_to(pp)
				if d < bd and d > 6.0:
					bd = d
					best = p
		var live: int = _life._people.filter(func(p): return p.road >= 0).size()
		var dogs: int = _life._dogs.filter(func(a): return a.live).size()
		var cats: int = _life._cats.filter(func(a): return a.live).size()
		print("people ", live, " dogs ", dogs, " cats ", cats, " nearest person ", bd)
		_cam = Camera3D.new()
		root.add_child(_cam)
		_cam.make_current()
		var bp: Vector2 = best.pos
		_cam.global_position = Vector3(bp.x, 1.8, bp.y) + Vector3(4, 0.6, 4)
		_cam.look_at(Vector3(bp.x, 1.0, bp.y))
	if _f == 100:
		root.get_viewport().get_texture().get_image().save_png(OUT + "life_person.png")
		# a group view: down the street
		_cam.global_position = car.global_position + car.global_transform.basis * Vector3(0, 3, 8)
		_cam.look_at(car.global_position + car.global_transform.basis * Vector3(0, 0.5, -25))
	if _f == 120:
		root.get_viewport().get_texture().get_image().save_png(OUT + "life_street.png")
		var pp := Vector2(car.global_position.x, car.global_position.z)
		var best = null
		var bd := INF
		for a in _life._dogs + _life._cats:
			if a.live:
				var d := (a.pos as Vector2).distance_to(pp)
				if d < bd:
					bd = d
					best = a
		var ap: Vector2 = best.pos
		_cam.global_position = Vector3(ap.x, 1.0, ap.y) + Vector3(2.0, 0.3, 2.0)
		_cam.look_at(Vector3(ap.x, 0.3, ap.y))
		print("nearest animal ", best.kind, " ", bd, " state ", best.state)
	if _f == 140:
		root.get_viewport().get_texture().get_image().save_png(OUT + "life_animal.png")
		car.get_viewport().get_camera_3d()
		_main.car.cockpit_camera.current = false
		Input.action_press("throttle")
		_t0 = Time.get_ticks_usec()
	if _f == 400:
		var chasing := 0
		for a in _life._dogs:
			if a.live and a.state == "chase": chasing += 1
		var dodging := 0
		for p in _life._people:
			if p.road >= 0 and absf(p.dodge) > 0.3: dodging += 1
		print("avg frame ms ", (Time.get_ticks_usec() - _t0) / 260000.0, " phys ms ", Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, " dogs chasing ", chasing, " dodging ", dodging, " car speed ", car.linear_velocity.length() * 3.6)
		Input.action_release("throttle")
		return true
	return false
