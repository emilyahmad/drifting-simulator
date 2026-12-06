extends SceneTree
var _f := 0
var _main: Node
var _life: Node
var _tr: Node
var _acc := 0.0
var _n := 0
func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
func _process(_d: float) -> bool:
	_f += 1
	if _f == 20:
		_main._start_playing()
		for n in _main.get_children():
			var sp = n.get_script()
			if sp and sp.resource_path.ends_with("street_life.gd"): _life = n
			if sp and sp.resource_path.ends_with("city_traffic.gd"): _tr = n
		Input.action_press("throttle")
	if _f > 100:
		_acc += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
		_n += 1
	if _f == 400 or _f == 700 or _f == 1000:
		print(["all on", "life off", "traffic+life off"][_f / 300 - 1], ": phys ms ", _acc / _n)
		_acc = 0.0
		_n = 0
		if _f == 400: _life.set_physics_process(false)
		if _f == 700: _tr.set_physics_process(false)
	if _f == 1000:
		return true
	return false
