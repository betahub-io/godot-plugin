extends RefCounted
## The small generated widgets the report screen builds itself from (ui/generated/BH_*.tscn).
## Each binds the named nodes of its scene and switches the stylesheet's runtime classes. A port of
## Unreal's BH_ReportWidgets. Mouse input reaches them through the report screen's hit tests.

const BHModel := preload("bh_report_model.gd")
const BHGlyphs := preload("bh_input_glyphs.gd")
const BHView := preload("bh_view.gd")
const BHStyler := preload("res://addons/betahub/ui/runtime/bh_styler.gd")
const GLYPH_SCENE := preload("res://addons/betahub/ui/generated/BH_Glyph.tscn")
const PROMPT_SCENE := preload("res://addons/betahub/ui/generated/BH_PromptItem.tscn")
const ROW_SCENE := preload("res://addons/betahub/ui/generated/BH_AttachmentRow.tscn")
const TABS_SCENE := preload("res://addons/betahub/ui/generated/BH_Tabs.tscn")
const CLIP_FRAME_SCENE := preload("res://addons/betahub/ui/generated/BH_ClipFrame.tscn")
const TEXT_LINE_SCENE := preload("res://addons/betahub/ui/generated/BH_TextLine.tscn")

## Unity's .bh-mini: the upload bar in a row is 86px wide.
const MINI_BAR_WIDTH := 86.0
## Unity's .bh-key margin-right between the two caps of a keyboard chord.
const CHORD_GAP := 5.0
const DISABLED_PROMPT_OPACITY := 0.45
const OLDER_FRAME_OPACITY := 0.85
const SPIN_DEGREES_PER_SECOND := 360.0
const SPINNER_SWEEP := 0.25
const FULL_TURN_DEGREES := 360.0


## Base of the generated widgets: the instantiated scene, its theme and runtime classes.
class BHStyled:
	var root: Control

	func _init(scene: PackedScene) -> void:
		root = scene.instantiate()

	func node(node_name: String) -> Control:
		return root.get_node("%" + node_name)

	func set_theme(theme: Variant) -> void:
		BHStyler.set_theme(root, theme)

	func set_class(n: Control, cls: String, on: bool) -> void:
		BHView.set_class(n, cls, on)


## One button glyph: a key, a pad face button, the d-pad chip or a thumbstick.
class BHGlyph extends BHStyled:
	var _pad_variant := ""

	func _init() -> void:
		super(GLYPH_SCENE)

	func show_glyph(g: BHGlyphs.BHGlyph) -> void:
		BHView.show(node("Key"), g.shape == BHGlyphs.BHShape.KEY)
		BHView.show(node("Pad"), g.shape == BHGlyphs.BHShape.PAD)
		BHView.show(node("Chip"), g.shape == BHGlyphs.BHShape.DPAD)
		BHView.show(node("Stick"), g.shape == BHGlyphs.BHShape.STICK)
		match g.shape:
			BHGlyphs.BHShape.KEY:
				(node("KeyText") as Label).text = g.text
				set_class(node("KeyText"), "key-text--symbol", g.symbol)
			BHGlyphs.BHShape.DPAD:
				(node("ChipText") as Label).text = g.text
			BHGlyphs.BHShape.STICK:
				(node("StickText") as Label).text = g.text
			BHGlyphs.BHShape.PAD:
				(node("PadText") as Label).text = g.text
				if g.variant != _pad_variant:
					_set_pad_variant(_pad_variant, false)
					_set_pad_variant(g.variant, true)
					_pad_variant = g.variant

	## Glyph widgets for an action, added to a row built for them.
	static func add_to(box: Control, action: BHModel.BHAction, glyph_set: BHGlyphs.BHGlyphSet, gap := 0.0) -> void:
		var caps := BHGlyphs.glyphs_for(action, glyph_set)
		for i in caps.size():
			var glyph := BHGlyph.new()
			glyph.show_glyph(caps[i])
			BHView.set_slot(glyph.root, {"h": "fill", "v": "center", "pad": [0, 0, gap if i + 1 < caps.size() else 0.0, 0], "fill": 0})
			box.add_child(glyph.root)

	func _set_pad_variant(variant: String, on: bool) -> void:
		if variant == "":
			return
		# "ps-cross" is the PlayStation family's cross; "switch" is a family of its own.
		var family := variant.get_slice("-", 0)
		var own := "pad--" + variant
		set_class(node("PadEdge"), own, on)
		set_class(node("PadEdge"), "pad-edge--" + family, on)
		set_class(node("PadFace"), own, on)
		set_class(node("PadFace"), "pad-face--" + family, on)
		set_class(node("PadText"), own, on)
		set_class(node("PadText"), "pad--" + family, on)


