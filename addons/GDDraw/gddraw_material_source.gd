@tool
extends RefCounted
## Immutable, already-resolved surface values. Resource discovery and conversion
## from StandardMaterial3D belong to a later importer, not this raster model.
## Albedo is encoded sRGB; scalar maps contain linear values in their red channel.
## Images replace the corresponding fallback values; they are not multiplied by
## them. An importer must resolve source tint, factors and selectors beforehand.

const CHANNELS := [&"albedo", &"roughness", &"metallic"]
const MAX_DIMENSION := 16384

var _values: Dictionary = {}
var _images: Dictionary = {}


static func create(albedo := Color.WHITE, roughness := 1.0, metallic := 0.0, images: Dictionary = {}):
	if not valid_unit(roughness) or not valid_unit(metallic):
		return null
	for component in [albedo.r, albedo.g, albedo.b]:
		if not valid_unit(component):
			return null
	if albedo.a != 1.0:
		return null
	for channel in images:
		if channel not in CHANNELS:
			return null
		var candidate: Variant = images[channel]
		if not candidate is Image or candidate.is_empty() or candidate.is_compressed():
			return null
		if candidate.get_width() > MAX_DIMENSION or candidate.get_height() > MAX_DIMENSION:
			return null
		# Require explicit decoding/color conversion upstream. Do not reinterpret
		# HDR, packed channels, alpha, or compressed material resources silently.
		if channel == &"albedo":
			if candidate.get_format() != Image.FORMAT_RGBA8 or candidate.detect_alpha() != Image.ALPHA_NONE:
				return null
		elif candidate.get_format() != Image.FORMAT_R8:
			return null
	var result = load("res://addons/GDDraw/gddraw_material_source.gd").new()
	result._values = {&"albedo": albedo, &"roughness": roughness, &"metallic": metallic}
	for channel in images:
		var owned: Image = images[channel].duplicate()
		owned.clear_mipmaps()
		result._images[channel] = owned
	return result


static func valid_unit(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(value) and value >= 0.0 and value <= 1.0


func get_value(channel: StringName) -> Variant:
	return _values.get(channel)


func is_valid() -> bool:
	return _values.size() == CHANNELS.size()


func has_image(channel: StringName) -> bool:
	return _images.has(channel)


func get_image_copy(channel: StringName) -> Image:
	var image: Image = _images.get(channel)
	return image.duplicate() if image else null


func sample(channel: StringName, uv: Vector2, repeat_texture: bool) -> Color:
	var image: Image = _images.get(channel)
	if not image:
		if channel == &"albedo":
			return _values[channel]
		var scalar: float = _values[channel]
		return Color(scalar, scalar, scalar, 1.0)
	var mapped := uv
	if repeat_texture:
		mapped = Vector2(fposmod(uv.x, 1.0), fposmod(uv.y, 1.0))
	var pixel := Vector2i(
		clampi(floori(mapped.x * image.get_width()), 0, image.get_width() - 1),
		clampi(floori(mapped.y * image.get_height()), 0, image.get_height() - 1)
	)
	var color := image.get_pixelv(pixel)
	return color if channel == &"albedo" else Color(color.r, color.r, color.r, 1.0)
