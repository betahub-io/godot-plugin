extends RefCounted
## What the report screen's code does to the nodes of a generated scene: UMG's visibility, render
## opacity, size overrides, slots and hit tests, kept in the layout data the bhui runtime reads.

const BHLayout := preload("res://addons/betahub/ui/runtime/bh_layout.gd")
const BHStyler := preload("res://addons/betahub/ui/runtime/bh_styler.gd")

## UMG's visibilities: shown, hidden (keeps its space), collapsed (takes none).
enum BHVis { SHOWN, HIDDEN, COLLAPSED }

const META_HIDDEN := "hidden"
const META_OPACITY := "opacity"
const META_SIZES := "sizes"
const META_SLOT := "slot"
const META_SIZE := "size"
const TOKEN_ACCENT := "--bh-accent"
const TOKEN_LINE := "--bh-line"
const TOKEN_OK := "--bh-ok"
const TOKEN_ERR := "--bh-err"


## The colours of a theme: a built-in theme's name, or a dictionary of --bh-* tokens.
static func tokens_of(theme: Variant) -> Dictionary:
	return BHStyler.table()["themes"][theme] if theme is String else theme


static func token_color(theme: Variant, token: String) -> Color:
	return Color.html(tokens_of(theme)[token])


static func set_visibility(node: Control, vis: BHVis) -> void:
	node.visible = vis != BHVis.COLLAPSED
	BHLayout.data(node)[META_HIDDEN] = vis == BHVis.HIDDEN


## Shown, or collapsed.
static func show(node: Control, shown: bool) -> void:
	set_visibility(node, BHVis.SHOWN if shown else BHVis.COLLAPSED)


static func is_shown(node: Control) -> bool:
	return node.is_visible_in_tree() and not BHLayout.data(node).get(META_HIDDEN, false)


static func set_opacity(node: Control, opacity: float) -> void:
	BHLayout.data(node)[META_OPACITY] = opacity


## A size box's override: "w" or "h".
static func set_size_override(node: Control, axis: String, value: float) -> void:
	var d := BHLayout.data(node)
	var sizes: Dictionary = d.get(META_SIZES, {})
	sizes[axis] = value
	d[META_SIZES] = sizes


static func size_override(node: Control, axis: String) -> float:
	return float(BHLayout.data(node).get(META_SIZES, {}).get(axis, 0.0))


## An image's brush size (its desired size).
static func set_image_size(node: Control, size: Vector2) -> void:
	BHLayout.data(node)[META_SIZE] = [size.x, size.y]


## The slot a node added by code sits in; what is not given keeps UMG's default.
static func set_slot(node: Control, slot: Dictionary) -> void:
	BHLayout.data(node)[META_SLOT] = slot


static func set_class(node: Control, cls: String, on: bool) -> void:
	BHStyler.set_class(node, cls, on)


static func has_class(node: Control, cls: String) -> bool:
	return (node.get_meta(BHStyler.META_STATES, PackedStringArray()) as PackedStringArray).has(cls)


## Whether a point in viewport coordinates is over the node as it is drawn now.
static func is_under(node: Control, viewport_position: Vector2) -> bool:
	if node == null or not is_shown(node):
		return false
	var local := node.get_global_transform_with_canvas().affine_inverse() * viewport_position
	return Rect2(Vector2.ZERO, node.size).has_point(local)


## A spacer for a row or column built by code: `fill` shares of the free space.
static func spacer(fill: float) -> Control:
	var gap := Control.new()
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gap.set_meta(BHLayout.META, {"kind": "space", "size": [0, 0], "slot": {"fill": fill}})
	return gap


## A horizontal box built by code (two attachment rows side by side).
static func row_box() -> Control:
	var row := Control.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.set_meta(BHLayout.META, {"kind": "row"})
	return row


static func clear_children(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()


## An arc over a track, as the Unity widget's ArcElement: sweep 0..1 from the top.
static func draw_arc(canvas: Control, sweep: float, rotation_degrees: float, arc: Color, track: Color) -> void:
	const STROKE := 5.0
	const SEGMENT_DEGREES := 6.0
	const START_DEGREES := -90.0
	var radius := minf(canvas.size.x, canvas.size.y) * 0.5 - STROKE * 0.5
	if radius <= 0.0:
		return
	var center := canvas.size * 0.5
	canvas.draw_arc(center, radius, 0.0, TAU, int(ceilf(360.0 / SEGMENT_DEGREES)) + 1, track, STROKE, true)
	if sweep <= 0.0:
		return
	var start := deg_to_rad(START_DEGREES + rotation_degrees)
	var points := maxi(2, int(ceilf(sweep * 360.0 / SEGMENT_DEGREES))) + 1
	canvas.draw_arc(center, radius, start, start + sweep * TAU, points, arc, STROKE, true)


## Size a texture to fit inside area, or crop it to fill area, as Unreal's FitImage.
static func fit_image(image: TextureRect, size_box: Control, texture: Texture2D, area: Vector2, fit: bool) -> void:
	var source := Vector2(texture.get_width(), texture.get_height())
	if source.x <= 0 or source.y <= 0 or area.x <= 0 or area.y <= 0:
		return
	var draw := area
	if fit:
		draw = source * minf(area.x / source.x, area.y / source.y)
	image.texture = texture
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_SCALE if fit else TextureRect.STRETCH_KEEP_ASPECT_COVERED
	image.modulate = Color.WHITE
	set_image_size(image, draw)
	set_size_override(size_box, "w", draw.x)
	set_size_override(size_box, "h", draw.y)
