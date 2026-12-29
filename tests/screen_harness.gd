extends RefCounted
## The report screen driven the way a player drives it: key, pad and mouse events through the
## viewport, then what the nodes show. Unreal's BH_ScreenTest::FScreen.

const BHReportScreen := preload("res://addons/betahub/report/bh_report_screen.gd")
const BHSettings := preload("res://addons/betahub/bh_settings.gd")
const BHLayout := preload("res://addons/betahub/ui/runtime/bh_layout.gd")
const BHView := preload("res://addons/betahub/report/bh_view.gd")

const DEFAULT_LOG := "LogTemp: Display: started\nLogTemp: Warning: slow frame\nLogTemp: Error: sword lost\n"
const SHOT_SIZE := 64
const SHOT_COLOR := Color8(40, 36, 32)
const SETTLE_FRAMES := 3
const PAD_DEVICE := 0


class OpenOptions:
	var terms_required := false
	## (settings) -> void, to change the settings before setup.
	var configure := Callable()
	var recorder: Object = null
	var description := ""
	var log := DEFAULT_LOG
	## A path to save the screenshot to; "" for none.
	var screenshot := ""


var tree: SceneTree
var screen: BHReportScreen
var holder: Node
var settings: BHSettings


func _init(p_tree: SceneTree) -> void:
	tree = p_tree


## Opens the form under parent (the tree's root when null), as the game would.
func open(options := OpenOptions.new(), parent: Node = null) -> void:
	settings = BHSettings.new()
	settings.require_terms_acceptance = options.terms_required
	if options.configure.is_valid():
		options.configure.call(settings)
	var shot := options.screenshot if options.screenshot != "" else write_screenshot()
	screen = BHReportScreen.new()
	if options.description != "":
		(screen.n("DescriptionInput") as TextEdit).text = options.description
	screen.setup(settings, options.recorder, shot, options.log, true)
	holder = Node.new()
	(parent if parent != null else tree.root).add_child(holder)
	holder.add_child(screen)
	await settle()


## A small frame under the form, as the screenshot service would leave.
static func write_screenshot() -> String:
	return write_screenshot_to(ProjectSettings.globalize_path("user://bh_screen_test_shot.png"))


static func write_screenshot_to(path: String) -> String:
	var image := Image.create_empty(SHOT_SIZE, SHOT_SIZE, false, Image.FORMAT_RGB8)
	image.fill(SHOT_COLOR)
	image.save_png(path)
	return path


func settle() -> void:
	for i in SETTLE_FRAMES:
		await tree.process_frame


func close() -> void:
	if is_instance_valid(screen) and screen.is_inside_tree():
		screen.get_parent().remove_child(screen)
	if is_instance_valid(screen):
		screen.queue_free()
	if is_instance_valid(holder):
		holder.queue_free()
	await tree.process_frame


## Whether the form is still in the tree (closing takes it out).
func is_open() -> bool:
	return is_instance_valid(screen) and screen.is_inside_tree()


## Where the form takes its input: the viewport it is drawn in.
## Taken before the press: the press may close the form, which leaves the viewport.
func _viewport() -> Viewport:
	return screen.get_viewport()


func press(keycode: Key, ctrl := false, shift := false) -> void:
	var vp := _viewport()
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.keycode = keycode
		e.physical_keycode = keycode
		e.ctrl_pressed = ctrl
		e.shift_pressed = shift
		e.pressed = pressed
		vp.push_input(e)


func pad(button: JoyButton) -> void:
	var vp := _viewport()
	for pressed in [true, false]:
		var e := InputEventJoypadButton.new()
		e.device = PAD_DEVICE
		e.button_index = button
		e.pressed = pressed
		vp.push_input(e)


## Text typed into a field, as key characters reach it; the field reports it a frame later.
func type_into(field: String, text: String) -> void:
	var input := node(field)
	if input is TextEdit:
		(input as TextEdit).insert_text_at_caret(text)
	else:
		(input as LineEdit).insert_text_at_caret(text)
	await settle()


func click(target: Control) -> void:
	var at := target.get_global_transform_with_canvas() * (target.size * 0.5)
	var vp := _viewport()
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.position = at
		e.global_position = at
		e.pressed = pressed
		vp.push_input(e)


func node(node_name: String) -> Control:
	return screen.n(node_name)


func text(node_name: String) -> String:
	return (node(node_name) as Label).text


func shown(node_name: String) -> bool:
	return BHView.is_shown(node(node_name))


func children(node_name: String) -> int:
	return node(node_name).get_child_count()


func prompt(right: bool, index: int) -> Control:
	return node("PromptsRight" if right else "PromptsLeft").get_child(index)


func prompts(right: bool) -> PackedStringArray:
	var out := PackedStringArray()
	for item in node("PromptsRight" if right else "PromptsLeft").get_children():
		out.append((item.get_node("%Label") as Label).text)
	return out


func prompt_opacity(right: bool, index: int) -> float:
	return float(BHLayout.data(prompt(right, index)).get("opacity", 1.0))


func click_prompt(right: bool, index: int) -> void:
	await settle()
	click(prompt(right, index))


## The attachment rows in order, in one column or two.
func rows() -> Array[Control]:
	var out: Array[Control] = []
	_collect_rows(node("Rows"), out)
	return out


static func _collect_rows(n: Node, out: Array[Control]) -> void:
	for c in n.get_children():
		if BHLayout.data(c).get("asset", "") == "BH_AttachmentRow":
			out.append(c)
		else:
			_collect_rows(c, out)


func row_text(index: int, node_name: String) -> String:
	return (rows()[index].get_node("%" + node_name) as Label).text


func row_checked(index: int) -> bool:
	return BHView.has_class(rows()[index].get_node("%CheckBox"), "check--on")


func tab(preview: bool) -> Control:
	return node("PreviewTabsSlot" if preview else "TabsSlot").get_child(0)


func tab_text(preview: bool, node_name: String) -> String:
	return (tab(preview).get_node("%" + node_name) as Label).text


## The face a text node is drawn in, e.g. "Bold" or "SemiBold".
func font_weight(node_name: String) -> String:
	var font: Font = node(node_name).get_theme_font("font")
	var base: Font = font.base_font if font is FontVariation else font
	return base.resource_path.get_file().get_basename().get_slice("-", 1)


func font_color(node_name: String) -> Color:
	return node(node_name).get_theme_color("font_color")
