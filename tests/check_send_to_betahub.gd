extends SceneTree
## Sends ONE REAL REPORT to BetaHub, to the project in the settings (by default BetaHub's demo project),
## the way a player does: some play, F12 in the demo, a description, Ctrl+Enter, Esc. Checks the whole
## way: draft, screenshot, log and (on Windows) the gameplay video through S3, publish. Run it only when
## a report there is wanted; needs a GPU for the screenshot and the video.
##
##   godot --path . -s tests/check_send_to_betahub.gd [-- --play=25]

const DESCRIPTION := "[BetaHub Godot addon test] An automated end-to-end check of the Godot addon: draft, screenshot, log and gameplay video uploads, publish. Please ignore."
const SETTLE_FRAMES := 10
const TIMEOUT_MSEC := 180000
const MSEC_PER_SECOND := 1000
const State := preload("res://addons/betahub/report/bh_report_model.gd").BHSubmissionState


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.add_child(load("res://demo/demo.tscn").instantiate())
	var service: Node = root.get_node("BetaHub")
	print("SEND to %s, project %s" % [service.settings.api_endpoint, service.settings.project_id])
	var submissions: Array = []
	service.report_started.connect(func(s: RefCounted) -> void: submissions.append(s))
	var play_seconds := 0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--play="):
			play_seconds = int(arg.trim_prefix("--play="))
	await _frames(SETTLE_FRAMES)
	var started := Time.get_ticks_msec()
	while Time.get_ticks_msec() - started < play_seconds * MSEC_PER_SECOND:
		await process_frame
	print("SEND played %d s, recording available: %s" % [play_seconds, service.recorder.is_available()])
	_press(KEY_F12)
	await _frames(SETTLE_FRAMES)
	var form: Control = service._form
	(form.n("DescriptionInput") as TextEdit).insert_text_at_caret(DESCRIPTION)
	await _frames(SETTLE_FRAMES)
	_press(KEY_ENTER, true)
	var deadline := Time.get_ticks_msec() + TIMEOUT_MSEC
	while submissions.is_empty() or submissions[0].get_issue_id() == "" and not submissions[0].is_finished():
		if Time.get_ticks_msec() > deadline:
			break
		await process_frame
	if submissions.is_empty():
		printerr("SEND FAILED: no report started")
		quit(1)
		return
	var s: RefCounted = submissions[0]
	print("SEND draft: id=%s url=%s error=%s" % [s.get_issue_id(), s.get_issue_url(), s.get_error()])
	await _frames(SETTLE_FRAMES)
	# The player leaves the sent screen; the report publishes once its uploads are done.
	_press(KEY_ESCAPE)
	while not s.is_finished() and Time.get_ticks_msec() < deadline:
		await process_frame
	for id in ["screenshot", "recording", "game-log"]:
		var upload: RefCounted = s.get_upload(id)
		print("SEND upload %s: %s" % [id, "not sent" if upload == null else "status %d" % upload.status])
	var published: bool = s.get_state() == State.PUBLISHED
	print("SEND %s: state %d, error '%s'" % ["published" if published else "NOT PUBLISHED", s.get_state(), s.get_error()])
	quit(0 if published else 1)


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func _press(keycode: Key, ctrl := false) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.keycode = keycode
		e.physical_keycode = keycode
		e.ctrl_pressed = ctrl
		e.pressed = pressed
		root.push_input(e)
