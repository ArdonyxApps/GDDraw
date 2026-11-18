@tool
extends RefCounted
## Stable material destinations with immutable textures for assignment undo.
const Paths := preload("res://addons/GDDraw/gddraw_storage_paths.gd")
const Preview := preload("res://addons/GDDraw/gddraw_material_preview.gd")
const Support := preload("res://addons/GDDraw/gddraw_3d_material_support.gd")
const Session := preload("res://addons/GDDraw/gddraw_layer_session.gd")
const Displacement := preload("res://addons/GDDraw/gddraw_material_displacement.gd")
const CHANNELS := preload("res://addons/GDDraw/gddraw_material_source.gd").CHANNELS
const IMPORT_PARAMS := {"compress/mode": 0, "compress/normal_map": 2, "detect_3d/compress_to": 0, "roughness/mode": 0, "mipmaps/generate": false, "process/fix_alpha_border": false}
static var _content_keys := {}

static func preview_key(target) -> String:
	var parts := PackedStringArray(["height:float32", str(target.get_instance_id()), str(target.get_content_revision()), str(target.size), JSON.stringify(target.channel_defaults)])
	_append_revision(parts, target.nodes)
	return "|".join(parts)

## Raster edits affect albedo only. Track the material hierarchy independently
## so painting colors does not rebuild normal, height, AO and scalar textures.
static func surface_preview_key(target) -> String:
	var parts := PackedStringArray([str(target.get_instance_id()), str(target.size), JSON.stringify(target.channel_defaults)])
	_append_surface_revision(parts, target.nodes)
	return "|".join(parts)

static func _append_surface_revision(parts: PackedStringArray, nodes: Array) -> void:
	for node in nodes:
		if node.is_material_layer():
			parts.append(JSON.stringify([node.id, node.visible, node.opacity]))
			parts.append(node.material_payload.get_fingerprint())
		elif node.is_group():
			var children := PackedStringArray()
			_append_surface_revision(children, node.children)
			if children.is_empty(): continue
			parts.append(JSON.stringify([node.id, node.visible, node.opacity]))
			parts.append_array(children)
		else: continue
		parts.append("end")

static func content_key(target) -> String:
	var id: int = target.get_instance_id()
	var revision_parts := PackedStringArray([str(target.get_content_revision()), str(target.size), JSON.stringify(target.channel_defaults)])
	revision_parts.append(JSON.stringify(displacement_settings(target)))
	revision_parts.append(JSON.stringify([displacement_disabled(target), authored_displacement_settings(target)]))
	_append_revision(revision_parts, target.nodes)
	var revision := "|".join(revision_parts)
	var cached: Dictionary = _content_keys.get(id, {})
	if cached.get("target") and cached.target.get_ref() == target and cached.get("revision") == revision: return cached.key
	var parts := PackedStringArray(["height:float32", str(target.size), JSON.stringify(target.channel_defaults)])
	var displacement := displacement_settings(target)
	if displacement_disabled(target): parts.append("displacement_disabled:" + JSON.stringify(authored_displacement_settings(target)))
	if not displacement.is_empty():
		parts.append(JSON.stringify(displacement))
		parts.append("displacement_shader:" + str(Displacement.CURRENT_VERSION))
	Session.new()._append_layer_fingerprint(parts, target.nodes)
	var key := "|".join(parts).sha256_text()
	if _content_keys.size() >= 512: _content_keys.clear()
	_content_keys[id] = {"target": weakref(target), "revision": revision, "key": key}
	return key

static func _append_revision(parts: PackedStringArray, nodes: Array) -> void:
	for node in nodes:
		parts.append(JSON.stringify([node.id, node.kind, node.name, node.visible, node.opacity, node.locked, str(node.origin)]))
		parts.append(var_to_str(node.albedo_tint))
		parts.append(str(node.albedo_opaque))
		if node.is_material_layer(): parts.append(node.material_payload.get_fingerprint())
		elif node.is_paint_layer():
			parts.append(str(node.image.get_instance_id()) if node.image else "null")
			parts.append(str(node.eraser_source.get_instance_id()) if node.eraser_source else "null")
		else: _append_revision(parts, node.children)
		parts.append("end")

