@tool
extends RefCounted
## Import project-owned StandardMaterial3D resources into independent snapshots.
const Job := preload("res://addons/GDDraw/gddraw_material_job.gd")
const Source := preload("res://addons/GDDraw/gddraw_material_source.gd")
const Displacement := preload("res://addons/GDDraw/gddraw_material_displacement.gd")
const AlbedoTint := preload("res://addons/GDDraw/gddraw_albedo_tint.gd")
const Paths := preload("res://addons/GDDraw/gddraw_storage_paths.gd")
const RoughnessMap := preload("res://addons/GDDraw/gddraw_roughness_map.gd")
const DEFAULT_FOLDER := "res://gddraw/materials"
const MAX_FILES := 512
var entries: Array[Dictionary] = []
var issues: PackedStringArray = []


func scan(folder: String, additional_folders := PackedStringArray()) -> void:
	entries.clear()
	issues.clear()
	if not folder.begins_with("res://") or folder.contains(".."):
		issues.append("Choose a project folder (res://).")
		return
	var roots := PackedStringArray([folder])
	roots.append_array(Paths.unique_search_folders(additional_folders, true))
	var discovered := Paths.discover_files(roots, PackedStringArray(["tres", "res"]), MAX_FILES)
	issues.append_array(discovered.warnings)
	for resource_path in discovered.paths:
		# Discovery lists paths only; textures load only when selected.
		entries.append({"name": resource_path.get_file().get_basename(), "path": resource_path})


func resolve_entry(index: int) -> Dictionary:
	if index < 0 or index >= entries.size(): return _error("Material is no longer in the library.")
	var entry: Dictionary = entries[index]
	if entry.has("source"): return entry.duplicate()
	var material = ResourceLoader.load(entry.path, "Material", ResourceLoader.CACHE_MODE_IGNORE)
	var result := resolve(material)
	if result.ok:
		result["name"] = material.resource_name if not material.resource_name.is_empty() else entry.name
		result["path"] = entry.path
	return result


static func material_from_choice(choice: Dictionary) -> StandardMaterial3D:
	var source = choice.get("source")
	if not source: return null
	var material := StandardMaterial3D.new()
	material.resource_name = str(choice.get("name", "Material"))
	material.albedo_color = Color.WHITE if source.has_image(&"albedo") else source.get_value(&"albedo")
	material.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	material.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	material.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	for channel in Source.CHANNELS:
		var image: Image = source.get_image_copy(channel)
		if channel == &"ao" and not image and source.get_value(channel) != 1.0:
			image = Image.create_empty(1, 1, false, Image.FORMAT_R8)
			image.fill(Color(source.get_value(channel), 0, 0, 1))
		if image: material.set(str(channel) + "_texture", ImageTexture.create_from_image(image))
		if image and channel == &"heightmap": Displacement.Center.remember(material.heightmap_texture, image)
		if channel in [&"roughness", &"metallic"]: material.set(channel, 1.0 if image else source.get_value(channel))
	material.normal_enabled = material.normal_texture != null
	material.ao_enabled = material.ao_texture != null
	Source.Emission.configure(material, material.emission_texture, source.get_value(&"emission"))
	Source.HeightMap.configure(material, material.heightmap_texture, source.get_parallax())
	var scale: Vector2 = choice.get("scale", Vector2.ONE)
	var offset: Vector2 = choice.get("offset", Vector2.ZERO)
	material.uv1_scale = Vector3(scale.x, scale.y, 1)
	material.uv1_offset = Vector3(offset.x, offset.y, 0)
	material.texture_repeat = choice.get("repeat", true)
	Displacement.attach(material, choice.get("displacement", source.get_displacement()))
	RoughnessMap.attach(material, choice.get("roughness_edit", {}))
	Source.HeightMap.attach_recipe(material, choice.get("height_edit", {}))
	return material


static func save_new(choice: Dictionary, folder: String) -> Dictionary:
	var pending := prepare_save(choice, folder)
	return finish_save(pending) if pending.ok else pending

