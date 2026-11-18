@tool
extends RefCounted
## Discovery is metadata-only. Decode only the selected maps; never extract ZIPs.
const Library := preload("res://addons/GDDraw/gddraw_material_library.gd")
const Paths := preload("res://addons/GDDraw/gddraw_storage_paths.gd")
const BlendImages := preload("res://addons/GDDraw/gddraw_blend_images.gd")
const BLEND_NOTE := "Packed textures recovered without Blender. Review channel assignments: Blender shader nodes, procedural effects, and color adjustments are not converted."
const GROUPING_NOTE := "Grouped matching maps by ignoring image precision or copy suffixes after channel names. Original filenames are unchanged."
const IMAGE_EXTENSIONS := ["png", "jpg", "jpeg", "webp"]
const UNSUPPORTED_IMAGE_EXTENSIONS := ["exr", "hdr", "tif", "tiff", "tga", "dds"]
const MAX_FILES := 512
const MAX_FILE_BYTES := 64 * 1024 * 1024
const MAX_ARCHIVE_BYTES := 256 * 1024 * 1024
const MAX_EXPANDED_BYTES := 512 * 1024 * 1024
const MAX_PIXELS := 64 * 1024 * 1024
const ALIASES := {
	"albedo": ["base_color", "basecolour", "basecolor", "albedo", "diffuse", "diff", "color", "colour", "col"],
	"roughness": ["roughness", "rough", "rgh", "smoothness"],
	"metallic": ["metallic", "metalness", "metal"],
	"normal": ["normal_opengl", "normal_directx", "normal_open_gl", "normal_direct_x", "nor_opengl", "nor_directx", "normal_gl", "normal_dx", "nor_gl", "nor_dx", "normalgl", "normaldx", "normal", "norm", "nrm", "nor"],
	"ao": ["ambient_occlusion", "ambientocclusion", "occlusion", "ao"],
	"heightmap": ["heightmap", "height", "displacement", "displace", "disp"],
	"emission": ["emission_color", "emissive_color", "emissivecolor", "emission", "emissive", "emit"],
	"unsupported": [ "specular", "spec", "glossiness", "gloss", "opacity", "alpha", "orm", "arm", "preview", "thumbnail", "render"]
}

