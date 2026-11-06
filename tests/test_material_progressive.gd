extends "res://tests/test_material_responsive.gd"
const Library := preload("res://addons/GDDraw/gddraw_material_library.gd")
const Archive := preload("res://addons/GDDraw/gddraw_material_archive.gd")
var folder := ""

class ProgressiveDock extends ResponsiveDock:
	var provisional_builds := 0
	var detail_builds := []
	func _build_material_refinement(id: String, key: String) -> Dictionary:
		var result := super._build_material_refinement(id, key)
		if not result.is_empty():
			detail_builds.append([id, key])
			if not MaterialExport.loading_message(result.target.nodes).is_empty(): provisional_builds += 1
		return result

func _run() -> void:
	folder = "res://progressive_fixture/run_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(folder)
	await progressive_paint()
	await invalidated_details()
	await bounded_queue()
	await progressive_copy()
	if "--progressive-benchmark" in OS.get_cmdline_user_args(): await selection_benchmark()
	print("Progressive materials: %d assertions, %d failures" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)

func entry(title: String, color: Color, side := 32) -> Dictionary:
	var material := StandardMaterial3D.new()
	material.resource_name = title
	var image := Image.create_empty(side, side, false, Image.FORMAT_RGBA8)
	image.fill(color)
	material.albedo_texture = ImageTexture.create_from_image(image)
	image = image.duplicate()
	image.fill(Color(0.6, 0.35, 0.95))
	material.normal_enabled = true
	material.normal_texture = ImageTexture.create_from_image(image)
	material.roughness_texture = material.albedo_texture
	material.metallic = 1.0
	material.metallic_texture = material.albedo_texture
	material.ao_enabled = true
	material.ao_texture = material.albedo_texture
	image = Image.create_empty(side, side, false, Image.FORMAT_RF)
	image.fill(Color(0.35, 0, 0))
	material.heightmap_enabled = true
	material.heightmap_texture = ImageTexture.create_from_image(image)
	Library.Displacement.attach(material, {"enabled": true, "amount": 0.08, "midlevel": 0.5})
	var path := folder.path_join(title + ".res")
	check(ResourceSaver.save(material, path) == OK, "save progressive fixture")
	return {"name": title, "path": path}

func wait_selection(panel, detail := false) -> void:
	var deadline := Time.get_ticks_msec() + 10000
	while (panel.selection_loading or (detail and panel.selection.details_busy())) and Time.get_ticks_msec() < deadline: await process_frame
	check(not panel.selection_loading and (not detail or not panel.selection.details_busy()), "requested loading stage completes")

