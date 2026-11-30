extends "res://tests/test_material_first_press.gd"

class StressDock extends ResponsiveDock:
	var cancellations := 0
	var messages: Array[String] = []
	var coverage_losses: Array[String] = []
	var audit_coverage := false
	func _suspend_material_3d_stroke() -> void:
		var expected: Image
		var target
		var node_id := _material_gesture_node
		if audit_coverage and _canvas.material_coverage_mode and _canvas.is_uv_stroke_active():
			expected = _material_preview.coverage(_canvas._image)
			target = _layer_session.get_target(_material_gesture_target)
		super._suspend_material_3d_stroke()
		if expected and target.find_node(node_id).material_payload._coverage.get_data() != expected.get_data():
			coverage_losses.append("Handoff lost workspace coverage on " + target.target_id)
	func _take_material_workspace(target, node) -> Image:
		var result := super._take_material_workspace(target, node)
		if audit_coverage and _material_preview.coverage(result).get_data() != node.material_payload._coverage.get_data():
			coverage_losses.append("Preparation restored stale workspace on " + target.target_id)
		return result
	func _resolve_3d_brush_gesture(cancel: bool, refresh := true) -> bool:
		if cancel and _material_3d_active: cancellations += 1
		return super._resolve_3d_brush_gesture(cancel, refresh)
	func _set_status(message: String) -> void:
		messages.append(message)
		super._set_status(message)

func _run() -> void:
	if "--segments-only" in OS.get_cmdline_user_args():
		await long_segments()
		print("Material segments: %d assertions, %d failures" % [assertions, failures.size()])
		quit(0 if failures.is_empty() else 1)
		return
	await many_objects("", true)
	if "--display-only" in OS.get_cmdline_user_args():
		print("Material stress: %d assertions, %d failures" % [assertions, failures.size()])
		quit(0 if failures.is_empty() else 1)
		return
	await many_objects("")
	await many_objects("focus")
	await many_objects("hide")
	print("Material stress: %d assertions, %d failures" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)

