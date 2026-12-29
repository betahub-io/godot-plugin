extends "bh_test.gd"
## The HTTP issue clients against a transport the test answers: what they ask BetaHub and S3, and
## what they make of the answers. Nothing leaves the machine.

const BHHttp := preload("res://addons/betahub/report/bh_http.gd")
const HttpClient := preload("res://addons/betahub/report/bh_http_issue_client.gd")
const BHIssueClient := preload("res://addons/betahub/report/bh_issue_client.gd")
const BHAttachments := preload("res://addons/betahub/report/bh_attachments.gd")

const ENDPOINT := "https://app.betahub.io"
const PROJECT := "pr-1"
const TOKEN := "tkn-form"
const UPDATE_TOKEN := "tkn-update"
const S3_URL := "https://bucket.s3.amazonaws.com/upload?sig=1"


## Records every request; answers them in order with the responses the test queued, at once, or
## when the test says (later = true), as a real network does after send() has returned.
class FakeTransport extends BHHttp.BHTransport:
	var requests: Array[Dictionary] = []
	var answers: Array = []
	var later := false
	var waiting: Array[Callable] = []

	func answer(code: int, body: Variant = {}) -> void:
		var text: String = body if body is String else JSON.stringify(body)
		answers.append(BHHttp.BHResponse.new(true, code, text.to_utf8_buffer()))

	func unreachable() -> void:
		answers.append(BHHttp.BHResponse.new())

	func send(method: HTTPClient.Method, url: String, headers: PackedStringArray, body: PackedByteArray,
			_timeout_seconds: float, on_done: Callable) -> void:
		requests.append({"method": method, "url": url, "headers": headers, "body": body})
		if later:
			waiting.append(on_done.bind(answers.pop_front()))
		else:
			on_done.call(answers.pop_front())

	## Answers the requests waiting, and those their answers start, until none is left.
	func answer_waiting() -> void:
		while not waiting.is_empty():
			(waiting.pop_front() as Callable).call()

	func header(index: int, header_name: String) -> String:
		for h: String in requests[index]["headers"]:
			if h.begins_with(header_name + ": "):
				return h.trim_prefix(header_name + ": ")
		return "<none>"

	func body_text(index: int) -> String:
		return (requests[index]["body"] as PackedByteArray).get_string_from_utf8()


func run_tests() -> void:
	publish_body()
	draft_request()
	draft_errors()
	upload_through_s3()
	upload_failures()
	log_text_uploads_as_a_file()
	email_and_publish()
	feature_request()
	custom_fields()
	numeric_ids()
	upload_answered_later()


static func target() -> HttpClient.BHApiTarget:
	var t := HttpClient.BHApiTarget.new()
	t.endpoint = ENDPOINT
	t.project_id = PROJECT
	t.project_token = TOKEN
	return t


func drafted_bug(transport: FakeTransport) -> HttpClient.BHBugClient:
	var client := HttpClient.BHBugClient.new(target(), true, transport)
	transport.answer(201, {"id": "4821", "token": UPDATE_TOKEN, "url": "https://app.betahub.io/projects/pr-1/issues/g-4821"})
	client.create_draft(BHIssueClient.BHReportContent.new(), [], func(_r: BHIssueClient.BHDraftResult) -> void: pass)
	return client


func publish_body() -> void:
	test("PublishBody")
	var body := HttpClient.BHBugClient.publish_body
	check("asked, no email given: as before", body.call(false, true), "{\"email_my_report\": false}")
	check("asked, email given", body.call(true, true), "{\"email_my_report\": true}")
	check("not asked: nothing about email", body.call(false, false), "{}")
	check("not asked, but an address the game set itself", body.call(true, false), "{\"email_my_report\": true}")


