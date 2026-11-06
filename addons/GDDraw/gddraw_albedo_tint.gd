@tool
extends RefCounted
## Applied to an owned, composited group image, never its editable children.

static func valid(tint: Variant, opaque: Variant, group: bool) -> bool:
	if not tint is Color or not opaque is bool: return false
	for value in [tint.r, tint.g, tint.b]:
		if not is_finite(value) or value < 0.0 or value > 1.0: return false
	return tint.a == 1.0 and (group or (tint == Color.WHITE and not opaque))


static func color(value: Color, tint: Color, opaque: bool) -> Color:
	if tint == Color.WHITE:
		if opaque: value.a = 1.0
		return value
	var result := (value.srgb_to_linear() * tint.srgb_to_linear()).linear_to_srgb()
	result.a = 1.0 if opaque else value.a
	return result


static func valid_state(state: Dictionary, depth := 0) -> bool:
	if depth > 64 or not valid(state.get("albedo_tint", Color.WHITE), state.get("albedo_opaque", false), state.get("kind", 0) == 1): return false
	for child in state.get("children", []):
		if not child is Dictionary or not valid_state(child, depth + 1): return false
	return true


static func apply(image: Image, tint: Color, opaque: bool, opaque_area: Variant = null, job = null) -> void:
	if tint == Color.WHITE and not opaque: return
	var opaque_all: bool = opaque and (opaque_area == null or opaque_area.encloses(Rect2i(Vector2i.ZERO, image.get_size())))
	if tint == Color.WHITE and opaque_all:
		if image.detect_alpha() == Image.ALPHA_NONE: return
		image.convert(Image.FORMAT_RGB8)
		image.convert(Image.FORMAT_RGBA8)
		return
	# Three byte lookup tables avoid color-space conversions for every pixel.
	var lookup := PackedByteArray()
	lookup.resize(768)
	for value in range(256):
		var mapped := color(Color(value / 255.0, value / 255.0, value / 255.0), tint, false)
		lookup[value] = roundi(mapped.r * 255.0)
		lookup[256 + value] = roundi(mapped.g * 255.0)
		lookup[512 + value] = roundi(mapped.b * 255.0)
	var bytes := image.get_data()
	for offset in range(0, bytes.size(), 4):
		if job and offset % 65536 == 0 and job.cancelled(): return
		bytes[offset] = lookup[bytes[offset]]
		bytes[offset + 1] = lookup[256 + bytes[offset + 1]]
		bytes[offset + 2] = lookup[512 + bytes[offset + 2]]
		if opaque_all or (opaque and opaque_area.has_point(Vector2i((offset / 4) % image.get_width(), (offset / 4) / image.get_width()))): bytes[offset + 3] = 255
	image.set_data(image.get_width(), image.get_height(), false, Image.FORMAT_RGBA8, bytes)
