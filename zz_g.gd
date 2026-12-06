extends SceneTree
var _f := 0
var _main: Node
var _cam: Camera3D
var _t0 := 0
const OUT := "/private/tmp/claude-501/s/638357984225/scratchpad/perf/"
func _initialize() -> void:
	_t0 = Time.get_ticks_msec()
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	print("load ms ", Time.get_ticks_msec() - _t0)
func _process(_d: float) -> bool:
	_f += 1
	if _f == 20:
		_main._start_playing()
		for n in _main.get_children():
			if n is CanvasLayer:
				n.visible = false
		_cam = Camera3D.new()
		root.add_child(_cam)
		var c: Vector3 = _main.car.global_position
		_cam.global_position = c + Vector3(0, 60, 80)
		_cam.look_at(c + Vector3(0, 0, -60))
	if _f > 20 and _f < 200:
		_main.car.set_cockpit_view(false)
		_cam.make_current()
	if _f == 40:
		root.get_viewport().get_texture().get_image().save_png(OUT + "grove_high.png")
		var c: Vector3 = _main.car.global_position
		_cam.global_position = c + Vector3(6, 2.2, 10)
		_cam.look_at(c + Vector3(-10, 1.5, -40))
	if _f == 60:
		root.get_viewport().get_texture().get_image().save_png(OUT + "grove_low.png")
		_cam.global_position = Vector3(-200, 70, 300)
		_cam.look_at(Vector3(-200, 0, 150))
	if _f == 80:
		root.get_viewport().get_texture().get_image().save_png(OUT + "grove_far.png")
		print("fps ", Engine.get_frames_per_second())
		return true
	return false