static func prepare_save(choice: Dictionary, folder: String, job = null, output_path := "") -> Dictionary:
	var paths = preload("res://addons/GDDraw/gddraw_storage_paths.gd")
	folder = paths.normalize_path(folder)
	if not paths.is_writable_project_path(folder) or folder.contains(".."):
		return _error("Choose a project material folder outside the plugin in Settings > File Paths.")
	var title := str(choice.get("name", "")).strip_edges()
	if title.is_empty(): return _error("Enter a material name.")
	var stem := title.validate_filename().strip_edges().trim_suffix(".")
	if stem.is_empty() or stem in [".", ".."]: return _error("Enter a valid material name.")
	var destination := folder.path_join(stem)
	var path := destination.path_join(stem + ".tres")
	if not output_path.is_empty():
		path = paths.normalize_path(output_path)
		if not paths.is_writable_project_path(path) or path.get_extension().to_lower() != "tres":
			return _error("Choose a .tres file inside the project, outside addons/GDDraw.")
		folder = path.get_base_dir()
		destination = folder.path_join(path.get_file().get_basename() + "_assets")
		if FileAccess.file_exists(path): return _error("That material file already exists. Choose another filename.")
	if (output_path.is_empty() and FileAccess.file_exists(folder.path_join(stem + ".tres"))) or FileAccess.file_exists(destination) or DirAccess.dir_exists_absolute(destination):
		return _error("A material with that filename or folder already exists. Choose another name.")
	var source = choice.get("source")
	if not source or not source.is_valid(): return _error("Choose a valid material first.")
	if source.is_loading(): return _error("Wait for material detail to finish loading before saving.")
	if not source.loading_error().is_empty(): return _error(source.loading_error())
	var displacement = choice.get("displacement", source.get_displacement())
	if not displacement is Dictionary or not Displacement.valid_settings(displacement): return _error("Invalid displacement settings.")
	if not displacement.is_empty() and not source.has_image(&"heightmap"): return _error("Displacement requires a height map.")
	if job and job.cancelled(): return Job.cancellation()
	if DirAccess.make_dir_recursive_absolute(folder) != OK: return _error("The material folder could not be created.")
	# Own only this newly created directory; rollback never touches existing assets.
	if DirAccess.make_dir_absolute(destination) != OK: return _error("The material folder could not be created.")
	var written: Array[String] = [destination.path_join(".gdignore")]
	var marker := FileAccess.open(written[0], FileAccess.WRITE)
	if not marker: return _rollback_new(destination, written, "Could not prepare the material folder.")
	marker.close()
	var texture_dir := destination.path_join("textures")
	for channel in Source.CHANNELS:
		if job and not job.report("Saving " + Source.channel_label(channel) + "…", float(Source.CHANNELS.find(channel)) / Source.CHANNELS.size()):
			_rollback_new(destination, written, "")
			return Job.cancellation()
		var image: Image = source.get_image_copy(channel)
		if channel == &"ao" and not image and source.get_value(channel) != 1.0:
			image = Image.create_empty(1, 1, false, Image.FORMAT_R8)
			image.fill(Color(source.get_value(channel), 0, 0, 1))
		if not image: continue
		if DirAccess.make_dir_recursive_absolute(texture_dir) != OK:
			return _rollback_new(destination, written, "The texture folder could not be created.")
		var texture_path := texture_dir.path_join(str(channel) + Source.HeightMap.extension(channel))
		written.append(texture_path)
		if Source.HeightMap.save(image, texture_path) != OK:
			return _rollback_new(destination, written, "Could not save " + str(channel) + ".")
		var config := ConfigFile.new()
		config.set_value("remap", "importer", "texture")
		config.set_value("remap", "type", "CompressedTexture2D")
		for setting in ["compress/mode", "compress/normal_map", "roughness/mode"]: config.set_value("params", setting, 0)
		config.set_value("params", "compress/normal_map", 2)
		config.set_value("params", "detect_3d/compress_to", 0)
		for setting in ["mipmaps/generate", "process/fix_alpha_border"]: config.set_value("params", setting, false)
		written.append(texture_path + ".import")
		if config.save(texture_path + ".import") != OK:
			return _rollback_new(destination, written, "Could not configure the texture import.")
	var height_recipe: Dictionary = choice.get("height_edit", {})
	if not height_recipe.is_empty():
		var input_path := texture_dir.path_join(Source.HeightMap.INPUT_FILE)
		written.append(input_path)
		if not height_recipe.get("image") is Image or Source.HeightMap.save(height_recipe.image, input_path) != OK:
			return _rollback_new(destination, written, "Could not preserve the height input map.")
		var config := ConfigFile.new()
		written.append(input_path + ".import")
		if config.load(texture_dir.path_join("heightmap.exr.import")) != OK or config.save(input_path + ".import") != OK:
			return _rollback_new(destination, written, "Could not configure the height input texture.")
	var recipe: Dictionary = choice.get("roughness_edit", {})
	if not recipe.is_empty():
		var input_path := texture_dir.path_join(RoughnessMap.INPUT_FILE)
		written.append(input_path)
		if not recipe.get("image") is Image or recipe.image.save_png(input_path) != OK:
			return _rollback_new(destination, written, "Could not preserve the roughness input map.")
		var config := ConfigFile.new()
		written.append(input_path + ".import")
		if config.load(texture_dir.path_join("roughness.png.import")) != OK or config.save(input_path + ".import") != OK:
			return _rollback_new(destination, written, "Could not configure the roughness input texture.")
	if job and job.cancelled():
		_rollback_new(destination, written, "")
		return Job.cancellation()
	return {"ok": true, "pending": true, "path": path, "destination": destination, "written": written, "choice": choice}

