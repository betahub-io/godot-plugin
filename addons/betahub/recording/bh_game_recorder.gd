extends Node
## The last minute of play, kept as video while the game runs, for a report to send along. Frames
## come off the GPU asynchronously (no stall), a thread pipes them to ffmpeg, which writes 10 s
## segments; the oldest go as new ones come. Saving joins what is left into one mp4. Also keeps a
## few small stills for the report form's clip preview. Unreal's UBH_GameRecorder.
##
## Needs a RenderingDevice (Forward+ or Mobile) and ffmpeg (bh_ffmpeg.gd), and for now Windows.

const BHFfmpeg := preload("bh_ffmpeg.gd")

const RECORDING_DIR := "user://betahub/recording"
const SEGMENTS_DIR := "user://betahub/recording/segments"
const MERGED_NAME := "Gameplay_%s_%08x.mp4"
const CONCAT_NAME := "concat.txt"
const SEGMENT_EXTENSION := "mp4"
## The platforms recording is offered on (macOS stalls the pipe under load: see the PoC notes).
const PLATFORMS := ["Windows"]
## Frames read back and not yet handed on: more than this and a frame is skipped.
const MAX_READBACKS_IN_FLIGHT := 3
## The writer sleeps at most this long between looks at the clock.
const WRITER_SLEEP_USEC := 2000
## Further behind the clock than this many frames, the writer starts again from now.
const MAX_TICKS_BEHIND := 2
const USEC_PER_SECOND := 1000000.0
const BYTES_PER_PIXEL := 4
## The frame formats ffmpeg is handed: the viewport's own, 8-bit RGBA in either order.
const PIXEL_FORMATS := {
	RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM: "rgba",
	RenderingDevice.DATA_FORMAT_R8G8B8A8_SRGB: "rgba",
	RenderingDevice.DATA_FORMAT_B8G8R8A8_UNORM: "bgra",
	RenderingDevice.DATA_FORMAT_B8G8R8A8_SRGB: "bgra",
}
const BGRA := "bgra"
## The clip preview: one still every THUMBNAIL_SECONDS, the last THUMBNAIL_COUNT kept, so together
## they span the default 60 s recording.
const THUMBNAIL_COUNT := 6
const THUMBNAIL_SECONDS := 10.0
const THUMBNAIL_HEIGHT := 180
## Unreal's MaxVideoWidth/MaxVideoHeight defaults.
const MAX_VIDEO_SIZE := Vector2i(2000, 1200)
const TRIM_INTERVAL_SECONDS := 15.0
const STOP_TIMEOUT_MSEC := 5000
const STOP_POLL_MSEC := 10
const MSEC_PER_SECOND := 1000.0
## Frames before this one are not the game yet (a game's first frame is often blank).
const FIRST_GAME_FRAME := 2

var _ffmpeg := ""
var _encoder := PackedStringArray()
var _encoder_picked := false
var _fps := 30
var _seconds := 60
var _recording := false
var _next_capture := 0.0
var _readbacks := 0
var _frame_size := Vector2i.ZERO
## Draws the game's frame at the video's size when the frame is bigger: the GPU scales it, and only
## the small frame is read back, as Unreal's recorder does. Null while not needed.
var _scaler: SubViewport
var _pixel_format := ""
var _ffmpeg_process := {}
var _writer: Thread
## The newest frame, which the writer thread sends; guarded by _queue_mutex with the counters.
var _newest := PackedByteArray()
var _queue_mutex := Mutex.new()
var _writer_stop := false
var _thumbnails: Array[Dictionary] = []
var _next_thumbnail := 0.0
var _latest_frame := PackedByteArray()
var _next_trim := 0.0
var _dropped := 0
var _sent := 0
var _captured := 0
var _encoder_started_at := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ffmpeg = BHFfmpeg.find()
	_remove_old_segments_from_before()


func _exit_tree() -> void:
	_stop_encoder()


