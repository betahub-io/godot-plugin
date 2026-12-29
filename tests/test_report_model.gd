extends SceneTree
## The report screen model against the vectors shared by every engine (written here by game-ui's
## `python3 -m bhui vectors --out tests/vectors`).
##
##   godot --headless --path . -s tests/test_report_model.gd

const BHModel := preload("res://addons/betahub/report/bh_report_model.gd")
const VECTORS := "res://tests/vectors/report_screen_model.json"
const EXIT_FAILED := 1

var _checks := 0
var _failures := PackedStringArray()


func _initialize() -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(VECTORS))
	if not data is Dictionary:
		printerr("cannot read %s" % VECTORS)
		quit(EXIT_FAILED)
		return
	for scenario in data["focus"]:
		_run_focus(scenario)
	for case in data["cases"]:
		_run_case(data["base"], case)
	_run_functions(data["functions"])
	for failure in _failures:
		printerr(failure)
	print("report model: %d checks, %d failed" % [_checks, _failures.size()])
	quit(EXIT_FAILED if not _failures.is_empty() else 0)


func _check(where: String, what: String, actual: Variant, expected: Variant) -> void:
	_checks += 1
	if typeof(expected) == TYPE_FLOAT and typeof(actual) == TYPE_INT:
		expected = int(expected)
	if actual != expected:
		_failures.append("%s: %s is %s, expected %s" % [where, what, var_to_str(actual), var_to_str(expected)])


static func _enum(values: Dictionary, name: String) -> int:
	assert(values.has(name.to_upper()), "no enum value %s" % name)
	return values[name.to_upper()]


static func _name(values: Dictionary, value: int) -> String:
	return str(values.find_key(value)).to_lower()


## A vector string: plain, {"repeat": s, "count": n}, or a list of parts to join.
static func _text(v: Variant) -> String:
	if v is String:
		return v
	if v is Dictionary:
		return (v["repeat"] as String).repeat(int(v["count"]))
	var out := ""
	for part in v:
		out += _text(part)
	return out


static func _fields(names: Array) -> Array[BHModel.BHField]:
	var fields: Array[BHModel.BHField] = []
	for n in names:
		fields.append(_enum(BHModel.BHField, n))
	return fields


func _run_focus(scenario: Dictionary) -> void:
	var f := BHModel.BHComposeFocus.new()
	f.reset(_fields(scenario["fields"]), int(scenario["attachments"]), _enum(BHModel.BHField, scenario["initial"]))
	for i in scenario["ops"].size():
		var op: Dictionary = scenario["ops"][i]
		match op["op"]:
			"move":
				f.move(_enum(BHModel.BHDirection, op["dir"]))
			"step":
				f.step(int(op["delta"]))
			"focus_field":
				f.focus_field(_enum(BHModel.BHField, op["field"]))
			"focus_attachment":
				f.focus_attachment(int(op["index"]))
		var where := "focus %s op %d (%s)" % [scenario["from"], i, op.get("why", op["op"])]
		var expect: Dictionary = op.get("expect", {})
		for key in expect:
			match key:
				"on_field":
					_check(where, key, f.on_field(), expect[key])
				"field":
					_check(where, key, _name(BHModel.BHField, f.field()), expect[key])
				"attachment":
					_check(where, key, f.attachment(), expect[key])
				"last_attachment":
					_check(where, key, f.last_attachment(), expect[key])
				"columns":
					_check(where, key, f.columns(), expect[key])
				_:
					_failures.append("%s: unknown expectation %s" % [where, key])


func _state(base: Dictionary, over: Dictionary) -> BHModel.BHScreenState:
	var d := base.duplicate()
	d.merge(over, true)
	var s := BHModel.BHScreenState.new()
	s.screen = _enum(BHModel.BHScreen, d["screen"])
	s.report_type = _enum(BHModel.BHReportType, d["type"])
	s.configured = d["configured"]
	s.configuration_error = d["configuration_error"]
	s.development_build = d["development_build"]
	s.description = _text(d["description"])
	s.steps = _text(d["steps"])
	s.email = _text(d["email"])
	s.terms_required = d["terms_required"]
	s.terms_accepted = d["terms_accepted"]
	s.bug_min_length = int(d["bug_min_length"])
	s.suggestion_min_length = int(d["suggestion_min_length"])
	s.submission_error = d["submission_error"]
	s.send_refused = d["send_refused"]
	s.close_armed = d["close_armed"]
	s.typing = d["typing"]
	s.pad_glyphs = d["pad_glyphs"]
	var focus: Dictionary = d["focus"]
	s.focus.reset(_fields(focus["fields"]), int(focus["attachments"]), BHModel.BHField.DESCRIPTION)
	if focus.has("attachment"):
		s.focus.focus_attachment(int(focus["attachment"]))
	else:
		s.focus.focus_field(_enum(BHModel.BHField, focus["field"]))
	s.attachment_included.assign(d["attachment_included"])
	s.preview_is_log = d["preview_is_log"]
	s.log_at_top = d["log_at_top"]
	s.log_at_end = d["log_at_end"]
	s.issue_id = d["issue_id"]
	s.can_email = d["can_email"]
	s.sent_focus = _enum(BHModel.BHSentFocus, d["sent_focus"])
	return s


