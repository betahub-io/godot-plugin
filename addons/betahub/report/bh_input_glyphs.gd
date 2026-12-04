extends RefCounted
## Keys and pad buttons to report-screen actions, and actions to the glyphs that show them.
## Face buttons are mapped by position, as on the pad's own UI: Xbox and PlayStation confirm with
## the bottom button, Switch with the right one. A port of Unreal's BH_InputGlyphs.

const Model := preload("bh_report_model.gd")
const Action := Model.Action
const Direction := Model.Direction

## Which glyphs the prompt bar draws: the last device the player used.
enum GlyphSet { KEYBOARD, XBOX, PLAYSTATION, SWITCH }

## The cap a glyph is drawn on (the shapes of BH_Glyph).
enum Shape {
	KEY,
	## A face button: a coloured circle.
	PAD,
	## The d-pad chip.
	DPAD,
	## A thumbstick: an outlined circle.
	STICK,
}

enum PadButton { SOUTH, EAST, WEST, NORTH }

## The two sticks, as move and scroll sources.
enum Stick { LEFT, RIGHT }

const XBOX_LABELS := ["A", "B", "X", "Y"]
const XBOX_VARIANTS := ["xbox-a", "xbox-b", "xbox-x", "xbox-y"]
const PS_LABELS := ["✕", "○", "□", "△"]
const PS_VARIANTS := ["ps-cross", "ps-circle", "ps-square", "ps-triangle"]
## Switch labels sit where Nintendo prints them: B at the bottom, A on the right.
const SWITCH_LABELS := ["B", "A", "Y", "X"]
const SWITCH_VARIANT := "switch"
const PLAYSTATION_NAMES := ["dualsense", "dualshock", "playstation", "ps4", "ps5"]
const SWITCH_NAMES := ["switch", "npad", "joycon", "joy-con", "nintendo"]


## How one glyph is drawn.
class Glyph:
	var text: String
	var shape: Shape
	## Face buttons only: the stylesheet variant, "xbox-a", "ps-cross" or "switch".
	var variant: String
	## A symbol rather than a word: drawn in the one bundled font that has the arrows.
	var symbol: bool

	func _init(p_text: String, p_shape := Shape.KEY, p_variant := "", p_symbol := false) -> void:
		text = p_text
		shape = p_shape
		variant = p_variant
		symbol = p_symbol


## What a key press asks for, if anything.
class Intent:
	var has_action := false
	var action := Action.CONFIRM
	var has_move := false
	var direction := Direction.DOWN
	## -1 page up, +1 page down.
	var scroll := 0

	static func of_action(a: Action) -> Intent:
		var i := Intent.new()
		i.has_action = true
		i.action = a
		return i

	static func of_move(d: Direction) -> Intent:
		var i := Intent.new()
		i.has_move = true
		i.direction = d
		return i

	static func of_scroll(pages: int) -> Intent:
		var i := Intent.new()
		i.scroll = pages
		return i


## A keyboard key. keycode is the key's label in the layout (P), physical the US position (the
## number row, which reads 1 and 2 on AZERTY too, where unshifted it types & and é).
static func intent_for_key(keycode: Key, physical: Key, ctrl_or_cmd: bool, shift: bool) -> Intent:
	match keycode:
		KEY_ENTER, KEY_KP_ENTER:
			return Intent.of_action(Action.SEND if ctrl_or_cmd else Action.CONFIRM)
		KEY_SPACE:
			return Intent.of_action(Action.CONFIRM)
		KEY_ESCAPE:
			return Intent.of_action(Action.BACK)
		KEY_P:
			return Intent.of_action(Action.ALT)
		KEY_TAB:
			return Intent.of_action(Action.PREV if shift else Action.NEXT)
		KEY_UP:
			return Intent.of_move(Direction.UP)
		KEY_DOWN:
			return Intent.of_move(Direction.DOWN)
		KEY_LEFT:
			return Intent.of_move(Direction.LEFT)
		KEY_RIGHT:
			return Intent.of_move(Direction.RIGHT)
		KEY_PAGEUP:
			return Intent.of_scroll(-1)
		KEY_PAGEDOWN:
			return Intent.of_scroll(1)
	if physical == KEY_1 or keycode == KEY_KP_1:
		return Intent.of_action(Action.TAB_REPORT)
	if physical == KEY_2 or keycode == KEY_KP_2:
		return Intent.of_action(Action.TAB_ATTACHMENTS)
	return Intent.new()


static func intent_for_pad_button(button: JoyButton, pad_set: GlyphSet) -> Intent:
	match button:
		JOY_BUTTON_LEFT_SHOULDER:
			return Intent.of_action(Action.TAB_REPORT)
		JOY_BUTTON_RIGHT_SHOULDER:
			return Intent.of_action(Action.TAB_ATTACHMENTS)
		JOY_BUTTON_DPAD_UP:
			return Intent.of_move(Direction.UP)
		JOY_BUTTON_DPAD_DOWN:
			return Intent.of_move(Direction.DOWN)
		JOY_BUTTON_DPAD_LEFT:
			return Intent.of_move(Direction.LEFT)
		JOY_BUTTON_DPAD_RIGHT:
			return Intent.of_move(Direction.RIGHT)
		JOY_BUTTON_A:
			return Intent.of_action(_pad_action(PadButton.SOUTH, pad_set))
		JOY_BUTTON_B:
			return Intent.of_action(_pad_action(PadButton.EAST, pad_set))
		JOY_BUTTON_X:
			return Intent.of_action(_pad_action(PadButton.WEST, pad_set))
		JOY_BUTTON_Y:
			return Intent.of_action(_pad_action(PadButton.NORTH, pad_set))
	return Intent.new()


