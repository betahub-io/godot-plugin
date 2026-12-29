extends RefCounted
## Keys and pad buttons to report-screen actions, and actions to the glyphs that show them.
## Face buttons are mapped by position, as on the pad's own UI: Xbox and PlayStation confirm with
## the bottom button, Switch with the right one. A port of Unreal's BH_InputGlyphs.

const BHModel := preload("bh_report_model.gd")
const BHAction := BHModel.BHAction
const BHDirection := BHModel.BHDirection

## Which glyphs the prompt bar draws: the last device the player used.
enum BHGlyphSet { KEYBOARD, XBOX, PLAYSTATION, SWITCH }

## The cap a glyph is drawn on (the shapes of BH_Glyph).
enum BHShape {
	KEY,
	## A face button: a coloured circle.
	PAD,
	## The d-pad chip.
	DPAD,
	## A thumbstick: an outlined circle.
	STICK,
}

enum BHPadButton { SOUTH, EAST, WEST, NORTH }

## The two sticks, as move and scroll sources.
enum BHStick { LEFT, RIGHT }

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
class BHGlyph:
	var text: String
	var shape: BHShape
	## Face buttons only: the stylesheet variant, "xbox-a", "ps-cross" or "switch".
	var variant: String
	## A symbol rather than a word: drawn in the one bundled font that has the arrows.
	var symbol: bool

	func _init(p_text: String, p_shape := BHShape.KEY, p_variant := "", p_symbol := false) -> void:
		text = p_text
		shape = p_shape
		variant = p_variant
		symbol = p_symbol


## What a key press asks for, if anything.
class BHIntent:
	var has_action := false
	var action := BHAction.CONFIRM
	var has_move := false
	var direction := BHDirection.DOWN
	## -1 page up, +1 page down.
	var scroll := 0

	static func of_action(a: BHAction) -> BHIntent:
		var i := BHIntent.new()
		i.has_action = true
		i.action = a
		return i

	static func of_move(d: BHDirection) -> BHIntent:
		var i := BHIntent.new()
		i.has_move = true
		i.direction = d
		return i

	static func of_scroll(pages: int) -> BHIntent:
		var i := BHIntent.new()
		i.scroll = pages
		return i


## A keyboard key. keycode is the key's label in the layout (P), physical the US position (the
## number row, which reads 1 and 2 on AZERTY too, where unshifted it types & and é).
static func intent_for_key(keycode: Key, physical: Key, ctrl_or_cmd: bool, shift: bool) -> BHIntent:
	match keycode:
		KEY_ENTER, KEY_KP_ENTER:
			return BHIntent.of_action(BHAction.SEND if ctrl_or_cmd else BHAction.CONFIRM)
		KEY_SPACE:
			return BHIntent.of_action(BHAction.CONFIRM)
		KEY_ESCAPE:
			return BHIntent.of_action(BHAction.BACK)
		KEY_P:
			return BHIntent.of_action(BHAction.ALT)
		KEY_TAB:
			return BHIntent.of_action(BHAction.PREV if shift else BHAction.NEXT)
		KEY_UP:
			return BHIntent.of_move(BHDirection.UP)
		KEY_DOWN:
			return BHIntent.of_move(BHDirection.DOWN)
		KEY_LEFT:
			return BHIntent.of_move(BHDirection.LEFT)
		KEY_RIGHT:
			return BHIntent.of_move(BHDirection.RIGHT)
		KEY_PAGEUP:
			return BHIntent.of_scroll(-1)
		KEY_PAGEDOWN:
			return BHIntent.of_scroll(1)
	if physical == KEY_1 or keycode == KEY_KP_1:
		return BHIntent.of_action(BHAction.TAB_REPORT)
	if physical == KEY_2 or keycode == KEY_KP_2:
		return BHIntent.of_action(BHAction.TAB_ATTACHMENTS)
	return BHIntent.new()


static func intent_for_pad_button(button: JoyButton, pad_set: BHGlyphSet) -> BHIntent:
	match button:
		JOY_BUTTON_LEFT_SHOULDER:
			return BHIntent.of_action(BHAction.TAB_REPORT)
		JOY_BUTTON_RIGHT_SHOULDER:
			return BHIntent.of_action(BHAction.TAB_ATTACHMENTS)
		JOY_BUTTON_DPAD_UP:
			return BHIntent.of_move(BHDirection.UP)
		JOY_BUTTON_DPAD_DOWN:
			return BHIntent.of_move(BHDirection.DOWN)
		JOY_BUTTON_DPAD_LEFT:
			return BHIntent.of_move(BHDirection.LEFT)
		JOY_BUTTON_DPAD_RIGHT:
			return BHIntent.of_move(BHDirection.RIGHT)
		JOY_BUTTON_A:
			return BHIntent.of_action(_pad_action(BHPadButton.SOUTH, pad_set))
		JOY_BUTTON_B:
			return BHIntent.of_action(_pad_action(BHPadButton.EAST, pad_set))
		JOY_BUTTON_X:
			return BHIntent.of_action(_pad_action(BHPadButton.WEST, pad_set))
		JOY_BUTTON_Y:
			return BHIntent.of_action(_pad_action(BHPadButton.NORTH, pad_set))
	return BHIntent.new()