func _run_case(base: Dictionary, case: Dictionary) -> void:
	var s := _state(base, case["state"])
	var where := "%s: %s" % [case["from"], case["name"]]
	var expect: Dictionary = case["expect"]
	for key in expect:
		var e: Variant = expect[key]
		match key:
			"can_send":
				_check(where, key, BHModel.can_send(s), e)
			"has_unsent_text":
				_check(where, key, BHModel.has_unsent_text(s), e)
			"link_focused":
				_check(where, key, BHModel.link_focused(s), e)
			"description_note":
				_check(where, key, BHModel.description_note(s), e)
			"terms_note":
				_check(where, key, BHModel.terms_note(s), e)
			"description_tag":
				_check_tag(where, key, BHModel.description_tag(s), e)
			"header":
				var h := BHModel.header(s)
				for k in e:
					var actual: Variant = _name(BHModel.BHTone, h.tone) if k == "tone" else h.get(k)
					_check(where, "header." + k, actual, e[k])
			"prompts":
				var bar := BHModel.prompts(s)
				for side in e:
					_check_prompts(where, side, bar.get(side), e[side])
			_:
				_failures.append("%s: unknown expectation %s" % [where, key])


func _check_tag(where: String, what: String, tag: BHModel.BHTagText, e: Dictionary) -> void:
	for k in e:
		_check(where, "%s.%s" % [what, k], tag.get(k), e[k])


func _check_prompts(where: String, side: String, actual: Array, expected: Array) -> void:
	_check(where, side + " prompts", actual.size(), expected.size())
	for i in mini(actual.size(), expected.size()):
		var p: BHModel.BHPrompt = actual[i]
		for k in expected[i]:
			var value: Variant = _name(BHModel.BHAction, p.action) if k == "action" else p.get(k)
			_check(where, "%s[%d].%s" % [side, i, k], value, expected[i][k])


func _run_functions(fns: Dictionary) -> void:
	for c in fns["upload_value"]:
		var upload := BHModel.BHUploadState.new()
		upload.status = _enum(BHModel.BHUploadStatus, c["status"])
		upload.progress = c["progress"]
		var v := BHModel.upload_value(c["included"], upload)
		for k in c["expect"]:
			var actual: Variant = _name(BHModel.BHTone, v.tone) if k == "tone" else v.get(k)
			_check("upload_value %s" % c["status"], k, actual, c["expect"][k])
	for c in fns["included_value"]:
		var v := BHModel.included_value(c["included"])
		for k in c["expect"]:
			_check("included_value %s" % c["included"], k, v.get(k), c["expect"][k])
	for c in fns["log_tail"]:
		_check("log_tail", "lines", Array(BHModel.log_tail(c["log"], int(c["max_lines"]))), c["expect"])
	for c in fns["log_line_tone"]:
		_check("log_line_tone %s" % c["line"], "tone", _name(BHModel.BHTone, BHModel.log_line_tone(c["line"])), c["expect"])
	for c in fns["format_duration"]:
		_check("format_duration %d" % c["seconds"], "text", BHModel.format_duration(int(c["seconds"])), c["expect"])
	for c in fns["looks_like_email"]:
		var email := _text(c["email"])
		_check("looks_like_email %s" % c.get("why", email), "result", BHModel.looks_like_email(email), c["expect"])
	for c in fns["screen_for"]:
		var screen := BHModel.screen_for(_enum(BHModel.BHSubmissionState, c["state"]))
		_check("screen_for %s" % c["state"], "screen", _name(BHModel.BHScreen, screen), c["expect"])
	for c in fns["arrow_leaves_field"]:
		_check("arrow_leaves_field %s" % c, "result",
				BHModel.arrow_leaves_field(c["shift"], c["selected"], c["at_edge"]), c["expect"])
	for c in fns["type_texts"]:
		var t: BHModel.BHReportType = _enum(BHModel.BHReportType, c["type"])
		var texts := {
			"report_title": BHModel.report_title(t),
			"description_label": BHModel.description_label(t),
			"description_prompt": BHModel.description_prompt(t),
			"link_name": BHModel.link_name(t),
			"sent_with_label": BHModel.sent_with_label(t),
		}
		for k in c["expect"]:
			_check("type_texts %s" % c["type"], k, texts[k], c["expect"][k])
