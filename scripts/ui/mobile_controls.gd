## Touch controls for Mobile play: four auto-hiding button groups (steering, pedals,
## system, music) placed for phone thumbs, plus one-finger drag on empty screen to look.
## Buttons fire the same input actions as the keyboard, via Input.parse_input_event().
extends Control

signal look(delta: Vector2)

const UI := preload("res://scripts/ui/ui_theme.gd")
const HIDE_AFTER := 3.5     # s without a touch before a group fades out
const FADE := 0.3           # fade in/out time (s)
const LOOK_SCALE := 0.012   # rad per pixel of one-finger drag

var W: float:
	get:
		return size.x
var H: float:
	get:
		return size.y

var boosting := false
var active := false

## Zone: name, anchor (tl/tr/bl/br on the 640x448 base), touch area, drive (a touch on a
## hidden drive zone still presses), roll (a finger may slide between its buttons),
## buttons. Button: action, icon, circle centre + radius, or rect.
var _zones: Array = []
var _fingers := {}          # touch index -> {"zone": int (-1 = look), "btn": int}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	_zones = [
		{"name": "steer", "anchor": "bl", "area": Rect2(0, 300, 220, 148), "drive": true, "roll": true, "buttons": [
			{"action": "steer_left", "icon": "left", "c": Vector2(56, 384), "r": 36.0},
			{"action": "steer_right", "icon": "right", "c": Vector2(144, 384), "r": 36.0},
		]},
		{"name": "pedals", "anchor": "br", "area": Rect2(400, 270, 240, 178), "drive": true, "roll": true, "buttons": [
			{"action": "throttle", "icon": "GAS", "rect": Rect2(576, 318, 54, 116)},
			{"action": "brake", "icon": "BRAKE", "rect": Rect2(514, 372, 54, 62)},
			{"action": "handbrake", "icon": "DRIFT", "c": Vector2(458, 404), "r": 28.0},
			{"action": "rocket", "icon": "rocket", "c": Vector2(541, 334), "r": 22.0},
			{"action": "honk", "icon": "HORN", "c": Vector2(474, 344), "r": 17.0},
		]},
		{"name": "system", "anchor": "tr", "area": Rect2(476, 0, 164, 58), "drive": false, "roll": false, "buttons": [
			{"action": "quit", "icon": "pause", "c": Vector2(616, 26), "r": 16.0},
			{"action": "toggle_view", "icon": "view", "c": Vector2(578, 26), "r": 16.0},
			{"action": "reset_car", "icon": "reset", "c": Vector2(540, 26), "r": 16.0},
			{"action": "wipe", "icon": "wipe", "c": Vector2(502, 26), "r": 16.0},
		]},
		{"name": "music", "anchor": "tl", "area": Rect2(0, 64, 214, 50), "drive": false, "roll": false, "buttons": [
			{"action": "radio_toggle", "icon": "power", "c": Vector2(28, 88), "r": 15.0},
			{"action": "radio_list", "icon": "list", "c": Vector2(66, 88), "r": 15.0},
			{"action": "radio_vol_down", "icon": "vol-", "c": Vector2(104, 88), "r": 15.0},
			{"action": "radio_vol_up", "icon": "vol+", "c": Vector2(142, 88), "r": 15.0},
		]},
	]
	for z in _zones:
		z["alpha"] = 0.0
		z["idle"] = 0.0
		z["held"] = 0          # fingers currently in this zone
		for b in z["buttons"]:
			b["down"] = 0


## Show/hide the whole overlay. Turning it off lets go of everything held.
func set_active(on: bool) -> void:
	if not on:
		release_all()
	elif not active:
		for z in _zones:
			z["idle"] = 0.0
			z["alpha"] = 1.0
	active = on
	visible = on


func release_all() -> void:
	for idx in _fingers.keys():
		_finger_up(idx)
	_fingers.clear()


func _offset(z: Dictionary) -> Vector2:
	var a: String = z["anchor"]
	return Vector2(W - 640.0 if a[1] == "r" else 0.0, H - 448.0 if a[0] == "b" else 0.0)


