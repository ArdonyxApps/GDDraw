@tool
extends RefCounted
## Fresh, immutable outputs keep original assets and editor assignment undo intact.
const Paths := preload("res://addons/GDDraw/gddraw_storage_paths.gd")
const Preview := preload("res://addons/GDDraw/gddraw_material_preview.gd")
const Support := preload("res://addons/GDDraw/gddraw_3d_material_support.gd")
const Session := preload("res://addons/GDDraw/gddraw_layer_session.gd")
const CHANNELS := preload("res://addons/GDDraw/gddraw_material_source.gd").CHANNELS
static var _content_keys := {}

static func content_key(target) -> String:
	var id: int = target.get_instance_id()
	var revision_parts := PackedStringArray([str(target.get_content_revision()), str(target.size), JSON.stringify(target.channel_defaults)])
	_append_revision(revision_parts, target.nodes)
	var revision := "|".join(revision_parts)
	var cached: Dictionary = _content_keys.get(id, {})
	if cached.get("target") and cached.target.get_ref() == target and cached.get("revision") == revision: return cached.key
	var parts := PackedStringArray([str(target.size), JSON.stringify(target.channel_defaults)])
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
		paths[channel] = path.get_base_dir().path_join("textures").path_join(path.get_file().get_basename() + "_" + str(channel) + ".png")
	return paths

static func validate_destination(destination: String) -> String:
	var paths := output_paths(destination)
	if paths.is_empty(): return "Choose a new .tres path inside res:// and outside the plugin folder."
	for path in paths.values():
		if FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path) or FileAccess.file_exists(path + ".import"):
			return "Output already exists: %s. Choose a new material name to preserve existing assets and undo." % path
	return ""

static func suggest_destination(target, used: Dictionary) -> String:
	var name := str(target.label).validate_filename().to_snake_case().replace(" ", "_")
	if name.is_empty(): name = "painted_material"
	for index in range(1, 10000):
		var stem := "%s_%03d" % [name, index]
		var path := "res://gddraw/materials/%s/%s.tres" % [stem, stem]
		if not used.has(path.to_lower()) and validate_destination(path).is_empty(): return path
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
		live.append({"session": {"source_node": session.source_node, "material": session.target.get_material_for_slot(session.material_slot), "uv_vertices": session.uv_vertices}})
	return Support.inspect_members(live)

static func validate_target(target, members: Array) -> String:
	var plan := assignment_plan(members)
	if plan.status != "ok": return plan.message
	var current := inspect_live_members(members)
	if not current.get("ok", false): return str(current.get("message", "The source material changed."))
	var accepted: Array = target.binding.get("material_export", {}).get("surface_keys", []).duplicate()
	accepted.append(target.binding.get("material_surface_key", ""))
	if not accepted.has(current.key): return "The scene material changed outside GDDraw. Restore its original or previously exported material before assigning."
	return ""

static func write_textures(target, destination: String, members: Array, export_only := false) -> Dictionary:
	var error := validate_destination(destination)
	if error.is_empty() and not export_only: error = validate_target(target, members)
	if not error.is_empty(): return failure(error)
	var paths := output_paths(destination)
	if DirAccess.make_dir_recursive_absolute(paths.material.get_base_dir()) != OK: return failure("Could not create the material output folder.")
	if DirAccess.make_dir_recursive_absolute(paths.albedo.get_base_dir()) != OK: return failure("Could not create the texture output folder.")
	var images := {}
	var written: Array[String] = []
	var preview := Preview.new()
	for channel in CHANNELS:
		var image := preview.composite(target, Rect2i(Vector2i.ZERO, target.size), channel)
		if not image or image.is_empty():
			_cleanup(written)
			return failure("Could not bake " + str(channel) + ".")
		if channel in [&"roughness", &"metallic", &"ao", &"heightmap"]: image.convert(Image.FORMAT_R8)
		written.append(paths[channel])
		if image.save_png(paths[channel]) != OK:
			_cleanup(written)
			return failure("Could not write " + str(paths[channel]) + ".")
		images[channel] = image
		# Explicit lossless data imports: scalar maps must not receive normal-map
		# detection, roughness processing, or lossy compression on first import.
		var config := ConfigFile.new()
		config.set_value("remap", "importer", "texture")
		config.set_value("remap", "type", "CompressedTexture2D")
		config.set_value("params", "compress/mode", 0)
		config.set_value("params", "compress/normal_map", 2)
		config.set_value("params", "detect_3d/compress_to", 0)
		config.set_value("params", "roughness/mode", 0)
		config.set_value("params", "mipmaps/generate", false)
		config.set_value("params", "process/fix_alpha_border", false)
		written.append(paths[channel] + ".import")
		if config.save(paths[channel] + ".import") != OK:
			_cleanup(written)
			return failure("Could not configure the texture import.")
	return {"status": "ok", "paths": paths, "images": images, "content_key": content_key(target), "written": written}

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
	preload("res://addons/GDDraw/gddraw_height_map.gd").configure(material, textures.get(&"heightmap"))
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
	return material