func many_objects(interruption: String, paced := false) -> void:
	var hierarchy := scene_objects(1024, 7)
	for i in range(7, 33):
		var object := MeshInstance3D.new()
		object.mesh = hierarchy.get_child(i % 7).mesh
		hierarchy.add_child(object)
	var dock := StressDock.new()
	root.add_child(dock)
	await process_frame

	dock._begin_3d_layer_session(Discovery.new().discover([hierarchy], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	dock._on_view_mode_selected(1)
	dock._material_panel.library.entries[1].source = detail_source()
	dock._material_panel._choose(1)
	check(await wait_ready(dock), "stress initial object ready")
	var index_deadline := Time.get_ticks_msec() + 10000
	while not dock._paint_3d_pending_context_indexes.is_empty() and Time.get_ticks_msec() < index_deadline: await process_frame
	check(dock._paint_3d_pending_context_indexes.is_empty(), "stress geometry finishes indexing before input")
	var bindings: Array = dock._texture_3d_layer_coordinator.get_preview_entries()
	check(bindings.size() == 33 and dock._layer_session.paint_targets.size() == 7, "stress fixture has 33 objects and seven shared textures")
	dock._canvas.brush_size = 8
	check(dock._on_3d_paint_uv_started(hit(dock, bindings[0], Vector2(0.1, 0.2))), "stress stroke starts")
	dock._material_surface_preload.reset()
	if not paced: dock._material_crossing_warmup.set_process(false)
	for i in range(1, bindings.size()):
		dock._on_3d_paint_uv_dragged(hit(dock, bindings[i], Vector2(0.1 + i * 0.02, 0.2)))
		if paced:
			for frame in 4: await process_frame
	if not paced: check(not dock._material_crossing_hits.is_empty(), "stress samples wait for cold surfaces")
	dock._on_3d_paint_uv_finished()
	if interruption == "focus": dock._notification(Control.NOTIFICATION_APPLICATION_FOCUS_OUT)
	elif interruption == "hide": dock.hide()
	dock._material_crossing_warmup.set_process(true)
	var deadline := Time.get_ticks_msec() + 60000
	while dock._material_3d_active and Time.get_ticks_msec() < deadline: await process_frame
	check(not dock._material_3d_active, "stress stroke finishes replaying")
	check(dock.cancellations == 0, "released stress stroke is never cancelled (%s): %s" % [interruption, dock.messages.slice(-3)])
	check(dock._history.can_undo(), "released stress stroke commits history")
	await wait_refinement(dock)
	await process_frame
	for target in dock._layer_session.paint_targets:
		check(target.binding.get("material_surface", false), "stress target retains painted material")
		if not target.binding.get("material_surface", false): continue
		var cache: Dictionary = dock._material_3d_channels.get(target.target_id, {})
		check(not cache.get("deferred", false) and not cache.get("albedo_only", false), "stress target finishes refinement")
		var exact: Dictionary = target.composite_channels()
		for channel in Source.CHANNELS:
			check(cache.has(channel) and cache[channel].image.get_data() == exact[channel].get_data(), "stress exact final " + str(channel))
	var previews: Array = dock._paint_3d_context_meshes.duplicate()
	previews.append(dock._paint_3d_mesh)
	for preview in previews:
		var id: String = str(preview.get_meta("gddraw_target_id", ""))
		var cache: Dictionary = dock._material_3d_channels.get(id, {})
		var material: Material = preview.get_surface_override_material(0)
		check(material is StandardMaterial3D or material is ShaderMaterial, "stress displayed surface has a material")
		if not material: continue
		for channel in Source.CHANNELS:
			var parameter: String = "height_map" if channel == &"heightmap" else str(channel) + "_map"
			var texture: Texture2D = material.get_shader_parameter(parameter) if material is ShaderMaterial else material.get(str(channel) + "_texture")
			check(texture != null and texture == cache.get(channel, {}).get("texture"), "stress displayed %s uses final %s" % [str(preview.get_meta("gddraw_preview_id", "")), channel])
			if texture and cache.has(channel):
				check(texture.get_image().get_data() == cache[channel].image.get_data(), "stress GPU pixels match final " + str(channel))
	for i in bindings.size():
		var target = dock._layer_session.get_target(bindings[i].target_id)
		if not target.get_selected_layer().is_material_layer(): continue
		var coverage: Image = target.get_selected_layer().material_payload.get_coverage_copy()
		check(coverage.get_pixelv(Vector2i(Vector2(0.1 + i * 0.02, 0.2) * 1024)).r > 0, "stress retains sample " + str(i))
	if dock._history.can_undo():
		dock._undo()
		for target in dock._layer_session.paint_targets: check(not target.binding.get("material_surface", false), "one undo restores stress target")
	dock.free()
	hierarchy.free()
	await process_frame

func long_segments() -> void:
	var hierarchy := scene_objects(1024, 2)
	var duplicate := MeshInstance3D.new()
	duplicate.mesh = hierarchy.get_child(0).mesh
	hierarchy.add_child(duplicate)
	var dock := StressDock.new()
	root.add_child(dock)
	await process_frame
	dock.audit_coverage = true
	dock._begin_3d_layer_session(Discovery.new().discover([hierarchy], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	dock._on_view_mode_selected(1)
	dock._material_panel.library.entries[1].source = detail_source()
	dock._material_panel._choose(1)
	check(await wait_ready(dock), "long segment surface ready")
	var deadline := Time.get_ticks_msec() + 10000
	while not dock._paint_3d_pending_context_indexes.is_empty() and Time.get_ticks_msec() < deadline: await process_frame
	var bindings: Array = dock._texture_3d_layer_coordinator.get_preview_entries()
	dock._canvas.brush_size = 12
	check(dock._on_3d_paint_uv_started(hit(dock, bindings[0], Vector2(0.1, 0.1))), "long stroke starts")
	var order := [0, 1, 0, 2, 1, 0]
	for segment in order.size():
		for step in 12:
			var uv := Vector2(0.1 + 0.04 * step, 0.1 + segment * 0.04)
			dock._on_3d_paint_uv_dragged(hit(dock, bindings[order[segment]], uv))
			await process_frame
	dock._on_3d_paint_uv_finished()
	await wait_material_stroke(dock)
	await wait_refinement(dock)
	check(dock.coverage_losses.is_empty(), "segment coverage invariant: " + str(dock.coverage_losses))
	for target in dock._layer_session.paint_targets:
		var cache: Dictionary = dock._material_3d_channels[target.target_id]
		var exact: Dictionary = target.composite_channels()
		for channel in Source.CHANNELS:
			check(cache[channel].image.get_data() == exact[channel].get_data(), "long segments final " + str(channel))
	for segment in order.size():
		var target = dock._layer_session.get_target(bindings[order[segment]].target_id)
		var coverage: Image = target.get_selected_layer().material_payload._coverage
		for step in 12:
			var uv := Vector2(0.1 + 0.04 * step, 0.1 + segment * 0.04)
			check(coverage.get_pixelv(Vector2i(uv * 1024)).r > 0, "long segment retains " + str(segment) + ":" + str(step))
	dock.free()
	hierarchy.free()
	await process_frame
