extends RefCounted
## What goes along with a report: the rows of the report form and which of them the player
## left included. A port of Unreal's BH_ReportAttachment.

## What an attachment is, which decides how it is previewed and where it is uploaded.
enum BHKind {
	IMAGE,
	CLIP,
	LOG,
	FILE,
	## Travels as custom fields with the report: nothing to upload (a report module's ping times).
	DATA,
}

## Identifiers of the attachments the addon itself provides.
const SCREENSHOT := "screenshot"
const RECORDING := "recording"
const GAME_LOG := "game-log"

const BYTES_PER_KIB := 1024
const BYTES_PER_MIB := 1024 * 1024


## One item the player can send along with a report: a row in the report form.
class BHAttachment:
	## Stable identifier, unique within a report.
	var id := ""
	## Row name, e.g. "Screenshot".
	var name := ""
	## Row detail, e.g. "this frame" or a file size.
	var meta := ""
	var kind := BHKind.FILE
	var included_by_default := true
	## File to upload. Empty for the gameplay recording until it is saved at send time.
	var file_path := ""
	## Text uploaded as a file when there is no file_path (the game log).
	var text_content := ""
	## Delete file_path once the report no longer needs it.
	var remove_after_upload := false
	## The file's name on BetaHub; the uploaded file's own name when empty.
	var upload_name := ""

	func _init(p_id := "", p_name := "", p_kind := BHKind.FILE) -> void:
		id = p_id
		name = p_name
		kind = p_kind

	func copy() -> BHAttachment:
		var a := BHAttachment.new(id, name, kind)
		a.meta = meta
		a.included_by_default = included_by_default
		a.file_path = file_path
		a.text_content = text_content
		a.remove_after_upload = remove_after_upload
		a.upload_name = upload_name
		return a


## The attachments offered with one report, in display order, and which of them the player has
## left included. Adding an id that is already present keeps the first.
class BHAttachmentSet:
	var _items: Array[BHAttachment] = []
	var _excluded := {}

	func add(a: BHAttachment) -> void:
		if find(a.id) != null:
			return
		_items.append(a)
		if not a.included_by_default:
			_excluded[a.id] = true

	func items() -> Array[BHAttachment]:
		return _items

	func find(id: String) -> BHAttachment:
		for a in _items:
			if a.id == id:
				return a
		return null

	func size() -> int:
		return _items.size()

	func is_included(id: String) -> bool:
		return find(id) != null and not _excluded.has(id)

	func set_included(id: String, included: bool) -> void:
		if find(id) == null:
			return
		if included:
			_excluded.erase(id)
		else:
			_excluded[id] = true

	func toggle(id: String) -> void:
		set_included(id, not is_included(id))

	func included_count() -> int:
		return included().size()

	## The included attachments, in display order.
	func included() -> Array[BHAttachment]:
		return _items.filter(func(a: BHAttachment) -> bool: return not _excluded.has(a.id))


## "1.2 MB", "340 KB" or "12 B", as the form shows sizes.
static func format_file_size(bytes: int) -> String:
	if bytes >= BYTES_PER_MIB:
		var mib := snappedf(float(bytes) / BYTES_PER_MIB, 0.1)
		var text := ("%.1f" % mib).trim_suffix(".0")
		return TranslationServer.translate("%s MB") % text
	if bytes >= BYTES_PER_KIB:
		@warning_ignore("integer_division")
		return TranslationServer.translate("%s KB") % (bytes / BYTES_PER_KIB)
	return TranslationServer.translate("%s B") % bytes
