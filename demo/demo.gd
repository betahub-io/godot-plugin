extends Node2D
## A stand-in game for trying the addon: something moving, and the key that opens the report form.

const SPEED_DEGREES := 90.0
const BACKGROUND := Color(0.16, 0.22, 0.28)
const BOX_COLOR := Color(0.95, 0.55, 0.25)
const BOX_SIZE := Vector2(160, 160)

var _box: ColorRect


func _ready() -> void:
	var background := ColorRect.new()
	background.color = BACKGROUND
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	var layer := CanvasLayer.new()
	layer.layer = -1
	layer.add_child(background)
	add_child(layer)
	_box = ColorRect.new()
	_box.color = BOX_COLOR
	_box.size = BOX_SIZE
	_box.pivot_offset = BOX_SIZE / 2.0
	add_child(_box)
	var hint := Label.new()
	hint.text = "Press F12 to report a bug (the BetaHub addon's demo)"
	hint.position = Vector2(40, 40)
	hint.add_theme_font_size_override("font_size", 28)
	add_child(hint)
	print("Demo started")


func _process(delta: float) -> void:
	_box.position = get_viewport_rect().size / 2.0 - BOX_SIZE / 2.0
	_box.rotation_degrees += SPEED_DEGREES * delta
