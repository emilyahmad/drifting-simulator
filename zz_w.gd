extends SceneTree
var _f := 0
var _main: Node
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
		car.set_cockpit_view(true)
		car.cockpit_camera.rotation.y = 0.9
		car.windshield.tick(0.1, 4.0, true)
	if _f == 40:
		root.get_viewport().get_texture().get_image().save_png(OUT + "side_0.png")
		car.windshield.wipe()
	for k in [1, 2, 3]:
		if _f == 40 + k * 18:
			root.get_viewport().get_texture().get_image().save_png(OUT + "side_%d.png" % k)
	if _f == 120:
		root.get_viewport().get_texture().get_image().save_png(OUT + "side_4.png")
		return true
	return false
