extends "bh_test.gd"
## The report's way to BetaHub, against a client the test answers by hand. A port of Unreal's
## BH_ReportSubmissionTest (BetaHub.Submission.*, BetaHub.Attachments.Set).

const BHSubmission := preload("res://addons/betahub/report/bh_report_submission.gd")
const BHAttachments := preload("res://addons/betahub/report/bh_attachments.gd")
const BHIssueClient := preload("res://addons/betahub/report/bh_issue_client.gd")
const FakeClient := preload("fake_issue_client.gd")
const BHModel := preload("res://addons/betahub/report/bh_report_model.gd")
const State := BHModel.BHSubmissionState
const Upload := BHModel.BHUploadStatus

const EMAIL_ADDRESS := "player@example.com"
const SAVED_VIDEO_PATH := "C:/saved/gameplay.mp4"
const FILES_DIR := "user://bh_submission_test"


class Harness:
	var submission := BHSubmission.new()
	var client := FakeClient.new()
	var states: Array[int] = []

	func _init() -> void:
		submission.state_changed.connect(func(s: BHSubmission) -> void: states.append(s.get_state()))

	func start(attachments: Array, options := BHSubmission.BHOptions.new()) -> void:
		submission.start(client, content(), attachments, options)

	func status(id: String) -> int:
		var u: BHModel.BHUploadState = submission.get_upload(id)
		return u.status if u != null else Upload.FAILED

	static func content() -> BHIssueClient.BHReportContent:
		var c := BHIssueClient.BHReportContent.new()
		c.description = "The sword vanishes."
		return c


func run_tests() -> void:
	DirAccess.make_dir_recursive_absolute(FILES_DIR)
	background_flow()
	wait_for_upload()
	email_before_publish()
	draft_failure()
	draft_failure_keeps_files()
	await publish_when_ready()
	sent_despite_publish_failure()
	upload_failure_still_publishes()
	publish_failure()
	inline_auto_publish()
	module_data()
	module_file_deleted_on_failure()
	let_go_while_collecting()
	recording_saved_after_draft()
	publish_only_while_awaiting()
	files_in_use()
	attachment_set()
	await released_when_done()


static func attachment(id: String, kind: BHAttachments.BHKind, path := "C:/file") -> BHAttachments.BHAttachment:
	var a := BHAttachments.BHAttachment.new(id, id, kind)
	a.file_path = path
	return a


static func two_attachments() -> Array:
	return [attachment(BHAttachments.SCREENSHOT, BHAttachments.BHKind.IMAGE), attachment(BHAttachments.GAME_LOG, BHAttachments.BHKind.LOG)]


## A real file the submission may take over, as the screenshot is.
static func write_owned_file(name: String) -> String:
	var path := ProjectSettings.globalize_path(FILES_DIR.path_join(name))
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("jpeg")
	f.close()
	return path


static func owned_screenshot(path: String) -> BHAttachments.BHAttachment:
	var a := attachment(BHAttachments.SCREENSHOT, BHAttachments.BHKind.IMAGE, path)
	a.remove_after_upload = true
	return a


func background_flow() -> void:
	test("BackgroundFlow")
	var h := Harness.new()
	h.start(two_attachments())
	check("creating the draft", h.submission.get_state(), State.CREATING_DRAFT)
	h.client.complete_draft()
	check("awaiting publish while uploads run", h.submission.get_state(), State.AWAITING_PUBLISH)
	check("issue id", h.submission.get_issue_id(), FakeClient.DRAFT_ID)
	check("issue url", h.submission.get_issue_url(), FakeClient.DRAFT_URL)
	check("one upload at a time", h.client.pending_uploads.size(), 1)
	check("first upload is the first attachment", h.client.pending_uploads[0].id, BHAttachments.SCREENSHOT)
	check("first is uploading", h.status(BHAttachments.SCREENSHOT), Upload.UPLOADING)
	check("second is queued", h.status(BHAttachments.GAME_LOG), Upload.QUEUED)
	h.client.pending_uploads[0].progress.call(0.5)
	check("mean progress", h.submission.get_upload_progress(), 0.25)
	h.submission.publish(false)
	check("publishing", h.submission.get_state(), State.PUBLISHING)
	check_false("publish waits for uploads", h.client.calls.has("publish"))
	h.client.complete_upload()
	h.client.complete_upload()
	check("both sent", h.status(BHAttachments.GAME_LOG), Upload.SENT)
	check_true("publish sent after uploads", h.client.calls.has("publish"))
	h.client.complete_publish()
	check("published", h.submission.get_state(), State.PUBLISHED)
	check("state sequence", h.states, [State.CREATING_DRAFT, State.AWAITING_PUBLISH, State.PUBLISHING, State.PUBLISHED])


