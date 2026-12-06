## In-game HUD: drift score (top-left), live drift points (top-centre), view/pause icons
## (top-right), drift-angle meter (bottom-left), round speedometer + gear (bottom-right).
extends Control

const UI := preload("res://scripts/ui/ui_theme.gd")
## Live screen size: the render area widens/narrows to fill the window (aspect "expand").
var W: float:
	get:
		return size.x
var H: float:
	get:
		return size.y

var score := 0
var live := 0.0
var flash := 0
var flash_t := 0.0
var speed := 0.0
var angle := 0.0
var drifting := false
var gear := "N"
var boosting := false
var hint_t := 0.0
var mobile := false       # touch buttons take the corners: compact HUD, no key hints
var cinematic := false:
	set(v):
		cinematic = v
		_cine_t = 0.0
var _cine_t := 0.0
# Landmark discovery banner
var _toast_name := ""
var _toast_ar := ""
var _toast_new := false
var _toast_t := 0.0
var _toast_len := 0.0
# Stereo display (top-right, under the icons)
const STEREO_TIME := 3.5
var _np_title := ""
var _np_idx := 0
var _np_count := 0
var _np_vol := -1          # >= 0: show the volume bar instead of the track count
var _np_vol_max := 10
var _np_vol_disp := 0.0    # animated fill level, eases toward _np_vol
var _np_pop := 0.0         # 1 -> 0 pulse when the volume goes up
var _np_off := false
var _np_t := 0.0


func discover(landmark_name: String, landmark_ar: String, is_new: bool) -> void:
	_toast_name = landmark_name
	_toast_ar = landmark_ar
	_toast_new = is_new
	_toast_len = 5.5 if is_new else 2.6
	_toast_t = _toast_len


## Police pursuit: "start" lights the flashing POLICE bar, "escaped"/"caught" ends it with a note.
var pursuit := false
var _pursuit_t := 0.0


func police(state: String) -> void:
	pursuit = state == "start"
	var ar := {"start": "الشرطة تطاردك!", "escaped": "هربت من الشرطة", "caught": "أوقفتك الشرطة"}
	_toast_name = ""
	_toast_ar = ar.get(state, "")
	_toast_new = false
	_toast_len = 3.0
	_toast_t = _toast_len


func now_playing(title: String, idx: int, count: int) -> void:
	_np_title = title
	_np_idx = idx
	_np_count = count
	_np_vol = -1
	_np_off = false
	_np_t = STEREO_TIME


func show_volume(level: int, max_level: int) -> void:
	if _np_vol < 0:
		_np_vol_disp = float(level)   # bar just appeared: no sweep from nothing
	elif level > _np_vol:
		_np_pop = 1.0
	_np_vol = level
	_np_vol_max = max_level
	_np_t = STEREO_TIME


func radio_power(on: bool) -> void:
	if not on:
		_np_off = true
		_np_vol = -1
		_np_t = 1.6


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func show_hints() -> void:
	hint_t = 8.0


func _process(delta: float) -> void:
	flash_t = maxf(flash_t - delta, 0.0)
	hint_t = maxf(hint_t - delta, 0.0)
	_toast_t = maxf(_toast_t - delta, 0.0)
	_np_t = maxf(_np_t - delta, 0.0)
	_np_pop = maxf(_np_pop - delta * 3.0, 0.0)
	if _np_vol >= 0:
		_np_vol_disp = lerpf(_np_vol_disp, float(_np_vol), 1.0 - exp(-16.0 * delta))
	if cinematic:
		_cine_t += delta
	_pursuit_t += delta
	queue_redraw()


