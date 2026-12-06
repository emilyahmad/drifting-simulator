extends SceneTree
var _f := 0
var _main: Node
var _life: Node
var _tr: Node
var _seen := {}
var _t0 := 0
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
	if _f > 20:
		for p in _life._people:
			if p.road >= 0: _seen[p.state] = _seen.get(p.state, 0) + 1
		for a in _life._dogs + _life._cats:
			if a.live: _seen[a.kind + ":" + a.state] = _seen.get(a.kind + ":" + a.state, 0) + 1
			if a.live and a.crossing: _seen["animal crossing"] = _seen.get("animal crossing", 0) + 1
		_seen["walkers"] = _seen.get("walkers", 0) + _tr.walkers.size()
	if _f == 200: _t0 = Time.get_ticks_usec()
	if _f % 300 == 0:
		var stuck := 0
		for c in _tr._cars:
			if c.road >= 0 and c.stuck > 5.0: stuck += 1
		print("f", _f, " stuck>5s ", stuck, " kmh ", int(_main.car.speed_kmh))
	if _f == 1500:
		print("avg frame ms ", (Time.get_ticks_usec() - _t0) / 1300000.0)
		print(_seen)
		return true
	return false
