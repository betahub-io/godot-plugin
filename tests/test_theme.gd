extends "bh_test.gd"
## The theme recipe against the built-in themes the stylesheet carries (game-ui's ui/themes.json,
## which Unreal and Unity derive the same way): Unreal's BetaHub.Theme.BuiltInsMatchUnity.

const BHThemeRecipe := preload("res://addons/betahub/report/bh_theme.gd")
const BHStyler := preload("res://addons/betahub/ui/runtime/bh_styler.gd")
const BHSettings := preload("res://addons/betahub/bh_settings.gd")


func run_tests() -> void:
	built_ins_match()
	a_studio_theme()
	the_radius_reaches_the_boxes()
	settings_resolve_the_studio_theme()


func built_ins_match() -> void:
	test("Theme.BuiltInsMatch")
	var themes: Dictionary = BHStyler.table()["themes"]
	check("six built-in themes", BHThemeRecipe.BUILT_INS.keys(), themes.keys())
	for theme_name in themes:
		var expected: Dictionary = themes[theme_name]
		var derived := BHThemeRecipe.built_in(theme_name)
		for token in expected:
			check("%s %s" % [theme_name, token], str(derived.get(token, "<none>")).to_upper(), str(expected[token]).to_upper())


func a_studio_theme() -> void:
	test("Theme.StudioTheme")
	# A dark accent on a dark theme is lifted until it reads.
	var t := BHThemeRecipe.derive(Color8(0x30, 0x20, 0x80), Color8(0x30, 0x20, 0x80), true, 4.0)
	var accent := Color.html(t["--bh-accent"])
	check_true("the accent made lighter to read on the ground", accent.get_luminance() > Color8(0x30, 0x20, 0x80).get_luminance())
	check("the studio's radius", t["--bh-radius"], "4")
	check_true("every token", t.size() == (BHStyler.table()["themes"]["Dark"] as Dictionary).size())


func the_radius_reaches_the_boxes() -> void:
	test("Theme.RadiusReachesTheBoxes")
	var screen: Control = load("res://addons/betahub/ui/generated/BH_ReportScreen.tscn").instantiate()
	BHStyler.set_theme(screen, BHThemeRecipe.derive(Color8(0xFF, 0x7A, 0x59), BHThemeRecipe.COOL_NEUTRAL, true, 4.0))
	var field: StyleBoxFlat = screen.get_node("%DescriptionBox").get_theme_stylebox("panel")
	check("a field takes the theme's radius", field.corner_radius_top_left, 4)
	var option: StyleBoxFlat = screen.get_node("%TypeBug").get_theme_stylebox("panel")
	check("a box with its own radius keeps it", option.corner_radius_top_left, 6)
	screen.free()


func settings_resolve_the_studio_theme() -> void:
	test("Theme.SettingsResolve")
	var settings := BHSettings.new()
	check("a built-in theme by name", settings.resolved_theme(), "Dark")
	settings.theme = BHSettings.CUSTOM_THEME
	settings.custom_theme_accent = Color8(0x4F, 0x8C, 0xFF)
	settings.custom_theme_tint = Color8(0x4F, 0x8C, 0xFF)
	check("the studio theme, derived", settings.resolved_theme(), BHThemeRecipe.built_in("Ocean"))