## A stick pushed past its threshold: the left one moves, the right one scrolls.
static func intent_for_stick(stick: BHStick, direction: BHDirection) -> BHIntent:
	if stick == BHStick.LEFT:
		return BHIntent.of_move(direction)
	if direction == BHDirection.UP:
		return BHIntent.of_scroll(-1)
	if direction == BHDirection.DOWN:
		return BHIntent.of_scroll(1)
	return BHIntent.new()


## The caps for an action on this device; Send is two caps on a keyboard.
static func glyphs_for(action: BHAction, glyph_set: BHGlyphSet) -> Array[BHGlyph]:
	if glyph_set == BHGlyphSet.KEYBOARD:
		match action:
			BHAction.CONFIRM:
				return [_key("Enter")]
			BHAction.BACK:
				return [_key("Esc")]
			BHAction.ALT:
				return [BHGlyph.new("P")]
			BHAction.SEND:
				return [_key("Ctrl"), _key("Enter")]
			BHAction.NEXT:
				return [_key("Tab")]
			BHAction.PREV:
				return [_key("Shift"), _key("Tab")]
			BHAction.NAVIGATE:
				return [_symbol("↑"), _symbol("↓")]
			BHAction.SCROLL:
				return [_key("PgUp"), _key("PgDn")]
			BHAction.MOVE:
				return [_symbol("↑"), _symbol("↓"), _symbol("←"), _symbol("→")]
			BHAction.CHANGE_TYPE:
				return [_symbol("←"), _symbol("→")]
			BHAction.TAB_REPORT:
				return [BHGlyph.new("1")]
			BHAction.TAB_ATTACHMENTS:
				return [BHGlyph.new("2")]
			BHAction.SCROLL_UP:
				return [_key("PgUp")]
			BHAction.SCROLL_DOWN:
				return [_key("PgDn")]
		return []
	match action:
		BHAction.NAVIGATE:
			return [_chip("▲ ▼")]
		BHAction.MOVE:
			return [_chip("▲ ▼ ◀ ▶")]
		BHAction.CHANGE_TYPE:
			return [_chip("◀ ▶")]
		BHAction.SCROLL:
			return [BHGlyph.new("R", BHShape.STICK)]
		BHAction.SCROLL_UP:
			return [_chip("R ▲")]
		BHAction.SCROLL_DOWN:
			return [_chip("R ▼")]
		BHAction.TAB_REPORT:
			return [_bumper(true, glyph_set)]
		BHAction.TAB_ATTACHMENTS:
			return [_bumper(false, glyph_set)]
	var button := _pad_button_for(action, glyph_set)
	if button < 0:
		return []
	return [_pad_glyph(button, glyph_set)]


## The pad family behind a controller's name (Input.get_joy_name).
static func pad_set_for_name(device_name: String) -> BHGlyphSet:
	var id := device_name.to_lower()
	for n in PLAYSTATION_NAMES:
		if id.contains(n):
			return BHGlyphSet.PLAYSTATION
	for n in SWITCH_NAMES:
		if id.contains(n):
			return BHGlyphSet.SWITCH
	return BHGlyphSet.XBOX


## Switch puts confirm on the right button and back on the bottom one.
static func _pad_action(button: BHPadButton, pad_set: BHGlyphSet) -> BHAction:
	var switch := pad_set == BHGlyphSet.SWITCH
	match button:
		BHPadButton.SOUTH:
			return BHAction.BACK if switch else BHAction.CONFIRM
		BHPadButton.EAST:
			return BHAction.CONFIRM if switch else BHAction.BACK
		BHPadButton.WEST:
			return BHAction.ALT
	return BHAction.SEND


## The face button for an action, or -1 when none shows it.
static func _pad_button_for(action: BHAction, glyph_set: BHGlyphSet) -> int:
	var switch := glyph_set == BHGlyphSet.SWITCH
	match action:
		BHAction.CONFIRM, BHAction.NEXT:
			return BHPadButton.EAST if switch else BHPadButton.SOUTH
		BHAction.BACK:
			return BHPadButton.SOUTH if switch else BHPadButton.EAST
		BHAction.ALT:
			return BHPadButton.WEST
		BHAction.SEND:
			return BHPadButton.NORTH
	return -1


static func _pad_glyph(button: int, glyph_set: BHGlyphSet) -> BHGlyph:
	match glyph_set:
		BHGlyphSet.PLAYSTATION:
			return BHGlyph.new(PS_LABELS[button], BHShape.PAD, PS_VARIANTS[button])
		BHGlyphSet.SWITCH:
			return BHGlyph.new(SWITCH_LABELS[button], BHShape.PAD, SWITCH_VARIANT)
	return BHGlyph.new(XBOX_LABELS[button], BHShape.PAD, XBOX_VARIANTS[button])


static func _key(label: String) -> BHGlyph:
	return BHGlyph.new(TranslationServer.translate(label))


static func _symbol(symbol: String) -> BHGlyph:
	return BHGlyph.new(symbol, BHShape.KEY, "", true)


static func _chip(text: String) -> BHGlyph:
	return BHGlyph.new(text, BHShape.DPAD)


## The shoulder buttons by the names each pad prints on them.
static func _bumper(left: bool, glyph_set: BHGlyphSet) -> BHGlyph:
	match glyph_set:
		BHGlyphSet.PLAYSTATION:
			return _chip("L1" if left else "R1")
		BHGlyphSet.SWITCH:
			return _chip("L" if left else "R")
	return _chip("LB" if left else "RB")
