extends SceneTree
var _f := 0
var _main: Node
var _tr: Node
var _cam: Camera3D
var _target = null
var _log := []
const OUT := "/private/tmp/claude-501/s/638357984225/scratchpad/perf/"
func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
func _process(_d: float) -> bool:
	_f += 1
	var car: RigidBody3D = _main.car
	if _f == 20:
		_main._start_playing()
		for n in _main.get_children():
			if n is CanvasLayer:
				n.visible = false
			if n.get_script() and n.get_script().resource_path.ends_with("city_traffic.gd"):
				_tr = n
	if _f == 120:
		# pick an active, unknocked traffic car on a straight-ish main road
		for c in _tr._cars:
			if c.road >= 0 and not c.knocked and _tr._width[c.road] >= 8.5 and c.speed > 4.0:
				_target = c
				break
		var b: Node3D = _target.body
		var f := -b.global_transform.basis.z
		var start: Vector3 = b.global_position - f * 7.5
		car.request_reset(Vector3(start.x, 1.0, start.z), b.global_rotation.y)
	if _f == 124:
		var b: Node3D = _target.body
		car.linear_velocity = (b as RigidBody3D).linear_velocity + (-b.global_transform.basis.z) * 8.0
		_cam = Camera3D.new()
		root.add_child(_cam)
		_cam.make_current()
	if _f >= 124 and _f < 200 and _target != null:
		var b: Node3D = _target.body
		# keep driving the player at it
		Input.action_press("throttle")
		if _f % 4 == 0:
			_log.append("f%d player %.1f km/h  npc %.1f km/h knocked %s gap %.1f" % [_f, car.linear_velocity.length() * 3.6, (b as RigidBody3D).linear_velocity.length() * 3.6, _target.knocked, car.global_position.distance_to(b.global_position)])
		_cam.global_position = car.global_position + Vector3(6, 6, 6)
		_cam.look_at(b.global_position)
	if _f == 132:
		root.get_viewport().get_texture().get_image().save_png(OUT + "crash_a.png")
	if _f == 150:
		root.get_viewport().get_texture().get_image().save_png(OUT + "crash_b.png")
	if _f == 200:
		for c in _tr._cars:
			if c.knocked: print("knocked car speed ", (c.body as RigidBody3D).linear_velocity.length() * 3.6, " spin ", (c.body as RigidBody3D).angular_velocity.y)
	if _f == 260:
		Input.action_release("throttle")
		for l in _log: print(l)
		var k := 0
		for c in _tr._cars:
			if c.knocked: k += 1
		print("knocked total ", k)
		# snaking test on open road: teleport to spawn heading, 100 km/h, alternate steer
		car.request_reset(_main._spawn() + Vector3(0, 1.0, 0), _main.terrain.spawn_yaw)
	if _f == 264:
		car.linear_velocity = -car.global_transform.basis.z * 28.0
	if _f > 264 and _f < 420:
		Input.action_press("throttle", 0.6)
		var phase := int((_f - 264) / 30) % 2
		if phase == 0:
			Input.action_release("steer_right")
			Input.action_press("steer_left")
		else:
			Input.action_release("steer_left")
			Input.action_press("steer_right")
		if _f % 15 == 0:
			print("snake f%d speed %.0f yawrate %.2f slip %.2f drifting %s" % [_f, car.linear_velocity.length() * 3.6, car.angular_velocity.y, car.body_slip, car.is_drifting])
	if _f == 420:
		Input.action_release("steer_left")
		Input.action_release("steer_right")
		Input.action_release("throttle")
		return true
	return false
