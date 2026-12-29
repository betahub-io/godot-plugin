extends Control
## The report widget: a full-screen form over the game, played with a keyboard, a mouse or a
## controller. A port of Unreal's UBH_ReportScreenWidget: the look is the generated scene
## (ui/generated/BH_ReportScreen.tscn), the decisions are bh_report_model.gd, and the report itself
## is a submission (bh_report_submission.gd) that outlives the form.
##
## Use: new(), setup(...), add it to the tree (a CanvasLayer over the game), and it removes itself
## when the player closes it.

const BHModel := preload("bh_report_model.gd")
const BHAttachments := preload("bh_attachments.gd")
const BHGlyphs := preload("bh_input_glyphs.gd")
const BHWidgets := preload("bh_report_widgets.gd")
const BHView := preload("bh_view.gd")
const BHSubmission := preload("bh_report_submission.gd")
const BHIssueClient := preload("bh_issue_client.gd")
const BHHttpIssueClient := preload("bh_http_issue_client.gd")
const BHToast := preload("bh_upload_toast.gd")
const BHSettings := preload("../bh_settings.gd")
const BHStyler := preload("res://addons/betahub/ui/runtime/bh_styler.gd")
const SCREEN_SCENE := preload("res://addons/betahub/ui/generated/BH_ReportScreen.tscn")

const BHScreen := BHModel.BHScreen
const BHAction := BHModel.BHAction
const BHField := BHModel.BHField
const BHReportType := BHModel.BHReportType
const BHGlyphSet := BHGlyphs.BHGlyphSet

const LOCKED_OPACITY := 0.55
const PANE_ASPECT := 9.0 / 16.0
## Unity's .bh-row margin-bottom.
const ROW_GAP := 4.0
## Two columns: 49.6% each, the rest between them.
const TWO_COLUMN_SHARE := 49.6
const TWO_COLUMN_GAP := 0.8
const ALL_SHARES := 100.0
## Unity's .bh-p margin between prompts.
const PROMPT_GAP := 18.0
const LOG_LINE_GAP := 3.0
const FRAMES_PER_ROW := 3
const FRAME_ROWS := 2
const FULL_SCREEN_LOG_LINES := 200
## Scroll offsets this close to an end count as at it.
const SCROLL_EDGE_TOLERANCE := 0.5
## A page of the full-screen log: this share of its height.
const SCROLL_PAGE_SHARE := 0.8
const SEPARATOR := " · "
## Pads: a stick pushed this far is a press, as Godot's default action deadzone.
const STICK_THRESHOLD := 0.5
## Pads: a held d-pad or stick repeats as XInput repeats held buttons.
const PAD_REPEAT_DELAY := 0.2
const PAD_REPEAT_INTERVAL := 0.1
const PREFILL_DESCRIPTION := "[BetaHub debug prefill] The game crashes when the sound settings are opened. It happens from the main menu and from the pause menu."
const PREFILL_STEPS := "1. Open the main menu\n2. Press Settings\n3. Press Sound\n4. The game crashes"
const SCREENSHOT_KEY := "screenshot:frame"

## Once when the form goes, however it goes.
signal closed
## Every report this form starts, so something longer-lived can keep it until it is done.
signal submission_started(submission: RefCounted)

## Talks to BetaHub for a report: (report_type, ask_for_email) -> issue client. Unset, over HTTP to
## the project in the settings.
var make_issue_client := Callable()
## The game's own data for a report: (report_type, description) -> {field key: value}. Bug reports only.
var custom_fields := Callable()
## Whether the sent screen asks for an email: (settings_default) -> bool.
var asks_for_email := Callable()


## A text field and the nodes around it.
class BHFieldView:
	var field: BHField
	var label: Label
	var tag: Label
	var glow: Control
	var box: Control
	var hint: Label
	var input: Control


## The nodes one pane (beside the form, or full screen) shows an attachment with.
class BHPaneView:
	var image_size: Control
	var image: TextureRect
	var empty: Label
	var frames: Control
	var log: Control
	var log_lines: Control
	var area: Control
	var is_image := false
	var fitted_area := Vector2.ZERO
	var clip_frames: Array = []


var settings: BHSettings
## The gameplay recorder, or null: is_available(), get_thumbnails() ([{image, captured_at}]),
## stop_recording(), start_recording(fps, seconds), save_recording() -> path.
var recorder: Object
var screenshot_path := ""
var log_text := ""

var _w: Control
var _s := BHModel.BHScreenState.new()
## COMPOSE or PREVIEW: where the form is when no report is on its way.
var _local_screen := BHScreen.COMPOSE
var _theme: Variant = BHSettings.DEFAULT_THEME
var _glyph_set := BHGlyphSet.KEYBOARD
var _caption_glyph_set := BHGlyphSet.KEYBOARD
var _caption_glyph_built := false
var _pointer := false
var _closing := false
var _closed_emitted := false
var _link_copied := false
var _capture_input := false
var _mouse_mode_before := Input.MOUSE_MODE_VISIBLE
## The active send saves the recording, and restarts the recorder after it.
var _recording_handed := false
## The included screenshot is the submission's to delete; one left out stays the form's.
var _screenshot_handed := false
var _preview_index := 0
var _capture_time := ""
var _scroll_log_to_end := false

var _attachments := BHAttachments.BHAttachmentSet.new()
## Indexes into _attachments.items() of the attachments this report type can send.
var _visible_items: Array[int] = []
var _built_row_count := -1
var _built_two_columns := false

var _description_view := BHFieldView.new()
var _steps_view := BHFieldView.new()
var _email_view := BHFieldView.new()
var _side_pane := BHPaneView.new()
var _full_pane := BHPaneView.new()
var _side_pane_key := ""
var _full_pane_key := ""

var _pending_email := ""
## Whether the sent screen offers the email field, decided as the report is sent.
var _ask_for_email := true
var _email_note := ""
var _email_note_is_error := false

var _submission: BHSubmission
var _screenshot_texture: Texture2D
var _thumbnail_textures: Array[Texture2D] = []
## Time.get_ticks_msec() / 1000 when each thumbnail was taken.
var _thumbnail_times: Array[float] = []
var _row_widgets: Array = []
var _preview_row_widgets: Array = []
var _prompt_widgets := {true: [], false: []}
var _head_tabs: BHWidgets.BHTabs
var _preview_tabs: BHWidgets.BHTabs

## Pads: the held d-pad button or stick direction that repeats, and when it next does.
var _held_pad := {}
var _event_viewport: Viewport
var _stick_directions := {}

var _description_input: TextEdit
var _steps_input: TextEdit
var _email_input: LineEdit
var _preview_log: ScrollContainer


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_ALL
	settings = BHSettings.new()
	_w = SCREEN_SCENE.instantiate()
	_w.fill_viewport = true
	add_child(_w)
	_initialize_screen()


func n(node_name: String) -> Control:
	return _w.get_node("%" + node_name)


## The generated scene this form drives.
func widget() -> Control:
	return _w


func _initialize_screen() -> void:
	_description_input = n("DescriptionInput")
	_steps_input = n("StepsInput")
	_email_input = n("EmailInput")
	_preview_log = n("PreviewLog")
	_fill_field(_description_view, BHField.DESCRIPTION, "Description")
	_fill_field(_steps_view, BHField.STEPS, "Steps")
	_fill_field(_email_view, BHField.DESCRIPTION, "Email")
	_fill_pane(_side_pane, "Pane", n("PaneLog"), n("PaneLog"))
	_fill_pane(_full_pane, "Preview", n("PreviewLog"), n("PreviewLogLines"))

	_description_input.text_changed.connect(_on_description_changed)
	_steps_input.text_changed.connect(_on_steps_changed)
	_email_input.text_changed.connect(_on_email_changed)
	for input: Control in [_description_input, _steps_input, _email_input]:
		input.context_menu_enabled = false

	# Static copy, translatable.
	_set_text("Kicker", tr("BETAHUB"))
	_set_text("PreviewKicker", tr("BETAHUB"))
	_set_text("TypeName", tr("Report type"))
	_set_text("StepsLabel", tr("STEPS TO REPRODUCE"))
	_set_text("StepsHint", tr("Add steps if you can. It helps a lot."))
	_set_text("TermsName", tr("I accept the terms of bug reporting"))
	_set_text("TypeBugText", tr("BUG"))
	_set_text("TypeSuggestionText", tr("SUGGESTION"))
	_set_text("EmailLabel", tr("EMAIL ME WHEN IT'S FIXED"))
	_set_text("EmailHint", tr("you@example.com"))
	_set_text("GroupLabel", tr("SENDING ALONG"))

	_head_tabs = _make_tabs(n("TabsSlot"))
	_preview_tabs = _make_tabs(n("PreviewTabsSlot"))


