extends RefCounted
## BetaHub over HTTP: a bug report (draft, attachments through S3, reporter email, publish) and a
## suggestion (the screenshot travels with the draft). A port of Unreal's BH_HttpIssueClient and
## BH_S3Uploader.

const BHHttp := preload("bh_http.gd")
const BHIssueClient := preload("bh_issue_client.gd")
const BHAttachments := preload("bh_attachments.gd")

const SMALL_REQUEST_TIMEOUT_SECONDS := 30.0
const UPLOAD_TIMEOUT_SECONDS := 300.0
## BetaHub publishes a draft this long after creation if the client's own publish never lands.
const PUBLISH_AFTER_SAFETY_NET := "10m"
const SCREENSHOTS_ENDPOINT := "screenshots"
const VIDEO_CLIPS_ENDPOINT := "video_clips"
const LOG_FILES_ENDPOINT := "log_files"
## BetaHub parses device_info after saving the report, and never refuses the report over it.
const DEVICE_INFO_VALUE_FIELD := "issue[extras][device_info][value]"
const DEVICE_INFO_MODE_FIELD := "issue[extras][device_info][validation_mode]"
const DEVICE_INFO_BACKGROUND_MODE := "background"
const ISSUE_KEY_PREFIX := "g-"
const MIME_BY_EXTENSION := {"jpg": "image/jpeg", "jpeg": "image/jpeg", "png": "image/png", "mp4": "video/mp4",
		"json": "application/json"}
const MIME_TEXT := "text/plain"
const UNREACHABLE := "Could not reach BetaHub. Check the connection and try again."


## Where and as whom requests are sent; copied from the settings when the report starts.
class BHApiTarget:
	var endpoint := ""
	var project_id := ""
	var project_token := ""

	static func from_settings(settings: RefCounted) -> BHApiTarget:
		var t := BHApiTarget.new()
		t.endpoint = settings.api_endpoint
		t.project_id = settings.project_id
		t.project_token = settings.project_token
		return t


## The rules every client follows: errors, content types, custom fields, headers.
class BHApi:
	## What to tell the player when a request failed.
	static func error_from(response: BHHttp.BHResponse) -> String:
		if not response.ok:
			return UNREACHABLE
		var json: Variant = response.json()
		if json != null and str(json.get("error", "")) != "":
			return str(json["error"])
		return "BetaHub returned HTTP %d." % response.code


	## An id from a JSON reply: BetaHub sends numbers, which JSON reads as floats.
	static func json_id(value: Variant) -> String:
		if value is float or value is int:
			return str(int(value))
		return str(value)

	static func mime_for(path: String) -> String:
		return MIME_BY_EXTENSION.get(path.get_extension().to_lower(), MIME_TEXT)


	## Custom fields as form fields: a value, or several for a multi-select field.
	static func form_fields(scope: String, fields: Dictionary) -> Array:
		var out := []
		for key in fields:
			var value: Variant = fields[key]
			if value is Array or value is PackedStringArray:
				for item in value:
					out.append(["%s[custom][%s][]" % [scope, key], str(item)])
			else:
				out.append(["%s[custom][%s]" % [scope, key], str(value)])
		return out


	## The game's custom fields as BetaHub takes them: a field needs a name without brackets and a
	## value; a name that is not a BetaHub identifier still goes, with a warning.
	static func clean_custom_fields(fields: Dictionary) -> Dictionary:
		var out := {}
		for key in fields:
			var k := str(key)
			var value: Variant = fields[key]
			if k == "" or k.contains("[") or k.contains("]"):
				push_warning("BetaHub: custom field '%s' is left out: a field needs a name without brackets." % k)
				continue
			if (value is Array or value is PackedStringArray) and value.is_empty() or str(value) == "":
				continue
			if not _is_identifier(k):
				push_warning("BetaHub: custom field '%s' is not a BetaHub identifier (lowercase letters, digits, underscores); BetaHub matches it only if a field has that name." % k)
			out[k] = value
		return out


	static func _is_identifier(key: String) -> bool:
		if key == "" or not _is_lower_alnum(key.unicode_at(0)):
			return false
		for i in key.length():
			var c := key.unicode_at(i)
			if not _is_lower_alnum(c) and c != "_".unicode_at(0):
				return false
		return true


	static func _is_lower_alnum(c: int) -> bool:
		return (c >= "a".unicode_at(0) and c <= "z".unicode_at(0)) or (c >= "0".unicode_at(0) and c <= "9".unicode_at(0))


	static func headers(target: BHApiTarget, authorization: String, content_type: String) -> PackedStringArray:
		return PackedStringArray(["Authorization: " + authorization, "BetaHub-Project-ID: " + target.project_id,
				"Accept: " + BHHttp.MIME_JSON, BHHttp.HEADER_CONTENT_TYPE + ": " + content_type])


