extends "res://addons/betahub/report/bh_issue_client.gd"
## A client whose requests stay pending until the test completes them (Unreal's FFakeIssueClient).

const DRAFT_ID := "4821"
const DRAFT_URL := "https://app.betahub.io/projects/pr-1/issues/g-4821"


class PendingUpload:
	var id: String
	var file_path: String
	var progress: Callable
	var done: Callable


var uploads := true
var email := true
var server_publishes := false
var calls := PackedStringArray()
## Another record of the calls, which a test can share between clients (one BetaHub).
var record: Array = []
var inline_seen: Array = []
var content_seen: BHReportContent
var pending_draft := Callable()
var pending_uploads: Array[PendingUpload] = []
var pending_email := Callable()
var pending_publish := Callable()


func create_draft(content: BHReportContent, inline_attachments: Array, on_done: Callable) -> void:
	_call("draft")
	inline_seen = inline_attachments
	content_seen = content
	pending_draft = on_done


func supports_uploads() -> bool:
	return uploads


func supports_reporter_email() -> bool:
	return email


func server_publishes_draft() -> bool:
	return server_publishes


func upload(attachment: RefCounted, on_progress: Callable, on_done: Callable) -> void:
	_call("upload:" + attachment.id)
	var p := PendingUpload.new()
	p.id = attachment.id
	p.file_path = attachment.file_path
	p.progress = on_progress
	p.done = on_done
	pending_uploads.append(p)


func set_reporter_email(address: String, on_done: Callable) -> void:
	_call("email:" + address)
	pending_email = on_done


func publish(email_my_report: bool, on_done: Callable) -> void:
	_call("publish:email" if email_my_report else "publish")
	pending_publish = on_done


func _call(what: String) -> void:
	calls.append(what)
	record.append(what)


func complete_draft(error := "") -> void:
	var result := BHDraftResult.new("", "", error) if error != "" else BHDraftResult.new(DRAFT_ID, DRAFT_URL)
	var done := pending_draft
	pending_draft = Callable()
	done.call(result)


## Finish the oldest pending upload.
func complete_upload(error := "") -> void:
	var u: PendingUpload = pending_uploads.pop_front()
	u.done.call(error)


func complete_email(error := "") -> void:
	var done := pending_email
	pending_email = Callable()
	done.call(error)


func complete_publish(error := "") -> void:
	var done := pending_publish
	pending_publish = Callable()
	done.call(error)


func count_calls(prefix: String) -> int:
	var n := 0
	for c in calls:
		if c.begins_with(prefix):
			n += 1
	return n
