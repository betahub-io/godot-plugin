@tool
extends EditorPlugin
## Enables BetaHub in a project: the "BetaHub" autoload, and its settings under Project Settings >
## BetaHub (betahub/...), with the defaults bh_settings.gd gives them.

const Settings := preload("bh_settings.gd")
const Styler := preload("ui/runtime/bh_styler.gd")
const AUTOLOAD := "BetaHub"
const SERVICE := "res://addons/betahub/bh_service.gd"
const ExportPlugin := preload("bh_export_plugin.gd")

var _export_plugin: EditorExportPlugin


func _enable_plugin() -> void:
	add_autoload_singleton(AUTOLOAD, SERVICE)


func _disable_plugin() -> void:
	remove_autoload_singleton(AUTOLOAD)


func _enter_tree() -> void:
	_export_plugin = ExportPlugin.new()
	add_export_plugin(_export_plugin)
	var defaults := Settings.new()
	for key in Settings.keys():
		_add_setting(key, Settings.stored_value(key, defaults.get(key)))
	ProjectSettings.save()


func _add_setting(key: String, default: Variant) -> void:
	var path := Settings.PREFIX + key
	if not ProjectSettings.has_setting(path):
		ProjectSettings.set_setting(path, default)
	ProjectSettings.set_initial_value(path, default)
	var info := {"name": path, "type": typeof(default)}
	match key:
		"media_upload_mode":
			info["hint"] = PROPERTY_HINT_ENUM
			info["hint_string"] = "Upload in background,Wait for upload"
		"theme":
			info["hint"] = PROPERTY_HINT_ENUM
			info["hint_string"] = ",".join(Styler.theme_names() + PackedStringArray([Settings.CUSTOM_THEME]))
		"custom_theme_radius":
			info["hint"] = PROPERTY_HINT_RANGE
			info["hint_string"] = "0,24,1"
		"project_token":
			info["hint"] = PROPERTY_HINT_PASSWORD
		"bug_min_length", "suggestion_min_length", "max_recorded_frames", "max_recording_duration":
			info["hint"] = PROPERTY_HINT_RANGE
			info["hint_string"] = "0,1000,1"
	ProjectSettings.add_property_info(info)
	ProjectSettings.set_as_basic(path, key in ["project_id", "project_token", "enable_shortcut", "shortcut_key", "theme"])


func _exit_tree() -> void:
	remove_export_plugin(_export_plugin)
	_export_plugin = null