static func discover(paths: PackedStringArray, job = null) -> Dictionary:
	if paths.is_empty(): return failure("Choose textures, a texture folder, a ZIP, a .blend file, or one Godot material.")
	if paths.size() > MAX_FILES: return failure("Select at most %d files." % MAX_FILES)
	var is_folder := paths.size() == 1 and DirAccess.dir_exists_absolute(paths[0])
	if not is_folder and paths.size() == 1 and paths[0].get_extension().to_lower() in ["tres", "res"]:
		return import_material(paths[0])
	var files: Array[Dictionary] = []
	var preferred_key := ""
	var from_blend := false
	if is_folder:
		var manifest := Paths.discover_files(paths, PackedStringArray(IMAGE_EXTENSIONS + UNSUPPORTED_IMAGE_EXTENSIONS), MAX_FILES)
		if not manifest.warnings.is_empty(): return failure("Texture folder is too large to import. Drop a smaller material or resolution folder (up to %d textures)." % MAX_FILES)
		if manifest.paths.is_empty():
			var blends := Paths.discover_files(paths, PackedStringArray(["blend"]), 2)
			if not blends.warnings.is_empty() or blends.paths.size() > 1: return failure("This folder contains multiple .blend files. Choose or drop one .blend file to import its packed textures.")
			if blends.paths.size() == 1: return discover(blends.paths, job)
			return failure("No texture images or .blend files found in this folder.")
		var base := Paths.search_path(paths[0]) + "/"
		for path in manifest.paths:
			files.append({"path": path, "label": path.trim_prefix(base)})
	elif paths.size() == 1 and paths[0].get_extension().to_lower() == "blend":
		var packed := BlendImages.read(paths[0], job)
		if not packed.ok: return packed
		files.assign(packed.files)
		from_blend = true
	elif paths.size() == 1 and paths[0].get_extension().to_lower() == "zip":
		var manifest := zip_manifest(paths[0])
		if not manifest.ok: return manifest
		for entry in manifest.files:
			if entry.get_extension().to_lower() in IMAGE_EXTENSIONS + UNSUPPORTED_IMAGE_EXTENSIONS:
				files.append({"path": paths[0], "entry": entry, "label": entry})
	else:
		for path in paths:
			if path.get_extension().to_lower() not in IMAGE_EXTENSIONS:
				return failure("Select PNG, JPEG, or WebP textures, one ZIP, one .blend file, or one .tres/.res material.")
			files.append({"path": path, "label": path.get_file()})
		if paths.size() == 1:
			var preferred := identify(paths[0])
			preferred_key = preferred.key
			var directory := DirAccess.open(paths[0].get_base_dir())
			if directory:
				var siblings := directory.get_files()
				siblings.sort()
				for file in siblings:
					var path := paths[0].get_base_dir().path_join(file)
					if file.get_extension().to_lower() not in IMAGE_EXTENSIONS + UNSUPPORTED_IMAGE_EXTENSIONS or path == paths[0]: continue
					var sibling := identify(path)
					if sibling.key == preferred_key or not _group_match(preferred, sibling).is_empty():
						files.append({"path": path, "label": file})
						if files.size() > MAX_FILES: return failure("Too many related textures. Select the desired maps explicitly.")
	var groups := {}
	for file in files:
		var info := identify(image_name(file))
		if not groups.has(info.key):
			var maps := {}
			for channel in Library.Source.CHANNELS: maps[channel] = []
			groups[info.key] = {"name": info.name, "label": info.label, "identity": info, "maps": maps, "unassigned": [], "ignored": [], "suggestions": {}}
		file["normal_convention"] = info.normal_convention
		file["roughness_invert"] = info.roughness_invert
		var group: Dictionary = groups[info.key]
		if info.grouping_adjusted: group["grouping_note"] = GROUPING_NOTE
		var extension := image_name(file).get_extension().to_lower()
		if extension not in IMAGE_EXTENSIONS:
			group.ignored.append(str(file.label) + " (" + extension.to_upper() + " is not supported; use PNG, JPEG or WebP)")
			continue
		if info.channel == "unsupported": group.ignored.append(file.label)
		elif info.channel.is_empty(): group.unassigned.append(file)
		else: group.maps[StringName(info.channel)].append(file)
	var sets: Array[Dictionary] = []
	# Keep all decodable images available for manual assignment, including files
	# in another detected set and normal-convention alternatives. Classification
	# guides defaults; it must not prevent the user from correcting a guess.
	var candidates: Array = files.filter(func(file): return image_name(file).get_extension().to_lower() in IMAGE_EXTENSIONS)
	for key in groups:
		var group: Dictionary = groups[key]
		group["candidates"] = candidates
		if from_blend:
			group["requires_review"] = true
			group["import_note"] = BLEND_NOTE
			# Include unsupported images even if their filename formed another set.
			for file in files:
				var extension := image_name(file).get_extension().to_lower()
				if extension not in IMAGE_EXTENSIONS:
					var skipped := str(file.label) + " (" + extension.to_upper() + " is not supported; use PNG, JPEG or WebP)"
					if skipped not in group.ignored: group.ignored.append(skipped)
		# GL and DX describe the same normal map. Prefer explicitly authored GL;
		# do not present the alternate convention as a duplicate material/set.
		var gl: Array = group.maps[&"normal"].filter(func(file): return file.normal_convention == "gl")
		if not gl.is_empty(): group.maps[&"normal"] = gl
		var rough: Array = group.maps[&"roughness"].filter(func(file): return not file.get("roughness_invert", false))
		if not rough.is_empty(): group.maps[&"roughness"] = rough
		var count := 0
		for maps in group.maps.values(): count += maps.size()
		group["has_detected_maps"] = count > 0
		if count == 0 and group.unassigned.is_empty(): continue
		# A lone unclassified image can be reviewed as an albedo texture.
		group["assumed_albedo"] = count == 0 and group.unassigned.size() == 1
		if group.assumed_albedo:
			group.maps[&"albedo"].append(group.unassigned.pop_front())
		sets.append(group)
	if not _suggest_groups(sets, job): return Library.Job.cancellation()
	# A pack's standalone render/reference image is still available for review,
	# but must not become the default ahead of its explicitly named texture maps.
	sets.sort_custom(func(a, b):
		if not preferred_key.is_empty() and (a.identity.key == preferred_key) != (b.identity.key == preferred_key): return a.identity.key == preferred_key
		if a.has_detected_maps != b.has_detected_maps: return a.has_detected_maps
		return str(a.label).naturalnocasecmp_to(str(b.label)) < 0)
	if sets.is_empty(): return failure("No supported texture sets found. Import Albedo, Roughness, Metallic, Normal, AO, Height, and Emission from PNG, JPEG, or WebP files.")
	return {"ok": true, "sets": sets}