func progressive_paint() -> void:
	var hierarchy := Node3D.new()
	root.add_child(hierarchy)
	for i in 2:
		var object := MeshInstance3D.new()
		object.mesh = mesh(texture(64))
		object.position.x = i * 3
		hierarchy.add_child(object)
	var dock := ProgressiveDock.new()
	root.add_child(dock)
	await process_frame
	dock._begin_3d_layer_session(Discovery.new().discover([hierarchy], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	dock._on_view_mode_selected(1)
	var bindings: Array = dock._texture_3d_layer_coordinator.get_preview_entries()
	var panel = dock._material_panel
	panel.library.entries.assign([entry("Red", Color.RED), entry("Green", Color.GREEN), entry("Blue", Color.BLUE), entry("Yellow", Color.YELLOW)])
	panel.selection.can_read_details = func(): return false
	panel._choose(0)
	await wait_selection(panel)
	var first = panel.chosen.source
	check(first.is_loading() and first.has_image(&"albedo") and not first.has_image(&"normal"), "albedo is usable before detail readback starts")
	check(first.get_displacement().is_empty(), "partial source does not enable heightless displacement")
	check(preload("res://addons/GDDraw/gddraw_displacement_warning.gd").selected_settings(panel.chosen).get("amount") == 0.08, "partial selection retains authored displacement for pre-stroke advice")
	dock._canvas.brush_size = 4
	dock._canvas.brush_touch_pixels = true
	dock._canvas.pixel_perfect = true
	for binding in bindings:
		check(dock._on_3d_paint_uv_started(hit(dock, binding, Vector2(0.2, 0.2))), "paint each object while detail is pending")
		dock._sync_3d_paint_texture()
		dock._on_3d_paint_uv_finished()
	dock._undo()
	dock._redo()
	panel._choose(1)
	await wait_selection(panel)
	var second = panel.chosen.source
	check(second != first and second.is_loading(), "another pending material has its own identity")
	check(dock._on_3d_paint_uv_started(hit(dock, bindings[1], Vector2(0.6, 0.2))), "paint a second pending material")
	dock._sync_3d_paint_texture()
	dock._on_3d_paint_uv_finished()
	panel._choose(0)
	check(not panel.selection_loading and panel.chosen.source == first, "switch back reuses in-flight albedo immediately")
	for frame in 5: await process_frame
	check(dock.provisional_builds == 0 and dock._material_refinement._job == null, "pending source strokes never snapshot or bake provisional details")
	check(dock._material_refinement.pending.size() == 2, "both painted targets wait without blocking albedo or source loading")
	var saved_path := folder.path_join("pending.gddraw")
	check(not Document.new().save_session(dock._layer_session, saved_path).ok and not FileAccess.file_exists(saved_path), "layer archive cannot persist incomplete maps")
	var target = dock._layer_session.get_active_target()
	check(dock.MaterialExport.write_textures(target, folder.path_join("pending.tres"), [], true).status == "error", "material export cannot persist incomplete maps")
	check(not Library.prepare_save(panel.chosen, folder).ok, "library copies reject incomplete source maps")
	check(panel.edit_button.disabled, "material editing cannot capture an incomplete source")
	var callbacks := []
	check(dock._defer_material_save(func(): callbacks.append(true)), "UI save waits asynchronously for material completion")
	panel.selection.can_read_details = func(): return true
	panel.selection.can_publish_details = func(): return false
	var deadline := Time.get_ticks_msec() + 10000
	while panel.selection._detail_ready.size() < 2 and Time.get_ticks_msec() < deadline: await process_frame
	check(panel.selection._detail_ready.size() == 2 and first.is_loading() and callbacks.is_empty(), "converted details and save wait for safe publication")
	check(not dock._can_start_material_refinement() and dock._material_refinement._job == null, "ready source conversion takes priority over another refinement reader")
	var builds_before_publication: int = dock.detail_builds.size()
	check(dock._on_3d_paint_uv_started(hit(dock, bindings[0], Vector2(0.4, 0.4))), "start another stroke before publication")
	panel.selection.can_publish_details = dock._can_publish_material_details
	for frame in 3: await process_frame
	check(first.is_loading() and second.is_loading(), "detail publication waits until the stroke ends")
	dock._sync_3d_paint_texture()
	dock._on_3d_paint_uv_finished()
	var active_before_publication: String = dock._layer_session.active_target_id
	var before: Array = []
	for item in dock._layer_session.paint_targets: before.append(item.composite().get_data())
	await wait_selection(panel, true)
	await wait_refinement(dock)
	await process_frame
	check(dock.provisional_builds == 0, "all progressive refinements consume final source maps")
	check(dock._can_start_material_refinement(), "source priority releases once ready conversions publish")
	var final_builds: Array = dock.detail_builds.slice(builds_before_publication)
	check(final_builds.size() == 2, "two pending painted objects each bake once after their final sources arrive")
	check(not final_builds.is_empty() and final_builds[0][0] == active_before_publication, "active object receives final detail before the background object")
	check(callbacks == [true], "save resumes exactly once after source completion")
	check(first.has_image(&"normal") and not first.get_displacement().is_empty(), "completed source includes detail and displacement")
	check(not panel.chosen.displacement.is_empty() and not panel.edit_button.disabled, "completed selection retains displacement when saved or edited")
	for i in dock._layer_session.paint_targets.size():
		var item = dock._layer_session.paint_targets[i]
		check(item.composite().get_data() == before[i], "detail completion preserves early color marks")
		var exact: Dictionary = item.composite_channels()
		for channel in Source.CHANNELS:
			check(dock._material_3d_channels[item.target_id][channel].image.get_data() == exact[channel].get_data(), "active and inactive targets receive finished " + str(channel))
	verify_channels(dock, "progressive publication")
	dock._undo()
	dock._redo()
	verify_channels(dock, "undo/redo resolves completed source")
	check(Document.new().save_session(dock._layer_session, saved_path).ok, "completed source saves to layered archive")
	var expected := Library.resolve(ResourceLoader.load(panel.library.entries[0].path, "Material", ResourceLoader.CACHE_MODE_IGNORE_DEEP))
	check(first.get_fingerprint() == expected.source.get_fingerprint(), "progressive result matches full synchronous import")
	var held := [first.resolved_source(), second.resolved_source()]
	for i in [2, 3]:
		panel._choose(i)
		await wait_selection(panel, true)
		held.append(panel.chosen.source)
	for i in [0, 1, 2, 3, 0]:
		panel._choose(i)
		check(not panel.selection_loading and panel.chosen.source == held[i], "four recent materials hot-swap without conversion")
	check(panel.selection.cache.size() == 4 and panel.selection.cache_bytes <= panel.selection.cache_budget, "recent material cache is bounded")
	dock.queue_free()
	hierarchy.queue_free()
	await process_frame

func invalidated_details() -> void:
	var panel = preload("res://addons/GDDraw/gddraw_material_panel.gd").new()
	root.add_child(panel)
	panel.library.entries.assign([entry("Invalidated", Color.CORAL)])
	panel.selection.can_read_details = func(): return false
	panel._choose(0)
	await wait_selection(panel)
	var ticket = panel.chosen.source
	var mask := Image.create_empty(2, 2, false, Image.FORMAT_R8)
	mask.fill(Color.WHITE)
	var payload = preload("res://addons/GDDraw/gddraw_material_layer.gd").create(ticket, mask)
	panel.selection.invalidate(PackedStringArray([panel.library.entries[0].path]))
	panel.selection._due = Time.get_ticks_msec() + 10000
	panel.selection.can_read_details = func(): return true
	var deadline := Time.get_ticks_msec() + 5000
	while ticket.is_loading() and Time.get_ticks_msec() < deadline: await process_frame
	check(panel.selection_loading, "old detail failure cannot unlock a newer selection")
	panel.selection._due = 0
	await wait_selection(panel, true)
	check(not ticket.is_loading() and not ticket.loading_error().is_empty(), "reimport rejects the old in-flight detail result")
	check(not Archive.encode(payload.capture_state(), {}).ok, "failed detail cannot silently save placeholder maps")
	check(not panel.chosen.is_empty() and panel.chosen.source != ticket, "reimported selection succeeds independently of old ticket failure")
	panel.free()

func bounded_queue() -> void:
	var panel = preload("res://addons/GDDraw/gddraw_material_panel.gd").new()
	root.add_child(panel)
	panel.library.entries.clear()
	panel.selection.can_read_details = func(): return false
	for i in 5:
		panel.library.entries.append(entry("Bound%d" % i, Color.WHITE))
		panel._choose(i)
		await wait_selection(panel)
		check(panel.selection._detail_count() <= 4, "rapid switching never queues more than four unfinished sources")
	check(not panel.chosen.source.is_loading(), "fifth source uses full loading when progressive queue is full")
	var waiting = panel.selection._detail_items()[0].ticket
	panel.selection.clear_cache()
	check(panel.selection.inflight.is_empty() and waiting.is_loading(), "refresh stops pending reuse while preserving painted source work")
	panel.selection.can_read_details = func(): return true
	await wait_selection(panel, true)
	check(panel.selection.cache.is_empty() and not waiting.is_loading() and waiting.loading_error().is_empty(), "old valid work finishes without repopulating refreshed cache")
	panel.free()

func selection_benchmark() -> void:
	var fixture := entry("Benchmark4K", Color(0.4, 0.6, 0.8), 4096)
	for progressive in [false, true]:
		var panel = preload("res://addons/GDDraw/gddraw_material_panel.gd").new()
		root.add_child(panel)
		panel.library.entries.assign([fixture])
		panel.selection.progressive = progressive
		var started := Time.get_ticks_usec()
		panel._choose(0)
		await wait_selection(panel)
		var usable := (Time.get_ticks_usec() - started) / 1000.0
		await wait_selection(panel, true)
		var full := (Time.get_ticks_usec() - started) / 1000.0
		panel._choose(0)
		check(not panel.selection_loading, "benchmark hot switch returns immediately")
		print("4K progressive=", progressive, " usable_ms=", usable, " full_ms=", full, " cache_MiB=", panel.selection.cache_bytes / 1048576.0)
		panel.free()
		await process_frame

func progressive_copy() -> void:
	var panel = preload("res://addons/GDDraw/gddraw_material_panel.gd").new()
	root.add_child(panel)
	panel.folder = folder
	panel.library.entries.assign([entry("CopySource", Color.SKY_BLUE)])
	panel.selection.can_read_details = func(): return false
	panel._choose(0)
	await wait_selection(panel)
	panel.save_name.text = "Finished copy"
	panel.save_dialog.popup_centered()
	panel._save_copy()
	var path := folder.path_join("Finished copy/Finished copy.tres")
	check(panel._save_copy_waiting and not FileAccess.file_exists(path), "Save Copy waits without writing incomplete files")
	panel.selection.can_read_details = func(): return true
	var deadline := Time.get_ticks_msec() + 10000
	while (panel._save_copy_waiting or panel._save_task.busy()) and Time.get_ticks_msec() < deadline: await process_frame
	check(FileAccess.file_exists(path), "Save Copy resumes after detail completion")
	var material = ResourceLoader.load(path)
	check(material is ShaderMaterial and not Library.Displacement.settings(Library.Displacement.standard(material)).is_empty(), "progressive copy retains its displacement shader")
	check(Library.Displacement.standard(material).normal_texture != null, "progressive copy retains its normal map")
	panel.free()
