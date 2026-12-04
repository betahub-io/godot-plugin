extends "bh_test.gd"
## Keys and pad buttons to actions, and actions to glyphs. A port of Unreal's BH_InputGlyphsTest
## (BetaHub.Input.Intents, BetaHub.Input.Glyphs).

const Glyphs := preload("res://addons/betahub/report/bh_input_glyphs.gd")
const Model := preload("res://addons/betahub/report/bh_report_model.gd")
const Action := Model.Action
const Set := Glyphs.GlyphSet
const E_ACUTE_KEYCODE := 0xC9


func run_tests() -> void:
	intents()
	glyphs()


static func key(keycode: Key, ctrl := false, shift := false) -> Glyphs.Intent:
	return Glyphs.intent_for_key(keycode, keycode, ctrl, shift)


func intents() -> void:
	test("Input.Intents")
	check("Enter confirms", key(KEY_ENTER).action, Action.CONFIRM)
	check("Ctrl+Enter sends", key(KEY_ENTER, true).action, Action.SEND)
	check("Esc backs out", key(KEY_ESCAPE).action, Action.BACK)
	check_true("stick moves", Glyphs.intent_for_stick(Glyphs.Stick.LEFT, Model.Direction.DOWN).has_move)
	check("PgDn scrolls", key(KEY_PAGEDOWN).scroll, 1)
	check_false("other keys are ignored", key(KEY_Q).has_action)
	check("Tab goes on", key(KEY_TAB).action, Action.NEXT)
	check("Shift+Tab goes back", key(KEY_TAB, false, true).action, Action.PREV)
	check("1 is the report tab", key(KEY_1).action, Action.TAB_REPORT)
	check("2 is the attachments tab", key(KEY_2).action, Action.TAB_ATTACHMENTS)
	# AZERTY's number row gives the symbols unshifted: & and é are its 1 and 2.
	check("AZERTY 1", Glyphs.intent_for_key(KEY_AMPERSAND, KEY_1, false, false).action, Action.TAB_REPORT)
	check("AZERTY 2", Glyphs.intent_for_key(E_ACUTE_KEYCODE, KEY_2, false, false).action, Action.TAB_ATTACHMENTS)
	check("left bumper is the report tab",
			Glyphs.intent_for_pad_button(JOY_BUTTON_LEFT_SHOULDER, Set.XBOX).action, Action.TAB_REPORT)
	check("right bumper is the attachments tab",
			Glyphs.intent_for_pad_button(JOY_BUTTON_RIGHT_SHOULDER, Set.PLAYSTATION).action, Action.TAB_ATTACHMENTS)
	check("West opens and closes the preview", Glyphs.intent_for_pad_button(JOY_BUTTON_X, Set.XBOX).action, Action.ALT)
	check("Xbox bottom confirms", Glyphs.intent_for_pad_button(JOY_BUTTON_A, Set.XBOX).action, Action.CONFIRM)
	check("Switch bottom backs out", Glyphs.intent_for_pad_button(JOY_BUTTON_A, Set.SWITCH).action, Action.BACK)
	check("Switch right confirms", Glyphs.intent_for_pad_button(JOY_BUTTON_B, Set.SWITCH).action, Action.CONFIRM)
	check("top sends", Glyphs.intent_for_pad_button(JOY_BUTTON_Y, Set.PLAYSTATION).action, Action.SEND)
	check("right stick scrolls", Glyphs.intent_for_stick(Glyphs.Stick.RIGHT, Model.Direction.UP).scroll, -1)


func glyphs() -> void:
	test("Input.Glyphs")
	var send := Glyphs.glyphs_for(Action.SEND, Set.KEYBOARD)
	check("Ctrl + Enter", send.size(), 2)
	check("first cap", send[0].text, "Ctrl")
	check("Xbox confirm", Glyphs.glyphs_for(Action.CONFIRM, Set.XBOX)[0].text, "A")
	check("Xbox colour", Glyphs.glyphs_for(Action.CONFIRM, Set.XBOX)[0].variant, "xbox-a")
	check("Switch has one look", Glyphs.glyphs_for(Action.BACK, Set.SWITCH)[0].variant, "switch")
	check_true("keyboard keys are keys", Glyphs.glyphs_for(Action.BACK, Set.KEYBOARD)[0].shape == Glyphs.Shape.KEY)
	check("PlayStation back", Glyphs.glyphs_for(Action.BACK, Set.PLAYSTATION)[0].text, "○")
	check("Switch confirm is A on the right", Glyphs.glyphs_for(Action.CONFIRM, Set.SWITCH)[0].text, "A")
	check("Switch back is B at the bottom", Glyphs.glyphs_for(Action.BACK, Set.SWITCH)[0].text, "B")
	check_true("arrows are symbols", Glyphs.glyphs_for(Action.NAVIGATE, Set.KEYBOARD)[0].symbol)
	check_false("words are not", Glyphs.glyphs_for(Action.BACK, Set.KEYBOARD)[0].symbol)
	check_true("pad navigation chip", Glyphs.glyphs_for(Action.NAVIGATE, Set.XBOX)[0].shape == Glyphs.Shape.DPAD)
	check_true("pad scroll stick", Glyphs.glyphs_for(Action.SCROLL, Set.PLAYSTATION)[0].shape == Glyphs.Shape.STICK)
	check("Shift + Tab", Glyphs.glyphs_for(Action.PREV, Set.KEYBOARD).size(), 2)
	check("four arrows to move", Glyphs.glyphs_for(Action.MOVE, Set.KEYBOARD).size(), 4)
	check("tab keys", Glyphs.glyphs_for(Action.TAB_ATTACHMENTS, Set.KEYBOARD)[0].text, "2")
	check("Xbox bumper", Glyphs.glyphs_for(Action.TAB_REPORT, Set.XBOX)[0].text, "LB")
	check("PlayStation bumper", Glyphs.glyphs_for(Action.TAB_ATTACHMENTS, Set.PLAYSTATION)[0].text, "R1")
	check("Switch bumper", Glyphs.glyphs_for(Action.TAB_REPORT, Set.SWITCH)[0].text, "L")
	check("one key per scroll direction", Glyphs.glyphs_for(Action.SCROLL_UP, Set.KEYBOARD)[0].text, "PgUp")
	check("no Tab on a pad", Glyphs.glyphs_for(Action.PREV, Set.XBOX).size(), 0)
	check("DualSense", Glyphs.pad_set_for_name("DualSense Wireless Controller"), Set.PLAYSTATION)
	check("PS4", Glyphs.pad_set_for_name("PS4 Controller"), Set.PLAYSTATION)
	check("Switch Pro", Glyphs.pad_set_for_name("Nintendo Switch Pro Controller"), Set.SWITCH)
	check("Joy-Con", Glyphs.pad_set_for_name("Nintendo Switch Joy-Con (L)"), Set.SWITCH)
	check("anything else", Glyphs.pad_set_for_name("Xbox Series Controller"), Set.XBOX)
