@tool
extends RefCounted
## Project-owned bookmarks. Source resources are never written by this class.
const DEFAULT_PATH := "res://gddraw/materials/library.json"
var path: String
var records: Array = []
var error := ""
var _disk := PackedByteArray()
var _exists := false

func _init(storage_path := DEFAULT_PATH) -> void:
	path = storage_path
	_exists = FileAccess.file_exists(path)
	if not _exists: return
	var file := FileAccess.open(path, FileAccess.READ)
	if not file or file.get_length() > 4 * 1024 * 1024:
		error = "Cannot read material library references."
		return
	_disk = file.get_buffer(file.get_length())
	var data = JSON.parse_string(_disk.get_string_from_utf8())
	if not data is Dictionary or data.get("version") != 1 or not data.get("entries") is Array:
		error = "Invalid material library references; existing file preserved."
		return
	for entry in data.entries:
		if not entry is Dictionary or not entry.get("path") is String or not entry.get("uid", "") is String or not entry.get("name") is String or not entry.get("hidden", false) is bool:
			error = "Invalid material library entry; existing file preserved."
			return
	records = data.entries

static func uid_for(source: String) -> String:
	var uid := ResourceLoader.get_resource_uid(source) if FileAccess.file_exists(source) else -1
	return ResourceUID.id_to_text(uid) if uid != -1 else ""

static func resolved_path(entry: Dictionary) -> String:
	var uid := ResourceUID.text_to_id(entry.get("uid", ""))
	if uid != -1 and ResourceUID.has_id(uid):
		var current := ResourceUID.get_id_path(uid)
		if FileAccess.file_exists(current): return current
	return entry.get("path", "")

static func available(entry: Dictionary) -> bool:
	var current := resolved_path(entry)
	if not FileAccess.file_exists(current): return false
	var expected: String = entry.get("uid", "")
	return expected.is_empty() or uid_for(current) == expected

func find(source: String) -> int:
	var uid := uid_for(source)
	for i in records.size():
		if (not uid.is_empty() and records[i].get("uid", "") == uid) or resolved_path(records[i]) == source:
			return i
	return -1

func remember(source: String, title := "", hidden := false, replace_index := -1) -> Dictionary:
	var next := records.duplicate(true)
	var index := replace_index if replace_index >= 0 else find(source)
	var entry := {"path": source, "uid": uid_for(source), "name": title if not title.is_empty() else source.get_file().get_basename(), "hidden": hidden}
	if index < 0: next.append(entry)
	else: next[index] = entry
	return _save(next)

func refresh_paths() -> Dictionary:
	var next := records.duplicate(true)
	for entry in next:
		entry.path = resolved_path(entry)
		if entry.get("uid", "").is_empty(): entry.uid = uid_for(entry.path)
	return _save(next) if next != records else {"ok": true}

func moved(from: String, to: String) -> Dictionary:
	var next := records.duplicate(true)
	for entry in next:
		if entry.path == from: entry.path = to
		elif entry.path.begins_with(from.trim_suffix("/") + "/"): entry.path = to.trim_suffix("/") + entry.path.substr(from.trim_suffix("/").length())
	return _save(next) if next != records else {"ok": true}

func _save(next: Array) -> Dictionary:
	if not error.is_empty(): return {"ok": false, "message": error}
	if FileAccess.file_exists(path) != _exists or (_exists and FileAccess.get_file_as_bytes(path) != _disk):
		return {"ok": false, "message": "Material library changed on disk. Reload the library before editing references."}
	var bytes := JSON.stringify({"version": 1, "entries": next}, "\t").to_utf8_buffer()
	if bytes.size() > 4 * 1024 * 1024: return {"ok": false, "message": "Material reference index is full."}
	if DirAccess.make_dir_recursive_absolute(path.get_base_dir()) != OK: return {"ok": false, "message": "Cannot create material reference folder."}
	var temporary := path + ".pending-" + str(Time.get_ticks_usec())
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if not file: return {"ok": false, "message": "Cannot write material references."}
	file.store_buffer(bytes)
	file.close()
	if FileAccess.get_file_as_bytes(temporary) != bytes or DirAccess.rename_absolute(temporary, path) != OK:
		DirAccess.remove_absolute(temporary)
		return {"ok": false, "message": "Cannot replace material references; previous index preserved."}
	records = next
	_disk = bytes
	_exists = true
	return {"ok": true}
