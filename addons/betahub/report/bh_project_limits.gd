extends RefCounted
## The project's minimum description lengths, read from BetaHub (GET projects/<id>.json) whenever a
## report form opens. Until they are known, or once BetaHub refuses, the form keeps the settings'
## minimums. A port of Unreal's FBH_ProjectLimits.

const BHHttp := preload("bh_http.gd")
const BHHttpIssueClient := preload("bh_http_issue_client.gd")

## A form that waits longer than this keeps the settings' minimums.
const REQUEST_TIMEOUT_SECONDS := 10.0
## projects/show.json: the effective minimums, the project's own or BetaHub's defaults.
const BUG_MINIMUM_FIELD := "min_description_length"
const SUGGESTION_MINIMUM_FIELD := "min_suggestion_length"
const HTTP_BAD_REQUEST := 400
const HTTP_SERVER_ERROR := 500

## What one reply to the project request means for the form.
enum BHReply {
	## The project's minimums.
	KNOWN,
	## No answer this time (no connection, a server error): ask again with the next form.
	TRY_LATER,
	## The project does not say: a private project hides itself from a project token, or the reply
	## lacks the minimums. Stop asking.
	REFUSED,
}


class BHMinimums:
	var bug := 0
	var suggestion := 0

	func _init(p_bug := 0, p_suggestion := 0) -> void:
		bug = p_bug
		suggestion = p_suggestion


var _transport: BHHttp.BHTransport
var _asked_key := ""
var _asked_project := ""
var _minimums: BHMinimums = null
## on_known(BHMinimums) of the forms waiting for the reply on its way.
var _waiting: Array[Callable] = []
var _refused := false
var _in_flight := false
var _warned := false


func _init(transport: BHHttp.BHTransport = null) -> void:
	_transport = transport if transport != null else BHHttp.BHNodeTransport.new()


## What a reply says, and the minimums when it has them: [BHReply, BHMinimums or null].
static func read_reply(response: BHHttp.BHResponse) -> Array:
	if not response.ok or response.code >= HTTP_SERVER_ERROR:
		return [BHReply.TRY_LATER, null]
	# A private project hides itself from a project token: asking again gets the same answer.
	if response.code >= HTTP_BAD_REQUEST:
		return [BHReply.REFUSED, null]
	if not response.succeeded():
		return [BHReply.TRY_LATER, null]
	var json: Variant = response.json()
	if json == null or not (json.get(BUG_MINIMUM_FIELD) is float or json.get(BUG_MINIMUM_FIELD) is int) \
			or not (json.get(SUGGESTION_MINIMUM_FIELD) is float or json.get(SUGGESTION_MINIMUM_FIELD) is int):
		return [BHReply.REFUSED, null]
	return [BHReply.KNOWN, BHMinimums.new(int(json[BUG_MINIMUM_FIELD]), int(json[SUGGESTION_MINIMUM_FIELD]))]


## on_known(BHMinimums) gets the project's minimums: at once if an earlier reply had them, and again
## when a new reply has them. Asks BetaHub unless it refused this session or a request is on its
## way. A different project, token or endpoint starts over.
func refresh(target: BHHttpIssueClient.BHApiTarget, on_known: Callable) -> void:
	var key := "%s|%s|%s" % [target.endpoint, target.project_id, target.project_token]
	if key != _asked_key:
		# Another project, token or endpoint: nothing known carries over.
		_asked_key = key
		_asked_project = target.project_id
		_minimums = null
		_waiting.clear()
		_refused = false
		_in_flight = false
		_warned = false
	if _minimums != null:
		on_known.call(_minimums)
	if _refused:
		return
	_waiting.append(on_known)
	if _in_flight:
		return
	_in_flight = true
	var headers := PackedStringArray(["Authorization: FormUser " + target.project_token,
			"BetaHub-Project-ID: " + target.project_id, "Accept: " + BHHttp.MIME_JSON])
	_transport.send(HTTPClient.METHOD_GET, "%s/projects/%s.json" % [target.endpoint, target.project_id], headers,
			PackedByteArray(), REQUEST_TIMEOUT_SECONDS, _on_reply.bind(key))


func _on_reply(response: BHHttp.BHResponse, key: String) -> void:
	# A reply for a target since replaced says nothing about the current one.
	if key != _asked_key:
		return
	_in_flight = false
	var told := _waiting.duplicate()
	_waiting.clear()
	var read := read_reply(response)
	if read[0] == BHReply.KNOWN:
		_minimums = read[1]
		for on_known: Callable in told:
			on_known.call(_minimums)
		return
	_refused = read[0] == BHReply.REFUSED
	if not _warned:
		_warned = true
		push_warning("BetaHub: BetaHub did not give project %s's minimum description lengths (%s); the report form uses betahub/bug_min_length and betahub/suggestion_min_length%s." % [
				_asked_project, "HTTP %d" % response.code if response.ok else "no response",
				"" if _refused else " and asks again when it next opens"])
