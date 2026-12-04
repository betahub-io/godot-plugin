extends RefCounted
## ffmpeg for the gameplay recording: where it is, which H.264 encoder works here, and the
## arguments for recording segments and joining them. Unreal's BH_FFmpeg and BH_VideoEncoder's
## command lines.

## In the project, for the editor and runs from it; the export plugin copies it, under the same
## name, next to an exported game's executable.
const PROJECT_PATHS := {"Windows": "res://addons/betahub/ffmpeg/windows/bh_ffmpeg.exe",
		"macOS": "res://addons/betahub/ffmpeg/macos/bh_ffmpeg", "Linux": "res://addons/betahub/ffmpeg/linux/bh_ffmpeg"}
## Encoders by preference: a GPU's first, then the CPU's.
const ENCODERS := [
	["h264_nvenc", ["-c:v", "h264_nvenc", "-preset", "p1"]],
	["h264_amf", ["-c:v", "h264_amf", "-quality", "speed"]],
	["h264_videotoolbox", ["-c:v", "h264_videotoolbox"]],
	["h264_vaapi", ["-c:v", "h264_vaapi"]],
	["libx264", ["-c:v", "libx264", "-preset", "ultrafast"]],
]
const SEGMENT_SECONDS := 10
const SEGMENT_PATTERN := "%06d.mp4"


## The ffmpeg to use, or "" when there is none for this platform.
static func find() -> String:
	var platform := OS.get_name()
	var candidates := PackedStringArray()
	if PROJECT_PATHS.has(platform):
		candidates.append(OS.get_executable_path().get_base_dir().path_join(PROJECT_PATHS[platform].get_file()))
	if PROJECT_PATHS.has(platform) and OS.has_feature("editor"):
		candidates.append(ProjectSettings.globalize_path(PROJECT_PATHS[platform]))
	for path in candidates:
		if FileAccess.file_exists(path):
			return path
	return ""


## The first encoder that this ffmpeg has and that encodes a test second on this machine (a GPU's
## encoder can be built in yet have no GPU to run on). Slow: call it off the main thread.
static func pick_encoder(ffmpeg: String) -> PackedStringArray:
	var listed := []
	OS.execute(ffmpeg, ["-hide_banner", "-encoders"], listed, true)
	var encoders := "".join(PackedStringArray(listed))
	for e in ENCODERS:
		if not encoders.contains(e[0]):
			continue
		var args: Array = ["-hide_banner", "-loglevel", "error", "-f", "lavfi", "-i", "nullsrc=d=1"]
		args.append_array(e[1])
		args.append_array(["-t", "1", "-f", "null", "-"])
		if OS.execute(ffmpeg, args, [], true) == 0:
			return PackedStringArray(e[1])
	return PackedStringArray()


## Raw frames (pixel_format "rgba" or "bgra") on stdin into mp4 segments of SEGMENT_SECONDS,
## numbered from first_segment.
static func record_arguments(width: int, height: int, pixel_format: String, fps: int, encoder: PackedStringArray,
		scale: Vector2i, segments_dir: String, first_segment: int) -> PackedStringArray:
	var args := PackedStringArray(["-hide_banner", "-loglevel", "error", "-y", "-f", "rawvideo", "-pix_fmt", pixel_format,
			"-s", "%dx%d" % [width, height], "-r", str(fps), "-i", "-"])
	if scale != Vector2i(width, height):
		args.append_array(["-vf", "scale=%d:%d" % [scale.x, scale.y]])
	args.append_array(encoder)
	args.append_array(["-pix_fmt", "yuv420p", "-f", "segment", "-segment_time", str(SEGMENT_SECONDS),
			"-reset_timestamps", "1", "-segment_start_number", str(first_segment),
			segments_dir.path_join(SEGMENT_PATTERN)])
	return args


## Joins the segments listed in concat_file into output, without encoding again.
static func merge_arguments(concat_file: String, output: String) -> PackedStringArray:
	# -nostdin and -y: ffmpeg never stops to ask (an existing output file, say) while the game waits.
	return PackedStringArray(["-hide_banner", "-loglevel", "error", "-nostdin", "-y", "-f", "concat", "-safe", "0",
			"-i", concat_file, "-c", "copy", output])


## The video's size: the frame's, made smaller to fit max_size, even for yuv420p.
static func video_size(frame: Vector2i, max_size: Vector2i) -> Vector2i:
	var ratio := maxf(1.0, maxf(float(frame.x) / max_size.x, float(frame.y) / max_size.y))
	var w := int(frame.x / ratio)
	var h := int(frame.y / ratio)
	return Vector2i(w - w % 2, h - h % 2)
