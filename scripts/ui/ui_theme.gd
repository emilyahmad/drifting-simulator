## Shared fonts, colors and text helpers for the HUD and menus.
extends RefCounted

const AMBER := Color(1.0, 0.74, 0.18)
const RED := Color(1.0, 0.32, 0.2)
const NAVY := Color(0.05, 0.12, 0.34)
const OUTLINE := Color(0.03, 0.02, 0.02)

static var _en: Font


## One font for everything: Arial Bold, upright, smooth (it has Arabic glyphs too).
static func en() -> Font:
	if _en == null:
		var f := FontFile.new()
		f.load_dynamic_font("res://assets/fonts/ArialBold.ttf")
		f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
		f.hinting = TextServer.HINTING_NONE
		f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
		_en = f
	return _en


static func ar() -> Font:
	return en()


## Draws outlined text. anchor: "l" = pos is left edge, "c" = centre, "r" = right edge.
static func text(ci: CanvasItem, pos: Vector2, s: String, size: int, col: Color, font: Font,
		anchor := "l", outline := 4) -> void:
	const BOX := 480.0
	# All UI text is white; dark text (drawn on light plates) stays dark.
	if col.get_luminance() > 0.45:
		col = Color(1, 1, 1, col.a)
	var align := HORIZONTAL_ALIGNMENT_LEFT
	var p := pos
	if anchor == "c":
		align = HORIZONTAL_ALIGNMENT_CENTER
		p.x -= BOX * 0.5
	elif anchor == "r":
		align = HORIZONTAL_ALIGNMENT_RIGHT
		p.x -= BOX
	var w := BOX if anchor != "l" else -1.0
	if outline > 0:
		ci.draw_string_outline(font, p, s, align, w, size, outline, Color(OUTLINE, col.a))
	ci.draw_string(font, p, s, align, w, size, col)


static func width(s: String, size: int, font: Font) -> float:
	return font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


## 12345 -> "12,345"
static func fmt(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out


## 12345 -> "١٢٬٣٤٥" (Eastern Arabic numerals)
static func ar_digits(n: int) -> String:
	var out := ""
	for ch in fmt(n):
		out += "٬" if ch == "," else (char(0x0660 + int(ch)) if ch.is_valid_int() else ch)
	return out
