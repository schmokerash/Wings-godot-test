class_name IconBtn
extends Button
## A square gold-edged button that draws its own icon (pause bars, up / down triangles),
## so it never depends on a font having the glyph.

enum Icon { PAUSE, UP, DOWN, NONE }

var icon_kind := Icon.NONE
var icon_col := Color("#f0d07a")


func _init(k := Icon.NONE, sz := Vector2(44, 44), deep := false) -> void:
	icon_kind = k
	custom_minimum_size = sz
	WOB.icon_button_styles(self)
	if deep:
		# the dashboard pause button: dark brown gradient, 2 px brass edge
		var s := WOB.box(Color("#2a1a0e"), WOB.GOLD, 2)
		add_theme_stylebox_override("normal", s)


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
