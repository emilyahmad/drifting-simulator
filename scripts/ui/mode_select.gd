## Launch screen: choose PC (keyboard) or Mobile (touch buttons) play.
extends Control

signal picked(mobile: bool)

const UI := preload("res://scripts/ui/ui_theme.gd")
const CHROME := preload("res://shaders/chrome_text.gdshader")
const CARD := Vector2(170, 150)
const GAP := 30.0

var W: float:
	get:
		return size.x
var H: float:
	get:
		return size.y

var _sel := 0              # 0 = PC, 1 = Mobile
var _t := 0.0
var _logo: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_logo = Label.new()
	_logo.text = "تفحيط الرياض"
	var ls := LabelSettings.new()
	ls.font = UI.en()
	ls.font_size = 44
	ls.font_color = Color.WHITE
	ls.outline_size = 8
	ls.outline_color = Color(0.06, 0.07, 0.1)
	ls.shadow_color = Color(0, 0, 0, 0.7)
	ls.shadow_offset = Vector2(3, 3)
	_logo.label_settings = ls
	var mat := ShaderMaterial.new()
	mat.shader = CHROME
	mat.set_shader_parameter("top", 10.0)
	mat.set_shader_parameter("height", 36.0)
	_logo.material = mat
	_logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_logo)


func open(prefer_mobile: bool) -> void:
	_sel = 1 if prefer_mobile else 0
	visible = true


func _card_rect(i: int) -> Rect2:
	var x0 := W * 0.5 - CARD.x - GAP * 0.5
	return Rect2(Vector2(x0 + i * (CARD.x + GAP), H * 0.5 - 40), CARD)


func _process(delta: float) -> void:
	_t += delta
	_logo.position = Vector2(W * 0.5 - _logo.size.x * 0.5, H * 0.5 - 150)
	queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_left") or event.is_action_pressed("steer_left"):
		_sel = 0
	elif event.is_action_pressed("ui_right") or event.is_action_pressed("steer_right"):
		_sel = 1
	elif event.is_action_pressed("ui_accept"):
		_pick(_sel)
	else:
		return
	get_viewport().set_input_as_handled()


func _gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseMotion or event is InputEventMouseButton):
		return
	for i in 2:
		if _card_rect(i).has_point(event.position):
			_sel = i
			if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
				_pick(i)
			return


func _pick(i: int) -> void:
	visible = false
	picked.emit(i == 1)


func _draw() -> void:
	var en := UI.en()
	var ar := UI.ar()
	draw_rect(Rect2(0, 0, W, H), Color(UI.NAVY, 0.55))
	draw_rect(Rect2(0, 0, W, 40), Color(0, 0, 0, 0.75))
	draw_rect(Rect2(0, 40, W, 2), Color(0.8, 0.83, 0.88))
	draw_rect(Rect2(0, H - 50, W, 50), Color(0, 0, 0, 0.75))
	draw_rect(Rect2(0, H - 52, W, 2), Color(0.8, 0.83, 0.88))

	UI.text(self, Vector2(W * 0.5, H * 0.5 - 56), "اختر طريقة اللعب", 15, Color.WHITE, ar, "c", 4)

	var titles := [["كمبيوتر", "لوحة المفاتيح والفأرة"], ["جوال", "أزرار اللمس"]]
	for i in 2:
		var r := _card_rect(i)
		var on := i == _sel
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.06, 0.12, 0.36, 0.92) if on else Color(0.04, 0.05, 0.12, 0.8)
		sb.border_color = UI.AMBER if on else Color(0.55, 0.7, 1.0, 0.7)
		sb.set_border_width_all(3 if on else 2)
		sb.set_corner_radius_all(8)
		sb.skew = Vector2(0.12, 0)
		if on:
			sb.shadow_color = Color(UI.AMBER, 0.25 + 0.15 * sin(_t * 4.0))
			sb.shadow_size = 8
		draw_style_box(sb, r)
		var c := r.position + Vector2(r.size.x * 0.5, 52)
		var col := Color.WHITE
		if i == 0:
			_draw_keyboard(c, col)
		else:
			_draw_phone(c, col)
		UI.text(self, r.position + Vector2(r.size.x * 0.5, 108), titles[i][0], 22, col, ar, "c", 5)
		UI.text(self, r.position + Vector2(r.size.x * 0.5, 130), titles[i][1], 11, Color(1, 1, 1, 0.8), ar, "c", 3)

	UI.text(self, Vector2(W * 0.5, H - 20), "المس أو انقر على بطاقة   ←→ + Enter", 10, Color(1, 1, 1, 0.75), ar, "c", 0)


func _draw_keyboard(c: Vector2, col: Color) -> void:
	draw_rect(Rect2(c.x - 40, c.y - 18, 80, 34), Color(col, 0.2))
	draw_rect(Rect2(c.x - 40, c.y - 18, 80, 34), col, false, 2.0)
	for row in 3:
		for k in 7:
			draw_rect(Rect2(c.x - 35 + k * 10 + row * 2, c.y - 13 + row * 9, 7, 6), col)
	draw_rect(Rect2(c.x - 20, c.y + 8, 40, 4), Color(0.05, 0.05, 0.08))


func _draw_phone(c: Vector2, col: Color) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(col, 0.2)
	sb.border_color = col
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	draw_style_box(sb, Rect2(c.x - 34, c.y - 18, 68, 36))
	draw_circle(c + Vector2(-20, 6), 6, col)
	draw_circle(c + Vector2(20, 6), 6, col)
	draw_rect(Rect2(c.x - 8, c.y - 10, 16, 2), col)