static func image_name(file: Dictionary) -> String:
	return str(file.get("blend_image", file.get("entry", file.path)))

static func identify(path: String) -> Dictionary:
	var stem := path.get_file().get_basename().to_snake_case().to_lower().replace("-", "_").replace(" ", "_").replace(".", "_")
	var channel := ""
	var convention := "gl"
	var match_start := -1
	var match_end := -1
	var matched_alias := ""
	var grouping_adjusted := false
	for candidate in ALIASES:
		for alias in ALIASES[candidate]:
			var expression := RegEx.new()
			expression.compile("(^|_)(" + alias + ")(?=_|$)")
			for found in expression.search_all(stem):
				# Prefer the rightmost channel suffix, then the longest compound
				# alias (base_color over color, normal_opengl over normal).
				var start: int = found.get_start(2)
				var end: int = found.get_end(2)
				if alias == "metal" and start == 0 and end < stem.length(): continue
				if end > match_end or (end == match_end and start < match_start):
					channel = candidate
					match_start = start
					match_end = end
					matched_alias = alias
	if match_start >= 0:
		if channel == "normal":
			convention = "dx" if matched_alias.ends_with("dx") or matched_alias.ends_with("directx") or matched_alias.ends_with("direct_x") else ("gl" if matched_alias.ends_with("gl") else "unspecified")
		var suffix := stem.substr(match_end)
		var clean_suffix := _group_suffix(suffix)
		grouping_adjusted = "_".join(suffix.split("_", false)) != "_".join(clean_suffix.split("_", false))
		stem = stem.substr(0, match_start) + "_" + clean_suffix
	var resolution := ""
	var tokens := PackedStringArray()
	for token in stem.split("_", false):
		if token in ["1k", "2k", "4k", "8k", "16k", "512", "1024", "2048", "4096", "8192"]: resolution = token
		else: tokens.append(token)
	var parent := path.get_base_dir()
	if parent.get_file().to_lower() in ["1k", "2k", "4k", "8k", "16k"]:
		resolution = parent.get_file().to_lower()
		parent = parent.get_base_dir()
	var base := "_".join(tokens)
	if base.is_empty(): base = parent.get_file().to_snake_case().to_lower()
	if base.is_empty(): base = "material"
	var title := base.capitalize()
	var label := title + (" (" + resolution.to_upper() + ")" if not resolution.is_empty() else "")
	var digits := RegEx.new()
	digits.compile("[0-9]+")
	var numbers := PackedStringArray()
	for found in digits.search_all(base): numbers.append(found.get_string())
	return {"key": parent.to_lower() + "/" + base + ":" + resolution, "name": title, "label": label + " — " + parent.get_file(), "channel": channel, "normal_convention": convention, "roughness_invert": matched_alias == "smoothness", "folder": parent.to_lower(), "base": base, "resolution": resolution, "numbers": numbers, "grouping_adjusted": grouping_adjusted}

## Only normalize metadata after a recognized channel. Keep original file names
## and competing candidates intact; two copies of a map still require a choice.
static func _group_suffix(suffix: String) -> String:
	for pattern in [
		# to_snake_case() turns e.g. displacement_16bit into displacement_16_bit.
		"(^|_)(8|16|32)_?bits?(?=_|$)",
		# File-manager duplicate names: - Copy, - Copy (2), _copy_2, and (2).
		"(^|_)copy(?:_?(?:\\([0-9]+\\)|[0-9]+))?(?=_|$)",
		"(^|_)\\([0-9]+\\)(?=_|$)",
	]:
		var expression := RegEx.new()
		expression.compile(pattern)
		suffix = expression.sub(suffix, "_", true)
	return suffix

