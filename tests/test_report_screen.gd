extends "bh_test.gd"
## The report screen driven the way a player drives it: key and pad events through the viewport,
## then what the nodes show. A port of Unreal's BH_ReportScreenWidgetTest
## (BetaHub.ReportScreen.Widget.*). Nothing leaves the machine: BetaHub is a fake.

const Harness := preload("screen_harness.gd")
const FakeClient := preload("fake_issue_client.gd")
const BHModel := preload("res://addons/betahub/report/bh_report_model.gd")
const BHView := preload("res://addons/betahub/report/bh_view.gd")

const LONG_ENOUGH := "The sword vanishes when I drop it on the bridge in the second level."


func run_tests() -> void:
	await compose()
	await confirm_on_type_moves_on()
	await short_of_minimum_says_why()
	await terms_say_why()
	await back_asks_before_discarding()
	await long_words_wrap()
	await pad_and_theme()
	await tabs_and_focus()
	await move_prompt_not_clickable()
	await email_offered()
	await email_not_asked()
	await attachments_unticked()
	await tab_types_in_text_fields()
	await screenshot_ownership()
	await recording_sent_along()


func open(options := Harness.OpenOptions.new()) -> Harness:
	var screen := Harness.new(self)
	await screen.open(options)
	return screen


func terms_options() -> Harness.OpenOptions:
	var o := Harness.OpenOptions.new()
	o.terms_required = true
	return o


func compose() -> void:
	test("Widget.Compose")
	var s := await open()
	check("title", s.text("Title"), "REPORT A BUG")
	check("screenshot and log, no recorder", s.rows().size(), 2)
	check("row name", s.row_text(0, "Name"), "Screenshot")
	check_true("row ticked", s.row_checked(0))
	check("no value while included", s.row_text(0, "Value"), "")
	check("log row", s.row_text(1, "Name"), "Game log")
	check("group count", s.text("GroupCount"), "2 OF 2")
	check("prompts, description focused", s.prompts(false), PackedStringArray(["Close", "Move", "Write", "Attachments"]))
	check_true("tabs in the title's place", s.shown("TabsSlot") and not s.shown("Title"))
	check("report tab", s.tab_text(false, "ReportText"), "REPORT A BUG")
	check("attachments tab counts what goes along", s.tab_text(false, "AttachmentsCount"), "2")
	check("send prompt", s.prompts(true), PackedStringArray(["Send report"]))
	check_true("send disabled without text", s.prompt_opacity(true, 0) < 1.0)
	check("a bug counts towards BetaHub's minimum", s.text("DescriptionTag"), "0 / 50 min")
	check("bug label", s.text("DescriptionLabel"), "WHAT HAPPENED")
	check("bug prompt", s.text("DescriptionHint"), "Describe what happened")
	# The project's own minimum, once BetaHub tells it, replaces the settings'.
	s.screen.set_description_minimums(40, 80)
	check("the project's minimum", s.text("DescriptionTag"), "0 / 40 min")
	check_false("terms row hidden", s.shown("TermsRow"))
	check("focused label is bold, from the stylesheet's runtime class", s.font_weight("DescriptionLabel"), "Bold")

	s.press(KEY_DOWN)
	check("steps label lights up", s.font_weight("StepsLabel"), "Bold")
	check("description label dims", s.font_weight("DescriptionLabel"), "SemiBold")

	s.press(KEY_DOWN)
	check("attachment prompts", s.prompts(false), PackedStringArray(["Close", "Move", "Leave out", "Attachments"]))
	check("caption follows focus", s.text("CaptionLeft"), "SCREENSHOT · THIS FRAME")
	check("caption action", s.text("CaptionRightText"), "Attachments")

	s.press(KEY_ENTER)
	check("left out", s.row_text(0, "Value"), "LEFT OUT")
	check_false("box unticked", s.row_checked(0))
	check("count follows", s.text("GroupCount"), "1 OF 2")
	check("and the tab's count", s.tab_text(false, "AttachmentsCount"), "1")
	check("include again", s.prompts(false)[2], "Include")
	s.press(KEY_SPACE)
	check_true("included again", s.row_checked(0))

	# Full-screen preview.
	s.press(KEY_P)
	check_true("preview open", s.shown("Preview"))
	check_false("form hidden", s.shown("Screen"))
	check_true("the preview names the item", s.text("PreviewSubtitle").begins_with("Screenshot · "))
	check("preview count", s.text("PreviewCount"), "1 OF 2")
	s.press(KEY_DOWN)
	check("next item", s.text("PreviewSubtitle"), "Game log · Last lines · the full file is sent")
	await s.settle()
	check("log prompts", s.prompts(false), PackedStringArray(["Back to report", "Item", "Older lines", "Newer lines", "Leave out"]))
	check("log tail lines", s.children("PreviewLogLines"), 3)
	s.press(KEY_ESCAPE)
	check_false("preview closed", s.shown("Preview"))
	check("focus returns to the previewed row", s.text("CaptionLeft"), "GAME LOG · " + s.row_text(1, "Meta").to_upper())

	# The key that opens the preview closes it too.
	s.press(KEY_P)
	check_true("P opens the preview", s.shown("Preview"))
	s.press(KEY_P)
	check_false("P closes the preview", s.shown("Preview"))
	check("P leaves focus on the previewed row", s.text("CaptionLeft"), "GAME LOG · " + s.row_text(1, "Meta").to_upper())

	# Up through the grid and the fields to the type row; make it a suggestion.
	for i in 4:
		s.press(KEY_UP)
	check("type prompt", s.prompts(false)[2], "Bug or suggestion")
	s.press(KEY_RIGHT)
	check("suggestion title", s.text("Title"), "SUGGEST AN IDEA")
	check("report tab follows the type", s.tab_text(false, "ReportText"), "SUGGEST AN IDEA")
	check_false("no steps for a suggestion", s.shown("StepsField"))
	check("suggestion label", s.text("DescriptionLabel"), "YOUR IDEA")
	check("suggestion prompt", s.text("DescriptionHint"), "Describe your idea")
	check("suggestion send prompt", s.prompts(true), PackedStringArray(["Send suggestion"]))
	check("only the screenshot goes with a suggestion", s.rows().size(), 1)

	# Too short for BetaHub: Ctrl+Enter does not send.
	(s.node("DescriptionInput") as TextEdit).text = "Short idea"
	s.press(KEY_ENTER, true)
	check("still composing", s.text("Title"), "SUGGEST AN IDEA")
	check("minimum tag", s.text("DescriptionTag"), "10 / 80 min")
	check_true("send disabled", s.prompt_opacity(true, 0) < 1.0)
	await s.close()


