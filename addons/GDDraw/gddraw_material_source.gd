@tool
extends RefCounted
## Immutable, already-resolved surface values. Resource discovery and conversion
## from StandardMaterial3D belong to a later importer, not this raster model.
## Albedo is encoded sRGB; scalar maps contain linear values in their red channel.
## Images replace the corresponding fallback values; they are not multiplied by
## them. An importer must resolve source tint, factors and selectors beforehand.

const CHANNELS := [&"albedo", &"roughness", &"metallic", &"normal", &"ao", &"heightmap", &"emission"]
const Emission := preload("res://addons/GDDraw/gddraw_emission_map.gd")
const SCALAR_CHANNELS := [&"roughness", &"metallic", &"ao", &"heightmap"]
const NormalMap := preload("res://addons/GDDraw/gddraw_normal_map.gd")
const HeightMap := preload("res://addons/GDDraw/gddraw_height_map.gd")
const MAX_DIMENSION := 16384
const AlbedoTint := preload("res://addons/GDDraw/gddraw_albedo_tint.gd")

var _values: Dictionary = {}
var _images: Dictionary = {}
var _fingerprint := ""
var _displacement := {}
var _parallax := true # Legacy sources retain their original height rendering.
var _albedo_tint := Color.WHITE
var _untinted
var _original
const DEFAULTS_META := &"gddraw_material_defaults"

func get_original_source(): return _original if _original else get_untinted_source()

func with_parallax(enabled: bool):
	if enabled == _parallax: return self
	var original = get_original_source()
	if enabled == original.get_parallax(): return original.with_albedo_tint(_albedo_tint)
	var base = get_untinted_source()
	var result = load("res://addons/GDDraw/gddraw_material_source.gd").new()
	result._values = base._values
	result._images = base._images
	result._displacement = base._displacement
	result._parallax = enabled
	result._original = original
	result._fingerprint = _make_fingerprint(result._values, result._images, result._displacement, enabled)
	return result.with_albedo_tint(_albedo_tint)

func get_albedo_tint() -> Color: return _albedo_tint
func get_untinted_source(): return _untinted if _untinted else self

## A reversible variation shares the immutable maps, including all PBR detail.
## Replacing a tint always starts at the original source, never the last shade.
func with_albedo_tint(tint: Color):
	if not AlbedoTint.valid(tint, false, true): return null
	if tint == _albedo_tint: return self
	var base = get_untinted_source()
	if tint == Color.WHITE: return base
	var result = load("res://addons/GDDraw/gddraw_material_source.gd").new()
	result._values = base._values
	result._images = base._images
	result._displacement = base._displacement
	result._parallax = base._parallax
	result._untinted = base
	result._original = base.get_original_source()
	result._albedo_tint = tint
	result._fingerprint = digest((base.get_fingerprint() + ":tint=" + var_to_str(tint)).to_utf8_buffer())
	return result

## A newly saved material has the visible tint baked into its portable maps.
## Keep its quick settings neutral without copying unchanged detail maps.
func baked_albedo_tint():
	if _albedo_tint == Color.WHITE and _original == null and not has_meta(DEFAULTS_META): return self
	var result = load("res://addons/GDDraw/gddraw_material_source.gd").new()
	result._values = _values.duplicate()
	result._images = _images.duplicate()
	if has_image(&"albedo"):
		if _albedo_tint != Color.WHITE: result._images[&"albedo"] = get_image_copy(&"albedo")
		result._values[&"albedo"] = Color.WHITE
	else: result._values[&"albedo"] = get_value(&"albedo")
	for channel in [&"roughness", &"metallic"]:
		if has_image(channel): result._values[channel] = 1.0
	result._displacement = _displacement
	result._parallax = _parallax
	result._fingerprint = _make_fingerprint(result._values, result._images, _displacement, _parallax)
	return result

func resolved_source(): return self
func is_loading() -> bool: return false
func loading_error() -> String: return ""


