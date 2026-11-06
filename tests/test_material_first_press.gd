extends "res://tests/test_material_refinement.gd"

func _run() -> void:
	await first_press(false)
	await first_press(true)
	await first_press(false, true)
	await repeated_detail_strokes()
	await repeated_detail_strokes(true)
	print("Material first press and detail completion: %d assertions, %d failures" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)

func scene_objects(side: int, count := 1) -> Node3D:
	var hierarchy := Node3D.new()
	root.add_child(hierarchy)
	for i in count:
		var object := MeshInstance3D.new()
		var builder := SurfaceTool.new()
		builder.create_from(mesh(texture(side)), 0)
		builder.generate_normals()
		builder.generate_tangents()
		object.mesh = builder.commit()
		hierarchy.add_child(object)
	return hierarchy

func detail_source(displaced := false):
	var normal := image_filled(Vector2i(16, 16), Color(0.7, 0.3, 0.9))
	var height := image_filled(Vector2i(16, 16), Color(0.35, 0, 0), Image.FORMAT_RF)
	for x in 16:
		normal.set_pixel(x, 4, Color(float(x) / 16, 0.5, 0.9))
		height.set_pixel(x, 4, Color(float(x) / 16, 0, 0))
	var displacement := {"enabled": true, "amount": 0.08, "midlevel": 0.5, "preserve_edges": true, "center_displacement": true} if displaced else {}
	return Source.create(Color.RED, 0.25, 0.7, {&"normal": Source.NormalMap.prepare(normal), &"heightmap": height}, 0.4, displacement)

func first_press(cancel: bool, held := false) -> void:
	var hierarchy := scene_objects(1024, 2 if held else 1)
	var dock := ResponsiveDock.new()
	root.add_child(dock)
	await process_frame
	dock._begin_3d_layer_session(Discovery.new().discover([hierarchy], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	dock._on_view_mode_selected(1)
	dock._material_panel.library.entries[1].source = detail_source()
	dock._material_panel._choose(1)
	var binding: Dictionary = dock._texture_3d_layer_coordinator.get_preview_entries()[0]
	var target = dock._layer_session.get_active_target()
	var before: PackedByteArray = target.composite().get_data()
	dock._canvas.brush_size = 8
	var accepted: bool = dock._on_3d_paint_uv_started(hit(dock, binding, Vector2(0.2, 0.2)))
	check(accepted, "first press is accepted before surface warmup completes")
	if accepted:
		check(not dock._material_crossing_hits.is_empty(), "cold first press retains its exact sample")
		check(dock._material_crossing_previews.has(target.target_id), "queued first press displays immediate albedo feedback")
		dock._on_3d_paint_uv_dragged(hit(dock, binding, Vector2(0.25, 0.2)))
		if held:
			var other: Dictionary = dock._texture_3d_layer_coordinator.get_preview_entries()[1]
			dock._on_3d_paint_uv_dragged(hit(dock, other, Vector2(0.4, 0.4)))
			var ready_deadline := Time.get_ticks_msec() + 15000
			while not dock._material_crossing_hits.is_empty() and Time.get_ticks_msec() < ready_deadline: await process_frame
			check(dock._material_crossing_hits.is_empty() and dock._material_3d_active, "held initial stroke starts and crosses objects without releasing")
			dock._on_3d_paint_uv_dragged(hit(dock, binding, Vector2(0.3, 0.2)))
		if cancel: dock._resolve_3d_brush_gesture(true)
		else: dock._on_3d_paint_uv_finished()
		var deadline := Time.get_ticks_msec() + 15000
		while dock._material_3d_active and Time.get_ticks_msec() < deadline: await process_frame
		check(not dock._material_3d_active, "pending first stroke resolves without another click")
		if cancel:
			check(target.composite().get_data() == before and not dock._history.can_undo(), "cancelled first press changes neither artwork nor history")
		else:
			check(target.binding.get("material_surface", false), "first press adopts prepared material surface")
			var coverage: Image = target.get_selected_layer().material_payload.get_coverage_copy()
			check(coverage.get_pixel(204, 204).r > 0 and coverage.get_pixel(256, 204).r > 0, "press and drag both survive asynchronous preparation")
			await wait_refinement(dock)
			verify_channels(dock, "cold first press")
			dock._undo()
			check(dock._layer_session.get_target(target.target_id).composite().get_data() == before, "one undo restores the entire queued first stroke")
	dock.free()
	hierarchy.free()
	await process_frame

func repeated_detail_strokes(displaced := false) -> void:
	var hierarchy := scene_objects(1024, 2)
	var dock := ResponsiveDock.new()
	root.add_child(dock)
	await process_frame
	dock._begin_3d_layer_session(Discovery.new().discover([hierarchy], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	dock._on_view_mode_selected(1)
	dock._material_panel.library.entries[1].source = detail_source(displaced)
	dock._material_panel._choose(1)
	check(await wait_ready(dock), "first object prepared for detail regression")
	var bindings: Array = dock._texture_3d_layer_coordinator.get_preview_entries()
	dock._canvas.brush_size = 16
	for i in 3:
		var accepted: bool = dock._on_3d_paint_uv_started(hit(dock, bindings[0], Vector2(0.2 + 0.3 * i, 0.2)))
		check(accepted, "consecutive detail stroke accepted")
		if not accepted: continue
		dock._sync_3d_paint_texture()
		if i == 1: dock._on_3d_paint_uv_dragged(hit(dock, bindings[1], Vector2(0.4, 0.4)))
		dock._on_3d_paint_uv_finished()
		var deadline := Time.get_ticks_msec() + 15000
		while dock._material_3d_active and Time.get_ticks_msec() < deadline: await process_frame
		await wait_refinement(dock)
		# Render adapters consume the complete StandardMaterial batch deferred.
		await process_frame
		for target in dock._layer_session.paint_targets:
			if not target.binding.get("material_surface", false): continue
			var cache: Dictionary = dock._material_3d_channels[target.target_id]
			check(not cache.get("deferred", false) and not cache.get("albedo_only", false), "completed refinement is full material")
			var exact: Dictionary = target.composite_channels()
			for channel in Source.CHANNELS:
				check(cache.has(channel) and cache[channel].image.get_data() == exact[channel].get_data(), "published cache matches exact " + str(channel))
			var material: StandardMaterial3D = dock._material_crossing_target_material(target.target_id)
			check(material.normal_enabled and material.normal_texture == cache.normal.texture, "published normal is bound to the displayed object")
			check(material.heightmap_enabled and material.heightmap_texture == cache.heightmap.texture, "published height is bound to the displayed object")
			if displaced:
				var previews: Array = dock._paint_3d_context_meshes.duplicate()
				if dock._paint_3d_mesh: previews.append(dock._paint_3d_mesh)
				var checked := false
				for preview in previews:
					if str(preview.get_meta("gddraw_target_id", "")) != target.target_id: continue
					checked = true
					var displayed: Material = preview.get_surface_override_material(0)
					check(displayed is ShaderMaterial, "completed displacement uses the viewport shader")
					if not displayed is ShaderMaterial: continue
					for channel in Source.CHANNELS:
						var parameter: String = "height_map" if channel == &"heightmap" else str(channel) + "_map"
						check(displayed.get_shader_parameter(parameter) == cache[channel].texture, "displayed shader receives final " + str(channel))
					check(displayed.get_shader_parameter("preserve_edges") and displayed.get_shader_parameter("center_displacement"), "refinement preserves displacement options")
				check(checked, "refined target has a displayed mesh")
	dock.free()
	hierarchy.free()
	await process_frame