## Whether this game can record: the platform, a RenderingDevice, and ffmpeg.
func is_available() -> bool:
	return OS.get_name() in PLATFORMS and RenderingServer.get_rendering_device() != null and _ffmpeg != ""


func is_recording() -> bool:
	return _recording


## Small stills of the current recording, oldest first: [{image, captured_at}], captured_at in
## seconds (Time.get_ticks_msec() / 1000).
func get_thumbnails() -> Array:
	return _thumbnails.duplicate()


## Starts recording, or goes on if it already is.
func start_recording(fps: int, seconds: int) -> void:
	if _recording or not is_available():
		return
	_fps = maxi(1, fps)
	_seconds = maxi(BHFfmpeg.SEGMENT_SECONDS, seconds)
	_recording = true
	_next_capture = 0.0
	_next_trim = _now() + TRIM_INTERVAL_SECONDS


## Stops capturing; the segments stay for save_recording.
func stop_recording() -> void:
	_recording = false
	_stop_encoder()
	if _scaler != null:
		_scaler.queue_free()
		_scaler = null


## The texture to read: the game's frame, or, bigger than the video, the frame scaled down on the GPU.
func _frame_texture() -> Texture2D:
	var frame := get_viewport().get_texture()
	var size := Vector2i(frame.get_size())
	var video := BHFfmpeg.video_size(size, MAX_VIDEO_SIZE)
	if video == size:
		if _scaler != null:
			_scaler.queue_free()
			_scaler = null
		return frame
	if _scaler == null:
		_scaler = SubViewport.new()
		_scaler.disable_3d = true
		_scaler.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		var picture := TextureRect.new()
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.stretch_mode = TextureRect.STRETCH_SCALE
		_scaler.add_child(picture)
		add_child(_scaler)
	var shown := _scaler.get_child(0) as TextureRect
	shown.texture = frame
	_scaler.size = video
	shown.size = video
	return _scaler.get_texture()


## Joins the recording into one mp4 and returns its path, or "" when there is nothing to save.
## Blocks while ffmpeg joins the segments.
func save_recording() -> String:
	stop_recording()
	var segments := _segments()
	if segments.is_empty():
		push_warning("BetaHub: no gameplay recording to save.")
		return ""
	var dir := ProjectSettings.globalize_path(SEGMENTS_DIR)
	var concat_path := dir.path_join(CONCAT_NAME)
	var concat := FileAccess.open(concat_path, FileAccess.WRITE)
	if concat == null:
		push_error("BetaHub: could not write %s (%s); the report goes without its video." % [concat_path, error_string(FileAccess.get_open_error())])
		return ""
	for name in segments:
		concat.store_string("file '%s'\n" % dir.path_join(name))
	concat.close()
	var output := ProjectSettings.globalize_path(RECORDING_DIR).path_join(
			MERGED_NAME % [Time.get_datetime_string_from_system().replace(":", "").replace("-", ""), randi()])
	var log := []
	var exit_code := OS.execute(_ffmpeg, BHFfmpeg.merge_arguments(concat_path, output), log, true)
	DirAccess.remove_absolute(concat_path)
	if exit_code != 0 or not FileAccess.file_exists(output):
		push_error("BetaHub: ffmpeg could not join the recording (exit %d): %s" % [exit_code, "".join(PackedStringArray(log))])
		return ""
	for name in segments:
		DirAccess.remove_absolute(dir.path_join(name))
	_thumbnails.clear()
	return output