## One prompt of the prompt bar: glyphs and a label; clicking it acts like its button.
class BHPromptItem extends BHStyled:
	var action := BHModel.BHAction.CONFIRM
	var clickable := false
	## A greyed-out Send still answers a click, so the form can say why it cannot send.
	var click_says_why := false
	var busy := false
	var _spin_degrees := 0.0
	var _arc := Color.WHITE
	var _track := Color.GRAY
	var _glyph_key := ""

	func _init() -> void:
		super(PROMPT_SCENE)
		node("Spinner").draw.connect(_draw_spinner)

	func set_theme(theme: Variant) -> void:
		super(theme)
		_arc = BHView.token_color(theme, BHView.TOKEN_ACCENT)
		_track = BHView.token_color(theme, BHView.TOKEN_LINE)

	func show_prompt(prompt: BHModel.BHPrompt, glyph_set: BHGlyphs.BHGlyphSet) -> void:
		action = prompt.action
		busy = prompt.busy
		# Move only names the arrow keys: clicking it would do nothing, so it does not look clickable.
		clickable = not prompt.disabled and not prompt.busy and prompt.action != BHModel.BHAction.MOVE
		click_says_why = prompt.disabled and not prompt.busy and prompt.action == BHModel.BHAction.SEND
		(node("Label") as Label).text = prompt.label
		set_class(node("Label"), "prompt-label--primary", prompt.primary)
		BHView.set_opacity(root, DISABLED_PROMPT_OPACITY if prompt.disabled else 1.0)
		BHView.show(node("Spinner"), busy)
		if not clickable:
			set_class(node("Prompt"), "prompt--hover", false)
		var new_key := "" if busy else "%d/%d" % [glyph_set, action]
		if new_key == _glyph_key:
			return
		_glyph_key = new_key
		BHView.clear_children(node("Glyphs"))
		if not busy:
			BHGlyph.add_to(node("Glyphs"), action, glyph_set, CHORD_GAP)

	func set_hover(on: bool) -> void:
		set_class(node("Prompt"), "prompt--hover", on and clickable)

	## Whether a click here acts.
	func answers_click() -> bool:
		return clickable or click_says_why

	func tick(delta: float) -> void:
		if busy:
			_spin_degrees = fmod(_spin_degrees + SPIN_DEGREES_PER_SECOND * delta, FULL_TURN_DEGREES)
			node("Spinner").queue_redraw()

	func _draw_spinner() -> void:
		if busy:
			BHView.draw_arc(node("Spinner"), SPINNER_SWEEP, _spin_degrees, _arc, _track)


## A settings-style row: an attachment with its state.
class BHAttachmentRow extends BHStyled:
	var interactive := true
	var _two_columns := false
	var _tone := BHModel.BHTone.ACCENT

	func _init() -> void:
		super(ROW_SCENE)

	func set_texts(row_name: String, meta: String) -> void:
		(node("Name") as Label).text = row_name
		(node("Meta") as Label).text = meta
		BHView.show(node("Meta"), meta != "" and not _two_columns)

	func set_value(value: BHModel.BHRowValue) -> void:
		(node("Value") as Label).text = value.text
		if value.tone != _tone:
			var old := _tone_class(_tone)
			if old != "":
				set_class(node("Value"), old, false)
			var new := _tone_class(value.tone)
			if new != "":
				set_class(node("Value"), new, true)
			_tone = value.tone
		var bar := value.progress >= 0.0
		BHView.show(node("Mini"), bar)
		if bar:
			BHView.set_size_override(node("MiniFill"), "w", MINI_BAR_WIDTH * clampf(value.progress, 0.0, 1.0))

	func set_focused(focused: bool) -> void:
		set_class(node("Row"), "row--focused", focused)
		set_class(node("Name"), "row-name--focused", focused)

	## The checkbox: ticked when the attachment goes with the report.
	func set_included(included: bool) -> void:
		set_class(node("CheckBox"), "check--on", included)
		set_class(node("CheckMark"), "check-mark--on", included)
		set_class(node("Name"), "row-name--off", not included)

	func set_two_columns(two: bool) -> void:
		_two_columns = two
		set_class(node("Name"), "row-name--two", two)
		set_class(node("Value"), "row-value--two", two)
		BHView.show(node("Meta"), (node("Meta") as Label).text != "" and not two)

	func set_interactive(on: bool) -> void:
		interactive = on
		if not on:
			set_class(node("Row"), "row--hover", false)
			set_class(node("CheckBox"), "check--hover", false)

	## The pointer at a viewport position, or off the row.
	func update_hover(pointer: Vector2, over: bool) -> void:
		set_class(node("Row"), "row--hover", over and interactive)
		set_class(node("CheckBox"), "check--hover", over and interactive and BHView.is_under(node("Check"), pointer))

	func is_under(pointer: Vector2) -> bool:
		return BHView.is_under(node("Row"), pointer)

	func is_on_check(pointer: Vector2) -> bool:
		return BHView.is_under(node("Check"), pointer)

	static func _tone_class(tone: BHModel.BHTone) -> String:
		match tone:
			BHModel.BHTone.MUTED:
				return "value--muted"
			BHModel.BHTone.OK:
				return "value--ok"
			BHModel.BHTone.WARN:
				return "value--warn"
			BHModel.BHTone.ERR:
				return "value--err"
		return ""