func draft_request() -> void:
	test("DraftRequest")
	var transport := FakeTransport.new()
	var client := HttpClient.BHBugClient.new(target(), true, transport)
	var content := BHIssueClient.BHReportContent.new()
	content.description = "The sword vanishes."
	content.steps_to_reproduce = "1. Drop it"
	content.release_label = "1.2.0"
	content.device_info = "PC: Test CPU"
	content.custom_fields = {"level": "bridge", "modes": ["coop", "solo"]}
	transport.answer(201, {"id": "4821", "token": UPDATE_TOKEN, "url": "https://app.betahub.io/projects/pr-1/issues/g-4821"})
	var results: Array = []
	client.create_draft(content, [], func(r: BHIssueClient.BHDraftResult) -> void: results.append(r))
	check("posted to the project's issues", transport.requests[0]["url"], ENDPOINT + "/projects/pr-1/issues.json")
	check("as a form user", transport.header(0, "Authorization"), "FormUser " + TOKEN)
	check("for the project", transport.header(0, "BetaHub-Project-ID"), PROJECT)
	check_true("a multipart form", transport.header(0, "Content-Type").begins_with("multipart/form-data; boundary="))
	var body := transport.body_text(0)
	for field in [["issue[description]", "The sword vanishes."], ["issue[unformatted_steps_to_reproduce]", "1. Drop it"],
			["draft", "true"], ["publish_after", "10m"], ["issue[release_label]", "1.2.0"],
			["issue[custom][level]", "bridge"], ["issue[custom][modes][]", "coop"], ["issue[custom][modes][]", "solo"],
			["issue[extras][device_info][value]", "PC: Test CPU"], ["issue[extras][device_info][validation_mode]", "background"]]:
		check_true("field %s = %s" % field, body.contains("name=\"%s\"\r\n\r\n%s\r\n" % field))
	check_true("the form ends", body.ends_with("--\r\n"))
	var r: BHIssueClient.BHDraftResult = results[0]
	check("issue id", r.issue_id, "4821")
	check("issue url", r.issue_url, "https://app.betahub.io/projects/pr-1/issues/g-4821")
	check("no error", r.error, "")
	check("later requests use the issue key", client.issue_path(), ENDPOINT + "/projects/pr-1/issues/g-4821")


func draft_errors() -> void:
	test("DraftErrors")
	var errors := func(answer: Callable) -> String:
		var transport := FakeTransport.new()
		answer.call(transport)
		var client := HttpClient.BHBugClient.new(target(), true, transport)
		var out := [""]
		client.create_draft(BHIssueClient.BHReportContent.new(), [], func(r: BHIssueClient.BHDraftResult) -> void: out[0] = r.error)
		return out[0]
	check("offline", errors.call(func(t: FakeTransport) -> void: t.unreachable()), HttpClient.UNREACHABLE)
	check("BetaHub's own words", errors.call(func(t: FakeTransport) -> void:
			t.answer(422, {"error": "Description must be at least 50 characters long."})),
			"Description must be at least 50 characters long.")
	check("a bare status", errors.call(func(t: FakeTransport) -> void: t.answer(500, "<html>")), "BetaHub returned HTTP 500.")
	check("a reply without the report", errors.call(func(t: FakeTransport) -> void: t.answer(201, {"id": "1"})),
			"BetaHub's reply did not identify the new report.")


func upload_through_s3() -> void:
	test("UploadThroughS3")
	var transport := FakeTransport.new()
	var client := drafted_bug(transport)
	var shot := ProjectSettings.globalize_path("user://bh_http_test_shot.jpg")
	var f := FileAccess.open(shot, FileAccess.WRITE)
	f.store_string("jpeg")
	f.close()
	var a := BHAttachments.BHAttachment.new(BHAttachments.SCREENSHOT, "Screenshot", BHAttachments.BHKind.IMAGE)
	a.file_path = shot
	transport.answer(200, {"blob_signed_id": "blob-1", "direct_upload": {"url": S3_URL, "headers": {"Content-MD5": "abc", "Content-Type": "image/jpeg"}}})
	transport.answer(200, "")
	transport.answer(200, {})
	var progress: Array[float] = []
	var done := ["unset"]
	client.upload(a, func(p: float) -> void: progress.append(p), func(e: String) -> void: done[0] = e)
	check("asks BetaHub for a presigned URL", transport.requests[1]["url"], ENDPOINT + "/projects/pr-1/issues/g-4821/screenshots/presigned_upload")
	check("with the draft's token", transport.header(1, "Authorization"), "Bearer " + UPDATE_TOKEN)
	var ask: Dictionary = JSON.parse_string(transport.body_text(1))
	check("the file's name", ask["filename"], "bh_http_test_shot.jpg")
	check("its size", ask["byte_size"], 4)
	check("its MD5, base64", ask["checksum"], HttpClient.BHS3Upload.checksum("jpeg".to_utf8_buffer()))
	check("MD5 of 'jpeg', base64, as Python's hashlib gives it", ask["checksum"], "q088y6dIV8Xyug1bfb9l4Q==")
	check("its type", ask["content_type"], "image/jpeg")
	check("puts the file to S3", transport.requests[2]["url"], S3_URL)
	check("as PUT", transport.requests[2]["method"], HTTPClient.METHOD_PUT)
	check("with S3's headers", transport.header(2, "Content-MD5"), "abc")
	check("the bytes", transport.body_text(2), "jpeg")
	check("then confirms", transport.requests[3]["url"], ENDPOINT + "/projects/pr-1/issues/g-4821/screenshots/confirm_upload")
	check("the blob", JSON.parse_string(transport.body_text(3)), {"blob_signed_id": "blob-1"})
	check("done", done[0], "")
	check("progress reaches the end", progress[-1] if not progress.is_empty() else -1.0, 1.0)
	DirAccess.remove_absolute(shot)