## Conservative name similarity only supplies suggestions, never assignments.
## Numeric identifiers, folders and resolutions must match exactly.
static func _group_match(a: Dictionary, b: Dictionary) -> String:
	if a.key == b.key or a.folder != b.folder or a.resolution != b.resolution or a.numbers != b.numbers: return ""
	var left: PackedStringArray = a.base.split("_", false)
	var right: PackedStringArray = b.base.split("_", false)
	var common := 0
	for index in mini(left.size(), right.size()):
		if left[index] != right[index]: break
		common += 1
	if common >= 2 and common == mini(left.size(), right.size()) and absi(left.size() - right.size()) <= 2:
		return "Similar material name with extra filename words; same folder and resolution."
	if common >= 1 and mini(str(a.base).length(), str(b.base).length()) >= 10 and absi(left.size() - right.size()) <= 1 and str(a.base).similarity(str(b.base)) >= 0.88:
		return "Nearly matching material names; same folder and resolution."
	return ""

static func _suggest_groups(sets: Array[Dictionary], job) -> bool:
	for index in sets.size():
		if job and not job.report("Checking texture groups", float(index) / maxi(1, sets.size())): return false
		var target: Dictionary = sets[index]
		if not target.has_detected_maps: continue
		for source in sets:
			if not source.has_detected_maps: continue
			var reason := _group_match(target.identity, source.identity)
			if reason.is_empty(): continue
			for channel in Library.Source.CHANNELS:
				if not target.maps[channel].is_empty(): continue
				for file in source.maps[channel]:
					if not target.suggestions.has(channel): target.suggestions[channel] = []
					target.suggestions[channel].append({"file": file, "group": source.label, "reason": reason})
		if not target.suggestions.is_empty(): target["requires_review"] = true
	return true

static func load_set(group: Dictionary, assignments: Dictionary) -> Dictionary:
	return materialize_set(decode_set(group, assignments))

## A single validated ZIP reader is shared by all selected maps, then closed on every exit.
static func decode_set(group: Dictionary, assignments: Dictionary, job = null) -> Dictionary:
	var archives := {}
	var result := _decode_set(group, assignments, archives, job)
	for archive in archives.values(): archive.reader.close()
	return result

static func preview_image(input: Image) -> Image:
	var result: Image = input.duplicate()
	var longest := maxi(result.get_width(), result.get_height())
	if longest > 512:
		result.resize(maxi(1, roundi(result.get_width() * 512.0 / longest)), maxi(1, roundi(result.get_height() * 512.0 / longest)), Image.INTERPOLATE_BILINEAR)
	return result

## Live creation preview uses the selected output dimensions, not the small import placeholder.
static func resize_preview_images(images: Dictionary, requested: Vector2i, job, height_path := "", roughness_invert := false) -> Dictionary:
	if requested != Vector2i.ZERO and (requested.x <= 0 or requested.y <= 0 or requested.x > Library.Source.MAX_DIMENSION or requested.y > Library.Source.MAX_DIMENSION or requested.x * requested.y > MAX_PIXELS):
		return failure("Choose dimensions up to 16384 per edge and 64 megapixels.")
	var output := {}
	for channel in images:
		if job.cancelled(): return Library.Job.cancellation()
		var pixels: Image = images[channel].duplicate()
		if channel == &"heightmap":
			var decoded := Library.height_image(pixels, height_path, job)
			if not decoded.ok: return decoded
			pixels = decoded.image
		if pixels.is_compressed() and pixels.decompress() != OK: return failure("Could not decode the preview texture.")
		pixels.clear_mipmaps()
		if requested != Vector2i.ZERO and pixels.get_size() != requested:
			pixels.resize(requested.x, requested.y, Image.INTERPOLATE_TRILINEAR)
			pixels.clear_mipmaps()
		if channel == &"roughness" and roughness_invert:
			pixels = Library.RoughnessMap.inverted(pixels, job)
			if pixels == null: return failure("Roughness preview cancelled or unreadable.")
		output[channel] = pixels
	return {"ok": true, "images": output}