func confirm_on_type_moves_on() -> void:
	test("Widget.ConfirmOnTypeMovesOn")
	# Left and right choose the type; Enter, or A on a pad, takes it and goes on to the description.
	for on_pad in [false, true]:
		var s := await open()
		if on_pad:
			s.pad(JOY_BUTTON_DPAD_UP)
			s.pad(JOY_BUTTON_DPAD_RIGHT)
			s.pad(JOY_BUTTON_A)
		else:
			s.press(KEY_UP)
			s.press(KEY_RIGHT)
			s.press(KEY_ENTER)
		var device := "pad" if on_pad else "keyboard"
		check("%s: still a suggestion" % device, s.text("DescriptionLabel"), "YOUR IDEA")
		check("%s: the description has the focus" % device, s.font_weight("DescriptionLabel"), "Bold")
		await s.close()


func short_of_minimum_says_why() -> void:
	test("Widget.ShortOfMinimumSaysWhy")
	var s := await open()
	s.press(KEY_UP)
	s.press(KEY_RIGHT)
	await s.type_into("DescriptionInput", "The map should show where my friends are.")
	check_false("no note before trying to send", s.shown("DescriptionNote"))
	var warn := BHView.token_color("Dark", "--bh-warn")
	check("the count warns", s.font_color("DescriptionTag"), warn)

	s.press(KEY_ENTER, true)
	check("not sent", s.text("Title"), "SUGGEST AN IDEA")
	check_true("Ctrl+Enter says why", s.shown("DescriptionNote"))
	check("how much is missing", s.text("DescriptionNote"), "Write at least 80 characters (39 more).")
	await s.type_into("DescriptionInput", ", and the route to them as well.")
	check("the note counts down as the player types", s.text("DescriptionNote"), "Write at least 80 characters (7 more).")
	await s.type_into("DescriptionInput", " From any place.")
	check_false("enough: the note goes", s.shown("DescriptionNote"))
	check_true("and the count no longer warns", s.font_color("DescriptionTag") != warn)
	await s.close()

	# A click on the greyed-out send says why too.
	var mouse := await open()
	(mouse.node("DescriptionInput") as TextEdit).text = "Too short"
	await mouse.click_prompt(true, 0)
	check("a click on the disabled send", mouse.text("DescriptionNote"), "Write at least 50 characters (41 more).")
	check("and it is not sent", mouse.text("Title"), "REPORT A BUG")
	await mouse.close()


