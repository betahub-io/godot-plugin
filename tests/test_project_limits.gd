extends "bh_test.gd"
## The project's minimum description lengths from BetaHub. A port of Unreal's BH_ProjectLimitsTest
## (BetaHub.ProjectLimits.*).

const Limits := preload("res://addons/betahub/report/bh_project_limits.gd")
const BHHttp := preload("res://addons/betahub/report/bh_http.gd")
const HttpClient := preload("res://addons/betahub/report/bh_http_issue_client.gd")

const REPLY_WITH_MINIMUMS := "{\"id\":\"pr-1\",\"min_description_length\":40,\"min_suggestion_length\":90}"


## Answers every request at once with the reply set here, and counts the requests.
class FakeBetaHub extends BHHttp.BHTransport:
	var requests := 0
	var responded := true
	var status := 200
	var body := REPLY_WITH_MINIMUMS
	var last_url := ""
	var hold := false
	var pending := Callable()

	func send(_method: HTTPClient.Method, url: String, _headers: PackedStringArray, _body: PackedByteArray,
			_timeout_seconds: float, on_done: Callable) -> void:
		requests += 1
		last_url = url
		var response := BHHttp.BHResponse.new(responded, status, body.to_utf8_buffer())
		if hold:
			pending = on_done.bind(response)
		else:
			on_done.call(response)


func run_tests() -> void:
	read_reply()
	when_to_ask()
	one_request_at_a_time()


static func project(id: String) -> HttpClient.BHApiTarget:
	var t := HttpClient.BHApiTarget.new()
	t.endpoint = "https://app.betahub.io"
	t.project_id = id
	t.project_token = "tkn-1"
	return t


static func reply(responded: bool, status: int, body: String) -> Array:
	return Limits.read_reply(BHHttp.BHResponse.new(responded, status, body.to_utf8_buffer()))


func read_reply() -> void:
	test("ProjectLimits.ReadReply")
	var both := reply(true, 200, REPLY_WITH_MINIMUMS)
	check("both minimums", both[0], Limits.BHReply.KNOWN)
	check("bug minimum", both[1].bug, 40)
	check("suggestion minimum", both[1].suggestion, 90)
	check("one missing: stop asking", reply(true, 200, "{\"min_description_length\":40}")[0], Limits.BHReply.REFUSED)
	check("not JSON: stop asking", reply(true, 200, "<html>")[0], Limits.BHReply.REFUSED)
	# A private project hides itself from a project token.
	check("403: stop asking", reply(true, 403, "{\"error\":\"x\"}")[0], Limits.BHReply.REFUSED)
	check("404: stop asking", reply(true, 404, "")[0], Limits.BHReply.REFUSED)
	check("server error: ask again", reply(true, 503, "")[0], Limits.BHReply.TRY_LATER)
	check("no response: ask again", reply(false, 0, "")[0], Limits.BHReply.TRY_LATER)


func when_to_ask() -> void:
	test("ProjectLimits.WhenToAsk")
	var hub := FakeBetaHub.new()
	var limits := Limits.new(hub)
	var told: Array[int] = []
	var remember := func(m: Limits.BHMinimums) -> void: told.append(m.bug)

	limits.refresh(project("pr-1"), remember)
	check("asked with the form's target", hub.last_url, "https://app.betahub.io/projects/pr-1.json")
	check("told the project's minimum", told, [40])

	# The next form gets the known minimums at once, and asks again for changes.
	hub.body = "{\"min_description_length\":45,\"min_suggestion_length\":90}"
	told.clear()
	limits.refresh(project("pr-1"), remember)
	check("each form asks", hub.requests, 2)
	check("known at once, then the new reply", told, [40, 45])

	# No answer: the next form asks again, and keeps what was known.
	hub.status = 503
	told.clear()
	limits.refresh(project("pr-1"), remember)
	check("still told the last known", told, [45])
	limits.refresh(project("pr-1"), remember)
	check("asked again after a server error", hub.requests, 4)

	# Refused: no more requests this session.
	hub.status = 403
	limits.refresh(project("pr-1"), remember)
	limits.refresh(project("pr-1"), remember)
	check("not asked after a refusal", hub.requests, 5)

	# Another project starts over.
	hub.status = 200
	hub.body = REPLY_WITH_MINIMUMS
	told.clear()
	limits.refresh(project("pr-2"), remember)
	check("another project is asked", hub.requests, 6)
	check("and nothing of the first is told", told, [40])


func one_request_at_a_time() -> void:
	test("ProjectLimits.OneRequestAtATime")
	# A reply that has not come yet: forms opened meanwhile wait for it, and no second request goes.
	var hub := FakeBetaHub.new()
	hub.hold = true
	var limits := Limits.new(hub)
	var told := [0]
	limits.refresh(project("pr-1"), func(_m: Limits.BHMinimums) -> void: told[0] += 1)
	limits.refresh(project("pr-1"), func(_m: Limits.BHMinimums) -> void: told[0] += 1)
	check("one request", hub.requests, 1)
	if check_true("request sent", hub.pending.is_valid()):
		hub.pending.call()
	check("both forms told", told[0], 2)
