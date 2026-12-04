extends SceneTree
## The gameplay recording in a real run: needs Windows, a GPU and ffmpeg at
## addons/betahub/ffmpeg/windows/bh_ffmpeg.exe. Plays the demo, opens the form, shows the clip
## preview, sends the report to a fake BetaHub and checks the video the send saved for it.
##
##   godot --path . -s tests/check_recording.gd -- --out=DIR [--seconds=25]

const FakeClient := preload("fake_issue_client.gd")
const DESCRIPTION := "The orange box keeps turning after the game is paused, in the main menu too."
const PLAY_SECONDS := 25
const SETTLE_FRAMES := 10
const MSEC_PER_SECOND := 1000

var _out := ""
var _failures := PackedStringArray()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var seconds := PLAY_SECONDS
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
		elif arg.begins_with("--seconds="):
			seconds = int(arg.trim_prefix("--seconds="))
	DirAccess.make_dir_recursive_absolute(_out)
	root.add_child(load("res://demo/demo.tscn").instantiate())
	var service: Node = root.get_node("BetaHub")
	var recorder: Node = service.recorder
	_expect("recording is available", recorder.is_available())
	await _frames(SETTLE_FRAMES)
	_expect("recording from the start", recorder.is_recording())
	var started := Time.get_ticks_msec()
	while Time.get_ticks_msec() - started < seconds * MSEC_PER_SECOND:
		await process_frame
	print("CHECK thumbnails after %d s: %d, game at %d fps" % [seconds, recorder.get_thumbnails().size(), Engine.get_frames_per_second()])
	_expect("a still every 10 s", recorder.get_thumbnails().size() >= seconds / 10)

	_press(KEY_F12)
	await _frames(SETTLE_FRAMES)
	_expect("the form opened", service.is_report_form_open())
	_expect("recording paused under the form", not recorder.is_recording())
	await _shot("form")
	for i in 2:
		_press(KEY_DOWN)
	_press(KEY_DOWN)
	await _frames(SETTLE_FRAMES)
	await _shot("clip-focused")
	_press(KEY_P)
	await _frames(SETTLE_FRAMES)
	await _shot("clip-preview")

	_press(KEY_P)
	await _frames(SETTLE_FRAMES)
	# Sent as a player sends it, to a BetaHub the script answers: the send saves the video.
	var client := FakeClient.new()
	var form: Control = service._form
	form.make_issue_client = func(_type: int, _ask: bool) -> FakeClient: return client
	(form.n("DescriptionInput") as TextEdit).insert_text_at_caret(DESCRIPTION)
	await _frames(SETTLE_FRAMES)
	_press(KEY_ENTER, true)
	await _frames(SETTLE_FRAMES)
	_expect("the draft asked for", client.calls.has("draft"))
	client.complete_draft()
	# One upload at a time: the screenshot goes first.
	var video := ""
	while not client.pending_uploads.is_empty():
		if client.pending_uploads[0].id == "recording":
			video = client.pending_uploads[0].file_path
			break
		client.complete_upload()
	_expect("the recording uploaded after the draft", video != "")
	_expect("the recorder runs again after the save", recorder.is_recording())
	print("CHECK video: %s" % video)
	_expect("a video", video != "" and FileAccess.file_exists(video))
	if video != "":
		var probe := []
		OS.execute(recorder._ffmpeg, ["-hide_banner", "-i", video], probe, true)
		var info := "".join(PackedStringArray(probe))
		var duration := info.substr(info.find("Duration:"), 22)
		print("CHECK %s" % duration)
		var seconds_long := duration.get_slice(":", 3).to_float() + duration.get_slice(":", 2).to_int() * 60
		_expect("the video lasts as long as the play (%d s)" % seconds, absf(seconds_long - seconds) < seconds * 0.2)
		var frame := _out.path_join("video-frame.png")
		OS.execute(recorder._ffmpeg, ["-hide_banner", "-loglevel", "error", "-y", "-sseof", "-3", "-i", video,
				"-frames:v", "1", frame], [], true)
		_expect("a frame from the video", FileAccess.file_exists(frame))
		DirAccess.copy_absolute(video, _out.path_join("video.mp4"))
	for failure in _failures:
		printerr("CHECK FAILED: " + failure)
	print("CHECK done, %d failed" % _failures.size())
	quit(1 if not _failures.is_empty() else 0)


func _expect(what: String, ok: bool) -> void:
	if not ok:
		_failures.append(what)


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


func _shot(state: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(_out.path_join(state + ".png"))