static func output_paths(destination: String) -> Dictionary:
	var path := Paths.normalize_path(destination)
	if not Paths.is_writable_project_path(path) or path.get_extension().to_lower() != "tres": return {}
	var paths := {"material": path}
	for channel in CHANNELS:
		paths[channel] = path.get_base_dir().path_join("textures").path_join(path.get_file().get_basename() + "_" + str(channel) + preload("res://addons/GDDraw/gddraw_height_map.gd").extension(channel))
	return paths

static func validate_destination(destination: String) -> String:
	var paths := output_paths(destination)
	if paths.is_empty(): return "Choose a new .tres path inside res:// and outside the plugin folder."
	for path in paths.values():
		if FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path) or FileAccess.file_exists(path + ".import"):
			return "Output already exists: %s. Choose a new material name to preserve existing assets and undo." % path
	return ""

static func suggest_destination(target, used: Dictionary) -> String:
	var remembered := remembered_destination(target)
	if not remembered.is_empty() and not used.has(remembered.to_lower()): return remembered
	var name := str(target.label).validate_filename().to_snake_case().replace(" ", "_")
	if name.is_empty(): name = "painted_material"
	for index in range(1, 10000):
		var stem := "%s_%03d" % [name, index]
		var path := "res://gddraw/materials/%s/%s.tres" % [stem, stem]
		if not used.has(path.to_lower()) and validate_destination(path).is_empty(): return path
	return ""

static func remembered_destination(target) -> String:
	if not target: return ""
	var record: Dictionary = target.binding.get("material_export", {})
	return str(record.get("paths", {}).get("material", "")) if not str(record.get("material_sha256", "")).is_empty() else ""

static func is_update(target, destination: String) -> bool:
	var remembered := remembered_destination(target)
	return not remembered.is_empty() and remembered == Paths.normalize_path(destination)

static func validate_export_destination(target, destination: String) -> String:
	if not is_update(target, destination): return validate_destination(destination)
	var path := Paths.normalize_path(destination)
	if output_paths(path).is_empty(): return "Choose a .tres path inside res:// and outside the plugin folder."
	var expected: String = target.binding.material_export.material_sha256
	if not FileAccess.file_exists(path) or FileAccess.get_sha256(path) != expected:
		return "The previously exported material was moved or changed outside GDDraw. Choose a new destination to preserve those changes."
	return ""

static func assignment_plan(members: Array) -> Dictionary:
	var assignments: Array[Dictionary] = []
	var seen := {}
	for member in members:
		var session = member.get("session")
		if not session or not is_instance_valid(session.source_node) or not session.source_node.is_inside_tree():
			return failure("Reopen the source scene before assigning its painted material.")
		var node: Node = session.source_node
		if session.target and session.target.has_source_mesh_changed(): return failure("The source mesh changed. Reopen it before exporting.")
		var slot: int = session.material_slot
		var kind := "surface"
		var previous: Material
		if node is CSGShape3D and node.has_method("get_material"):
			kind = "csg"
			previous = node.call("get_material")
		elif node is MeshInstance3D:
			if not node.mesh or slot >= node.mesh.get_surface_count(): return failure("A source mesh or material slot changed.")
			if slot < 0 or node.material_override:
				# A mesh-wide override must never change unreviewed material slots.
				for required_slot in range(node.mesh.get_surface_count()):
					var included := false
					for other in members:
						var candidate = other.get("session")
						if candidate and candidate.source_node == node and (candidate.material_slot == required_slot or candidate.material_slot < 0): included = true
					if not included: return failure("Import every surface using this mesh-wide material override before assigning it.")
				kind = "override"
				previous = node.material_override
			else:
				previous = node.get_surface_override_material(slot)
		else: return failure("This source no longer supports material assignment.")
		var key := "%s:%s:%s" % [node.get_instance_id(), kind, slot if kind == "surface" else -1]
		if seen.has(key): continue
		seen[key] = true
		assignments.append({"node": node, "slot": slot, "kind": kind, "previous": previous})
	if assignments.is_empty(): return failure("No scene bindings are available for assignment.")
	return {"status": "ok", "assignments": assignments}

static func inspect_live_members(members: Array) -> Dictionary:
	var live: Array = []
	for member in members:
		var session = member.get("session")
		if not session or not session.target: return {"ok": false, "message": "The source binding is unavailable."}
		live.append({"session": {"source_node": session.source_node, "target": session.target, "material": session.target.get_material_for_slot(session.material_slot), "uv_vertices": session.uv_vertices}})
	return Support.inspect_members(live)

