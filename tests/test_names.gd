extends "bh_test.gd"
## Every name the addon gives a script, enum or class starts with BH. Godot looks a name up among the
## game's global classes before a script's own, so a game with `class_name Settings` would replace ours.

const ADDON_DIR := "res://addons/betahub"
## A constant in capitals is no class name; one with a small letter is an alias.
const DECLARATION := "(?m)^\\s*(?:const|enum|class)\\s+(?!BH)([A-Za-z_]*[a-z]\\w*)"


func run_tests() -> void:
	test("Names")
	var declaration := RegEx.create_from_string(DECLARATION)
	check("a bare alias is found", declaration.search("const Settings := preload()").get_string(1), "Settings")
	check_true("a prefixed one is not", declaration.search("const BHSettings := preload()\nconst MAX_SIZE := 1") == null)
	var scripts := scripts_in(ADDON_DIR)
	check_true("the addon's scripts are read", scripts.has(ADDON_DIR + "/bh_service.gd"))
	var bare := PackedStringArray()
	for path in scripts:
		for found in declaration.search_all(FileAccess.get_file_as_string(path)):
			bare.append("%s: %s" % [path, found.get_string(1)])
	check("names without BH", bare, PackedStringArray())


static func scripts_in(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	for file in DirAccess.get_files_at(dir):
		if file.ends_with(".gd"):
			out.append(dir.path_join(file))
	for sub in DirAccess.get_directories_at(dir):
		out.append_array(scripts_in(dir.path_join(sub)))
	return out
