@tool
extends RefCounted
## Library edits keep the material path/UID and write independent texture revisions.
const Library := preload("res://addons/GDDraw/gddraw_material_library.gd")
const Export := preload("res://addons/GDDraw/gddraw_material_export.gd")
const Paths := preload("res://addons/GDDraw/gddraw_storage_paths.gd")

static func writable(path: String) -> bool:
	return path.get_extension().to_lower() == "tres" and Paths.is_writable_project_path(path) and not path.contains("..") and FileAccess.file_exists(path)

static func prepare_update(choice: Dictionary, path: String, expected: String, job = null) -> Dictionary:
	if not writable(path): return {"ok": false, "message": "Save a copy to edit this material."}
	if expected.is_empty() or FileAccess.get_sha256(path) != expected:
		return {"ok": false, "message": "This material changed since it was opened. Reopen it or save a copy."}
	var revision := choice.duplicate()
	revision.name = "edit_" + Crypto.new().generate_random_bytes(12).hex_encode()
	var pending := Library.prepare_save(revision, path.get_base_dir().path_join("revisions"), job)
	if pending.ok:
		pending.choice = choice
		pending["update_path"] = path
		pending["expected_hash"] = expected
	return pending

static func finish_update(pending: Dictionary) -> Dictionary:
	var material := Library.material_from_choice(pending.choice)
	if not material: return Library.abort_save(pending, "Could not prepare the material.")
	var original := Library.Displacement.standard(ResourceLoader.load(pending.update_path, "Material", ResourceLoader.CACHE_MODE_IGNORE))
	if not original: return Library.abort_save(pending, "The original material is no longer supported.")
	# Retain surface flags that are outside this editor (culling, filtering,
	# shadows, and other supported render settings). Channel values are baked.
	var controlled := ["albedo_color", "roughness", "metallic", "normal_enabled", "normal_scale", "ao_enabled", "emission_enabled", "emission", "emission_energy_multiplier", "emission_operator", "emission_on_uv2", "emission_intensity", "heightmap_enabled", "heightmap_scale", "heightmap_flip_texture", "heightmap_deep_parallax", "heightmap_min_layers", "heightmap_max_layers", "uv1_scale", "uv1_offset", "texture_repeat"]
	for channel in Library.Source.CHANNELS:
		controlled.append(str(channel) + "_texture")
		controlled.append(str(channel) + "_texture_channel")
	for property in original.get_property_list():
		var key: String = property.name
		if property.usage & PROPERTY_USAGE_STORAGE and key not in controlled and not key.begins_with("resource_") and not key.begins_with("metadata/") and key != "script":
			material.set(key, original.get(key))
	for channel in Library.Source.CHANNELS:
		var texture: Texture2D = material.get(str(channel) + "_texture")
		if texture: texture.take_over_path(pending.destination.path_join("textures").path_join(str(channel) + Library.Source.HeightMap.extension(channel)))
	Library.RoughnessMap.bind_path(material, pending.destination.path_join("textures"))
	Library.Source.HeightMap.bind_path(material, pending.destination.path_join("textures"))
	var output: Material = Library.Displacement.output(material)
	output.set_meta("gddraw_import_sources", pending.choice.get("import_sources", PackedStringArray()))
	# Publish textures before their referencing resource; all files are complete.
	if DirAccess.remove_absolute(pending.destination.path_join(".gdignore")) != OK:
		return Library.abort_save(pending, "Could not publish the material textures.")
	var result := publish(output, pending.update_path, pending.expected_hash)
	if not result.ok: return Library.abort_save(pending, result.message)
	return result

static func publish(output: Material, path: String, expected: String) -> Dictionary:
	if not writable(path): return {"ok": false, "message": "Save a copy to edit this material."}
	var previous: Material = ResourceLoader.load(path, "Material") if ResourceLoader.has_cached(path) else null
	var result := Export._publish(output, {"paths": {"material": path}, "updating": true, "expected_hash": expected})
	if result.get("status", "") != "ok": return {"ok": false, "message": result.get("message", "Could not save material.")}
	if previous and previous.get_class() == output.get_class():
		# Existing scene references to the same resource type update immediately.
		for key in previous.get_meta_list(): previous.remove_meta(key)
		for property in output.get_property_list():
			if property.usage & PROPERTY_USAGE_STORAGE and property.name not in ["resource_path", "script"]:
				previous.set(property.name, output.get(property.name))
		previous.emit_changed()
		output = previous
	output.take_over_path(path)
	return {"ok": true, "path": path, "material": output, "previous": previous}

static func rename_material(path: String, title: String) -> Dictionary:
	title = title.strip_edges()
	if title.is_empty(): return {"ok": false, "message": "Enter a material name."}
	if not writable(path): return {"ok": false, "message": "Save a copy to rename this material."}
	var expected := FileAccess.get_sha256(path)
	var material := ResourceLoader.load(path, "Material", ResourceLoader.CACHE_MODE_IGNORE)
	if not material or not Library.validate_settings(material).ok:
		return {"ok": false, "message": "This material cannot be edited by GDDraw."}
	material.resource_name = title
	return publish(material, path, expected)

static func scene_assignments(scene: Node, path: String, previous: Material) -> Array[Dictionary]:
	var assignments: Array[Dictionary] = []
	var pending: Array[Node] = [scene]
	while not pending.is_empty():
		var node: Node = pending.pop_back()
		for child in node.get_children(): pending.append(child)
		if node is GeometryInstance3D:
			for property in ["material_override", "material_overlay"]:
				var value: Material = node.get(property)
				if value and (value == previous or value.resource_path == path):
					assignments.append({"node": node, "property": property, "before": value})
		if node is CSGShape3D and node.has_method("get_material"):
			var value: Material = node.call("get_material")
			if value and (value == previous or value.resource_path == path):
				assignments.append({"node": node, "property": "material", "before": value})
		if node is MeshInstance3D and node.mesh:
			for slot in range(node.mesh.get_surface_count()):
				var value: Material = node.get_surface_override_material(slot)
				var effective: Material = value if value else node.mesh.surface_get_material(slot)
				if effective and (effective == previous or effective.resource_path == path):
					assignments.append({"node": node, "slot": slot, "before": value})
	return assignments
