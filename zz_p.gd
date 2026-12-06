extends SceneTree
var _f := 0
var _main: Node
var _t0 := 0
var _worst := 0
var _last := 0
func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
func _process(_d: float) -> bool:
	_f += 1
	var now := Time.get_ticks_usec()
	if _f > 200 and _last > 0:
		_worst = maxi(_worst, now - _last)
	_last = now
	if _f == 20:
		_main._start_playing()
		Input.action_press("throttle")
	if _f == 200:
		_t0 = now
	if _f == 800:
		print("avg frame ms ", (now - _t0) / 600000.0, " worst ms ", _worst / 1000.0, " phys ms ", Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, " fps ", Engine.get_frames_per_second(), " speed ", _main.car.linear_velocity.length() * 3.6)
		return true
	return false
