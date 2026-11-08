extends "res://tests/test_material_ui.gd"

const SHADE := Color(0.8, 0.55, 0.4)

func settle(panel) -> void:
	var deadline := Time.get_ticks_msec() + 20000
	while (panel.selection_loading or panel.chosen.is_empty() or panel.chosen.source.is_loading()) and Time.get_ticks_msec() < deadline:
		await process_frame
	check(not panel.chosen.is_empty() and not panel.chosen.source.is_loading(), "material detail finishes loading")

func write_archive(files: Dictionary, path: String) -> void:
	var writer := ZIPPacker.new()
	writer.open(path)
	for entry in files:
		writer.start_file(entry)
		writer.write_file(files[entry])
		writer.close_file()
	writer.close()

func _run() -> void:
	root.size = Vector2i(850, 850)
	root.gui_embed_subwindows = true
	var folder := "res://adjustments/run_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(folder)
	var source = Source.create(Color.WHITE, 1.0, 0.0, {&"albedo": solid(Vector2i(16, 16), Color(0.8, 0.65, 0.5)), &"heightmap": solid(Vector2i(16, 16), Color(0.6, 0, 0), Image.FORMAT_RF)}, 1.0, {}, false)
	var defaults := {"source": source, "name": "Skin", "scale": Vector2(2, 3), "offset": Vector2(0.1, 0.2), "repeat": false}
	var path := folder.path_join("Skin.res")
	check(ResourceSaver.save(Library.material_from_choice(defaults), path) == OK, "fixture saves non-default mapping and parallax")
	var asset_hash := FileAccess.get_sha256(path)
	var settings := Settings.new()
	settings.values.material_directory = folder
	var previews := Previews.new()
	var panel := MaterialPanel.new()
	preload("res://tests/material_fixtures.gd").use_library(panel)
	panel.references = panel.References.new(folder.path_join("library.json"))
	panel.size = Vector2(780, 800)
	panel.position = Vector2(20, 20)
	root.add_child(panel)
	panel.configure(settings, previews)
	var index := -1
	for i in panel.library.entries.size():
		if panel.library.entries[i].get("path", "") == path: index = i
	check(index >= 0, "saved material appears in library")
	panel._choose(index, false)
	await settle(panel)
	panel.settings_button.button_pressed = true
	check(not panel.quick_parallax.disabled and not panel.quick_parallax.button_pressed, "Height enables quick parallax with saved initial value")
	check(panel.reset_adjustments.disabled and not panel.grid.is_adjusted(index), "saved non-default mapping begins unadjusted")
	panel.albedo_tint.color = SHADE
	panel.quick_parallax.button_pressed = true
	panel._load_placement(Vector2(4, 5), Vector2(0.3, 0.4), true)
	check(panel._changed_settings(true) == PackedStringArray(["Albedo tint", "Scale", "Offset", "Repeat", "Parallax"]), "quick view identifies every modified value")
	check(not panel.grid.is_adjusted(index) and not panel.chosen.source.get_parallax(), "draft preview leaves committed material and tile unchanged")
	panel._apply_placement()
	check(panel.grid.is_adjusted(index) and panel.chosen.source.get_parallax(), "Apply commits parallax and adds adjustment badge")
	check(panel.grid._get_tooltip(panel.grid.adjustment_button_rect(index).get_center()).contains("Parallax"), "badge tooltip identifies the modified values")
	check(panel.grid.get_adjustments(index).scale == Vector2(4, 5), "thumbnail receives applied mapping")
	if DisplayServer.get_name() != "headless":
		panel.settings_button.button_pressed = false
		for frame in 5: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://material-adjustment-badge.png")
		panel.settings_button.button_pressed = true
	var adjusted = panel.chosen.source
	check(adjusted.get_original_source().get_parallax() == false and adjusted._images == adjusted.get_original_source()._images, "parallax/tint variations share original maps and retain original behavior")
	panel.settings_button.button_pressed = false
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = panel.grid.adjustment_button_rect(index).get_center()
	panel.grid._gui_input(event)
	await settle(panel)
	check(panel.settings_button.button_pressed and panel.chosen.source.get_parallax() and panel.albedo_tint.color == SHADE, "clicking gear opens applied quick settings")
	panel.settings_button.button_pressed = false
	var slot: int = panel.grid._slots[index]
	event.position = Vector2(panel.grid.content_left + (slot % panel.grid.columns) * (panel.grid.tile + 8) + panel.grid.tile * 0.5, (slot / panel.grid.columns) * (panel.grid.tile + 8) + panel.grid.tile * 0.5)
	panel.grid._gui_input(event)
	await settle(panel)
	check(not panel.settings_button.button_pressed and panel.chosen.source.get_albedo_tint() == SHADE, "single click selects material without opening quick settings")
	event.double_click = true
	panel.grid._gui_input(event)
	await settle(panel)
	check(panel.settings_button.button_pressed and panel.chosen.source.get_parallax(), "double click opens quick settings and retains applied material settings")
	panel.settings_button.button_pressed = false
	panel._context_requested(index, Vector2(100, 100))
	check(panel.context_menu.get_item_index(8) >= 0 and not panel.context_menu.is_item_disabled(panel.context_menu.get_item_index(8)), "right-click offers quick adjustments")
	panel.context_menu.hide()
	panel._context_action(8)
	await settle(panel)
	check(panel.settings_button.button_pressed, "context shortcut opens quick settings")
	panel._context_requested(0, Vector2(100, 100))
	check(panel.context_menu.is_item_disabled(panel.context_menu.get_item_index(2)) and panel.context_menu.is_item_disabled(panel.context_menu.get_item_index(3)) and not panel.context_menu.is_item_disabled(panel.context_menu.get_item_index(1)), "builtin menu disables reimport/reveal and retains Save Copy")
	panel.context_menu.hide()
	var session := Session.new()
	session.initialize_2d(Vector2i(8, 8))
	var target = session.get_active_target()
	var layer = Payload.create(adjusted, solid(Vector2i(8, 8), Color.WHITE, Image.FORMAT_R8))
	layer.uv_scale = Vector2(4, 5)
	layer.uv_offset = Vector2(0.3, 0.4)
	layer.repeat_texture = true
	var id: String = target.add_material_layer(layer)
	var archive := folder.path_join("paint.gddraw")
	check(Document.save_session(session, archive).ok, "adjusted artwork saves")
	panel.queue_free()
	await process_frame
	var restored := Session.new()
	check(Document.load_into_session(archive, restored).ok, "adjusted artwork reopens")
	var restored_node = restored.get_active_target().find_node(id)
	var restored_source = restored_node.material_payload.get_source()
	check(restored_source.get_parallax() and not restored_source.get_original_source().get_parallax() and restored_source.get_albedo_tint() == SHADE, "reload retains both applied and original parallax plus editable tint")
	panel = MaterialPanel.new()
	preload("res://tests/material_fixtures.gd").use_library(panel)
	panel.references = panel.References.new(folder.path_join("library.json"))
	panel.size = Vector2(780, 800)
	panel.position = Vector2(20, 20)
	root.add_child(panel)
	panel.configure(settings, previews)
	panel.select_layer(restored_node, true)
	panel.settings_button.button_pressed = true
	check(panel.grid.is_adjusted(index) and panel._saved_defaults().scale == Vector2(2, 3), "fresh panel restores badge and actual saved mapping defaults")
	panel.reset_adjustments.pressed.emit()
	check(not panel.quick_parallax.button_pressed and panel.albedo_tint.color == Color.WHITE and panel.draft_placement() == {"scale": Vector2(2, 3), "offset": Vector2(0.1, 0.2), "repeat": false}, "Reset restores exact saved tint, parallax, and mapping as a draft")
	check(panel.grid.is_adjusted(index) and not panel.placement_button.disabled, "reset awaits Apply before clearing badge")
	panel.cancel_button.pressed.emit()
	check(panel.quick_parallax.button_pressed and panel.albedo_tint.color == SHADE, "Cancel restores applied adjustments after reset")
	if DisplayServer.get_name() != "headless":
		for frame in 10: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://quick-material-adjustments.png")
	panel.reset_adjustments.pressed.emit()
	panel._apply_placement()
	check(not panel.grid.is_adjusted(index) and panel.reset_adjustments.disabled and not panel.adjustment_summary.visible, "applying reset clears badge and changed-value summary")
	check(panel.chosen.source == restored_source.get_original_source(), "reset uses the original immutable source")
	panel.set_displacement_action(true, true, "surface-one")
	check(panel.grid.is_adjusted(index) and panel.grid._get_tooltip(panel.grid.adjustment_button_rect(index).get_center()).contains("Displacement disabled"), "surface override marks affected height material and explains its scope")
	check(panel.reset_adjustments.disabled and not panel.surface_displacement.disabled and not panel.surface_displacement.button_pressed, "surface override has its own unchecked control without enabling material reset")
	panel.set_displacement_action(false, false)
	check(not panel.grid.is_adjusted(index) and panel.surface_displacement.disabled, "leaving surface override clears its badge and disables control")
	var newly_saved = adjusted.baked_albedo_tint()
	check(newly_saved.get_original_source() == newly_saved and not newly_saved.has_meta(Source.DEFAULTS_META) and newly_saved.get_parallax(), "saved copy establishes a new baseline for tint and parallax")
	check(not panel.chosen.source.baked_albedo_tint().has_meta(Source.DEFAULTS_META), "mapping-only saved copy also clears old asset provenance")
	panel._choose(0, false)
	check(panel.quick_parallax.disabled, "material with no Height disables quick parallax")
	panel.select_layer(restored_node, false)
	check(panel.quick_parallax.disabled and panel.reset_adjustments.disabled, "locked material layer cannot change parallax or reset")
	check(FileAccess.get_sha256(path) == asset_hash, "adjustments and reset never modify library asset")
	var build := Document._build_archive(session)
	var manifest: Dictionary = JSON.parse_string(build.files[Document.MANIFEST_PATH].get_string_from_utf8())
	for node in manifest.session.paint_targets[0].nodes:
		if node.has("material"): node.material.source.asset_defaults.scale = ["invalid", 1.0]
	build.files[Document.MANIFEST_PATH] = JSON.stringify(manifest).to_utf8_buffer()
	var invalid := folder.path_join("invalid.gddraw")
	write_archive(build.files, invalid)
	check(not Document.load_into_session(invalid, restored).ok, "malformed saved defaults cannot enter a document")
	if DisplayServer.get_name() != "headless":
		panel.editor.open_material(defaults, false)
		for frame in 15: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://material-section-headers.png")
		var field_scroll = panel.editor.find_children("*", "ScrollContainer", true, false)[0]
		field_scroll.scroll_vertical = int(field_scroll.get_v_scroll_bar().max_value)
		for frame in 5: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://material-section-headers-bottom.png")
	panel.queue_free()
	await process_frame
	await layer_parallax()
	await history_keeps_material(folder)
	print("Material adjustments: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)

func layer_parallax() -> void:
	var dock = load("res://addons/GDDraw/gddraw_dock.gd").new()
	root.add_child(dock)
	for frame in 5: await process_frame
	dock._layer_session.initialize_2d(Vector2i(8, 8))
	dock._sync_canvas_to_active_layer()
	dock._canvas.brush_size = 1
	dock._canvas.material_strength = 1.0
	var source = Source.create(Color.WHITE, 1.0, 0.0, {&"heightmap": solid(Vector2i(4, 4), Color(0.6, 0, 0), Image.FORMAT_RF)}, 1.0, {}, false)
	var panel = dock._material_panel
	panel._selection_resolved({"name": "Height material", "source": source}, -1)
	dock._set_material_mode(true)
	stroke(dock, Vector2i(2, 2))
	var target = dock._layer_session.get_active_target()
	var id: String = target.selected_layer_id
	var pixels: PackedByteArray = target.find_node(id).material_payload.get_coverage_copy().get_data()
	panel.quick_parallax.button_pressed = true
	panel._apply_placement()
	check(target.find_node(id).material_payload.get_source().get_parallax(), "quick parallax commits to selected painted layer")
	check(target.find_node(id).material_payload.get_coverage_copy().get_data() == pixels, "quick parallax retains painted coverage")
	dock._undo()
	target = dock._layer_session.get_active_target()
	check(not target.find_node(id).material_payload.get_source().get_parallax() and not panel.quick_parallax.button_pressed, "undo restores layer parallax and quick toggle")
	dock._redo()
	target = dock._layer_session.get_active_target()
	check(target.find_node(id).material_payload.get_source().get_parallax() and panel.quick_parallax.button_pressed, "redo restores applied parallax and quick toggle")
	dock.queue_free()
	await process_frame

func history_keeps_material(folder: String) -> void:
	var dock = load("res://addons/GDDraw/gddraw_dock.gd").new()
	root.add_child(dock)
	for frame in 5: await process_frame
	dock._layer_session.initialize_2d(Vector2i(8, 8))
	dock._sync_canvas_to_active_layer()
	dock._canvas.brush_size = 1
	dock._canvas.material_strength = 1.0
	var first = Source.create(Color.RED)
	var second = Source.create(Color.WHITE, 1.0, 0.0, {&"albedo": solid(Vector2i(4, 4), Color.BLUE), &"heightmap": solid(Vector2i(4, 4), Color(0.6, 0, 0), Image.FORMAT_RF)}, 1.0, {}, false)
	var path := folder.path_join("HistoryPending.res")
	check(ResourceSaver.save(Library.material_from_choice({"name": "Pending material", "source": second}), path) == OK, "history fixture saves a loadable material")
	var panel = dock._material_panel
	panel.library.entries.clear()
	panel.library.entries.append({"name": "First material", "source": first})
	panel.library.entries.append({"name": "Current material", "source": second})
	panel.library.entries.append({"name": "Pending material", "path": path})
	panel.grid.set_entries(panel.library.entries)
	panel._choose(0)
	stroke(dock, Vector2i(2, 2))
	stroke(dock, Vector2i(3, 3))
	var target = dock._layer_session.get_active_target()
	var first_id: String = target.selected_layer_id
	panel._choose(1)
	panel.settings_button.button_pressed = true
	panel.preview_mode.select(1)
	panel.preview_mode.item_selected.emit(1)
	panel.scale_x.value = 3
	panel.albedo_tint.color = SHADE
	panel.quick_parallax.button_pressed = true
	var generation: int = panel.selection._generation
	panel.zoom.set_zoom(2.0)
	panel.channel_preview.pan_offset = Vector2(12, -7)
	dock._set_material_mode(false)
	dock._undo()
	target = dock._layer_session.get_active_target()
	check(target.find_node(first_id).material_payload.get_coverage_copy().get_pixel(3, 3).r == 0 and target.find_node(first_id).material_payload.get_coverage_copy().get_pixel(2, 2).r > 0, "undo changes painted marks on the earlier material")
	check(panel.chosen.name == "Current material" and panel.chosen.source == second and panel.grid.selected_index == 1, "undo preserves the current material and selected library tile")
	check(panel.scale_x.value == 3 and panel.albedo_tint.color == SHADE and panel.quick_parallax.button_pressed and panel.preview_mode.selected == 1, "undo preserves current quick-setting drafts and preview channel")
	check(panel.zoom.value == 2.0 and panel.channel_preview.pan_offset == Vector2(12, -7), "undo retains material preview zoom and pan")
	check(panel.selection._generation == generation and not panel._editing_layer and not dock._material_mode, "undo preserves brush mode and does not restart material selection or edit the historical layer")
	dock._redo()
	target = dock._layer_session.get_active_target()
	check(target.find_node(first_id).material_payload.get_coverage_copy().get_pixel(3, 3).r > 0, "redo restores the earlier material's painted marks")
	check(panel.chosen.source == second and panel.grid.selected_index == 1 and panel.scale_x.value == 3 and panel.preview_mode.selected == 1 and not dock._material_mode, "redo preserves browsing choice, drafts, preview, and Color mode")
	check(panel.zoom.value == 2.0 and panel.channel_preview.pan_offset == Vector2(12, -7), "redo retains material preview zoom and pan")
	dock._set_material_mode(true)
	stroke(dock, Vector2i(4, 4))
	target = dock._layer_session.get_active_target()
	var second_id: String = target.selected_layer_id
	check(second_id != first_id and target.find_node(second_id).material_payload.get_source().get_fingerprint() == second.get_fingerprint(), "next stroke still uses the material chosen before history navigation")
	dock._undo()
	check(panel.chosen.source == second and not panel._editing_layer and dock._layer_session.get_active_target().selected_layer_id == first_id, "undoing layer creation keeps its material as the brush and detaches quick edits from the older layer")
	dock._redo()
	check(panel.chosen.source == second and not panel._editing_layer, "redoing layer creation does not implicitly select its material for layer editing")
	panel._choose(2)
	check(panel.selection_loading, "file-backed material begins a pending selection")
	var pending_generation: int = panel.selection._generation
	dock._undo()
	check(panel.selection_loading and panel.chosen.is_empty() and panel.grid.selected_index == 2 and panel.selection._generation == pending_generation and panel.selection.requested.get("index", -1) == 2, "undo leaves an in-flight material choice running")
	await settle(panel)
	check(panel.chosen.name == "Pending material" and panel.grid.selected_index == 2, "pending choice finishes normally after undo")
	dock._select_paint_layer(target.target_id, first_id)
	check(panel._editing_layer and panel.chosen.source.get_fingerprint() == first.get_fingerprint(), "explicit layer selection still opens that layer's material")
	panel.scale_x.value = 2
	panel._apply_placement()
	panel._choose(1)
	dock._undo()
	check(dock._layer_session.get_active_target().find_node(first_id).material_payload.uv_scale.x == 1 and panel.chosen.source == second and panel.scale_x.value == 1, "undo restores historical placement without replacing a different material's quick settings")
	dock._redo()
	check(dock._layer_session.get_active_target().find_node(first_id).material_payload.uv_scale.x == 2 and panel.chosen.source == second and panel.scale_x.value == 1, "redo restores placement while keeping the browsed material's own values")
	dock._select_paint_layer(target.target_id, first_id)
	dock._undo()
	check(panel._editing_layer and panel.chosen.source.get_fingerprint() == first.get_fingerprint() and panel.scale_x.value == 1, "undo refreshes restored values when editing the same layer")
	var group_id: String = dock._layer_session.add_object_group("Another object")
	var another = dock._layer_session.create_target(group_id, Vector2i(8, 8))
	var mask := solid(Vector2i(8, 8), Color.WHITE, Image.FORMAT_R8)
	var other_id: String = another.add_material_layer(Payload.create(second, mask))
	check(other_id == first_id, "cross-target fixture uses equal layer IDs in different targets")
	var before: Dictionary = dock._layer_session.capture_state()
	dock._select_paint_layer(another.target_id, other_id)
	dock._push_layer_session_state_undo(before)
	dock._undo()
	check(panel.chosen.source == second and not panel._editing_layer and dock._layer_session.active_target_id != another.target_id, "history distinguishes equal layer IDs across targets and preserves the current material")
	dock._redo()
	check(panel.chosen.source == second and not panel._editing_layer, "returning to the other target does not silently rebind material quick edits")
	dock.queue_free()
	await process_frame
