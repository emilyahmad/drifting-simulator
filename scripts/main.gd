## Riyadh Desert Drift: builds the world, car, cameras, menu/HUD and PS2 post-process,
## and runs the menu -> play state plus drift scoring.
extends Node3D

const GizaMap := preload("res://scripts/giza_map.gd")
const EgyptBackdrop := preload("res://scripts/egypt_backdrop.gd")
const Car := preload("res://scripts/car.gd")
const CarModels := preload("res://scripts/car_models.gd")
const CityTraffic := preload("res://scripts/city_traffic.gd")
const StreetLife := preload("res://scripts/street_life.gd")
const Wildlife := preload("res://scripts/wildlife.gd")
const DriftFx := preload("res://scripts/drift_fx.gd")
const SplashFx := preload("res://scripts/splash_fx.gd")
const ChaseCam := preload("res://scripts/chase_camera.gd")
const Hud := preload("res://scripts/ui/hud.gd")
const Menu := preload("res://scripts/ui/menu.gd")
const ModeSelect := preload("res://scripts/ui/mode_select.gd")
const MobileControls := preload("res://scripts/ui/mobile_controls.gd")
const Radio := preload("res://scripts/radio.gd")
const SongPicker := preload("res://scripts/ui/song_picker.gd")
const POST_SHADER := preload("res://shaders/ps2_post.gdshader")
const SAVE_PATH := "user://riyadh_drift.cfg"

enum State { MENU, PLAYING, CINEMATIC }

const CINE_TIME := 6.0         # drone shot length (s) the first time you find a landmark
const CINE_TIME_REPEAT := 4.5  # ...and on later passes, when you keep control of the car
const CINE_COOLDOWN := 90.0    # s before the same landmark shows its shot again
const CINE_STYLES := ["orbit", "crane", "flyby"]
const CINE_BLEND := 1.2        # blend-in from the player camera (s)
const CINE_SWEEP := deg_to_rad(200.0)
# Two-finger swipe camera (trackpad pan gesture / two-finger touch drag).
const SWIPE_TRACKPAD := 0.035  # rad per pan-gesture unit
const SWIPE_TOUCH := 0.008     # rad per pixel of finger travel
const SWIPE_INVERT_X := false
const SWIPE_INVERT_Y := true

var terrain
var car
var chase_cam: Camera3D
var menu_cam: Camera3D
var hud
var menu
var mode_select
var mobile_controls
var radio
var song_picker
var _radio_cfg := {}
var state := State.MENU
var _in_cockpit := false
var _orbit := 0.0
# Scoring
var score := 0
var best := 0
var total := 0
var _live := 0.0
var _grace := 0.0
var _saved_model := 0
var fullscreen := false
var mobile := false       # touch-button play (picked on the launch screen, saved)
var _mobile_saved := false
var discovered := {}      # landmark id -> true (saved)
var _inside := {}         # landmark id -> currently inside its area
# Discovery drone shot
var _cine_t := 0.0
var _cine_len := CINE_TIME
var _cine_style := "orbit"
var _cine_last_style := ""
var _cine_seen := {}           # landmark id -> when (s) its shot last played
var _cine_centre := Vector3.ZERO
var _cine_radius := 40.0
var _cine_a0 := 0.0
var _cine_dir := 1.0
var _cine_from := Transform3D()
var _touches := {}        # touch index -> position


