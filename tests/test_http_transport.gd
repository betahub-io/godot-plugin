extends "bh_test.gd"
## The real transport (Godot's HTTPRequest) against a server on the loopback interface: the method,
## path, headers and body it sends, and the answer it hands back.

const BHHttp := preload("res://addons/betahub/report/bh_http.gd")

const HOST := "127.0.0.1"
const TIMEOUT_FRAMES := 600
const HEADER_END := "\r\n\r\n"


## Answers one request with a fixed reply and keeps what it received.
class Loopback:
	var server := TCPServer.new()
	var port := 0
	var peer: StreamPeerTCP
	var received := PackedByteArray()
	var reply := ""

	func listen() -> Error:
		var error := server.listen(0, HOST)
		port = server.get_local_port()
		return error

	## Called every frame until it has answered.
	func poll() -> bool:
		if peer == null and server.is_connection_available():
			peer = server.take_connection()
		if peer == null:
			return false
		peer.poll()
		var available := peer.get_available_bytes()
		if available > 0:
			received.append_array(peer.get_data(available)[1])
		var text := received.get_string_from_utf8()
		var header_end := text.find(HEADER_END)
		if header_end < 0:
			return false
		var length := 0
		for line in text.substr(0, header_end).split("\r\n"):
			if line.to_lower().begins_with("content-length:"):
				length = int(line.get_slice(":", 1).strip_edges())
		if received.size() < header_end + HEADER_END.length() + length:
			return false
		peer.put_data(reply.to_utf8_buffer())
		peer.disconnect_from_host()
		return true

	func request_text() -> String:
		return received.get_string_from_utf8()


func run_tests() -> void:
	await sends_and_receives()
	await unreachable_server()
	await sends_while_the_game_is_paused()


func sends_and_receives() -> void:
	test("SendsAndReceives")
	var loopback := Loopback.new()
	if not check("listening", loopback.listen(), OK):
		return
	var body := "{\"id\": \"4821\"}"
	loopback.reply = "HTTP/1.1 201 Created\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s" % [body.length(), body]
	var form := BHHttp.BHForm.new()
	form.add_field("issue[description]", "Zażółć gęślą jaźń")
	var responses: Array = []
	BHHttp.BHNodeTransport.new().send(HTTPClient.METHOD_POST, "http://%s:%d/projects/pr-1/issues.json" % [HOST, loopback.port],
			PackedStringArray(["Authorization: FormUser tkn", "Content-Type: " + form.content_type()]), form.finish(), 10.0,
			func(r: BHHttp.BHResponse) -> void: responses.append(r))
	var answered := false
	for i in TIMEOUT_FRAMES:
		answered = answered or loopback.poll()
		if not responses.is_empty():
			break
		await process_frame
	var request := loopback.request_text()
	check_true("POST to the path", request.begins_with("POST /projects/pr-1/issues.json HTTP/1.1"))
	check_true("the authorization header", request.contains("Authorization: FormUser tkn"))
	check_true("the form, as UTF-8", request.contains("name=\"issue[description]\"\r\n\r\nZażółć gęślą jaźń\r\n"))
	if check("one response", responses.size(), 1):
		var r: BHHttp.BHResponse = responses[0]
		check_true("reached the server", r.ok)
		check("its status", r.code, 201)
		check("its JSON", r.json(), {"id": "4821"})
		check_true("a success", r.succeeded())


func unreachable_server() -> void:
	test("UnreachableServer")
	# A port nothing listens on: the transport says so, it does not hang or throw.
	var loopback := Loopback.new()
	loopback.listen()
	var port := loopback.port
	loopback.server.stop()
	var responses: Array = []
	BHHttp.BHNodeTransport.new().send(HTTPClient.METHOD_POST, "http://%s:%d/x" % [HOST, port], PackedStringArray(),
			PackedByteArray(), 5.0, func(r: BHHttp.BHResponse) -> void: responses.append(r))
	for i in TIMEOUT_FRAMES:
		if not responses.is_empty():
			break
		await process_frame
	if check("one response", responses.size(), 1):
		check_false("not reached", (responses[0] as BHHttp.BHResponse).ok)


func sends_while_the_game_is_paused() -> void:
	test("SendsWhileTheGameIsPaused")
	# A game may pause under the report form: the report still goes.
	var loopback := Loopback.new()
	if not check("listening", loopback.listen(), OK):
		return
	loopback.reply = "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\n{}"
	paused = true
	var responses: Array = []
	BHHttp.BHNodeTransport.new().send(HTTPClient.METHOD_GET, "http://%s:%d/x" % [HOST, loopback.port], PackedStringArray(),
			PackedByteArray(), 5.0, func(r: BHHttp.BHResponse) -> void: responses.append(r))
	for i in TIMEOUT_FRAMES:
		loopback.poll()
		if not responses.is_empty():
			break
		await process_frame
	paused = false
	check("answered while paused", responses.size(), 1)