func _draw() -> void:
	var en := UI.en()
	var ar := UI.ar()
	if cinematic:
		_draw_cinematic(en, ar)
		return
	var white := Color.WHITE

	# Police pursuit: a red/blue flashing strip across the top edge.
	if pursuit:
		var red_on := fmod(_pursuit_t * 3.2, 1.0) < 0.5
		draw_rect(Rect2(0, 0, W * 0.5, 5), Color(1, 0.1, 0.1, 0.9 if red_on else 0.25))
		draw_rect(Rect2(W * 0.5, 0, W * 0.5, 5), Color(0.2, 0.35, 1, 0.25 if red_on else 0.9))
		UI.text(self, Vector2(W * 0.5, H - 70), "الشرطة", 14, Color(1, 1, 1, 0.6 + 0.4 * float(red_on)), ar, "c", 3)

	# Score
	UI.text(self, Vector2(14, 22), "النقاط", 13, white, ar)
	UI.text(self, Vector2(14, 54), UI.ar_digits(score), 32, white, en, "l", 6)

	# Live drift / banked flash
	if live > 0.5:
		UI.text(self, Vector2(W * 0.5, 20), "تفحيط", 13, white, ar, "c")
		UI.text(self, Vector2(W * 0.5, 54), "+" + UI.ar_digits(int(live)), 32, white, en, "c", 6)
	elif flash_t > 0.0:
		var a := minf(flash_t, 1.0)
		UI.text(self, Vector2(W * 0.5, 20), "تفحيط رهيب!", 13, Color(1, 1, 1, a), ar, "c")
		UI.text(self, Vector2(W * 0.5, 54), "+" + UI.ar_digits(flash), 32, Color(1, 1, 1, a), en, "c", 6)

	# Groups are laid out on the 640x448 base and shifted to their screen edge.
	var dx := W - 640.0
	var dy := H - 448.0

	if mobile:
		_draw_mobile(en, ar, dx)
		return

	# Top-right icons: camera (C) and pause (ESC)
	draw_set_transform(Vector2(dx, 0))
	draw_rect(Rect2(584, 12, 17, 13), white)
	draw_colored_polygon(PackedVector2Array([Vector2(601, 16), Vector2(609, 12), Vector2(609, 25), Vector2(601, 21)]), white)
	draw_rect(Rect2(619, 11, 5, 15), white)
	draw_rect(Rect2(627, 11, 5, 15), white)
	UI.text(self, Vector2(596, 38), "C", 9, white, en, "c", 3)
	UI.text(self, Vector2(626, 38), "Esc", 9, white, en, "c", 3)
	if _np_t > 0.0:
		_draw_stereo(en)

	# Drift angle meter
	draw_set_transform(Vector2(0, dy))
	UI.text(self, Vector2(14, 412), "زاوية التفحيط", 12, white, ar)
	const SEGS := 14
	var filled := int(round(clampf(angle / 60.0, 0.0, 1.0) * SEGS)) if drifting else 0
	for i in SEGS:
		var col := Color(1, 1, 1, 0.22)
		if i < filled:
			col = UI.RED if i >= 11 else UI.AMBER
		draw_rect(Rect2(14 + i * 17, 420, 14, 8), col)

	# Nitro (above the drift meter): lit while SHIFT is held.
	var pulse := 0.75 + 0.25 * sin(Time.get_ticks_msec() / 60.0)
	UI.text(self, Vector2(14, 376), "تسريع", 12, Color(1, 1, 1, pulse) if boosting else Color(1, 1, 1, 0.55), ar)
	UI.text(self, Vector2(250, 393), "Shift", 9, Color(1, 1, 1, 0.7), en, "l", 3)
	for i in 14:
		draw_rect(Rect2(14 + i * 17, 384, 14, 8), Color(1, 1, 1, 0.9 * pulse) if boosting else Color(1, 1, 1, 0.22))

	# Speedometer
	draw_set_transform(Vector2(dx, dy))
	var c := Vector2(578, 392)
	var r := 46.0
	var a0 := deg_to_rad(135.0)
	var a1 := deg_to_rad(405.0)
	var t := clampf(speed / 300.0, 0.0, 1.0)
	draw_arc(c, r, a0, a1, 40, Color(0, 0, 0, 0.45), 9.0)
	draw_arc(c, r, a0, a1, 40, Color(1, 1, 1, 0.3), 3.0)
	if t > 0.005:
		draw_arc(c, r, a0, lerpf(a0, a1, t), 40, UI.RED if t > 0.8 else UI.AMBER, 5.0)
	for i in 11:
		var ang := lerpf(a0, a1, i / 10.0)
		var dir := Vector2(cos(ang), sin(ang))
		var major := i % 2 == 0
		draw_line(c + dir * (r - (7.0 if major else 4.0)), c + dir * (r + 1.0), UI.RED if i >= 9 else white, 2.0)
	UI.text(self, c + Vector2(2, 8), UI.ar_digits(int(speed)), 28, white, en, "c", 5)
	UI.text(self, c + Vector2(0, 30), "كم/س", 10, white, ar, "c", 3)
	draw_rect(Rect2(c.x - 50, c.y + 20, 16, 18), UI.AMBER)
	UI.text(self, Vector2(c.x - 42, c.y + 34), gear, 14, Color(0.08, 0.06, 0.04), en, "c", 0)

	draw_set_transform(Vector2.ZERO)
	if _toast_t > 0.0:
		_draw_toast(en, ar)

	if hint_t > 0.0:
		draw_set_transform(Vector2(0, dy))
		var a := minf(hint_t, 1.0) * 0.85
		UI.text(self, Vector2(W * 0.5, 328), "قيادة WASD   الكاميرا ←↑↓→   تقريب -/+   فرامل اليد Space   تسريع Shift", 10, Color(1, 1, 1, a), ar, "c", 3)
		UI.text(self, Vector2(W * 0.5, 344), "بوق H   مسح X   المنظور C   إعادة R/V   الراديو M   قائمة الأغاني Q   الصوت [/]", 10, Color(1, 1, 1, a), ar, "c", 3)
		draw_set_transform(Vector2.ZERO)


