extends "res://tests/test_material_paint_prepare.gd"

class CacheDock extends MixedDock:
	func _advance_material_standby_preparation() -> void: pass
	func _advance_material_paint_preparation() -> void:
		if _material_mode: super._advance_material_paint_preparation()

class ResponsiveDock extends MixedDock:
	var measure_release := false
	var release_times := {}
	func _take_material_paint_preparation(target) -> Dictionary:
		var started := Time.get_ticks_usec()
		var result := super._take_material_paint_preparation(target)
		timed("cross_prepare", started)
		return result
	func timed(label: String, started: int) -> void:
		if measure_release: release_times[label] = release_times.get(label, 0.0) + (Time.get_ticks_usec() - started) / 1000.0
	func _suspend_material_3d_stroke() -> void:
		var started := Time.get_ticks_usec()
		super._suspend_material_3d_stroke()
		timed("coverage_commit", started)
	func _sync_canvas_to_active_layer(preserve := false, fast := false, material_context: Dictionary = {}) -> bool:
		var started := Time.get_ticks_usec()
		var result := super._sync_canvas_to_active_layer(preserve, fast, material_context)
		timed("canvas_sync", started)
		return result
	func _refresh_material_3d_previews() -> void:
		var started := Time.get_ticks_usec()
		super._refresh_material_3d_previews()
		timed("preview_sync", started)
	func _refresh_layers_tree(selection: Dictionary = {}) -> void:
		var started := Time.get_ticks_usec()
		super._refresh_layers_tree(selection)
		timed("layer_tree", started)
	func _set_active_3d_binding(key: String, synchronize: bool) -> void:
		var started := Time.get_ticks_usec()
		super._set_active_3d_binding(key, synchronize)
		timed("binding", started)
	func _push_layer_session_state_undo(state: Dictionary) -> bool:
		var started := Time.get_ticks_usec()
		var result := super._push_layer_session_state_undo(state)
		timed("history", started)
		return result
	func _responsive_material_preview(target) -> bool:
		return _material_panel.responsive_preview and _layer_session.session_kind == "3d" and _material_channel == &"albedo" and target != null

func _run() -> void:
	if "--cross-benchmark" in OS.get_cmdline_user_args():
		await cross_compact_object(4096 if "--cross-4k" in OS.get_cmdline_user_args() else 2048)
		print("Cross preload: %d assertions, %d failures" % [assertions, failures.size()])
		quit(0 if failures.is_empty() else 1)
		return
	icon_reuse()
	layer_thumbnails()
	empty_brush_parity()
	compact_synchronous_fallback()
	await preload_objects()
	await cross_preloaded_objects()
	await cross_compact_object(1024)
	await responsive_strokes(64)
	if "--responsive-benchmark" in OS.get_cmdline_user_args():
		await responsive_strokes(4096, false)
		await responsive_strokes(4096, true)
	print("Responsive materials: %d assertions, %d failures" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)

func icon_reuse() -> void:
	var dock := MixedDock.new()
	var image := Image.create_empty(32, 32, false, Image.FORMAT_RGBA8)
	image.fill(Color.RED)
	var original := ImageTexture.create_from_image(image)
	var scaled: Texture2D = dock._scale_layer_ui_icon(original, 10)
	check(scaled == dock._scale_layer_ui_icon(original, 10), "tree icon scaling reuses texture without another readback")
	check(scaled.get_meta("gddraw_icon_image").get_pixel(0, 0) == Color.RED, "thumbnail marker retains tiny CPU pixels")
	image.fill(Color.BLUE)
	original.set_image(image)
	check(dock._scale_layer_ui_icon(original, 10) != scaled, "changed icon invalidates resized cache")
	dock.free()