func _process(_delta: float) -> void:
	if not _recording or Engine.get_frames_drawn() < FIRST_GAME_FRAME:
		return
	var now := _now()
	if now >= _next_trim:
		_next_trim = now + TRIM_INTERVAL_SECONDS
		_trim_segments()
	if now < _next_capture or _readbacks >= MAX_READBACKS_IN_FLIGHT:
		return
	_next_capture = maxf(_next_capture + 1.0 / _fps, now)
	var rd := RenderingServer.get_rendering_device()
	var texture := _frame_texture()
	var rd_texture := RenderingServer.texture_get_rd_texture(texture.get_rid())
	if not rd_texture.is_valid():
		return
	var format := rd.texture_get_format(rd_texture)
	if not PIXEL_FORMATS.has(format.format):
		push_warning("BetaHub: the game's frames are not 8-bit RGBA (format %d; HDR 2D?); no gameplay recording." % format.format)
		stop_recording()
		return
	_readbacks += 1
	rd.texture_get_data_async(rd_texture, 0, _on_frame.bind(Vector2i(format.width, format.height), PIXEL_FORMATS[format.format]))


func _on_frame(data: PackedByteArray, size: Vector2i, pixel_format: String) -> void:
	_readbacks -= 1
	if not _recording:
		return
	if data.size() != size.x * size.y * BYTES_PER_PIXEL:
		push_warning("BetaHub: a frame came back %d bytes for %dx%d; recording stops." % [data.size(), size.x, size.y])
		stop_recording()
		return
	if size != _frame_size or pixel_format != _pixel_format:
		# A new window size: a new ffmpeg, its segments numbered on after the old one's.
		_stop_encoder()
		_frame_size = size
		_pixel_format = pixel_format
		if not _start_encoder():
			_recording = false
			return
	_latest_frame = data
	_queue_mutex.lock()
	_newest = data
	_captured += 1
	_queue_mutex.unlock()
	_take_thumbnail_if_due()


func _take_thumbnail_if_due() -> void:
	var now := _now()
	if now < _next_thumbnail or _latest_frame.is_empty():
		return
	_next_thumbnail = now + THUMBNAIL_SECONDS
	var image := Image.create_from_data(_frame_size.x, _frame_size.y, false, Image.FORMAT_RGBA8, _latest_frame)
	var height := mini(THUMBNAIL_HEIGHT, _frame_size.y)
	image.resize(maxi(1, roundi(float(_frame_size.x) * height / _frame_size.y)), height, Image.INTERPOLATE_BILINEAR)
	if _pixel_format == BGRA:
		image = _swap_red_blue(image)
	# Opaque whatever the frame's alpha: a game's is often 0, and the pane would show through.
	image.convert(Image.FORMAT_RGB8)
	_thumbnails.append({"image": image, "captured_at": now})
	if _thumbnails.size() > THUMBNAIL_COUNT:
		_thumbnails.pop_front()


## A small image read as RGBA that was BGRA.
static func _swap_red_blue(image: Image) -> Image:
	var data := image.get_data()
	for i in range(0, data.size(), BYTES_PER_PIXEL):
		var red := data[i]
		data[i] = data[i + 2]
		data[i + 2] = red
	return Image.create_from_data(image.get_width(), image.get_height(), false, Image.FORMAT_RGBA8, data)


func _start_encoder() -> bool:
	if not _encoder_picked:
		_encoder = BHFfmpeg.pick_encoder(_ffmpeg)
		_encoder_picked = true
		if _encoder.is_empty():
			push_error("BetaHub: ffmpeg at %s has no H.264 encoder that works here; no gameplay recording." % _ffmpeg)
		else:
			print("BetaHub: recording with %s" % " ".join(_encoder))
	if _encoder.is_empty():
		return false
	DirAccess.make_dir_recursive_absolute(SEGMENTS_DIR)
	var video := BHFfmpeg.video_size(_frame_size, MAX_VIDEO_SIZE)
	var args := BHFfmpeg.record_arguments(_frame_size.x, _frame_size.y, _pixel_format, _fps, _encoder, video,
			ProjectSettings.globalize_path(SEGMENTS_DIR), _next_segment_number())
	_ffmpeg_process = OS.execute_with_pipe(_ffmpeg, args, false)
	if _ffmpeg_process.is_empty():
		push_error("BetaHub: could not start ffmpeg at %s; no gameplay recording." % _ffmpeg)
		return false
	_writer_stop = false
	_encoder_started_at = _now()
	_writer = Thread.new()
	_writer.start(_write_frames)
	return true


