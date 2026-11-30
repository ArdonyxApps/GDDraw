extends "res://tests/test_material_responsive.gd"

class SceneDock extends MixedDock:
	var builds := 0
	func _needs_material_paint_preparation(_target) -> bool: return true
	func _build_material_surface_preload(target_id: String, key: String) -> Dictionary:
		builds += 1
		return super._build_material_surface_preload(target_id, key)

func _run() -> void:
	neutral_settings()
	await preload_failure_feedback()
	await shared_scene()
	print("Material scene compatibility: %d assertions, %d failures" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)

func preload_failure_feedback() -> void:
	var preload_queue = load("res://addons/GDDraw/gddraw_material_surface_preload.gd").new()
	root.add_child(preload_queue)
	var attempts := [0]
	preload_queue.enqueue("unsupported", func():
		attempts[0] += 1
		return {"error": "Material painting: Unsupported setting: emission enabled."})
	for frame in 5: await process_frame
	check(attempts[0] == 1 and not preload_queue.busy(), "failed background validation is not retried endlessly")
	check(preload_queue.errors.get("unsupported", "").contains("emission"), "background validation preserves actionable feedback")
	preload_queue.reset()
	check(preload_queue.errors.is_empty(), "new sessions discard old preparation failures")
	preload_queue.free()

func neutral_settings() -> void:
	var original := StandardMaterial3D.new()
	original.emission_enabled = true
	original.vertex_color_use_as_albedo = true
	var geometry := mesh(texture(16))
	var session := {"material": original, "mesh_snapshot": geometry, "material_slot": 0, "target": null}
	var capture := Support.paint_material(session)
	check(Support.Library.validate_settings(capture).ok, "inactive import switches allow scene material painting")
	check(original.emission_enabled and original.vertex_color_use_as_albedo, "normalization leaves the scene material untouched")
	original.emission = Color(0.1, 0, 0)
	check(Support.Library.validate_settings(Support.paint_material(session)).ok, "authored emission color is supported")
	original.emission = Color.BLACK
	original.emission_texture = texture(16)
	check(Support.Library.validate_settings(Support.paint_material(session)).ok and Support.paint_material(session).emission_texture == original.emission_texture, "authored emission texture is supported and retained")
	original.emission_texture = null
	var arrays := geometry.surface_get_arrays(0)
	var colors := PackedColorArray()
	colors.resize(arrays[Mesh.ARRAY_VERTEX].size())
	colors.fill(Color.WHITE)
	arrays[Mesh.ARRAY_COLOR] = colors
	var white_mesh := ArrayMesh.new()
	white_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	session.mesh_snapshot = white_mesh
	check(Support.Library.validate_settings(Support.paint_material(session)).ok, "explicit white vertex colors are neutral")
	colors[0] = Color.RED
	arrays[Mesh.ARRAY_COLOR] = colors
	var colored_mesh := ArrayMesh.new()
	colored_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	session.mesh_snapshot = colored_mesh
	check(not Support.Library.validate_settings(Support.paint_material(session)).ok, "authored vertex tint remains protected")
	original.vertex_color_use_as_albedo = false
	check(Support.Library.validate_settings(Support.paint_material(session)).ok, "disabled vertex tint does not block painting")

