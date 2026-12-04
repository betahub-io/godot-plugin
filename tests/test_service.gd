extends "bh_test.gd"
## The "BetaHub" autoload in a running game: the log it captures, the shortcut, the form it opens.

const Service := preload("res://addons/betahub/bh_service.gd")
const Settings := preload("res://addons/betahub/bh_settings.gd")
const SETTLE_FRAMES := 3


func run_tests() -> void:
	settings_by_name()
	var service: Service = Service.new()
	root.add_child(service)
	await captures_the_log(service)
	await shortcut_opens_the_form(service)
	service.queue_free()
	await process_frame


func settings_by_name() -> void:
	test("SettingsByName")
	check("the shortcut is stored by its name", Settings.stored_value("shortcut_key", KEY_F12), "F12")
	check("and read back as a key", Settings.runtime_value("shortcut_key", "F12"), KEY_F12)
	ProjectSettings.set_setting("betahub/shortcut_key", "F9")
	ProjectSettings.set_setting("betahub/bug_min_length", 30)
	var s: Settings = Settings.from_project_settings()
	check("the project's shortcut", s.shortcut_key, KEY_F9)
	check("the project's minimum", s.bug_min_length, 30)
	check("anything else keeps its default", s.suggestion_min_length, 80)
	ProjectSettings.set_setting("betahub/shortcut_key", null)
	ProjectSettings.set_setting("betahub/bug_min_length", null)


func captures_the_log(service: Service) -> void:
	test("CapturesTheLog")
	print("the sword vanished")
	push_warning("slow frame")
	push_error("item 1043 has no owner")
	await process_frame
	var log := service.get_log()
	check_true("messages", log.contains("] the sword vanished\n"))
	check_true("warnings, as the form colours them", log.contains("] Warning: slow frame"))
	check_true("errors, with where they came from", log.contains("] Error: item 1043 has no owner (") and log.contains("test_service.gd"))


func shortcut_opens_the_form(service: Service) -> void:
	test("ShortcutOpensTheForm")
	press(KEY_F12)
	for i in SETTLE_FRAMES:
		await process_frame
	check_true("F12 opens the form", service.is_report_form_open())
	var form: Control = service._form
	check("one form", get_nodes_in_group_count(), 1)
	press(KEY_F12)
	await process_frame
	check_true("F12 again keeps the same form", service._form == form and service.is_report_form_open())
	check_true("the form has the game log", _row_names(form).has("Game log"))
	press(KEY_ESCAPE)
	await process_frame
	check_false("Esc closes it", service.is_report_form_open())
	press(KEY_F12)
	for i in SETTLE_FRAMES:
		await process_frame
	check_true("and F12 opens a new one", service.is_report_form_open() and service._form != form)
	service._form.close()
	await process_frame


func press(keycode: Key) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.keycode = keycode
		e.physical_keycode = keycode
		e.pressed = pressed
		root.push_input(e)


func get_nodes_in_group_count() -> int:
	var count := 0
	for n in root.find_children("*", "Control", true, false):
		if n.get_script() != null and (n.get_script() as Script).resource_path.ends_with("bh_report_screen.gd"):
			count += 1
	return count


static func _row_names(form: Control) -> PackedStringArray:
	var out := PackedStringArray()
	for label in form.n("Rows").find_children("Name", "Label", true, false):
		out.append((label as Label).text)
	return out