func wait_for_upload() -> void:
	test("WaitForUpload")
	var h := Harness.new()
	var options := BHSubmission.BHOptions.new()
	options.wait_for_upload = true
	h.start(two_attachments(), options)
	h.client.complete_draft()
	check("uploading in front of the player", h.submission.get_state(), State.UPLOADING_MEDIA)
	h.client.complete_upload()
	h.client.complete_upload()
	check("then awaiting publish", h.submission.get_state(), State.AWAITING_PUBLISH)


func email_before_publish() -> void:
	test("EmailBeforePublish")
	var h := Harness.new()
	h.start([])
	check_false("no email before the draft", h.submission.can_set_reporter_email())
	h.client.complete_draft()
	check_true("email allowed", h.submission.can_set_reporter_email())
	var email_error := ["unset"]
	h.submission.reporter_email_done.connect(func(_s: BHSubmission, e: String) -> void: email_error[0] = e)
	h.submission.set_reporter_email(EMAIL_ADDRESS)
	h.submission.publish(true)
	check_true("email sent", h.client.calls.has("email:" + EMAIL_ADDRESS))
	check_false("publish waits for the email", h.client.calls.has("publish:email"))
	h.client.complete_email()
	check("email saved", email_error[0], "")
	check_true("saved flag", h.submission.is_email_saved())
	check_true("publish with email_my_report", h.client.calls.has("publish:email"))
	h.client.complete_publish()
	check("published", h.submission.get_state(), State.PUBLISHED)


func draft_failure() -> void:
	test("DraftFailure")
	var h := Harness.new()
	h.start(two_attachments())
	h.client.complete_draft("Project not found")
	check("failed", h.submission.get_state(), State.FAILED)
	check("error kept", h.submission.get_error(), "Project not found")
	check("nothing uploaded", h.client.pending_uploads.size(), 0)


func draft_failure_keeps_files() -> void:
	test("DraftFailureKeepsFiles")
	# A refused draft must leave the screenshot to the form, so the player's retry still sends it.
	var shot := write_owned_file("refused.jpg")
	var h := Harness.new()
	h.start([owned_screenshot(shot)])
	h.client.complete_draft("Description must be at least 50 characters long.")
	check_true("screenshot kept for the retry", FileAccess.file_exists(shot))
	DirAccess.remove_absolute(shot)

	# Once BetaHub has the draft, the submission owns the file and deletes it when done.
	var sent := write_owned_file("sent.jpg")
	var ok := Harness.new()
	ok.start([owned_screenshot(sent)])
	ok.client.complete_draft()
	ok.client.complete_upload()
	ok.submission.publish(false)
	ok.client.complete_publish()
	check_false("screenshot deleted after publishing", FileAccess.file_exists(sent))

	# The form went away before the draft came back: nobody will retry, so a refused draft
	# leaves nothing behind either.
	var abandoned := write_owned_file("abandoned.jpg")
	var gone := Harness.new()
	gone.start([owned_screenshot(abandoned)])
	gone.submission.publish_when_ready()
	gone.client.complete_draft("offline")
	check_false("abandoned screenshot deleted", FileAccess.file_exists(abandoned))


