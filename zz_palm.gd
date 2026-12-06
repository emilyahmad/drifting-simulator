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
func _process(_d: float) -> bool:
	_f += 1
	var car = _main.car
	if _f == 2:
		print("load ms ", Time.get_ticks_msec() - _t0)
	if _f == 20:
		_main._start_playing()
		for n in _main.get_children():
			if n is CanvasLayer:
				n.visible = false
		var palms := 0
		for mmi in _main.terrain.find_children("*", "MultiMeshInstance3D", false, false):
			palms += mmi.multimesh.instance_count
		print("palm part instances ", palms)
		_cam = Camera3D.new()
		root.add_child(_cam)
		_cam.far = 3000
		_cam.make_current()
	var p: Vector3 = car.global_position
	if _f == 25:
		_cam.global_position = p + car.global_transform.basis * Vector3(0, 3.0, 9.0)
		_cam.look_at(p + car.global_transform.basis * Vector3(0, 2, -20))
	if _f == 60:
		_save("palm_street")
		_cam.global_position = p + Vector3(0, 110, 60)
		_cam.look_at(p)
	if _f == 90:
		_save("palm_top")
		_cam.global_position = p + car.global_transform.basis * Vector3(10, 25, 30)
		_cam.look_at(p + car.global_transform.basis * Vector3(0, 0, -40))
	if _f == 120:
		_save("palm_angle")
		return true
	return false
func _save(n: String) -> void:
	root.get_viewport().get_texture().get_image().save_png(OUT + n + ".png")
