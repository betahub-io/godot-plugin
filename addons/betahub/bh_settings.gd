extends RefCounted
## The addon's settings, read from Project Settings > BetaHub (betahub/...). The Unreal plugin's
## UBH_PluginSettings, with its defaults: a fresh install reports to BetaHub's demo project.

const PREFIX := "betahub/"

enum BHMediaUploadMode {
	## Confirm as soon as the draft exists; uploads and the publish finish in the background.
	UPLOAD_IN_BACKGROUND,
	## Keep the player on the form until the attachments are uploaded.
	WAIT_FOR_UPLOAD,
}

const DEFAULT_API_ENDPOINT := "https://app.betahub.io"
const DEMO_PROJECT_ID := "pr-5287510306"
const DEMO_PROJECT_TOKEN := "tkn-15e6fbc1470613d5cfd2199edbde52157379b8c6dcd365441eabf8fea62d76a7"
const DEFAULT_THEME := "Dark"
const SHORTCUT_KEY := "shortcut_key"
const CUSTOM_THEME := "Custom"
const BHThemeRecipe := preload("report/bh_theme.gd")

var api_endpoint := DEFAULT_API_ENDPOINT
var project_id := DEMO_PROJECT_ID
var project_token := DEMO_PROJECT_TOKEN
var release_label := ""
var enable_shortcut := true
var shortcut_key := KEY_F12
var max_recorded_frames := 30
var max_recording_duration := 60
var media_upload_mode := BHMediaUploadMode.UPLOAD_IN_BACKGROUND
## A built-in theme's name (bh_styles.json), CUSTOM_THEME for the studio theme below, or a
## dictionary of --bh-* tokens.
var theme: Variant = DEFAULT_THEME
## The studio theme (theme = "Custom"): buttons, focus and highlights; nudged lighter or darker
## if it would not read.
var custom_theme_accent := Color8(0xFF, 0x7A, 0x59)
## Only its hue is used: it tints every grey of the form.
var custom_theme_tint := Color8(0x1C, 0x21, 0x31)
var custom_theme_dark := true
## Corner radius of fields, rows and panes, in px at 1080p.
var custom_theme_radius := 10.0
var require_terms_acceptance := false
var terms_url := ""
var bug_min_length := 50
var suggestion_min_length := 80
var ask_for_email := true
var include_screenshot_by_default := true
var include_video_by_default := true
var include_game_log_by_default := true
## Development builds only: fill the form with a sample report (still a real report when sent).
var debug_prefill_form := false
## Canvas layer the form is drawn on, over the game's own UI.
var report_form_layer := 100

const _KEYS := ["api_endpoint", "project_id", "project_token", "release_label", "enable_shortcut",
		"shortcut_key", "max_recorded_frames", "max_recording_duration", "media_upload_mode", "theme",
		"custom_theme_accent", "custom_theme_tint", "custom_theme_dark", "custom_theme_radius",
		"require_terms_acceptance", "terms_url", "bug_min_length", "suggestion_min_length", "ask_for_email",
		"include_screenshot_by_default", "include_video_by_default", "include_game_log_by_default",
		"debug_prefill_form", "report_form_layer"]


## The project's settings; anything not set keeps its default.
static func from_project_settings() -> RefCounted:
	var s := new()
	for key in _KEYS:
		var path: String = PREFIX + key
		if ProjectSettings.has_setting(path):
			s.set(key, runtime_value(key, ProjectSettings.get_setting(path)))
	return s


## A setting as Project Settings keep it: the shortcut by its name ("F12").
static func stored_value(key: String, value: Variant) -> Variant:
	if key == SHORTCUT_KEY:
		return OS.get_keycode_string(value)
	return value


## A setting as the addon uses it: the shortcut as a key code. A name Godot does not know leaves
## the form without a shortcut, and says so.
static func runtime_value(key: String, value: Variant) -> Variant:
	if key == SHORTCUT_KEY:
		var keycode := OS.find_keycode_from_string(str(value))
		if keycode == KEY_NONE:
			push_error("BetaHub: betahub/shortcut_key '%s' is not a key name Godot knows (e.g. F12); the report form has no shortcut." % value)
		return keycode
	return value


## The form's theme: a built-in theme's name, or the studio theme's tokens.
func resolved_theme() -> Variant:
	if theme is String and theme == CUSTOM_THEME:
		return BHThemeRecipe.derive(custom_theme_accent, custom_theme_tint, custom_theme_dark, custom_theme_radius)
	return theme


static func keys() -> PackedStringArray:
	return PackedStringArray(_KEYS)