func shared_scene() -> void:
	var hierarchy := Node3D.new()
	root.add_child(hierarchy)
	var maps := []
	for index in 7: maps.append(texture(64))
	var materials := []
	for index in 7:
		var material := StandardMaterial3D.new()
		material.albedo_texture = maps[index]
		material.emission_enabled = true
		material.vertex_color_use_as_albedo = true
		materials.append(material)
	for index in 33:
		var object := MeshInstance3D.new()
		object.mesh = mesh(maps[index % 7])
		object.mesh.surface_set_material(0, materials[index % 7])
		object.position.x = index * 3
		hierarchy.add_child(object)
	var dock := SceneDock.new()
	root.add_child(dock)
	await process_frame
	dock._begin_3d_layer_session(Discovery.new().discover([hierarchy], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	while not dock._pending_3d_import.is_empty(): await process_frame
	while not dock._paint_3d_pending_context_indexes.is_empty(): await process_frame
	dock._on_view_mode_selected(1)
	check(dock._layer_session.paint_targets.size() == 7, "33 objects share seven paint targets")
	Support.clear_frame_sharing_keys()
	var started := Time.get_ticks_usec()
	for sweep in 10:
		for target in dock._layer_session.paint_targets: dock._material_surface_preparation_key(target)
	print("33-object preparation keys, ten sweeps: %.3f ms" % [(Time.get_ticks_usec() - started) / 1000.0])
	check(Support._frame_sharing_keys.size() == 7, "shared resources are fingerprinted once per frame")
	var bindings: Array = dock._texture_3d_layer_coordinator.get_preview_entries()
	dock._material_panel._choose(0)
	dock._set_material_mode(true)
	var painted := {}
	for binding in bindings:
		if painted.has(binding.target_id): continue
		painted[binding.target_id] = true
		var paint_hit := hit(dock, binding, Vector2(0.4, 0.4))
		dock._route_3d_hit_to_paint_target(paint_hit)
		dock._advance_material_paint_preparation()
		check(await wait_ready(dock), "shared target prepares despite neutral importer flags")
		check(dock._on_3d_paint_uv_started(paint_hit), "material stroke starts on shared target")
		dock._sync_3d_paint_texture()
		dock._on_3d_paint_uv_finished()
		var target = dock._layer_session.get_target(binding.target_id)
		check(target.get_selected_layer().is_material_layer(), "stroke creates material layer")
		check(not target.get_selected_layer().image.is_invisible(), "stroke leaves albedo artwork")
	for material in materials:
		check(material.emission_enabled and material.vertex_color_use_as_albedo, "paint does not change original scene switches")
	for paint_target in dock._layer_session.paint_targets:
		check(dock.MaterialExport.validate_target(paint_target, dock._texture_3d_layer_coordinator.target_members[paint_target.target_id]).is_empty(), "neutral imported settings also validate for material export")
	# A real unsupported setting should report once and remain blocked cheaply.
	var unsupported := MeshInstance3D.new()
	unsupported.mesh = mesh(texture(64))
	var source_material: StandardMaterial3D = unsupported.mesh.surface_get_material(0)
	source_material.clearcoat_enabled = true
	root.add_child(unsupported)
	dock._begin_3d_layer_session(Discovery.new().discover([unsupported], Discovery.Scope.SELECTED_HIERARCHY), false, true)
	var target = dock._layer_session.get_active_target()
	dock._advance_material_paint_preparation()
	var builds: int = dock.builds
	for frame in 5: await process_frame
	check(dock.builds == builds, "unsupported surface is not revalidated each frame")
	check(dock._material_paint_warmup.error.contains("clearcoat"), "preparation preserves the reason painting is blocked")
	check(not dock._material_paint_warmup.busy(), "unsupported surface never displays an endless loading state")
	var blocked_hit := hit(dock, dock._texture_3d_layer_coordinator.get_preview_entries()[0], Vector2(0.4, 0.4))
	check(not dock._on_3d_paint_uv_started(blocked_hit), "unsupported click is rejected before creating artwork")
	check(not target.binding.get("material_surface", false), "failed preparation leaves the document unconverted")
	source_material.clearcoat_enabled = false
	# Explicit input invalidates the frame cache even after a same-frame edit.
	dock._on_3d_paint_uv_started(blocked_hit)
	check(await wait_ready(dock), "correcting the material invalidates the previous failure")
	check(dock._on_3d_paint_uv_started(blocked_hit), "corrected material paints without reopening the session")
	dock._on_3d_paint_uv_finished()
	dock.free()
	hierarchy.free()
	unsupported.free()
	await process_frame