static func validate_target(target, members: Array) -> String:
	var plan := assignment_plan(members)
	if plan.status != "ok": return plan.message
	if displacement_settings(target).get("preserve_edges", false):
		for assignment in plan.assignments:
			if not assignment.node is MeshInstance3D:
				return "Preserve edges needs a prepared static mesh. Use Materials → Prepare selected mesh edges on the CSG root, then paint the resulting mesh copy."
			if assignment.node.skin: return "Preserve edges currently supports static meshes without skinning."
	var current := inspect_live_members(members)
	if not current.get("ok", false): return str(current.get("message", "The source material changed."))
	var accepted: Array = target.binding.get("material_export", {}).get("surface_keys", []).duplicate()
	accepted.append(target.binding.get("material_surface_key", ""))
	if not accepted.has(current.key): return "The scene material changed outside GDDraw. Restore its original or previously exported material before assigning."
	return ""

static func write_textures(target, destination: String, members: Array, export_only := false, preview_cache: Dictionary = {}) -> Dictionary:
	var prepared := prepare_write(target, destination, members, export_only, preview_cache)
	return write_prepared(prepared) if prepared.status == "ok" else prepared

## Main-thread scene validation and ownership boundary. No scene objects cross
## into the writer; content identity belongs to the live target, not its copy.
static func prepare_write(target, destination: String, members: Array, export_only := false, preview_cache: Dictionary = {}) -> Dictionary:
	var loading := loading_message(target.nodes)
	if not loading.is_empty(): return failure(loading)
	var started := Time.get_ticks_usec()
	var settings = target.binding.get("material_displacement", {})
	if not settings is Dictionary or not Displacement.valid_settings(settings): return failure("Invalid saved displacement settings. Reopen the material before exporting.")
	var error := validate_export_destination(target, destination)
	if error.is_empty() and not export_only: error = validate_target(target, members)
	if not error.is_empty(): return failure(error)
	var timings := {"validation_ms": (Time.get_ticks_usec() - started) / 1000.0, "prepare_ms": 0.0, "compare_ms": 0.0, "write_ms": 0.0, "cached_channels": 0, "written_channels": 0, "reused_channels": 0}
	var paths := output_paths(destination)
	var updating := is_update(target, destination)
	var previous: Dictionary = target.binding.get("material_export", {}).duplicate(true) if updating else {}
	var expected_hash: String = target.binding.material_export.material_sha256 if updating else ""
	if updating:
		var version := Crypto.new().generate_random_bytes(16).hex_encode()
		var directory: String = paths.albedo.get_base_dir().path_join("revision_" + version)
		if DirAccess.dir_exists_absolute(directory): return failure("The texture revision folder already exists. Try saving again.")
		for channel in CHANNELS: paths[channel] = directory.path_join(str(channel) + preload("res://addons/GDDraw/gddraw_height_map.gd").extension(channel))
	var cached := {}
	var cache_matches: bool = not preview_cache.get("live", false) and preview_cache.get("key", "") == preview_key(target)
	for channel in CHANNELS:
		var current: bool = cache_matches and (channel == &"albedo" or not preview_cache.get("deferred", false))
		var image: Image = preview_cache.get(channel, {}).get("image") if current else null
		var format := Image.FORMAT_RF if channel == &"heightmap" else (Image.FORMAT_RGBAF if channel == &"emission" else (Image.FORMAT_R8 if channel in [&"roughness", &"metallic", &"ao"] else Image.FORMAT_RGBA8))
		if image and image.get_size() in [target.size, Vector2i.ONE] and image.get_format() == format and not image.has_mipmaps(): cached[channel] = image.duplicate()
	var snapshot = preload("res://addons/GDDraw/gddraw_material_paint_prepare.gd").snapshot(target, false, true) if cached.size() < CHANNELS.size() else null
	return {"status": "ok", "target": snapshot, "size": target.size, "cached": cached, "paths": paths, "previous": previous, "updating": updating, "expected_hash": expected_hash, "content_key": content_key(target), "timings": timings}

