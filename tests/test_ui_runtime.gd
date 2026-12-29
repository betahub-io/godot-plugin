extends "bh_test.gd"
## The bhui runtime as the report screen uses it: several instances of one generated scene.

const BHLayout := preload("res://addons/betahub/ui/runtime/bh_layout.gd")
const BHStyler := preload("res://addons/betahub/ui/runtime/bh_styler.gd")
const GLYPH := preload("res://addons/betahub/ui/generated/BH_Glyph.tscn")
const ROW := preload("res://addons/betahub/ui/generated/BH_AttachmentRow.tscn")


func run_tests() -> void:
	instances_keep_their_own_layout_data()
	states_restyle_one_instance()


func instances_keep_their_own_layout_data() -> void:
	test("InstancesKeepTheirOwnLayoutData")
	# A scene's metadata dictionary is shared by its instances until one writes its own copy.
	var a := GLYPH.instantiate()
	var b := GLYPH.instantiate()
	BHLayout.data(a)["slot"] = {"pad": [0, 0, 5, 0]}
	check_false("a slot set on one glyph is not the other's", BHLayout.data(b).has("slot"))
	BHLayout.data(a.get_node("%Key"))["hidden"] = true
	check_false("nor is a child's visibility", BHLayout.data(b.get_node("%Key")).get("hidden", false))
	a.free()
	b.free()


func states_restyle_one_instance() -> void:
	test("StatesRestyleOneInstance")
	# Two columns change one row's font; the other row keeps its metrics.
	var a := ROW.instantiate()
	var b := ROW.instantiate()
	var before: int = BHLayout.data(b.get_node("%Name"))["ppem"]
	BHStyler.set_class(a.get_node("%Name"), "row-name--two", true)
	check_true("the class changed the row it was set on", BHLayout.data(a.get_node("%Name"))["ppem"] != before)
	check("the other row keeps its size", BHLayout.data(b.get_node("%Name"))["ppem"], before)
	a.free()
	b.free()
