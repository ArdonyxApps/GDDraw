extends "res://tests/test_material_refinement_queue.gd"

func _run() -> void:
	pinned_snapshot()
	reader_guards()
	await background_object()
	print("Material compute scheduling: %d assertions, %d failures" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)

func pinned_snapshot() -> void:
	var target = base_target(Vector2i(8, 8))
	var source = ticket()
	target.replace_material_source(target.selected_layer_id, source)
	var expected := detail_baseline(target)
	var frozen = Prepare.snapshot(target, true)
	check(frozen.get_selected_layer().image == null, "detail snapshot retains no raster pixel buffers")
	check(frozen.get_selected_layer().material_payload._coverage == target.get_selected_layer().material_payload._coverage, "read-only snapshot retains published mask without a pixel copy")
	check(frozen.get_selected_layer().material_payload._source == source.current, "detail snapshot pins source instead of mutable ticket")
	source.finish(Source.create(Color.BLUE, 0.2, 0.7))
	var workspace: Image = target.get_selected_layer().material_payload.create_workspace()
	workspace.fill(Color.TRANSPARENT)
	target.paint_material_coverage(target.selected_layer_id, workspace, Rect2i(Vector2i.ZERO, target.size))
	for channel in expected:
		var image := Prepare.compose_channel(frozen, channel, Prepare.Job.new())
		check(image.get_data() == expected[channel].get_data(), "source publication and coverage replacement preserve snapshot " + str(channel))
	check(target.get_selected_layer().material_payload._source == source, "artwork keeps its ticket for subsequent resolution/history")

func reader_guards() -> void:
	var dock := ResponsiveDock.new()
	dock._material_refinement = Refinement.new()
	dock._material_refinement._job = FailedJob.new()
	check(not dock._can_publish_material_details(), "unconsumed job with mutable tickets still blocks source publication")
	dock._material_refinement.reads_source_tickets = false
	check(dock._can_publish_material_details(), "pinned refinement no longer blocks unrelated source publication")
	dock._material_refinement.free()
	dock._material_refinement = null
	dock.free()

func background_object() -> void:
	var hierarchy := Node3D.new()
	root.add_child(hierarchy)
	for i in 2:
		var object := MeshInstance3D.new()
		object.mesh = mesh(texture(64))
		hierarchy.add_child(object)
	var dock := ResponsiveDock.new()
	root.add_child(dock)
	await process_frame
	dock._begin_3d_layer_session(Discovery.new().discover([hierarchy], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	dock._on_view_mode_selected(1)
	dock._material_panel._choose(0)
	dock._canvas.brush_size = 4
	var bindings: Array = dock._texture_3d_layer_coordinator.get_preview_entries()
	check(dock._on_3d_paint_uv_started(hit(dock, bindings[0], Vector2(0.2, 0.2))), "start first object")
	dock._sync_3d_paint_texture()
	dock._on_3d_paint_uv_finished()
	var first_id: String = dock._layer_session.active_target_id
	check(dock._on_3d_paint_uv_started(hit(dock, bindings[1], Vector2(0.4, 0.4))), "start second object before detail finishes")
	check(not dock._can_compute_material_refinement(dock._material_gesture_target), "actively painted target cannot start another detail snapshot")
	var worker = dock._material_refinement
	var deadline := Time.get_ticks_msec() + 5000
	while worker._job == null and Time.get_ticks_msec() < deadline: await process_frame
	check(worker._job != null and worker._active.get("id", "") == first_id, "first object's CPU bake starts while drawing second object")
	while worker._job != null and Time.get_ticks_msec() < deadline: await process_frame
	check(worker._active.get("id", "") == first_id and dock._material_3d_channels[first_id].get("deferred", false), "completed computation waits for safe GPU publication")
	dock._sync_3d_paint_texture()
	dock._on_3d_paint_uv_finished()
	await wait_refinement(dock)
	for target in dock._layer_session.paint_targets:
		var expected: Dictionary = target.composite_channels()
		for channel in Source.CHANNELS:
			check(dock._material_3d_channels[target.target_id][channel].image.get_data() == expected[channel].get_data(), "background compute publishes exact " + str(channel))
	dock.free()
	hierarchy.free()
	await process_frame
