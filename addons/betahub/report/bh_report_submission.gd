extends RefCounted
## One report on its way to BetaHub: draft, attachment uploads, optional reporter email, publish.
## Exposes its state for any UI and outlives the form that started it, so an upload can finish
## in the background. A port of Unreal's UBH_ReportSubmission.
##
## Attachment upload failures do not fail the report; a failed draft or publish does.

const BHModel := preload("bh_report_model.gd")
const BHAttachments := preload("bh_attachments.gd")
const BHIssueClient := preload("bh_issue_client.gd")
const BHState := BHModel.BHSubmissionState
const BHUploadStatus := BHModel.BHUploadStatus
const UNKNOWN_ERROR := "Unknown error"

signal state_changed(submission: RefCounted)
signal attachment_upload_changed(submission: RefCounted, attachment_id: String)
signal reporter_email_done(submission: RefCounted, error: String)


class BHOptions:
	## Show the upload to the player (UPLOADING_MEDIA) instead of going straight to AWAITING_PUBLISH.
	var wait_for_upload := false
	## Publish as soon as the attachments are done, without waiting for publish().
	var auto_publish := false
	## Called once the draft exists, for an included recording that has no file yet. Returns
	## the saved file, or "" when saving failed. () -> String
	var save_recording := Callable()
	## Called before the draft, for the data the report modules add at send time:
	## collect(done: Callable), done(BHContribution). The report stays PREPARING until then.
	var collect := Callable()


## What the report modules collected at send time.
class BHContribution:
	## Field key -> value; the report's own fields win.
	var custom_fields := {}
	var device_info := ""
	## Rows the modules filled in (their files), by id.
	var attachments: Array = []


## Reports on their way: nothing else need hold on to one, its form may close. Unreal's AddToRoot.
static var _live: Array = []

var _client: BHIssueClient
var _options := BHOptions.new()
var _pending_uploads: Array = []
var _upload_order := PackedStringArray()
var _uploads := {}
## Rows that travel as custom fields: sent with the draft.
var _data_rows := PackedStringArray()
## Deleted when the report is finished. Files the caller passed in join only once the draft
## exists: a refused draft leaves them with the caller, for a retry.
var _owned_files := PackedStringArray()
var _owned_once_drafted := PackedStringArray()
## Every file the attachments are sent from.
var _attachment_files := PackedStringArray()
var _next_upload := 0
var _state := BHState.PREPARING
var _issue_id := ""
var _issue_url := ""
var _error := ""
var _started := false
var _publish_requested := false
## The form let go of the report: no retry will use its files.
var _let_go := false
var _publish_dispatched := false
var _email_my_report := false
var _email_in_flight := false
var _email_saved := false


## Begin. Only valid once, while PREPARING. Attachments are sent in the given order.
func start(client: BHIssueClient, content: BHIssueClient.BHReportContent, attachments: Array, options := BHOptions.new()) -> void:
	if _started or _state != BHState.PREPARING:
		push_warning("BetaHub: a submission cannot be started in state %s. Create a new submission instead." % _state_name(_state))
		return
	_started = true
	_client = client
	_options = options
	_publish_requested = options.auto_publish
	_live.append(self)
	# In use from now on, while the modules collect too: nothing may delete them.
	for a in attachments:
		if a.file_path != "" and not _attachment_files.has(a.file_path):
			_attachment_files.append(a.file_path)
	if not options.collect.is_valid():
		_create_draft(content, attachments)
		return
	options.collect.call(_on_collected.bind(content, attachments))


func _on_collected(collected: BHContribution, content: BHIssueClient.BHReportContent, attachments: Array) -> void:
	if is_finished():
		return
	var completed := content.copy()
	var filled := attachments.duplicate()
	add_collected(collected, completed, filled)
	var made_for_it := PackedStringArray()
	for row in collected.attachments:
		if row.remove_after_upload and row.file_path != "":
			made_for_it.append(row.file_path)
	_create_draft(completed, filled, made_for_it)


## Adds what the modules collected: their fields under the report's own, their files in their
## rows, the device.
static func add_collected(collected: BHContribution, content: BHIssueClient.BHReportContent, attachments: Array) -> void:
	for key in collected.custom_fields:
		if not content.custom_fields.has(key):
			content.custom_fields[key] = collected.custom_fields[key]
	if content.device_info == "":
		content.device_info = collected.device_info
	for i in attachments.size():
		for row in collected.attachments:
			if row.id == attachments[i].id:
				attachments[i] = row
				break


