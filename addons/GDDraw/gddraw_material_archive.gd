@tool
extends RefCounted
## Data-only material archive codec. Never loads Resource scripts or source paths.

const Source := preload("res://addons/GDDraw/gddraw_material_source.gd")
const Payload := preload("res://addons/GDDraw/gddraw_material_layer.gd")
const MAX_IMAGE_BYTES := 256 * 1024 * 1024


static func encode(state: Dictionary, files: Dictionary) -> Dictionary:
	var layer = Payload.from_state(state)
	if not layer: return _error("Invalid material payload.")
	if not layer.loading_message().is_empty(): return _error(layer.loading_message())
	var source = layer.get_source()
	var original = source.get_original_source()
	var tint: Color = source.get_albedo_tint()
	source = source.get_untinted_source()
	var albedo: Color = source.get_value(&"albedo")
	var recipe := {
		"albedo": [albedo.r, albedo.g, albedo.b, 1.0],
		"roughness": source.get_value(&"roughness"), "metallic": source.get_value(&"metallic"),
		"ao": source.get_value(&"ao"),
		"displacement": source.get_displacement(),
		"parallax": source.get_parallax(),
		"maps": {},
	}
	if tint != Color.WHITE: recipe["albedo_tint"] = [tint.r, tint.g, tint.b, 1.0]
	var emission: Color = source.get_value(&"emission")
	if emission != Color.BLACK: recipe["emission"] = [emission.r, emission.g, emission.b, 1.0]
	if source.get_parallax() != original.get_parallax(): recipe["original_parallax"] = original.get_parallax()
	var defaults: Dictionary = original.get_meta(Source.DEFAULTS_META, {})
	if not defaults.is_empty():
		recipe["asset_defaults"] = {"path": defaults.get("path", ""), "uid": defaults.get("uid", ""), "scale": [defaults.scale.x, defaults.scale.y], "offset": [defaults.offset.x, defaults.offset.y], "repeat": defaults.repeat}
	for channel in Source.CHANNELS:
		if source.has_image(channel):
			var result := _store_image(source.get_image_copy(channel), files)
			if not result.ok: return result
			recipe.maps[channel] = result.descriptor
	var coverage := _store_image(layer.get_coverage_copy(), files)
	if not coverage.ok: return coverage
	return {"ok": true, "material": {
		"source": recipe, "coverage": coverage.descriptor,
		"uv_scale": [layer.uv_scale.x, layer.uv_scale.y],
		"uv_offset": [layer.uv_offset.x, layer.uv_offset.y], "repeat": layer.repeat_texture,
	}}