## Mobile layout: the corners belong to the touch buttons, so speed + gear sit small at
## bottom-centre and the stereo LCD drops just under the top-right buttons.
func _draw_mobile(en: Font, ar: Font, dx: float) -> void:
	var white := Color.WHITE
	if _np_t > 0.0:
		draw_set_transform(Vector2(dx, 10))
		_draw_stereo(en)
	draw_set_transform(Vector2.ZERO)
	var c := Vector2(W * 0.5, H - 30)
	var t := clampf(speed / 300.0, 0.0, 1.0)
	draw_arc(c, 26, deg_to_rad(150), deg_to_rad(390), 28, Color(0, 0, 0, 0.45), 6.0)
	if t > 0.005:
		draw_arc(c, 26, deg_to_rad(150), lerpf(deg_to_rad(150), deg_to_rad(390), t), 28, UI.RED if t > 0.8 else UI.AMBER, 3.0)
	UI.text(self, c + Vector2(0, 6), UI.ar_digits(int(speed)), 18, white, en, "c", 4)
	UI.text(self, c + Vector2(0, 18), "كم/س", 7, white, ar, "c", 2)
	draw_rect(Rect2(c.x + 30, c.y - 4, 14, 16), UI.AMBER)
	UI.text(self, Vector2(c.x + 37, c.y + 9), gear, 12, Color(0.08, 0.06, 0.04), en, "c", 0)
	if drifting:
		UI.text(self, c + Vector2(0, -32), UI.ar_digits(int(angle)) + "°", 12, UI.RED if angle > 47.0 else UI.AMBER, en, "c", 3)
	if _toast_t > 0.0:
		_draw_toast(en, ar)
	if hint_t > 0.0:
		var a := minf(hint_t, 1.0) * 0.85
		UI.text(self, Vector2(W * 0.5, H * 0.5 + 40), "الأزرار تختفي عند الخمول - المس المكان لإظهارها   اسحب الشاشة للنظر", 10, Color(1, 1, 1, a), ar, "c", 3)


