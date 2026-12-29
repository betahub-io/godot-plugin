class_name BHReportModel
extends RefCounted
## The report screen's decisions, free of nodes so they can be tested on their own: which screen
## shows, what the header says, where focus goes, which prompts the bar offers.
## A port of Unreal's BH_ReportScreenModel (itself a port of Unity's BugReportWidgetModel). The
## shared vectors in game-ui (vectors/report_screen_model.json) pin the behaviour for every engine.

enum BHScreen { COMPOSE, PREVIEW, SENDING, UPLOADING, SENT }

## What the player can ask for, whatever the input device.
enum BHAction {
	CONFIRM,
	BACK,
	ALT,
	SEND,
	NEXT,
	PREV,
	NAVIGATE,
	SCROLL,
	## The arrow keys or d-pad: a hint in the bar, not something to press there.
	MOVE,
	## Left and right on the report type switch.
	CHANGE_TYPE,
	## The header's tabs: 1 and 2 on a keyboard, the bumpers on a pad.
	TAB_REPORT,
	TAB_ATTACHMENTS,
	## The full-screen log, one page towards the oldest or the newest line.
	SCROLL_UP,
	SCROLL_DOWN,
}

enum BHDirection { UP, DOWN, LEFT, RIGHT }
## The focusable rows of the compose form, top to bottom.
enum BHField { TYPE, DESCRIPTION, STEPS, TERMS }
## The header's tabs: the report form, and its attachments full screen.
enum BHTab { REPORT, ATTACHMENTS }
## What has focus on the sent screen.
enum BHSentFocus { EMAIL, LINK }
enum BHTone { NORMAL, MUTED, ACCENT, OK, WARN, ERR }
enum BHReportType { BUG, SUGGESTION }
enum BHSubmissionState { PREPARING, CREATING_DRAFT, UPLOADING_MEDIA, AWAITING_PUBLISH, PUBLISHING, PUBLISHED, FAILED }
enum BHUploadStatus { QUEUED, UPLOADING, SENT, FAILED }

const DESCRIPTION_LIMIT := 2000
const STEPS_LIMIT := 1000
const EMAIL_LIMIT := 254
## From this share of a limit the field tag counts characters.
const COUNT_FROM_SHARE_OF_LIMIT := 0.8
const LOG_TAIL_LINES := 14
## BetaHub's defaults, until the project's minimums are known.
const DEFAULT_BUG_MIN_LENGTH := 50
const DEFAULT_SUGGESTION_MIN_LENGTH := 80
## Rounded down and capped, so 100% only ever means done.
const UPLOAD_PERCENT_MAX := 99
const PERCENT := 100.0
const SECONDS_PER_MINUTE := 60
const DIGITS_PER_GROUP := 3
## RFC 5322 atext symbols, allowed in an email's local part beside ASCII letters and digits.
const EMAIL_LOCAL_SYMBOLS := "!#$%&'*+/=?^_`{|}~-"
const MIN_TLD_LENGTH := 2
const MIN_DOMAIN_LABELS := 2


class BHPrompt:
	var action: BHAction
	var label: String
	var primary: bool
	var disabled: bool
	## Shows a spinner and cannot be clicked.
	var busy: bool

	func _init(p_action: BHAction, p_label: String, p_primary := false, p_disabled := false, p_busy := false) -> void:
		action = p_action
		label = p_label
		primary = p_primary
		disabled = p_disabled
		busy = p_busy


class BHPromptBar:
	var left: Array[BHPrompt] = []
	var right: Array[BHPrompt] = []


class BHHeader:
	var title: String
	var subtitle: String
	var tone: BHTone
	## The report and attachments tabs stand in the title's place.
	var tabs: bool

	func _init(p_title: String, p_subtitle: String, p_tone := BHTone.NORMAL, p_tabs := false) -> void:
		title = p_title
		subtitle = p_subtitle
		tone = p_tone
		tabs = p_tabs


class BHTagText:
	var text: String
	## At or past a limit, or short of a minimum.
	var warn: bool

	func _init(p_text: String, p_warn := false) -> void:
		text = p_text
		warn = p_warn


class BHRowValue:
	var text: String
	var tone: BHTone
	## 0..1 while uploading, negative when no bar is shown.
	var progress: float

	func _init(p_text: String, p_tone: BHTone, p_progress := -1.0) -> void:
		text = p_text
		tone = p_tone
		progress = p_progress


