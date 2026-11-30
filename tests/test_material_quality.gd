extends "res://tests/test_material_responsive.gd"

class LegacyPreviewSettings extends RefCounted:
	var reads: Array[String] = []
	var values := {"material_performance_preview": true, "material_directory": "res://missing_quality_test_library"}
	func get_project_metadata(_section: String, key: String, fallback = null):
		reads.append(key)
		return values.get(key, fallback)
	func set_project_metadata(_section: String, key: String, value) -> void:
		values[key] = value

func _run() -> void:
	await material_workflow()
	await quality_preloads()
	print("Unified material preview: %d assertions, %d failures" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)

func export_exact(dock, target, label: String) -> void:
	var exported: Dictionary = dock.MaterialExport.write_textures(target, "res://quality_export_%d/material.tres" % Time.get_ticks_usec(), [], true, dock._material_3d_channels.get(target.target_id, {}))
	check(exported.status == "ok", label + " export succeeds")
	var expected: Dictionary = target.composite_channels()
	for channel in Source.CHANNELS:
		check(exported.images[channel].get_size() == target.size and exported.images[channel].get_data() == expected[channel].get_data(), label + " full-resolution " + str(channel))
	dock.MaterialExport.discard_pending(exported)

func verify_material_targets(dock, label: String) -> void:
	for target in dock._layer_session.paint_targets:
		if not target.binding.get("material_surface", false): continue
		var cache: Dictionary = dock._material_3d_channels[target.target_id]
		check(not cache.get("deferred", false) and not cache.get("albedo_only", false), label + " finishes full detail automatically")
		var exact: Dictionary = target.composite_channels()
		for channel in Source.CHANNELS:
			check(cache.has(channel) and cache[channel].image.get_data() == exact[channel].get_data(), label + " exact " + str(channel))
			check(cache.get(channel, {}).get("texture") is Texture2D, label + " uploaded " + str(channel))

