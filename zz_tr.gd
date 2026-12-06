extends SceneTree
var _f := 0
var _main: Node
var _tr: Node
var _cam: Camera3D
var _t0 := 0
var _phys := 0.0
const OUT := "/private/tmp/claude-501/s/638357984225/scratchpad/perf/"
func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
func _process(d: float) -> bool:
	_f += 1
	var car = _main.car
	if _f == 20:
		_main._start_playing()
		for n in _main.get_children():
			if n is CanvasLayer:
				n.visible = false
			if n.get_script() and n.get_script().resource_path.ends_with("city_traffic.gd"):
				_tr = n
	if _f == 200:
		_t0 = Time.get_ticks_usec()
	if _f == 300:
		var ev := InputEventAction.new()
		ev.action = "honk"
		ev.pressed = true
		Input.parse_input_event(ev)
		Input.action_press("honk")
	if _f == 302:
		var r := 0
		for c in _tr._cars:
			if c.reply >= 0.0: r += 1
		print("replies scheduled ", r, " player honking ", car.horn.is_honking())
	if _f == 330:
		Input.action_release("honk")
	if _f == 400:
		var pl := 0
		for c in _tr._cars:
			if (c.horn as AudioStreamPlayer3D).playing: pl += 1
		print("horns playing ", pl)
	if _f == 500:
		print("prims ", Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME), " draws ", Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), " fps ", Engine.get_frames_per_second())
		print("avg frame ms ", (Time.get_ticks_usec() - _t0) / 300000.0, " phys ms ", Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
		var act := 0
		var near := 0
		var slow := 0
		var pp := Vector2(car.global_position.x, car.global_position.z)
		for c in _tr._cars:
			if c.road >= 0:
				act += 1
				if (c.pos as Vector2).distance_to(pp) < 150: near += 1
				if c.speed < 2.0: slow += 1
		print("active ", act, " within150 ", near, " crawling ", slow, " horn sounds ", _tr._horns.sounds.size())
		var honks := 0
		for c in _tr._cars:
			if c.blocked > 0.0: honks += 1
		print("blocked by player ", honks)
		_save("jam_chase")
		_cam = Camera3D.new()
		root.add_child(_cam)
		_cam.global_position = car.global_position + Vector3(0, 70, 25)
		_cam.look_at(car.global_position)
		_cam.make_current()
	if _f == 520:
		_save("jam_top")
		return true
	return false
func _save(n: String) -> void:
	root.get_viewport().get_texture().get_image().save_png(OUT + n + ".png")