static func finish_save(pending: Dictionary) -> Dictionary:
	if FileAccess.file_exists(pending.path): return abort_save(pending, "The destination appeared while saving. Choose another name.")
	var material := material_from_choice(pending.choice)
	if not material: return abort_save(pending, "Could not prepare the saved material.")
	for channel in Source.CHANNELS:
		var texture: Texture2D = material.get(str(channel) + "_texture")
		if texture: texture.take_over_path(pending.destination.path_join("textures").path_join(str(channel) + Source.HeightMap.extension(channel)))
	RoughnessMap.bind_path(material, pending.destination.path_join("textures"))
	Source.HeightMap.bind_path(material, pending.destination.path_join("textures"))
	var output: Material = Displacement.output(material)
	output.set_meta("gddraw_import_sources", pending.choice.get("import_sources", PackedStringArray()))
	pending.written.append(pending.path)
	if ResourceSaver.save(output, pending.path, ResourceSaver.FLAG_RELATIVE_PATHS) != OK:
		return abort_save(pending, "The material could not be saved.")
	# Publish only complete outputs to Godot's filesystem importer.
	if DirAccess.remove_absolute(pending.destination.path_join(".gdignore")) != OK:
		return abort_save(pending, "Could not publish the material folder.")
	return {"ok": true, "path": pending.path, "material": output}

static func abort_save(pending: Dictionary, message := "Operation cancelled.") -> Dictionary:
	return _rollback_new(pending.destination, pending.written, message)

static func _rollback_new(destination: String, written: Array[String], message: String) -> Dictionary:
	var marker := destination.path_join(".gdignore")
	for path in written:
		if path != marker: DirAccess.remove_absolute(path)
	if DirAccess.dir_exists_absolute(destination.path_join("textures")): DirAccess.remove_absolute(destination.path_join("textures"))
	if marker in written: DirAccess.remove_absolute(marker)
	DirAccess.remove_absolute(destination)
	return _error(message)


static func resolve(material: Resource) -> Dictionary:
	var draft := capture(material)
	return resolve_draft(draft) if draft.ok else draft