func layer_thumbnails() -> void:
	var dock := MixedDock.new()
	var target := GDDrawPaintTarget.new()
	target.initialize(Vector2i(1024, 1024))
	var mask := Image.create_empty(1024, 1024, false, Image.FORMAT_R8)
	var group: String = target.add_group("Materials")
	var id: String = target.add_material_layer(Payload.create(Source.create(Color.RED), mask), group)
	var node = target.find_node(id)
	var empty: Texture2D = dock._get_layer_thumbnail_texture(target, node)
	var workspace := Image.create_empty(1024, 1024, false, Image.FORMAT_RGBA8)
	# Separated UV islands lie between the old 20x20 point samples.
	for area in [Rect2i(10, 430, 5, 5), Rect2i(430, 10, 5, 5), Rect2i(990, 990, 5, 5)]:
		workspace.fill_rect(area, Color.WHITE)
	check(target.paint_material_coverage(id, workspace, Rect2i(Vector2i.ZERO, target.size)), "commit sparse material coverage")
	var preview: Image = target.render_node_thumbnail(id, 20)
	check(not preview.is_invisible(), "separate small UV islands stay visible in a material thumbnail")
	check(preview.detect_alpha() == Image.ALPHA_NONE, "sparse material thumbnail focuses on painted texels instead of the entire atlas")
	var islands: Image = target.render_node_thumbnail(group, 20)
	check(islands.get_pixel(0, 8) == Color.RED, "group thumbnail preserves narrow left UV island")
	check(islands.get_pixel(8, 0) == Color.RED, "group thumbnail preserves narrow top UV island")
	check(islands.get_pixel(19, 19) == Color.RED, "group thumbnail includes the last source texel region")
	var painted: Texture2D = dock._get_layer_thumbnail_texture(target, node)
	check(painted != empty, "coverage commit replaces the initially empty cached thumbnail")
	check(painted == dock._get_layer_thumbnail_texture(target, node), "unchanged thumbnail stays cached")
	var box: Texture2D = dock._get_layer_tree_icon("box_0.svg", 10)
	check(painted.get_image().get_region(Rect2i(0, 7, 10, 10)).get_data() == box.get_meta("gddraw_icon_image").get_data(), "material layer marker uses the panel's box icon")
	check(not target.render_node_thumbnail(group, 20).is_invisible(), "group thumbnail retains sparse material children")
	node.visible = false
	check(target.render_node_thumbnail(id, 20).get_data() == preview.get_data(), "hidden material remains identifiable")
	check(target.render_node_thumbnail(group, 20).is_invisible(), "group thumbnail excludes hidden children")
	node.visible = true
	node.opacity = 0.5
	check(absf(target.render_node_thumbnail(id, 20).get_pixel(0, 8).a - 0.5) < 0.01, "thumbnail respects layer opacity")
	node.opacity = 1.0
	var before: Dictionary = target.capture_state()
	workspace.fill(Color(0, 0, 0, 0))
	check(target.paint_material_coverage(id, workspace, Rect2i(Vector2i.ZERO, target.size)), "erase material coverage")
	check(target.render_node_thumbnail(id, 20).is_invisible(), "erased material thumbnail is truly empty")
	check(dock._get_layer_thumbnail_texture(target, node) != painted, "erase refreshes cached thumbnail")
	target.restore_state(before)
	check(target.render_node_thumbnail(id, 20).get_data() == preview.get_data(), "history restore recovers material thumbnail")
	# A compact tail patch and separated body patches should both be legible.
	workspace.fill_rect(Rect2i(300, 300, 5, 5), Color.WHITE)
	target.paint_material_coverage(id, workspace, Rect2i(Vector2i.ZERO, target.size))
	check(target.render_node_thumbnail(id, 20).get_data() == preview.get_data(), "compact and scattered material patches have consistent framing")
	# A filled layer must retain the whole image, including its transparent hole.
	workspace.fill(Color.WHITE)
	workspace.fill_rect(Rect2i(400, 400, 200, 200), Color(0, 0, 0, 0))
	target.paint_material_coverage(id, workspace, Rect2i(Vector2i.ZERO, target.size))
	check(target.render_node_thumbnail(id, 20).get_pixel(9, 9).a == 0.0, "dense material thumbnail retains its original layout")
	target.restore_state(before)
	# Ordinary layers can be smaller than their containing group's bounds.
	var small := Image.create_empty(3, 3, false, Image.FORMAT_RGBA8)
	small.set_pixel(0, 2, Color.BLUE)
	small.set_pixel(2, 0, Color.BLUE)
	target.add_paint_layer("Small island", small, group, 0, Vector2i(300, 300))
	var grouped: Image = target.render_node_thumbnail(group, 20)
	check(grouped.get_pixel(5, 5) == Color.BLUE, "thumbnail finds offset layers inside a downsampled footprint")
	dock.free()