func _fill_field(view: BHFieldView, field: BHField, prefix: String) -> void:
	view.field = field
	view.label = n(prefix + "Label")
	view.tag = n(prefix + "Tag")
	view.glow = n(prefix + "Glow")
	view.box = n(prefix + "Box")
	view.hint = n(prefix + "Hint")
	view.input = n(prefix + "Input")


func _fill_pane(pane: BHPaneView, prefix: String, log: Control, log_lines: Control) -> void:
	pane.image_size = n(prefix + "ImageSize")
	pane.image = n(prefix + "Image")
	pane.empty = n(prefix + "Empty")
	pane.frames = n(prefix + "Frames")
	pane.log = log
	pane.log_lines = log_lines
	pane.area = n(prefix + "Content")


func _set_text(node_name: String, text: String) -> void:
	(n(node_name) as Label).text = text


func _make_tabs(holder: Control) -> BHWidgets.BHTabs:
	var tabs := BHWidgets.BHTabs.new()
	tabs.set_theme(_theme)
	holder.add_child(tabs.root)
	return tabs


## settings: the addon's settings (bh_settings.gd). recorder: see `recorder`, or null.
## screenshot_path: the frame under the form, which the form owns from now on. log_text: the game
## log. capture_input: the form takes the keys, pads and the mouse cursor until it closes.
func setup(p_settings: BHSettings, p_recorder: Object, p_screenshot_path: String, p_log_text: String,
		capture_input: bool) -> void:
	settings = p_settings
	recorder = p_recorder
	screenshot_path = p_screenshot_path
	log_text = p_log_text
	_screenshot_handed = false
	_capture_time = Time.get_time_string_from_system()
	if capture_input:
		_capture_input = true
		_mouse_mode_before = Input.mouse_mode
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if recorder != null:
		recorder.stop_recording()

	_s = BHModel.BHScreenState.new()
	_s.development_build = OS.is_debug_build()
	if settings.project_id == "":
		_s.configured = false
		_s.configuration_error = "The BetaHub Project ID is not set in Project Settings > BetaHub."
	elif settings.project_token == "":
		_s.configured = false
		_s.configuration_error = "The BetaHub Project Token is not set in Project Settings > BetaHub."
	if not _s.configured:
		push_warning("BetaHub: bug reporting unavailable: %s" % _s.configuration_error)
	_s.terms_required = settings.require_terms_acceptance
	_s.bug_min_length = settings.bug_min_length
	_s.suggestion_min_length = settings.suggestion_min_length
	set_report_theme(settings.resolved_theme())

	if OS.is_debug_build() and settings.debug_prefill_form:
		_description_input.text = PREFILL_DESCRIPTION
		_steps_input.text = PREFILL_STEPS
		push_warning("BetaHub: debug prefill is on (betahub/debug_prefill_form). Anything submitted from this form is still a real report on BetaHub.")

	_build_attachments()
	_load_screenshot()
	_load_thumbnails()
	_reset_focus(BHField.DESCRIPTION)
	render()


func _enter_tree() -> void:
	_closing = false
	BHToast.report_screens_open += 1
	# Keys and pads only when the form owns the input (setup with capture_input): a game that
	# opens it without capturing keeps its controls.
	if _capture_input:
		_focus_self.call_deferred()


func _exit_tree() -> void:
	BHToast.report_screens_open = maxi(0, BHToast.report_screens_open - 1)
	# Removed some other way than close() (a scene change, the game's own code): the report still
	# gets published, and the recorder runs again unless a send owns it.
	if not _closing:
		if _submission != null:
			_submission.publish_when_ready()
		if not _recording_handed:
			_ensure_recording()
	_detach()
	if _capture_input:
		Input.mouse_mode = _mouse_mode_before
		_capture_input = false
	# The form's screenshot, unless the submission took it over.
	if not _screenshot_handed and screenshot_path != "" and FileAccess.file_exists(screenshot_path):
		DirAccess.remove_absolute(screenshot_path)
	if not _closed_emitted:
		_closed_emitted = true
		closed.emit()


## Re-colours the form: a built-in theme's name (bh_styles.json) or a dictionary of --bh-* tokens.
func set_report_theme(theme: Variant) -> void:
	_theme = theme
	BHStyler.set_theme(_w, theme)
	for row in _row_widgets + _preview_row_widgets:
		row.set_theme(theme)
	for tabs in [_head_tabs, _preview_tabs]:
		if tabs != null:
			tabs.set_theme(theme)
	for side in _prompt_widgets:
		for item in _prompt_widgets[side]:
			item.set_theme(theme)
	_side_pane_key = ""
	_full_pane_key = ""


## The project's shortest descriptions BetaHub takes, replacing the settings' minimums.
func set_description_minimums(bug: int, suggestion: int) -> void:
	_s.bug_min_length = bug
	_s.suggestion_min_length = suggestion
	render()


func _focus_self() -> void:
	if is_inside_tree():
		grab_focus()


func _ensure_recording() -> void:
	if recorder != null:
		recorder.start_recording(settings.max_recorded_frames, settings.max_recording_duration)


# ----------------------------------------------------------------------------- model

func _build_attachments() -> void:
	_attachments = BHAttachments.BHAttachmentSet.new()
	if screenshot_path != "" and FileAccess.file_exists(screenshot_path):
		var shot := BHAttachments.BHAttachment.new(BHAttachments.SCREENSHOT, tr("Screenshot"), BHAttachments.BHKind.IMAGE)
		shot.meta = tr("this frame")
		shot.file_path = screenshot_path
		shot.included_by_default = settings.include_screenshot_by_default
		# Kept after the upload: after a failed publish, Try again sends it again.
		shot.remove_after_upload = false
		_attachments.add(shot)
	if recorder != null and recorder.is_available():
		var clip := BHAttachments.BHAttachment.new(BHAttachments.RECORDING,
				tr("Last %d s of play") % settings.max_recording_duration, BHAttachments.BHKind.CLIP)
		clip.meta = tr("video")
		clip.included_by_default = settings.include_video_by_default
		clip.remove_after_upload = true
		_attachments.add(clip)
	if log_text != "":
		var log := BHAttachments.BHAttachment.new(BHAttachments.GAME_LOG, tr("Game log"), BHAttachments.BHKind.LOG)
		log.meta = BHAttachments.format_file_size(log_text.to_utf8_buffer().size())
		log.text_content = log_text
		log.included_by_default = settings.include_game_log_by_default
		_attachments.add(log)
	_update_visible_items()


## BetaHub takes only the screenshot with a suggestion.
func _update_visible_items() -> void:
	_visible_items.clear()
	var items := _attachments.items()
	for i in items.size():
		if _s.report_type == BHReportType.BUG or items[i].id == BHAttachments.SCREENSHOT:
			_visible_items.append(i)
	_built_row_count = -1


func _load_screenshot() -> void:
	_screenshot_texture = null
	if _attachments.find(BHAttachments.SCREENSHOT) != null:
		var image := Image.load_from_file(screenshot_path)
		if image != null and not image.is_empty():
			_screenshot_texture = ImageTexture.create_from_image(image)


func _load_thumbnails() -> void:
	_thumbnail_textures.clear()
	_thumbnail_times.clear()
	if recorder == null:
		return
	for thumbnail: Dictionary in recorder.get_thumbnails():
		var image: Image = thumbnail["image"]
		if image != null and not image.is_empty():
			_thumbnail_textures.append(ImageTexture.create_from_image(image))
			_thumbnail_times.append(float(thumbnail["captured_at"]))


func _visible_item(index: int) -> BHAttachments.BHAttachment:
	if index < 0 or index >= _visible_items.size():
		return null
	return _attachments.items()[_visible_items[index]]


func _visible_count() -> int:
	return _visible_items.size()


func _reset_focus(initial: BHField) -> void:
	_s.focus.reset(BHModel.fields_for(_s.report_type, _s.terms_required), _visible_count(), initial)