## GPU uploads happen only on the main thread. Original images remain available for saving.
static func materialize_set(decoded: Dictionary, small_previews := false) -> Dictionary:
	if not decoded.ok: return decoded
	var material := StandardMaterial3D.new()
	material.resource_name = decoded.name
	var images: Dictionary = decoded.previews if small_previews else decoded.images
	for channel in images:
		material.set(str(channel) + "_texture", ImageTexture.create_from_image(images[channel]))
		if channel in [&"roughness", &"metallic"]: material.set(channel, 1.0)
	material.normal_enabled = material.normal_texture != null
	material.ao_enabled = material.ao_texture != null
	Library.Source.Emission.configure(material, material.emission_texture)
	Library.Source.HeightMap.set_parallax(material, false)
	material.heightmap_deep_parallax = true
	material.heightmap_scale = Library.Source.HeightMap.DEFAULT_SCALE
	material.heightmap_min_layers = 16
	material.heightmap_max_layers = 32
	material.set_meta(Library.RoughnessMap.DRAFT_INVERT, decoded.get("roughness_invert", false))
	return {"ok": true, "material": material, "images": decoded.images, "labels": decoded.labels, "texture_paths": decoded.get("texture_paths", {}), "set_key": decoded.get("set_key", ""), "message": decoded.message}

static func load_texture(file: Dictionary) -> Dictionary:
	var archives := {}
	var result := load_image(file, archives)
	for archive in archives.values(): archive.reader.close()
	if not result.ok: return result
	return {"ok": true, "texture": ImageTexture.create_from_image(result.image)}

static func _decode_set(group: Dictionary, assignments: Dictionary, archives: Dictionary, job) -> Dictionary:
	var images := {}
	var previews := {}
	var labels := {}
	var messages := PackedStringArray()
	var texture_paths := {}
	if group.has("import_note"): messages.append(str(group.import_note))
	if group.has("grouping_note"): messages.append(str(group.grouping_note))
	var roughness_invert: bool = assignments.get(&"roughness", {}).get("roughness_invert", false)
	if roughness_invert: messages.append("Smoothness map detected; Invert enabled for Roughness.")
	for channel in Library.Source.CHANNELS:
		if not assignments.has(channel): continue
		for suggestion in group.get("suggestions", {}).get(channel, []):
			if suggestion.file == assignments[channel]: messages.append("Used suggested " + Library.Source.channel_label(channel) + " map from " + str(suggestion.group) + ".")
		if job and not job.report("Loading " + Library.Source.channel_label(channel) + "…", float(Library.Source.CHANNELS.find(channel)) / Library.Source.CHANNELS.size()): return Library.Job.cancellation()
		var loaded := load_image(assignments[channel], archives, channel == &"heightmap", job)
		if not loaded.ok: return loaded
		if channel == &"normal":
			var directx: bool = assignments[channel].get("normal_convention", "gl") == "dx"
			if directx: loaded.image = Library.Source.NormalMap.convert_input(loaded.image, true)
			if directx: messages.append("DirectX normal map converted to OpenGL by flipping its green channel.")
		images[channel] = loaded.image
		previews[channel] = preview_image(loaded.image)
		labels[channel] = assignments[channel].label
		# Packed images retain their container path, never a fictitious disk path
		# formed from the image name inside a .blend or ZIP.
		texture_paths[channel] = assignments[channel].path
	if group.get("assumed_albedo", false): messages.append("Unclassified image assigned to Albedo; review its assignment.")
	if not group.ignored.is_empty(): messages.append("Unsupported maps left out: " + ", ".join(group.ignored) + ".")
	if not group.unassigned.is_empty(): messages.append("Unclassified files were not assigned automatically.")
	for channel in Library.Source.CHANNELS:
		if not assignments.has(channel):
			if channel == &"normal" and assignments.has(&"heightmap"):
				messages.append("No normal map assigned. Displacement will derive smooth lighting from Height; a matching normal map can add finer detail.")
			else: messages.append(Library.Source.channel_label(channel) + (" uses a flat surface; no texture assigned." if channel in [&"normal", &"heightmap"] else " uses its constant value; no texture assigned."))
	if job and job.cancelled(): return Library.Job.cancellation()
	return {"ok": true, "name": group.name, "images": images, "previews": previews, "labels": labels, "texture_paths": texture_paths, "set_key": group.get("identity", {}).get("key", ""), "message": "\n".join(messages), "roughness_invert": roughness_invert}