func _ready() -> void:
	_setup_input()
	_setup_environment()
	_load_save()

	terrain = GizaMap.new()
	add_child(terrain)

	car = Car.new()
	car.model_index = clampi(_saved_model, 0, CarModels.PLAYER.size() - 1)
	car.terrain = terrain
	add_child(car)
	car.global_position = _spawn() + Vector3(0, 1.2, 0)
	car.rotation.y = terrain.spawn_yaw
	var traffic := CityTraffic.new()
	traffic.roads = terrain.get_roads()
	traffic.player = car
	add_child(traffic)
	traffic.pursuit.connect(func(state: String) -> void:
		if hud:
			hud.police(state))
	var life := StreetLife.new()
	life.roads = terrain.get_roads()
	life.blocked = terrain.is_occupied
	life.player = car
	life.traffic = traffic
	add_child(life)
	var wildlife := Wildlife.new()
	wildlife.map = terrain
	wildlife.player = car
	wildlife.traffic = traffic
	add_child(wildlife)
	var backdrop := EgyptBackdrop.new()
	backdrop.follow = car
	add_child(backdrop)

	var fx = DriftFx.new()
	fx.car = car
	add_child(fx)
	var splash = SplashFx.new()
	splash.car = car
	add_child(splash)

	chase_cam = ChaseCam.new()
	chase_cam.target = car
	chase_cam.terrain = terrain
	add_child(chase_cam)

	menu_cam = Camera3D.new()
	menu_cam.fov = 55.0
	menu_cam.far = 5000.0
	menu_cam.h_offset = -2.4     # car sits on the right, menu on the left
	menu_cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(menu_cam)

	_setup_ui()
	_setup_radio()
	_apply_display()
	_enter_menu(false)
	_set_mobile(mobile)
	# Launch screen: pick PC or Mobile play first (the menu waits behind it).
	menu.visible = false
	var touch := DisplayServer.is_touchscreen_available() or OS.has_feature("mobile")
	mode_select.open(mobile if _mobile_saved else touch)


# --- State -------------------------------------------------------------------

func _enter_menu(paused: bool) -> void:
	state = State.MENU
	mobile_controls.set_active(false)
	car.input_enabled = false
	car.set_cockpit_view(false)
	radio.set_cockpit(false)
	radio.set_ducked(true)
	hud.visible = false
	menu.best = best
	menu.total = total
	menu.found = discovered.size()
	menu.found_max = terrain.landmarks.size()
	menu.car_index = car.model_index
	menu.camera_name = "COCKPIT" if _in_cockpit else "CHASE"
	menu.display_name = "FULLSCREEN" if fullscreen else "MAXIMIZED"
	menu.mobile = mobile
	menu.on_highway = _at_plateau()
	menu.open(paused)
	menu_cam.h_offset = -2.4
	menu_cam.fov = 55.0
	menu_cam.make_current()


func _start_playing() -> void:
	state = State.PLAYING
	menu.visible = false
	hud.visible = true
	hud.show_hints()
	car.input_enabled = true
	radio.set_ducked(false)
	mobile_controls.set_active(mobile)
	_apply_view()


## PC <-> Mobile play: touch buttons + trimmed HUD/menu on mobile.
func _set_mobile(on: bool) -> void:
	mobile = on
	hud.mobile = on
	menu.mobile = on
	mobile_controls.set_active(on and state == State.PLAYING)


func _on_mode_picked(on: bool) -> void:
	_set_mobile(on)
	_mobile_saved = true
	_save()
	_enter_menu(false)


func _apply_view() -> void:
	car.set_cockpit_view(_in_cockpit)
	radio.set_cockpit(_in_cockpit)
	if not _in_cockpit:
		chase_cam.make_current()


func toggle_view() -> void:
	_in_cockpit = not _in_cockpit
	menu.camera_name = "COCKPIT" if _in_cockpit else "CHASE"
	if state == State.PLAYING:
		_apply_view()


func _on_menu_chosen(id: String) -> void:
	match id:
		"start", "resume":
			_start_playing()
		"restart":
			score = 0
			_live = 0.0
			score = 0
			_live = 0.0
			_place_car_at_spawn()
			_start_playing()
		"car_next", "car_prev":
			var n: int = CarModels.PLAYER.size()
			car.set_model(wrapi(car.model_index + (1 if id == "car_next" else -1), 0, n))
			menu.car_index = car.model_index
			_save()
		"world":
			# Teleport between the city road and the pyramid plateau.
			if _at_plateau():
				_place_car_at_spawn()
			else:
				car.request_reset(Vector3(terrain.plateau.x, 1.2, terrain.plateau.y), 0.0)
			menu.on_highway = not menu.on_highway
		"camera":
			toggle_view()
		"display":
			toggle_fullscreen()
		"controls":
			_set_mobile(not mobile)
			_mobile_saved = true
			_save()
			menu.refresh_items()
		"quit":
			get_tree().quit()


