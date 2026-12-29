extends RefCounted
## Talks to BetaHub for one report. Every callback runs on the main thread; an empty error string
## means success. The submission (bh_report_submission.gd) owns the workflow; this only performs
## the requests, which is what lets tests replace it. A port of Unreal's IBH_IssueClient.


## What the player wrote.
class BHReportContent:
	var description := ""
	var steps_to_reproduce := ""
	var release_label := ""
	## Sent with a bug report; a suggestion takes none. Field key -> value.
	var custom_fields := {}
	## The machine in words, which BetaHub turns into the report's device. Bug reports only.
	var device_info := ""

	func copy() -> BHReportContent:
		var c := BHReportContent.new()
		c.description = description
		c.steps_to_reproduce = steps_to_reproduce
		c.release_label = release_label
		c.custom_fields = custom_fields.duplicate()
		c.device_info = device_info
		return c


## Outcome of creating the draft: an issue on BetaHub, or an error.
class BHDraftResult:
	## Number shown to the player, e.g. "4821".
	var issue_id := ""
	## Link to the report on BetaHub.
	var issue_url := ""
	## Empty on success.
	var error := ""

	func _init(p_issue_id := "", p_issue_url := "", p_error := "") -> void:
		issue_id = p_issue_id
		issue_url = p_issue_url
		error = p_error


## Create the draft; on_done(BHDraftResult). Clients that cannot upload separately (feature
## requests) send inline_attachments with it.
func create_draft(_content: BHReportContent, _inline_attachments: Array, _on_done: Callable) -> void:
	assert(false, "BetaHub: an issue client must implement create_draft")


## False when attachments can only travel with the draft.
func supports_uploads() -> bool:
	assert(false, "BetaHub: an issue client must implement supports_uploads")
	return false


## False when the report type cannot carry a reporter email.
func supports_reporter_email() -> bool:
	assert(false, "BetaHub: an issue client must implement supports_reporter_email")
	return false


## True when BetaHub publishes the draft by itself later (the bug draft's publish_after safety
## net), so a report whose own publish failed is still sent.
func server_publishes_draft() -> bool:
	return false


## on_progress(progress_0_to_1), on_done(error).
func upload(_attachment: RefCounted, _on_progress: Callable, _on_done: Callable) -> void:
	assert(false, "BetaHub: an issue client that supports uploads must implement upload")


## on_done(error).
func set_reporter_email(_email: String, _on_done: Callable) -> void:
	assert(false, "BetaHub: an issue client that supports email must implement set_reporter_email")


## on_done(error).
func publish(_email_my_report: bool, _on_done: Callable) -> void:
	assert(false, "BetaHub: an issue client must implement publish")