func cross_compact_object(side: int) -> void:
	var hierarchy := Node3D.new()
	root.add_child(hierarchy)
	for index in range(3):
		var object := MeshInstance3D.new()
		object.mesh = mesh(texture(side))
		object.position.x = index * 3
		hierarchy.add_child(object)
	var dock := ResponsiveDock.new()
	root.add_child(dock)
	await process_frame
	dock._begin_3d_layer_session(Discovery.new().discover([hierarchy], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	dock._on_view_mode_selected(1)
	await wait_preloads(dock)
	await wait_initial_brushes(dock)
	var bindings: Array = dock._texture_3d_layer_coordinator.get_preview_entries()
	var target = dock._layer_session.get_target(bindings[2].target_id)
	var key: String = dock._material_surface_preparation_key(target)
	check(dock._material_surface_preload.cache.has(key), "third object has compact preload")
	if not dock._material_surface_preload.cache.has(key):
		dock.free()
		hierarchy.free()
		return
	var seed: Dictionary = dock._material_surface_preload.cache[key].surface.get("empty_brush", {})
	var empty_workspace: Image = seed.get("workspace")
	check(empty_workspace != null or side == 4096, "smaller targets retain preallocated brush")
	check(dock._material_surface_preload.standby.surface_key != key, "third object is not the fully uploaded standby")
	dock._canvas.brush_size = 4
	dock._canvas.pixel_perfect = true
	dock._material_panel._choose(1)
	check(await wait_ready(dock), "brush ready before compact crossing")
	dock._material_refinement.set_process(false)
	check(dock._on_3d_paint_uv_started(hit(dock, bindings[0], Vector2(0.2, 0.2))), "stroke starts before compact crossing")
	dock.measure_release = true
	var started := Time.get_ticks_usec()
	dock._on_3d_paint_uv_dragged(hit(dock, bindings[2], Vector2(0.3, 0.3)))
	dock._sync_3d_paint_texture()
	print("First compact crossing %dpx: %.3f ms; stages=%s" % [side, (Time.get_ticks_usec() - started) / 1000.0, dock.release_times])
	dock.measure_release = false
	check(target.binding.get("material_surface", false), "compact crossing adopts the new object")
	check(seed.is_empty(), "crossing consumes the empty brush exactly once")
	if empty_workspace: check(dock._canvas._image == empty_workspace, "crossing adopts preallocated workspace")
	check(dock._material_3d_channels[target.target_id].get("albedo_only", false), "first crossing uploads only albedo and defers replacement detail maps")
	check(not dock._history.can_undo(), "crossing remains part of one stroke")
	dock._on_3d_paint_uv_finished()
	dock._material_refinement.set_process(true)
	await wait_refinement(dock)
	var point := Vector2i(Vector2(side, side) * Vector2(0.3, 0.3))
	check(dock._material_3d_channels[target.target_id].metallic.image.get_pixelv(point).r > 0.9, "compact crossing refines painted metal")
	dock._undo()
	for restored in dock._layer_session.paint_targets:
		check(not restored.binding.get("material_surface", false), "compact crossing undoes both painted objects")
	dock.free()
	hierarchy.free()
	await process_frame

func empty_brush_parity() -> void:
	var prepare = preload("res://addons/GDDraw/gddraw_material_paint_prepare.gd")
	var target = prepare.Target.new()
	target.size = Vector2i(32, 32)
	var mask := Image.create_empty(32, 32, false, Image.FORMAT_R8)
	mask.fill(Color.WHITE)
	var original = Source.create(Color.RED, 0.6, 0.1)
	target.add_material_layer(prepare.Payload.create(original, mask))
	var placement := {"scale": Vector2(2, 3), "offset": Vector2(0.1, 0.2), "repeat": false}
	for scenario in 5:
		var surface := prepare.prepare_surface(prepare.snapshot(target), [], true, prepare.Job.new(), true)
		if scenario >= 3:
			surface.empty_brush.node.image = null
			surface.empty_brush.node.eraser_source = null
		if scenario == 4: surface.empty_brush.workspace = null
		var choice := {"source": Source.create(Color.BLUE, 0.2, 0.9), "name": "New brush"}
		if scenario == 1:
			choice.source = original
			placement = {"scale": Vector2.ONE, "offset": Vector2.ZERO, "repeat": true}
		var expected := prepare.prepare_brush(prepare.snapshot(target), choice, placement, scenario == 2, prepare.Job.new())
		var actual := prepare.prepare_brush(surface.target, choice, placement, scenario == 2, prepare.Job.new(), false, surface.empty_brush)
		check(actual.ok and expected.ok, "seeded brush succeeds for new/reuse/erase %d" % scenario)
		check(surface.empty_brush.is_empty() == (scenario not in [1, 2]), "only new brush consumes empty seed %d" % scenario)
		check(actual.target.nodes.size() == expected.target.nodes.size(), "seed respects layer reuse %d" % scenario)
		check(actual.target.get_selected_layer().material_payload.get_fingerprint() == expected.target.get_selected_layer().material_payload.get_fingerprint(), "seed preserves source, coverage and UV mapping %d" % scenario)
		check(actual.workspace.get_data() == expected.workspace.get_data(), "seed workspace parity %d" % scenario)
		check(actual.target.get_selected_layer().image.get_data() == expected.target.get_selected_layer().image.get_data(), "seed layer preview parity %d" % scenario)

func compact_synchronous_fallback() -> void:
	var prepare = preload("res://addons/GDDraw/gddraw_material_paint_prepare.gd")
	var target = prepare.Target.new()
	target.target_id = "compact-fallback"
	target.size = Vector2i(32, 32)
	var mask := Image.create_empty(32, 32, false, Image.FORMAT_R8)
	mask.fill(Color.WHITE)
	target.add_material_layer(prepare.Payload.create(Source.create(Color.RED, 0.6, 0.1), mask))
	var surface := prepare.prepare_surface(prepare.snapshot(target), [], true, prepare.Job.new(), true)
	for entry in surface.channels.values(): entry["texture"] = ImageTexture.create_from_image(entry.image)
	var dock := ResponsiveDock.new()
	root.add_child(dock)
	dock._material_panel.responsive_preview = false
	dock._material_3d_channels[target.target_id] = surface.channels
	dock._material_3d_channels[target.target_id]["key"] = dock._material_surface_key(target)
	dock._material_gesture_node = target.selected_layer_id
	var workspace: Image = prepare.Preview.workspace(mask)
	workspace.set_pixel(10, 10, Color.TRANSPARENT)
	var channels: Dictionary = dock._material_surface_channels(target, workspace, Rect2i(10, 10, 1, 1))
	for channel in Source.CHANNELS:
		check(channels[channel].image.get_size() == target.size, "synchronous compact fallback expands whole " + str(channel))
		var expected: Image = dock._material_preview.composite(target, Rect2i(Vector2i.ZERO, target.size), channel, target.selected_layer_id, workspace)
		expected.convert(channels[channel].image.get_format())
		check(channels[channel].image.get_data() == expected.get_data(), "synchronous compact fallback preserves outside pixels " + str(channel))
	dock.free()

func cross_preloaded_objects() -> void:
	var hierarchy := Node3D.new()
	root.add_child(hierarchy)
	for i in 2:
		var object := MeshInstance3D.new()
		object.mesh = mesh(texture(1024))
		object.position.x = i * 3
		hierarchy.add_child(object)
	var dock := ResponsiveDock.new()
	root.add_child(dock)
	await process_frame
	dock._begin_3d_layer_session(Discovery.new().discover([hierarchy], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	dock._on_view_mode_selected(1)
	await wait_preloads(dock)
	var bindings: Array = dock._texture_3d_layer_coordinator.get_preview_entries()
	await wait_initial_brushes(dock)
	check(not dock._history.can_undo(), "fully preparing objects does not add artwork history")
	for target in dock._layer_session.paint_targets:
		check(not target.binding.get("material_surface", false), "fully prepared conversion remains private until painting")
	var next_target = dock._layer_session.get_target(bindings[1].target_id)
	var original: Dictionary = next_target.capture_state()
	next_target.set_node_opacity(next_target.selected_layer_id, 0.5)
	check(dock._take_material_paint_preparation(next_target).is_empty(), "edited object rejects previously readied standby")
	next_target.restore_state(original)
	var next_key: String = dock._material_surface_preparation_key(next_target)
	dock._material_surface_preload.enqueue(next_key, func(): return dock._build_material_surface_preload(next_target.target_id, next_key))
	var deadline := Time.get_ticks_msec() + 10000
	while (dock._material_surface_preload.standby.surface_key != next_key or dock._material_surface_preload.standby.prepared_result.is_empty()) and Time.get_ticks_msec() < deadline:
		await process_frame
	check(dock._material_surface_preload.standby.surface_key == next_key and not dock._material_surface_preload.standby.prepared_result.is_empty(), "replacement standby is prepared from current artwork")
	var active_workspace: Image = dock._material_paint_warmup.prepared_result.workspace
	var standby_workspace: Image = dock._material_surface_preload.standby.prepared_result.workspace
	dock._canvas.brush_size = 4
	dock._canvas.brush_touch_pixels = true
	dock._canvas.pixel_perfect = true
	dock._material_panel._choose(1)
	check(await wait_ready(dock), "cross-object brush ready")
	check(dock._material_paint_warmup.prepared_result.workspace == active_workspace, "material switch reuses untouched active workspace")
	check(dock._material_surface_preload.standby.prepared_result.workspace == standby_workspace, "material switch reuses untouched next-object workspace")
	var standby_channels: Dictionary = dock._material_surface_preload.standby.prepared_result.channels
	dock._material_refinement.set_process(false)
	check(dock._on_3d_paint_uv_started(hit(dock, bindings[0], Vector2(0.2, 0.2))), "preloaded continuous stroke begins")
	dock._on_3d_paint_uv_dragged(hit(dock, bindings[1], Vector2(0.3, 0.3)))
	dock._sync_3d_paint_texture()
	check(dock._layer_session.get_target(bindings[1].target_id).binding.get("material_surface", false), "crossing consumes inactive object's preload")
	check(dock._material_surface_preload.standby.prepared_result.is_empty(), "crossing adopts fully prepared standby")
	check(dock._material_3d_channels[bindings[1].target_id].normal.image == standby_channels.normal.image, "crossing retains prepared CPU detail baselines without another upload")
	dock._on_3d_paint_uv_finished()
	check(dock._material_refinement.pending.size() == 2, "one gesture queues detail refinement for both objects")
	dock._material_refinement.set_process(true)
	await wait_refinement(dock)
	for binding in bindings:
		var target = dock._layer_session.get_target(binding.target_id)
		var uv := Vector2i(205, 205) if binding == bindings[0] else Vector2i(307, 307)
		check(target.get_selected_layer().material_payload.get_coverage_copy().get_pixelv(uv).r > 0.0, "both targets retain painted coverage")
		check(dock._material_3d_channels[target.target_id].metallic.image.get_pixelv(uv).r > 0.9, "both target previews refine to painted metal")
	dock._undo()
	for target in dock._layer_session.paint_targets:
		check(not target.binding.get("material_surface", false), "single undo restores both preloaded originals")
	dock.queue_free()
	hierarchy.queue_free()
	await process_frame

func wait_initial_brushes(dock) -> void:
	var deadline := Time.get_ticks_msec() + 60000
	while (dock._material_paint_warmup.prepared_result.is_empty() or dock._material_surface_preload.standby.prepared_result.is_empty()) and Time.get_ticks_msec() < deadline:
		await process_frame
	check(not dock._material_paint_warmup.prepared_result.is_empty(), "active object fully readied before choosing Material mode")
	check(not dock._material_surface_preload.standby.prepared_result.is_empty(), "next untouched object fully readied before its first stroke")

func wait_preloads(dock) -> void:
	var deadline := Time.get_ticks_msec() + 60000
	while dock._material_surface_preload.busy() and Time.get_ticks_msec() < deadline: await process_frame
	check(not dock._material_surface_preload.busy(), "object preload queue drains")

func wait_refinement(dock) -> void:
	var deadline := Time.get_ticks_msec() + 60000
	while dock._material_refinement.busy() and Time.get_ticks_msec() < deadline: await process_frame
	check(not dock._material_refinement.busy(), "refinement drains without blocking input")

func preload_objects() -> void:
	var hierarchy := Node3D.new()
	root.add_child(hierarchy)
	var objects := []
	for i in 3:
		var object := MeshInstance3D.new()
		object.mesh = objects[0].mesh if i == 2 else mesh(texture(1024))
		if i == 1: object.mesh.surface_get_material(0).roughness = 0.5
		hierarchy.add_child(object)
		objects.append(object)
	var dock := CacheDock.new()
	root.add_child(dock)
	await process_frame
	dock._begin_3d_layer_session(Discovery.new().discover([hierarchy], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	var targets: Array = dock._layer_session.paint_targets.duplicate()
	var versions := []
	for target in targets: versions.append(target.get_content_revision())
	check(dock._material_surface_preload.total == 2, "import queues distinct surfaces once, including shared objects")
	check(not dock._material_mode, "preloading starts in color mode")
	await wait_preloads(dock)
	check(dock._material_surface_preload.cache.size() == 2, "both objects prepared before material selection")
	for i in targets.size():
		check(targets[i].get_content_revision() == versions[i] and not targets[i].binding.get("material_surface", false), "preloading leaves original artwork unchanged")
	for entry in dock._material_surface_preload.cache.values():
		var seed: Dictionary = entry.surface.empty_brush
		var without_seed: Dictionary = entry.surface.duplicate()
		without_seed.erase("empty_brush")
		check(entry.bytes - dock._material_surface_preload.surface_bytes(without_seed) >= 13 * 1024 * 1024, "cache budget includes empty layer images, coverage and workspace")
		check(seed.workspace.get_size() == entry.surface.target.size, "preload prepares full stroke workspace")
		check(entry.surface.channels.roughness.image.get_size() == Vector2i.ONE, "uniform preload channels stay compact")
		check(not entry.surface.channels.albedo.has("texture"), "inactive preloads retain no GPU channel textures")
		var expanded := dock.MaterialPaintWarmup.Prepare.expand_surface(entry.surface, dock.MaterialPaintWarmup.Prepare.Job.new())
		for channel in Source.CHANNELS:
			var expected: Image = dock.MaterialPaintWarmup.Prepare.compose_channel(entry.surface.target, channel, dock.MaterialPaintWarmup.Prepare.Job.new())
			check(expanded.channels[channel].image.get_data() == expected.get_data(), "compact preload expands exactly: " + str(channel))
	# Restrict the budget to one entry and repeat the initial queue.
	dock._material_surface_preload.budget = dock._material_surface_preload.cache.values()[0].bytes + 1
	dock._material_preload_session = ""
	dock._advance_material_surface_preloads()
	await wait_preloads(dock)
	check(dock._material_surface_preload.cache.size() == 2 and dock._material_surface_preload.bytes <= dock._material_surface_preload.budget, "preload cache keeps source conversions within its byte budget before evicting objects")
	var baseline_only: Dictionary = dock._material_surface_preload.cache.values()[0].surface.duplicate()
	baseline_only.erase("empty_brush")
	dock._material_surface_preload.budget = dock._material_surface_preload.surface_bytes(baseline_only) + 1
	dock._material_preload_session = ""
	dock._advance_material_surface_preloads()
	await wait_preloads(dock)
	check(dock._material_surface_preload.cache.size() == 1, "large brush allocation does not discard fitting baseline")
	check(not dock._material_surface_preload.cache.values()[0].surface.has("empty_brush"), "optional brush is dropped to stay within memory budget")
	var latest = targets.back()
	dock._layer_session.active_target_id = latest.target_id
	dock._sync_canvas_to_active_layer()
	dock._material_panel._choose(1)
	check(await wait_ready(dock), "preloaded object prepares selected brush")
	check(dock._material_paint_warmup.last_timings.readback_ms == 0, "using a preload avoids original texture readback")
	dock.queue_free()
	hierarchy.queue_free()
	await process_frame

func responsive_strokes(side: int, responsive := true) -> void:
	var object := MeshInstance3D.new()
	object.mesh = mesh(texture(side))
	root.add_child(object)
	var dock := ResponsiveDock.new()
	root.add_child(dock)
	await process_frame
	dock._material_panel.responsive_preview = responsive
	dock._begin_3d_layer_session(Discovery.new().discover([object], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	dock._on_view_mode_selected(1)
	await wait_preloads(dock)
	var binding: Dictionary = dock._texture_3d_layer_coordinator.get_preview_entries()[0]
	dock._canvas.brush_size = 96 if side == 4096 else 4
	dock._canvas.brush_touch_pixels = true
	dock._canvas.pixel_perfect = true
	dock._material_panel._choose(0)
	if side >= 1024: check(await wait_ready(dock), "initial brush ready")
	check(dock._on_3d_paint_uv_started(hit(dock, binding, Vector2(0.1, 0.1))), "initialize painting surface")
	dock._sync_3d_paint_texture()
	dock._on_3d_paint_uv_finished()
	await wait_refinement(dock)
	var detail := Image.create_empty(7, 5, false, Image.FORMAT_RGBA8)
	detail.fill(Color(0.7, 0.3, 1))
	var scalar := detail.duplicate()
	scalar.convert(Image.FORMAT_R8)
	dock._material_panel.library.entries[1].source = Source.create(Color(0.4, 0.7, 0.2), 0.2, 0.8, {&"normal": Source.NormalMap.prepare(detail), &"ao": scalar, &"heightmap": scalar})
	dock._material_panel._choose(1)
	if side >= 1024: check(await wait_ready(dock), "detail material ready")
	var counter := CountingPreview.new()
	dock._material_preview = counter
	var target = dock._layer_session.get_active_target()
	var old_height: PackedByteArray = dock._material_3d_channels[target.target_id].heightmap.image.get_data()
	dock._material_refinement.set_process(false)
	check(dock._on_3d_paint_uv_started(hit(dock, binding, Vector2(0.2, 0.2))), "detail stroke begins")
	var timings := []
	for step in 6:
		var started := Time.get_ticks_usec()
		dock._on_3d_paint_uv_dragged(hit(dock, binding, Vector2(0.2 + (step + 1) * 2.0 / side, 0.2)))
		dock._sync_3d_paint_texture()
		timings.append((Time.get_ticks_usec() - started) / 1000.0)
	if responsive:
		check(counter.scalar_regions.is_empty(), "live strokes never composite detail channels")
		check(dock._material_3d_channels[target.target_id].heightmap.image.get_data() == old_height, "live stroke retains last completed displacement")
	var released := Time.get_ticks_usec()
	dock.measure_release = true
	dock._on_3d_paint_uv_finished()
	dock.measure_release = false
	print("Responsive ", side, " enabled=", responsive, " drag_and_sync=", stats(timings), " release_ms=", (Time.get_ticks_usec() - released) / 1000.0)
	print("Release stages ", dock.release_times)
	if responsive:
		check(dock._material_refinement.busy(), "release queues refinement")
		check(counter.scalar_regions.is_empty(), "release does not synchronously composite detail channels")
		if side == 64:
			var exported := dock.MaterialExport.write_textures(target, "res://responsive_export_%d/material.tres" % Time.get_ticks_usec(), [], true, dock._material_3d_channels[target.target_id])
			check(exported.status == "ok" and exported.timings.cached_channels == 1, "pending detail export only reuses current albedo")
			var exact: Dictionary = target.composite_channels()
			for channel in Source.CHANNELS:
				check(exported.images[channel].get_data() == exact[channel].get_data(), "export during pending refinement preserves " + str(channel))
			dock.MaterialExport.discard_pending(exported)
		check(dock._on_3d_paint_uv_started(hit(dock, binding, Vector2(0.35, 0.2))), "next stroke starts while previous preview is pending")
		dock._sync_3d_paint_texture()
		dock._on_3d_paint_uv_finished()
		# Color edits must survive a later detail-only publication.
		dock._set_material_mode(false)
		dock._canvas.brush_color = Color.RED
		check(dock._on_3d_paint_uv_started(hit(dock, binding, Vector2(0.4, 0.2))), "color stroke starts while detail preview is pending")
		dock._sync_3d_paint_texture()
		dock._on_3d_paint_uv_finished()
	var albedo: PackedByteArray = target.composite().get_data()
	dock._material_refinement.set_process(true)
	await wait_refinement(dock)
	check(target.composite().get_data() == albedo, "detail publication preserves committed artwork")
	if side == 64:
		verify_channels(dock, "refined consecutive strokes and color")
		dock._set_material_mode(true)
		check(dock._on_3d_paint_uv_started(hit(dock, binding, Vector2(0.22, 0.4))), "stroke before in-flight replacement")
		dock._sync_3d_paint_texture()
		dock._on_3d_paint_uv_finished()
		var deadline := Time.get_ticks_msec() + 5000
		while dock._material_refinement._job == null and Time.get_ticks_msec() < deadline: await process_frame
		check(dock._material_refinement._job != null, "exercise a launched refinement worker")
		check(dock._on_3d_paint_uv_started(hit(dock, binding, Vector2(0.28, 0.4))), "stroke overlaps launched refinement")
		dock._sync_3d_paint_texture()
		await process_frame
		check(dock._material_3d_channels[target.target_id].get("deferred", false), "detail publication waits during a newer live stroke")
		dock._on_3d_paint_uv_finished()
		await wait_refinement(dock)
		verify_channels(dock, "in-flight replacement preserves both strokes")
		dock._material_refinement.set_process(false)
		check(dock._on_3d_paint_uv_started(hit(dock, binding, Vector2(0.3, 0.4))), "stroke before undo")
		dock._sync_3d_paint_texture()
		dock._on_3d_paint_uv_finished()
		dock._undo()
		var undone: PackedByteArray = dock._layer_session.get_active_target().composite().get_data()
		dock._material_refinement.set_process(true)
		await wait_refinement(dock)
		check(dock._layer_session.get_active_target().composite().get_data() == undone, "obsolete refinement cannot overwrite undo")
		verify_channels(dock, "undo while refinement pending")
		dock._redo()
		verify_channels(dock, "redo after refinement cancellation")
		# Painting a 3D target through its flat canvas uses the same refinement.
		dock._on_view_mode_selected(2)
		dock._set_material_mode(true)
		dock._material_refinement.set_process(false)
		await process_frame
		var pointer: Vector2 = dock._canvas._image_pixel_center_to_local(Vector2i(32, 32))
		var press := InputEventMouseButton.new()
		press.button_index = MOUSE_BUTTON_LEFT
		press.pressed = true
		press.position = pointer
		dock._canvas._gui_input(press)
		var release := InputEventMouseButton.new()
		release.button_index = MOUSE_BUTTON_LEFT
		release.position = pointer
		dock._canvas._gui_input(release)
		check(dock._material_refinement.busy(), "flat canvas release also queues detail refinement")
		dock._material_refinement.set_process(true)
		await wait_refinement(dock)
		verify_channels(dock, "flat canvas responsive preview")
		# A subsequent fill cannot use unfinished detail as its regional baseline.
		dock._on_view_mode_selected(1)
		dock._material_refinement.set_process(false)
		check(dock._on_3d_paint_uv_started(hit(dock, binding, Vector2(0.6, 0.2))), "stroke before pending-detail fill")
		dock._sync_3d_paint_texture()
		dock._on_3d_paint_uv_finished()
		dock._canvas.active_tool = Canvas.ToolMode.FILL
		check(dock._prepare_material_gesture(Canvas.ToolMode.FILL), "fill can prepare while detail preview is pending")
		dock._canvas._has_selection = true
		dock._canvas._selection_rect = Rect2i(1, 1, 4, 4)
		dock._request_material_fill(Vector2i(2, 2), false, false)
		var fill_deadline := Time.get_ticks_msec() + 5000
		while dock._material_fill_task.busy() and Time.get_ticks_msec() < fill_deadline: await process_frame
		check(not dock._material_fill_task.busy(), "pending-detail fill completes")
		dock._material_refinement.set_process(true)
		await wait_refinement(dock)
		verify_channels(dock, "fill retains earlier detail outside its region")
	dock.queue_free()
	object.queue_free()
	await process_frame
