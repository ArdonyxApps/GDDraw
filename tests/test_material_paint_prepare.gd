extends "res://tests/test_mixed_paint_performance.gd"

class WarmDock extends MixedDock:
	func _needs_material_paint_preparation(_target) -> bool:
		return true

func _run() -> void:
	uniform_channel_parity()
	await overlapping_preparation()
	await exercise_preparation(64)
	if "--prepare-benchmark" in OS.get_cmdline_user_args(): await exercise_preparation(4096)
	print("Material paint preparation: %d assertions, %d failures" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)

func overlapping_preparation() -> void:
	var source := MeshInstance3D.new()
	source.mesh = mesh(texture(64))
	root.add_child(source)
	var dock := WarmDock.new()
	root.add_child(dock)
	await process_frame
	dock._begin_3d_layer_session(Discovery.new().discover([source], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	var target = dock._layer_session.get_active_target()
	var revision: int = target.get_content_revision()
	var panel = dock._material_panel
	var folder := "res://preparation_fixture"
	DirAccess.make_dir_recursive_absolute(folder)
	var path := folder.path_join("material_%d.res" % Time.get_ticks_usec())
	check(ResourceSaver.save(source.mesh.surface_get_material(0), path) == OK, "save delayed selection fixture")
	panel.library.entries.append({"name": "Delayed", "path": path})
	# Hold the independent loader at its queue boundary to test overlap without
	# making the result depend on disk/CPU timing on the test machine.
	panel.selection.set_process(false)
	panel._choose(panel.library.entries.size() - 1)
	dock._advance_material_paint_preparation()
	var warmup = dock._material_paint_warmup
	check(not warmup.surface_key.is_empty() and warmup.key.is_empty(), "surface starts before source resolves")
	var deadline := Time.get_ticks_msec() + 5000
	while warmup._surface.is_empty() and Time.get_ticks_msec() < deadline: await process_frame
	check(not warmup._surface.is_empty() and panel.selection_loading and panel.chosen.is_empty(), "surface completes while material is still loading")
	check(warmup.prepared_result.is_empty() and warmup.busy(), "surface alone never enables an unprepared brush")
	deadline = Time.get_ticks_msec() + 5000
	while warmup.prepared_result.is_empty() and Time.get_ticks_msec() < deadline: await process_frame
	check(warmup.prepared_result.get("provisional", false) and warmup.busy(), "blank brush allocation overlaps paused source loading without enabling painting")
	var empty_workspace: Image = warmup.prepared_result.get("workspace")
	check(target.get_content_revision() == revision and not target.binding.get("material_surface", false), "overlapping preparation leaves artwork untouched")
	var baseline = warmup._surface.target
	var generation: int = warmup._generation
	panel.selection.set_process(true)
	check(await wait_ready(dock), "source completion prepares the brush")
	check(not warmup.prepared_result.get("provisional", false) and not warmup.busy(), "resolved source enables provisional brush")
	check(warmup.prepared_result.workspace == empty_workspace, "source arrival reuses allocated empty brush")
	check(warmup._generation == generation and warmup._surface.target == baseline, "source completion reuses the prepared baseline")
	panel._choose(1)
	check(await wait_ready(dock), "another material becomes ready")
	check(warmup._generation == generation and warmup._surface.target == baseline, "material switches reuse the same unchanged surface")
	dock._set_material_mode(false)
	dock._advance_material_paint_preparation()
	check(warmup._surface.is_empty() and warmup.surface_key.is_empty(), "leaving material mode releases the baseline")
	dock.queue_free()
	source.queue_free()
	await process_frame


func uniform_channel_parity() -> void:
	var prepare = preload("res://addons/GDDraw/gddraw_material_paint_prepare.gd")
	var target = prepare.Target.new()
	target.size = Vector2i(19, 13)
	target.material_preview.shared_cache = false
	var group = prepare.Layer.new()
	group.kind = prepare.Layer.Kind.GROUP
	group.opacity = 0.61
	var nodes := []
	for i in range(3):
		var node = prepare.Layer.new()
		node.kind = prepare.Layer.Kind.MATERIAL
		node.opacity = [1.0, 0.37, 0.8][i]
		var mask := Image.create_empty(19, 13, false, Image.FORMAT_R8)
		mask.fill(Color([1.0, 0.43, 0.0][i], 0, 0))
		node.material_payload = prepare.Payload.create(Source.create(Color.WHITE, 0.23 * i, 0.41 * i, {}, 0.39), mask)
		nodes.append(node)
	group.children = nodes
	target.nodes = [group]
	var job = prepare.Job.new()
	for scenario in range(4):
		if scenario == 1: nodes[1].material_payload._coverage.set_pixel(3, 4, Color.WHITE)
		if scenario == 2:
			var map := Image.create_empty(19, 13, false, Image.FORMAT_R8)
			map.fill(Color(0.7, 0, 0))
			nodes[0].material_payload._source = Source.create(Color.WHITE, 0.5, 0.5, {&"roughness": map})
		if scenario == 3: group.visible = false
		for channel in Source.CHANNELS:
			if channel == &"albedo": continue
			var expected: Image = target.material_preview.composite(target, Rect2i(Vector2i.ZERO, target.size), channel)
			expected.convert(Image.FORMAT_RGBA8 if channel == &"normal" else (Image.FORMAT_RF if channel == &"heightmap" else Image.FORMAT_R8))
			var actual: Image = prepare.compose_channel(target, channel, job)
			check(actual.get_data() == expected.get_data(), "uniform/fallback channel parity %s scenario %d" % [channel, scenario])


func wait_ready(dock) -> bool:
	var deadline := Time.get_ticks_msec() + 60000
	while (dock._material_paint_warmup.prepared_result.is_empty() or dock._material_paint_warmup.prepared_result.get("provisional", false)) and Time.get_ticks_msec() < deadline:
		if not dock._material_paint_warmup.error.is_empty():
			check(false, dock._material_paint_warmup.error)
			return false
		await process_frame
	return not dock._material_paint_warmup.prepared_result.is_empty() and not dock._material_paint_warmup.prepared_result.get("provisional", false)

func exercise_preparation(side: int) -> void:
	var source := MeshInstance3D.new()
	source.mesh = mesh(texture(side))
	if side == 64:
		var material: StandardMaterial3D = source.mesh.surface_get_material(0)
		var detail := Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
		detail.fill(Color(0.7, 0.3, 1))
		material.normal_enabled = true
		material.normal_texture = ImageTexture.create_from_image(detail)
		material.albedo_color = Color(0.7, 0.8, 0.9)
	root.add_child(source)
	var shared := MeshInstance3D.new()
	shared.mesh = source.mesh
	root.add_child(shared)
	var dock := WarmDock.new()
	root.add_child(dock)
	await process_frame
	dock._begin_3d_layer_session(Discovery.new().discover([source, shared], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	dock._on_view_mode_selected(1)
	var binding: Dictionary = dock._texture_3d_layer_coordinator.get_preview_entries()[0]
	var target = dock._layer_session.get_active_target()
	var selected: String = target.selected_layer_id
	var revision: int = target.get_content_revision()
	var original: PackedByteArray = target.composite().get_data()
	dock._canvas.brush_size = 96 if side == 4096 else 4
	dock._canvas.pixel_perfect = true
	dock._canvas.brush_touch_pixels = true
	var started := Time.get_ticks_usec()
	dock._material_panel._choose(0)
	dock._material_panel._choose(1)
	check(dock._material_paint_warmup.busy(), "selection begins preparation")
	check(dock._material_paint_warmup._pending.materials.size() == 1, "shared surfaces capture their identical original material once")
	# Cold presses are retained now (covered by test_material_first_press).
	# This case measures adoption after an idle warmup, without starting input.
	check(await wait_ready(dock), "latest material becomes ready")
	print("Prepare ", side, " selection_to_ready_ms=", (Time.get_ticks_usec() - started) / 1000.0)
	check(target.get_content_revision() == revision and target.selected_layer_id == selected, "preparation does not edit target or selection")
	check(not target.binding.get("material_surface", false), "preparation does not convert live surface")
	check(target.composite().get_data() == original, "preparation preserves original pixels")
	var ready: Dictionary = dock._material_paint_warmup.prepared_result
	print("Preparation stages ", side, ": ", ready.get("timings", {}))
	check(ready.target.get_selected_layer().material_payload.get_source() == dock._material_panel.chosen.source, "latest selection wins")
	var counter := CountingPreview.new()
	dock._material_preview = counter
	dock.full_composites = 0
	started = Time.get_ticks_usec()
	check(dock._on_3d_paint_uv_started(hit(dock, binding, Vector2(0.2, 0.2))), "prepared stroke begins")
	var press_ms := (Time.get_ticks_usec() - started) / 1000.0
	dock._sync_3d_paint_texture()
	print("Prepare ", side, " press_ms=", press_ms, " press_and_sync_ms=", (Time.get_ticks_usec() - started) / 1000.0)
	check(dock.full_composites == 0, "first converted stroke reuses prepared display")
	for region in counter.scalar_regions: check(region.size != target.size, "first converted stroke updates only brush region")
	dock._on_3d_paint_uv_finished()
	if side == 4096:
		started = Time.get_ticks_usec()
		dock._material_panel._choose(0)
		check(await wait_ready(dock), "existing surface prepares next material")
		print("Prepare existing ", side, " selection_to_ready_ms=", (Time.get_ticks_usec() - started) / 1000.0)
		started = Time.get_ticks_usec()
		check(dock._on_3d_paint_uv_started(hit(dock, binding, Vector2(0.4, 0.2))), "next prepared material begins")
		dock._sync_3d_paint_texture()
		print("Prepare existing ", side, " press_and_sync_ms=", (Time.get_ticks_usec() - started) / 1000.0)
		dock._on_3d_paint_uv_finished()
	if side == 64:
		verify_channels(dock, "prepared commit")
		dock._undo()
		target = dock._layer_session.get_active_target()
		check(target.composite().get_data() == original, "undo removes conversion and stroke together")
		check(not target.binding.get("material_surface", false), "undo restores original surface type")
		dock._redo()
		verify_channels(dock, "prepared redo")
		check(await wait_ready(dock), "reprepare after undo/redo")
		var unchanged_target = dock._layer_session.get_active_target()
		var unchanged_mesh = dock._paint_3d_mesh
		dock._on_3d_paint_uv_started(hit(dock, binding, Vector2(0.2, 0.2)))
		dock._on_3d_paint_uv_finished()
		check(dock._layer_session.get_active_target() == unchanged_target and dock._paint_3d_mesh == unchanged_mesh, "prepared no-op retains live target and mesh")
		check(await wait_ready(dock), "ready after unchanged dab")
		target = dock._layer_session.get_active_target()
		var stale_key: String = dock._material_paint_warmup.key
		target.set_node_opacity(target.selected_layer_id, 0.5)
		dock._advance_material_paint_preparation()
		check(dock._material_paint_warmup.key != stale_key and dock._material_paint_warmup.prepared_result.is_empty(), "layer mutation rejects stale preparation")
		check(await wait_ready(dock), "changed target becomes ready")
		# A -> B -> A while A's worker is active must not accept A's cancelled
		# generation just because its material key matches the latest request.
		dock._material_panel._choose(0)
		while dock._material_paint_warmup._job == null: await process_frame
		dock._material_panel._choose(1)
		dock._material_panel._choose(0)
		check(await wait_ready(dock), "returning to an in-flight material starts a fresh generation")
		check(dock._material_paint_warmup.error.is_empty(), "obsolete cancellation cannot publish an error")
		dock._set_material_mode(false)
		dock._advance_material_paint_preparation()
		check(dock._material_paint_warmup.key.is_empty(), "color mode releases preparation")
	dock.queue_free()
	source.queue_free()
	shared.queue_free()
	await process_frame