## The report and attachments tabs, with the keys that switch them.
class BHTabs extends BHStyled:
	var _keys_built := false
	var _key_set := BHGlyphs.BHGlyphSet.KEYBOARD

	func _init() -> void:
		super(TABS_SCENE)

	## The open tab, the report tab's label, how many attachments go along, and whose keys to
	## show: 1 and 2 in the tabs on a keyboard, the shoulder buttons either side on a pad.
	func show_tabs(open: BHModel.BHTab, report_label: String, included_count: int, glyph_set: BHGlyphs.BHGlyphSet) -> void:
		(node("ReportText") as Label).text = report_label
		(node("AttachmentsCount") as Label).text = str(included_count)
		var report := open == BHModel.BHTab.REPORT
		set_class(node("ReportText"), "tab-text--on", report)
		set_class(node("ReportMark"), "tab-mark--on", report)
		set_class(node("AttachmentsText"), "tab-text--on", not report)
		set_class(node("AttachmentsMark"), "tab-mark--on", not report)
		set_class(node("AttachmentsBadge"), "tab-badge--on", not report)
		set_class(node("AttachmentsCount"), "tab-badge-text--on", not report)
		_build_keys(glyph_set)

	func _build_keys(glyph_set: BHGlyphs.BHGlyphSet) -> void:
		if _keys_built and _key_set == glyph_set:
			return
		_keys_built = true
		_key_set = glyph_set
		# A keyboard's keys sit in the tabs; a pad's shoulder buttons either side of them.
		var keyboard := glyph_set == BHGlyphs.BHGlyphSet.KEYBOARD
		var report_box := node("ReportKey") if keyboard else node("PrevButton")
		var attachments_box := node("AttachmentsKey") if keyboard else node("NextButton")
		for box in [node("PrevButton"), node("ReportKey"), node("AttachmentsKey"), node("NextButton")]:
			BHView.clear_children(box)
			BHView.show(box, box == report_box or box == attachments_box)
		BHGlyph.add_to(report_box, BHModel.BHAction.TAB_REPORT, glyph_set)
		BHGlyph.add_to(attachments_box, BHModel.BHAction.TAB_ATTACHMENTS, glyph_set)

	## The tab under a viewport position, or -1.
	func tab_at(pointer: Vector2) -> int:
		if BHView.is_under(node("ReportTab"), pointer):
			return BHModel.BHTab.REPORT
		if BHView.is_under(node("AttachmentsTab"), pointer):
			return BHModel.BHTab.ATTACHMENTS
		return -1

	func set_hover(tab: int) -> void:
		set_class(node("ReportText"), "tab-text--hover", tab == BHModel.BHTab.REPORT)
		set_class(node("AttachmentsText"), "tab-text--hover", tab == BHModel.BHTab.ATTACHMENTS)


## One thumbnail of the recording.
class BHClipFrame extends BHStyled:
	var _texture: Texture2D
	var _fit := false
	var _last_area := Vector2.ZERO

	func _init() -> void:
		super(CLIP_FRAME_SCENE)

	## fit shows the whole frame; otherwise it fills the cell and is cropped.
	func show_frame(texture: Texture2D, time: String, newest: bool, fit: bool) -> void:
		_texture = texture
		_fit = fit
		_last_area = Vector2.ZERO
		(node("Time") as Label).text = time
		BHView.set_visibility(node("Ring"), BHView.BHVis.SHOWN if newest else BHView.BHVis.HIDDEN)
		BHView.set_opacity(node("Frame"), 1.0 if newest else OLDER_FRAME_OPACITY)
		BHView.set_visibility(node("Image"), BHView.BHVis.SHOWN if texture != null else BHView.BHVis.HIDDEN)

	func tick() -> void:
		var area := root.size
		if _texture != null and not area.is_equal_approx(_last_area):
			_last_area = area
			BHView.fit_image(node("Image"), node("ImageSize"), _texture, area, _fit)


## One line of the game log.
class BHLogLine extends BHStyled:
	func _init() -> void:
		super(TEXT_LINE_SCENE)

	func show_line(text: String, tone: BHModel.BHTone, wrap: bool) -> void:
		(node("Line") as Label).text = text
		set_class(node("Line"), "log--warn", tone == BHModel.BHTone.WARN)
		set_class(node("Line"), "log--err", tone == BHModel.BHTone.ERR)
		set_class(node("Line"), "log--wrap", wrap)
