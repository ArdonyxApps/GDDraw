@tool
extends "res://addons/GDDraw/gddraw_material_source.gd"
## A load ticket shared by artwork/history. Both preview and final sources stay
## immutable. Publication happens on the main thread between paint/worker jobs.
var current
var waiting := true
var error := ""

func resolved_source(): return current
func is_loading() -> bool: return waiting
func loading_error() -> String: return error
func finish(source) -> void:
	current = source
	waiting = false
func fail(message: String) -> void:
	error = message
	waiting = false
func get_value(channel: StringName) -> Variant: return current.get_value(channel)
func get_displacement() -> Dictionary: return current.get_displacement()
func is_valid() -> bool: return current != null and current.is_valid()
func get_fingerprint() -> String: return current.get_fingerprint()
func get_memory_size() -> int: return current.get_memory_size()
func has_image(channel: StringName) -> bool: return current.has_image(channel)
func get_image_copy(channel: StringName) -> Image: return current.get_image_copy(channel)
func sample_region(channel: StringName, size: Vector2i, area: Rect2i, scale: Vector2, offset: Vector2, repeat_texture: bool) -> Image:
	return current.sample_region(channel, size, area, scale, offset, repeat_texture)
func sample(channel: StringName, uv: Vector2, repeat_texture: bool) -> Color:
	return current.sample(channel, uv, repeat_texture)
