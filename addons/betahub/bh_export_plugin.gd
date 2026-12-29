@tool
extends EditorExportPlugin
## Puts ffmpeg next to an exported game's executable, where the gameplay recorder looks for it
## (bh_ffmpeg.gd): a process cannot run from inside the game's .pck.

const BHFfmpeg := preload("recording/bh_ffmpeg.gd")
const FEATURE_PLATFORMS := {"windows": "Windows", "macos": "macOS", "linuxbsd": "Linux"}


func _get_name() -> String:
	return "BetaHub"


func _export_begin(features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
	for feature in FEATURE_PLATFORMS:
		if not features.has(feature):
			continue
		var platform: String = FEATURE_PLATFORMS[feature]
		var source: String = BHFfmpeg.PROJECT_PATHS[platform]
		if not FileAccess.file_exists(source):
			push_warning("BetaHub: no ffmpeg at %s: the exported game records no gameplay video." % source)
			return
		add_shared_object(source, PackedStringArray(), "")
		return