func publish_when_ready() -> void:
	test("PublishWhenReady")
	# The form closes while the draft is still on its way: the report must publish on its own.
	var h := Harness.new()
	h.start(two_attachments())
	check_true("kept alive while unfinished", h.submission.is_kept_alive())
	h.submission.publish_when_ready()
	check("still creating the draft", h.submission.get_state(), State.CREATING_DRAFT)
	h.client.complete_draft()
	h.client.complete_upload()
	h.client.complete_upload()
	check_true("published without an email", h.client.calls.has("publish"))
	h.client.complete_publish()
	check("published", h.submission.get_state(), State.PUBLISHED)
	await process_frame
	check_false("released when done", h.submission.is_kept_alive())

	# Already publishing (an email was sent): a second request changes nothing.
	var e := Harness.new()
	e.start([])
	e.client.complete_draft()
	e.submission.publish(true)
	e.submission.publish_when_ready()
	check("one publish", e.client.count_calls("publish"), 1)


func sent_despite_publish_failure() -> void:
	test("SentDespitePublishFailure")
	# A bug draft carries publish_after, so BetaHub publishes it even when our publish fails.
	var bug := Harness.new()
	bug.client.server_publishes = true
	bug.start([])
	bug.client.complete_draft()
	bug.submission.publish(false)
	bug.client.complete_publish("Unauthorized")
	check_true("bug: sent despite the failed publish", bug.submission.is_sent_despite_failure())

	var idea := Harness.new()
	idea.start([])
	idea.client.complete_draft()
	idea.submission.publish(false)
	idea.client.complete_publish("Unauthorized")
	check_false("no server-side publish: not sent", idea.submission.is_sent_despite_failure())

	var no_draft := Harness.new()
	no_draft.client.server_publishes = true
	no_draft.start([])
	no_draft.client.complete_draft("offline")
	check_false("no draft: not sent", no_draft.submission.is_sent_despite_failure())


func upload_failure_still_publishes() -> void:
	test("UploadFailureStillPublishes")
	var h := Harness.new()
	h.start(two_attachments())
	h.client.complete_draft()
	h.client.complete_upload("S3 returned HTTP 500")
	check("first failed", h.status(BHAttachments.SCREENSHOT), Upload.FAILED)
	check("next one starts", h.client.pending_uploads.size(), 1)
	h.client.complete_upload()
	h.submission.publish(false)
	h.client.complete_publish()
	check("report still published", h.submission.get_state(), State.PUBLISHED)


func publish_failure() -> void:
	test("PublishFailure")
	var h := Harness.new()
	h.start([])
	h.client.complete_draft()
	h.submission.publish(false)
	h.client.complete_publish("HTTP 500")
	check("failed", h.submission.get_state(), State.FAILED)


func inline_auto_publish() -> void:
	test("InlineAutoPublish")
	# A feature request: the screenshot travels with the draft, and it publishes on its own.
	var h := Harness.new()
	h.client.uploads = false
	h.client.email = false
	var options := BHSubmission.BHOptions.new()
	options.auto_publish = true
	h.start([attachment(BHAttachments.SCREENSHOT, BHAttachments.BHKind.IMAGE)], options)
	check("screenshot sent with the draft", h.client.inline_seen.size(), 1)
	check("queued until the draft lands", h.status(BHAttachments.SCREENSHOT), Upload.QUEUED)
	h.client.complete_draft()
	check("inline item sent", h.status(BHAttachments.SCREENSHOT), Upload.SENT)
	check("publishing by itself", h.submission.get_state(), State.PUBLISHING)
	check_false("no email for this client", h.submission.can_set_reporter_email())
	h.client.complete_publish()
	check("published", h.submission.get_state(), State.PUBLISHED)


