## Song list: opens on Q. A vertical, stepped list like the start menu; the game pauses behind it
## (the radio keeps playing). Up/down (W/S, arrows or mouse wheel) to move, Enter or a click to
## play, Q / Esc to close.
extends Control

signal picked(index: int)

const UI := preload("res://scripts/ui/ui_theme.gd")
const ROWS := 9
const ROW_STEP := 30.0
const LIST_Y := 96.0

var W: float:
	get:
		return size.x
var H: float:
	get:
		return size.y

var radio
var _titles: Array[String] = []
var _sel := 0
var _t := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


func is_open() -> bool:
	return visible


func open() -> void:
	if radio == null or not radio.has_tracks():
		return
	_titles.clear()
	for t in radio.tracks:
		_titles.append(t.title)
	_sel = clampi(radio.index, 0, _titles.size() - 1)
	visible = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	get_tree().paused = true


func close() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	get_tree().paused = false


func _first() -> int:
	return clampi(_sel - ROWS / 2, 0, maxi(_titles.size() - ROWS, 0))


func _row_pos(row: int) -> Vector2:
	return Vector2(112 - row * 9 + (12 if _first() + row == _sel else 0), LIST_Y + 22 + row * ROW_STEP)


func _process(delta: float) -> void:
	if visible:
		_t += delta
		queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_up", true) or event.is_action_pressed("throttle", true):
		_sel = wrapi(_sel - 1, 0, _titles.size())
	elif event.is_action_pressed("ui_down", true) or event.is_action_pressed("brake", true):
		_sel = wrapi(_sel + 1, 0, _titles.size())
	elif event.is_action_pressed("ui_accept"):
		_pick(_sel)
	elif event.is_action_pressed("ui_cancel") or event.is_action_pressed("quit") or event.is_action_pressed("radio_list"):
		close()
	else:
		return
	get_viewport().set_input_as_handled()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_sel = maxi(_sel - 1, 0)
			return
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_sel = mini(_sel + 1, _titles.size() - 1)
			return
	if event is InputEventMouseMotion or event is InputEventMouseButton:
		var first := _first()
		for row in mini(ROWS, _titles.size()):
			var p := _row_pos(row)
			if Rect2(p.x - 20, p.y - 22, 380, 28).has_point(event.position):
				_sel = first + row
				if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
					_pick(_sel)
				return
		# Tapping outside the list closes it.
		if event is InputEventMouseButton and event.pressed and event.position.x > 470:
			close()


func _pick(i: int) -> void:
	close()
	picked.emit(i)


func _draw() -> void:
	var en := UI.en()
	draw_rect(Rect2(0, 0, W, H), Color(0, 0, 0, 0.7))
	draw_polygon(PackedVector2Array([Vector2(0, 44), Vector2(470, 44), Vector2(370, H - 52), Vector2(0, H - 52)]),
			PackedColorArray([Color(UI.NAVY, 0.94), Color(UI.NAVY, 0.0), Color(UI.NAVY, 0.0), Color(UI.NAVY, 0.94)]))
	draw_rect(Rect2(0, 0, W, 40), Color(0, 0, 0, 0.75))
	draw_rect(Rect2(0, 40, W, 2), Color(0.8, 0.83, 0.88))
	draw_rect(Rect2(0, H - 50, W, 50), Color(0, 0, 0, 0.75))
	draw_rect(Rect2(0, H - 52, W, 2), Color(0.8, 0.83, 0.88))
	UI.text(self, Vector2(W - 16, 27), "قائمة الأغاني", 18, Color.WHITE, en, "r", 0)
	UI.text(self, Vector2(16, 27), UI.ar_digits(_sel + 1) + " / " + UI.ar_digits(_titles.size()), 12, Color(1, 1, 1, 0.8), en, "l", 0)

	var first := _first()
	for row in mini(ROWS, _titles.size()):
		var i := first + row
		var p := _row_pos(row)
		var on := i == _sel
		var col := Color.WHITE if on else Color(1, 1, 1, 0.78)
		if on:
			draw_colored_polygon(PackedVector2Array([p + Vector2(-20, -14), p + Vector2(-8, -8), p + Vector2(-20, -2)]), Color.WHITE)
		var x := p.x
		# Playing now: little equaliser bars.
		if radio != null and radio.on and i == radio.index:
			for b in 3:
				var h := 4.0 + 8.0 * absf(sin(_t * (5.0 + b * 2.3) + b))
				draw_rect(Rect2(x + b * 5, p.y - h, 3, h), Color.WHITE)
			x += 22
		var title: String = _titles[i]
		while title.length() > 4 and UI.width(title, 18 if on else 16, en) > 330.0:
			title = title.substr(0, title.length() - 2)
		if title != _titles[i]:
			title += "…"
		UI.text(self, Vector2(x, p.y), title, 18 if on else 16, col, en, "l", 4 if on else 3)
	if first > 0:
		draw_colored_polygon(PackedVector2Array([Vector2(40, LIST_Y - 4), Vector2(52, LIST_Y - 4), Vector2(46, LIST_Y - 12)]), Color(1, 1, 1, 0.7))
	if first + ROWS < _titles.size():
		var by := LIST_Y + 22 + ROWS * ROW_STEP - 12
		draw_colored_polygon(PackedVector2Array([Vector2(20, by), Vector2(32, by), Vector2(26, by + 8)]), Color(1, 1, 1, 0.7))
	UI.text(self, Vector2(W * 0.5, H - 20), "↑↓ تنقل    Enter تشغيل    Q رجوع", 11, Color(1, 1, 1, 0.85), en, "c", 0)