func _sync_state() -> void:
	if _submission != null and _submission.is_sent_despite_failure():
		_s.screen = BHScreen.SENT
	elif _submission != null and _submission.get_state() != BHModel.BHSubmissionState.FAILED:
		_s.screen = BHModel.screen_for(_submission.get_state())
	else:
		_s.screen = _local_screen
	_s.description = _description_input.text
	_s.steps = _steps_input.text
	_s.email = _email_input.text
	var typing := _typing_now()
	_s.typing = typing["typing"]
	_s.typing_field = typing["field"]
	# Typing, even after a click into a field that the form never sees, takes back a press of Back.
	_s.close_armed = _s.close_armed and not _s.typing
	_s.typing_email = typing["email"]
	_s.pad_glyphs = _glyph_set != BHGlyphSet.KEYBOARD
	var included: Array[bool] = []
	for i in _visible_count():
		included.append(_attachments.is_included(_visible_item(i).id))
	_s.attachment_included = included
	_preview_index = clampi(_preview_index, 0, _visible_count() - 1) if _visible_count() > 0 else 0
	var preview_item := _visible_item(_preview_index)
	_s.preview_is_log = preview_item != null and preview_item.kind == BHAttachments.BHKind.LOG
	_s.issue_id = _submission.get_issue_id() if _submission != null else ""
	_s.can_email = _ask_for_email and _submission != null and _submission.can_set_reporter_email() and _pending_email == ""
	_s.email_saved = _submission != null and _submission.is_email_saved()


func _input_for(field: BHField) -> Control:
	match field:
		BHField.DESCRIPTION:
			return _description_input
		BHField.STEPS:
			return _steps_input
	return null


## Which field has the keyboard: {typing, field, email}.
func _typing_now() -> Dictionary:
	if _description_input.has_focus():
		return {"typing": true, "field": BHField.DESCRIPTION, "email": false}
	if _steps_input.has_focus():
		return {"typing": true, "field": BHField.STEPS, "email": false}
	if _email_input.has_focus():
		return {"typing": true, "field": BHField.DESCRIPTION, "email": true}
	return {"typing": false, "field": BHField.DESCRIPTION, "email": false}


func _pane_shows_attachment() -> bool:
	return _s.screen == BHScreen.COMPOSE and _s.configured and not _s.focus.on_field() \
			and _visible_item(_s.focus.attachment()) != null


# ----------------------------------------------------------------------------- input

func _owns_keys() -> bool:
	if _capture_input:
		return true
	var focused := get_viewport().gui_get_focus_owner()
	return focused != null and (focused == self or is_ancestor_of(focused))


func _input(event: InputEvent) -> void:
	if _closing or not is_visible_in_tree():
		return
	# Acting on the event can close the form, which takes it out of the viewport.
	_event_viewport = get_viewport()
	if event is InputEventMouseButton:
		_on_mouse_button(event)
	elif event is InputEventMouseMotion:
		_on_mouse_move()
	elif _owns_keys():
		if event is InputEventKey:
			_on_key(event)
		elif event is InputEventJoypadButton:
			_on_pad_button(event)
		elif event is InputEventJoypadMotion:
			_on_pad_motion(event)


func _handled() -> void:
	_event_viewport.set_input_as_handled()


func _note_device(pad_device := -1) -> void:
	var new_set := _glyph_set
	if pad_device >= 0:
		new_set = BHGlyphs.pad_set_for_name(Input.get_joy_name(pad_device))
		_pointer = false
	else:
		new_set = BHGlyphSet.KEYBOARD
	if new_set != _glyph_set:
		_glyph_set = new_set
		render()


func _on_key(event: InputEventKey) -> void:
	if not event.pressed:
		if _capture_input:
			_handled()
		return
	_note_device()
	_sync_state()
	var ctrl := event.ctrl_pressed or event.meta_pressed
	var intent := BHGlyphs.intent_for_key(event.keycode, event.physical_keycode, ctrl, event.shift_pressed)
	if _s.typing:
		# Typing: our verbs first, everything else reaches the text field.
		if event.keycode == KEY_ESCAPE:
			act(BHAction.BACK)
		elif event.keycode == KEY_TAB:
			act(BHAction.PREV if event.shift_pressed else BHAction.NEXT)
		# Up from the first character or down from the last leaves the field, as Tab does; with
		# Shift, or with text selected, the arrows select as in any text field.
		elif not _s.typing_email and (event.keycode == KEY_UP or event.keycode == KEY_DOWN) \
				and BHModel.arrow_leaves_field(event.shift_pressed, _text_selected(), _caret_at_edge(event.keycode == KEY_UP)):
			act(BHAction.PREV if event.keycode == KEY_UP else BHAction.NEXT)
		elif intent.has_action and intent.action == BHAction.SEND and ctrl:
			act(BHAction.SEND)
		elif _s.typing_email and (event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER):
			act(BHAction.BACK)
		else:
			return
		_handled()
		return
	_handled_by_intent(intent)
	# The shortcut only opens the form: pressed again, it would lose what the player wrote. Taken
	# here so it does not reach the game; Esc closes the form. Other keys stay the form's too.
	if _capture_input or (settings.enable_shortcut and event.keycode == settings.shortcut_key):
		_handled()


## Acts on what a press asks for; whether it asked for anything.
func _handled_by_intent(intent: BHGlyphs.BHIntent) -> bool:
	if intent.has_action:
		act(intent.action)
	elif intent.has_move:
		move(intent.direction)
	elif intent.scroll != 0:
		_scroll_preview(intent.scroll)
	else:
		return false
	_handled()
	return true


func _on_pad_button(event: InputEventJoypadButton) -> void:
	_handled()
	if not event.pressed:
		_held_pad.erase(event.button_index)
		return
	_note_device(event.device)
	_pad_press(BHGlyphs.intent_for_pad_button(event.button_index, _glyph_set))
	if event.button_index in [JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT]:
		_held_pad[event.button_index] = {"device": event.device, "next": PAD_REPEAT_DELAY}


## A pad press: as a key, except that while typing a pad cannot type, so only Back and Send
## reach the form and nothing moves focus out of the field.
func _pad_press(intent: BHGlyphs.BHIntent) -> void:
	_sync_state()
	if _s.typing:
		if intent.has_action and (intent.action == BHAction.BACK or intent.action == BHAction.SEND):
			act(intent.action)
		return
	_handled_by_intent(intent)


func _on_pad_motion(event: InputEventJoypadMotion) -> void:
	_handled()
	var stick := -1
	if event.axis == JOY_AXIS_LEFT_X or event.axis == JOY_AXIS_LEFT_Y:
		stick = BHGlyphs.BHStick.LEFT
	elif event.axis == JOY_AXIS_RIGHT_X or event.axis == JOY_AXIS_RIGHT_Y:
		stick = BHGlyphs.BHStick.RIGHT
	if stick < 0:
		return
	var x := Input.get_joy_axis(event.device, JOY_AXIS_LEFT_X if stick == BHGlyphs.BHStick.LEFT else JOY_AXIS_RIGHT_X)
	var y := Input.get_joy_axis(event.device, JOY_AXIS_LEFT_Y if stick == BHGlyphs.BHStick.LEFT else JOY_AXIS_RIGHT_Y)
	var direction := _stick_direction(x, y)
	if direction == _stick_directions.get(stick, -1):
		return
	_stick_directions[stick] = direction
	if direction < 0:
		return
	_note_device(event.device)
	_pad_press(BHGlyphs.intent_for_stick(stick, direction))
	_stick_directions[stick] = direction
	_held_pad["stick%d" % stick] = {"device": event.device, "next": PAD_REPEAT_DELAY, "stick": stick, "direction": direction}


static func _stick_direction(x: float, y: float) -> int:
	if maxf(absf(x), absf(y)) < STICK_THRESHOLD:
		return -1
	if absf(x) > absf(y):
		return BHModel.BHDirection.RIGHT if x > 0.0 else BHModel.BHDirection.LEFT
	return BHModel.BHDirection.DOWN if y > 0.0 else BHModel.BHDirection.UP


func _repeat_held_pad(delta: float) -> void:
	for key in _held_pad.keys():
		var held: Dictionary = _held_pad[key]
		if held.has("stick"):
			if _stick_directions.get(held["stick"], -1) != held["direction"]:
				_held_pad.erase(key)
				continue
		elif not Input.is_joy_button_pressed(held["device"], key):
			_held_pad.erase(key)
			continue
		held["next"] -= delta
		if held["next"] > 0.0:
			continue
		held["next"] = PAD_REPEAT_INTERVAL
		if held.has("stick"):
			_pad_press(BHGlyphs.intent_for_stick(held["stick"], held["direction"]))
		else:
			_pad_press(BHGlyphs.intent_for_pad_button(key, _glyph_set))


func _on_mouse_move() -> void:
	if not _pointer or _glyph_set != BHGlyphSet.KEYBOARD:
		_pointer = true
		_glyph_set = BHGlyphSet.KEYBOARD
		render()