## A bug report: draft, attachments uploaded one by one through S3, reporter email, publish.
class BHBugClient extends BHIssueClient:
	var target: BHApiTarget
	var transport: BHHttp.BHTransport
	## Whether the form offers the email field (ask_for_email).
	var asked_for_email := true
	## "g-<id>": the form the issue endpoints take.
	var issue_key := ""
	var update_token := ""
	## Uploads on their way: nothing else holds them while the network answers.
	var active_uploads: Array = []

	func _init(p_target: BHApiTarget, p_asked_for_email := true, p_transport: BHHttp.BHTransport = null) -> void:
		target = p_target
		asked_for_email = p_asked_for_email
		transport = p_transport if p_transport != null else BHHttp.BHNodeTransport.new()

	func supports_uploads() -> bool:
		return true

	func supports_reporter_email() -> bool:
		return true

	## The draft is created with publish_after: BetaHub publishes it if our publish never lands.
	func server_publishes_draft() -> bool:
		return true

	func create_draft(content: BHReportContent, _inline_attachments: Array, on_done: Callable) -> void:
		var form := BHHttp.BHForm.new()
		form.add_field("issue[description]", content.description)
		form.add_field("issue[unformatted_steps_to_reproduce]", content.steps_to_reproduce)
		form.add_field("draft", "true")
		form.add_field("publish_after", PUBLISH_AFTER_SAFETY_NET)
		if content.release_label != "":
			form.add_field("issue[release_label]", content.release_label)
		for field in BHApi.form_fields("issue", content.custom_fields):
			form.add_field(field[0], field[1])
		if content.device_info != "":
			form.add_field(DEVICE_INFO_VALUE_FIELD, content.device_info)
			form.add_field(DEVICE_INFO_MODE_FIELD, DEVICE_INFO_BACKGROUND_MODE)
		var url := "%s/projects/%s/issues.json" % [target.endpoint, target.project_id]
		transport.send(HTTPClient.METHOD_POST, url, BHApi.headers(target, "FormUser " + target.project_token, form.content_type()),
				form.finish(), SMALL_REQUEST_TIMEOUT_SECONDS, _on_draft.bind(on_done))

	func _on_draft(response: BHHttp.BHResponse, on_done: Callable) -> void:
		var result := BHDraftResult.new()
		var json: Variant = response.json() if response.succeeded() else null
		if not response.succeeded():
			result.error = BHApi.error_from(response)
		elif json == null or not json.has("id") or not json.has("token"):
			result.error = "BetaHub's reply did not identify the new report."
			push_error("BetaHub: unexpected draft response: %s" % response.text())
		else:
			result.issue_id = BHApi.json_id(json["id"])
			result.issue_url = str(json.get("url", ""))
			issue_key = ISSUE_KEY_PREFIX + result.issue_id
			update_token = str(json["token"])
		on_done.call(result)

	func upload(attachment: RefCounted, on_progress: Callable, on_done: Callable) -> void:
		var media_endpoint := _media_endpoint(attachment.kind)
		if media_endpoint == "":
			on_done.call("Travels as custom fields with the report; nothing to upload")
			return
		var bytes: PackedByteArray
		var file_name: String
		var mime: String
		# Text without a file (the captured game log) goes up as a log file of its own.
		if attachment.file_path == "" and attachment.text_content != "":
			bytes = attachment.text_content.to_utf8_buffer()
			file_name = "betahub_%d.log" % Time.get_unix_time_from_system()
			mime = MIME_TEXT
		elif attachment.file_path != "":
			bytes = FileAccess.get_file_as_bytes(attachment.file_path)
			if bytes.is_empty() and FileAccess.get_open_error() != OK:
				on_done.call("Failed to read file: %s" % attachment.file_path)
				return
			file_name = attachment.file_path.get_file()
			mime = BHApi.mime_for(attachment.file_path)
		else:
			on_done.call("Nothing to upload")
			return
		# A file the report names (the hardware module's) keeps that name on BetaHub.
		if attachment.upload_name != "":
			file_name = attachment.upload_name
		var upload := BHS3Upload.new(self, media_endpoint, bytes, file_name, mime, attachment.upload_name, on_progress, on_done)
		active_uploads.append(upload)
		upload.start()

	static func _media_endpoint(kind: BHAttachments.BHKind) -> String:
		match kind:
			BHAttachments.BHKind.IMAGE:
				return SCREENSHOTS_ENDPOINT
			BHAttachments.BHKind.CLIP:
				return VIDEO_CLIPS_ENDPOINT
			BHAttachments.BHKind.LOG, BHAttachments.BHKind.FILE:
				return LOG_FILES_ENDPOINT
		return ""

	func issue_path() -> String:
		return "%s/projects/%s/issues/%s" % [target.endpoint, target.project_id, issue_key]

	func set_reporter_email(email: String, on_done: Callable) -> void:
		var form := BHHttp.BHForm.new()
		form.add_field("email", email)
		transport.send(HTTPClient.METHOD_POST, issue_path() + "/set_reporter_email",
				BHApi.headers(target, "Bearer " + update_token, form.content_type()), form.finish(),
				SMALL_REQUEST_TIMEOUT_SECONDS, _on_simple.bind(on_done))

	## The publish request's body: no email_my_report when the form does not ask for an email and
	## none was given. An address the game set itself still asks for the mail.
	static func publish_body(email_my_report: bool, asked: bool) -> String:
		if not email_my_report and not asked:
			return "{}"
		return "{\"email_my_report\": %s}" % ("true" if email_my_report else "false")

	func publish(email_my_report: bool, on_done: Callable) -> void:
		transport.send(HTTPClient.METHOD_POST, issue_path() + "/publish",
				BHApi.headers(target, "Bearer " + update_token, BHHttp.MIME_JSON),
				publish_body(email_my_report, asked_for_email).to_utf8_buffer(), SMALL_REQUEST_TIMEOUT_SECONDS,
				_on_simple.bind(on_done))

	func _on_simple(response: BHHttp.BHResponse, on_done: Callable) -> void:
		on_done.call("" if response.succeeded() else BHApi.error_from(response))