static func validate_settings(material: Resource) -> Dictionary:
	material = Displacement.standard(material)
	if not material: return _error("Use StandardMaterial3D or an unmodified GDDraw displacement material.")
	if not Displacement.valid_settings(Displacement.settings(material)): return _error("Invalid displacement settings.")
	if not Displacement.settings(material).is_empty() and not Source.HeightMap.has_height(material): return _error("Displacement requires a height map.")
	if material.get_script() or material.next_pass: return _error("Scripted and multipass materials are unsupported.")
	if material.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or material.blend_mode != BaseMaterial3D.BLEND_MODE_MIX:
		return _error("Use an opaque material with Mix blending.")
	for feature in ["detail_enabled", "clearcoat_enabled", "anisotropy_enabled", "subsurf_scatter_enabled", "subsurf_scatter_transmittance_enabled", "backlight_enabled", "refraction_enabled", "rim_enabled", "uv1_triplanar", "uv2_triplanar", "albedo_texture_force_srgb", "albedo_texture_msdf", "vertex_color_use_as_albedo", "proximity_fade_enabled", "grow_enabled"]:
		if material.get(feature) == true: return _error("Unsupported setting: " + feature.replace("_", " ") + ".")
	if material.shading_mode != BaseMaterial3D.SHADING_MODE_PER_PIXEL or material.billboard_mode != BaseMaterial3D.BILLBOARD_DISABLED:
		return _error("Use per-pixel shading without billboarding.")
	if not is_equal_approx(material.metallic_specular, 0.5): return _error("Custom specular strength is unsupported.")
	if material.normal_enabled and not Source.valid_unit(material.normal_scale): return _error("Use normal strength between 0 and 1 for material painting.")
	if material.emission_enabled:
		var emission_color: Color = material.emission
		emission_color.a = 1.0
		if material.emission_on_uv2: return _error("Emission painting requires UV1. UV2 emission is unsupported.")
		if ProjectSettings.get_setting(Source.Emission.PHYSICAL_UNITS, false) and (not is_finite(material.emission_intensity) or material.emission_intensity < 0): return _error("Emission intensity must be finite and non-negative.")
		if not Source.Emission.valid_color(emission_color) or not is_finite(material.emission_energy_multiplier) or material.emission_energy_multiplier < 0 or material.emission_energy_multiplier > Source.Emission.MAX_STRENGTH:
			return _error("Use a finite emission color and strength between 0 and 64.")
	if material.ao_enabled and (material.ao_on_uv2 or not is_zero_approx(material.ao_light_affect)):
		return _error("AO painting requires UV1 and the default ambient-only lighting effect.")
	if Source.HeightMap.has_height(material):
		if not is_finite(material.heightmap_scale) or material.heightmap_scale < 0 or material.heightmap_scale > Source.HeightMap.SCALE:
			return _error("Use height depth between 0 and 16 for material painting.")
		if material.heightmap_flip_tangent or material.heightmap_flip_binormal:
			return _error("Height painting requires the default tangent and binormal orientation.")
	var scale := Vector2(material.uv1_scale.x, material.uv1_scale.y)
	var offset := Vector2(material.uv1_offset.x, material.uv1_offset.y)
	for vector in [scale, offset]:
		if not vector.is_finite() or absf(vector.x) > 1000000 or absf(vector.y) > 1000000: return _error("Invalid UV placement.")
	return {"ok": true, "scale": scale, "offset": offset, "repeat": material.texture_repeat, "displacement": Displacement.settings(material)}

## Called on the main thread. Texture reads remain on the rendering thread boundary.
static func capture(material: Resource, image_overrides: Dictionary = {}) -> Dictionary:
	material = Displacement.standard(material)
	var settings := validate_settings(material)
	if not settings.ok: return settings
	settings["displacement_disabled"] = material.get_meta(Displacement.DISABLED, false) == true
	settings["roughness_invert"] = material.get_meta(RoughnessMap.DRAFT_INVERT, false) == true
	settings["parallax"] = Source.HeightMap.parallax_enabled(material)
	var images := {}
	for channel in Source.CHANNELS:
		if channel in [&"normal", &"ao", &"emission"] and not material.get(str(channel) + "_enabled"): continue
		if channel == &"heightmap" and not Source.HeightMap.has_height(material): continue
		var texture: Texture2D = material.get(str(channel) + "_texture")
		if not texture: continue
		var input: Image = image_overrides[channel] if image_overrides.has(channel) else texture.get_image()
		if not input or input.is_empty(): return _error("A source texture could not be read.")
		images[channel] = input
		if channel == &"heightmap": settings["height_path"] = texture.resource_path
	var selectors := {}
	for channel in [&"roughness", &"metallic", &"ao"]: selectors[channel] = material.get(str(channel) + "_texture_channel")
	settings.merge({"images": images, "albedo": material.albedo_color, "roughness": material.roughness, "metallic": material.metallic, "normal_scale": material.normal_scale, "height_scale": material.heightmap_scale, "height_invert": material.heightmap_flip_texture, "selectors": selectors})
	settings.merge({"emission": material.emission if material.emission_enabled else Color.BLACK, "emission_strength": Source.Emission.normalized_strength(material) if material.emission_enabled else 0.0, "emission_operator": material.emission_operator})
	return settings