## A stick pushed past its threshold: the left one moves, the right one scrolls.
static func intent_for_stick(stick: Stick, direction: Direction) -> Intent:
	if stick == Stick.LEFT:
		return Intent.of_move(direction)
	if direction == Direction.UP:
		return Intent.of_scroll(-1)
	if direction == Direction.DOWN:
		return Intent.of_scroll(1)
	return Intent.new()


## The caps for an action on this device; Send is two caps on a keyboard.
static func glyphs_for(action: Action, glyph_set: GlyphSet) -> Array[Glyph]:
	if glyph_set == GlyphSet.KEYBOARD:
		match action:
			Action.CONFIRM:
				return [_key("Enter")]
			Action.BACK:
				return [_key("Esc")]
			Action.ALT:
				return [Glyph.new("P")]
			Action.SEND:
				return [_key("Ctrl"), _key("Enter")]
			Action.NEXT:
				return [_key("Tab")]
			Action.PREV:
				return [_key("Shift"), _key("Tab")]
			Action.NAVIGATE:
				return [_symbol("↑"), _symbol("↓")]
			Action.SCROLL:
				return [_key("PgUp"), _key("PgDn")]
			Action.MOVE:
				return [_symbol("↑"), _symbol("↓"), _symbol("←"), _symbol("→")]
			Action.CHANGE_TYPE:
				return [_symbol("←"), _symbol("→")]
			Action.TAB_REPORT:
				return [Glyph.new("1")]
			Action.TAB_ATTACHMENTS:
				return [Glyph.new("2")]
			Action.SCROLL_UP:
				return [_key("PgUp")]
			Action.SCROLL_DOWN:
				return [_key("PgDn")]
		return []
	match action:
		Action.NAVIGATE:
			return [_chip("▲ ▼")]
		Action.MOVE:
			return [_chip("▲ ▼ ◀ ▶")]
		Action.CHANGE_TYPE:
			return [_chip("◀ ▶")]
		Action.SCROLL:
			return [Glyph.new("R", Shape.STICK)]
		Action.SCROLL_UP:
			return [_chip("R ▲")]
		Action.SCROLL_DOWN:
			return [_chip("R ▼")]
		Action.TAB_REPORT:
			return [_bumper(true, glyph_set)]
		Action.TAB_ATTACHMENTS:
			return [_bumper(false, glyph_set)]
	var button := _pad_button_for(action, glyph_set)
	if button < 0:
		return []
	return [_pad_glyph(button, glyph_set)]


## The pad family behind a controller's name (Input.get_joy_name).
static func pad_set_for_name(device_name: String) -> GlyphSet:
	var id := device_name.to_lower()
	for n in PLAYSTATION_NAMES:
		if id.contains(n):
			return GlyphSet.PLAYSTATION
	for n in SWITCH_NAMES:
		if id.contains(n):
			return GlyphSet.SWITCH
	return GlyphSet.XBOX


## Switch puts confirm on the right button and back on the bottom one.
static func _pad_action(button: PadButton, pad_set: GlyphSet) -> Action:
	var switch := pad_set == GlyphSet.SWITCH
	match button:
		PadButton.SOUTH:
			return Action.BACK if switch else Action.CONFIRM
		PadButton.EAST:
			return Action.CONFIRM if switch else Action.BACK
		PadButton.WEST:
			return Action.ALT
	return Action.SEND


## The face button for an action, or -1 when none shows it.
static func _pad_button_for(action: Action, glyph_set: GlyphSet) -> int:
	var switch := glyph_set == GlyphSet.SWITCH
	match action:
		Action.CONFIRM, Action.NEXT:
			return PadButton.EAST if switch else PadButton.SOUTH
		Action.BACK:
			return PadButton.SOUTH if switch else PadButton.EAST
		Action.ALT:
			return PadButton.WEST
		Action.SEND:
			return PadButton.NORTH
	return -1


static func _pad_glyph(button: int, glyph_set: GlyphSet) -> Glyph:
	match glyph_set:
		GlyphSet.PLAYSTATION:
			return Glyph.new(PS_LABELS[button], Shape.PAD, PS_VARIANTS[button])
		GlyphSet.SWITCH:
			return Glyph.new(SWITCH_LABELS[button], Shape.PAD, SWITCH_VARIANT)
	return Glyph.new(XBOX_LABELS[button], Shape.PAD, XBOX_VARIANTS[button])


static func _key(label: String) -> Glyph:
	return Glyph.new(TranslationServer.translate(label))


static func _symbol(symbol: String) -> Glyph:
	return Glyph.new(symbol, Shape.KEY, "", true)


static func _chip(text: String) -> Glyph:
	return Glyph.new(text, Shape.DPAD)


## The shoulder buttons by the names each pad prints on them.
static func _bumper(left: bool, glyph_set: GlyphSet) -> Glyph:
	match glyph_set:
		GlyphSet.PLAYSTATION:
			return _chip("L1" if left else "R1")
		GlyphSet.SWITCH:
			return _chip("L" if left else "R")
	return _chip("LB" if left else "RB")
