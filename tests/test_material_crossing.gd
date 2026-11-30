extends "res://tests/test_material_quality.gd"

class CrossingDock extends ResponsiveDock:
	func _advance_material_standby_preparation() -> void: pass
	func _advance_material_paint_preparation() -> void:
		if _material_mode: super._advance_material_paint_preparation()

func _run() -> void:
	coverage_tiles()
	await constrained_crossing(4096 if "--cross-4k" in OS.get_cmdline_user_args() else (2048 if "--cross-benchmark" in OS.get_cmdline_user_args() else 1024))
	print("Material crossing: %d assertions, %d failures" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)

func coverage_tiles() -> void:
	var mask := Image.create_empty(513, 517, false, Image.FORMAT_R8)
	var original = Payload.create(Source.create(), mask)
	var edited = original
	for area in [Rect2i(255, 255, 3, 3), Rect2i(512, 512, 1, 5), Rect2i(5, 3, 4, 6)]:
		var patch := Image.create_empty(area.size.x, area.size.y, false, Image.FORMAT_R8)
		patch.fill(Color(0.3, 0, 0))
		edited = edited.with_coverage_patch(patch, area.position)
		mask.blit_rect(patch, Rect2i(Vector2i.ZERO, area.size), area.position)
		var fresh = Payload.create(Source.create(), mask)
		check(edited.get_fingerprint() == fresh.get_fingerprint(), "incremental hash equals complete rebuild across tile boundaries")
		check(edited.create_workspace().get_data() == MaterialPreview.workspace(mask).get_data(), "sparse workspace equals existing coverage conversion")
		check(Payload.from_state(edited.capture_state()).get_fingerprint() == edited.get_fingerprint(), "saved/restored coverage retains its fingerprint")
	check(original.get_coverage_copy().get_data().count(0) == 513 * 517, "patch leaves original coverage immutable")
	var clear := Image.create_empty(513, 517, false, Image.FORMAT_R8)
	check(edited.with_coverage_patch(clear, Vector2i.ZERO).get_fingerprint() == original.get_fingerprint(), "erasing to the original pixels restores the exact fingerprint")
	check(edited.copy().get_fingerprint() == edited.get_fingerprint(), "copies preserve tile hashes")
	var migrated = edited.copy()
	migrated._coverage_tiles.clear()
	migrated._coverage_tile_kinds.clear()
	migrated._coverage_fingerprint = "legacy"
	check(migrated.create_workspace().get_data() == MaterialPreview.workspace(mask).get_data(), "script-reloaded payloads rebuild their index without dropping painted coverage")
	check(migrated.get_fingerprint() == edited.get_fingerprint(), "migrated payload retains the content fingerprint")
	var before: String = edited.get_fingerprint()
	var untouched = edited.copy()
	mask.fill(Color.WHITE)
	check(edited.replace_coverage(mask), "replace full coverage")
	check(untouched.get_fingerprint() == before, "replacing coverage never mutates a copied tile index")
	check(edited.create_workspace().get_data() == MaterialPreview.workspace(mask).get_data(), "opaque workspace matches original conversion")
	for value in [0, 255]:
		mask.fill(Color(value / 255.0, 0, 0))
		var uniform = Payload.create_uniform(Source.create(), mask.get_size(), value)
		check(uniform.get_fingerprint() == Payload.create(Source.create(), mask).get_fingerprint(), "known uniform coverage hashes match decoded coverage including partial edge tiles")
		check(uniform.create_workspace().get_data() == MaterialPreview.workspace(mask).get_data(), "known uniform coverage creates the same workspace")
		uniform.uv_scale.x = 1000001.0
		check(uniform.validated_copy() == null, "copy fast path still rejects invalid placement")

func constrained_crossing(side: int) -> void:
	var hierarchy := Node3D.new()
	root.add_child(hierarchy)
	for i in 3:
		var object := MeshInstance3D.new()
		object.mesh = mesh(texture(side))
		object.mesh.surface_get_material(0).metallic = 0.35
		hierarchy.add_child(object)
	var dock := CrossingDock.new()
	root.add_child(dock)
	await process_frame
	dock._material_surface_preload.budget = 3 * side * side * 4
	dock._begin_3d_layer_session(Discovery.new().discover([hierarchy], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	dock._on_view_mode_selected(1)
	await wait_preloads(dock)
	var cache = dock._material_surface_preload
	check(cache.cache.size() == 3, "all three conversions survive a budget that cannot hold one full prepared surface")
	check(cache.bytes <= cache.budget, "source conversion retention obeys the existing byte limit")
	for entry in cache.cache.values():
		check(entry.surface.get("conversion_only", false), "memory pressure releases disposable preview and brush buffers")
	var bindings: Array = dock._texture_3d_layer_coordinator.get_preview_entries()
	dock._material_panel._choose(1)
	check(await wait_ready(dock), "trimmed source rebuilds active brush asynchronously")
	check(dock._material_paint_warmup.last_timings.readback_ms == 0, "trimmed source avoids another GPU readback")
	dock._canvas.brush_size = 4
	check(dock._on_3d_paint_uv_started(hit(dock, bindings[0], Vector2(0.2, 0.2))), "start one continuous gesture")
	var target = dock._layer_session.get_target(bindings[2].target_id)
	var key: String = dock._material_surface_preparation_key(target)
	var saved_source = cache.cache[key].surface.conversion.source
	dock.measure_release = true
	var started := Time.get_ticks_usec()
	dock._on_3d_paint_uv_dragged(hit(dock, bindings[2], Vector2(0.3, 0.3)))
	dock._sync_3d_paint_texture()
	print("Retained conversion crossing %dpx: %.3f ms; %s" % [side, (Time.get_ticks_usec() - started) / 1000.0, dock.release_times])
	dock.measure_release = false
	dock._on_3d_paint_uv_finished()
	var deadline := Time.get_ticks_msec() + 60000
	while dock._material_3d_active and Time.get_ticks_msec() < deadline: await process_frame
	check(not dock._material_3d_active, "asynchronous crossing completes the whole gesture")
	check(target.binding.get("material_surface", false), "crossing adopts a conversion without rebuilding source maps")
	check(target.nodes.back().material_payload.get_source() == saved_source, "original source ownership transfers without decoding or copying maps")
	check(dock._history.can_undo(), "crossing commits a single completed gesture")
	var rendered: Image = dock._material_3d_channels[target.target_id].albedo.image
	check(rendered.get_data() == target.composite().get_data(), "sharing the opaque color baseline preserves exact albedo")
	for index in [0, 2]:
		var painted = dock._layer_session.get_target(bindings[index].target_id)
		check(painted.get_selected_layer().material_payload.get_coverage_copy().get_data().count(0) < side * side, "marks survive on both sides of the crossing")
	var untouched = dock._layer_session.get_target(bindings[1].target_id)
	check(not untouched.binding.get("material_surface", false), "preparing other objects does not modify artwork")
	await wait_refinement(dock)
	verify_material_targets(dock, "constrained crossing")
	dock._undo()
	for restored in dock._layer_session.paint_targets:
		check(not restored.binding.get("material_surface", false), "one undo restores the entire cross-object gesture")
	dock._redo()
	check(dock._layer_session.get_target(bindings[2].target_id).composite().get_data() == rendered.get_data(), "redo preserves cross-object albedo")
	dock.free()
	hierarchy.free()
	await process_frame