func _zone_at(pos: Vector2) -> int:
	for i in _zones.size():
		var z: Dictionary = _zones[i]
		if (z["area"] as Rect2).has_point(pos - _offset(z)):
			return i
	return -1


func _button_at(zi: int, pos: Vector2) -> int:
	var z: Dictionary = _zones[zi]
	var p: Vector2 = pos - _offset(z)
	var best := -1
	var best_d := INF
	for i in z["buttons"].size():
		var b: Dictionary = z["buttons"][i]
		var d: float
		if b.has("rect"):
			var r: Rect2 = b["rect"]
			if r.grow(6).has_point(p):
				d = 0.0
			else:
				continue
		else:
			d = p.distance_to(b["c"])
			if d > b["r"] + 8.0:
				continue
		if d < best_d:
			best_d = d
			best = i
	return best


func _send(action: String, pressed: bool) -> void:
	var e := InputEventAction.new()
	e.action = action
	e.pressed = pressed
	e.strength = 1.0 if pressed else 0.0
	Input.parse_input_event(e)


func _press(zi: int, bi: int) -> void:
	var b: Dictionary = _zones[zi]["buttons"][bi]
	b["down"] += 1
	if b["down"] == 1:
		_send(b["action"], true)


func _release(zi: int, bi: int) -> void:
	var b: Dictionary = _zones[zi]["buttons"][bi]
	b["down"] = maxi(b["down"] - 1, 0)
	if b["down"] == 0:
		_send(b["action"], false)


func _finger_up(idx: int) -> void:
	var f: Dictionary = _fingers.get(idx, {})
	if f.is_empty():
		return
	var zi: int = f["zone"]
	if zi >= 0:
		if f["btn"] >= 0:
			_release(zi, f["btn"])
		_zones[zi]["held"] = maxi(_zones[zi]["held"] - 1, 0)
		_zones[zi]["idle"] = 0.0
	_fingers.erase(idx)


func _input(event: InputEvent) -> void:
	if not active:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			var zi := _zone_at(event.position)
			var f := {"zone": zi, "btn": -1}
			if zi >= 0:
				var z: Dictionary = _zones[zi]
				var was_hidden: bool = z["idle"] > HIDE_AFTER
				z["idle"] = 0.0
				z["held"] += 1
				# Hidden drive controls still respond; hidden extras only wake up.
				if z["drive"] or not was_hidden:
					var bi := _button_at(zi, event.position)
					if bi >= 0:
						f["btn"] = bi
						_press(zi, bi)
			_fingers[event.index] = f
		else:
			_finger_up(event.index)
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var f: Dictionary = _fingers.get(event.index, {})
		if f.is_empty():
			return
		var zi: int = f["zone"]
		if zi < 0:
			look.emit(event.relative * LOOK_SCALE)
		else:
			var z: Dictionary = _zones[zi]
			z["idle"] = 0.0
			if z["roll"]:
				var bi := _button_at(zi, event.position)
				if bi != f["btn"]:
					if f["btn"] >= 0:
						_release(zi, f["btn"])
					if bi >= 0:
						_press(zi, bi)
					f["btn"] = bi
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not active:
		return
	for z in _zones:
		if z["held"] > 0:
			z["idle"] = 0.0
		else:
			z["idle"] += delta
		var target := 0.0 if z["idle"] > HIDE_AFTER else 1.0
		z["alpha"] = move_toward(z["alpha"], target, delta / FADE)
	queue_redraw()


# --- Drawing -----------------------------------------------------------------

func _draw() -> void:
	var en := UI.en()
	for z in _zones:
		var a: float = z["alpha"]
		if a <= 0.01:
			continue
		draw_set_transform(_offset(z))
		for b in z["buttons"]:
			_draw_button(b, a, en)
	draw_set_transform(Vector2.ZERO)