static func decode(value: Variant, reader: ZIPReader, entries: PackedStringArray, sources: Dictionary) -> Dictionary:
	if not value is Dictionary or not value.get("source") is Dictionary: return _error("Missing material recipe.")
	var recipe: Dictionary = value.source
	var emission_data = recipe.get("emission", [0.0, 0.0, 0.0, 1.0])
	if not emission_data is Array or emission_data.size() != 4: return _error("Invalid material emission.")
	for component in emission_data:
		if not (component is int or component is float) or not is_finite(component) or component < 0 or component > Source.Emission.MAX_VALUE: return _error("Invalid material emission.")
	var emission := Color(emission_data[0], emission_data[1], emission_data[2], emission_data[3])
	if not Source.Emission.valid_color(emission): return _error("Invalid material emission.")
	var color: Variant = recipe.get("albedo")
	if not color is Array or color.size() != 4: return _error("Invalid material albedo.")
	for component in color:
		if not Source.valid_unit(component): return _error("Invalid material albedo component.")
	if color[3] != 1.0 or not Source.valid_unit(recipe.get("roughness")) or not Source.valid_unit(recipe.get("metallic")) or not Source.valid_unit(recipe.get("ao", 1.0)):
		return _error("Invalid material surface values.")
	if not recipe.get("maps") is Dictionary: return _error("Invalid material maps.")
	if not recipe.get("parallax", true) is bool: return _error("Invalid parallax setting.")
	if not recipe.get("original_parallax", recipe.get("parallax", true)) is bool: return _error("Invalid original parallax setting.")
	var defaults: Dictionary = {}
	if recipe.has("asset_defaults"):
		var data = recipe.asset_defaults
		if not data is Dictionary or not data.get("path") is String or not data.get("uid") is String or not _valid_vector(data.get("scale")) or not _valid_vector(data.get("offset")) or not data.get("repeat") is bool: return _error("Invalid saved material defaults.")
		defaults = {"path": data.path, "uid": data.uid, "scale": Vector2(data.scale[0], data.scale[1]), "offset": Vector2(data.offset[0], data.offset[1]), "repeat": data.repeat}
	var tint_data = recipe.get("albedo_tint", [1.0, 1.0, 1.0, 1.0])
	if not tint_data is Array or tint_data.size() != 4 or tint_data[3] != 1.0: return _error("Invalid material tint.")
	for component in tint_data:
		if not Source.valid_unit(component): return _error("Invalid material tint.")
	var tint := Color(tint_data[0], tint_data[1], tint_data[2], 1.0)
	for channel in recipe.maps:
		if channel not in Source.CHANNELS: return _error("Unsupported material channel.")
	for key in ["uv_scale", "uv_offset"]:
		if not _valid_vector(value.get(key)): return _error("Invalid material placement.")
	if not value.get("repeat") is bool: return _error("Invalid material repetition setting.")
	# Canonical validated metadata makes source sharing independent of file order.
	var source_key := JSON.stringify(recipe, "", true)
	var base_recipe := recipe.duplicate()
	base_recipe.erase("albedo_tint")
	base_recipe["parallax"] = recipe.get("original_parallax", recipe.get("parallax", true))
	base_recipe.erase("original_parallax")
	var base_key := JSON.stringify(base_recipe, "", true)
	var source = sources.get(source_key)
	if not source and sources.has(base_key):
		source = sources[base_key].with_parallax(recipe.get("parallax", true)).with_albedo_tint(tint)
		sources[source_key] = source
	if not source:
		var maps := {}
		for channel in recipe.maps:
			var result := _read_image(recipe.maps[channel], reader, entries, channel in Source.SCALAR_CHANNELS, channel == &"heightmap", channel == &"emission")
			if not result.ok: return result
			maps[channel] = result.image
		if not recipe.get("displacement", {}) is Dictionary: return _error("Invalid displacement settings.")
		source = Source.create(Color(color[0], color[1], color[2], color[3]), recipe.roughness, recipe.metallic, maps, recipe.get("ao", 1.0), recipe.get("displacement", {}), recipe.get("original_parallax", recipe.get("parallax", true)), emission)
		if not source: return _error("Unsupported material source data.")
		if not defaults.is_empty(): source.set_meta(Source.DEFAULTS_META, defaults)
		sources[base_key] = source
		source = source.with_parallax(recipe.get("parallax", true)).with_albedo_tint(tint)
		sources[source_key] = source
	var mask := _read_image(value.get("coverage"), reader, entries, true)
	if not mask.ok: return mask
	var layer = Payload.create(source, mask.image)
	if not layer: return _error("Invalid material coverage.")
	layer.uv_scale = Vector2(value.uv_scale[0], value.uv_scale[1])
	layer.uv_offset = Vector2(value.uv_offset[0], value.uv_offset[1])
	layer.repeat_texture = value.repeat
	return {"ok": true, "state": layer.capture_state()}


static func _store_image(image: Image, files: Dictionary) -> Dictionary:
	if image.get_format() == Image.FORMAT_RGBAF:
		var raw := image.get_data()
		if raw.size() > MAX_IMAGE_BYTES: return _error("Emission image exceeds the archive limit.")
		var raw_path := "materials/images/" + Source.digest(raw) + ".rgba32f"
		files[raw_path] = raw
		return {"ok": true, "descriptor": {"path": raw_path, "size": [image.get_width(), image.get_height()], "encoding": "rgba32f"}}
	if image.get_format() == Image.FORMAT_RF:
		var raw := image.get_data()
		if raw.size() > MAX_IMAGE_BYTES: return _error("Height image exceeds the archive limit.")
		var raw_path := "materials/images/" + Source.digest(raw) + ".rf32"
		files[raw_path] = raw
		return {"ok": true, "descriptor": {"path": raw_path, "size": [image.get_width(), image.get_height()], "encoding": "rf32"}}
	var bytes := image.save_png_to_buffer()
	if bytes.is_empty() or bytes.size() > MAX_IMAGE_BYTES: return _error("Could not encode material image.")
	var path := "materials/images/" + Source.digest(bytes) + ".png"
	files[path] = bytes # Content-addressed assets are written once across layers/targets.
	return {"ok": true, "descriptor": {"path": path, "size": [image.get_width(), image.get_height()]}}


