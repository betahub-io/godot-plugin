extends SceneTree
## A test script's base: named checks, a summary line, exit code 1 on any failure.
##   godot --headless --path . -s tests/test_<name>.gd

const EXIT_FAILED := 1

var _checks := 0
var _failures := PackedStringArray()
var _context := ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await run_tests()
	for failure in _failures:
		printerr(failure)
	print("%s: %d checks, %d failed" % [suite_name(), _checks, _failures.size()])
	quit(EXIT_FAILED if not _failures.is_empty() else 0)


## Overridden by each test script.
func run_tests() -> void:
	pass


func suite_name() -> String:
	return (get_script() as Script).resource_path.get_file().get_basename()


## Names the test the following checks belong to.
func test(name: String) -> void:
	_context = name


func check(what: String, actual: Variant, expected: Variant) -> bool:
	_checks += 1
	if typeof(expected) == TYPE_FLOAT and typeof(actual) == TYPE_INT:
		expected = int(expected)
	if typeof(actual) == typeof(expected) and actual == expected:
		return true
	if typeof(actual) in [TYPE_INT, TYPE_FLOAT] and typeof(expected) in [TYPE_INT, TYPE_FLOAT] \
			and is_equal_approx(float(actual), float(expected)):
		return true
	_failures.append("%s: %s is %s, expected %s" % [_context, what, var_to_str(actual), var_to_str(expected)])
	return false


func check_true(what: String, value: bool) -> bool:
	return check(what, value, true)


func check_false(what: String, value: bool) -> bool:
	return check(what, value, false)
