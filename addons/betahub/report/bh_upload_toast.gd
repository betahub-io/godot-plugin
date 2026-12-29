extends Control
## Over the running game while a report finishes uploading, then briefly with the outcome. A port
## of Unreal's UBH_UploadToastWidget.

const BHModel := preload("bh_report_model.gd")
const BHView := preload("bh_view.gd")
const BHStyler := preload("res://addons/betahub/ui/runtime/bh_styler.gd")
const TOAST_SCENE := preload("res://addons/betahub/ui/generated/BH_UploadToast.tscn")
const BHState := BHModel.BHSubmissionState

const HOLD_SECONDS := 4.0
const SPIN_DEGREES_PER_SECOND := 360.0
const SPINNER_SWEEP := 0.25
const FULL_TURN_DEGREES := 360.0
const PERCENT := 100.0
const UPLOAD_PERCENT_MAX := 99

## Every toast is in this group, so a screenshot can be taken without them.
const GROUP := "betahub_upload_toast"

## Report screens in the tree now: the toast stays out of their way.
static var report_screens_open := 0

## Keeps the report alive until it is done; the toast lives in the tree.
var _submission: RefCounted
var _theme: Variant
var _widget: Control
var _sweep := 0.0
var _spin_degrees := 0.0
var _spinning := true
var _arc := Color.WHITE
var _hide_in := -1.0


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_to_group(GROUP)
	_widget = TOAST_SCENE.instantiate()
	_widget.fill_viewport = true
	add_child(_widget)
	_node("Ring").draw.connect(_draw_ring)


func observe(submission: RefCounted, theme: Variant) -> void:
	_submission = submission
	_theme = theme
	BHStyler.set_theme(_widget, theme)
	_refresh()


func _node(node_name: String) -> Control:
	return _widget.get_node("%" + node_name)


func _refresh() -> void:
	if _submission == null:
		return
	var state: BHState = _submission.get_state()
	# A bug whose own publish failed is still published by BetaHub: sent, not failed.
	var done: bool = state == BHState.PUBLISHED or _submission.is_sent_despite_failure()
	var failed := state == BHState.FAILED and not done
	BHView.set_class(_node("Strip"), "toast-strip--ok", done)
	BHView.set_class(_node("Strip"), "toast-strip--err", failed)
	var title: Label = _node("Title")
	var subtitle: Label = _node("Subtitle")
	if failed or done:
		title.text = tr("REPORT SENT") if done else tr("REPORT NOT SENT")
		if state == BHState.PUBLISHED:
			subtitle.text = tr("Thank you")
		elif done:
			subtitle.text = tr("BetaHub finishes it within minutes")
		else:
			subtitle.text = _submission.get_error()
		_arc = BHView.token_color(_theme, BHView.TOKEN_OK if done else BHView.TOKEN_ERR)
		_sweep = 1.0
		_spinning = false
		_spin_degrees = 0.0
		if _hide_in < 0.0:
			_hide_in = HOLD_SECONDS
		return
	title.text = tr("UPLOADING YOUR REPORT")
	_arc = BHView.token_color(_theme, BHView.TOKEN_ACCENT)
	# Uploads done (or none to make) and the report still publishing: nothing left to measure.
	_spinning = _submission.is_media_upload_complete()
	if _spinning:
		subtitle.text = tr("Finishing · the game continues")
		_sweep = SPINNER_SWEEP
		return
	var progress: float = _submission.get_upload_progress()
	# Rounded down, so 100% only ever means done.
	var percent := clampi(floori(progress * PERCENT), 0, UPLOAD_PERCENT_MAX)
	subtitle.text = tr("%d%% · the game continues") % percent
	_sweep = progress


func _process(delta: float) -> void:
	# Over a report screen it would cover the form (Unity hides it while the form shows).
	BHView.set_visibility(_node("Root"), BHView.BHVis.HIDDEN if report_screens_open > 0 else BHView.BHVis.SHOWN)
	_refresh()
	if _spinning:
		_spin_degrees = fmod(_spin_degrees + SPIN_DEGREES_PER_SECOND * delta, FULL_TURN_DEGREES)
	_node("Ring").queue_redraw()
	if _hide_in >= 0.0:
		_hide_in -= delta
		if _hide_in <= 0.0:
			queue_free()


func _draw_ring() -> void:
	if BHView.is_shown(_node("Root")):
		BHView.draw_arc(_node("Ring"), _sweep, _spin_degrees, _arc, BHView.token_color(_theme, BHView.TOKEN_LINE))