func upload_failures() -> void:
	test("UploadFailures")
	var a := BHAttachments.BHAttachment.new("perf", "Performance", BHAttachments.BHKind.FILE)
	a.text_content = "fps,60"
	var cases := [
		["presigned refused", func(t: FakeTransport) -> void: t.answer(403, "no"), "Failed to get presigned URL: HTTP 403: no"],
		["no blob", func(t: FakeTransport) -> void: t.answer(200, {"direct_upload_url": S3_URL}), "Failed to get presigned URL: Missing blob_signed_id in response"],
		["no URL", func(t: FakeTransport) -> void: t.answer(200, {"blob_signed_id": "b"}), "No upload URL in presigned response"],
		["S3 refused", func(t: FakeTransport) -> void:
			t.answer(200, {"blob_signed_id": "b", "direct_upload_url": S3_URL, "headers": {}})
			t.answer(500, "SlowDown"), "S3 upload failed: S3 returned HTTP 500: SlowDown"],
		["confirm refused", func(t: FakeTransport) -> void:
			t.answer(200, {"blob_signed_id": "b", "direct_upload_url": S3_URL})
			t.answer(200, "")
			t.answer(404, "gone"), "Confirm failed with HTTP 404: gone"],
	]
	for c in cases:
		var transport := FakeTransport.new()
		var client := drafted_bug(transport)
		(c[1] as Callable).call(transport)
		var done := ["unset"]
		client.upload(a, func(_p: float) -> void: pass, func(e: String) -> void: done[0] = e)
		check(c[0], done[0], c[2])
	var data := BHAttachments.BHAttachment.new("network", "Network", BHAttachments.BHKind.DATA)
	var transport := FakeTransport.new()
	var client := drafted_bug(transport)
	var done := ["unset"]
	client.upload(data, func(_p: float) -> void: pass, func(e: String) -> void: done[0] = e)
	check_true("a data row is never uploaded", done[0] != "" and transport.requests.size() == 1)


func log_text_uploads_as_a_file() -> void:
	test("LogTextUploadsAsAFile")
	var transport := FakeTransport.new()
	var client := drafted_bug(transport)
	var log := BHAttachments.BHAttachment.new(BHAttachments.GAME_LOG, "Game log", BHAttachments.BHKind.LOG)
	log.text_content = "LogTemp: Display: started\n"
	transport.answer(200, {"blob_signed_id": "b", "direct_upload_url": S3_URL})
	transport.answer(200, "")
	transport.answer(200, {})
	client.upload(log, func(_p: float) -> void: pass, func(_e: String) -> void: pass)
	check("to the log files", transport.requests[1]["url"], ENDPOINT + "/projects/pr-1/issues/g-4821/log_files/presigned_upload")
	var ask: Dictionary = JSON.parse_string(transport.body_text(1))
	check_true("as a .log file", str(ask["filename"]).ends_with(".log"))
	check("as text", ask["content_type"], "text/plain")
	check("the log's bytes", transport.body_text(2), "LogTemp: Display: started\n")

	# A module's file keeps the name the report gives it, on BetaHub too.
	var named := BHAttachments.BHAttachment.new("perf", "Performance", BHAttachments.BHKind.FILE)
	named.text_content = "fps,60"
	named.upload_name = "performance.csv"
	transport.answer(200, {"blob_signed_id": "b2", "direct_upload_url": S3_URL})
	transport.answer(200, "")
	transport.answer(200, {})
	client.upload(named, func(_p: float) -> void: pass, func(_e: String) -> void: pass)
	check("named in the request", JSON.parse_string(transport.body_text(4))["filename"], "performance.csv")
	check("and in the confirmation", JSON.parse_string(transport.body_text(6)), {"blob_signed_id": "b2", "name": "performance.csv"})


func email_and_publish() -> void:
	test("EmailAndPublish")
	var transport := FakeTransport.new()
	var client := drafted_bug(transport)
	transport.answer(200, {})
	var email_error := ["unset"]
	client.set_reporter_email("player@example.com", func(e: String) -> void: email_error[0] = e)
	check("to the issue", transport.requests[1]["url"], ENDPOINT + "/projects/pr-1/issues/g-4821/set_reporter_email")
	check("with the draft's token", transport.header(1, "Authorization"), "Bearer " + UPDATE_TOKEN)
	check_true("the address in the form", transport.body_text(1).contains("name=\"email\"\r\n\r\nplayer@example.com\r\n"))
	check("saved", email_error[0], "")
	transport.answer(200, {})
	var publish_error := ["unset"]
	client.publish(true, func(e: String) -> void: publish_error[0] = e)
	check("publishes the issue", transport.requests[2]["url"], ENDPOINT + "/projects/pr-1/issues/g-4821/publish")
	check("as JSON", transport.header(2, "Content-Type"), "application/json")
	check("asking for the mail", transport.body_text(2), "{\"email_my_report\": true}")
	check("published", publish_error[0], "")
	check_true("BetaHub publishes a bug draft by itself", client.server_publishes_draft())