static func load_image(file: Dictionary, archives: Dictionary, height_precision := false, job = null) -> Dictionary:
	var bytes: PackedByteArray
	var extension := image_name(file).get_extension().to_lower()
	if file.has("blend_image"):
		bytes = file.get("bytes", PackedByteArray())
	elif file.has("entry"):
		if not archives.has(file.path):
			var manifest := zip_manifest(file.path)
			if not manifest.ok: return manifest
			var reader := ZIPReader.new()
			if reader.open(file.path) != OK: return failure("Could not open the ZIP.")
			archives[file.path] = {"reader": reader, "files": manifest.files}
		var archive: Dictionary = archives[file.path]
		if file.entry not in archive.files: return failure("The ZIP changed; import it again.")
		bytes = archive.reader.read_file(file.entry)
		if bytes.size() != int(archive.files[file.entry]): return failure("A ZIP entry is damaged or incomplete: " + str(file.entry))
	else:
		var input := FileAccess.open(file.path, FileAccess.READ)
		if not input or input.get_length() > MAX_FILE_BYTES: return failure("Texture is unreadable or exceeds 64 MiB: " + str(file.path))
		bytes = input.get_buffer(input.get_length())
	if bytes.is_empty() or bytes.size() > MAX_FILE_BYTES: return failure("Texture is empty or too large.")
	var dimensions := image_dimensions(bytes, extension)
	if dimensions.x <= 0 or dimensions.y <= 0 or dimensions.x > Library.Source.MAX_DIMENSION or dimensions.y > Library.Source.MAX_DIMENSION or dimensions.x * dimensions.y > MAX_PIXELS:
		return failure("Unreadable image header or texture exceeds 64 megapixels: " + str(file.label))
	var image := Image.new()
	if height_precision and extension == "png" and bytes.size() >= 33 and bytes[24] == 16:
		return preload("res://addons/GDDraw/gddraw_height_png.gd").decode(bytes, job)
	var error := ERR_FILE_UNRECOGNIZED
	match extension:
		"png": error = image.load_png_from_buffer(bytes)
		"jpg", "jpeg": error = image.load_jpg_from_buffer(bytes)
		"webp": error = image.load_webp_from_buffer(bytes)
	if error != OK or image.is_empty() or image.get_size() != dimensions: return failure("Could not decode texture: " + str(file.label))
	if image.get_format() not in [Image.FORMAT_R8, Image.FORMAT_RG8, Image.FORMAT_RGB8, Image.FORMAT_RGBA8, Image.FORMAT_L8, Image.FORMAT_LA8]:
		return failure("HDR textures are not supported in this pass.")
	return {"ok": true, "image": image}

static func image_dimensions(bytes: PackedByteArray, extension: String) -> Vector2i:
	if extension == "png" and bytes.size() >= 24 and bytes.slice(0, 8) == PackedByteArray([137, 80, 78, 71, 13, 10, 26, 10]):
		return Vector2i(_big32(bytes, 16), _big32(bytes, 20))
	if extension == "webp" and bytes.size() >= 30 and bytes.slice(0, 4).get_string_from_ascii() == "RIFF" and bytes.slice(8, 12).get_string_from_ascii() == "WEBP":
		var kind := bytes.slice(12, 16).get_string_from_ascii()
		if kind == "VP8X": return Vector2i(1 + bytes[24] + (bytes[25] << 8) + (bytes[26] << 16), 1 + bytes[27] + (bytes[28] << 8) + (bytes[29] << 16))
		if kind == "VP8L" and bytes[20] == 47:
			var bits := bytes.decode_u32(21)
			return Vector2i((bits & 16383) + 1, ((bits >> 14) & 16383) + 1)
		if kind == "VP8 " and bytes[23] == 157 and bytes[24] == 1 and bytes[25] == 42:
			return Vector2i(bytes.decode_u16(26) & 16383, bytes.decode_u16(28) & 16383)
	if extension in ["jpg", "jpeg"] and bytes.size() >= 4 and bytes[0] == 255 and bytes[1] == 216:
		var cursor := 2
		while cursor + 4 < bytes.size():
			if bytes[cursor] != 255: return Vector2i.ZERO
			while cursor < bytes.size() and bytes[cursor] == 255: cursor += 1
			if cursor + 3 >= bytes.size(): break
			var marker := bytes[cursor]
			cursor += 1
			if marker in [217, 218]: break
			var length := (bytes[cursor] << 8) + bytes[cursor + 1]
			if length < 2 or cursor + length > bytes.size(): break
			if marker in [192, 193, 194, 195, 197, 198, 199, 201, 202, 203, 205, 206, 207] and length >= 7:
				return Vector2i((bytes[cursor + 5] << 8) + bytes[cursor + 6], (bytes[cursor + 3] << 8) + bytes[cursor + 4])
			cursor += length
	return Vector2i.ZERO