## One attachment to S3: a presigned URL from BetaHub, the PUT, then BetaHub's confirmation.
class BHS3Upload:
	var _client: BHBugClient
	var _endpoint: String
	var _bytes: PackedByteArray
	var _file_name: String
	var _mime: String
	var _custom_name: String
	var _on_progress: Callable
	var _on_done: Callable
	var _blob_signed_id := ""

	func _init(client: BHBugClient, endpoint: String, bytes: PackedByteArray, file_name: String, mime: String,
			custom_name: String, on_progress: Callable, on_done: Callable) -> void:
		_client = client
		_endpoint = endpoint
		_bytes = bytes
		_file_name = file_name
		_mime = mime
		_custom_name = custom_name
		_on_progress = on_progress
		_on_done = on_done

	## Done, well or not: the caller hears it, and the client lets go of this upload once that returned.
	func _finish(error: String) -> void:
		_on_done.call(error)
		_client.active_uploads.erase.call_deferred(self)

	## MD5 of the file, base64, as Active Storage checks it.
	static func checksum(bytes: PackedByteArray) -> String:
		var md5 := HashingContext.new()
		md5.start(HashingContext.HASH_MD5)
		md5.update(bytes)
		return Marshalls.raw_to_base64(md5.finish())

	func start() -> void:
		var body := BHHttp.json_body({"filename": _file_name, "byte_size": _bytes.size(), "checksum": checksum(_bytes),
				"content_type": _mime})
		_client.transport.send(HTTPClient.METHOD_POST, "%s/%s/presigned_upload" % [_client.issue_path(), _endpoint],
				_bearer_json(), body, SMALL_REQUEST_TIMEOUT_SECONDS, _on_presigned)

	func _bearer_json() -> PackedStringArray:
		return PackedStringArray(["Authorization: Bearer " + _client.update_token, "Accept: " + BHHttp.MIME_JSON,
				BHHttp.HEADER_CONTENT_TYPE + ": " + BHHttp.MIME_JSON])

	func _on_presigned(response: BHHttp.BHResponse) -> void:
		if not response.succeeded():
			_finish("Failed to get presigned URL: " + (BHApi.error_from(response) if not response.ok
					else "HTTP %d: %s" % [response.code, response.text()]))
			return
		var json: Variant = response.json()
		if json == null or not json.has("blob_signed_id"):
			_finish("Failed to get presigned URL: Missing blob_signed_id in response")
			return
		_blob_signed_id = str(json["blob_signed_id"])
		var url := ""
		var headers := {}
		if json.has("direct_upload_url"):
			url = str(json["direct_upload_url"])
			headers = json.get("headers", {})
		elif json.get("direct_upload") is Dictionary:
			url = str(json["direct_upload"].get("url", ""))
			headers = json["direct_upload"].get("headers", {})
		if url == "":
			_finish("No upload URL in presigned response")
			return
		var put_headers := PackedStringArray()
		for header in headers:
			put_headers.append("%s: %s" % [header, headers[header]])
		_client.transport.send(HTTPClient.METHOD_PUT, url, put_headers, _bytes, UPLOAD_TIMEOUT_SECONDS, _on_put)

	func _on_put(response: BHHttp.BHResponse) -> void:
		if not response.ok:
			_finish("S3 upload failed: S3 upload network request failed")
			return
		if not response.succeeded():
			_finish("S3 upload failed: S3 returned HTTP %d: %s" % [response.code, response.text()])
			return
		_on_progress.call(1.0)
		var confirm := {"blob_signed_id": _blob_signed_id}
		if _custom_name != "":
			confirm["name"] = _custom_name
		_client.transport.send(HTTPClient.METHOD_POST, "%s/%s/confirm_upload" % [_client.issue_path(), _endpoint],
				_bearer_json(), BHHttp.json_body(confirm), SMALL_REQUEST_TIMEOUT_SECONDS, _on_confirmed)

	func _on_confirmed(response: BHHttp.BHResponse) -> void:
		if not response.ok:
			_finish("Confirm upload network request failed")
		elif not response.succeeded():
			_finish("Confirm failed with HTTP %d: %s" % [response.code, response.text()])
		else:
			_finish("")