func _on_mouse_button(event: InputEventMouseButton) -> void:
	if not event.pressed:
		return
	var at := event.position
	if event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		_sync_state()
		if _s.screen == BHScreen.PREVIEW:
			_scroll_preview(-1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1)
			_handled()
		return
	if event.button_index != MOUSE_BUTTON_LEFT:
		return
	# The prompt bar, the tabs and the rows take their own clicks, as Unreal's child widgets do.
	if _click_prompt(at) or _click_tabs(at) or _click_rows(at):
		_handled()
		_focus_self()
		return
	# A click into a text field places the caret there; the scroll bar scrolls.
	for input: Control in [_description_input, _steps_input, _email_input]:
		if BHView.is_under(input, at) and _is_editable(input):
			return
	if BHView.is_under(_preview_log.get_v_scroll_bar(), at):
		return
	_click_screen(at)
	_handled()
	# Keep focus on the form, so keys and pads keep working after a click anywhere on it.
	_focus_self()


static func _is_editable(input: Control) -> bool:
	return input.editable


func _click_prompt(at: Vector2) -> bool:
	for side in _prompt_widgets:
		for item in _prompt_widgets[side]:
			if BHView.is_under(item.root, at):
				if item.answers_click():
					act(item.action)
				return true
	return false


func _click_tabs(at: Vector2) -> bool:
	for tabs: BHWidgets.BHTabs in [_head_tabs, _preview_tabs]:
		var tab := tabs.tab_at(at)
		if tab >= 0:
			_on_tab_clicked(tab)
			return true
	return false


func _click_rows(at: Vector2) -> bool:
	for i in _row_widgets.size():
		var row: BHWidgets.BHAttachmentRow = _row_widgets[i]
		if row.interactive and row.is_under(at):
			if row.is_on_check(at):
				_on_row_check_clicked(i)
			else:
				_on_row_clicked(i)
			return true
	for i in _preview_row_widgets.size():
		var row: BHWidgets.BHAttachmentRow = _preview_row_widgets[i]
		if row.is_under(at):
			if row.is_on_check(at):
				_on_preview_row_check_clicked(i)
			else:
				_on_preview_row_clicked(i)
			return true
	return false


## A click on the form itself: it selects; only the switch's values and the checkbox change anything.
func _click_screen(at: Vector2) -> void:
	_sync_state()
	_s.close_armed = false
	var compose := _s.screen == BHScreen.COMPOSE and _s.configured
	if compose and (BHView.is_under(n("TypeBug"), at) or BHView.is_under(n("TypeSuggestion"), at)):
		_click_field(BHField.TYPE)
		_set_type(BHReportType.BUG if BHView.is_under(n("TypeBug"), at) else BHReportType.SUGGESTION)
	elif compose and BHView.is_under(n("TypeRowBox"), at):
		_click_field(BHField.TYPE)
	elif compose and _s.terms_required and BHView.is_under(n("TermsCheck"), at):
		_click_field(BHField.TERMS)
		_s.terms_accepted = not _s.terms_accepted
		render()
	elif compose and BHView.is_under(n("TermsRowBox"), at):
		_click_field(BHField.TERMS)
	elif _s.screen == BHScreen.SENT and BHView.is_under(n("LinkRowBox"), at):
		_stop_typing()
		_s.sent_focus = BHModel.BHSentFocus.LINK
		_copy_link()
		render()
	elif _pane_shows_attachment() and BHView.is_under(n("CaptionAction"), at):
		_open_preview(_s.focus.attachment())
	elif _s.typing:
		_stop_typing()


func _click_field(field: BHField) -> void:
	_stop_typing()
	_s.focus.focus_field(field)
	render()


func _on_description_changed() -> void:
	_s.close_armed = false
	_limit_text(_description_input, BHModel.DESCRIPTION_LIMIT)
	render()


func _on_steps_changed() -> void:
	_s.close_armed = false
	_limit_text(_steps_input, BHModel.STEPS_LIMIT)
	render()


func _on_email_changed(_text: String) -> void:
	_limit_text(_email_input, BHModel.EMAIL_LIMIT)
	if _email_note_is_error:
		_email_note = ""
		_email_note_is_error = false
	render()


## Limits are in UTF-16 units, as Unreal and Unity count them.
func _limit_text(input: Control, limit: int) -> void:
	var text: String = input.text
	var cut := _cut_to_utf16(text, limit)
	if cut.length() == text.length():
		return
	input.text = cut
	if input is TextEdit:
		var edit := input as TextEdit
		var last := edit.get_line_count() - 1
		edit.set_caret_line(last)
		edit.set_caret_column(edit.get_line(last).length())
	else:
		(input as LineEdit).caret_column = cut.length()


## The longest start of text that is at most limit UTF-16 units, never splitting a character.
static func _cut_to_utf16(text: String, limit: int) -> String:
	const BMP_END := 0x10000
	var units := 0
	for i in text.length():
		units += 2 if text.unicode_at(i) >= BMP_END else 1
		if units > limit:
			return text.substr(0, i)
	return text


# ----------------------------------------------------------------------------- actions

## What a key, a pad button or a prompt asks for.
func act(action: BHAction) -> void:
	if action != BHAction.BACK:
		_s.close_armed = false
	_act_on_screen(action)
	# Text set from code changes no state of ours but still changes tags and prompts.
	if not _closing:
		render()


func _act_on_screen(action: BHAction) -> void:
	_sync_state()
	match _s.screen:
		BHScreen.PREVIEW:
			# The key that opened the preview (P, or the pad's left face button) closes it, as do Back and the report tab.
			if action == BHAction.BACK or action == BHAction.ALT or action == BHAction.TAB_REPORT:
				_local_screen = BHScreen.COMPOSE
				_s.focus.focus_attachment(_preview_index)
				render()
			elif action == BHAction.CONFIRM:
				_toggle_attachment(_preview_index)
			elif action == BHAction.NAVIGATE or action == BHAction.NEXT:
				_move_preview(1)
			elif action == BHAction.PREV:
				_move_preview(-1)
			elif action == BHAction.SCROLL or action == BHAction.SCROLL_DOWN:
				_scroll_preview(1)
			elif action == BHAction.SCROLL_UP:
				_scroll_preview(-1)
		BHScreen.COMPOSE:
			_act_compose(action)
		BHScreen.UPLOADING:
			if action == BHAction.BACK:
				close()
		BHScreen.SENT:
			_act_sent(action)


func _act_compose(action: BHAction) -> void:
	_sync_state()
	if not _s.configured:
		if action == BHAction.BACK:
			close()
		return
	match action:
		BHAction.SEND:
			if BHModel.can_send(_s):
				submit_report()
			else:
				_s.send_refused = true
		BHAction.BACK:
			if _s.typing:
				_stop_typing()
			elif not _s.close_armed and BHModel.has_unsent_text(_s):
				# Closing loses what the player wrote: the next press does it, the prompt says so.
				_s.close_armed = true
			else:
				close()
		BHAction.NEXT, BHAction.PREV:
			_step_focus(1 if action == BHAction.NEXT else -1)
		BHAction.CHANGE_TYPE:
			_switch_type()
		BHAction.TAB_ATTACHMENTS:
			_open_preview(_s.focus.last_attachment() if _s.focus.on_field() else _s.focus.attachment())
		BHAction.CONFIRM:
			if not _s.focus.on_field():
				_toggle_attachment(_s.focus.attachment())
			elif _s.focus.field() == BHField.TYPE:
				# Left and right or a click choose the type; Confirm takes it and goes on to the
				# description, typing there on a keyboard as Tab does.
				_s.focus.focus_field(BHField.DESCRIPTION)
				if _glyph_set == BHGlyphSet.KEYBOARD:
					_start_typing(BHField.DESCRIPTION)
			elif _s.focus.field() == BHField.TERMS:
				_s.terms_accepted = not _s.terms_accepted
				render()
			else:
				_start_typing(_s.focus.field())
		BHAction.ALT:
			if not _s.focus.on_field():
				_open_preview(_s.focus.attachment())
			elif _s.focus.field() == BHField.TERMS:
				if settings.terms_url != "":
					OS.shell_open(settings.terms_url)
			else:
				_open_preview(_s.focus.last_attachment())


func _act_sent(action: BHAction) -> void:
	match action:
		BHAction.BACK:
			if _s.typing:
				_stop_typing()
			else:
				close()
		BHAction.CONFIRM:
			if BHModel.link_focused(_s):
				_copy_link()
			elif _s.can_email:
				_start_typing(BHField.DESCRIPTION)
		BHAction.NEXT, BHAction.PREV:
			if _s.can_email:
				_stop_typing()
				_s.sent_focus = BHModel.BHSentFocus.LINK if _s.sent_focus == BHModel.BHSentFocus.EMAIL else BHModel.BHSentFocus.EMAIL
				render()
		BHAction.ALT:
			_copy_link()
		BHAction.SEND:
			if _s.can_email:
				_send_email()


