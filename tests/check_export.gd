extends Node
## Runs in an exported game: the demo, then what a player's report would carry, without sending it.
## ffmpeg next to the executable, the form's rows, the captured log, the screenshot, the saved video.
## Release templates run no other scene than the main one, so this is the main scene of the
## "Windows Desktop (check)" preset (feature betahub_check):
##
##   godot --headless --path . --export-release "Windows Desktop (check)" build/windows-check/BetaHubDemo.exe
##   build/windows-check/BetaHubDemo.console.exe -- --out=DIR [--play=20]

const DEMO := "res://demo/demo.tscn"
const SETTLE_FRAMES := 10
const MSEC_PER_SECOND := 1000
const DEFAULT_PLAY_SECONDS := 20
const DEMO_MESSAGE := "Demo started"

var _failures := PackedStringArray()


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := ""
	var play := DEFAULT_PLAY_SECONDS
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			out = arg.trim_prefix("--out=")
		elif arg.begins_with("--play="):
			play = int(arg.trim_prefix("--play="))
	print("EXPORT debug build: %s, executable: %s" % [OS.is_debug_build(), OS.get_executable_path()])
	add_child(load(DEMO).instantiate())
	var service: Node = get_node("/root/BetaHub")
	var recorder: Node = service.recorder
	var ffmpeg := OS.get_executable_path().get_base_dir().path_join("bh_ffmpeg.exe")
	_expect("ffmpeg next to the executable (%s)" % ffmpeg, FileAccess.file_exists(ffmpeg))
	_expect("recording available", recorder.is_available())
	var started := Time.get_ticks_msec()
	while Time.get_ticks_msec() - started < play * MSEC_PER_SECOND:
		await get_tree().process_frame
	_expect("recording while the game runs", recorder.is_recording())
	_expect("the log has the game's own message", service.get_log().contains(DEMO_MESSAGE))
	var press := InputEventKey.new()
	press.keycode = KEY_F12
	press.physical_keycode = KEY_F12
	press.pressed = true
	get_viewport().push_input(press)
	for i in SETTLE_FRAMES:
		await get_tree().process_frame
	_expect("F12 opens the form", service.is_report_form_open())
	var rows := PackedStringArray()
	if service.is_report_form_open():
		for label in service._form.n("Rows").find_children("Name", "Label", true, false):
			rows.append((label as Label).text)
	print("EXPORT rows: %s" % ", ".join(rows))
	_expect("screenshot, video and log offered", rows == PackedStringArray(["Screenshot", "Last 60 s of play", "Game log"]))
	_expect("a screenshot on disk", service._screenshot_path != "" and FileAccess.file_exists(service._screenshot_path))
	var video: String = recorder.save_recording()
	_expect("the video saved", video != "" and FileAccess.file_exists(video))
	if out != "":
		DirAccess.make_dir_recursive_absolute(out)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(out.path_join("export-form.png"))
		if video != "":
			DirAccess.copy_absolute(video, out.path_join("export-video.mp4"))
	for failure in _failures:
		printerr("EXPORT FAILED: " + failure)
	print("EXPORT done, %d failed" % _failures.size())
	get_tree().quit(1 if not _failures.is_empty() else 0)


func _expect(what: String, ok: bool) -> void:
	if not ok:
		_failures.append(what)
