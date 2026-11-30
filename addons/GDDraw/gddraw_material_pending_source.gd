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
func get_parallax() -> bool: return current.get_parallax()
func get_albedo_tint() -> Color: return current.get_albedo_tint()
func get_untinted_source(): return current.get_untinted_source()
func get_original_source(): return current.get_original_source()
func with_parallax(enabled: bool): return current.with_parallax(enabled)
func baked_albedo_tint(): return current.baked_albedo_tint()
func with_albedo_tint(tint: Color): return current.with_albedo_tint(tint)
func is_valid() -> bool: return current != null and current.is_valid()
func get_fingerprint() -> String: return current.get_fingerprint()
func get_memory_size() -> int: return current.get_memory_size()
func has_image(channel: StringName) -> bool: return current.has_image(channel)
func get_image_copy(channel: StringName, job = null) -> Image: return current.get_image_copy(channel, job)
func sample_region(channel: StringName, size: Vector2i, area: Rect2i, scale: Vector2, offset: Vector2, repeat_texture: bool) -> Image:
	return current.sample_region(channel, size, area, scale, offset, repeat_texture)
func sample(channel: StringName, uv: Vector2, repeat_texture: bool) -> Color:
	return current.sample(channel, uv, repeat_texture)