func move(direction: BHModel.BHDirection) -> void:
	_sync_state()
	_s.close_armed = false
	var vertical := direction == BHModel.BHDirection.UP or direction == BHModel.BHDirection.DOWN
	if _s.screen == BHScreen.PREVIEW:
		if vertical:
			_move_preview(1 if direction == BHModel.BHDirection.DOWN else -1)
		return
	if _s.screen == BHScreen.SENT:
		if _s.can_email and not _s.typing and vertical:
			_s.sent_focus = BHModel.BHSentFocus.EMAIL if direction == BHModel.BHDirection.UP else BHModel.BHSentFocus.LINK
			render()
		return
	if _s.screen == BHScreen.COMPOSE and _s.configured and not _s.typing:
		# Left and right on the type row choose the type, as on a game's settings screen.
		if _s.focus.on_field() and _s.focus.field() == BHField.TYPE and not vertical:
			_set_type(BHReportType.BUG if direction == BHModel.BHDirection.LEFT else BHReportType.SUGGESTION)
			return
		_s.focus.move(direction)
		render()


## Tab, Shift+Tab, or an arrow out of a field's first or last character: the next or previous item.
func _step_focus(delta: int) -> void:
	_sync_state()
	if _s.typing and not _s.typing_email:
		_s.focus.focus_field(_s.typing_field)
	_s.focus.step(delta)
	# On a keyboard, Tab into a text field types there, as in a browser.
	if _s.focus.on_field() and _input_for(_s.focus.field()) != null and _glyph_set == BHGlyphSet.KEYBOARD:
		_start_typing(_s.focus.field())
		return
	_stop_typing()
	render()


## Whether the text field being typed in has a selection.
func _text_selected() -> bool:
	var input := _input_for(_s.typing_field) as TextEdit
	return input != null and input.has_selection()


## The caret of the field being typed in sits before its first character, or after its last.
func _caret_at_edge(at_start: bool) -> bool:
	var input := _input_for(_s.typing_field) as TextEdit
	if input == null:
		return false
	if at_start:
		return input.get_caret_line() == 0 and input.get_caret_column() == 0
	var last := input.get_line_count() - 1
	return input.get_caret_line() == last and input.get_caret_column() >= input.get_line(last).length()


func _move_preview(delta: int) -> void:
	var count := _visible_count()
	if count == 0:
		return
	_preview_index = posmod(_preview_index + delta, count)
	_s.log_at_top = false
	_s.log_at_end = true
	render()


func _scroll_preview(pages: int) -> void:
	_sync_state()
	if _s.screen != BHScreen.PREVIEW or not _s.preview_is_log:
		return
	var page := maxf(1.0, _preview_log.size.y * SCROLL_PAGE_SHARE)
	var offset := clampf(_preview_log.scroll_vertical + pages * page, 0.0, _log_scroll_end())
	_preview_log.scroll_vertical = int(offset)


func _log_scroll_end() -> float:
	var bar := _preview_log.get_v_scroll_bar()
	return maxf(0.0, bar.max_value - bar.page)


func _open_preview(index: int) -> void:
	if _visible_item(index) == null:
		return
	_stop_typing()
	_preview_index = index
	# A log opens at its newest line.
	_s.log_at_top = false
	_s.log_at_end = true
	_local_screen = BHScreen.PREVIEW
	_full_pane_key = ""
	render()


func _toggle_attachment(index: int) -> void:
	_sync_state()
	var item := _visible_item(index)
	if item == null or (_s.screen != BHScreen.COMPOSE and _s.screen != BHScreen.PREVIEW):
		return
	_attachments.toggle(item.id)
	render()


func _switch_type() -> void:
	_s.report_type = BHReportType.SUGGESTION if _s.report_type == BHReportType.BUG else BHReportType.BUG
	_update_visible_items()
	_reset_focus(BHField.TYPE)
	render()


func _on_row_clicked(index: int) -> void:
	_sync_state()
	_s.close_armed = false
	if _s.screen != BHScreen.COMPOSE or not _s.configured:
		return
	_stop_typing()
	_s.focus.focus_attachment(index)
	render()


func _on_row_check_clicked(index: int) -> void:
	_sync_state()
	_s.close_armed = false
	if _s.screen != BHScreen.COMPOSE or not _s.configured:
		return
	_stop_typing()
	_s.focus.focus_attachment(index)
	_toggle_attachment(index)


func _on_preview_row_clicked(index: int) -> void:
	_sync_state()
	if _s.screen != BHScreen.PREVIEW:
		return
	if _preview_index != index:
		_move_preview(index - _preview_index)


func _on_preview_row_check_clicked(index: int) -> void:
	_sync_state()
	if _s.screen != BHScreen.PREVIEW:
		return
	if _preview_index != index:
		_move_preview(index - _preview_index)
	_toggle_attachment(index)


func _on_tab_clicked(tab: BHModel.BHTab) -> void:
	_sync_state()
	if tab == BHModel.BHTab.ATTACHMENTS and _s.screen == BHScreen.COMPOSE and _s.configured:
		act(BHAction.TAB_ATTACHMENTS)
	elif tab == BHModel.BHTab.REPORT and _s.screen == BHScreen.PREVIEW:
		act(BHAction.TAB_REPORT)


func _set_type(report_type: BHReportType) -> void:
	if _s.report_type != report_type:
		_switch_type()


func _start_typing(field: BHField) -> void:
	_sync_state()
	var input: Control = _email_input if _s.screen == BHScreen.SENT else _input_for(field)
	if input == null:
		return
	input.grab_focus()
	# Continue where the text ends, as the Unity widget does.
	if input is TextEdit:
		var edit := input as TextEdit
		var last := edit.get_line_count() - 1
		edit.set_caret_line(last)
		edit.set_caret_column(edit.get_line(last).length())
	else:
		(input as LineEdit).caret_column = (input as LineEdit).text.length()
	render()


func _stop_typing() -> void:
	if _typing_now()["typing"]:
		_focus_self()
		if not has_focus():
			get_viewport().gui_release_focus()
		render()


func _send_email() -> void:
	var email := _email_input.text.strip_edges()
	if not BHModel.looks_like_email(email):
		_email_note = tr("That doesn't look like an email address.")
		_email_note_is_error = true
		render()
		return
	_email_note = ""
	_email_note_is_error = false
	_pending_email = email
	_stop_typing()
	_submission.set_reporter_email(email)
	_submission.publish(true)
	render()


func _copy_link() -> void:
	if _submission == null or _submission.get_issue_url() == "":
		return
	DisplayServer.clipboard_set(_submission.get_issue_url())
	_link_copied = true
	render()


## Closes the form. A report waiting to be published is published; an upload in progress
## continues under a toast.
func close() -> void:
	if _closing:
		return
	_closing = true
	_stop_typing()
	if _submission != null:
		# Published now, or as soon as the draft exists; an email already sent publishes it anyway.
		_submission.publish_when_ready()
		if not _submission.is_finished() and get_parent() != null:
			var toast := BHToast.new()
			toast.observe(_submission, _theme)
			# Over the menu the form was opened from, as the form was.
			get_parent().add_child(toast)
		_detach()
	if not _recording_handed:
		_ensure_recording()
	if get_parent() != null:
		get_parent().remove_child(self)
	queue_free()


# ----------------------------------------------------------------------------- submission