static func _big32(bytes: PackedByteArray, offset: int) -> int:
	return (bytes[offset] << 24) + (bytes[offset + 1] << 16) + (bytes[offset + 2] << 8) + bytes[offset + 3]

static func zip_manifest(path: String) -> Dictionary:
	# Inspect central-directory sizes before ZIPReader allocates inflated buffers.
	var input := FileAccess.open(path, FileAccess.READ)
	if not input or input.get_length() > MAX_ARCHIVE_BYTES: return failure("ZIP is unreadable or exceeds 256 MiB.")
	var data := input.get_buffer(input.get_length())
	var end := data.size() - 22
	var lower := maxi(0, end - 65535)
	while end >= lower:
		if data.decode_u32(end) == 0x06054b50 and end + 22 + data.decode_u16(end + 20) == data.size(): break
		end -= 1
	if end < lower: return failure("Invalid ZIP directory.")
	var count := data.decode_u16(end + 10)
	if count == 65535 or count > MAX_FILES or data.decode_u16(end + 4) != 0 or data.decode_u16(end + 6) != 0 or data.decode_u16(end + 8) != count:
		return failure("ZIP must be a single archive with at most 512 entries; ZIP64 is not supported.")
	var cursor := int(data.decode_u32(end + 16))
	var directory_end := cursor + int(data.decode_u32(end + 12))
	if directory_end != end: return failure("Invalid ZIP directory bounds.")
	var files := {}
	var seen := {}
	var total := 0
	for i in range(count):
		if cursor < 0 or cursor + 46 > end or data.decode_u32(cursor) != 0x02014b50: return failure("Invalid ZIP entry.")
		var flags := data.decode_u16(cursor + 8)
		var method := data.decode_u16(cursor + 10)
		var compressed := int(data.decode_u32(cursor + 20))
		var expanded := int(data.decode_u32(cursor + 24))
		var name_length := data.decode_u16(cursor + 28)
		var next := cursor + 46 + name_length + data.decode_u16(cursor + 30) + data.decode_u16(cursor + 32)
		if next > end: return failure("Invalid ZIP filename bounds.")
		var name_bytes := data.slice(cursor + 46, cursor + 46 + name_length)
		if name_bytes.has(0): return failure("ZIP contains a malformed filename.")
		var name := name_bytes.get_string_from_utf8()
		if not safe_archive_name(name) or seen.has(name.to_lower()): return failure("ZIP contains an unsafe or duplicate path: " + name)
		seen[name.to_lower()] = true
		if flags & 1 or method not in [0, 8] or data.decode_u16(cursor + 34) != 0: return failure("Encrypted or unsupported ZIP entries cannot be imported.")
		total += expanded
		if expanded > MAX_FILE_BYTES or total > MAX_EXPANDED_BYTES: return failure("ZIP exceeds the 64 MiB per-file or 512 MiB expanded limit.")
		var local := int(data.decode_u32(cursor + 42))
		if local < 0 or local + 30 > cursor or data.decode_u32(local) != 0x04034b50: return failure("Invalid ZIP file offset.")
		var payload := local + 30 + data.decode_u16(local + 26) + data.decode_u16(local + 28)
		if payload > int(data.decode_u32(end + 16)) or payload + compressed > int(data.decode_u32(end + 16)): return failure("ZIP payload exceeds its bounds.")
		if data.decode_u16(local + 6) != flags or data.decode_u16(local + 8) != method or data.slice(local + 30, local + 30 + data.decode_u16(local + 26)) != name_bytes:
			return failure("ZIP local and central entries disagree.")
		if not name.ends_with("/"): files[name] = expanded
		cursor = next
	if cursor != directory_end: return failure("Invalid ZIP directory length.")
	return {"ok": true, "files": files}