# --- Loop --------------------------------------------------------------------

func _process(delta: float) -> void:
	if state == State.MENU:
		_orbit += delta * 0.25
		var c: Vector3 = car.global_position
		menu_cam.global_position = c + Vector3(sin(_orbit) * 7.5, 1.6, cos(_orbit) * 7.5)
		menu_cam.look_at(c + Vector3.UP * 0.4, Vector3.UP)
	elif state == State.CINEMATIC:
		_update_cinematic(delta)
	else:
		radio.set_zoom(1.0 if _in_cockpit else chase_cam.zoom)
		hud.score = score
		hud.live = _live
		hud.speed = car.speed_kmh
		hud.angle = absf(rad_to_deg(car.body_slip))
		hud.drifting = car.is_drifting
		hud.boosting = car.rocket.firing
		mobile_controls.boosting = car.rocket.firing
		var fwd: float = -(car.global_transform.basis.transposed() * car.linear_velocity).z
		_check_landmarks()
		hud.gear = "R" if fwd < -0.5 else ("D" if fwd > 0.5 or Input.is_action_pressed("throttle") else "N")
	if car.global_position.y < -40.0:
		_reset_car()


## Points flow in while drifting (angle x speed); a drift banks after a short grace period.
func _physics_process(delta: float) -> void:
	if state != State.PLAYING:
		return
	if car.is_drifting:
		_live += absf(rad_to_deg(car.body_slip)) * car.speed_kmh * 0.05 * delta
		_grace = 0.7
	elif _live > 0.0:
		_grace -= delta
		if _grace <= 0.0:
			var pts := int(_live)
			score += pts
			total += pts
			best = maxi(best, pts)
			hud.flash = pts
			hud.flash_t = 2.0
			_live = 0.0
			_save()


## Banner the first time the player reaches a landmark; a smaller name toast on later visits.
func _check_landmarks() -> void:
	var p := Vector2(car.global_position.x, car.global_position.z)
	for lm in terrain.landmarks:
		var d := p.distance_to(lm["pos"])
		var was: bool = _inside.get(lm["id"], false)
		if not was and d < lm["r"]:
			_inside[lm["id"]] = true
			var is_new: bool = not discovered.has(lm["id"])
			if is_new:
				discovered[lm["id"]] = true
				_save()
			hud.discover(lm["name"], lm["ar"], is_new)
			var now := Time.get_ticks_msec() / 1000.0
			var cooled: bool = now - float(_cine_seen.get(lm["id"], -1.0e9)) > CINE_COOLDOWN
			if is_new or (cooled and not hud.pursuit):
				_cine_seen[lm["id"]] = now
				_start_cinematic(lm, not is_new)
				return
		elif was and d > lm["r"] + 20.0:
			_inside[lm["id"]] = false


# --- Discovery drone shot ------------------------------------------------------

## Blend from the player's camera into a shot of the landmark. The first time, a drone orbit
## that rising and pushing in while the car brakes to a stop; later passes pick a different angle
## (orbit, crane or low flyby) and are shorter, and you keep driving.
func _start_cinematic(lm: Dictionary, repeat := false) -> void:
	state = State.CINEMATIC
	car.input_enabled = repeat    # first time: the car brakes to a stop while the shot plays
	mobile_controls.set_active(repeat and mobile)
	_cine_len = CINE_TIME_REPEAT if repeat else CINE_TIME
	var styles := CINE_STYLES.filter(func(x): return x != _cine_last_style)
	_cine_style = "orbit" if not repeat else styles[randi() % styles.size()]
	_cine_last_style = _cine_style
	var cur := get_viewport().get_camera_3d()
	_cine_from = cur.global_transform
	var c: Vector2 = lm["pos"]
	_cine_centre = Vector3(c.x, terrain.height_at(c.x, c.y), c.y)
	_cine_radius = clampf(lm["r"] * 0.9, 30.0, 70.0)
	var rel := _cine_from.origin - _cine_centre
	_cine_a0 = atan2(rel.z, rel.x)
	_cine_dir = 1.0 if randf() < 0.5 else -1.0
	_cine_t = 0.0
	menu_cam.h_offset = 0.0
	menu_cam.fov = 70.0 if _cine_style == "flyby" else 60.0
	car.set_cockpit_view(false)
	menu_cam.global_transform = _cine_from
	menu_cam.make_current()
	hud.cinematic = true