func _create_draft(content: BHIssueClient.BHReportContent, attachments: Array, made_for_it := PackedStringArray()) -> void:
	var inline: Array = []
	for a in attachments:
		_uploads[a.id] = BHModel.BHUploadState.new()
		_upload_order.append(a.id)
		if a.kind == BHAttachments.BHKind.DATA:
			_data_rows.append(a.id)
			continue
		if a.file_path != "" and not _attachment_files.has(a.file_path):
			_attachment_files.append(a.file_path)
		if a.remove_after_upload and a.file_path != "":
			# A module's file, or any once the form let go, has nobody else to delete it, even after a refused draft.
			if _let_go or made_for_it.has(a.file_path):
				_owned_files.append(a.file_path)
			else:
				_owned_once_drafted.append(a.file_path)
		if _client.supports_uploads():
			_pending_uploads.append(a)
		else:
			inline.append(a)
	_set_state(BHState.CREATING_DRAFT)
	_client.create_draft(content, inline, _on_draft_done)


func _on_draft_done(result: BHIssueClient.BHDraftResult) -> void:
	if is_finished():
		return
	if result.error != "":
		fail(result.error)
		return
	_issue_id = result.issue_id
	_issue_url = result.issue_url
	_owned_files.append_array(_owned_once_drafted)
	_owned_once_drafted.clear()

	# Items that travelled with the draft are done now.
	for id in _upload_order:
		if not _client.supports_uploads() or _data_rows.has(id):
			_set_upload(id, BHUploadStatus.SENT, 1.0)

	# The recording is saved only now that the draft exists: saving is pointless if the report
	# never gets created.
	for index in range(_pending_uploads.size() - 1, -1, -1):
		var a: BHAttachments.BHAttachment = _pending_uploads[index]
		if a.kind != BHAttachments.BHKind.CLIP or a.file_path != "":
			continue
		var saved: String = _options.save_recording.call() if _options.save_recording.is_valid() else ""
		if saved == "":
			push_warning("BetaHub: the gameplay recording could not be saved; the report is sent without it.")
			_set_upload(a.id, BHUploadStatus.FAILED, 0.0)
			_pending_uploads.remove_at(index)
			continue
		var with_file := a.copy()
		with_file.file_path = saved
		_pending_uploads[index] = with_file
		_owned_files.append(saved)

	if _publish_requested:
		_set_state(BHState.PUBLISHING)
	elif _options.wait_for_upload and not is_media_upload_complete():
		_set_state(BHState.UPLOADING_MEDIA)
	else:
		_set_state(BHState.AWAITING_PUBLISH)
	_upload_next()


func _upload_next() -> void:
	if is_finished():
		return
	if _next_upload >= _pending_uploads.size():
		_on_media_complete()
		return
	var a: BHAttachments.BHAttachment = _pending_uploads[_next_upload]
	_next_upload += 1
	_set_upload(a.id, BHUploadStatus.UPLOADING, 0.0)
	_client.upload(a, _on_upload_progress.bind(a.id), _on_upload_done.bind(a.id))


func _on_upload_progress(progress: float, id: String) -> void:
	if not is_finished():
		_set_upload(id, BHUploadStatus.UPLOADING, clampf(progress, 0.0, 1.0))


func _on_upload_done(upload_error: String, id: String) -> void:
	if is_finished():
		return
	if upload_error == "":
		_set_upload(id, BHUploadStatus.SENT, 1.0)
	else:
		push_warning("BetaHub: attachment '%s' could not be uploaded: %s" % [id, upload_error])
		_set_upload(id, BHUploadStatus.FAILED, 0.0)
	_upload_next()


func _on_media_complete() -> void:
	if _state == BHState.UPLOADING_MEDIA:
		_set_state(BHState.PUBLISHING if _publish_requested else BHState.AWAITING_PUBLISH)
	_try_dispatch_publish()


## Attach the reporter's email. Valid once the draft exists and before the report is finished.
func set_reporter_email(email: String) -> void:
	if not can_set_reporter_email():
		push_warning("BetaHub: the reporter email cannot be set in state %s." % _state_name(_state))
		return
	if email == "":
		push_warning("BetaHub: the reporter email is empty and was ignored.")
		return
	_email_in_flight = true
	_client.set_reporter_email(email, _on_email_done)


func _on_email_done(email_error: String) -> void:
	_email_in_flight = false
	if email_error == "":
		_email_saved = true
	else:
		push_warning("BetaHub: the reporter email could not be saved: %s" % email_error)
	reporter_email_done.emit(self, email_error)
	_try_dispatch_publish()


func can_set_reporter_email() -> bool:
	return _client != null and _client.supports_reporter_email() and _issue_id != "" and not is_finished() \
			and not _publish_dispatched and not _email_in_flight and not _email_saved


## Request publication. Valid while UPLOADING_MEDIA or AWAITING_PUBLISH; waits for uploads and email.
func publish(email_my_report: bool) -> void:
	if _state != BHState.AWAITING_PUBLISH and _state != BHState.UPLOADING_MEDIA:
		push_warning("BetaHub: publish() ignored in state %s. It is only valid while the report awaits publishing." % _state_name(_state))
		return
	_publish_requested = true
	_email_my_report = email_my_report
	_set_state(BHState.PUBLISHING)
	_try_dispatch_publish()