static func safe_archive_name(path: String) -> bool:
	if path.is_empty() or path.begins_with("/") or path.contains("\\") or path.contains(":"): return false
	for component in path.trim_suffix("/").split("/", true):
		if component.is_empty() or component in [".", ".."]: return false
	return true

static func import_material(path: String) -> Dictionary:
	var local := ProjectSettings.localize_path(path)
	if not ResourceLoader.exists(local, "Material"): return failure("Choose a readable Godot material .tres/.res resource.")
	var dependencies := ResourceLoader.get_dependencies(local)
	var missing := PackedStringArray()
	for dependency in dependencies:
		var parts := dependency.split("::")
		var target: String = parts[parts.size() - 1]
		if target.get_extension().to_lower() in ["gd", "cs", "gdextension"]: return failure("Scripted materials cannot be imported.")
		if not local.begins_with("res://") and target.begins_with("res://"):
			missing.append(target + " (belongs to the source project)")
		elif not ResourceLoader.exists(target): missing.append(target)
	if not missing.is_empty(): return failure("Locate these dependencies in Godot, then import the material from this project:\n" + "\n".join(missing))
	var resource := ResourceLoader.load(local, "Material", ResourceLoader.CACHE_MODE_IGNORE)
	var original := Library.Displacement.standard(resource)
	if not original or original.get_script() or original.next_pass: return failure("Choose StandardMaterial3D or an unmodified GDDraw displacement material.")
	var material := StandardMaterial3D.new()
	var copied := ["albedo_color", "roughness", "metallic", "normal_enabled", "normal_scale", "ao_enabled", "emission_enabled", "emission", "emission_energy_multiplier", "emission_operator", "emission_on_uv2", "heightmap_enabled", "heightmap_scale", "heightmap_flip_texture", "heightmap_deep_parallax", "heightmap_min_layers", "heightmap_max_layers", "uv1_scale", "uv1_offset", "texture_repeat"]
	var labels := {}
	if ProjectSettings.get_setting(Library.Source.Emission.PHYSICAL_UNITS, false): copied.append("emission_intensity")
	for channel in Library.Source.CHANNELS:
		copied.append(str(channel) + "_texture")
		if channel in Library.Source.SCALAR_CHANNELS and channel != &"heightmap": copied.append(str(channel) + "_texture_channel")
		var texture: Texture2D = original.get(str(channel) + "_texture")
		if texture: labels[channel] = texture.resource_path.get_file() if not texture.resource_path.is_empty() else "Embedded texture"
	var ignored := PackedStringArray()
	for property in original.get_property_list():
		var key: String = property.name
		if key in copied: material.set(key, original.get(key))
		elif property.usage & PROPERTY_USAGE_STORAGE and not key.begins_with("resource_") and not key.begins_with("metadata/") and key != "script" and original.get(key) != material.get(key):
			ignored.append(key.capitalize())
	material.resource_name = original.resource_name if not original.resource_name.is_empty() else path.get_file().get_basename().capitalize()
	Library.Displacement.attach(material, Library.Displacement.settings(original))
	var validation := Library.validate_settings(material)
	if not validation.ok: return validation
	if original.has_meta(Library.Source.HeightMap.PARALLAX): Library.Source.HeightMap.set_parallax(material, Library.Source.HeightMap.parallax_enabled(original))
	var message := "Imported supported material settings." if ignored.is_empty() else "Not carried over: " + ", ".join(ignored) + ". Albedo, Roughness, Metallic, Normal, AO, Height, Emission and UV placement are supported."
	if resource is ShaderMaterial and resource.get_meta(Library.Displacement.VERSION, 0) < Library.Displacement.CURRENT_VERSION:
		message += "\nCreating this material upgrades its displacement shading while retaining Amount, Midlevel and textures. The original file stays unchanged."
	return {"ok": true, "material": material, "labels": labels, "message": message, "roughness_edit": Library.RoughnessMap.recipe(original), "height_edit": Library.Source.HeightMap.recipe(original)}

static func failure(message: String) -> Dictionary:
	return {"ok": false, "message": message}
