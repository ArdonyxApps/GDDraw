extends "res://tests/test_material_responsive.gd"

class ReorderDock extends MixedDock:
	var destination := {}
	var stages := {}
	func _get_layer_drop_destination(_position: Vector2, _data: Variant) -> Dictionary:
		return destination
	func _refresh_layer_composite() -> void:
		var started := Time.get_ticks_usec()
		super._refresh_layer_composite()
		stages["composite_ms"] = (Time.get_ticks_usec() - started) / 1000.0
	func _refresh_reordered_layer_composite(target) -> void:
		var started := Time.get_ticks_usec()
		super._refresh_reordered_layer_composite(target)
		stages["reorder_preview_ms"] = (Time.get_ticks_usec() - started) / 1000.0
	func _refresh_layers_tree(selection: Dictionary = {}) -> void:
		var started := Time.get_ticks_usec()
		super._refresh_layers_tree(selection)
		stages["tree_ms"] = (Time.get_ticks_usec() - started) / 1000.0

func _run() -> void:
	await reorder(2048 if "--reorder-benchmark" in OS.get_cmdline_user_args() else 1024)
	print("Material reorder: %d assertions, %d failures" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)

func reorder(side: int) -> void:
	var object := MeshInstance3D.new()
	object.mesh = mesh(texture(side))
	root.add_child(object)
	var dock := ReorderDock.new()
	root.add_child(dock)
	await process_frame
	dock._begin_3d_layer_session(Discovery.new().discover([object], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	dock._on_view_mode_selected(1)
	# These tests exercise the layer operations, independently of brush warmup.
	dock._material_surface_preload.reset()
	var target = dock._layer_session.get_active_target()
	var surface: Dictionary = dock.Material3DSupport.inspect_members(dock._texture_3d_layer_coordinator.target_members[target.target_id])
	check(dock.Material3DSupport.convert(target, surface), "material surface initialized")
	var mask := Image.create_empty(side, side, false, Image.FORMAT_R8)
	mask.fill(Color.WHITE)
	var red: String = target.add_material_layer(Payload.create(Source.create(Color.RED, 0.2, 0.8), mask))
	var blue: String = target.add_material_layer(Payload.create(Source.create(Color.BLUE, 0.8, 0.2), mask))
	dock._sync_canvas_to_active_layer()
	dock._history.clear()
	var counter := CountingPreview.new()
	dock._material_preview = counter
	dock._material_refinement.set_process(false)
	var context := {"kind": "paint", "target_id": target.target_id, "node_id": blue}
	var started := Time.get_ticks_usec()
	dock._move_layer_context_relative(context, 1)
	print("Reorder %dpx move down %.3f ms; %s; synchronous detail composites=%d" % [side, (Time.get_ticks_usec() - started) / 1000.0, dock.stages, counter.scalar_regions.size()])
	check(target.nodes[0].id == red, "move down changes stack order")
	check(dock._canvas.get_display_image_reference().get_pixel(0, 0) == Color.RED, "move down immediately updates albedo")
	if "--baseline" not in OS.get_cmdline_user_args():
		check(counter.scalar_regions.is_empty(), "move down defers detail composition")
		check(dock._material_refinement.busy(), "move down schedules refinement")
	# A second move supersedes the first pending preview before it can publish.
	dock._move_layer_context_relative(context, -1)
	check(target.nodes[0].id == blue, "move up restores stack order")
	check(dock._canvas.get_display_image_reference().get_pixel(0, 0) == Color.BLUE, "rapid move up updates albedo")
	dock._material_refinement.set_process(true)
	await wait_refinement(dock)
	await check_channels(dock, "rapid move")
	dock._undo()
	await wait_refinement(dock)
	check(dock._layer_session.get_active_target().nodes[0].id == red, "undo restores earlier order")
	await check_channels(dock, "undo")
	dock._redo()
	await wait_refinement(dock)
	target = dock._layer_session.get_active_target()
	check(target.nodes[0].id == blue, "redo restores later order")
	await check_channels(dock, "redo")
	dock.destination = {"target": target, "parent_group_id": "", "index": 2}
	dock._drop_layer_tree_data(Vector2.ZERO, {"gddraw_layer_node": {"target_id": target.target_id, "node_id": blue, "node_ids": [blue]}})
	check(target.nodes[0].id == red, "drag drop changes order")
	await wait_refinement(dock)
	await check_channels(dock, "drag")
	dock._undo()
	await wait_refinement(dock)
	check(dock._layer_session.get_active_target().nodes[0].id == blue, "drag undo restores order")
	await check_channels(dock, "drag undo")
	# Moving across group boundaries changes effective opacity as well as order.
	target = dock._layer_session.get_active_target()
	var group: String = target.add_group("Half strength", "", 0)
	target.set_node_opacity(group, 0.5)
	dock._move_layer_context_with_method(context, "move_node_into_neighbor_group", "Grouped")
	check(target.get_node_location(blue).parent_group_id == group, "context move enters group")
	await wait_refinement(dock)
	await check_channels(dock, "move into group")
	dock._move_layer_context_with_method(context, "move_node_out_of_group", "Ungrouped")
	check(target.get_node_location(blue).parent_group_id == "", "context move leaves group")
	await wait_refinement(dock)
	await check_channels(dock, "move out of group")
	# Legacy single-row drops and multi-row drops share the same preview path.
	dock.destination = {"target": target, "parent_group_id": group, "index": 0}
	dock._drop_layer_tree_data(Vector2.ZERO, {"gddraw_layer_node": context})
	check(target.get_node_location(blue).parent_group_id == group, "single-row drag enters group")
	await wait_refinement(dock)
	await check_channels(dock, "single-row drag")
	dock.destination = {"target": target, "parent_group_id": "", "index": 0}
	dock._drop_layer_tree_data(Vector2.ZERO, {"gddraw_layer_node": {"target_id": target.target_id, "node_id": blue, "node_ids": [blue, red]}})
	check(target.nodes[0].id == blue and target.nodes[1].id == red, "multi-row drag keeps relative order")
	await wait_refinement(dock)
	await check_channels(dock, "multi-row drag")
	var count: int = dock._history._undo_stack.size()
	dock._move_layer_context_relative(context, -1)
	check(dock._history._undo_stack.size() == count, "invalid move adds no history")
	target.set_node_locked(blue, true)
	dock._move_layer_context_relative(context, 1)
	check(dock._history._undo_stack.size() == count, "locked layer adds no history")
	target.set_node_locked(blue, false)
	# Users opting out retain the synchronous exact-preview path.
	dock._material_panel.responsive_preview = false
	counter.scalar_regions.clear()
	dock._move_layer_context_relative(context, 1)
	check(not counter.scalar_regions.is_empty(), "responsive opt-out refreshes detail synchronously")
	await check_channels(dock, "synchronous fallback")
	dock._material_panel.responsive_preview = true
	dock._material_3d_channels[target.target_id].erase(&"normal")
	dock._move_layer_context_relative(context, -1)
	await check_channels(dock, "missing-cache fallback")
	# Actual GUI dragging delays worker publications and surface uploads.
	dock._layers_tree.force_drag({"gddraw_layer_node": context}, Label.new())
	check(root.gui_is_dragging() and not dock._can_publish_material_refinement(), "GUI drag pauses preview publication")
	var cancel := InputEventMouseButton.new()
	cancel.button_index = MOUSE_BUTTON_LEFT
	cancel.position = Vector2.ONE
	cancel.global_position = cancel.position
	cancel.pressed = false
	root.push_input(cancel)
	for frame in 3: await process_frame
	check(not root.gui_is_dragging() and dock._can_publish_material_refinement(), "ending GUI drag resumes preview publication")
	dock.free()
	object.free()
	await process_frame

func check_channels(dock, label: String) -> void:
	var target = dock._layer_session.get_active_target()
	var channels: Dictionary = dock._material_3d_channels[target.target_id]
	var expected: Dictionary = target.composite_channels()
	for channel in Source.CHANNELS:
		check(channels[channel].image.get_data() == expected[channel].get_data(), label + " exact " + str(channel))
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		check(dock._paint_3d_material.albedo_texture.get_image().get_data() == expected.albedo.get_data(), label + " rendered albedo")
