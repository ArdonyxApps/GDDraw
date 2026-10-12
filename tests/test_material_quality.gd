extends "res://tests/test_material_responsive.gd"

func _run() -> void:
	await quality_modes(64)
	await quality_preloads()
	print("Painting quality: %d assertions, %d failures" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)

func only_albedo(channels: Dictionary) -> bool:
	return channels.has(&"albedo") and not Source.CHANNELS.any(func(channel): return channel != &"albedo" and channels.has(channel))

func export_exact(dock, target, label: String) -> void:
	var exported: Dictionary = dock.MaterialExport.write_textures(target, "res://quality_export_%d/material.tres" % Time.get_ticks_usec(), [], true, dock._material_3d_channels.get(target.target_id, {}))
	check(exported.status == "ok", label + " export succeeds")
	var expected: Dictionary = target.composite_channels()
	for channel in Source.CHANNELS:
		check(exported.images[channel].get_size() == target.size and exported.images[channel].get_data() == expected[channel].get_data(), label + " full-resolution " + str(channel))
	dock.MaterialExport.discard_pending(exported)

func quality_modes(side: int) -> void:
	var hierarchy := Node3D.new()
	root.add_child(hierarchy)
	for i in 2:
		var object := MeshInstance3D.new()
		object.mesh = mesh(texture(side))
		object.mesh.surface_get_material(0).metallic = 0.7
		hierarchy.add_child(object)
	var dock := MixedDock.new()
	root.add_child(dock)
	await process_frame
	dock._material_panel.set_performance_preview(true)
	dock._begin_3d_layer_session(Discovery.new().discover([hierarchy], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	dock._on_view_mode_selected(1)
	check(dock._paint_3d_material.metallic == 0.0, "Performance uses basic lighting before conversion")
	dock._material_panel.set_performance_preview(false)
	check(is_equal_approx(dock._paint_3d_material.metallic, 0.7), "Quality restores original material before conversion")
	dock._material_panel.set_performance_preview(true)
	var detail := Image.create_empty(7, 5, false, Image.FORMAT_RGBA8)
	detail.fill(Color(0.7, 0.3, 1))
	var scalar := detail.duplicate()
	scalar.convert(Image.FORMAT_R8)
	dock._material_panel.library.entries[1].source = Source.create(Color(0.4, 0.7, 0.2), 0.2, 0.8, {&"normal": Source.NormalMap.prepare(detail), &"ao": scalar, &"heightmap": scalar})
	dock._material_panel._choose(1)
	dock._canvas.brush_size = 4
	var bindings: Array = dock._texture_3d_layer_coordinator.get_preview_entries()
	var counter := CountingPreview.new()
	dock._material_preview = counter
	check(dock._on_3d_paint_uv_started(hit(dock, bindings[0], Vector2(0.2, 0.2))), "Performance stroke begins")
	dock._on_3d_paint_uv_dragged(hit(dock, bindings[1], Vector2(0.3, 0.3)))
	dock._sync_3d_paint_texture()
	dock._on_3d_paint_uv_finished()
	check(counter.scalar_regions.is_empty(), "Performance never composites detail channels during stroke/release")
	check(not dock._material_refinement.busy(), "Performance release queues no detail work")
	for target in dock._layer_session.paint_targets:
		check(only_albedo(dock._material_3d_channels[target.target_id]), "each object retains only albedo")
		export_exact(dock, target, "Performance")
	var perf_bytes: int = dock._material_preview_buffer_bytes()
	dock._undo()
	for target in dock._layer_session.paint_targets:
		check(not target.binding.get("material_surface", false), "single undo restores both objects")
	dock._redo()
	for target in dock._layer_session.paint_targets:
		check(target.binding.get("material_surface", false), "redo restores both material surfaces")
		check(only_albedo(dock._material_surface_channels(target)), "redo retains albedo-only buffers")
	dock._material_refinement.set_process(false)
	dock._material_panel.set_performance_preview(false)
	check(dock._material_refinement.busy(), "Quality queues background rebuild")
	check(dock._material_preview_buffer_bytes() == perf_bytes, "Quality switch does not allocate detail buffers synchronously")
	for target in dock._layer_session.paint_targets: export_exact(dock, target, "Pending Quality")
	dock._material_refinement.set_process(true)
	await wait_refinement(dock)
	var quality_bytes: int = dock._material_preview_buffer_bytes()
	check(quality_bytes > perf_bytes * 3, "Performance removes the five full-size preview buffers")
	verify_channels(dock, "Quality rebuild")
	dock._set_material_mode(false)
	dock._material_panel.set_performance_preview(true)
	dock._canvas.brush_color = Color.RED
	check(dock._on_3d_paint_uv_started(hit(dock, bindings[1], Vector2(0.4, 0.4))), "color stroke works in Performance")
	dock._sync_3d_paint_texture()
	dock._on_3d_paint_uv_finished()
	check(not dock._material_refinement.busy(), "color painting does not restart detail work")
	var active = dock._layer_session.get_active_target()
	export_exact(dock, active, "Mixed color/material")
	dock._set_material_mode(true)
	check(dock._on_3d_paint_uv_started(hit(dock, bindings[1], Vector2(0.5, 0.5))), "stroke before hot switch")
	dock._material_panel.set_performance_preview(false)
	check(not dock._material_3d_active, "hot switch finishes the active stroke")
	var deadline := Time.get_ticks_msec() + 5000
	while dock._material_refinement._job == null and Time.get_ticks_msec() < deadline: await process_frame
	dock._material_panel.set_performance_preview(true)
	for frame in 20: await process_frame
	check(not dock._material_refinement.busy(), "switch to Performance cancels running detail work")
	check(only_albedo(dock._material_3d_channels[active.target_id]), "stale quality result cannot repopulate detail maps")
	check(dock._material_preview_buffer_bytes() == perf_bytes, "switch back releases detail composites")
	export_exact(dock, active, "After cancellation")
	# Reorder and undo keep the albedo composite current without detail work.
	var context := {"kind": "paint", "target_id": active.target_id, "node_id": active.selected_layer_id}
	dock._move_layer_context_relative(context, 1)
	check(not dock._material_refinement.busy(), "Performance reorder skips detail rebuild")
	check(dock._material_3d_channels[active.target_id].albedo.image.get_data() == active.composite().get_data(), "Performance reorder shows exact albedo")
	export_exact(dock, active, "Reordered")
	# A mode request during fill waits for the fill's existing-mode result.
	dock._canvas.active_tool = Canvas.ToolMode.FILL
	check(dock._prepare_material_gesture(Canvas.ToolMode.FILL), "Performance fill prepares")
	dock._canvas._has_selection = true
	dock._canvas._selection_rect = Rect2i(1, 1, 4, 4)
	dock._request_material_fill(Vector2i(2, 2), false, false)
	dock._material_panel.set_performance_preview(false)
	check(dock._material_performance_preview, "mode switch waits for in-flight fill")
	deadline = Time.get_ticks_msec() + 5000
	while dock._material_fill_task.busy() and Time.get_ticks_msec() < deadline: await process_frame
	check(not dock._material_fill_task.busy(), "Performance fill completes")
	dock._apply_material_preview_quality()
	await wait_refinement(dock)
	verify_channels(dock, "fill and delayed Quality switch")
	export_exact(dock, dock._layer_session.get_active_target(), "Filled")
	dock._material_panel.set_performance_preview(true)
	dock._set_material_channel(&"normal")
	check(not dock._material_performance_preview, "inspecting a detail channel enables Quality")
	await wait_refinement(dock)
	print("Preview CPU buffers: Performance=", perf_bytes, " Quality=", quality_bytes)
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
	dock._material_panel.set_performance_preview(true)
	dock._begin_3d_layer_session(Discovery.new().discover([hierarchy], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	dock._on_view_mode_selected(1)
	await wait_initial_brushes(dock)
	check(only_albedo(dock._material_paint_warmup.prepared_result.channels), "active warmup prepares only albedo")
	check(only_albedo(dock._material_surface_preload.standby.prepared_result.channels), "standby prepares only albedo")
	dock._material_panel._choose(1)
	check(await wait_ready(dock), "selected material readied in Performance")
	var bindings: Array = dock._texture_3d_layer_coordinator.get_preview_entries()
	check(dock._on_3d_paint_uv_started(hit(dock, bindings[0], Vector2(0.2, 0.2))), "preloaded Performance stroke begins")
	var start := Time.get_ticks_usec()
	dock._on_3d_paint_uv_dragged(hit(dock, bindings[1], Vector2(0.3, 0.3)))
	print("Performance first crossing 1K ms=", (Time.get_ticks_usec() - start) / 1000.0)
	dock._sync_3d_paint_texture()
	dock._on_3d_paint_uv_finished()
	for target in dock._layer_session.paint_targets:
		check(target.binding.get("material_surface", false), "preloaded crossing paints both objects")
		check(only_albedo(dock._material_3d_channels[target.target_id]), "crossing uploads no detail maps")
	dock.free()
	hierarchy.free()
	await process_frame
