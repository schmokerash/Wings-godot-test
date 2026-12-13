class_name IconBtn
extends Button
## A square gold-edged button that draws its own icon (pause bars, up / down triangles),
## so it never depends on a font having the glyph.

enum Icon { PAUSE, UP, DOWN, NONE }

var icon_kind := Icon.NONE
var icon_col := Color("#f0d07a")


func _init(k := Icon.NONE, sz := Vector2(44, 44), _deep := false) -> void:
	icon_kind = k
	custom_minimum_size = sz
	# a polished brass push-button (assets/ui/brass_bar.png) with a dark engraved icon
	var tex: Texture2D = load("res://assets/ui/brass_bar.png")
	var n := StyleBoxTexture.new()
	n.texture = tex
	n.set_texture_margin_all(10)
	var p := n.duplicate() as StyleBoxTexture
	p.modulate_color = Color(0.72, 0.66, 0.58)
	var h := n.duplicate() as StyleBoxTexture
	h.modulate_color = Color(1.1, 1.08, 1.0)
	add_theme_stylebox_override("normal", n)
	add_theme_stylebox_override("hover", h)
	add_theme_stylebox_override("pressed", p)
	add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	focus_mode = Control.FOCUS_NONE
	icon_col = Color("#2a1c0a")


func _draw() -> void:
	var c := size * 0.5
	var u := minf(size.x, size.y)
	match icon_kind:
		Icon.PAUSE:
			var w := u * 0.13
			var h := u * 0.42
			draw_rect(Rect2(c + Vector2(-w * 1.55, -h * 0.5), Vector2(w, h)), icon_col)
			draw_rect(Rect2(c + Vector2(w * 0.55, -h * 0.5), Vector2(w, h)), icon_col)
		Icon.UP:
			var s := u * 0.2
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, -s), c + Vector2(s, s * 0.8), c + Vector2(-s, s * 0.8)]), icon_col)
		Icon.DOWN:
			var s := u * 0.2
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, s), c + Vector2(s, -s * 0.8), c + Vector2(-s, -s * 0.8)]), icon_col)