## CPU images, hashes, encoding and file writes only. Import and publication
## remain with finish() on the main thread, which revalidates the live scene.
static func write_prepared(prepared: Dictionary, job = null) -> Dictionary:
	var started := Time.get_ticks_usec()
	var paths: Dictionary = prepared.paths.duplicate()
	var previous: Dictionary = prepared.previous
	var timings: Dictionary = prepared.timings.duplicate()
	if DirAccess.make_dir_recursive_absolute(paths.material.get_base_dir()) != OK: return failure("Could not create the material output folder.")
	var images := {}
	var receipts := {}
	var reused := {}
	var written: Array[String] = []
	var preview := Preview.new()
	preview.shared_cache = false
	for channel in CHANNELS:
		if job and not job.report("Writing " + str(channel) + "...", float(CHANNELS.find(channel)) / CHANNELS.size()):
			_cleanup(written)
			return failure("Material export cancelled.")
		var stage := Time.get_ticks_usec()
		var image: Image
		var format := Image.FORMAT_RF if channel == &"heightmap" else (Image.FORMAT_RGBAF if channel == &"emission" else (Image.FORMAT_R8 if channel in [&"roughness", &"metallic", &"ao"] else Image.FORMAT_RGBA8))
		if prepared.cached.has(channel):
			image = prepared.cached[channel]
			timings.cached_channels += 1
		else:
			image = preview.composite(prepared.target, Rect2i(Vector2i.ZERO, prepared.size), channel)
		if not image or image.is_empty():
			_cleanup(written)
			return failure("Could not bake " + str(channel) + ".")
		if image.get_format() != format: image.convert(format)
		if image.get_size() == Vector2i.ONE and prepared.size != Vector2i.ONE:
			var expanded := Image.create_empty(prepared.size.x, prepared.size.y, false, format)
			expanded.fill(image.get_pixel(0, 0))
			image = expanded
		images[channel] = image
		timings.prepare_ms += (Time.get_ticks_usec() - stage) / 1000.0
		stage = Time.get_ticks_usec()
		var pixel_hash := image_fingerprint(image)
		var old_path: String = previous.get("paths", {}).get(channel, "")
		var old_receipt: Dictionary = previous.get("channel_receipts", {}).get(channel, {})
		if old_receipt.get("pixels_sha256", "") == pixel_hash and _can_reuse_file(old_path, old_receipt):
			paths[channel] = old_path
			receipts[channel] = old_receipt.duplicate()
			reused[channel] = old_receipt.file_sha256
			timings.reused_channels += 1
			timings.compare_ms += (Time.get_ticks_usec() - stage) / 1000.0
			continue
		timings.compare_ms += (Time.get_ticks_usec() - stage) / 1000.0
		stage = Time.get_ticks_usec()
		if DirAccess.make_dir_recursive_absolute(paths[channel].get_base_dir()) != OK:
			_cleanup(written)
			return failure("Could not create the texture output folder.")
		written.append(paths[channel])
		if preload("res://addons/GDDraw/gddraw_height_map.gd").save(image, paths[channel]) != OK:
			_cleanup(written)
			return failure("Could not write " + str(paths[channel]) + ".")
		# Explicit lossless data imports: scalar maps must not receive normal-map
		# detection, roughness processing, or lossy compression on first import.
		var config := ConfigFile.new()
		config.set_value("remap", "importer", "texture")
		config.set_value("remap", "type", "CompressedTexture2D")
		for parameter in IMPORT_PARAMS: config.set_value("params", parameter, IMPORT_PARAMS[parameter])
		written.append(paths[channel] + ".import")
		if config.save(paths[channel] + ".import") != OK:
			_cleanup(written)
			return failure("Could not configure the texture import.")
		receipts[channel] = {"pixels_sha256": pixel_hash, "file_sha256": FileAccess.get_sha256(paths[channel]), "import_sha256": _import_fingerprint(paths[channel])}
		timings.written_channels += 1
		timings.write_ms += (Time.get_ticks_usec() - stage) / 1000.0
	if job and job.cancelled():
		_cleanup(written)
		return failure("Material export cancelled.")
	timings.total_write_ms = (Time.get_ticks_usec() - started) / 1000.0
	return {"status": "ok", "paths": paths, "images": images, "content_key": prepared.content_key, "written": written, "expected_hash": prepared.expected_hash, "updating": prepared.updating, "channel_receipts": receipts, "reused": reused, "timings": timings}

static func loading_message(nodes: Array) -> String:
	for node in nodes:
		if node.is_material_layer() and not node.material_payload.loading_message().is_empty(): return node.material_payload.loading_message()
		var nested := loading_message(node.children)
		if not nested.is_empty(): return nested
	return ""