class BHUploadState:
	var status := BHUploadStatus.QUEUED
	## 0..1.
	var progress := 0.0


## Compose focus: the fields, then a grid of attachments (row-major).
class BHComposeFocus:
	## Columns of the attachment grid: two from this many attachments.
	const TWO_COLUMNS_FROM := 6

	var _fields: Array[BHField] = []
	var _attachments := 0
	var _on_field := true
	var _field_index := 0
	var _attachment_index := 0
	var _remembered_field := 0
	var _remembered_attachment := 0

	func reset(fields: Array[BHField], attachments: int, initial: BHField) -> void:
		assert(not fields.is_empty(), "BetaHub: the compose form has no fields")
		_fields = fields.duplicate()
		_attachments = maxi(0, attachments)
		_remembered_field = 0
		_remembered_attachment = 0
		focus_field(initial)

	func on_field() -> bool:
		return _on_field

	func field() -> BHField:
		return _fields[_field_index] if _field_index < _fields.size() else BHField.DESCRIPTION

	func attachment() -> int:
		return _attachment_index

	## The attachment focus last left, where the full-screen preview opens from a field.
	func last_attachment() -> int:
		return _remembered_attachment

	func columns() -> int:
		return 2 if _attachments >= TWO_COLUMNS_FROM else 1

	func fields() -> Array[BHField]:
		return _fields

	func focus_field(f: BHField) -> void:
		var index := _fields.find(f)
		_on_field = true
		_field_index = 0 if index < 0 else index
		_remembered_field = _field_index

	func focus_attachment(index: int) -> void:
		if index < 0 or index >= _attachments:
			return
		_on_field = false
		_attachment_index = index
		_remembered_attachment = index

	func move(direction: BHDirection) -> void:
		if _on_field:
			match direction:
				BHDirection.UP:
					if _field_index > 0:
						focus_field(_fields[_field_index - 1])
				BHDirection.DOWN:
					if _field_index < _fields.size() - 1:
						focus_field(_fields[_field_index + 1])
					elif _attachments > 0:
						focus_attachment(0)
				BHDirection.RIGHT:
					if _attachments > 0:
						focus_attachment(_remembered_attachment)
			return

		var cols := columns()
		var column := _attachment_index % cols
		@warning_ignore("integer_division")
		var row := _attachment_index / cols
		@warning_ignore("integer_division")
		var last_row := (_attachments - 1) / cols
		match direction:
			BHDirection.UP:
				if row > 0:
					focus_attachment(_attachment_index - cols)
				else:
					focus_field(_fields.back())
			BHDirection.DOWN:
				if _attachment_index + cols < _attachments:
					focus_attachment(_attachment_index + cols)
				elif row < last_row:
					focus_attachment(_attachments - 1)
			BHDirection.LEFT:
				if column > 0:
					focus_attachment(_attachment_index - 1)
				else:
					focus_field(_fields[_remembered_field])
			BHDirection.RIGHT:
				if column < cols - 1 and _attachment_index + 1 < _attachments:
					focus_attachment(_attachment_index + 1)

	## Tab and Shift+Tab: every field, then every attachment, round again.
	func step(delta: int) -> void:
		var count := _fields.size() + _attachments
		var current := _field_index if _on_field else _fields.size() + _attachment_index
		var target := posmod(current + delta, count)
		if target < _fields.size():
			focus_field(_fields[target])
		else:
			focus_attachment(target - _fields.size())


## Everything the screen shows, as plain data. The view fills it, the model reads it.
class BHScreenState:
	var screen := BHScreen.COMPOSE
	var report_type := BHReportType.BUG

	var configured := true
	var configuration_error := ""
	## Editor or debug build: configuration problems are shown verbatim.
	var development_build := false

	var description := ""
	var steps := ""
	var email := ""
	var terms_required := false
	var terms_accepted := false
	## The shortest description BetaHub takes, by report type: the project's, or the defaults until it is known.
	var bug_min_length := DEFAULT_BUG_MIN_LENGTH
	var suggestion_min_length := DEFAULT_SUGGESTION_MIN_LENGTH

	## Set after a failed send: the compose screen shows it and offers to try again.
	var submission_error := ""
	## The player asked to send what cannot be sent yet: the form says why.
	var send_refused := false
	## Back was pressed once over unsent text: the next press discards it and closes the form.
	var close_armed := false

	var typing := false
	var typing_field := BHField.DESCRIPTION
	var typing_email := false
	var pad_glyphs := false

	var focus := BHComposeFocus.new()
	var attachment_included: Array[bool] = []
	var preview_is_log := false
	## Where the full-screen log is scrolled: nothing older, nothing newer to show.
	var log_at_top := false
	var log_at_end := true

	var issue_id := ""
	var can_email := false
	var email_saved := false
	var sent_focus := BHSentFocus.EMAIL


