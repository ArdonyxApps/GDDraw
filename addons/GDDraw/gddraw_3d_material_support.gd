@tool
extends RefCounted
## Validates the whole shared surface before creating any material artwork.
const Library := preload("res://addons/GDDraw/gddraw_material_library.gd")
const Payload := preload("res://addons/GDDraw/gddraw_material_layer.gd")
static var _sharing_frame := -1
static var _frame_sharing_keys := {}


static func clear_frame_sharing_keys() -> void:
	_sharing_frame = Engine.get_process_frames()
	_frame_sharing_keys.clear()


static func frame_sharing_key(material: Material) -> String:
	if _sharing_frame != Engine.get_process_frames(): clear_frame_sharing_keys()
	var id := material.get_instance_id() if material else 0
	if not _frame_sharing_keys.has(id): _frame_sharing_keys[id] = sharing_key(material)
	return _frame_sharing_keys[id]


static func paint_material(session) -> StandardMaterial3D:
	var material := Library.Displacement.standard(session.material)
	if not material: return null
	if material.get_meta(Library.Displacement.DISABLED, false):
		# Capture the retained channels/settings without changing the scene material.
		material = material.duplicate()
		Library.Source.HeightMap.set_parallax(material, material.get_meta(Library.Source.HeightMap.PARALLAX, true))
		Library.Displacement.attach(material, material.get_meta(Library.Displacement.SUSPENDED_SETTINGS, {}))
	var neutral_emission := material.emission_enabled and material.emission_texture == null and material.emission.r == 0.0 and material.emission.g == 0.0 and material.emission.b == 0.0
	var geometry: Mesh = session.get("mesh_snapshot")
	var surface = session.get("target")
	if geometry == null and surface: geometry = surface.mesh_snapshot
	var neutral_vertices := material.vertex_color_use_as_albedo and geometry != null
	if neutral_vertices:
		var slots: PackedInt32Array = surface.preview_surface_slots if surface else PackedInt32Array([session.material_slot])
		if slots.is_empty(): neutral_vertices = false
		for slot in slots:
			if slot < 0 or slot >= geometry.get_surface_count():
				neutral_vertices = false
				break
			var colors: PackedColorArray = geometry.surface_get_arrays(slot)[Mesh.ARRAY_COLOR] if geometry.surface_get_format(slot) & Mesh.ARRAY_FORMAT_COLOR else PackedColorArray()
			for color in colors:
				if color != Color.WHITE:
					neutral_vertices = false
					break
			if not neutral_vertices: break
	if neutral_emission or neutral_vertices:
		# Imported assets often enable these switches without contributing any
		# shading. Normalize only our private capture, never the scene resource.
		material = material.duplicate()
		if neutral_emission: material.emission_enabled = false
		if neutral_vertices: material.vertex_color_use_as_albedo = false
	return material


static func sharing_key(material: Material) -> String:
	if not material: return "missing"
	var normalized := Library.Displacement.standard(material)
	if normalized: material = normalized
	# Compare authored settings without decoding textures during discovery. Resource
	# labels/locality do not affect appearance; texture references are conservative:
	# different resources stay separate even when their current pixels happen to match.
	var parts := PackedStringArray([material.get_class()])
	var displacement := Library.Displacement.settings(material)
	if not displacement.is_empty(): parts.append(JSON.stringify(displacement))
	if material.get_meta(Library.Displacement.DISABLED, false):
		parts.append("displacement_disabled:" + JSON.stringify(material.get_meta(Library.Displacement.SUSPENDED_SETTINGS, {})))
	for property in material.get_property_list():
		var name: String = property.name
		if not (int(property.usage) & PROPERTY_USAGE_STORAGE): continue
		if name in ["resource_name", "resource_path", "resource_local_to_scene", "albedo_texture"] or name.begins_with("metadata/"): continue
		var value = material.get(name)
		parts.append(name)
		parts.append("resource:%s" % value.get_instance_id() if value is Resource else var_to_str(value))
	return "|".join(parts).sha256_text()