func module_data() -> void:
	test("ModuleData")
	const PERFORMANCE_ROW := "hardware-performance"
	const NETWORK_ROW := "network-latency"
	var h := Harness.new()
	var with_game_field := Harness.content()
	with_game_field.custom_fields["level"] = "from the game"
	var pending_collect := [Callable()]
	var options := BHSubmission.BHOptions.new()
	options.collect = func(done: Callable) -> void: pending_collect[0] = done
	var performance := attachment(PERFORMANCE_ROW, BHAttachments.BHKind.FILE, "")
	var network := attachment(NETWORK_ROW, BHAttachments.BHKind.DATA, "")
	h.submission.start(h.client, with_game_field,
			[attachment(BHAttachments.SCREENSHOT, BHAttachments.BHKind.IMAGE), performance, network], options)
	check("preparing while the modules collect", h.submission.get_state(), State.PREPARING)
	check_false("no draft yet", h.client.calls.has("draft"))

	var collected := BHSubmission.BHContribution.new()
	collected.custom_fields = {"performance": "FPS: avg 60", "latency": "ping.betahub.io: 20ms", "level": "from a module"}
	collected.device_info = "PC: Test CPU, Test GPU, 16 GB RAM, Windows 11"
	var filled := performance.copy()
	filled.file_path = "C:/saved/performance.csv"
	collected.attachments = [filled]
	(pending_collect[0] as Callable).call(collected)

	check_true("draft after the modules", h.client.calls.has("draft"))
	var fields: Dictionary = h.client.content_seen.custom_fields
	check("module field", fields.get("performance", ""), "FPS: avg 60")
	check_true("a data row's field", fields.has("latency"))
	check("the game's own field wins", fields.get("level", ""), "from the game")
	check("the device goes with the draft", h.client.content_seen.device_info, collected.device_info)

	h.client.complete_draft()
	check("a data row is sent with the draft", h.status(NETWORK_ROW), Upload.SENT)
	h.client.complete_upload()
	check("the module's file is uploaded next",
			h.client.pending_uploads[0].file_path if h.client.pending_uploads.size() == 1 else "", "C:/saved/performance.csv")
	h.client.complete_upload()
	check_false("a data row is never uploaded", h.client.calls.has("upload:" + NETWORK_ROW))


func module_file_deleted_on_failure() -> void:
	test("ModuleFileDeletedOnFailure")
	const PERFORMANCE_ROW := "hardware-performance"
	var csv := write_owned_file("module.csv")
	var screenshot := write_owned_file("module-shot.jpg")
	var h := Harness.new()
	var options := BHSubmission.BHOptions.new()
	options.collect = func(done: Callable) -> void:
		var collected := BHSubmission.BHContribution.new()
		var row := attachment(PERFORMANCE_ROW, BHAttachments.BHKind.FILE, csv)
		row.remove_after_upload = true
		collected.attachments = [row]
		done.call(collected)
	h.start([owned_screenshot(screenshot), attachment(PERFORMANCE_ROW, BHAttachments.BHKind.FILE, "")], options)
	h.client.complete_draft("refused")
	check_false("the module's file goes with the failed report", FileAccess.file_exists(csv))
	check_true("the form's screenshot stays for Try again", FileAccess.file_exists(screenshot))
	DirAccess.remove_absolute(screenshot)


func let_go_while_collecting() -> void:
	test("LetGoWhileCollecting")
	# The form goes while the report waits for the modules' data, as a scene change can do.
	const NETWORK_ROW := "network-latency"
	var shot := write_owned_file("collecting.jpg")
	var pending_collect := [Callable()]
	var options := BHSubmission.BHOptions.new()
	options.collect = func(done: Callable) -> void: pending_collect[0] = done

	var h := Harness.new()
	h.start([owned_screenshot(shot), attachment(NETWORK_ROW, BHAttachments.BHKind.DATA, "")], options)
	check("waiting for the modules", h.submission.get_state(), State.PREPARING)
	check_true("its screenshot is in use while it waits", h.submission.is_using_file(shot))
	h.submission.publish_when_ready()
	(pending_collect[0] as Callable).call(BHSubmission.BHContribution.new())
	h.client.complete_draft()
	check("publishes on its own", h.submission.get_state(), State.PUBLISHING)
	h.client.complete_upload()
	if not check_true("publish sent", h.client.calls.has("publish")):
		return
	h.client.complete_publish()
	check("published", h.submission.get_state(), State.PUBLISHED)

	# Refused after the form let go: nobody will try again, so its files go.
	var refused_shot := write_owned_file("collecting-refused.jpg")
	var refused := Harness.new()
	refused.start([owned_screenshot(refused_shot)], options)
	refused.submission.publish_when_ready()
	(pending_collect[0] as Callable).call(BHSubmission.BHContribution.new())
	refused.client.complete_draft("refused")
	check_false("the screenshot of a report let go is deleted", FileAccess.file_exists(refused_shot))