static func has_loading_sources(nodes: Array) -> bool:
	for node in nodes:
		if node.is_material_layer() and node.material_payload._source.is_loading(): return true
		if has_loading_sources(node.children): return true
	return false

static func image_fingerprint(image: Image) -> String:
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update((str(image.get_size()) + ":" + str(image.get_format())).to_utf8_buffer())
	hash.update(image.get_data())
	return hash.finish().hex_encode()

static func _can_reuse_file(path: String, receipt: Dictionary) -> bool:
	if not Paths.is_writable_project_path(path) or path.get_extension().to_lower() not in ["png", "exr"]: return false
	var expected: String = receipt.get("file_sha256", "")
	if expected.is_empty() or not FileAccess.file_exists(path) or FileAccess.get_sha256(path) != expected: return false
	var config := ConfigFile.new()
	if config.load(path + ".import") != OK: return false
	for parameter in IMPORT_PARAMS:
		if config.get_value("params", parameter, null) != IMPORT_PARAMS[parameter]: return false
	var import_hash: String = receipt.get("import_sha256", "")
	return not import_hash.is_empty() and _import_fingerprint(path) == import_hash

static func _import_fingerprint(path: String) -> String:
	var config := ConfigFile.new()
	if config.load(path + ".import") != OK or not config.has_section("params"): return ""
	var keys := config.get_section_keys("params")
	keys.sort()
	var values: Array = [config.get_value("remap", "importer", ""), config.get_value("remap", "type", "")]
	for key in keys: values.append([key, config.get_value("params", key)])
	return JSON.stringify(values).sha256_text()

static func displacement_settings(target) -> Dictionary:
	if displacement_disabled(target): return {}
	return authored_displacement_settings(target)

static func displacement_disabled(target) -> bool:
	return target != null and target.binding.get("material_displacement_disabled", false) == true

static func authored_displacement_settings(target) -> Dictionary:
	if target.binding.has("material_displacement"):
		var settings = target.binding.material_displacement
		return settings.duplicate() if settings is Dictionary and Displacement.valid_settings(settings) else {}
	return _layer_displacement(target.nodes)

static func apply_surface_displacement(material: StandardMaterial3D, target) -> void:
	var parallax = _layer_parallax(target.nodes)
	# Albedo-only edits retain the original surface's height behavior.
	if parallax != null: Displacement.HeightMap.set_parallax(material, parallax)
	elif target.binding.get("material_surface", false): Displacement.HeightMap.set_parallax(material, false)
	Displacement.attach(material, displacement_settings(target))
	if displacement_disabled(target):
		material.set_meta(Displacement.DISABLED, true)
		material.set_meta(Displacement.SUSPENDED_SETTINGS, authored_displacement_settings(target))
		# Keep the height texture but disable parallax as well as vertex motion.
		material.heightmap_enabled = false
	else:
		if material.has_meta(Displacement.DISABLED): material.remove_meta(Displacement.DISABLED)
		if material.has_meta(Displacement.SUSPENDED_SETTINGS): material.remove_meta(Displacement.SUSPENDED_SETTINGS)
		Displacement.HeightMap.set_parallax(material, Displacement.HeightMap.parallax_enabled(material))

static func parallax_enabled(target) -> bool:
	return _layer_parallax(target.nodes) == true

static func _layer_parallax(nodes: Array) -> Variant:
	# A combined surface has one parallax switch. The first visible height layer
	# supplies it, matching the stack-order rule for mesh displacement settings.
	for node in nodes:
		if not node.visible or node.opacity <= 0.0: continue
		if node.is_material_layer():
			var source = node.material_payload.get_source()
			if source.has_image(&"heightmap"): return source.get_parallax()
		elif not node.children.is_empty():
			var value = _layer_parallax(node.children)
			if value != null: return value
	return null

static func _layer_displacement(nodes: Array) -> Dictionary:
	# Imported shader settings take priority. Otherwise the first visible shader
	# layer in stack order supplies the output's displacement settings.
	for node in nodes:
		if not node.visible or node.opacity <= 0.0: continue
		if node.is_material_layer():
			var settings: Dictionary = node.material_payload.get_source().get_displacement()
			if not settings.is_empty(): return settings
		elif not node.children.is_empty():
			var settings := _layer_displacement(node.children)
			if not settings.is_empty(): return settings
	return {}