func terms_say_why() -> void:
	test("Widget.TermsSayWhy")
	var s := await open(terms_options())
	await s.type_into("DescriptionInput", LONG_ENOUGH)
	check_false("no note before trying to send", s.shown("TermsNote"))
	s.press(KEY_ENTER, true)
	check_true("trying to send says why", s.shown("TermsNote"))
	check("the terms", s.text("TermsNote"), "Accept the terms to send.")
	check_false("the description is long enough", s.shown("DescriptionNote"))
	s.press(KEY_DOWN)
	s.press(KEY_DOWN)
	check("on the terms", s.prompts(false)[2], "Accept")
	s.press(KEY_ENTER)
	check_false("accepted: the note goes", s.shown("TermsNote"))
	await s.close()


func back_asks_before_discarding() -> void:
	test("Widget.BackAsksBeforeDiscarding")
	var empty := await open()
	empty.press(KEY_ESCAPE)
	check_false("nothing written: Esc closes", empty.is_open())
	await empty.close()

	var s := await open()
	await s.type_into("DescriptionInput", "Half a report, written and not sent yet.")
	s.press(KEY_ESCAPE)
	check_true("the first Esc keeps the form", s.is_open())
	check("and says what the next one does", s.prompts(false)[0], "Press again to discard")
	s.press(KEY_DOWN)
	check("anything else takes it back", s.prompts(false)[0], "Close")
	s.pad(JOY_BUTTON_B)
	check("B asks as Esc does", s.prompts(false)[0], "Press again to discard")
	s.pad(JOY_BUTTON_B)
	check_false("the second press closes", s.is_open())
	await s.close()

	var mouse := await open()
	await mouse.type_into("DescriptionInput", "Half a report.")
	await mouse.click_prompt(false, 0)
	check_true("a click on Close asks too", mouse.is_open())
	await mouse.click_prompt(false, 0)
	check_false("and the second click closes", mouse.is_open())
	await mouse.close()


func long_words_wrap() -> void:
	test("Widget.LongWordsWrap")
	# A word wider than the field breaks inside it instead of scrolling the field sideways; words
	# that fit still wrap whole, as Slate's AllowPerCharacterWrapping does.
	var s := await open()
	for field in ["DescriptionInput", "StepsInput"]:
		var input := s.node(field) as TextEdit
		check("%s wraps lines" % field, input.wrap_mode, TextEdit.LINE_WRAPPING_BOUNDARY)
		check("%s breaks only words too long for a line" % field, input.autowrap_mode, TextServer.AUTOWRAP_WORD_SMART)
	await s.close()