func recording_saved_after_draft() -> void:
	test("RecordingSavedAfterDraft")
	var h := Harness.new()
	var save_calls := [0]
	var options := BHSubmission.BHOptions.new()
	options.save_recording = func() -> String:
		save_calls[0] += 1
		return SAVED_VIDEO_PATH
	h.start([attachment(BHAttachments.RECORDING, BHAttachments.BHKind.CLIP, "")], options)
	check("not saved before the draft", save_calls[0], 0)
	h.client.complete_draft()
	check("saved once after the draft", save_calls[0], 1)
	check("uploads the saved file", h.client.pending_uploads[0].file_path, SAVED_VIDEO_PATH)

	# And when saving fails the item fails, but the report goes on.
	var h2 := Harness.new()
	var failing := BHSubmission.BHOptions.new()
	failing.save_recording = func() -> String: return ""
	h2.start([attachment(BHAttachments.RECORDING, BHAttachments.BHKind.CLIP, ""),
			attachment(BHAttachments.GAME_LOG, BHAttachments.BHKind.LOG)], failing)
	h2.client.complete_draft()
	check("recording failed", h2.status(BHAttachments.RECORDING), Upload.FAILED)
	check("log still uploads", h2.client.pending_uploads.size(), 1)


func publish_only_while_awaiting() -> void:
	test("PublishOnlyWhileAwaiting")
	var h := Harness.new()
	h.submission.publish(false)
	check("still preparing", h.submission.get_state(), State.PREPARING)
	check("nothing sent", h.client.calls.size(), 0)


func files_in_use() -> void:
	test("FilesInUse")
	# The screenshot service asks before it deletes an earlier screenshot.
	const SHOT := "C:/Saved/BH_Screenshot_a.jpg"
	var h := Harness.new()
	check_false("nothing before it starts", h.submission.is_using_file(SHOT))
	h.start([attachment(BHAttachments.SCREENSHOT, BHAttachments.BHKind.IMAGE, SHOT)])
	check_true("while the draft is created", h.submission.is_using_file(SHOT))
	check_false("only its own files", h.submission.is_using_file("C:/Saved/BH_Screenshot_b.jpg"))
	h.client.complete_draft()
	check_true("while it uploads", h.submission.is_using_file(SHOT))
	h.client.complete_upload()
	h.submission.publish(false)
	h.client.complete_publish()
	check_false("not once finished", h.submission.is_using_file(SHOT))


func attachment_set() -> void:
	test("Attachments.Set")
	var set := BHAttachments.BHAttachmentSet.new()
	var shot := attachment(BHAttachments.SCREENSHOT, BHAttachments.BHKind.IMAGE)
	var log := attachment(BHAttachments.GAME_LOG, BHAttachments.BHKind.LOG)
	log.included_by_default = false
	set.add(shot)
	set.add(log)
	var duplicate := shot.copy()
	duplicate.file_path = "C:/other"
	set.add(duplicate)
	check("first id wins", set.size(), 2)
	check("kept the first", set.find(BHAttachments.SCREENSHOT).file_path, "C:/file")
	check_true("included by default", set.is_included(BHAttachments.SCREENSHOT))
	check_false("left out by default", set.is_included(BHAttachments.GAME_LOG))
	set.toggle(BHAttachments.GAME_LOG)
	set.toggle(BHAttachments.SCREENSHOT)
	check("one included", set.included_count(), 1)
	check("included in order", set.included()[0].id, BHAttachments.GAME_LOG)
	check("bytes", BHAttachments.format_file_size(12), "12 B")
	check("kilobytes", BHAttachments.format_file_size(340 * 1024 + 300), "340 KB")
	check("megabytes", BHAttachments.format_file_size(1258291), "1.2 MB")


func released_when_done() -> void:
	test("ReleasedWhenDone")
	# Kept alive by the addon while on its way, and nothing holds it once it is done.
	var client := FakeClient.new()
	var submission := BHSubmission.new()
	var ref: WeakRef = weakref(submission)
	submission.start(client, Harness.content(), two_attachments())
	submission = null
	check_true("alive while on its way", ref.get_ref() != null)
	client.complete_draft()
	client.complete_upload()
	client.complete_upload()
	(ref.get_ref() as BHSubmission).publish(false)
	client.complete_publish()
	await process_frame
	check_true("freed once published", ref.get_ref() == null)