func _draw_button(b: Dictionary, a: float, en: Font) -> void:
	var down: bool = b["down"] > 0
	var bg := Color(UI.AMBER, 0.55 * a) if down else Color(0.04, 0.05, 0.12, 0.5 * a)
	var rim := Color(UI.AMBER, 0.95 * a) if down else Color(1, 1, 1, 0.55 * a)
	var fg := Color(1, 1, 1, a)
	var c: Vector2
	if b.has("rect"):
		var r: Rect2 = b["rect"]
		var sb := StyleBoxFlat.new()
		sb.bg_color = bg
		sb.border_color = rim
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(12)
		draw_style_box(sb, r)
		c = r.get_center()
	else:
		c = b["c"]
		draw_circle(c, b["r"], bg)
		draw_arc(c, b["r"], 0, TAU, 32, rim, 2.0)
	var icon: String = b["icon"]
	match icon:
		"left", "right":
			var s := -1.0 if icon == "left" else 1.0
			draw_colored_polygon(PackedVector2Array([c + Vector2(14 * s, 0), c + Vector2(-9 * s, -14), c + Vector2(-9 * s, 14)]), fg)
		"rocket":
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, -11), c + Vector2(5, -2), c + Vector2(5, 7), c + Vector2(-5, 7), c + Vector2(-5, -2)]), fg)
			draw_colored_polygon(PackedVector2Array([c + Vector2(-3, 8), c + Vector2(3, 8), c + Vector2(0, 13)]), Color(UI.RED, a))
		"pause":
			draw_rect(Rect2(c.x - 6, c.y - 7, 4, 14), fg)
			draw_rect(Rect2(c.x + 2, c.y - 7, 4, 14), fg)
		"view":
			draw_rect(Rect2(c.x - 9, c.y - 5, 12, 10), fg)
			draw_colored_polygon(PackedVector2Array([c + Vector2(3, -2), c + Vector2(9, -6), c + Vector2(9, 6), c + Vector2(3, 2)]), fg)
		"reset":
			draw_arc(c, 7, deg_to_rad(-60), deg_to_rad(220), 16, fg, 2.0)
			var tip := c + Vector2(cos(deg_to_rad(-60)), sin(deg_to_rad(-60))) * 7
			draw_colored_polygon(PackedVector2Array([tip + Vector2(-4, -3), tip + Vector2(4, -1), tip + Vector2(-1, 5)]), fg)
		"wipe":
			draw_arc(c + Vector2(0, 7), 12, deg_to_rad(200), deg_to_rad(340), 12, Color(1, 1, 1, 0.5 * a), 1.5)
			draw_line(c + Vector2(0, 7), c + Vector2(6, -6), fg, 2.0)
		"power":
			draw_arc(c, 7, deg_to_rad(-55), deg_to_rad(235), 16, fg, 2.0)
			draw_line(c + Vector2(0, -9), c + Vector2(0, -1), fg, 2.0)
		"list":
			for ly in [-6, 0, 6]:
				draw_line(c + Vector2(-7, ly), c + Vector2(7, ly), fg, 2.0)
		"prev", "next":
			var s := -1.0 if icon == "prev" else 1.0
			draw_colored_polygon(PackedVector2Array([c + Vector2(4 * s, 0), c + Vector2(-5 * s, -6), c + Vector2(-5 * s, 6)]), fg)
			draw_rect(Rect2(c.x + (4 if s > 0 else -6), c.y - 6, 2, 12), fg)
		"vol-", "vol+":
			draw_colored_polygon(PackedVector2Array([c + Vector2(-8, -3), c + Vector2(-4, -3), c + Vector2(1, -7), c + Vector2(1, 7), c + Vector2(-4, 3), c + Vector2(-8, 3)]), fg)
			draw_line(c + Vector2(4, 0), c + Vector2(10, 0), fg, 2.0)
			if icon == "vol+":
				draw_line(c + Vector2(7, -3), c + Vector2(7, 3), fg, 2.0)
		_:
			var label: String = {"GAS": "بنزين", "BRAKE": "فرامل", "DRIFT": "تفحيط", "HORN": "بوق"}.get(icon, icon)
			var fs := 11 if label.length() > 4 else (12 if label.length() > 3 else 13)
			if icon == "HORN":
				fs = 10
			UI.text(self, c + Vector2(0, fs * 0.38), label, fs, fg, en, "c", 3)