static func finish(target, members: Array, pending: Dictionary, textures: Dictionary, undo_redo: Object = null, export_only := false) -> Dictionary:
	var error := "" if export_only else validate_target(target, members)
	if not error.is_empty(): return failure(error)
	if content_key(target) != pending.content_key: return failure("Artwork changed during export. Review and save it again.")
	for channel in CHANNELS:
		if not textures.get(channel) is Texture2D: return failure("A baked texture has not finished importing.")
	if FileAccess.file_exists(pending.paths.material): return failure("The material destination now exists. Choose a new name.")
	var material := make_material(textures, StandardMaterial3D.new() if export_only else members[0].session.material)
	material.resource_name = str(target.label) + " Painted"
	material.set_meta("gddraw_material_content_key", pending.content_key)
	if ResourceSaver.save(material, pending.paths.material) != OK: return failure("Could not save the exported material resource.")
	material.take_over_path(pending.paths.material)
	if export_only: return {"status": "ok", "material": material, "message": "Material exported."}
	var assigned := assign_replacement(members, material, undo_redo)
	if assigned.status != "ok": return assigned
	var current := inspect_live_members(members)
	if not current.get("ok", false): return failure("The exported files were saved, but scene assignment could not be verified.")
	var keys: Array = target.binding.get("material_export", {}).get("surface_keys", []).duplicate()
	if not keys.has(current.key): keys.append(current.key)
	var record := {"content_key": pending.content_key, "surface_keys": keys, "paths": pending.paths.duplicate()}
	target.binding["material_export"] = record
	return {"status": "ok", "message": "Saved and assigned material. Save the Godot scene to retain the assignment.", "record": record, "material": material}

static func assign_replacement(members: Array, material: StandardMaterial3D, undo_redo: Object = null) -> Dictionary:
	var plan := assignment_plan(members)
	if plan.status != "ok": return plan
	if undo_redo: undo_redo.create_action("Assign GDDraw Painted Material")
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
	if record.get("content_key", "") != content_key(target): return true
	for member in members:
		var session = member.get("session")
		if not session or not session.target: return true
		var material: Material = session.target.get_material_for_slot(session.material_slot)
		if not material or material.resource_path != str(record.get("paths", {}).get("material", "")) or material.get_meta("gddraw_material_content_key", "") != record.content_key: return true
		if not material is StandardMaterial3D or material.albedo_color != Color.WHITE or material.roughness != 1.0 or material.metallic != 1.0 or not material.roughness_texture or not material.metallic_texture: return true
		if not material.normal_enabled or not material.normal_texture or material.normal_scale != 1.0 or not material.ao_enabled or not material.ao_texture: return true
		if not material.heightmap_enabled or not material.heightmap_texture or material.heightmap_scale != 16.0 or material.heightmap_flip_texture or not material.heightmap_deep_parallax: return true
	return members.is_empty()

static func _cleanup(paths: Array[String]) -> void:
	for path in paths: DirAccess.remove_absolute(path)

static func failure(message: String) -> Dictionary:
	return {"status": "error", "message": message}