## Car-stereo head unit: amber LCD with the track name, track count or volume bar.
## Drawn in the top-right group's 640-wide space (caller sets the transform).
func _draw_stereo(en: Font) -> void:
	var a := minf(clampf((STEREO_TIME - _np_t) / 0.15, 0.0, 1.0), clampf(_np_t / 0.5, 0.0, 1.0))
	var box := Rect2(446, 48, 186, 34)
	draw_rect(box, Color(0.04, 0.05, 0.12, 0.82 * a))
	draw_rect(box, Color(UI.AMBER, 0.6 * a), false, 1.0)
	var amber := Color(UI.AMBER, a)
	# Music note icon
	draw_circle(Vector2(456, 70), 3.5, amber)
	draw_rect(Rect2(458.5, 55, 1.5, 15), amber)
	draw_line(Vector2(459, 55), Vector2(465, 59), amber, 2.0)
	if _np_off:
		UI.text(self, Vector2(472, 70), "الراديو مغلق", 12, amber, en, "l", 3)
		return
	var title := _np_title
	while title.length() > 4 and UI.width(title, 11, en) > 150.0:
		title = title.substr(0, title.length() - 2)
	if title != _np_title:
		title += "…"
	UI.text(self, Vector2(470, 63), title, 11, amber, en, "l", 3)
	if _np_vol >= 0:
		UI.text(self, Vector2(470, 77), "الصوت", 9, Color(1, 1, 1, 0.8 * a), en, "l", 2)
		for i in _np_vol_max:
			var fill := clampf(_np_vol_disp - i, 0.0, 1.0)
			var lit := Color(1, 1, 1, a) if (_np_pop > 0.0 and i == _np_vol - 1) else amber
			var grow := 3.0 * _np_pop if i < _np_vol else 0.0   # lit bars rise briefly
			draw_rect(Rect2(492 + i * 9, 70, 7, 6), Color(1, 1, 1, 0.2 * a))
			if fill > 0.0:
				draw_rect(Rect2(492 + i * 9, 76.0 - (6.0 + grow) * fill, 7, (6.0 + grow) * fill), lit)
	else:
		UI.text(self, Vector2(470, 77), UI.ar_digits(_np_idx + 1) + " / " + UI.ar_digits(_np_count), 9, Color(1, 1, 1, 0.8 * a), en, "l", 2)


## Slanted banner that slides in from the left and fades out.
func _draw_toast(en: Font, ar: Font) -> void:
	var age := _toast_len - _toast_t
	var slide := 1.0 - pow(1.0 - clampf(age / 0.35, 0.0, 1.0), 3.0)
	var a := minf(clampf(age / 0.2, 0.0, 1.0), clampf(_toast_t / 0.6, 0.0, 1.0))
	var cx := W * 0.5 - (1.0 - slide) * 120.0
	var top := 96.0
	var h := 62.0 if _toast_new else 40.0
	var half := 200.0 if _toast_new else 150.0
	var band := PackedVector2Array([
		Vector2(cx - half + 14, top), Vector2(cx + half + 14, top),
		Vector2(cx + half - 14, top + h), Vector2(cx - half - 14, top + h)])
	draw_colored_polygon(band, Color(0.04, 0.05, 0.12, 0.82 * a))
	draw_line(band[0], band[1], Color(UI.AMBER, a), 2.0)
	draw_line(band[3], band[2], Color(UI.AMBER, a), 2.0)
	# Compass-star icon
	var ic := Vector2(cx - half + 30, top + h * 0.5)
	draw_colored_polygon(PackedVector2Array([ic + Vector2(0, -9), ic + Vector2(3, -3), ic + Vector2(9, 0),
			ic + Vector2(3, 3), ic + Vector2(0, 9), ic + Vector2(-3, 3), ic + Vector2(-9, 0), ic + Vector2(-3, -3)]), Color(UI.AMBER, a))
	var white := Color(1, 1, 1, a)
	if _toast_new:
		UI.text(self, Vector2(cx, top + 17), "اكتشاف معلم جديد!", 12, white, ar, "c", 3)
		UI.text(self, Vector2(cx, top + 45), _toast_ar, 22, white, ar, "c", 5)
	else:
		UI.text(self, Vector2(cx, top + 26), _toast_ar, 16, white, ar, "c", 4)


## Drone-shot overlay: letterbox bars slide in, banner on top, skip hint.
func _draw_cinematic(en: Font, ar: Font) -> void:
	var bar := 44.0 * smoothstep(0.0, 0.4, _cine_t)
	draw_rect(Rect2(0, 0, W, bar), Color.BLACK)
	draw_rect(Rect2(0, H - bar, W, bar), Color.BLACK)
	if _toast_t > 0.0:
		_draw_toast(en, ar)
	var a := clampf((_cine_t - 0.8) / 0.4, 0.0, 1.0) * 0.85
	UI.text(self, Vector2(W - 14, H - 16), "المس للتخطي" if mobile else "Space للتخطي", 11, Color(1, 1, 1, a), ar, "r", 0)