## The screen a submission state belongs on.
static func screen_for(state: BHSubmissionState) -> BHScreen:
	match state:
		BHSubmissionState.PREPARING, BHSubmissionState.CREATING_DRAFT:
			return BHScreen.SENDING
		BHSubmissionState.UPLOADING_MEDIA:
			return BHScreen.UPLOADING
		BHSubmissionState.AWAITING_PUBLISH, BHSubmissionState.PUBLISHING, BHSubmissionState.PUBLISHED:
			return BHScreen.SENT
	return BHScreen.COMPOSE


## Locked screens take no edits: sending, uploading, or nothing configured.
static func is_locked(s: BHScreenState) -> bool:
	return s.screen == BHScreen.SENDING or s.screen == BHScreen.UPLOADING \
			or (s.screen == BHScreen.COMPOSE and not s.configured)


## The compose fields for this report type and settings, in focus order.
static func fields_for(report_type: BHReportType, terms_required: bool) -> Array[BHField]:
	var fields: Array[BHField] = [BHField.TYPE, BHField.DESCRIPTION]
	if report_type == BHReportType.BUG:
		fields.append(BHField.STEPS)
	if terms_required:
		fields.append(BHField.TERMS)
	return fields


## Up at the start of a text or down at its end leaves the field, unless Shift extends a selection or text is selected.
static func arrow_leaves_field(shift_down: bool, text_selected: bool, caret_at_edge: bool) -> bool:
	return not shift_down and not text_selected and caret_at_edge


static func can_send(s: BHScreenState) -> bool:
	if not s.configured or _is_blank(s.description) or _utf16_length(s.description) > DESCRIPTION_LIMIT:
		return false
	if s.terms_required and not s.terms_accepted:
		return false
	return _character_count(s.description) >= _minimum_length(s)


## "REPORT A BUG" or "SUGGEST AN IDEA": the compose title and the report tab.
static func report_title(report_type: BHReportType) -> String:
	return _t("SUGGEST AN IDEA") if report_type == BHReportType.SUGGESTION else _t("REPORT A BUG")


static func description_label(report_type: BHReportType) -> String:
	return _t("YOUR IDEA") if report_type == BHReportType.SUGGESTION else _t("WHAT HAPPENED")


static func description_prompt(report_type: BHReportType) -> String:
	return _t("Describe your idea") if report_type == BHReportType.SUGGESTION else _t("Describe what happened")


## The sent screen's link row.
static func link_name(report_type: BHReportType) -> String:
	return _t("Suggestion link") if report_type == BHReportType.SUGGESTION else _t("Report link")


## The sent screen's list header.
static func sent_with_label(report_type: BHReportType) -> String:
	return _t("SENT WITH THIS SUGGESTION") if report_type == BHReportType.SUGGESTION else _t("SENT WITH THIS REPORT")


static func header(s: BHScreenState) -> BHHeader:
	var suggestion := s.report_type == BHReportType.SUGGESTION
	match s.screen:
		BHScreen.UPLOADING:
			return BHHeader.new(_t("ALMOST THERE"), _t("Your report is saved. Uploading attachments."))
		BHScreen.SENT:
			return BHHeader.new(_t("SUGGESTION SENT") if suggestion else _t("REPORT SENT"),
					_t("#%s · saved anonymously") % s.issue_id)
	if not s.configured:
		var sub := _t("%s (see console)") % s.configuration_error if s.development_build \
				else _t("Bug reporting isn't available right now.")
		return BHHeader.new(_t("BUG REPORTING UNAVAILABLE"), sub, BHTone.WARN)
	# The tabs take the title's place, so a failed send says so in the subtitle.
	if s.screen == BHScreen.COMPOSE and not s.submission_error.is_empty():
		return BHHeader.new(_t("COULDN'T SEND"),
				_t("Couldn't send. %s Your text is kept.") % s.submission_error.strip_edges(), BHTone.ERR, true)
	return BHHeader.new(report_title(s.report_type), _t("Goes straight to the developers"), BHTone.NORMAL, true)