## Pure CPU work on owned image copies. Safe to run without touching the scene tree.
static func height_image(input: Image, path: String, job = null) -> Dictionary:
	if path.get_extension().to_lower() == "png" and FileAccess.file_exists(path):
		var file := FileAccess.open(path, FileAccess.READ)
		if not file or file.get_length() > 64 * 1024 * 1024: return _error("Height PNG is unreadable or exceeds 64 MiB.")
		var bytes := file.get_buffer(file.get_length())
		if bytes.size() >= 33 and bytes[24] == 16:
			return preload("res://addons/GDDraw/gddraw_height_png.gd").decode(bytes, job)
	return {"ok": true, "image": input}

static func resolve_draft(draft: Dictionary, job = null) -> Dictionary:
	var timings := {}
	var maximum := int(draft.get("max_texture_size", 0))
	if maximum < 0 or maximum > Source.MAX_DIMENSION: return _error("Invalid maximum texture size.")
	var requested: Vector2i = draft.get("texture_size", Vector2i.ZERO)
	if requested != Vector2i.ZERO and (requested.x <= 0 or requested.y <= 0 or requested.x > Source.MAX_DIMENSION or requested.y > Source.MAX_DIMENSION or requested.x * requested.y > 64 * 1024 * 1024):
		return _error("Texture dimensions must be positive, at most 16384 per edge, and at most 64 megapixels.")
	var maps := {}
	var roughness_edit := {}
	var height_edit := {}
	var tint: Color = draft.albedo
	var emission_seed := Source.Emission.prepare(null, draft.get("emission", Color.BLACK), draft.get("emission_strength", 1.0), draft.get("emission_operator", BaseMaterial3D.EMISSION_OP_MULTIPLY), job)
	if not emission_seed: return _error("Invalid emission color or strength; use finite values and strength between 0 and 64.")
	var emission := emission_seed.get_pixel(0, 0)
	if not Source.valid_unit(tint.r) or not Source.valid_unit(tint.g) or not Source.valid_unit(tint.b): return _error("HDR albedo is unsupported.")
	tint.a = 1.0
	for channel in draft.images:
		var started := Time.get_ticks_usec()
		if job and not job.report("Preparing " + Source.channel_label(channel) + "…", float(Source.CHANNELS.find(channel)) / Source.CHANNELS.size()): return Job.cancellation()
		var input: Image = draft.images[channel]
		if not input or input.is_empty(): return _error("A source texture could not be read.")
		input = input.duplicate()
		if input.is_compressed() and input.decompress() != OK: return _error("A source texture could not be decompressed.")
		if channel == &"heightmap":
			var path := str(draft.get("height_path", ""))
			var decoded := height_image(input, path, job)
			if not decoded.ok: return decoded
			input = decoded.image
			if input.get_width() > Source.MAX_DIMENSION or input.get_height() > Source.MAX_DIMENSION: return _error("Height texture is too large.")
			input.clear_mipmaps()
			input.convert(Image.FORMAT_RF)
			if not Source.HeightMap.valid(input): return _error("Height values must be finite and between 0 and 1.")
			var height_size := requested if requested != Vector2i.ZERO else fitted_size(input.get_size(), maximum)
			if height_size != input.get_size(): input.resize(height_size.x, height_size.y, Image.INTERPOLATE_TRILINEAR)
			input.clear_mipmaps()
			if draft.get("height_record", false):
				height_edit = {"image": input.duplicate(), "depth": float(draft.height_scale), "invert": bool(draft.height_invert), "label": str(draft.get("height_label", "Height input"))}
			maps[channel] = Source.HeightMap.prepare(input, draft.height_scale, draft.height_invert)
			timings[str(channel) + "_ms"] = (Time.get_ticks_usec() - started) / 1000.0
			continue
		if channel == &"emission":
			if input.get_width() > Source.MAX_DIMENSION or input.get_height() > Source.MAX_DIMENSION: return _error("Emission texture is too large.")
			var emission_size := requested if requested != Vector2i.ZERO else fitted_size(input.get_size(), maximum)
			if emission_size != input.get_size(): input.resize(emission_size.x, emission_size.y, Image.INTERPOLATE_TRILINEAR)
			maps[channel] = Source.Emission.prepare(input, draft.get("emission", Color.BLACK), draft.get("emission_strength", 1.0), draft.get("emission_operator", BaseMaterial3D.EMISSION_OP_MULTIPLY), job)
			if job and job.cancelled(): return Job.cancellation()
			if not maps[channel]: return _error("Emission pixels must be finite, non-negative, and within the supported HDR range.")
			timings["emission_ms"] = (Time.get_ticks_usec() - started) / 1000.0
			continue
		if input.get_format() not in [Image.FORMAT_R8, Image.FORMAT_RG8, Image.FORMAT_RGB8, Image.FORMAT_RGBA8, Image.FORMAT_L8, Image.FORMAT_LA8]: return _error("HDR texture formats are unsupported.")
		if input.get_width() > Source.MAX_DIMENSION or input.get_height() > Source.MAX_DIMENSION: return _error("A source texture is too large.")
		input.clear_mipmaps()
		input.convert(Image.FORMAT_RGBA8)
		var output_size := requested if requested != Vector2i.ZERO else fitted_size(input.get_size(), maximum)
		if output_size != input.get_size():
			# Filter the original image before channel conversion and PNG encoding.
			# Normal RG is reconstructed and normalized by NormalMap.prepare below.
			input.resize(output_size.x, output_size.y, Image.INTERPOLATE_TRILINEAR)
			input.clear_mipmaps()
		if channel == &"normal":
			maps[channel] = Source.NormalMap.prepare(input, draft.normal_scale, false, job)
			timings[str(channel) + "_ms"] = (Time.get_ticks_usec() - started) / 1000.0
			if job and job.cancelled(): return Job.cancellation()
			continue
		if channel == &"albedo":
			AlbedoTint.apply(input, tint, true)
			maps[channel] = input
			timings[str(channel) + "_ms"] = (Time.get_ticks_usec() - started) / 1000.0
			continue
		var factor := 1.0 if channel == &"ao" else float(draft[channel])
		var invert: bool = channel == &"roughness" and draft.get("roughness_invert", false) == true
		if channel == &"roughness" and (invert or draft.get("roughness_record", false)):
			roughness_edit = {"image": input.duplicate(), "invert": invert, "channel": int(draft.selectors[channel]), "value": factor, "label": str(draft.get("roughness_label", "Roughness input"))}
		if draft.selectors[channel] == BaseMaterial3D.TEXTURE_CHANNEL_RED and factor == 1.0 and not invert:
			input.convert(Image.FORMAT_R8)
			maps[channel] = input
			timings[str(channel) + "_ms"] = (Time.get_ticks_usec() - started) / 1000.0
			continue
		var bytes := input.get_data()
		var output := PackedByteArray()
		output.resize(input.get_width() * input.get_height())
		var selector := int(draft.selectors[channel])
		for i in range(output.size()):
			var value := bytes[i * 4 + clampi(selector, 0, 3)] / 255.0
			if selector == BaseMaterial3D.TEXTURE_CHANNEL_GRAYSCALE: value = (bytes[i * 4] + bytes[i * 4 + 1] + bytes[i * 4 + 2]) / (3.0 * 255.0)
			if invert: value = 1.0 - value
			output[i] = roundi(value * factor * 255.0)
		maps[channel] = Image.create_from_data(input.get_width(), input.get_height(), false, Image.FORMAT_R8, output)
		timings[str(channel) + "_ms"] = (Time.get_ticks_usec() - started) / 1000.0
	var source_started := Time.get_ticks_usec()
	var source = Source.create(tint, draft.roughness, draft.metallic, maps, 1.0, draft.get("displacement", {}), draft.get("parallax", true), emission)
	timings["source_ms"] = (Time.get_ticks_usec() - source_started) / 1000.0
	if not source: return _error("Invalid material values.")
	if job and job.cancelled(): return Job.cancellation()
	return {"ok": true, "source": source, "scale": draft.scale, "offset": draft.offset, "repeat": draft.repeat, "displacement": source.get_displacement(), "displacement_disabled": draft.get("displacement_disabled", false), "roughness_edit": roughness_edit, "height_edit": height_edit, "timings": timings}


## A maximum edge length, never an instruction to upscale or make maps square.
static func fitted_size(original: Vector2i, maximum: int) -> Vector2i:
	var longest := maxi(original.x, original.y)
	if maximum <= 0 or longest <= maximum: return original
	return Vector2i(maxi(1, roundi(original.x * float(maximum) / longest)), maxi(1, roundi(original.y * float(maximum) / longest)))

static func _error(message: String) -> Dictionary:
	return {"ok": false, "message": message}