func _update_cinematic(delta: float) -> void:
	_cine_t += delta
	var k := clampf(_cine_t / _cine_len, 0.0, 1.0)
	var e := k * k * (3.0 - 2.0 * k)      # ease in/out
	var a := _cine_a0
	var r := _cine_radius
	var height := 7.0
	var aim := _cine_centre + Vector3.UP * 4.0
	match _cine_style:
		"crane":     # up from the foot of the landmark, tilting to follow it skyward
			r = _cine_radius * 1.0
			height = lerpf(2.0, 28.0, e)
			aim = _cine_centre + Vector3.UP * lerpf(2.0, 10.0, e)
		"flyby":     # a low sweep past it
			a = _cine_a0 + _cine_dir * deg_to_rad(80.0) * e
			r = lerpf(_cine_radius * 1.0, _cine_radius * 0.7, e)
			height = lerpf(3.5, 8.0, e)
		_:           # drone orbit
			a = _cine_a0 + _cine_dir * CINE_SWEEP * (e if _cine_len >= CINE_TIME else e * 0.7)
			r = lerpf(_cine_radius * 1.15, _cine_radius * 0.8, e)
			height = lerpf(7.0, 20.0, e)
	var pos := _cine_centre + Vector3(cos(a) * r, height, sin(a) * r)
	pos.y = maxf(pos.y, terrain.height_at(pos.x, pos.z) + 3.0)
	var orbit := Transform3D(Basis.IDENTITY, pos).looking_at(aim, Vector3.UP)
	var blend := smoothstep(0.0, CINE_BLEND, _cine_t)
	menu_cam.global_transform = _cine_from.interpolate_with(orbit, blend)
	if _cine_t >= _cine_len:
		_end_cinematic()


func _end_cinematic() -> void:
	hud.cinematic = false
	state = State.PLAYING
	car.input_enabled = true
	mobile_controls.set_active(mobile)
	_apply_view()


## Fullscreen <-> maximized window (F11 / Alt+Enter, or the menu). Saved between launches.
func toggle_fullscreen() -> void:
	fullscreen = not fullscreen
	_apply_display()
	menu.display_name = "FULLSCREEN" if fullscreen else "MAXIMIZED"
	_save()


func _apply_display() -> void:
	if DisplayServer.get_name() == "headless":
		return
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_MAXIMIZED)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("fullscreen"):
		toggle_fullscreen()
		get_viewport().set_input_as_handled()
		return
	if state == State.CINEMATIC:
		var tap: bool = mobile and event is InputEventScreenTouch and event.pressed
		if tap or event.is_action_pressed("handbrake") or event.is_action_pressed("ui_accept") or event.is_action_pressed("quit"):
			_end_cinematic()
			get_viewport().set_input_as_handled()
		return
	if state == State.PLAYING and _swipe_input(event):
		get_viewport().set_input_as_handled()
		return
	if _radio_input(event):
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("toggle_view"):
		toggle_view()
	elif state == State.PLAYING and (event.is_action_pressed("reset_car") or event.is_action_pressed("unstick")):
		_live = 0.0
		_reset_car()
	elif event.is_action_pressed("quit"):
		if state == State.PLAYING:
			_enter_menu(true)
		elif menu.paused:
			_start_playing()


## Drop the car back onto the map near where it is (R or V): upright, same heading, at the
## nearest spot where the whole car fits clear of walls, columns, rocks and so on.
func _reset_car() -> void:
	var here := Vector2(car.global_position.x, car.global_position.z)
	var lim: float = terrain.half - 30.0
	here = here.clamp(Vector2(-lim, -lim), Vector2(lim, lim))
	var spot := _free_spot(here, lim)
	car.request_reset(Vector3(spot.x, terrain.height_at(spot.x, spot.y) + 3.0, spot.y))


