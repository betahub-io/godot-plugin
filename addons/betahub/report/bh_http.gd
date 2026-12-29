extends RefCounted
## HTTP for the issue clients: a transport the tests replace, multipart forms, JSON.

const HTTP_OK := 200
const HTTP_CREATED := 201
const HEADER_CONTENT_TYPE := "Content-Type"
const MIME_JSON := "application/json"
const CRLF := "\r\n"


## One response: ok when the request reached the server and got an answer at all.
class BHResponse:
	var ok := false
	var code := 0
	var body := PackedByteArray()

	func _init(p_ok := false, p_code := 0, p_body := PackedByteArray()) -> void:
		ok = p_ok
		code = p_code
		body = p_body

	func succeeded() -> bool:
		return ok and (code == HTTP_OK or code == HTTP_CREATED)

	func text() -> String:
		return body.get_string_from_utf8()

	## The body as a JSON object, or null (an HTML error page, say).
	func json() -> Variant:
		var parser := JSON.new()
		if parser.parse(text()) != OK:
			return null
		return parser.data if parser.data is Dictionary else null


## Sends requests; on_done(BHResponse) runs on the main thread.
class BHTransport:
	func send(_method: HTTPClient.Method, _url: String, _headers: PackedStringArray, _body: PackedByteArray,
			_timeout_seconds: float, _on_done: Callable) -> void:
		assert(false, "BetaHub: a transport must implement send")


## Godot's HTTPRequest, one node per request under the tree's root, on its own thread.
class BHNodeTransport extends BHTransport:
	func send(method: HTTPClient.Method, url: String, headers: PackedStringArray, body: PackedByteArray,
			timeout_seconds: float, on_done: Callable) -> void:
		var tree := Engine.get_main_loop() as SceneTree
		var request := HTTPRequest.new()
		request.use_threads = true
		request.timeout = timeout_seconds
		tree.root.add_child(request)
		request.request_completed.connect(func(result: int, code: int, _response_headers: PackedStringArray, response_body: PackedByteArray) -> void:
			request.queue_free()
			on_done.call(BHResponse.new(result == HTTPRequest.RESULT_SUCCESS, code, response_body)))
		var error := request.request_raw(url, headers, method, body)
		if error != OK:
			request.queue_free()
			on_done.call(BHResponse.new())


## A multipart/form-data body, as the BetaHub form endpoints take it.
class BHForm:
	var boundary: String
	var data := PackedByteArray()

	func _init() -> void:
		boundary = "---------------------------%d" % randi()

	func content_type() -> String:
		return "multipart/form-data; boundary=" + boundary

	func add_field(field_name: String, value: String) -> void:
		data.append_array(("--%s%sContent-Disposition: form-data; name=\"%s\"%s%s%s%s" % [
				boundary, CRLF, field_name, CRLF, CRLF, value, CRLF]).to_utf8_buffer())

	func add_file(field_name: String, file_name: String, mime: String, bytes: PackedByteArray) -> void:
		data.append_array(("--%s%sContent-Disposition: form-data; name=\"%s\"; filename=\"%s\"%sContent-Type: %s%s%s" % [
				boundary, CRLF, field_name, file_name, CRLF, mime, CRLF, CRLF]).to_utf8_buffer())
		data.append_array(bytes)
		data.append_array(CRLF.to_utf8_buffer())

	func finish() -> PackedByteArray:
		var body := data.duplicate()
		body.append_array(("--%s--%s" % [boundary, CRLF]).to_utf8_buffer())
		return body


static func json_body(value: Dictionary) -> PackedByteArray:
	return JSON.stringify(value).to_utf8_buffer()