static func make_material(textures: Dictionary, source: StandardMaterial3D) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color.WHITE
	material.albedo_texture = textures.albedo
	material.roughness_texture = textures.roughness
	material.metallic_texture = textures.metallic
	material.normal_texture = textures.get(&"normal")
	material.normal_enabled = material.normal_texture != null
	material.normal_scale = 1.0
	material.ao_texture = textures.get(&"ao")
	material.ao_enabled = material.ao_texture != null
	preload("res://addons/GDDraw/gddraw_emission_map.gd").configure(material, textures.get(&"emission"))
	Displacement.HeightMap.configure(material, textures.get(&"heightmap"), Displacement.HeightMap.parallax_enabled(source))
	material.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	material.roughness = 1.0
	material.metallic = 1.0
	material.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	material.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	material.uv1_scale = source.uv1_scale
	material.uv1_offset = source.uv1_offset
	material.texture_repeat = source.texture_repeat
	material.cull_mode = source.cull_mode
	Displacement.attach(material, Displacement.settings(source))
	return material

static func finish(target, members: Array, pending: Dictionary, textures: Dictionary, undo_redo: Object = null, export_only := false) -> Dictionary:
	var started := Time.get_ticks_usec()
	var error := "" if export_only else validate_target(target, members)
	if not error.is_empty(): return failure(error)
	if content_key(target) != pending.content_key: return failure("Artwork changed during export. Review and save it again.")
	for channel in CHANNELS:
		if not textures.get(channel) is Texture2D: return failure("A baked texture has not finished importing.")
	var destination: String = pending.paths.material
	var updating: bool = pending.get("updating", false)
	error = _validate_publish(pending)
	if not error.is_empty(): return failure(error)
	var plan := {} if export_only else assignment_plan(members)
	if not export_only and plan.status != "ok": return plan
	# A pathless snapshot saves as a subresource when an undone scene is saved.
	# Its textures retain their immutable paths from the preceding export.
	if updating and not export_only:
		var snapshots := {}
		for assignment in plan.assignments:
			var previous: Material = assignment.previous
			if previous and previous.resource_path == destination:
				if not snapshots.has(previous): snapshots[previous] = previous.duplicate()
				assignment.previous = snapshots[previous]
	var surface := make_material(textures, StandardMaterial3D.new() if export_only else members[0].session.material)
	var output_settings := displacement_settings(target)
	apply_surface_displacement(surface, target)
	if output_settings.get("preserve_edges", false) and not export_only:
		var mesh_changes := []
		var seen := {}
		for assignment in plan.assignments:
			var node: Node = assignment.node
			if seen.has(node): continue
			seen[node] = true
			if not node is MeshInstance3D:
				return failure("Preserve edges needs a prepared static mesh. Use Materials → Prepare selected mesh edges on the CSG root, then paint the resulting mesh copy.")
			if node.skin: return failure("Preserve edges currently supports static meshes without skinning.")
			var prepared := preload("res://addons/GDDraw/gddraw_displacement_edges.gd").prepare(node.mesh)
			if not prepared.ok: return failure(prepared.message)
			mesh_changes.append({"node": node, "before": node.mesh, "mesh": prepared.mesh})
		plan["mesh_changes"] = mesh_changes
	if not output_settings.is_empty():
		Displacement.attach(surface, output_settings)
		surface.normal_enabled = preload("res://addons/GDDraw/gddraw_normal_map.gd").has_maps(target.nodes)
	if output_settings.get("center_displacement", false) and pending.get("images", {}).has(&"heightmap"):
		Displacement.Center.remember(surface.heightmap_texture, pending.images[&"heightmap"])
	var material: Material = Displacement.output(surface)
	material.resource_name = str(target.label) + " Painted"
	material.set_meta("gddraw_material_content_key", pending.content_key)
	# Godot adds default import parameters on first import. Capture that final
	# configuration so later changes (including channel remapping) prevent reuse.
	for channel in pending.get("channel_receipts", {}):
		if not pending.get("reused", {}).has(channel):
			pending.channel_receipts[channel]["import_sha256"] = _import_fingerprint(pending.paths[channel])
	var published := _publish(material, pending)
	if published.status != "ok": return published
	material.take_over_path(destination)
	var keys: Array = target.binding.get("material_export", {}).get("surface_keys", []).duplicate()
	if not export_only:
		var assigned := assign_replacement(members, material, undo_redo, plan)
		if assigned.status != "ok": return assigned
		var current := inspect_live_members(members)
		if not current.get("ok", false): return failure("The exported files were saved, but scene assignment could not be verified.")
		if not keys.has(current.key): keys.append(current.key)
	var record := {"content_key": pending.content_key, "surface_keys": keys, "paths": pending.paths.duplicate(), "material_sha256": FileAccess.get_sha256(destination), "channel_receipts": pending.get("channel_receipts", {}).duplicate(true)}
	target.binding["material_export"] = record
	# Once an output has been authored as a shader, hiding/removing a paint layer
	# must not silently switch its resource type on the next save.
	if not output_settings.is_empty(): target.binding["material_displacement"] = output_settings.duplicate()
	if pending.has("timings"): pending.timings.publish_assign_ms = (Time.get_ticks_usec() - started) / 1000.0
	var message := "Material exported." if export_only else "Saved and assigned material. Save the Godot scene to retain the assignment."
	if export_only and output_settings.get("preserve_edges", false): message += " Preserve edges requires a prepared mesh: use Materials → Prepare selected mesh edges and save the scene."
	return {"status": "ok", "message": message, "record": record, "material": material}