func submit_report() -> void:
	_sync_state()
	if (_submission != null and not _submission.is_finished()) or not BHModel.can_send(_s):
		return
	_stop_typing()
	_s.submission_error = ""
	_local_screen = BHScreen.COMPOSE

	var content := BHIssueClient.BHReportContent.new()
	content.description = _s.description.strip_edges()
	content.steps_to_reproduce = _s.steps.strip_edges() if _s.report_type == BHReportType.BUG else ""
	content.release_label = settings.release_label
	# The game's own data; none with a suggestion.
	if _s.report_type == BHReportType.BUG and custom_fields.is_valid():
		content.custom_fields = BHHttpIssueClient.BHApi.clean_custom_fields(custom_fields.call(_s.report_type, content.description))

	var included: Array = []
	for i in _visible_count():
		if _attachments.is_included(_visible_item(i).id):
			included.append(_visible_item(i))
	# The submission now deletes an included screenshot; one left out stays the form's to delete.
	_screenshot_handed = included.any(func(a: BHAttachments.BHAttachment) -> bool: return a.id == BHAttachments.SCREENSHOT)

	# Decided for this report as it is sent: the sent screen then offers the email field, or not.
	_ask_for_email = asks_for_email.call(settings.ask_for_email) if asks_for_email.is_valid() else settings.ask_for_email

	var options := BHSubmission.BHOptions.new()
	options.wait_for_upload = settings.media_upload_mode == BHSettings.BHMediaUploadMode.WAIT_FOR_UPLOAD
	options.auto_publish = _s.report_type == BHReportType.SUGGESTION

	# An included recording is the send's to save; the recorder runs again right after the save,
	# or after a failure before it, whatever happens to this form meanwhile.
	_recording_handed = recorder != null and included.any(func(a: BHAttachments.BHAttachment) -> bool: return a.kind == BHAttachments.BHKind.CLIP)
	var resume := BHRecordingResume.new(recorder, settings.max_recorded_frames, settings.max_recording_duration)
	# Through lambdas that hold it: a bare method reference would not, and nothing else does.
	options.save_recording = func() -> String: return resume.save()

	var client: BHIssueClient = make_issue_client.call(_s.report_type, _ask_for_email) if make_issue_client.is_valid() \
			else _default_issue_client(_s.report_type, _ask_for_email)

	_detach()
	_submission = BHSubmission.new()
	_submission.state_changed.connect(_on_submission_state_changed)
	_submission.attachment_upload_changed.connect(_on_attachment_upload_changed)
	_submission.reporter_email_done.connect(_on_reporter_email_done)
	if _recording_handed:
		# Bound to the submission, not to this form, so it runs even after the form is gone.
		_submission.state_changed.connect(func(changed: RefCounted) -> void: resume.on_state_changed(changed))
	submission_started.emit(_submission)
	_submission.start(client, content, included, options)
	render()


## The HTTP client for the project in the settings.
func _default_issue_client(report_type: BHReportType, ask: bool) -> BHIssueClient:
	var target := BHHttpIssueClient.BHApiTarget.from_settings(settings)
	if report_type == BHReportType.BUG:
		return BHHttpIssueClient.BHBugClient.new(target, ask)
	return BHHttpIssueClient.BHFeatureRequestClient.new(target)


## Restarts the recorder once, after the send saved the recording or failed before it.
class BHRecordingResume:
	var _recorder: Object
	var _fps: int
	var _seconds: int
	var _resumed := false

	func _init(p_recorder: Object, fps: int, seconds: int) -> void:
		_recorder = p_recorder
		_fps = fps
		_seconds = seconds

	func save() -> String:
		var saved: String = _recorder.save_recording() if _recorder != null else ""
		resume()
		return saved

	func resume() -> void:
		if _resumed:
			return
		_resumed = true
		if _recorder != null:
			_recorder.start_recording(_fps, _seconds)

	func on_state_changed(changed: RefCounted) -> void:
		if changed.get_state() == BHModel.BHSubmissionState.FAILED:
			resume()


func _on_submission_state_changed(changed: RefCounted) -> void:
	if changed != _submission:
		return
	if changed.is_sent_despite_failure():
		# BetaHub has the draft and publishes it by itself: sent, and a resend would duplicate it.
		_recording_handed = false
		_email_note = tr("Couldn't finish sending. BetaHub publishes the report within minutes.")
		_email_note_is_error = false
	elif changed.get_state() == BHModel.BHSubmissionState.FAILED:
		_s.submission_error = changed.get_error()
		_local_screen = BHScreen.COMPOSE
		# Nothing reached BetaHub: the form keeps its screenshot, and a retry starts a new report.
		_screenshot_handed = false
		_recording_handed = false
		_detach()
	render()


func _on_attachment_upload_changed(changed: RefCounted, _attachment_id: String) -> void:
	if changed == _submission:
		_render_rows()


func _on_reporter_email_done(changed: RefCounted, error: String) -> void:
	if changed != _submission or error == "":
		render()
		return
	_pending_email = ""
	# The publish was requested with the email and goes ahead without it.
	_email_note = tr("Couldn't save your email, so the report is sent without it.")
	_email_note_is_error = true
	render()


func _detach() -> void:
	if _submission == null:
		return
	for connection in [[_submission.state_changed, _on_submission_state_changed],
			[_submission.attachment_upload_changed, _on_attachment_upload_changed],
			[_submission.reporter_email_done, _on_reporter_email_done]]:
		if (connection[0] as Signal).is_connected(connection[1]):
			(connection[0] as Signal).disconnect(connection[1])
	if _submission.get_state() == BHModel.BHSubmissionState.FAILED and not _submission.is_sent_despite_failure():
		_submission = null


## The report on its way, or null.
func get_submission() -> RefCounted:
	return _submission


# ----------------------------------------------------------------------------- tick

func _process(delta: float) -> void:
	if _closing:
		return
	# Typing starts and ends outside our key handlers too (a click into a field, a focus change).
	var was_typing := _s.typing
	var was_field := _s.typing_field
	var was_email := _s.typing_email
	var now := _typing_now()
	if now["typing"] != was_typing or (now["typing"] and (now["field"] != was_field or now["email"] != was_email)):
		if now["typing"] and not now["email"]:
			_s.focus.focus_field(now["field"])
		if now["typing"] and now["email"]:
			_s.sent_focus = BHModel.BHSentFocus.EMAIL
		render()
	if _scroll_log_to_end and _log_scroll_end() > 0.0:
		_scroll_log_to_end = false
		_preview_log.scroll_vertical = int(_log_scroll_end())
	# The log scrolls a frame after the key or the wheel (and on open, to its end).
	if _update_log_edges():
		_render_prompts()
	# Focus lost to nothing (alt-tab, a click outside the form): take it back, or keys and pads
	# would reach the game under the form. Another control keeps it.
	if _capture_input and get_viewport().gui_get_focus_owner() == null:
		_focus_self()
	_repeat_held_pad(delta)
	_update_pane_sizes()
	_update_hover()
	for side in _prompt_widgets:
		for item in _prompt_widgets[side]:
			item.tick(delta)
	for pane in [_side_pane, _full_pane]:
		for frame in pane.clip_frames:
			frame.tick()


func _update_pane_sizes() -> void:
	var width := n("PaneSize").size.x
	if width > 0.0:
		var height := roundf(width * PANE_ASPECT)
		if not is_equal_approx(BHView.size_override(n("PaneSize"), "h"), height):
			BHView.set_size_override(n("PaneSize"), "h", height)
	for pane: BHPaneView in [_side_pane, _full_pane]:
		var area := pane.area.size
		if pane.is_image and _screenshot_texture != null and area.x > 0 and not area.is_equal_approx(pane.fitted_area):
			pane.fitted_area = area
			BHView.fit_image(pane.image, pane.image_size, _screenshot_texture, area, true)


func _update_hover() -> void:
	var compose := _s.screen == BHScreen.COMPOSE and _s.configured
	var p := get_viewport().get_mouse_position() if _pointer else Vector2(-1, -1)
	var on := func(node_name: String) -> bool: return _pointer and BHView.is_under(n(node_name), p)
	BHView.set_class(n("TypeRowBox"), "row--hover", compose and on.call("TypeRowBox"))
	BHView.set_class(n("TermsRowBox"), "row--hover", compose and on.call("TermsRowBox"))
	BHView.set_class(n("TermsCheckBox"), "check--hover", compose and on.call("TermsCheck"))
	# Only the value not chosen reacts: the chosen one is filled already.
	BHView.set_class(n("TypeBugText"), "switch-text--hover", compose and _s.report_type != BHReportType.BUG and on.call("TypeBug"))
	BHView.set_class(n("TypeSuggestionText"), "switch-text--hover",
			compose and _s.report_type != BHReportType.SUGGESTION and on.call("TypeSuggestion"))
	BHView.set_class(n("DescriptionBox"), "box--hover", compose and on.call("DescriptionBox"))
	BHView.set_class(n("StepsBox"), "box--hover", compose and on.call("StepsBox"))
	BHView.set_class(n("EmailBox"), "box--hover", _s.screen == BHScreen.SENT and _s.can_email and on.call("EmailBox"))
	BHView.set_class(n("LinkRowBox"), "row--hover", _s.screen == BHScreen.SENT and on.call("LinkRowBox"))
	BHView.set_class(n("CaptionAction"), "caption-action--hover", _pane_shows_attachment() and on.call("CaptionAction"))
	for side in _prompt_widgets:
		for item in _prompt_widgets[side]:
			item.set_hover(_pointer and BHView.is_under(item.root, p))
	for tabs: BHWidgets.BHTabs in [_head_tabs, _preview_tabs]:
		tabs.set_hover(tabs.tab_at(p) if _pointer else -1)
	for row in _row_widgets + _preview_row_widgets:
		row.update_hover(p, _pointer and row.is_under(p))