static func inspect_members(members: Array) -> Dictionary:
	if members.is_empty(): return _error("No scene bindings are available for this material target.")
	var first := {}
	var captures := {}
	for member in members:
		var session = member.get("session")
		if not session or not is_instance_valid(session.source_node) or not session.source_node.is_inside_tree():
			return _error("A source surface is no longer available.")
		var material := paint_material(session)
		var validation := Library.validate_settings(material)
		if not validation.ok: return _error("Material painting: " + validation.message)
		var capture_key: int = session.material.get_instance_id()
		if not captures.has(capture_key): captures[capture_key] = Library.resolve(material)
		var resolved: Dictionary = captures[capture_key]
		if not resolved.ok: return _error("Material painting: " + resolved.message)
		resolved["displacement_disabled"] = material.get_meta(Library.Displacement.DISABLED, false) == true
		if session.uv_vertices.is_empty() or is_zero_approx(resolved.scale.x) or is_zero_approx(resolved.scale.y):
			return _error("Material painting requires usable UV1 coordinates.")
		for uv in session.uv_vertices:
			var mapped: Vector2 = uv * resolved.scale + resolved.offset
			if not mapped.is_finite() or absf(mapped.x) > 16384 or absf(mapped.y) > 16384:
				return _error("Material painting requires finite transformed UV1 coordinates within ±16384.")
			if not resolved.repeat and (mapped.x < -0.00001 or mapped.y < -0.00001 or mapped.x > 1.00001 or mapped.y > 1.00001):
				return _error("UV1 extends outside 0–1. Enable texture repeat on the scene material to paint tiled UVs.")
		var key: String = resolved.source.get_fingerprint() + JSON.stringify([resolved.scale.x, resolved.scale.y, resolved.offset.x, resolved.offset.y, resolved.repeat])
		if resolved.displacement_disabled: key += ":displacement_disabled"
		var tint := Color(material.albedo_color.r, material.albedo_color.g, material.albedo_color.b, 1.0)
		if tint != Color.WHITE: key += var_to_str(tint)
		if first.is_empty():
			first = resolved
			first["key"] = key
			first["albedo_tint"] = tint
		elif first.key != key:
			return _error("The shared surface settings changed. Reopen the hierarchy to rebuild separate painting targets.")
	return first


static func convert(target, surface: Dictionary) -> bool:
	if target.binding.get("material_surface", false): return true
	if not surface.get("ok", false): return false
	var selected: String = target.selected_layer_id
	var tint: Color = surface.get("albedo_tint", Color.WHITE)
	if tint != Color.WHITE:
		# Preserve every child and recipe. Tinting children separately would change
		# overlapping translucent artwork; the opaque scene shader tints the result.
		var legacy: Array = target.nodes.duplicate()
		var group_id: String = target.add_group("Imported color layers")
		var group = target.find_node(group_id)
		group.children = legacy
		group.albedo_tint = tint
		group.albedo_opaque = true
		target.nodes = [group]
	var base = Payload.create_uniform(surface.source, target.size, 255)
	base.name = "Imported surface"
	base.locked = true
	# The canvas is already in albedo-texture coordinates. The private preview
	# applies the scene UV transform once, equally to all baked channels.
	base.repeat_texture = false
	var id: String = target.add_material_layer(base, "", target.nodes.size())
	if id.is_empty(): return false
	target.select_layer(selected)
	target.binding["material_surface"] = true
	target.binding["material_surface_key"] = surface.key
	target.binding["material_texture_repeat"] = bool(surface.get("repeat", false))
	if not surface.get("displacement", {}).is_empty(): target.binding["material_displacement"] = surface.displacement.duplicate()
	if surface.get("displacement_disabled", false): target.binding["material_displacement_disabled"] = true
	return true


static func _error(message: String) -> Dictionary:
	return {"ok": false, "message": message}