## The sent screen's link row has the focus, so Confirm copies the link: always when it is the only row.
static func link_focused(s: BHScreenState) -> bool:
	return not s.typing and (not s.can_email or s.sent_focus == BHSentFocus.LINK)


static func prompts(s: BHScreenState) -> BHPromptBar:
	# Back is always the first prompt, so it never moves between screens.
	var bar := BHPromptBar.new()
	var close := _t("Close")
	var attachments := _t("Attachments")
	match s.screen:
		BHScreen.SENDING:
			bar.right.append(BHPrompt.new(BHAction.SEND, _t("Sending…"), false, false, true))
			return bar

		BHScreen.UPLOADING:
			bar.left.append(BHPrompt.new(BHAction.BACK, _t("Back to game · the upload continues")))
			return bar

		BHScreen.PREVIEW:
			bar.left.append(BHPrompt.new(BHAction.BACK, _t("Back to report")))
			bar.left.append(BHPrompt.new(BHAction.NAVIGATE, _t("Item")))
			if s.preview_is_log:
				bar.left.append(BHPrompt.new(BHAction.SCROLL_UP, _t("Older lines"), false, s.log_at_top))
				bar.left.append(BHPrompt.new(BHAction.SCROLL_DOWN, _t("Newer lines"), false, s.log_at_end))
			bar.left.append(BHPrompt.new(BHAction.CONFIRM, _t("Leave out") if _focused_included(s) else _t("Include")))
			return bar

		BHScreen.SENT:
			if not s.can_email:
				bar.left.append(BHPrompt.new(BHAction.BACK, _t("Back to game"), true))
				bar.left.append(BHPrompt.new(BHAction.CONFIRM, _t("Copy link")))
				return bar
			if s.typing:
				bar.left.append(BHPrompt.new(BHAction.BACK, _t("Done")))
			else:
				bar.left.append(BHPrompt.new(BHAction.BACK, _t("Back to game")))
				bar.left.append(BHPrompt.new(BHAction.MOVE, _t("Move")))
				if s.sent_focus == BHSentFocus.LINK:
					bar.left.append(BHPrompt.new(BHAction.CONFIRM, _t("Copy link")))
				else:
					bar.left.append(BHPrompt.new(BHAction.CONFIRM, _t("Write")))
					bar.left.append(BHPrompt.new(BHAction.ALT, _t("Copy link")))
			bar.right.append(BHPrompt.new(BHAction.SEND, _t("Email me a link"), true))
			return bar

	var send_label: String
	if not s.submission_error.is_empty():
		send_label = _t("Try again")
	elif s.report_type == BHReportType.SUGGESTION:
		send_label = _t("Send suggestion")
	else:
		send_label = _t("Send report")
	if not s.configured:
		bar.left.append(BHPrompt.new(BHAction.BACK, close))
		bar.right.append(BHPrompt.new(BHAction.SEND, send_label, false, true))
		return bar
	var sendable := can_send(s)
	if s.typing:
		bar.left.append(BHPrompt.new(BHAction.BACK, _t("Done")))
		if not s.pad_glyphs:
			bar.left.append(BHPrompt.new(BHAction.NEXT, _t("Next")))
			bar.left.append(BHPrompt.new(BHAction.PREV, _t("Previous")))
	else:
		if s.close_armed:
			bar.left.append(BHPrompt.new(BHAction.BACK, _t("Press again to discard"), true))
		else:
			bar.left.append(BHPrompt.new(BHAction.BACK, close))
		bar.left.append(BHPrompt.new(BHAction.MOVE, _t("Move")))
		if not s.focus.on_field():
			bar.left.append(BHPrompt.new(BHAction.CONFIRM, _t("Leave out") if _focused_included(s) else _t("Include")))
			bar.left.append(BHPrompt.new(BHAction.ALT, attachments))
		else:
			match s.focus.field():
				BHField.TYPE:
					bar.left.append(BHPrompt.new(BHAction.CHANGE_TYPE, _t("Bug or suggestion")))
				BHField.TERMS:
					bar.left.append(BHPrompt.new(BHAction.CONFIRM, _t("Withdraw") if s.terms_accepted else _t("Accept")))
					bar.left.append(BHPrompt.new(BHAction.ALT, _t("Read terms")))
				_:
					bar.left.append(BHPrompt.new(BHAction.CONFIRM, _t("Write")))
					if not s.attachment_included.is_empty():
						bar.left.append(BHPrompt.new(BHAction.ALT, attachments))
	bar.right.append(BHPrompt.new(BHAction.SEND, send_label, sendable, not sendable))
	return bar