func pad_and_theme() -> void:
	test("Widget.PadAndTheme")
	var s := await open(terms_options())
	# A pad press switches the glyphs; the d-pad moves focus like the arrows.
	s.pad(JOY_BUTTON_DPAD_DOWN)
	var write := s.prompt(false, 2)
	var glyphs := write.get_node("%Glyphs")
	if check("one glyph", glyphs.get_child_count(), 1):
		var glyph := glyphs.get_child(0)
		check("Xbox confirm glyph", (glyph.get_node("%PadText") as Label).text, "A")
		check_true("pad shape shown", (glyph.get_node("%Pad") as Control).visible)
		check_false("key shape hidden", (glyph.get_node("%Key") as Control).visible)

	# Terms: required, so sending waits for them.
	check_true("terms row shown", s.shown("TermsRow"))
	(s.node("DescriptionInput") as TextEdit).text = LONG_ENOUGH
	s.pad(JOY_BUTTON_DPAD_DOWN)
	check("terms prompts", s.prompts(false), PackedStringArray(["Close", "Move", "Accept", "Read terms"]))
	check_true("send waits for the terms", s.prompt_opacity(true, 0) < 1.0)
	s.pad(JOY_BUTTON_A)
	check("accepted", s.prompts(false)[2], "Withdraw")

	# The shoulder buttons switch the tabs, and stand either side of them.
	var prev := s.tab(false).get_node("%PrevButton")
	if check("a bumper left of the tabs", prev.get_child_count(), 1):
		check("LB", (prev.get_child(0).get_node("%ChipText") as Label).text, "LB")
	s.pad(JOY_BUTTON_RIGHT_SHOULDER)
	check_true("RB opens the attachments", s.shown("Preview"))
	s.pad(JOY_BUTTON_LEFT_SHOULDER)
	check_false("LB goes back to the report", s.shown("Preview"))
	check("send enabled", s.prompt_opacity(true, 0), 1.0)

	# Themes recolour the stylesheet's tokens.
	s.screen.set_report_theme("Light")
	check("title takes the light theme's text colour", s.font_color("Title"), BHView.token_color("Light", "--bh-text"))
	await s.close()


func tabs_and_focus() -> void:
	test("Widget.TabsAndFocus")
	var s := await open(terms_options())
	# Focus order: type, description, steps, terms, then the screenshot and the log.
	var third := func() -> String:
		var p := s.prompts(false)
		return p[2] if p.size() > 2 else "<none>"

	# 2 opens the attachments tab, 1 comes back.
	s.press(KEY_2)
	check_true("2 opens the attachments", s.shown("Preview"))
	check("its tabs show the same report", s.tab_text(true, "ReportText"), "REPORT A BUG")
	s.press(KEY_1)
	check_false("1 comes back to the report", s.shown("Preview"))
	check("on the attachment it showed", s.text("CaptionLeft").left(10), "SCREENSHOT")

	# Tab goes on into the last attachment and round to the first field; Shift+Tab goes back.
	s.press(KEY_TAB, false, true)
	check("Shift+Tab from the attachments reaches the terms", third.call(), "Accept")
	s.press(KEY_TAB)
	s.press(KEY_TAB)
	check("Tab reaches the last attachment", s.text("CaptionLeft").left(8), "GAME LOG")
	s.press(KEY_TAB)
	check("and wraps to the type", third.call(), "Bug or suggestion")
	s.press(KEY_TAB, false, true)
	check("Shift+Tab wraps back to the last attachment", s.text("CaptionLeft").left(8), "GAME LOG")
	s.press(KEY_TAB)

	# Left and right choose the type.
	s.press(KEY_RIGHT)
	check("right picks suggestion", s.tab_text(false, "ReportText"), "SUGGEST AN IDEA")
	s.press(KEY_LEFT)
	check("left picks bug", s.tab_text(false, "ReportText"), "REPORT A BUG")

	# From the type, Tab goes through the text fields to the terms and into the attachments.
	for i in 3:
		s.press(KEY_TAB)
	check("Tab reaches the terms", s.prompts(false), PackedStringArray(["Close", "Move", "Accept", "Read terms"]))
	s.press(KEY_TAB)
	check("then the attachments", third.call(), "Leave out")

	# The checkbox includes or leaves out; a click on the rest of a row only selects it.
	await s.settle()
	s.click(s.rows()[0].get_node("%Check"))
	check_false("the checkbox leaves out", s.row_checked(0))
	s.click(s.rows()[1].get_node("%Name"))
	s.click(s.rows()[1].get_node("%Name"))
	check_true("clicking a row twice changes nothing", s.row_checked(1))
	check("it selects the row", s.text("CaptionLeft").left(8), "GAME LOG")
	await s.close()


func move_prompt_not_clickable() -> void:
	test("Widget.MovePromptNotClickable")
	var s := await open()
	check("compose prompts", s.prompts(false), PackedStringArray(["Close", "Move", "Write", "Attachments"]))
	(s.node("DescriptionInput") as TextEdit).text = "Half a report."
	await s.click_prompt(false, 1)
	check("Move only names the arrow keys: a click does nothing", s.prompts(false)[0], "Close")
	await s.click_prompt(false, 0)
	check("other prompts still click: Close asks first", s.prompts(false)[0], "Press again to discard")
	await s.close()