## A suggestion: the screenshot travels with the draft; no reporter email.
class BHFeatureRequestClient extends BHIssueClient:
	var target: BHApiTarget
	var transport: BHHttp.BHTransport
	var scoped_id := ""
	var update_token := ""

	func _init(p_target: BHApiTarget, p_transport: BHHttp.BHTransport = null) -> void:
		target = p_target
		transport = p_transport if p_transport != null else BHHttp.BHNodeTransport.new()

	func supports_uploads() -> bool:
		return false

	func supports_reporter_email() -> bool:
		return false

	func create_draft(content: BHReportContent, inline_attachments: Array, on_done: Callable) -> void:
		var form := BHHttp.BHForm.new()
		form.add_field("feature_request[description]", content.description)
		form.add_field("draft", "true")
		for a in inline_attachments:
			if a.kind == BHAttachments.BHKind.IMAGE and FileAccess.file_exists(a.file_path):
				form.add_file("feature_request[files][]", a.file_path.get_file(), BHApi.mime_for(a.file_path),
						FileAccess.get_file_as_bytes(a.file_path))
		var url := "%s/projects/%s/feature_requests.json" % [target.endpoint, target.project_id]
		transport.send(HTTPClient.METHOD_POST, url, BHApi.headers(target, "FormUser " + target.project_token, form.content_type()),
				form.finish(), SMALL_REQUEST_TIMEOUT_SECONDS, _on_draft.bind(on_done))

	func _on_draft(response: BHHttp.BHResponse, on_done: Callable) -> void:
		var result := BHDraftResult.new()
		var json: Variant = response.json() if response.succeeded() else null
		var url := str(json.get("url", "")) if json != null else ""
		if not response.succeeded():
			result.error = BHApi.error_from(response)
		elif json == null or url == "" or not json.has("token") or not url.contains("/"):
			result.error = "BetaHub's reply did not identify the new suggestion."
			push_error("BetaHub: unexpected feature request response: %s" % response.text())
		else:
			result.issue_url = url
			# The publish endpoint takes the per-project id at the end of the URL, not the global id.
			result.issue_id = url.get_slice("/", url.get_slice_count("/") - 1)
			scoped_id = result.issue_id
			update_token = str(json["token"])
		on_done.call(result)

	func upload(_attachment: RefCounted, _on_progress: Callable, on_done: Callable) -> void:
		on_done.call("Suggestions carry their attachments with the draft")

	func set_reporter_email(_email: String, on_done: Callable) -> void:
		on_done.call("Suggestions do not take a reporter email")

	func publish(_email_my_report: bool, on_done: Callable) -> void:
		var url := "%s/projects/%s/feature_requests/%s/publish" % [target.endpoint, target.project_id, scoped_id]
		transport.send(HTTPClient.METHOD_POST, url, BHApi.headers(target, "Bearer " + update_token, BHHttp.MIME_JSON),
				PackedByteArray(), SMALL_REQUEST_TIMEOUT_SECONDS,
				func(response: BHHttp.BHResponse) -> void: on_done.call("" if response.succeeded() else BHApi.error_from(response)))