## Searches rings around `from` (4 m apart, 12 directions) for a spot the car's collision box fits.
func _free_spot(from: Vector2, lim: float) -> Vector2:
	var space: PhysicsDirectSpaceState3D = car.get_world_3d().direct_space_state
	var shape := BoxShape3D.new()
	shape.size = Vector3(3.0, 2.4, 5.5)            # a bit bigger than any car, for margin
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.exclude = [car.get_rid(), terrain_body_rid()]
	q.collision_mask = 1                           # loose props get shoved aside anyway
	var yaw: float = car.global_rotation.y
	for ring in 16:
		var r := ring * 4.0
		var dirs := 1 if ring == 0 else 12
		for k in dirs:
			var a := TAU * k / dirs + yaw
			var p := (from + Vector2(cos(a), sin(a)) * r).clamp(Vector2(-lim, -lim), Vector2(lim, lim))
			q.transform = Transform3D(Basis(Vector3.UP, yaw), Vector3(p.x, terrain.height_at(p.x, p.y) + 2.2, p.y))
			if space.intersect_shape(q, 1).is_empty():
				return p
	return terrain.spawn


## RID of the ground's collision body, so the free-spot check ignores the sand itself.
func terrain_body_rid() -> RID:
	for c in terrain.get_children():
		if c is CollisionObject3D:
			return c.get_rid()
	return RID()


# --- City <-> plateau ----------------------------------------------------------------

func _at_plateau() -> bool:
	return Vector2(car.global_position.x, car.global_position.z).distance_to(terrain.plateau) < 700.0


## Where a new run starts: on Al Haram Street (the map knows where that is).
func _spawn() -> Vector3:
	return Vector3(terrain.spawn.x, 0, terrain.spawn.y)


func _place_car_at_spawn() -> void:
	car.request_reset(_spawn() + Vector3(0, 1.2, 0), terrain.spawn_yaw)


# --- Save --------------------------------------------------------------------

func _load_save() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		best = cfg.get_value("score", "best", 0)
		total = cfg.get_value("score", "total", 0)
		_saved_model = cfg.get_value("car", "model", 0)
		fullscreen = cfg.get_value("display", "fullscreen", false)
		if cfg.has_section_key("input", "mobile"):
			mobile = cfg.get_value("input", "mobile")
			_mobile_saved = true
		for k in ["on", "track", "volume", "shuffle"]:
			if cfg.has_section_key("radio", k):
				_radio_cfg[k] = cfg.get_value("radio", k)
		for id in cfg.get_value("explore", "discovered", []):
			discovered[id] = true


func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("score", "best", best)
	cfg.set_value("score", "total", total)
	cfg.set_value("car", "model", car.model_index)
	cfg.set_value("display", "fullscreen", fullscreen)
	if _mobile_saved:
		cfg.set_value("input", "mobile", mobile)
	cfg.set_value("explore", "discovered", discovered.keys())
	if radio:
		cfg.set_value("radio", "on", radio.on)
		cfg.set_value("radio", "track", radio.index)
		cfg.set_value("radio", "volume", radio.volume)
		cfg.set_value("radio", "shuffle", radio.shuffle)
	cfg.save(SAVE_PATH)


# --- Two-finger swipe camera -------------------------------------------------

func _swipe_input(event: InputEvent) -> bool:
	var d := Vector2.ZERO
	if event is InputEventPanGesture:            # macOS trackpad / precision touchpads
		d = event.delta * SWIPE_TRACKPAD
	elif mobile and (event is InputEventScreenTouch or event is InputEventScreenDrag):
		return false                             # mobile: one-finger drag via the touch overlay
	elif event is InputEventScreenTouch:
		if event.pressed:
			_touches[event.index] = event.position
		else:
			_touches.erase(event.index)
		return false
	elif event is InputEventScreenDrag:
		_touches[event.index] = event.position
		if _touches.size() != 2:
			return false
		d = event.relative * 0.5 * SWIPE_TOUCH   # each finger reports half the swipe
	else:
		return false
	if SWIPE_INVERT_X:
		d.x = -d.x
	if SWIPE_INVERT_Y:
		d.y = -d.y
	_look(d)
	return true


