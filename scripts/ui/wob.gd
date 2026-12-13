class_name WOB
extends RefCounted
## Shared look for the UI: the HD edition's 1926 palette, fonts and panel styles.
## Sizes are the HD game's CSS pixels at phone size (the project canvas is 960 x 432).

const INK := Color("#1b1410")
const CREAM := Color("#f2e6c9")
const PAPER := Color("#efe4c8")
const GOLD := Color("#c9a54a")
const GOLD2 := Color("#e8c96a")
const BRASS := Color("#b0802e")
const RED := Color("#8c2f1f")
const GREEN := Color("#2f5b3e")
const TEAL := Color("#2f9a92")
const DARK := Color("#120c08")
const FLAP_TEXT := Color("#f6ecd4")
const COMBO := Color("#ffd77a")
const TUNE := Color("#e8c878")

static var _fonts := {}


## deco = Limelight (titles, numbers), type = Special Elite (typewriter body), menu = Josefin Sans semibold
static func font(kind: String, spacing_em := 0.0, size_hint := 16) -> Font:
	var key := "%s|%.3f|%d" % [kind, spacing_em, size_hint]
	if _fonts.has(key):
		return _fonts[key]
	var path: String = {
		"deco": "res://assets/fonts/Limelight.woff2",
		"type": "res://assets/fonts/SpecialElite.woff2",
		"menu": "res://assets/fonts/JosefinSans-SemiBold.woff2",
		"menu_bold": "res://assets/fonts/JosefinSans-Bold.woff2",
		"menu_regular": "res://assets/fonts/JosefinSans-Regular.woff2",
	}[kind]
	var base := load(path) as FontFile
	var f: Font = base
	if spacing_em != 0.0:
		var v := FontVariation.new()
		v.base_font = base
		v.spacing_glyph = roundi(spacing_em * size_hint)
		f = v
	_fonts[key] = f
	return f


static func label(text: String, kind: String, size: int, col: Color, spacing_em := 0.0) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font(kind, spacing_em, size))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## text-shadow: 0 1px 0 #000 (the dashboard's engraved look)
static func engrave(l: Label, dy := 1, col := Color(0, 0, 0, 1)) -> Label:
	l.add_theme_color_override("font_shadow_color", col)
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", dy)
	return l


static func box(bg: Color, border := Color(0, 0, 0, 0), bw := 0, radius := 0, pad := 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(pad)
	s.anti_aliasing = true
	return s


## The dark, gold-edged icon button (.iconbtn).
static func icon_button_styles(b: Button) -> void:
	var n := box(Color("#120c08d0"), GOLD, 2)
	var h := box(Color("#2a1a0ed8"), GOLD2, 2)
	var p := box(Color("#3a2414"), GOLD2, 2)
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", p)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.focus_mode = Control.FOCUS_NONE


# ---------------------------------------------------------------- menu pieces (HD .card, .btn, h2, .sub, .orn, .paper)

## The dark gold-framed card: 2 px gold border and a 1 px gold line inset 9 px.
class Card extends PanelContainer:
	func _init(pad_x := 32, pad_y := 22) -> void:
		var s := StyleBoxFlat.new()
		s.bg_color = Color("#181009f4")
		s.border_color = WOB.GOLD
		s.set_border_width_all(2)
		s.content_margin_left = pad_x
		s.content_margin_right = pad_x
		s.content_margin_top = pad_y
		s.content_margin_bottom = pad_y
		s.shadow_color = Color(0, 0, 0, 0.7)
		s.shadow_size = 20
		s.shadow_offset = Vector2(0, 10)
		add_theme_stylebox_override("panel", s)

	func _draw() -> void:
		draw_rect(Rect2(Vector2(9, 9), size - Vector2(18, 18)), WOB.GOLD, false, 1.0)


## The newspaper sheet (results, logbook): cream paper with a fine dot screen.
class Paper extends PanelContainer:
	func _init() -> void:
		var s := StyleBoxFlat.new()
		s.bg_color = Color("#efe4c8")
		s.border_color = Color("#8a7a5a")
		s.set_border_width_all(1)
		s.content_margin_left = 24
		s.content_margin_right = 24
		s.content_margin_top = 14
		s.content_margin_bottom = 14
		s.shadow_color = Color(0, 0, 0, 0.8)
		s.shadow_size = 24
		s.shadow_offset = Vector2(0, 10)
		add_theme_stylebox_override("panel", s)

	func _draw() -> void:
		var c := Color(0, 0, 0, 0.035)
		var y := 2.0
		while y < size.y:
			var x := 2.0
			while x < size.x:
				draw_rect(Rect2(x, y, 1, 1), c)
				x += 4
			y += 4


## .btn: transparent with a gold edge; .primary / .sel filled gold with ink text. Josefin Sans, spaced capitals.
static func btn(text: String, cb: Callable, primary := false, fs := 13) -> Button:
	var b := Button.new()
	b.text = text.to_upper()
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", font("menu", 0.11, fs))
	b.add_theme_font_size_override("font_size", fs)
	style_btn(b, primary)
	if cb.is_valid():
		b.pressed.connect(cb)
	return b


static func style_btn(b: Button, primary: bool) -> void:
	var n := box(GOLD if primary else Color(0, 0, 0, 0), GOLD, 2)
	n.content_margin_left = 16
	n.content_margin_right = 16
	n.content_margin_top = 8
	n.content_margin_bottom = 6
	var h := n.duplicate() as StyleBoxFlat
	h.bg_color = GOLD2 if primary else Color(0.79, 0.65, 0.29, 0.2)
	var d := n.duplicate() as StyleBoxFlat
	d.bg_color = Color(n.bg_color, n.bg_color.a * 0.35)
	d.border_color = Color(GOLD, 0.35)
	for k in ["normal", "focus"]:
		b.add_theme_stylebox_override(k, n)
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", h)
	b.add_theme_stylebox_override("disabled", d)
	var fc := INK if primary else CREAM
	b.add_theme_color_override("font_color", fc)
	b.add_theme_color_override("font_hover_color", INK if primary else Color.WHITE)
	b.add_theme_color_override("font_pressed_color", INK if primary else Color.WHITE)
	b.add_theme_color_override("font_focus_color", fc)
	b.add_theme_color_override("font_disabled_color", Color(fc, 0.4))


static func h2(text: String, fs := 30) -> Label:
	var l := label(text, "deco", fs, GOLD2, 0.1)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


static func sub(text: String, fs := 12) -> Label:
	var l := label(text, "type", fs, Color(CREAM, 0.85), 0.12)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


static func orn() -> Label:
	var l := label("◆ ◇ ◆", "type", 13, GOLD, 0.4)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


static func note(text: String) -> Label:
	var l := label(text, "type", 11, Color(CREAM, 0.75))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 420
	return l


static func lbl(text: String) -> Label:
	var l := label(text, "type", 11, GOLD, 0.2)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l