# ----------------------------------------------------------------------------- rendering

## Brings every node in line with the state.
func render() -> void:
	_sync_state()
	var preview := _s.screen == BHScreen.PREVIEW and _visible_count() > 0
	BHView.show(n("Screen"), not preview)
	BHView.show(n("Preview"), preview)
	_render_header()
	if preview:
		_render_preview()
	else:
		_render_form()
		_render_rows()
		_render_pane()
		_render_sent()
	_update_log_edges()
	_render_prompts()


## Where the full-screen log is scrolled; true when that changed the prompts.
func _update_log_edges() -> bool:
	if _s.screen != BHScreen.PREVIEW or not _s.preview_is_log:
		return false
	var offset := float(_preview_log.scroll_vertical)
	var top := offset <= SCROLL_EDGE_TOLERANCE
	var end := offset >= _log_scroll_end() - SCROLL_EDGE_TOLERANCE
	var changed := top != _s.log_at_top or end != _s.log_at_end
	_s.log_at_top = top
	_s.log_at_end = end
	return changed


func _included_count() -> int:
	return _s.attachment_included.count(true)


func _set_text_tone(text: Control, base: String, tone: BHModel.BHTone) -> void:
	BHView.set_class(text, base + "--err", tone == BHModel.BHTone.ERR)
	BHView.set_class(text, base + "--warn", tone == BHModel.BHTone.WARN)


func _set_row_value(value: Label, row_value: BHModel.BHRowValue) -> void:
	value.text = row_value.text
	BHView.set_class(value, "value--muted", row_value.tone == BHModel.BHTone.MUTED)
	BHView.set_class(value, "value--ok", row_value.tone == BHModel.BHTone.OK)
	BHView.set_class(value, "value--warn", row_value.tone == BHModel.BHTone.WARN)
	BHView.set_class(value, "value--err", row_value.tone == BHModel.BHTone.ERR)


func _render_header() -> void:
	var h := BHModel.header(_s)
	BHView.show(n("Title"), not h.tabs)
	BHView.show(n("TabsSlot"), h.tabs)
	_set_text("Title", h.title)
	_set_text("Subtitle", h.subtitle)
	_set_text_tone(n("Title"), "title", h.tone)
	_set_text_tone(n("Subtitle"), "sub", h.tone)
	var report_label := BHModel.report_title(_s.report_type)
	_head_tabs.show_tabs(BHModel.BHTab.REPORT, report_label, _included_count(), _glyph_set)
	_preview_tabs.show_tabs(BHModel.BHTab.ATTACHMENTS, report_label, _included_count(), _glyph_set)


func _render_field(view: BHFieldView, tag: BHModel.BHTagText, focused: bool, editing: bool, has_text: bool) -> void:
	var lit := focused or editing
	BHView.set_class(view.label, "label--focused", lit)
	BHView.set_class(view.tag, "tag--focused", lit)
	BHView.set_class(view.tag, "tag--limit", tag.warn)
	view.tag.text = tag.text
	BHView.set_class(view.box, "box--focused", lit)
	BHView.set_visibility(view.glow, BHView.BHVis.SHOWN if editing else BHView.BHVis.HIDDEN)
	BHView.set_visibility(view.hint, BHView.BHVis.HIDDEN if editing or has_text else BHView.BHVis.SHOWN)


func _render_form() -> void:
	var sent := _s.screen == BHScreen.SENT
	BHView.show(n("Form"), not sent)
	BHView.show(n("Sent"), sent)
	BHView.show(n("Attachments"), not sent)
	BHView.show(n("SentWith"), sent)
	if sent:
		return
	BHView.set_opacity(n("Form"), LOCKED_OPACITY if BHModel.is_locked(_s) else 1.0)
	var compose := _s.screen == BHScreen.COMPOSE and _s.configured
	var on_field := compose and _s.focus.on_field()
	var focused := func(field: BHField) -> bool: return on_field and not _s.typing and _s.focus.field() == field
	var editing := func(field: BHField) -> bool: return compose and _s.typing and not _s.typing_email and _s.typing_field == field

	var bug := _s.report_type == BHReportType.BUG
	_set_text("DescriptionLabel", BHModel.description_label(_s.report_type))
	_set_text("DescriptionHint", BHModel.description_prompt(_s.report_type))
	BHView.set_class(n("TypeBug"), "switch-option--on", bug)
	BHView.set_class(n("TypeBugText"), "switch-text--on", bug)
	BHView.set_class(n("TypeSuggestion"), "switch-option--on", not bug)
	BHView.set_class(n("TypeSuggestionText"), "switch-text--on", not bug)
	BHView.set_class(n("TypeRowBox"), "row--focused", focused.call(BHField.TYPE))
	BHView.set_class(n("TypeName"), "row-name--focused", focused.call(BHField.TYPE))

	_render_field(_description_view, BHModel.description_tag(_s), focused.call(BHField.DESCRIPTION),
			editing.call(BHField.DESCRIPTION), _s.description != "")
	var note := BHModel.description_note(_s)
	_set_text("DescriptionNote", note)
	BHView.show(n("DescriptionNote"), note != "")
	_description_input.editable = compose
	BHView.show(n("StepsField"), bug)
	_render_field(_steps_view, BHModel.steps_tag(_s), focused.call(BHField.STEPS), editing.call(BHField.STEPS), _s.steps != "")
	_steps_input.editable = compose

	BHView.show(n("TermsRow"), _s.terms_required)
	BHView.set_class(n("TermsRowBox"), "row--focused", focused.call(BHField.TERMS))
	BHView.set_class(n("TermsName"), "row-name--focused", focused.call(BHField.TERMS))
	BHView.set_class(n("TermsName"), "row-name--off", not _s.terms_accepted)
	BHView.set_class(n("TermsCheckBox"), "check--on", _s.terms_accepted)
	BHView.set_class(n("TermsCheckMark"), "check-mark--on", _s.terms_accepted)
	var terms_note := BHModel.terms_note(_s)
	_set_text("TermsNote", terms_note)
	BHView.show(n("TermsNote"), terms_note != "")


func _rebuild_rows() -> void:
	var two := _s.focus.columns() == 2
	if _built_row_count == _visible_count() and _built_two_columns == two and _row_widgets.size() == _visible_count():
		return
	_built_row_count = _visible_count()
	_built_two_columns = two
	var rows := n("Rows")
	BHView.clear_children(rows)
	_row_widgets.clear()
	for i in _visible_count():
		var row := BHWidgets.BHAttachmentRow.new()
		row.set_theme(_theme)
		row.set_two_columns(two)
		row.set_texts(_visible_item(i).name, _visible_item(i).meta)
		_row_widgets.append(row)
	if not two:
		for row in _row_widgets:
			BHView.set_slot(row.root, {"pad": [0, 0, 0, ROW_GAP]})
			rows.add_child(row.root)
		return
	for i in range(0, _row_widgets.size(), 2):
		var line := BHView.row_box()
		BHView.set_slot(line, {"pad": [0, 0, 0, ROW_GAP]})
		rows.add_child(line)
		BHView.set_slot(_row_widgets[i].root, {"fill": TWO_COLUMN_SHARE})
		line.add_child(_row_widgets[i].root)
		var paired := i + 1 < _row_widgets.size()
		line.add_child(BHView.spacer(TWO_COLUMN_GAP if paired else ALL_SHARES - TWO_COLUMN_SHARE))
		if paired:
			BHView.set_slot(_row_widgets[i + 1].root, {"fill": TWO_COLUMN_SHARE})
			line.add_child(_row_widgets[i + 1].root)


func _render_rows() -> void:
	_sync_state()
	_rebuild_rows()
	var compose := _s.screen == BHScreen.COMPOSE and _s.configured
	var uploading := _s.screen == BHScreen.UPLOADING
	BHView.set_opacity(n("Rows"), LOCKED_OPACITY if BHModel.is_locked(_s) else 1.0)
	for i in _row_widgets.size():
		var item := _visible_item(i)
		var included := _attachments.is_included(item.id)
		var upload: BHModel.BHUploadState = _submission.get_upload(item.id) if uploading and _submission != null else null
		var row: BHWidgets.BHAttachmentRow = _row_widgets[i]
		row.set_value(BHModel.upload_value(included, upload) if upload != null else BHModel.included_value(included))
		row.set_included(included)
		row.set_focused(compose and not _s.typing and not _s.focus.on_field() and _s.focus.attachment() == i)
		row.set_interactive(compose)
	_set_text("GroupCount", (tr("%d of %d") % [_included_count(), _visible_count()]).to_upper())