## Drag the view: swipe left -> look right, swipe up -> look down (like a touch map).
func _look(d: Vector2) -> void:
	if _in_cockpit:
		car.add_look(d.x, d.y * 0.6)
	else:
		chase_cam.add_orbit(d.x, d.y * 0.6)


func _on_touch_look(d: Vector2) -> void:
	if SWIPE_INVERT_X:
		d.x = -d.x
	if SWIPE_INVERT_Y:
		d.y = -d.y
	_look(d)


# --- Radio -------------------------------------------------------------------

func _setup_radio() -> void:
	radio = Radio.new()
	add_child(radio)
	radio.track_changed.connect(hud.now_playing)
	radio.volume_changed.connect(hud.show_volume)
	radio.power_changed.connect(hud.radio_power)
	# The dashboard stereo in the cockpit mirrors it.
	radio.track_changed.connect(func(_t, _i, _c): car.radio_show_track())
	radio.volume_changed.connect(car.radio_show_volume)
	radio.power_changed.connect(car.radio_show_power)
	# The horn retunes to whatever song is playing.
	car.horn.prepare(Radio.KEYS.values())
	radio.track_changed.connect(func(_t, _i, _c): car.horn.set_key(radio.current_key()))
	radio.power_changed.connect(func(_on): car.horn.set_key(radio.current_key()))
	song_picker.radio = radio
	song_picker.picked.connect(_on_song_picked)
	radio.volume = clampi(_radio_cfg.get("volume", radio.volume), 0, Radio.VOL_STEPS)
	radio.shuffle = _radio_cfg.get("shuffle", false)
	if radio.has_tracks():
		radio.index = clampi(_radio_cfg.get("track", 0), 0, radio.tracks.size() - 1)
	radio.volume_step(0)
	if _radio_cfg.get("on", false):
		radio.set_on(true)


## Stereo keys work while driving and in the menu (not during the drone shot).
func _on_song_picked(i: int) -> void:
	radio.play_index(i)
	car.radio_press("next")
	_save()


func _radio_input(event: InputEvent) -> bool:
	if event.is_action_pressed("radio_toggle"):
		radio.toggle()
		car.radio_press("power")
	elif event.is_action_pressed("radio_list"):
		song_picker.open()
		return true
	elif event.is_action_pressed("radio_vol_up", true):
		radio.volume_step(1)
		car.radio_press("vol_up")
	elif event.is_action_pressed("radio_vol_down", true):
		radio.volume_step(-1)
		car.radio_press("vol_down")
	else:
		return false
	_save()
	return true


# --- Setup -------------------------------------------------------------------

func _setup_input() -> void:
	var map := {
		"throttle": [KEY_W],
		"brake": [KEY_S],
		"steer_left": [KEY_A],
		"steer_right": [KEY_D],
		"cam_left": [KEY_LEFT],
		"cam_right": [KEY_RIGHT],
		"cam_up": [KEY_UP],
		"cam_down": [KEY_DOWN],
		"handbrake": [KEY_SPACE],
		"honk": [KEY_H],
		"rocket": [KEY_SHIFT],
		"reset_car": [KEY_R],
		"unstick": [KEY_V],
		"wipe": [KEY_X],
		"toggle_view": [KEY_C],
		"quit": [KEY_ESCAPE],
		"fullscreen": [KEY_F11],
		"radio_toggle": [KEY_M],
		"radio_list": [KEY_Q],
		"radio_vol_up": [KEY_BRACKETRIGHT],
		"radio_vol_down": [KEY_BRACKETLEFT],
		"zoom_in": [KEY_EQUAL, KEY_KP_ADD],
		"zoom_out": [KEY_MINUS, KEY_KP_SUBTRACT],
	}
	for action in map:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		for key in map[action]:
			var e := InputEventKey.new()
			e.physical_keycode = key
			InputMap.action_add_event(action, e)
	var alt_enter := InputEventKey.new()
	alt_enter.physical_keycode = KEY_ENTER
	alt_enter.alt_pressed = true
	InputMap.action_add_event("fullscreen", alt_enter)