## The writer thread: the newest frame to ffmpeg's stdin at the recording's frame rate, by the
## clock, as Unreal's encoder does: a game slower than that repeats frames, so the video lasts as
## long as the play did.
func _write_frames() -> void:
	var stdio: FileAccess = _ffmpeg_process["stdio"]
	var interval := int(USEC_PER_SECOND / _fps)
	var next := Time.get_ticks_usec()
	while true:
		_queue_mutex.lock()
		var stop := _writer_stop
		var frame := _newest
		_queue_mutex.unlock()
		if stop:
			return
		var now := Time.get_ticks_usec()
		if now < next:
			OS.delay_usec(mini(next - now, WRITER_SLEEP_USEC))
			continue
		next += interval
		if now - next > interval * MAX_TICKS_BEHIND:
			# The pipe was slow: go on from now, rather than a burst of the same frame.
			_queue_mutex.lock()
			@warning_ignore("integer_division")
			_dropped += (now - next) / interval
			_queue_mutex.unlock()
			next = now + interval
		if frame.is_empty():
			continue
		stdio.store_buffer(frame)
		_queue_mutex.lock()
		_sent += 1
		_queue_mutex.unlock()


func _stop_encoder() -> void:
	if _ffmpeg_process.is_empty():
		return
	_queue_mutex.lock()
	_writer_stop = true
	_queue_mutex.unlock()
	_writer.wait_to_finish()
	_writer = null
	# End of input: ffmpeg finishes the last segment and exits.
	(_ffmpeg_process["stdio"] as FileAccess).close()
	var pid: int = _ffmpeg_process["pid"]
	var deadline := Time.get_ticks_msec() + STOP_TIMEOUT_MSEC
	while OS.is_process_running(pid) and Time.get_ticks_msec() < deadline:
		OS.delay_msec(STOP_POLL_MSEC)
	if OS.is_process_running(pid):
		push_warning("BetaHub: ffmpeg did not finish the recording in time; stopping it.")
		OS.kill(pid)
	print("BetaHub: recorded %.1f s at %dx%d: %d frames sent, %d captured, %d skipped" % [
			_now() - _encoder_started_at, _frame_size.x, _frame_size.y, _sent, _captured, _dropped])
	if _dropped > 0:
		push_warning("BetaHub: the video encoder fell behind; %d frames were skipped." % _dropped)
	_dropped = 0
	_sent = 0
	_captured = 0
	_newest = PackedByteArray()
	_ffmpeg_process = {}
	_frame_size = Vector2i.ZERO


## Segment files on disk, oldest first.
func _segments() -> PackedStringArray:
	var names := PackedStringArray()
	for name in DirAccess.get_files_at(SEGMENTS_DIR):
		if name.get_extension() == SEGMENT_EXTENSION and name.get_basename().is_valid_int():
			names.append(name)
	names.sort()
	return names


## A recording started again before its video was saved numbers on after the segments from before:
## from 0, it would sort before them, and the trim would delete the new ones.
func _next_segment_number() -> int:
	var segments := _segments()
	return 0 if segments.is_empty() else segments[-1].get_basename().to_int() + 1


## Keeps the segments the recording's length needs, by count: a paused game's segments are not old.
func _trim_segments() -> void:
	var segments := _segments()
	@warning_ignore("integer_division")
	var keep := _seconds / BHFfmpeg.SEGMENT_SECONDS + 1
	for i in maxi(0, segments.size() - keep):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SEGMENTS_DIR).path_join(segments[i]))


## Segments a crashed or killed game left behind are not this session's.
func _remove_old_segments_from_before() -> void:
	if not DirAccess.dir_exists_absolute(SEGMENTS_DIR):
		return
	for name in _segments():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SEGMENTS_DIR).path_join(name))


static func _now() -> float:
	return Time.get_ticks_msec() / MSEC_PER_SECOND