## The form talks to a fake BetaHub instead of over HTTP; every client it makes is recorded.
class FakeBetaHub:
	var calls: Array = []
	var clients: Array = []

	func make_client(_report_type: int, ask_for_email: bool) -> FakeClient:
		calls.append("client:asks" if ask_for_email else "client:does-not-ask")
		var c := FakeClient.new()
		c.record = calls
		clients.append(c)
		return c

	func client() -> FakeClient:
		return clients[-1]

	func answer_uploads() -> void:
		while not client().pending_uploads.is_empty():
			client().complete_upload()


## What BetaHub was asked, in order.
func calls_of(hub: FakeBetaHub) -> String:
	return ", ".join(PackedStringArray(hub.calls))


func send_to(s: Harness, hub: FakeBetaHub) -> void:
	s.screen.make_issue_client = hub.make_client


func email_offered() -> void:
	test("Widget.EmailOffered")
	# The default: a sent bug asks for an email to hear when it is fixed.
	var s := await open()
	var hub := FakeBetaHub.new()
	send_to(s, hub)
	await s.type_into("DescriptionInput", LONG_ENOUGH)
	s.press(KEY_ENTER, true)
	check("the draft is asked for, by a client told the form asks", calls_of(hub), "client:asks, draft")
	hub.client().complete_draft()
	await s.settle()
	check_true("the email field", s.shown("EmailField"))
	check_true("its prompt", s.prompts(true).has("Email me a link"))
	await s.close()


func email_not_asked() -> void:
	test("Widget.EmailNotAsked")
	var o := Harness.OpenOptions.new()
	o.configure = func(settings: RefCounted) -> void: settings.ask_for_email = false
	var s := await open(o)
	var hub := FakeBetaHub.new()
	send_to(s, hub)
	await s.type_into("DescriptionInput", LONG_ENOUGH)
	s.press(KEY_ENTER, true)
	hub.client().complete_draft()
	check("sent", s.text("LinkName"), "Report link")
	check_false("no email field", s.shown("EmailField"))
	check_false("no email prompt", s.prompts(true).has("Email me a link"))

	# The link is what the player keeps: it has the focus, and Enter copies it.
	s.press(KEY_ENTER)
	check("the link is copied", s.text("LinkValue"), "LINK COPIED")
	hub.answer_uploads()
	s.press(KEY_ESCAPE)
	check("published without an email, none sent", calls_of(hub),
			"client:does-not-ask, draft, upload:screenshot, upload:game-log, publish")
	await s.close()


func attachments_unticked() -> void:
	test("Widget.AttachmentsUnticked")
	var o := Harness.OpenOptions.new()
	o.recorder = FakeRecorder.new()
	o.configure = func(settings: RefCounted) -> void:
		settings.include_screenshot_by_default = false
		settings.include_video_by_default = false
		settings.include_game_log_by_default = false
	var s := await open(o)
	check("screenshot, video and log", s.rows().size(), 3)
	check_true("none ticked", not s.row_checked(0) and not s.row_checked(1) and not s.row_checked(2))
	check("nothing goes along", s.text("GroupCount"), "0 OF 3")

	# The player ticks the screenshot, and only that is sent.
	s.press(KEY_DOWN)
	s.press(KEY_DOWN)
	s.press(KEY_ENTER)
	check_true("ticked by the player", s.row_checked(0))
	var hub := FakeBetaHub.new()
	send_to(s, hub)
	await s.type_into("DescriptionInput", LONG_ENOUGH)
	s.press(KEY_ENTER, true)
	hub.client().complete_draft()
	check("only the screenshot is uploaded", calls_of(hub), "client:asks, draft, upload:screenshot")
	hub.answer_uploads()
	s.press(KEY_ESCAPE)
	check_true("closing restarts the recorder", o.recorder.started > 0)
	await s.close()

	# Each kind on its own.
	o.configure = func(settings: RefCounted) -> void: settings.include_game_log_by_default = false
	var log_only := await open(o)
	check_true("screenshot and video ticked, log not",
			log_only.row_checked(0) and log_only.row_checked(1) and not log_only.row_checked(2))
	await log_only.close()