func _setup_environment() -> void:
	# Sunset: dusky purple overhead fading to orange-red at the horizon.
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.28, 0.4, 0.62)
	sky_mat.sky_horizon_color = Color(1.0, 0.76, 0.46)
	sky_mat.sky_curve = 0.22
	sky_mat.ground_horizon_color = Color(0.95, 0.72, 0.46)
	sky_mat.ground_bottom_color = Color(0.4, 0.2, 0.16)
	sky_mat.sun_angle_max = 16.0
	sky_mat.sun_curve = 0.08
	var sky := Sky.new()
	sky.sky_material = sky_mat

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.58, 0.42, 0.46)
	env.ambient_light_energy = 0.7
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color(0.95, 0.74, 0.5)
	env.fog_density = 1.0
	env.fog_depth_begin = 0.0
	env.fog_depth_end = 3200.0
	env.fog_depth_curve = 0.85
	env.fog_sun_scatter = 0.35          # dust glows toward the sun
	env.fog_height = 3.0                # extra dust hugging the ground
	env.fog_height_density = 0.022
	# Thick volumetric dust: hazes nearby dunes and ruins, glows toward the sun.
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.003
	env.volumetric_fog_albedo = Color(0.95, 0.78, 0.55)
	env.volumetric_fog_emission = Color(0.22, 0.12, 0.07)
	env.volumetric_fog_emission_energy = 1.0
	env.volumetric_fog_anisotropy = 0.6
	env.volumetric_fog_length = 260.0
	env.volumetric_fog_sky_affect = 0.0
	env.fog_sky_affect = 0.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	# Setting sun just above the skyline (north-west, ~9 deg up).
	var to_sun := Vector3(-0.5, 0.16, -0.85).normalized()
	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.75, 0.52)
	sun.light_energy = 1.15
	sun.shadow_enabled = false
	sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	add_child(sun)
	sun.basis = Basis.looking_at(-to_sun, Vector3.UP)
	# Sky-only light that draws a big, soft, faded-red sun disc.
	var sun_disc := DirectionalLight3D.new()
	sun_disc.light_color = Color(1.0, 0.62, 0.34)
	sun_disc.light_energy = 1.0
	sun_disc.light_angular_distance = 3.5   # big soft disc
	sun_disc.sky_mode = DirectionalLight3D.SKY_MODE_SKY_ONLY
	add_child(sun_disc)
	sun_disc.basis = sun.basis


func _setup_ui() -> void:
	var hud_layer := CanvasLayer.new()
	hud_layer.layer = 50
	add_child(hud_layer)
	hud = Hud.new()
	hud_layer.add_child(hud)

	var menu_layer := CanvasLayer.new()
	menu_layer.layer = 60
	add_child(menu_layer)
	menu = Menu.new()
	menu.chosen.connect(_on_menu_chosen)
	menu_layer.add_child(menu)

	var touch_layer := CanvasLayer.new()
	touch_layer.layer = 55
	add_child(touch_layer)
	mobile_controls = MobileControls.new()
	mobile_controls.look.connect(_on_touch_look)
	touch_layer.add_child(mobile_controls)

	var picker_layer := CanvasLayer.new()
	picker_layer.layer = 62
	picker_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(picker_layer)
	song_picker = SongPicker.new()
	picker_layer.add_child(song_picker)

	var mode_layer := CanvasLayer.new()
	mode_layer.layer = 65
	add_child(mode_layer)
	mode_select = ModeSelect.new()
	mode_select.picked.connect(_on_mode_picked)
	mode_layer.add_child(mode_select)

	var post_layer := CanvasLayer.new()
	post_layer.layer = 100
	add_child(post_layer)
	var rect := ColorRect.new()
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pm := ShaderMaterial.new()
	pm.shader = POST_SHADER
	rect.material = pm
	post_layer.add_child(rect)