func _fill_pane_with(pane: BHPaneView, item: BHAttachments.BHAttachment, full_screen: bool) -> void:
	BHView.show(pane.image, false)
	BHView.show(pane.image_size, false)
	BHView.show(pane.empty, false)
	BHView.show(pane.frames, false)
	BHView.show(pane.log, false)
	BHView.clear_children(pane.frames)
	BHView.clear_children(pane.log_lines)
	pane.clip_frames.clear()
	pane.is_image = false
	pane.fitted_area = Vector2.ZERO
	var show_empty := func(text: String) -> void:
		pane.empty.text = text
		BHView.show(pane.empty, true)

	if item == null or item.id == BHAttachments.SCREENSHOT:
		if _screenshot_texture != null:
			pane.is_image = true
			BHView.show(pane.image_size, true)
			BHView.show(pane.image, true)
		else:
			show_empty.call(tr("No screenshot this time"))
		return
	if item.kind == BHAttachments.BHKind.CLIP:
		if _thumbnail_textures.is_empty():
			show_empty.call(tr("Frames appear after a few seconds of play"))
			return
		BHView.show(pane.frames, true)
		var cells := FRAMES_PER_ROW * FRAME_ROWS
		var first := maxi(0, _thumbnail_textures.size() - cells)
		for cell in cells:
			var frame := BHWidgets.BHClipFrame.new()
			var index := first + cell
			if index < _thumbnail_textures.size():
				frame.set_theme(_theme)
				# As in the Unity widget: time into the clip, from the oldest frame shown.
				var time := BHModel.format_duration(roundi(_thumbnail_times[index] - _thumbnail_times[first]))
				frame.show_frame(_thumbnail_textures[index], time, index == _thumbnail_textures.size() - 1, full_screen)
			else:
				BHView.set_visibility(frame.root, BHView.BHVis.HIDDEN)
			@warning_ignore("integer_division")
			BHView.set_slot(frame.root, {"row": cell / FRAMES_PER_ROW, "column": cell % FRAMES_PER_ROW, "h": "fill", "v": "fill"})
			pane.frames.add_child(frame.root)
			pane.clip_frames.append(frame)
		return
	if item.kind == BHAttachments.BHKind.LOG:
		_show_lines(pane, item.text_content, full_screen, FULL_SCREEN_LOG_LINES if full_screen else BHModel.LOG_TAIL_LINES)
		if full_screen:
			_scroll_log_to_end = true
		return
	show_empty.call(tr("Added by the game"))


## Text shown line by line in a pane, as the game log is.
func _show_lines(pane: BHPaneView, text: String, full_screen: bool, max_lines: int) -> void:
	BHView.show(pane.log, true)
	for line in BHModel.log_tail(text, max_lines):
		var line_widget := BHWidgets.BHLogLine.new()
		line_widget.set_theme(_theme)
		line_widget.show_line(line, BHModel.log_line_tone(line), full_screen)
		BHView.set_slot(line_widget.root, {"pad": [0, 0, 0, LOG_LINE_GAP]})
		pane.log_lines.add_child(line_widget.root)


func _render_pane() -> void:
	var item := _visible_item(_s.focus.attachment()) if _pane_shows_attachment() else null
	var key := item.id if item != null else SCREENSHOT_KEY
	if key != _side_pane_key:
		_side_pane_key = key
		_fill_pane_with(_side_pane, item, false)
	if item != null:
		_set_text("CaptionLeft", (item.name if item.meta == "" else item.name + SEPARATOR + item.meta).to_upper())
		_set_text("CaptionRightText", tr("Attachments"))
		_render_caption_glyph()
		BHView.show(n("CaptionGlyph"), true)
	else:
		_set_text("CaptionLeft", tr("YOUR SCREENSHOT · THIS FRAME"))
		_set_text("CaptionRightText", _capture_time)
		BHView.show(n("CaptionGlyph"), false)


func _render_caption_glyph() -> void:
	if _caption_glyph_built and _caption_glyph_set == _glyph_set:
		return
	_caption_glyph_built = true
	_caption_glyph_set = _glyph_set
	BHView.clear_children(n("CaptionGlyph"))
	BHWidgets.BHGlyph.add_to(n("CaptionGlyph"), BHAction.ALT, _glyph_set)


func _render_sent() -> void:
	if _s.screen != BHScreen.SENT:
		return
	_set_text("LinkName", BHModel.link_name(_s.report_type))
	_set_text("SentWithLabel", BHModel.sent_with_label(_s.report_type))
	var show_email := _s.can_email or _pending_email != ""
	BHView.show(n("EmailField"), show_email)
	BHView.show(n("SentNote"), show_email or _email_note != "")
	var editing := _s.typing and _s.typing_email
	_render_field(_email_view, BHModel.email_tag(_s), _s.can_email and not editing and _s.sent_focus == BHModel.BHSentFocus.EMAIL,
			editing, _s.email != "")
	var link_focused := BHModel.link_focused(_s)
	BHView.set_class(n("LinkRowBox"), "row--focused", link_focused)
	BHView.set_class(n("LinkName"), "row-name--focused", link_focused)
	_email_input.editable = _s.can_email

	var note := _email_note
	if note == "":
		note = tr("One email when it's fixed. Nothing else, no account.") if _pending_email == "" \
				else tr("We'll email %s when it's fixed.") % _pending_email
	_set_text("SentNote", note)
	BHView.set_class(n("SentNote"), "note--err", _email_note_is_error)
	_set_row_value(n("LinkValue"), BHModel.BHRowValue.new(tr("LINK COPIED"), BHModel.BHTone.OK) if _link_copied
			else BHModel.BHRowValue.new(tr("COPY"), BHModel.BHTone.ACCENT))

	var names := PackedStringArray()
	for i in _visible_count():
		if _s.attachment_included[i]:
			names.append(_visible_item(i).name)
	_set_text("SentWithCount", str(names.size()))
	_set_text("SentList", SEPARATOR.join(names) if not names.is_empty() else tr("Text only"))


func _render_preview() -> void:
	var item := _visible_item(_preview_index)
	var describe := ""
	if item.id == BHAttachments.SCREENSHOT:
		describe = tr("%d × %d · the frame under this form") % [_screenshot_texture.get_width(), _screenshot_texture.get_height()] \
				if _screenshot_texture != null else tr("The frame under this form")
	elif item.kind == BHAttachments.BHKind.CLIP:
		describe = tr("One frame every 10 s · ends when you opened this")
	elif item.kind == BHAttachments.BHKind.LOG:
		describe = tr("Last lines · the full file is sent")
	else:
		describe = tr("Added by the game")
	# The tabs stand where the title was, so the subtitle names the attachment.
	_set_text("PreviewSubtitle", item.name + SEPARATOR + describe)
	_set_text("PreviewCount", (tr("%d of %d") % [_preview_index + 1, _visible_count()]).to_upper())

	if _preview_row_widgets.size() != _visible_count():
		BHView.clear_children(n("PreviewList"))
		_preview_row_widgets.clear()
		for i in _visible_count():
			var row := BHWidgets.BHAttachmentRow.new()
			row.set_theme(_theme)
			row.set_texts(_visible_item(i).name, "")
			_preview_row_widgets.append(row)
			BHView.set_slot(row.root, {"pad": [0, 0, 0, ROW_GAP]})
			n("PreviewList").add_child(row.root)
	for i in _preview_row_widgets.size():
		var row: BHWidgets.BHAttachmentRow = _preview_row_widgets[i]
		row.set_value(BHModel.included_value(_s.attachment_included[i]))
		row.set_included(_s.attachment_included[i])
		row.set_focused(i == _preview_index)
	if item.id != _full_pane_key:
		_full_pane_key = item.id
		_fill_pane_with(_full_pane, item, true)


func _render_prompts() -> void:
	var bar := BHModel.prompts(_s)
	_render_prompt_side(n("PromptsLeft"), bar.left, false)
	_render_prompt_side(n("PromptsRight"), bar.right, true)


func _render_prompt_side(side: Control, items: Array[BHModel.BHPrompt], right: bool) -> void:
	var widgets: Array = _prompt_widgets[right]
	while widgets.size() > items.size():
		var gone: BHWidgets.BHPromptItem = widgets.pop_back()
		side.remove_child(gone.root)
		gone.root.queue_free()
	while widgets.size() < items.size():
		var item := BHWidgets.BHPromptItem.new()
		item.set_theme(_theme)
		BHView.set_slot(item.root, {"v": "center", "pad": [PROMPT_GAP, 0, 0, 0] if right else [0, 0, PROMPT_GAP, 0]})
		side.add_child(item.root)
		widgets.append(item)
	for i in items.size():
		widgets[i].show_prompt(items[i], _glyph_set)