func feature_request() -> void:
	test("FeatureRequest")
	var transport := FakeTransport.new()
	var client := HttpClient.BHFeatureRequestClient.new(target(), transport)
	var shot := ProjectSettings.globalize_path("user://bh_http_test_idea.png")
	var f := FileAccess.open(shot, FileAccess.WRITE)
	f.store_string("png!")
	f.close()
	var a := BHAttachments.BHAttachment.new(BHAttachments.SCREENSHOT, "Screenshot", BHAttachments.BHKind.IMAGE)
	a.file_path = shot
	var content := BHIssueClient.BHReportContent.new()
	content.description = "Show my friends on the map."
	transport.answer(201, {"id": "77", "token": UPDATE_TOKEN, "url": "https://app.betahub.io/projects/pr-1/feature_requests/12"})
	var results: Array = []
	client.create_draft(content, [a], func(r: BHIssueClient.BHDraftResult) -> void: results.append(r))
	check("posted to the suggestions", transport.requests[0]["url"], ENDPOINT + "/projects/pr-1/feature_requests.json")
	var body := transport.body_text(0)
	check_true("the description", body.contains("name=\"feature_request[description]\"\r\n\r\nShow my friends on the map.\r\n"))
	check_true("the screenshot as a file", body.contains("name=\"feature_request[files][]\"; filename=\"bh_http_test_idea.png\"\r\nContent-Type: image/png\r\n\r\npng!\r\n"))
	var r: BHIssueClient.BHDraftResult = results[0]
	check("the per-project id from the URL, not the global id", r.issue_id, "12")
	transport.answer(200, {})
	client.publish(false, func(_e: String) -> void: pass)
	check("publishes by that id", transport.requests[1]["url"], ENDPOINT + "/projects/pr-1/feature_requests/12/publish")
	check("with the draft's token", transport.header(1, "Authorization"), "Bearer " + UPDATE_TOKEN)
	check_false("no uploads of its own", client.supports_uploads())
	check_false("no reporter email", client.supports_reporter_email())
	DirAccess.remove_absolute(shot)


func custom_fields() -> void:
	test("CustomFields")
	var clean := HttpClient.BHApi.clean_custom_fields({"level": "bridge", "bad[name]": "x", "": "y", "empty": "",
			"no_modes": [], "modes": ["coop"], "Level Name": "kept with a warning"})
	check("what BetaHub can take", clean, {"level": "bridge", "modes": ["coop"], "Level Name": "kept with a warning"})
	check("a multi-select as repeated fields", HttpClient.BHApi.form_fields("issue", {"modes": ["coop", "solo"]}),
			[["issue[custom][modes][]", "coop"], ["issue[custom][modes][]", "solo"]])


func numeric_ids() -> void:
	test("NumericIds")
	# BetaHub's draft reply gives the id as a JSON number.
	var transport := FakeTransport.new()
	var client := HttpClient.BHBugClient.new(target(), true, transport)
	transport.answer(201, "{\"id\": 1078778, \"token\": \"tkn-update\", \"url\": \"https://app.betahub.io/projects/pr-1/issues/g-1078778\"}")
	var results: Array = []
	client.create_draft(BHIssueClient.BHReportContent.new(), [], func(r: BHIssueClient.BHDraftResult) -> void: results.append(r))
	check("the id as BetaHub shows it", results[0].issue_id, "1078778")
	check("the issue's address", client.issue_path(), ENDPOINT + "/projects/pr-1/issues/g-1078778")


func upload_answered_later() -> void:
	test("UploadAnsweredLater")
	# The network answers after upload() has returned: the upload must still be there to go on.
	var transport := FakeTransport.new()
	var client := drafted_bug(transport)
	transport.later = true
	var log := BHAttachments.BHAttachment.new(BHAttachments.GAME_LOG, "Game log", BHAttachments.BHKind.LOG)
	log.text_content = "started"
	transport.answer(200, {"blob_signed_id": "b", "direct_upload_url": S3_URL})
	transport.answer(200, "")
	transport.answer(200, {})
	var done := ["unset"]
	client.upload(log, func(_p: float) -> void: pass, func(e: String) -> void: done[0] = e)
	transport.answer_waiting()
	check("presigned, PUT and confirm all sent", transport.requests.size(), 4)
	check("done", done[0], "")
