extends "bh_test.gd"
## Keys and pad buttons to actions, and actions to glyphs. A port of Unreal's BH_InputGlyphsTest
## (BetaHub.Input.Intents, BetaHub.Input.Glyphs).

const BHGlyphs := preload("res://addons/betahub/report/bh_input_glyphs.gd")
const BHModel := preload("res://addons/betahub/report/bh_report_model.gd")
const BHAction := BHModel.BHAction
const Set := BHGlyphs.BHGlyphSet
const E_ACUTE_KEYCODE := 0xC9


func run_tests() -> void:
	intents()
	glyphs()


static func key(keycode: Key, ctrl := false, shift := false) -> BHGlyphs.BHIntent:
	return BHGlyphs.intent_for_key(keycode, keycode, ctrl, shift)


func intents() -> void:
	test("Input.Intents")
	check("Enter confirms", key(KEY_ENTER).action, BHAction.CONFIRM)
	check("Ctrl+Enter sends", key(KEY_ENTER, true).action, BHAction.SEND)
	check("Esc backs out", key(KEY_ESCAPE).action, BHAction.BACK)
	check_true("stick moves", BHGlyphs.intent_for_stick(BHGlyphs.BHStick.LEFT, BHModel.BHDirection.DOWN).has_move)
	check("PgDn scrolls", key(KEY_PAGEDOWN).scroll, 1)
	check_false("other keys are ignored", key(KEY_Q).has_action)
	check("Tab goes on", key(KEY_TAB).action, BHAction.NEXT)
	check("Shift+Tab goes back", key(KEY_TAB, false, true).action, BHAction.PREV)
	check("1 is the report tab", key(KEY_1).action, BHAction.TAB_REPORT)
	check("2 is the attachments tab", key(KEY_2).action, BHAction.TAB_ATTACHMENTS)
	# AZERTY's number row gives the symbols unshifted: & and é are its 1 and 2.
	check("AZERTY 1", BHGlyphs.intent_for_key(KEY_AMPERSAND, KEY_1, false, false).action, BHAction.TAB_REPORT)
	check("AZERTY 2", BHGlyphs.intent_for_key(E_ACUTE_KEYCODE, KEY_2, false, false).action, BHAction.TAB_ATTACHMENTS)
	check("left bumper is the report tab",
			BHGlyphs.intent_for_pad_button(JOY_BUTTON_LEFT_SHOULDER, Set.XBOX).action, BHAction.TAB_REPORT)
	check("right bumper is the attachments tab",
			BHGlyphs.intent_for_pad_button(JOY_BUTTON_RIGHT_SHOULDER, Set.PLAYSTATION).action, BHAction.TAB_ATTACHMENTS)
	check("West opens and closes the preview", BHGlyphs.intent_for_pad_button(JOY_BUTTON_X, Set.XBOX).action, BHAction.ALT)
	check("Xbox bottom confirms", BHGlyphs.intent_for_pad_button(JOY_BUTTON_A, Set.XBOX).action, BHAction.CONFIRM)
	check("Switch bottom backs out", BHGlyphs.intent_for_pad_button(JOY_BUTTON_A, Set.SWITCH).action, BHAction.BACK)
	check("Switch right confirms", BHGlyphs.intent_for_pad_button(JOY_BUTTON_B, Set.SWITCH).action, BHAction.CONFIRM)
	check("top sends", BHGlyphs.intent_for_pad_button(JOY_BUTTON_Y, Set.PLAYSTATION).action, BHAction.SEND)
	check("right stick scrolls", BHGlyphs.intent_for_stick(BHGlyphs.BHStick.RIGHT, BHModel.BHDirection.UP).scroll, -1)


func glyphs() -> void:
	test("Input.Glyphs")
	var send := BHGlyphs.glyphs_for(BHAction.SEND, Set.KEYBOARD)
	check("Ctrl + Enter", send.size(), 2)
	check("first cap", send[0].text, "Ctrl")
	check("Xbox confirm", BHGlyphs.glyphs_for(BHAction.CONFIRM, Set.XBOX)[0].text, "A")
	check("Xbox colour", BHGlyphs.glyphs_for(BHAction.CONFIRM, Set.XBOX)[0].variant, "xbox-a")
	check("Switch has one look", BHGlyphs.glyphs_for(BHAction.BACK, Set.SWITCH)[0].variant, "switch")
	check_true("keyboard keys are keys", BHGlyphs.glyphs_for(BHAction.BACK, Set.KEYBOARD)[0].shape == BHGlyphs.BHShape.KEY)
	check("PlayStation back", BHGlyphs.glyphs_for(BHAction.BACK, Set.PLAYSTATION)[0].text, "○")
	check("Switch confirm is A on the right", BHGlyphs.glyphs_for(BHAction.CONFIRM, Set.SWITCH)[0].text, "A")
	check("Switch back is B at the bottom", BHGlyphs.glyphs_for(BHAction.BACK, Set.SWITCH)[0].text, "B")
	check_true("arrows are symbols", BHGlyphs.glyphs_for(BHAction.NAVIGATE, Set.KEYBOARD)[0].symbol)
	check_false("words are not", BHGlyphs.glyphs_for(BHAction.BACK, Set.KEYBOARD)[0].symbol)
	check_true("pad navigation chip", BHGlyphs.glyphs_for(BHAction.NAVIGATE, Set.XBOX)[0].shape == BHGlyphs.BHShape.DPAD)
	check_true("pad scroll stick", BHGlyphs.glyphs_for(BHAction.SCROLL, Set.PLAYSTATION)[0].shape == BHGlyphs.BHShape.STICK)
	check("Shift + Tab", BHGlyphs.glyphs_for(BHAction.PREV, Set.KEYBOARD).size(), 2)
	check("four arrows to move", BHGlyphs.glyphs_for(BHAction.MOVE, Set.KEYBOARD).size(), 4)
	check("tab keys", BHGlyphs.glyphs_for(BHAction.TAB_ATTACHMENTS, Set.KEYBOARD)[0].text, "2")
	check("Xbox bumper", BHGlyphs.glyphs_for(BHAction.TAB_REPORT, Set.XBOX)[0].text, "LB")
	check("PlayStation bumper", BHGlyphs.glyphs_for(BHAction.TAB_ATTACHMENTS, Set.PLAYSTATION)[0].text, "R1")
	check("Switch bumper", BHGlyphs.glyphs_for(BHAction.TAB_REPORT, Set.SWITCH)[0].text, "L")
	check("one key per scroll direction", BHGlyphs.glyphs_for(BHAction.SCROLL_UP, Set.KEYBOARD)[0].text, "PgUp")
	check("no Tab on a pad", BHGlyphs.glyphs_for(BHAction.PREV, Set.XBOX).size(), 0)
	check("DualSense", BHGlyphs.pad_set_for_name("DualSense Wireless Controller"), Set.PLAYSTATION)
	check("PS4", BHGlyphs.pad_set_for_name("PS4 Controller"), Set.PLAYSTATION)
	check("Switch Pro", BHGlyphs.pad_set_for_name("Nintendo Switch Pro Controller"), Set.SWITCH)
	check("Joy-Con", BHGlyphs.pad_set_for_name("Nintendo Switch Joy-Con (L)"), Set.SWITCH)
	check("anything else", BHGlyphs.pad_set_for_name("Xbox Series Controller"), Set.XBOX)
