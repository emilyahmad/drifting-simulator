extends SceneTree
var _f := 0
var _main: Node
var _tr: Node
var _events := []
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
			if n.get_script() and n.get_script().resource_path.ends_with("city_traffic.gd"):
				_tr = n
		_tr.pursuit.connect(func(s): _events.append([_f, s]))
	if _f == 30:
		Input.action_press("throttle")
	if _f % 120 == 0 and _tr:
		var stuck := 0
		var chasing := 0
		var near_d := INF
		for c in _tr._cars:
			if c.road >= 0 and c.stuck > 5.0: stuck += 1
			if c.chasing:
				chasing += 1
				near_d = minf(near_d, (c.pos as Vector2).distance_to(_tr._player_xz()))
		print("f", _f, " kmh ", int(_main.car.speed_kmh), " stuck>5s ", stuck, " chasing ", chasing, " nearest cop ", int(near_d), " events ", _events)
	if _f >= 240 and _f < 250:
		_main.car.linear_velocity = -_main.car.global_basis.z * 25.0
	if _f == 240:
		# put a cop right next to the player
		var pp: Vector2 = _tr._player_xz()
		for c in _tr._cars:
			if c.cop and c.road >= 0:
				c.pos = pp + Vector2(15, 15)
				break
	if _f == 600:
		Input.action_release("throttle")
	if _f == 700:
		_cam = Camera3D.new()
		root.add_child(_cam)
	if _f >= 700 and _f < 760:
		var p: Vector3 = _main.car.global_position
		_cam.global_position = p + Vector3(0, 18, 26)
		_cam.look_at(p)
		_main.car.set_cockpit_view(false)
		_cam.make_current()
	if _f == 760:
		root.get_viewport().get_texture().get_image().save_png(OUT + "chase.png")
	if _f == 1800:
		return true
	return false