## A recorder that never recorded: the recording row, with no frames yet; save_recording gives
## saved_path.
class FakeRecorder:
	var started := 0
	var stopped := 0
	var saves := 0
	var saved_path := ""

	func is_available() -> bool:
		return true

	func get_thumbnails() -> Array:
		return []

	func stop_recording() -> void:
		stopped += 1

	func start_recording(_fps: int, _seconds: int) -> void:
		started += 1

	func save_recording() -> String:
		saves += 1
		return saved_path


func tab_types_in_text_fields() -> void:
	test("Widget.TabTypesInTextFields")
	# On a keyboard, Tab into a text field types there, as in a browser; on a pad it only selects.
	var s := await open()
	s.press(KEY_UP)
	s.press(KEY_TAB)
	check_true("the description takes the keys", s.node("DescriptionInput").has_focus())
	check("typing prompts", s.prompts(false), PackedStringArray(["Done", "Next", "Previous"]))
	s.press(KEY_TAB)
	check_true("Tab goes on to the steps, typing", s.node("StepsInput").has_focus())
	s.press(KEY_ESCAPE)
	check_false("Esc stops typing", s.node("StepsInput").has_focus())
	check("and the form stays", s.prompts(false)[0], "Close")
	await s.close()

	var pad := await open()
	pad.pad(JOY_BUTTON_DPAD_UP)
	pad.pad(JOY_BUTTON_DPAD_DOWN)
	check_false("a pad only selects the field", pad.node("DescriptionInput").has_focus())
	pad.pad(JOY_BUTTON_A)
	check_true("and A types in it", pad.node("DescriptionInput").has_focus())
	await pad.close()


func screenshot_ownership() -> void:
	test("Widget.ScreenshotOwnership")
	# The form deletes its screenshot when it goes, unless a report it sent took the file over.
	var o := Harness.OpenOptions.new()
	o.screenshot = ProjectSettings.globalize_path("user://bh_screen_test_closed.png")
	Harness.write_screenshot_to(o.screenshot)
	var s := await open(o)
	s.press(KEY_ESCAPE)
	check_false("closed unsent: the screenshot goes", FileAccess.file_exists(o.screenshot))
	await s.close()

	o.screenshot = ProjectSettings.globalize_path("user://bh_screen_test_sent.png")
	Harness.write_screenshot_to(o.screenshot)
	s = await open(o)
	var hub := FakeBetaHub.new()
	send_to(s, hub)
	await s.type_into("DescriptionInput", LONG_ENOUGH)
	s.press(KEY_ENTER, true)
	hub.client().complete_draft()
	s.press(KEY_ESCAPE)
	check_true("sent: the report still uploads it", FileAccess.file_exists(o.screenshot))
	DirAccess.remove_absolute(o.screenshot)
	await s.close()


func recording_sent_along() -> void:
	test("Widget.RecordingSentAlong")
	# The send saves the recording once the draft exists, uploads it, and the recorder runs again.
	var o := Harness.OpenOptions.new()
	var recorder := FakeRecorder.new()
	recorder.saved_path = ProjectSettings.globalize_path("user://bh_screen_test_gameplay.mp4")
	var f := FileAccess.open(recorder.saved_path, FileAccess.WRITE)
	f.store_string("mp4")
	f.close()
	o.recorder = recorder
	var s := await open(o)
	var hub := FakeBetaHub.new()
	send_to(s, hub)
	await s.type_into("DescriptionInput", LONG_ENOUGH)
	s.press(KEY_ENTER, true)
	await s.settle()
	hub.client().complete_draft()
	check("saved once, after the draft", recorder.saves, 1)
	check_true("restarted after the save", recorder.started > 0)
	while not hub.client().pending_uploads.is_empty() and hub.client().pending_uploads[0].id != "recording":
		hub.client().complete_upload()
	check("the saved video is uploaded", hub.client().pending_uploads[0].file_path if not hub.client().pending_uploads.is_empty() else "<none>",
			recorder.saved_path)
	hub.answer_uploads()
	await s.close()