static func description_tag(s: BHScreenState) -> BHTagText:
	var length := _character_count(s.description)
	var minimum := _minimum_length(s)
	if length < minimum:
		# An empty field is where everyone starts: it warns only once the player tried to send it.
		return BHTagText.new(_t("%s / %s min") % [_count(length), _count(minimum)], length > 0 or s.send_refused)
	return _limit_tag(_utf16_length(s.description), DESCRIPTION_LIMIT, _t("required"))


## Under the description, once the player tried to send it short of the minimum: how much is missing.
static func description_note(s: BHScreenState) -> String:
	var length := _character_count(s.description)
	var minimum := _minimum_length(s)
	if s.screen != BHScreen.COMPOSE or not s.send_refused or length >= minimum:
		return ""
	var message := TranslationServer.translate_plural("Write at least %s character (%s more).",
			"Write at least %s characters (%s more).", minimum)
	return String(message) % [_count(minimum), _count(minimum - length)]


## Under the terms, once the player tried to send without accepting them.
static func terms_note(s: BHScreenState) -> String:
	if s.screen != BHScreen.COMPOSE or not s.send_refused or not s.terms_required or s.terms_accepted:
		return ""
	return _t("Accept the terms to send.")


## Text the player wrote that closing the form would lose.
static func has_unsent_text(s: BHScreenState) -> bool:
	# A suggestion sends no steps, so they are not what closing loses.
	return not _is_blank(s.description) or (s.report_type == BHReportType.BUG and not _is_blank(s.steps))


static func steps_tag(s: BHScreenState) -> BHTagText:
	return _limit_tag(_utf16_length(s.steps), STEPS_LIMIT, _t("optional"))


static func email_tag(s: BHScreenState) -> BHTagText:
	return _limit_tag(_utf16_length(s.email), EMAIL_LIMIT, _t("optional"))


## The compose value of an attachment row.
static func included_value(included: bool) -> BHRowValue:
	# The row's checkbox shows it is included; only leaving something out is spelt out.
	return BHRowValue.new("", BHTone.ACCENT) if included else BHRowValue.new(_t("LEFT OUT"), BHTone.MUTED)


## The uploading value of an attachment row.
static func upload_value(included: bool, upload: BHUploadState) -> BHRowValue:
	if not included:
		return BHRowValue.new(_t("LEFT OUT"), BHTone.MUTED)
	match upload.status:
		BHUploadStatus.UPLOADING:
			var percent := clampi(floori(upload.progress * PERCENT), 0, UPLOAD_PERCENT_MAX)
			return BHRowValue.new(_t("%d%%") % percent, BHTone.ACCENT, upload.progress)
		BHUploadStatus.SENT:
			return BHRowValue.new(_t("SENT"), BHTone.OK)
		BHUploadStatus.FAILED:
			return BHRowValue.new(_t("FAILED"), BHTone.ERR)
	return BHRowValue.new(_t("QUEUED"), BHTone.MUTED)


## The last non-empty lines of a log, oldest first.
static func log_tail(text: String, max_lines := LOG_TAIL_LINES) -> PackedStringArray:
	var lines := PackedStringArray()
	for line in text.replace("\r\n", "\n").replace("\r", "\n").split("\n"):
		if not line.strip_edges().is_empty():
			lines.append(line)
	return lines.slice(maxi(0, lines.size() - max_lines))


static func log_line_tone(line: String) -> BHTone:
	if line.contains("Exception") or line.contains("Error") or line.contains("error"):
		return BHTone.ERR
	if line.contains("Warn") or line.contains("warning"):
		return BHTone.WARN
	return BHTone.MUTED


