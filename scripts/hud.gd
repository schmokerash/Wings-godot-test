class_name Hud
extends CanvasLayer
## The 2D layer over the game: the in-flight instruments (FlightHud) and every menu screen (Screens).

var flight: FlightHud
var screens: Screens
var fps_label: Label


func _ready() -> void:
	layer = 10
	flight = FlightHud.new()
	add_child(flight)
	flight.visible = false
	screens = Screens.new()
	add_child(screens)
	fps_label = WOB.label("", "type", 11, Color.WHITE)
	fps_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	fps_label.offset_top = 90
	fps_label.offset_left = -40
	fps_label.offset_right = 40
	fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fps_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	fps_label.visible = false
	add_child(fps_label)


func update_fps() -> void:
	if fps_label.visible:
		fps_label.text = "%d fps" % Engine.get_frames_per_second()


func pop(text: String, style := "") -> void:
	flight.pop(text, style)


func set_flight_visible(on: bool) -> void:
	flight.visible = on
