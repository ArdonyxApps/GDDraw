@tool
extends RefCounted
## Immutable, already-resolved surface values. Resource discovery and conversion
## from StandardMaterial3D belong to a later importer, not this raster model.
## Albedo is encoded sRGB; scalar maps contain linear values in their red channel.
## Images replace the corresponding fallback values; they are not multiplied by
## them. An importer must resolve source tint, factors and selectors beforehand.

const CHANNELS := [&"albedo", &"roughness", &"metallic", &"normal", &"ao", &"heightmap"]
const SCALAR_CHANNELS := [&"roughness", &"metallic", &"ao", &"heightmap"]
const NormalMap := preload("res://addons/GDDraw/gddraw_normal_map.gd")
const HeightMap := preload("res://addons/GDDraw/gddraw_height_map.gd")
const MAX_DIMENSION := 16384

var _values: Dictionary = {}
var _images: Dictionary = {}
var _fingerprint := ""


static func create(albedo := Color.WHITE, roughness := 1.0, metallic := 0.0, images: Dictionary = {}, ao := 1.0):
	if not valid_unit(roughness) or not valid_unit(metallic) or not valid_unit(ao):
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
		if channel not in SCALAR_CHANNELS:
			if candidate.get_format() != Image.FORMAT_RGBA8 or candidate.detect_alpha() != Image.ALPHA_NONE:
				return null
		elif candidate.get_format() != Image.FORMAT_R8:
			return null
	var result = load("res://addons/GDDraw/gddraw_material_source.gd").new()
	result._values = {&"albedo": albedo, &"roughness": roughness, &"metallic": metallic, &"normal": NormalMap.FLAT, &"ao": ao, &"heightmap": 1.0}
	for channel in images:
		var owned: Image = images[channel].duplicate()
		owned.clear_mipmaps()
		result._images[channel] = owned
	var parts := PackedStringArray([JSON.stringify([albedo.r, albedo.g, albedo.b, roughness, metallic])])
	# Preserve legacy fingerprints for old three-channel sources.
	if ao != 1.0: parts.append("ao=" + str(ao))
	for channel in CHANNELS:
		if result._images.has(channel):
			var image: Image = result._images[channel]
			parts.append(str(channel) + str(image.get_size()) + digest(image.get_data()))
	result._fingerprint = digest("|".join(parts).to_utf8_buffer())
	return result


static func valid_unit(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(value) and value >= 0.0 and value <= 1.0


static func channel_label(channel: StringName) -> String:
	return "Height" if channel == &"heightmap" else ("AO" if channel == &"ao" else str(channel).capitalize())


func get_value(channel: StringName) -> Variant:
	return _values.get(channel)


func is_valid() -> bool:
	return _values.size() == CHANNELS.size()


static func digest(bytes: PackedByteArray) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(bytes)
	return context.finish().hex_encode()


func get_fingerprint() -> String:
	return _fingerprint


func has_image(channel: StringName) -> bool:
	return _images.has(channel)


func get_image_copy(channel: StringName) -> Image:
	var image: Image = _images.get(channel)
	return image.duplicate() if image else null


## Returns owned pixels without exposing the immutable source image. Identity
## mapping uses native copies; other placements compute coordinates once per
## axis and reuse rows when nearest-neighbor sampling repeats a source row.
func sample_region(channel: StringName, size: Vector2i, area: Rect2i, scale: Vector2, offset: Vector2, repeat_texture: bool) -> Image:
	var input: Image = _images.get(channel)
	if not input:
		var result := Image.create_empty(area.size.x, area.size.y, false, Image.FORMAT_RGBA8)
		result.fill(sample(channel, Vector2.ZERO, false))
		return result
	var scalar := channel in SCALAR_CHANNELS
	if input.get_size() == size and scale == Vector2.ONE and offset == Vector2.ZERO:
		var result := input.get_region(area)
		if scalar:
			result = Image.create_from_data(area.size.x, area.size.y, false, Image.FORMAT_L8, result.get_data())
			result.convert(Image.FORMAT_RGBA8)
		return result
	var columns := PackedInt32Array()
	columns.resize(area.size.x)
	for x in range(area.size.x):
		# Match Vector2 precision and operation order in the reference sampler.
		var u: float = (((Vector2(area.position + Vector2i(x, 0)) + Vector2(0.5, 0.5)) / Vector2(size)) * scale + offset).x
		if repeat_texture: u = Vector2(fposmod(u, 1.0), 0).x
		columns[x] = clampi(floori(u * input.get_width()), 0, input.get_width() - 1) * (1 if scalar else 4)
	var result := Image.create_empty(area.size.x, area.size.y, false, Image.FORMAT_RGBA8)
	var previous_y := -1
	var row: Image
	for y in range(area.size.y):
		var v: float = (((Vector2(area.position + Vector2i(0, y)) + Vector2(0.5, 0.5)) / Vector2(size)) * scale + offset).y
		if repeat_texture: v = Vector2(0, fposmod(v, 1.0)).y
		var source_y := clampi(floori(v * input.get_height()), 0, input.get_height() - 1)
		if source_y != previous_y:
			var source_bytes := input.get_region(Rect2i(0, source_y, input.get_width(), 1)).get_data()
			var bytes := PackedByteArray()
			bytes.resize(area.size.x * 4)
			for x in range(area.size.x):
				var i := x * 4
				var source_x := columns[x]
				bytes[i] = source_bytes[source_x]
				bytes[i + 1] = source_bytes[source_x if scalar else source_x + 1]
				bytes[i + 2] = source_bytes[source_x if scalar else source_x + 2]
				bytes[i + 3] = 255
			row = Image.create_from_data(area.size.x, 1, false, Image.FORMAT_RGBA8, bytes)
			previous_y = source_y
		result.blit_rect(row, Rect2i(0, 0, area.size.x, 1), Vector2i(0, y))
	return result


func sample(channel: StringName, uv: Vector2, repeat_texture: bool) -> Color:
	var image: Image = _images.get(channel)
	if not image:
		if channel not in SCALAR_CHANNELS:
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
	return Color(color.r, color.r, color.r, 1.0) if channel in SCALAR_CHANNELS else color