## The address shape BetaHub accepts as contact info (User::VIRTUAL_EMAIL_REGEXP): ASCII only,
## RFC 5322 atext in the local part, dotted domain labels, a top-level domain starting with a letter.
static func looks_like_email(email: String) -> bool:
	var trimmed := email.strip_edges()
	var at := trimmed.find("@")
	if _utf16_length(trimmed) > EMAIL_LIMIT or at < 0:
		return false
	var local := trimmed.substr(0, at)
	var domain := trimmed.substr(at + 1)
	if domain.contains("@") or not _is_email_local_part(local):
		return false
	var labels := domain.split(".")
	if labels.size() < MIN_DOMAIN_LABELS:
		return false
	for label in labels:
		if not _is_domain_label(label):
			return false
	# "xn--" punycode is a valid top-level domain.
	var tld: String = labels[labels.size() - 1]
	return tld.length() >= MIN_TLD_LENGTH and _is_ascii_alpha(tld.unicode_at(0))


## "0:10", "1:05": a clip frame's time from the start of the clip.
static func format_duration(seconds: int) -> String:
	var clamped := maxi(0, seconds)
	@warning_ignore("integer_division")
	return "%d:%02d" % [clamped / SECONDS_PER_MINUTE, clamped % SECONDS_PER_MINUTE]


static func _t(message: String) -> String:
	return String(TranslationServer.translate(message))


static func _is_blank(text: String) -> bool:
	return text.strip_edges().is_empty()


## Characters as BetaHub counts them (Ruby's String#length: code points), spaces around excluded.
## Godot strings hold code points, so an emoji is one, as on the server.
static func _character_count(text: String) -> int:
	return text.strip_edges().length()


## The length Unreal and Unity measure limits in: UTF-16 units, so an emoji counts twice.
static func _utf16_length(text: String) -> int:
	@warning_ignore("integer_division")
	return text.to_utf16_buffer().size() / 2


## "1,600": thousands grouped with commas, as the other engines show counts.
static func _count(value: int) -> String:
	var digits := str(absi(value))
	var insert := digits.length() - DIGITS_PER_GROUP
	while insert > 0:
		digits = digits.insert(insert, ",")
		insert -= DIGITS_PER_GROUP
	return "-" + digits if value < 0 else digits


## Required/optional, or a running count once a field nears its limit.
static func _limit_tag(length: int, limit: int, idle: String) -> BHTagText:
	if length >= ceili(limit * COUNT_FROM_SHARE_OF_LIMIT):
		return BHTagText.new(_t("%s / %s") % [_count(length), _count(limit)], length >= limit)
	return BHTagText.new(idle)


## BetaHub refuses a description shorter than the project's minimum for its type.
static func _minimum_length(s: BHScreenState) -> int:
	return s.suggestion_min_length if s.report_type == BHReportType.SUGGESTION else s.bug_min_length


static func _focused_included(s: BHScreenState) -> bool:
	var index := s.focus.attachment()
	return index >= 0 and index < s.attachment_included.size() and s.attachment_included[index]


static func _is_ascii_alpha(c: int) -> bool:
	return (c >= 0x41 and c <= 0x5A) or (c >= 0x61 and c <= 0x7A)


static func _is_ascii_alnum(c: int) -> bool:
	return _is_ascii_alpha(c) or (c >= 0x30 and c <= 0x39)


## Dot-separated runs of atext: no leading, trailing or doubled dot.
static func _is_email_local_part(local: String) -> bool:
	for atom in local.split("."):
		if atom.is_empty():
			return false
		for i in atom.length():
			var c := atom.unicode_at(i)
			if not _is_ascii_alnum(c) and not EMAIL_LOCAL_SYMBOLS.contains(atom[i]):
				return false
	return true


## Alphanumerics and inner hyphens.
static func _is_domain_label(label: String) -> bool:
	if label.is_empty() or not _is_ascii_alnum(label.unicode_at(0)) or not _is_ascii_alnum(label.unicode_at(label.length() - 1)):
		return false
	for i in label.length():
		if not _is_ascii_alnum(label.unicode_at(i)) and label[i] != "-":
			return false
	return true