static func create(albedo := Color.WHITE, roughness := 1.0, metallic := 0.0, images: Dictionary = {}, ao := 1.0, displacement: Dictionary = {}, parallax := true, emission := Color.BLACK):
	if not Emission.valid_color(emission): return null
	if not preload("res://addons/GDDraw/gddraw_material_displacement.gd").valid_settings(displacement): return null
	if not displacement.is_empty() and not images.has(&"heightmap"): return null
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
		if channel == &"emission":
			if not Emission.valid(candidate): return null
		elif channel not in SCALAR_CHANNELS:
			if candidate.get_format() != Image.FORMAT_RGBA8 or candidate.detect_alpha() != Image.ALPHA_NONE:
				return null
		elif channel == &"heightmap":
			if not HeightMap.valid(candidate): return null
		elif candidate.get_format() != Image.FORMAT_R8:
			return null
	var result = load("res://addons/GDDraw/gddraw_material_source.gd").new()
	result._values = {&"albedo": albedo, &"roughness": roughness, &"metallic": metallic, &"normal": NormalMap.FLAT, &"ao": ao, &"heightmap": 1.0, &"emission": emission}
	if images.has(&"emission"): result._values[&"emission"] = Color.BLACK
	result._displacement = displacement.duplicate()
	result._parallax = parallax
	for channel in images:
		var owned: Image = images[channel].duplicate()
		owned.clear_mipmaps()
		result._images[channel] = owned
	result._fingerprint = _make_fingerprint(result._values, result._images, displacement, parallax)
	return result

static func _make_fingerprint(values: Dictionary, images: Dictionary, displacement: Dictionary, parallax: bool) -> String:
	var albedo: Color = values[&"albedo"]
	var parts := PackedStringArray([JSON.stringify([albedo.r, albedo.g, albedo.b, values[&"roughness"], values[&"metallic"]])])
	# Preserve legacy fingerprints for old three-channel sources.
	if values[&"ao"] != 1.0: parts.append("ao=" + str(values[&"ao"]))
	if values.get(&"emission", Color.BLACK) != Color.BLACK: parts.append("emission=" + var_to_str(values[&"emission"]))
	if not displacement.is_empty(): parts.append("displacement=" + JSON.stringify(displacement))
	if images.has(&"heightmap") and not parallax: parts.append("parallax=false")
	for channel in CHANNELS:
		if images.has(channel):
			var image: Image = images[channel]
			parts.append(str(channel) + str(image.get_size()) + digest(image.get_data()))
			if channel == &"heightmap" and image.get_format() == Image.FORMAT_RF: parts.append("height:float32")
	return digest("|".join(parts).to_utf8_buffer())


