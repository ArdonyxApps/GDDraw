@tool
extends RefCounted
## Read-only checks: never prepare meshes or sample textures to display advice.
const Export := preload("res://addons/GDDraw/gddraw_material_export.gd")
const Edges := preload("res://addons/GDDraw/gddraw_displacement_edges.gd")
const Adapter := Export.Displacement
const UNPROTECTED_MESSAGE := "Preserve edges is off. Displacement can separate faces at hard edges or UV seams and create gaps or spikes. Enable Preserve edges in Edit Material > Advanced displacement to protect these boundaries. Leave it off only when boundary movement is intentional, such as on a smooth surface or terrain."

static func material_settings(material: Material) -> Dictionary:
	if material is StandardMaterial3D:
		return {"settings": Adapter.settings(material)} if Adapter.HeightMap.has_height(material) else {}
	if not material is ShaderMaterial or not material.shader or material.get_script() or material.next_pass: return {}
	var version: int = material.get_meta(Adapter.VERSION, 0)
	if version not in [1, 2, 3, 4, Adapter.CURRENT_VERSION] or not material.has_meta(Adapter.SURFACE): return {}
	var authored = material.get_meta(Adapter.SURFACE)
	if not authored is StandardMaterial3D: return {}
	if material.shader.code != Adapter._shader_variant(authored, version).code or not material.get_shader_parameter("height_map"): return {}
	# Read current uniforms directly. Polling advice must not allocate replacement
	# StandardMaterial3Ds or render resources for every neighboring surface.
	var value := {"enabled": true, "amount": material.get_shader_parameter("amount"), "midlevel": material.get_shader_parameter("midlevel")}
	if version >= 4:
		value["preserve_edges"] = material.get_shader_parameter("preserve_edges")
		value["edge_width"] = material.get_shader_parameter("edge_width")
	if version >= 5: value["center_displacement"] = material.get_shader_parameter("center_displacement")
	return {"settings": value} if Adapter.valid_settings(value) else {}

static func selected_settings(choice: Dictionary) -> Dictionary:
	var source = choice.get("source")
	if not source or not source.loading_error().is_empty(): return {}
	if not source.is_loading(): return source.get_displacement() if source.has_image(&"heightmap") else {}
	# Authored metadata is available before height pixels finish loading. Never
	# enable displacement on the partial paint source just to show advice.
	var settings = choice.get("authored_displacement", {})
	return settings.duplicate() if settings is Dictionary and Adapter.valid_settings(settings) else {}

static func message(target, choice: Dictionary, meshes: Array = [], fallback: Dictionary = {}, neighbors: Array = []) -> String:
	if not target: return ""
	if Export.displacement_disabled(target): return ""
	var entries: Array = []
	_collect(target.nodes, entries)
	var source = choice.get("source")
	var selected := selected_settings(choice)
	if not selected.is_empty() or (source and not source.is_loading() and source.has_image(&"heightmap")):
		entries.append({"name": str(choice.get("name", "Selected material")), "settings": selected})
	var effective := Export.displacement_settings(target)
	if not target.binding.has("material_displacement") and effective.is_empty():
		effective = fallback
		if effective.is_empty():
			for entry in entries:
				if not entry.settings.is_empty():
					effective = entry.settings
					break
	entries.append_array(neighbors)
	var notices := PackedStringArray()
	var unprotected := PackedStringArray()
	if not effective.is_empty() and not effective.get("preserve_edges", false): unprotected.append("Current surface")
	for entry in entries:
		if not entry.settings.is_empty() and not entry.settings.get("preserve_edges", false) and not str(entry.name) in unprotected:
			unprotected.append(str(entry.name))
		var mismatch := differences(effective, entry.settings)
		if mismatch.is_empty(): continue
		var notice := "%s: %s." % [entry.name, "; ".join(mismatch)]
		if not notice in notices: notices.append(notice)
	if not notices.is_empty():
		notices.insert(0, "Displacement settings differ. Mixing these materials may cause seams or unexpected deformation. Each painted surface uses one set of displacement settings; existing target settings take priority, otherwise the first visible displacement layer supplies them.")
		notices.append("Review these settings in Edit Material before painting. Differences can be intentional; painting is still available.")
	if not unprotected.is_empty():
		notices.append(UNPROTECTED_MESSAGE + "\nAffected: " + ", ".join(unprotected) + ".")
	if effective.get("preserve_edges", false):
		for mesh in meshes:
			if not Edges.prepared(mesh):
				notices.append("Preserve edges needs prepared geometry. GDDraw prepares a private preview copy and prepares supported static meshes when assigning the saved material. For explicit preparation, use Materials > Prepare current object and save the scene. CSG must be converted to a static mesh; skinned meshes are unsupported.")
				break
	return "\n\n".join(notices)

static func differences(target: Dictionary, material: Dictionary) -> PackedStringArray:
	var result := PackedStringArray()
	if target.is_empty() and material.is_empty(): return result
	if target.is_empty() != material.is_empty():
		result.append("Use displacement is %s (target: %s)" % [_on(not material.is_empty()), _on(not target.is_empty())])
		return result
	for key in ["preserve_edges", "center_displacement"]:
		if target.get(key, false) != material.get(key, false):
			result.append("%s is %s (target: %s)" % ["Preserve edges" if key == "preserve_edges" else "Center displacement", _on(material.get(key, false)), _on(target.get(key, false))])
	for key in ["amount", "midlevel", "edge_width"]:
		if key == "midlevel" and target.get("center_displacement", false) and material.get("center_displacement", false): continue
		if key == "edge_width" and not (target.get("preserve_edges", false) and material.get("preserve_edges", false)): continue
		var fallback := 0.03 if key == "edge_width" else 1.0
		if not is_equal_approx(float(target.get(key, fallback)), float(material.get(key, fallback))):
			result.append("%s is %s (target: %s)" % [key.capitalize(), material.get(key, fallback), target.get(key, fallback)])
	return result

static func _on(enabled: bool) -> String:
	return "on" if enabled else "off"

static func _collect(nodes: Array, entries: Array) -> void:
	for node in nodes:
		if not node.visible or node.opacity <= 0.0: continue
		if node.is_material_layer():
			var source = node.material_payload.get_source()
			if not source.is_loading() and source.has_image(&"heightmap"):
				entries.append({"name": node.name, "settings": source.get_displacement()})
		elif node.is_group(): _collect(node.children, entries)