static func assign_replacement(members: Array, material: Material, undo_redo: Object = null, prepared_plan: Dictionary = {}) -> Dictionary:
	var plan := assignment_plan(members) if prepared_plan.is_empty() else prepared_plan
	if plan.status != "ok": return plan
	if undo_redo: undo_redo.create_action("Assign GDDraw Painted Material")
	for change in plan.get("mesh_changes", []):
		if undo_redo:
			undo_redo.add_do_property(change.node, "mesh", change.mesh)
			undo_redo.add_undo_property(change.node, "mesh", change.before)
		else: change.node.mesh = change.mesh
		# Preparation changes attributes only. Keep live paint bindings in step
		# with this undoable resource replacement; their CPU geometry is unchanged.
		for member in members:
			if member.session.source_node != change.node or not member.session.target: continue
			var binding = member.session.target
			if undo_redo:
				undo_redo.add_do_property(binding, "source_mesh", change.mesh)
				undo_redo.add_undo_property(binding, "source_mesh", binding.source_mesh)
			else: binding.source_mesh = change.mesh
	for assignment in plan.assignments:
		var node: Node = assignment.node
		if assignment.kind == "surface":
			if undo_redo:
				undo_redo.add_do_method(node, "set_surface_override_material", assignment.slot, material)
				undo_redo.add_undo_method(node, "set_surface_override_material", assignment.slot, assignment.previous)
			else: node.set_surface_override_material(assignment.slot, material)
		else:
			var property := "material" if assignment.kind == "csg" else "material_override"
			if undo_redo:
				undo_redo.add_do_property(node, property, material)
				undo_redo.add_undo_property(node, property, assignment.previous)
			else: node.set(property, material)
	if undo_redo: undo_redo.commit_action()
	for member in members:
		if member.session.target.get_material_for_slot(member.session.material_slot) != material:
			return failure("The exported files were saved, but a scene binding did not accept its material.")
	return {"status": "ok"}

static func is_dirty(target, members: Array) -> bool:
	var record: Dictionary = target.binding.get("material_export", {})
	# An unexported surface is already dirty; hashing every 4K raster layer on
	# brush release cannot change that answer.
	if str(record.get("content_key", "")).is_empty(): return true
	if record.get("content_key", "") != content_key(target): return true
	for member in members:
		var session = member.get("session")
		if not session or not session.target: return true
		var material: Material = session.target.get_material_for_slot(session.material_slot)
		if not material or material.resource_path != str(record.get("paths", {}).get("material", "")) or material.get_meta("gddraw_material_content_key", "") != record.content_key: return true
		material = Displacement.standard(material)
		if not material is StandardMaterial3D or material.albedo_color != Color.WHITE or material.roughness != 1.0 or material.metallic != 1.0 or not material.roughness_texture or not material.metallic_texture: return true
		if not material.emission_enabled or not material.emission_texture or material.emission != Color.WHITE or material.emission_energy_multiplier != 1.0 or material.emission_operator != BaseMaterial3D.EMISSION_OP_MULTIPLY or material.emission_on_uv2: return true
		var expected_normal := displacement_settings(target).is_empty() or preload("res://addons/GDDraw/gddraw_normal_map.gd").has_maps(target.nodes)
		if material.normal_enabled != expected_normal or not material.normal_texture or material.normal_scale != 1.0 or not material.ao_enabled or not material.ao_texture: return true
		if material.heightmap_enabled != (parallax_enabled(target) and not displacement_disabled(target)) or not material.heightmap_texture or material.heightmap_scale != 16.0 or material.heightmap_flip_texture or not material.heightmap_deep_parallax: return true
	return members.is_empty()