func material_workflow() -> void:
	var hierarchy := Node3D.new()
	root.add_child(hierarchy)
	for i in 2:
		var object := MeshInstance3D.new()
		object.mesh = mesh(texture(64))
		object.mesh.surface_get_material(0).metallic = 0.7
		hierarchy.add_child(object)
	var dock := MixedDock.new()
	root.add_child(dock)
	await process_frame
	var settings := LegacyPreviewSettings.new()
	dock._material_panel.configure(settings)
	check(not settings.reads.has("material_performance_preview"), "obsolete saved mode cannot disable material detail")
	check(dock._material_panel.responsive_preview, "responsive painting remains enabled by default")
	var popup: PopupMenu = dock._material_panel.menu.get_popup()
	for i in popup.item_count:
		check(not popup.get_item_text(i).begins_with("Performance") and not popup.get_item_text(i).begins_with("Quality"), "material menu has no quality mode selector")
	dock._begin_3d_layer_session(Discovery.new().discover([hierarchy], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	dock._on_view_mode_selected(1)
	check(is_equal_approx(dock._paint_3d_material.metallic, 0.7), "original scene material retains its lighting before conversion")
	var detail := Image.create_empty(7, 5, false, Image.FORMAT_RGBA8)
	detail.fill(Color(0.7, 0.3, 1))
	var scalar := detail.duplicate()
	scalar.convert(Image.FORMAT_R8)
	dock._material_panel.library.entries[1].source = Source.create(Color(0.4, 0.7, 0.2), 0.2, 0.8, {&"normal": Source.NormalMap.prepare(detail), &"ao": scalar, &"heightmap": scalar})
	dock._material_panel._choose(1)
	dock._canvas.brush_size = 4
	var bindings: Array = dock._texture_3d_layer_coordinator.get_preview_entries()
	check(dock._on_3d_paint_uv_started(hit(dock, bindings[0], Vector2(0.2, 0.2))), "material stroke begins")
	dock._on_3d_paint_uv_dragged(hit(dock, bindings[1], Vector2(0.3, 0.3)))
	dock._sync_3d_paint_texture()
	dock._on_3d_paint_uv_finished()
	await wait_material_stroke(dock)
	await wait_refinement(dock)
	verify_material_targets(dock, "cross-object stroke")
	for target in dock._layer_session.paint_targets: export_exact(dock, target, "Painted")
	dock._undo()
	for target in dock._layer_session.paint_targets:
		check(not target.binding.get("material_surface", false), "single undo restores both objects")
	dock._redo()
	await wait_refinement(dock)
	verify_material_targets(dock, "redo")
	dock._set_material_mode(false)
	dock._canvas.brush_color = Color.RED
	check(dock._on_3d_paint_uv_started(hit(dock, bindings[1], Vector2(0.4, 0.4))), "color stroke works on material surface")
	dock._sync_3d_paint_texture()
	dock._on_3d_paint_uv_finished()
	check(not dock._material_refinement.busy(), "color painting does not restart detail work")
	verify_material_targets(dock, "color over materials")
	export_exact(dock, dock._layer_session.get_active_target(), "Mixed color/material")
	dock._set_material_mode(true)
	check(dock._on_3d_paint_uv_started(hit(dock, bindings[1], Vector2(0.5, 0.2))), "material stroke over color")
	dock._on_3d_paint_uv_finished()
	await wait_material_stroke(dock)
	await wait_refinement(dock)
	var active = dock._layer_session.get_active_target()
	var context := {"kind": "paint", "target_id": active.target_id, "node_id": active.selected_layer_id}
	dock._move_layer_context_relative(context, 1)
	await wait_refinement(dock)
	verify_material_targets(dock, "reordered layers")
	export_exact(dock, active, "Reordered")
	dock._canvas.active_tool = Canvas.ToolMode.FILL
	check(dock._prepare_material_gesture(Canvas.ToolMode.FILL), "material fill prepares")
	dock._canvas._has_selection = true
	dock._canvas._selection_rect = Rect2i(1, 1, 4, 4)
	dock._request_material_fill(Vector2i(2, 2), false, false)
	var deadline := Time.get_ticks_msec() + 5000
	while dock._material_fill_task.busy() and Time.get_ticks_msec() < deadline: await process_frame
	check(not dock._material_fill_task.busy(), "material fill completes")
	verify_material_targets(dock, "fill")
	export_exact(dock, active, "Filled")
	dock._set_material_channel(&"normal")
	check(dock._material_channel == &"normal", "detail inspection remains available")
	dock.free()
	hierarchy.free()
	await process_frame

func quality_preloads() -> void:
	var hierarchy := Node3D.new()
	root.add_child(hierarchy)
	for i in 2:
		var object := MeshInstance3D.new()
		object.mesh = mesh(texture(1024))
		hierarchy.add_child(object)
	var dock := MixedDock.new()
	root.add_child(dock)
	await process_frame
	dock._begin_3d_layer_session(Discovery.new().discover([hierarchy], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	dock._on_view_mode_selected(1)
	await wait_initial_brushes(dock)
	for preparation in [dock._material_paint_warmup, dock._material_surface_preload.standby]:
		var channels: Dictionary = preparation.prepared_result.channels
		check(Source.CHANNELS.all(func(channel): return channels.has(channel)), "preparation retains every CPU channel")
		check(channels.albedo.get("image") is Image, "preparation retains the albedo baseline for first paint")
		for channel in Source.CHANNELS:
			if channel != &"albedo": check(not channels[channel].has("texture"), "detail uploads stay deferred until needed")
	dock._material_panel._choose(1)
	check(await wait_ready(dock), "selected material readied")
	var bindings: Array = dock._texture_3d_layer_coordinator.get_preview_entries()
	dock._material_refinement.set_process(false)
	check(dock._on_3d_paint_uv_started(hit(dock, bindings[0], Vector2(0.2, 0.2))), "preloaded stroke begins")
	dock._on_3d_paint_uv_dragged(hit(dock, bindings[1], Vector2(0.3, 0.3)))
	dock._sync_3d_paint_texture()
	dock._on_3d_paint_uv_finished()
	await wait_material_stroke(dock)
	check(dock._material_refinement.busy(), "release automatically schedules material refinement")
	for target in dock._layer_session.paint_targets:
		check(target.binding.get("material_surface", false), "preloaded crossing paints both objects")
		export_exact(dock, target, "Pending refinement")
	dock._material_refinement.set_process(true)
	await wait_refinement(dock)
	verify_material_targets(dock, "preloaded crossing")
	dock.free()
	hierarchy.free()
	await process_frame
