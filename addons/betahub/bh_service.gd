extends Node
## BetaHub in the running game, as the autoload "BetaHub": captures the game log, opens the report
## form on its shortcut (or when the game calls open_report_form), takes the screenshot under it,
## and keeps reports alive until they reach BetaHub. Unreal's UBH_BackgroundService and UBH_Manager.

const BHSettings := preload("bh_settings.gd")
const BHReportScreen := preload("report/bh_report_screen.gd")
const BHToast := preload("report/bh_upload_toast.gd")
const BHHttpIssueClient := preload("report/bh_http_issue_client.gd")
const BHReportSubmission := preload("report/bh_report_submission.gd")
const BHProjectLimits := preload("report/bh_project_limits.gd")
const BHGameRecorder := preload("recording/bh_game_recorder.gd")

const SCREENSHOT_DIR := "user://betahub/screenshots"
const SCREENSHOT_NAME := "BH_Screenshot_%08x.jpg"
const JPEG_QUALITY := 0.9
## The captured log keeps its newest part: a long session's log stays a size BetaHub takes.
const MAX_LOG_CHARS := 4 * 1024 * 1024

## Every report the form starts, so the game can watch it if it likes.
signal report_started(submission: RefCounted)
signal report_form_opened(form: Control)
signal report_form_closed

var settings: BHSettings
## The game's own data for a bug report: (report_type, description) -> {field key: value}.
## Multi-select fields take an Array. Unset: none.
var custom_fields := Callable()
## Whether the sent screen asks for an email: (settings_default) -> bool. Unset: the setting.
var asks_for_email := Callable()
## The gameplay recorder: the last minute of play, sent with a bug report (see bh_game_recorder.gd).
var recorder: BHGameRecorder

var _logger: BHLogCapture
var _layer: CanvasLayer
var _form: BHReportScreen
var _screenshot_path := ""
## Screenshots this service took that may still be on disk.
var _screenshots := PackedStringArray()
var _submissions: Array = []
var _limits := BHProjectLimits.new()


## The game's messages, warnings and errors, as lines of text. Loggers are called from any thread.
class BHLogCapture extends Logger:
	const ERROR_TYPE_NAMES := ["Error", "Warning", "Script error", "Shader error"]
	var _text := ""
	var _mutex := Mutex.new()
	var _limit: int

	func _init(limit: int) -> void:
		_limit = limit

	func _log_message(message: String, _error: bool) -> void:
		_add(message.strip_edges(false, true))

	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
		# "Error"/"Warning" as the report form's log preview colours them.
		var kind: String = ERROR_TYPE_NAMES[error_type] if error_type < ERROR_TYPE_NAMES.size() else ERROR_TYPE_NAMES[0]
		var entry := "%s: %s (%s:%d in %s)" % [kind, rationale if rationale != "" else code, file, line, function]
		for backtrace in script_backtraces:
			if not backtrace.is_empty():
				entry += "\n" + backtrace.format(1)
		_add(entry)

	func _add(entry: String) -> void:
		var stamped := "[%s] %s\n" % [Time.get_time_string_from_system(), entry]
		_mutex.lock()
		_text += stamped
		if _text.length() > _limit:
			_text = _text.substr(_text.find("\n", _text.length() - _limit) + 1)
		_mutex.unlock()

	func text() -> String:
		_mutex.lock()
		var out := _text
		_mutex.unlock()
		return out


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	settings = BHSettings.from_project_settings()
	_logger = BHLogCapture.new(MAX_LOG_CHARS)
	OS.add_logger(_logger)
	recorder = BHGameRecorder.new()
	recorder.name = "GameRecorder"
	add_child(recorder)
	if recorder.is_available():
		recorder.start_recording(settings.max_recorded_frames, settings.max_recording_duration)


func _exit_tree() -> void:
	_submissions.clear()
	BHReportSubmission.release_all()
	_delete_unused_screenshots()
	if _logger != null:
		OS.remove_logger(_logger)
		_logger = null


## The game log captured so far.
func get_log() -> String:
	return _logger.text() if _logger != null else ""


func is_report_form_open() -> bool:
	return is_instance_valid(_form) and _form.is_inside_tree()


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or not settings.enable_shortcut:
		return
	if key.keycode == settings.shortcut_key and not is_report_form_open():
		get_viewport().set_input_as_handled()
		open_report_form()


## Opens the report form over the game, with the frame under it as the screenshot. Returns the
## form, or the one already open; a coroutine (await it for the form).
func open_report_form() -> Control:
	if is_report_form_open():
		return _form
	await _capture_screenshot()
	if _layer == null:
		_layer = CanvasLayer.new()
		_layer.layer = settings.report_form_layer
		_layer.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(_layer)
	_form = BHReportScreen.new()
	_form.custom_fields = custom_fields
	_form.asks_for_email = asks_for_email
	_form.submission_started.connect(_keep_submission)
	_form.closed.connect(_on_form_closed)
	_form.setup(settings, recorder, _screenshot_path, get_log(), true)
	if _screenshot_path != "":
		_screenshots.append(_screenshot_path)
	_layer.add_child(_form)
	if settings.project_id != "" and settings.project_token != "":
		var form := _form
		_limits.refresh(BHHttpIssueClient.BHApiTarget.from_settings(settings), func(m: BHProjectLimits.BHMinimums) -> void:
			if is_instance_valid(form):
				form.set_description_minimums(m.bug, m.suggestion))
	report_form_opened.emit(_form)
	return _form


func _on_form_closed() -> void:
	report_form_closed.emit()


func _keep_submission(submission: RefCounted) -> void:
	_submissions = _submissions.filter(func(s: RefCounted) -> bool: return not s.is_finished())
	_submissions.append(submission)
	report_started.emit(submission)


## The frame under the form, as a JPEG of its own: a second report can open while the first
## report's screenshot still uploads.
func _capture_screenshot() -> void:
	_delete_unused_screenshots()
	_screenshot_path = ""
	# An earlier report's upload toast is in the last frame: hide it and draw the game again.
	var toasts := get_tree().get_nodes_in_group(BHToast.GROUP).filter(func(t: Node) -> bool: return t.visible)
	if not toasts.is_empty():
		for t: CanvasItem in toasts:
			t.hide()
		await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	for t: CanvasItem in toasts:
		if is_instance_valid(t):
			t.show()
	if image == null or image.is_empty():
		push_warning("BetaHub: no frame to take the screenshot from; the report goes without one.")
		return
	DirAccess.make_dir_recursive_absolute(SCREENSHOT_DIR)
	var path := ProjectSettings.globalize_path(SCREENSHOT_DIR.path_join(SCREENSHOT_NAME % randi()))
	if image.save_jpg(path, JPEG_QUALITY) != OK:
		push_warning("BetaHub: could not save the screenshot to %s; the report goes without one." % path)
		return
	_screenshot_path = path


## A screenshot stays after its report, for Try again; the next capture deletes it unless a
## report still sends it.
func _delete_unused_screenshots() -> void:
	var kept := PackedStringArray()
	for path in _screenshots:
		var in_use := (is_report_form_open() and path == _screenshot_path) \
				or _submissions.any(func(s: RefCounted) -> bool: return s.is_using_file(path))
		if in_use:
			kept.append(path)
		elif FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	_screenshots = kept
