@tool
extends Node
## Tracks GDDraw's internal image copy without changing the system clipboard.
## System image paste is provided by Godot's DisplayServer APIs in the dock.
var _has_local := false
var _baseline_signature := ""

func remember_copy(previous_system_source: Dictionary) -> void:
	_has_local = true
	_baseline_signature = signature(previous_system_source)

func remember_import(image: Image) -> void:
	_has_local = true
	_baseline_signature = signature({"image": image})

func internal_is_current(system_source: Dictionary) -> bool:
	return _has_local and signature(system_source) == _baseline_signature

static func signature(source: Dictionary) -> String:
	var image: Image = source.get("image")
	if not image or image.is_empty(): return ""
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(image.get_data())
	return "%s:%d:%s" % [image.get_size(), image.get_format(), digest.finish().hex_encode()]