func _try_dispatch_publish() -> void:
	if _state != BHState.PUBLISHING or not _publish_requested or _publish_dispatched \
			or _email_in_flight or not is_media_upload_complete():
		return
	_publish_dispatched = true
	# Ask for the "it's fixed" email only when an address actually reached BetaHub.
	_client.publish(_email_my_report and _email_saved, _on_publish_done)


func _on_publish_done(publish_error: String) -> void:
	if is_finished():
		return
	if publish_error == "":
		_finish(BHState.PUBLISHED)
	else:
		fail(publish_error)


## Mark the report failed, e.g. when it cannot even start.
func fail(error: String) -> void:
	if _state == BHState.FAILED:
		return
	_error = error if error != "" else UNKNOWN_ERROR
	push_error("BetaHub: bug report submission failed: %s" % _error)
	_finish(BHState.FAILED)


func _finish(final_state: BHState) -> void:
	_set_state(final_state)
	_delete_owned_files()
	# Let go once the callbacks that finished it have returned: freed now, it would be freed
	# while its own methods still run.
	_live.erase.call_deferred(self)


func _notification(what: int) -> void:
	# Freed unfinished (the game is exiting): nothing will upload these any more.
	if what == NOTIFICATION_PREDELETE and _state != BHState.PUBLISHED and _state != BHState.FAILED:
		for path in _owned_files:
			if FileAccess.file_exists(path):
				DirAccess.remove_absolute(path)


## Publish without an email as soon as the report allows it: now while it awaits publishing, or
## right after the draft when it is still on its way. For a form that goes away before the player
## finished with it; the report then also takes over the files it was given.
func publish_when_ready() -> void:
	match _state:
		BHState.PREPARING, BHState.CREATING_DRAFT:
			# Not started: nothing to publish.
			if _state == BHState.PREPARING and not _started:
				return
			# _on_draft_done goes straight to PUBLISHING. The caller is letting go, so nobody will
			# retry with these files: they are the report's to delete however the draft ends.
			_publish_requested = true
			_email_my_report = false
			_let_go = true
			_owned_files.append_array(_owned_once_drafted)
			_owned_once_drafted.clear()
		BHState.UPLOADING_MEDIA, BHState.AWAITING_PUBLISH:
			publish(false)


## Failed after BetaHub had the draft, which BetaHub then publishes by itself.
func is_sent_despite_failure() -> bool:
	return _state == BHState.FAILED and _issue_id != "" and _client != null and _client.server_publishes_draft()


## Whether the report, still on its way, sends the file at path.
func is_using_file(path: String) -> bool:
	return not is_finished() and _attachment_files.has(path)


func get_state() -> BHState:
	return _state


func get_issue_id() -> String:
	return _issue_id


func get_issue_url() -> String:
	return _issue_url


func get_error() -> String:
	return _error


func is_finished() -> bool:
	return _state == BHState.PUBLISHED or _state == BHState.FAILED


func is_email_saved() -> bool:
	return _email_saved


func is_email_in_flight() -> bool:
	return _email_in_flight


## The game is exiting: lets go of the reports still on their way. A static outlives the scene
## tree, and Godot crashes when it frees their callbacks while it tears the scripts down.
static func release_all() -> void:
	_live.clear()


## Whether the report is held alive by the addon until it is done.
func is_kept_alive() -> bool:
	return _live.has(self)


func is_media_upload_complete() -> bool:
	for id in _uploads:
		var u: BHModel.BHUploadState = _uploads[id]
		if u.status == BHUploadStatus.QUEUED or u.status == BHUploadStatus.UPLOADING:
			return false
	return true


## Mean progress of the attachments sent separately, 0..1.
func get_upload_progress() -> float:
	if _uploads.is_empty():
		return 1.0 if is_media_upload_complete() else 0.0
	var total := 0.0
	for id in _uploads:
		total += (_uploads[id] as BHModel.BHUploadState).progress
	return total / _uploads.size()


## The upload of one attachment, or null when the report does not send it.
func get_upload(attachment_id: String) -> BHModel.BHUploadState:
	return _uploads.get(attachment_id)


func _set_upload(id: String, status: BHUploadStatus, progress: float) -> void:
	if not _uploads.has(id):
		_uploads[id] = BHModel.BHUploadState.new()
	var u: BHModel.BHUploadState = _uploads[id]
	u.status = status
	u.progress = progress
	attachment_upload_changed.emit(self, id)


func _set_state(new_state: BHState) -> void:
	if _state == new_state:
		return
	_state = new_state
	state_changed.emit(self)


func _delete_owned_files() -> void:
	for path in _owned_files:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	_owned_files.clear()


static func _state_name(state: BHState) -> String:
	return str(BHState.find_key(state))
