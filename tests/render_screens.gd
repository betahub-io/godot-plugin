extends SceneTree
## Renders the report screen in the states a player sees, under the names Unreal's
## BetaHub.ReportScreen.Renders gives them, for comparing the two side by side. Needs a GPU:
##
##   godot --path . -s tests/render_screens.gd -- --out=DIR
##
## Writes DIR/<state>.png (transparent where the game would be, as Unreal's renders).

const Harness := preload("screen_harness.gd")
const BHModel := preload("res://addons/betahub/report/bh_report_model.gd")
const BHToast := preload("res://addons/betahub/report/bh_upload_toast.gd")
const BHSubmission := preload("res://addons/betahub/report/bh_report_submission.gd")

const LONG_LOG_LINES := 90
const SECONDS_PER_MINUTE := 60
const FIRST_MINUTE := 20
const DESCRIPTION := "Dragging the sword onto the shield in the inventory freezes the game for about two seconds, then the sword is gone."
const LOG := "[13:27:31] LogInit: Display: Game started\n" \
		+ "[13:27:33] LogInventory: Display: Opened inventory\n" \
		+ "[13:27:35] LogInventory: Display: Drag started: Sword (id 1043)\n" \
		+ "[13:27:36] LogTemp: Warning: Frame took 2140 ms\n" \
		+ "[13:27:38] LogInventory: Error: Item 1043 has no owner after drop\n" \
		+ "[13:27:39] LogInventory: Display: Closed inventory\n"
const LONG_WORD := "InventorySlotWeaponPrimaryAttachmentScopeVariantLegendary"
const FULL_HD := Vector2i(1920, 1080)
const LAPTOP := Vector2i(1280, 800)

var _out := ""
var _viewport: SubViewport


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
	assert(_out != "", "pass -- --out=DIR")
	DirAccess.make_dir_recursive_absolute(_out)
	_viewport = SubViewport.new()
	_viewport.size = FULL_HD
	_viewport.transparent_bg = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_viewport)
	await _renders()
	print("RENDERS written to %s" % _out)
	quit()


## A recorder that never recorded: the recording row, with no frames yet.
class NoFramesRecorder:
	func is_available() -> bool:
		return true

	func get_thumbnails() -> Array:
		return []

	func stop_recording() -> void:
		pass

	func start_recording(_fps: int, _seconds: int) -> void:
		pass

	func save_recording() -> String:
		return ""


func options(terms := false) -> Harness.OpenOptions:
	var o := Harness.OpenOptions.new()
	o.terms_required = terms
	o.recorder = NoFramesRecorder.new()
	o.description = DESCRIPTION
	o.log = LOG
	return o


func open(o: Harness.OpenOptions) -> Harness:
	var s := Harness.new(self)
	await s.open(o, _viewport)
	return s


func render(state: String, size := FULL_HD) -> void:
	_viewport.size = size
	for i in Harness.SETTLE_FRAMES:
		await process_frame
	await RenderingServer.frame_post_draw
	_viewport.get_texture().get_image().save_png("%s/%s.png" % [_out, state])


func _renders() -> void:
	var s := await open(options())
	await render("compose-1920")
	await render("compose-1280", LAPTOP)
	for i in 3:
		s.press(KEY_DOWN)
	await render("compose-clip-focused")
	s.press(KEY_DOWN)
	await render("compose-log-focused")
	s.press(KEY_P)
	await render("preview-log")
	s.press(KEY_ESCAPE)
	s.pad(JOY_BUTTON_DPAD_UP)
	s.pad(JOY_BUTTON_DPAD_UP)
	await render("compose-xbox-steps")
	await s.close()

	# A log longer than the pane opens at its newest line: older lines to show, nothing newer.
	var long_log := ""
	for line in LONG_LOG_LINES:
		@warning_ignore("integer_division")
		long_log += "[13:%02d:%02d] LogTemp: Display: frame %d\n" % [FIRST_MINUTE + line / SECONDS_PER_MINUTE, line % SECONDS_PER_MINUTE, line]
	var o := options()
	o.log = long_log
	s = await open(o)
	for i in 4:
		s.press(KEY_DOWN)
	s.press(KEY_P)
	await render("preview-log-end")
	s.press(KEY_PAGEUP)
	await render("preview-log-older")
	await s.close()

	s = await open(options(true))
	s.screen.set_report_theme("Light")
	s.press(KEY_DOWN)
	s.press(KEY_DOWN)
	await render("compose-light-terms")
	await s.close()

	s = await open(options())
	s.press(KEY_UP)
	s.press(KEY_RIGHT)
	await render("compose-suggestion")
	await s.close()

	# A suggestion short of the minimum, before and after the player tries to send it.
	o = options()
	o.description = ""
	s = await open(o)
	s.press(KEY_UP)
	s.press(KEY_RIGHT)
	s.press(KEY_DOWN)
	await s.type_into("DescriptionInput", "The map should show where my friends are.")
	await render("compose-suggestion-short")
	s.press(KEY_ENTER, true)
	await render("compose-suggestion-short-send")
	await s.close()

	# Terms not accepted when the player tries to send; then Esc over the written text.
	s = await open(options(true))
	s.press(KEY_ENTER, true)
	await render("compose-terms-send")
	s.press(KEY_ESCAPE)
	await render("compose-discard-asks")
	await s.close()

	# One word wider than the field, typed as a player types it: it breaks inside the field.
	for field in ["DescriptionInput", "StepsInput"]:
		o = options()
		o.description = ""
		s = await open(o)
		var steps: bool = field == "StepsInput"
		if steps:
			s.press(KEY_DOWN)
		s.press(KEY_ENTER)
		await s.type_into(field, "Crash at " + LONG_WORD.repeat(3) + "END")
		var which := "steps" if steps else "description"
		await render("compose-long-word-%s-1920" % which)
		await render("compose-long-word-%s-1280" % which, LAPTOP)
		await s.close()

	o = options()
	o.configure = func(settings: RefCounted) -> void: settings.project_token = ""
	s = await open(o)
	await render("unavailable")
	await s.close()

	# The toast over the running game: uploading, then failed.
	var submission := BHSubmission.new()
	var toast := BHToast.new()
	toast.observe(submission, "Dark")
	_viewport.add_child(toast)
	await render("toast-uploading")
	submission.fail("Could not reach BetaHub. Check your connection.")
	await render("toast-failed")
	toast.queue_free()