static func _validate_publish(pending: Dictionary) -> String:
	for channel in pending.get("reused", {}):
		if not _can_reuse_file(pending.paths[channel], pending.channel_receipts[channel]):
			return "An unchanged texture was modified during saving. Review and save again."
	var path: String = pending.paths.material
	if pending.get("updating", false):
		var expected: String = pending.get("expected_hash", "")
		if expected.is_empty() or not FileAccess.file_exists(path) or FileAccess.get_sha256(path) != expected:
			return "The exported material changed during saving. Choose a new destination to preserve it."
	elif FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path):
		return "The material destination now exists. Choose a new name."
	return ""

static func _publish(material: Material, pending: Dictionary) -> Dictionary:
	var destination: String = pending.paths.material
	var token := Crypto.new().generate_random_bytes(16).hex_encode()
	var temporary := destination.get_basename() + ".saving-" + token + ".tres"
	var backup := destination + ".replacing-" + token
	var uid := ResourceLoader.get_resource_uid(destination) if pending.get("updating", false) else -1
	if uid == -1: uid = ResourceUID.create_id()
	if ResourceSaver.save(material, temporary) != OK:
		DirAccess.remove_absolute(temporary)
		return failure("Could not save the exported material resource.")
	if _set_material_uid(temporary, uid) != OK:
		DirAccess.remove_absolute(temporary)
		return failure("Could not preserve the exported material UID.")
	var error := _validate_publish(pending)
	if not error.is_empty():
		DirAccess.remove_absolute(temporary)
		return failure(error)
	var updating: bool = pending.get("updating", false)
	if updating and DirAccess.rename_absolute(destination, backup) != OK:
		DirAccess.remove_absolute(temporary)
		return failure("Could not replace the previous material. Its files are unchanged.")
	if DirAccess.rename_absolute(temporary, destination) != OK:
		var restored := not updating or DirAccess.rename_absolute(backup, destination) == OK
		DirAccess.remove_absolute(temporary)
		return failure("Could not publish the material." if restored else "Could not restore the previous material. Recover it from " + backup)
	pending["published"] = true
	if ResourceUID.has_id(uid): ResourceUID.set_id(uid, destination)
	else: ResourceUID.add_id(uid, destination)
	if updating: DirAccess.remove_absolute(backup)
	return {"status": "ok"}

static func _set_material_uid(path: String, uid: int) -> Error:
	if ResourceSaver.has_method("set_uid"): return ResourceSaver.call("set_uid", path, uid)
	# Godot 4.4 lacks ResourceSaver.set_uid. Only edit the header of our own
	# freshly serialized text resource, before it becomes the published file.
	var text := FileAccess.get_file_as_string(path)
	var end := text.find("\n")
	if end < 0 or not text.begins_with("[gd_resource "): return ERR_FILE_CORRUPT
	var header := text.substr(0, end).strip_edges()
	if not header.ends_with("]"): return ERR_FILE_CORRUPT
	var pattern := RegEx.new()
	pattern.compile(' uid="[^"]*"')
	header = pattern.sub(header, "").trim_suffix("]") + ' uid="' + ResourceUID.id_to_text(uid) + '"]'
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not file: return FileAccess.get_open_error()
	file.store_string(header + text.substr(end))
	var error := file.get_error()
	file.close()
	return error

static func discard_pending(pending: Dictionary) -> void:
	if pending.get("published", false): return
	var written: Array[String] = []
	for path in pending.get("written", []): written.append(str(path))
	_cleanup(written)
	if pending.get("updating", false) and not written.is_empty():
		DirAccess.remove_absolute(written[0].get_base_dir())

static func _cleanup(paths: Array[String]) -> void:
	for path in paths: DirAccess.remove_absolute(path)

static func failure(message: String) -> Dictionary:
	return {"status": "error", "message": message}