static func _read_image(value: Variant, reader: ZIPReader, entries: PackedStringArray, scalar: bool, height_precision := false, emission_precision := false) -> Dictionary:
	if not value is Dictionary or not _valid_vector(value.get("size")): return _error("Invalid material image descriptor.")
	var dimensions: Array = value.size
	for dimension in dimensions:
		if dimension != floor(dimension) or dimension < 1 or dimension > Source.MAX_DIMENSION:
			return _error("Invalid material image dimensions.")
	var path := str(value.get("path", ""))
	if not path.begins_with("materials/images/") or path.contains("..") or path.contains("\\") or path.contains(":") or path not in entries:
		return _error("Missing material image or unsafe path.")
	var bytes := reader.read_file(path)
	if value.get("encoding", "") == "rgba32f":
		if not emission_precision or bytes.size() > MAX_IMAGE_BYTES or bytes.size() != int(dimensions[0]) * int(dimensions[1]) * 16: return _error("Invalid float emission image size or channel.")
		if path.get_file() != Source.digest(bytes) + ".rgba32f": return _error("Emission image checksum mismatch.")
		var image := Image.create_from_data(int(dimensions[0]), int(dimensions[1]), false, Image.FORMAT_RGBAF, bytes)
		if not Source.Emission.valid(image): return _error("Invalid float emission values.")
		return {"ok": true, "image": image}
	if value.get("encoding", "") == "rf32":
		if not height_precision or bytes.size() > MAX_IMAGE_BYTES or bytes.size() != int(dimensions[0]) * int(dimensions[1]) * 4:
			return _error("Invalid float height image size or channel.")
		if path.get_file() != Source.digest(bytes) + ".rf32": return _error("Height image checksum mismatch.")
		var height_image := Image.create_from_data(int(dimensions[0]), int(dimensions[1]), false, Image.FORMAT_RF, bytes)
		if not Source.HeightMap.valid(height_image): return _error("Invalid float height values.")
		return {"ok": true, "image": height_image}
	if not str(value.get("encoding", "")).is_empty(): return _error("Unsupported material image encoding.")
	if bytes.size() < 24 or bytes.size() > MAX_IMAGE_BYTES: return _error("Invalid material image size.")
	# Check PNG signature and declared dimensions before the decoder allocates.
	if bytes.slice(0, 8) != PackedByteArray([137, 80, 78, 71, 13, 10, 26, 10]): return _error("Invalid material PNG.")
	var width := (int(bytes[16]) << 24) | (int(bytes[17]) << 16) | (int(bytes[18]) << 8) | int(bytes[19])
	var height := (int(bytes[20]) << 24) | (int(bytes[21]) << 16) | (int(bytes[22]) << 8) | int(bytes[23])
	if width != int(dimensions[0]) or height != int(dimensions[1]): return _error("Material image dimensions do not match the manifest.")
	if path.get_file() != Source.digest(bytes) + ".png": return _error("Material image checksum mismatch.")
	var image := Image.new()
	if image.load_png_from_buffer(bytes) != OK or image.get_size() != Vector2i(width, height): return _error("Could not decode material image.")
	image.convert(Image.FORMAT_R8 if scalar else Image.FORMAT_RGBA8)
	return {"ok": true, "image": image}


static func _valid_vector(value: Variant) -> bool:
	if not value is Array or value.size() != 2: return false
	for component in value:
		if not (component is int or component is float) or not is_finite(component) or absf(component) > 1000000:
			return false
	return true


static func _error(message: String) -> Dictionary:
	return {"ok": false, "message": message}