static func valid_unit(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(value) and value >= 0.0 and value <= 1.0


static func channel_label(channel: StringName) -> String:
	return "Height" if channel == &"heightmap" else ("AO" if channel == &"ao" else str(channel).capitalize())


func get_value(channel: StringName) -> Variant:
	if channel == &"albedo" and _untinted: return AlbedoTint.color(_values[channel], _albedo_tint, false)
	if channel == &"emission": return _values.get(channel, Color.BLACK)
	return _values.get(channel)

func get_displacement() -> Dictionary:
	return _displacement.duplicate()

func get_parallax() -> bool:
	return _parallax


func is_valid() -> bool:
	return _values.size() == CHANNELS.size() or (_values.size() == CHANNELS.size() - 1 and not _values.has(&"emission"))


static func digest(bytes: PackedByteArray) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(bytes)
	return context.finish().hex_encode()


func get_fingerprint() -> String:
	return _fingerprint


func get_memory_size() -> int:
	var bytes := 0
	for channel in _images:
		var image: Image = _images[channel]
		bytes += image.get_width() * image.get_height() * (16 if channel == &"emission" else (1 if channel in SCALAR_CHANNELS and image.get_format() != Image.FORMAT_RF else 4))
	return bytes


func has_image(channel: StringName) -> bool:
	return _images.has(channel)


func get_image_copy(channel: StringName, job = null) -> Image:
	if job and job.cancelled(): return null
	var image: Image = _images.get(channel)
	var result: Image = image.duplicate() if image else null
	if result and channel == &"albedo" and _untinted: AlbedoTint.apply(result, _albedo_tint, false, null, job)
	if job and job.cancelled(): return null
	return result


## Returns owned pixels without exposing the immutable source image. Identity
## mapping uses native copies; other placements compute coordinates once per
## axis and reuse rows when nearest-neighbor sampling repeats a source row.
func sample_region(channel: StringName, size: Vector2i, area: Rect2i, scale: Vector2, offset: Vector2, repeat_texture: bool) -> Image:
	if channel == &"albedo" and _untinted:
		var tinted: Image = _untinted.sample_region(channel, size, area, scale, offset, repeat_texture)
		AlbedoTint.apply(tinted, _albedo_tint, false)
		return tinted
	if channel == &"heightmap": return _height_region(size, area, scale, offset, repeat_texture)
	if channel == &"emission": return _emission_region(size, area, scale, offset, repeat_texture)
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


func _emission_region(size: Vector2i, area: Rect2i, scale: Vector2, offset: Vector2, repeat_texture: bool) -> Image:
	var input: Image = _images.get(&"emission")
	var result := Image.create_empty(area.size.x, area.size.y, false, Image.FORMAT_RGBAF)
	if not input:
		result.fill(get_value(&"emission"))
		return result
	if input.get_size() == size and scale == Vector2.ONE and offset == Vector2.ZERO: return input.get_region(area)
	var columns := PackedInt32Array()
	for x in area.size.x:
		var u: float = (((Vector2(area.position + Vector2i(x, 0)) + Vector2(0.5, 0.5)) / Vector2(size)) * scale + offset).x
		if repeat_texture: u = Vector2(fposmod(u, 1.0), 0).x
		columns.append(clampi(floori(u * input.get_width()), 0, input.get_width() - 1) * 4)
	var previous_y := -1
	var row: Image
	for y in area.size.y:
		var v: float = (((Vector2(area.position + Vector2i(0, y)) + Vector2(0.5, 0.5)) / Vector2(size)) * scale + offset).y
		if repeat_texture: v = Vector2(0, fposmod(v, 1.0)).y
		var source_y := clampi(floori(v * input.get_height()), 0, input.get_height() - 1)
		if source_y != previous_y:
			var source_pixels := input.get_region(Rect2i(0, source_y, input.get_width(), 1)).get_data().to_float32_array()
			var pixels := PackedFloat32Array()
			pixels.resize(area.size.x * 4)
			for x in area.size.x:
				for channel in 4: pixels[x * 4 + channel] = source_pixels[columns[x] + channel]
			row = Image.create_from_data(area.size.x, 1, false, Image.FORMAT_RGBAF, pixels.to_byte_array())
			previous_y = source_y
		result.blit_rect(row, Rect2i(0, 0, area.size.x, 1), Vector2i(0, y))
	return result

func _height_region(size: Vector2i, area: Rect2i, scale: Vector2, offset: Vector2, repeat_texture: bool) -> Image:
	var input: Image = _images.get(&"heightmap")
	var result := Image.create_empty(area.size.x, area.size.y, false, Image.FORMAT_RGBAF)
	if not input:
		result.fill(Color.WHITE)
		return result
	if input.get_size() == size and scale == Vector2.ONE and offset == Vector2.ZERO:
		result = input.get_region(area)
		result.convert(Image.FORMAT_RGBAF)
		var values := result.get_data().to_float32_array()
		for i in range(0, values.size(), 4):
			values[i + 1] = values[i]
			values[i + 2] = values[i]
		result.set_data(area.size.x, area.size.y, false, Image.FORMAT_RGBAF, values.to_byte_array())
		return result
	var columns := PackedInt32Array()
	var next_columns := PackedInt32Array()
	var weights := PackedFloat32Array()
	columns.resize(area.size.x)
	next_columns.resize(area.size.x)
	weights.resize(area.size.x)
	for x in range(area.size.x):
		var u: float = (((Vector2(area.position + Vector2i(x, 0)) + Vector2(0.5, 0.5)) / Vector2(size)) * scale + offset).x
		if repeat_texture: u = Vector2(fposmod(u, 1), 0).x
		var coordinate := u * input.get_width() - 0.5
		var left := floori(coordinate)
		columns[x] = posmod(left, input.get_width()) if repeat_texture else clampi(left, 0, input.get_width() - 1)
		next_columns[x] = posmod(left + 1, input.get_width()) if repeat_texture else clampi(left + 1, 0, input.get_width() - 1)
		weights[x] = coordinate - left
	var previous_y := -1
	var top_values := PackedFloat32Array()
	var bottom_values := PackedFloat32Array()
	for y in range(area.size.y):
		var v: float = (((Vector2(area.position + Vector2i(0, y)) + Vector2(0.5, 0.5)) / Vector2(size)) * scale + offset).y
		if repeat_texture: v = Vector2(0, fposmod(v, 1)).y
		var coordinate := v * input.get_height() - 0.5
		var top := floori(coordinate)
		if previous_y != top or top_values.is_empty():
			var source_y := posmod(top, input.get_height()) if repeat_texture else clampi(top, 0, input.get_height() - 1)
			var next_y := posmod(top + 1, input.get_height()) if repeat_texture else clampi(top + 1, 0, input.get_height() - 1)
			var top_row := input.get_region(Rect2i(0, source_y, input.get_width(), 1))
			var bottom_row := input.get_region(Rect2i(0, next_y, input.get_width(), 1))
			top_row.convert(Image.FORMAT_RF)
			bottom_row.convert(Image.FORMAT_RF)
			top_values = top_row.get_data().to_float32_array()
			bottom_values = bottom_row.get_data().to_float32_array()
			previous_y = top
		var values := PackedFloat32Array()
		values.resize(area.size.x * 4)
		for x in range(area.size.x):
			var height := lerpf(lerpf(top_values[columns[x]], top_values[next_columns[x]], weights[x]), lerpf(bottom_values[columns[x]], bottom_values[next_columns[x]], weights[x]), coordinate - top)
			values[x * 4] = height
			values[x * 4 + 1] = height
			values[x * 4 + 2] = height
			values[x * 4 + 3] = 1.0
		var row := Image.create_from_data(area.size.x, 1, false, Image.FORMAT_RGBAF, values.to_byte_array())
		result.blit_rect(row, Rect2i(0, 0, area.size.x, 1), Vector2i(0, y))
	return result

func sample(channel: StringName, uv: Vector2, repeat_texture: bool) -> Color:
	if channel == &"albedo" and _untinted: return AlbedoTint.color(_untinted.sample(channel, uv, repeat_texture), _albedo_tint, false)
	var image: Image = _images.get(channel)
	if not image:
		if channel not in SCALAR_CHANNELS:
			return get_value(channel)
		var scalar: float = _values[channel]
		return Color(scalar, scalar, scalar, 1.0)
	var mapped := uv
	if repeat_texture:
		mapped = Vector2(fposmod(uv.x, 1.0), fposmod(uv.y, 1.0))
	if channel == &"heightmap":
		var coordinate := mapped * Vector2(image.get_size()) - Vector2(0.5, 0.5)
		var corner := Vector2i(coordinate.floor())
		var fraction := coordinate - Vector2(corner)
		var samples := PackedFloat32Array()
		for delta in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(0, 1), Vector2i.ONE]:
			var p: Vector2i = corner + delta
			p.x = posmod(p.x, image.get_width()) if repeat_texture else clampi(p.x, 0, image.get_width() - 1)
			p.y = posmod(p.y, image.get_height()) if repeat_texture else clampi(p.y, 0, image.get_height() - 1)
			samples.append(image.get_pixelv(p).r)
		var height := lerpf(lerpf(samples[0], samples[1], fraction.x), lerpf(samples[2], samples[3], fraction.x), fraction.y)
		return Color(height, height, height, 1)
	var pixel := Vector2i(
		clampi(floori(mapped.x * image.get_width()), 0, image.get_width() - 1),
		clampi(floori(mapped.y * image.get_height()), 0, image.get_height() - 1)
	)
	var color := image.get_pixelv(pixel)
	return Color(color.r, color.r, color.r, 1.0) if channel in SCALAR_CHANNELS else color
