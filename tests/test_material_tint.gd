extends "res://tests/test_material_tools.gd"
const Prepare := preload("res://addons/GDDraw/gddraw_material_paint_prepare.gd")
const Export := preload("res://addons/GDDraw/gddraw_material_export.gd")
const Tint := preload("res://addons/GDDraw/gddraw_albedo_tint.gd")
const SHADE_A := Color(0.8, 0.5, 0.4)
const SHADE_B := Color(0.5, 0.7, 0.9)
const SHADE_C := Color(0.6, 0.9, 0.5)

func near(a: Color, b: Color) -> bool:
	return Vector3(a.r, a.g, a.b).distance_to(Vector3(b.r, b.g, b.b)) < 0.01

func ready_preview(panel) -> void:
	panel._update_preview()
	var deadline := Time.get_ticks_msec() + 20000
	while panel.preview_view._job != null and Time.get_ticks_msec() < deadline: await process_frame
	check(panel.channel_preview.texture != null, "tinted channel preview finishes")

func set_tint(panel, color: Color) -> void:
	panel.albedo_tint.color = color
	panel.albedo_tint.color_changed.emit(color)

func write_archive(files: Dictionary, path: String) -> String:
	var writer := ZIPPacker.new()
	writer.open(path, ZIPPacker.APPEND_CREATE)
	for entry in files:
		writer.start_file(entry)
		writer.write_file(files[entry])
		writer.close_file()
	writer.close()
	return path

func _run() -> void:
	root.gui_embed_subwindows = true
	root.size = Vector2i(1100, 800)
	var maps := {
		&"albedo": solid(Vector2i(4, 2), Color(0.8, 0.6, 0.4)),
		&"roughness": solid(Vector2i(4, 2), Color(0.4, 0, 0), Image.FORMAT_R8),
		&"normal": solid(Vector2i(4, 2), Source.NormalMap.FLAT),
		&"heightmap": solid(Vector2i(4, 2), Color(0.8, 0, 0), Image.FORMAT_RF),
	}
	var base = Source.create(Color.WHITE, 1.0, 0.0, maps, 1.0, {}, false)
	var original: PackedByteArray = base.get_image_copy(&"albedo").get_data()
	var tinted = base.with_albedo_tint(SHADE_A)
	var expected := Tint.color(base.sample(&"albedo", Vector2.ZERO, false), SHADE_A, false)
	check(near(tinted.sample(&"albedo", Vector2.ZERO, false), expected), "tint multiplies albedo in linear color space")
	check(near(tinted.get_image_copy(&"albedo").get_pixel(0, 0), expected), "portable material image includes tint")
	check(near(tinted.sample_region(&"albedo", Vector2i(8, 6), Rect2i(0, 0, 8, 6), Vector2.ONE, Vector2.ZERO, true).get_pixel(2, 2), expected), "regional painting uses the same tinted pixels")
	check(base.get_image_copy(&"albedo").get_data() == original and tinted.get_untinted_source() == base, "variation preserves the immutable original")
	check(tinted.with_albedo_tint(Color.WHITE) == base and tinted.with_albedo_tint(SHADE_B).get_untinted_source() == base, "reset and successive shades start from original pixels")
	check(tinted.get_fingerprint() != base.get_fingerprint() and tinted.with_albedo_tint(SHADE_A) == tinted, "tint changes content identity without redundant variations")
	for channel in [&"roughness", &"normal", &"heightmap"]:
		check(tinted.get_image_copy(channel).get_data() == base.get_image_copy(channel).get_data(), "tint preserves " + str(channel))
	check(not tinted.get_parallax() and tinted.get_displacement() == base.get_displacement(), "height behavior is preserved")
	var flat = Source.create(Color(0.8, 0.6, 0.4)).with_albedo_tint(SHADE_A)
	check(near(flat.get_value(&"albedo"), expected) and near(flat.sample(&"albedo", Vector2.ZERO, true), expected), "constant-only material can be tinted")
	check(base.with_albedo_tint(Color(2, 1, 1)) == null, "invalid tint cannot enter a source")
	var cancelled := Library.Job.new()
	cancelled.cancel()
	check(tinted.get_image_copy(&"albedo", cancelled) == null, "obsolete full-size tint work remains cancellable")
	var folder := "res://tint_fixture/run_%d" % Time.get_ticks_usec()
	var saved := Library.save_new({"source": base, "name": "Skin"}, folder)
	check(saved.ok, "original library fixture saves")
	var file_hash := FileAccess.get_sha256(saved.path)
	var dock = load("res://addons/GDDraw/gddraw_dock.gd").new()
	root.add_child(dock)
	dock.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for frame in 5: await process_frame
	dock._layers_panel_width = 620
	dock._panel_host.set_dock_width(620)
	dock._apply_layers_panel_width()
	dock._layer_session.initialize_2d(Vector2i(16, 12))
	dock._sync_canvas_to_active_layer()
	dock._canvas.brush_size = 1
	dock._canvas.pixel_perfect = true
	dock._canvas.material_strength = 1.0
	var panel = dock._material_panel
	dock._panel_host.activate_panel("materials")
	var choice := {"source": base, "name": "Skin", "path": saved.path, "scale": Vector2.ONE, "offset": Vector2.ZERO, "repeat": true}
	panel._selection_resolved(choice.duplicate(), 0)
	panel.settings_button.button_pressed = true
	check(panel.albedo_tint.color == Color.WHITE and panel.reset_tint.disabled, "quick tint begins at neutral white")
	panel.preview_mode.select(1)
	panel.preview_mode.item_selected.emit(1)
	set_tint(panel, SHADE_A)
	await ready_preview(panel)
	check(near(panel.channel_preview.texture.get_image().get_pixel(0, 0), expected) and panel.chosen.source == base, "picker previews tint without committing brush or asset")
	panel._restore_placement()
	check(panel.albedo_tint.color == Color.WHITE and panel.chosen.source == base, "Cancel discards draft tint")
	set_tint(panel, SHADE_A)
	panel._apply_placement()
	check(panel.chosen.source.get_albedo_tint() == SHADE_A and panel.placement_button.disabled, "Apply commits brush tint")
	panel.preview_mode.select(0)
	panel.preview_mode.item_selected.emit(0)
	panel.preview_mode.select(1)
	panel.preview_mode.item_selected.emit(1)
	await ready_preview(panel)
	check(near(panel.channel_preview.texture.get_image().get_pixel(0, 0), expected), "opening Albedo after applying tint prepares the correct full-size map")
	stroke(dock, Vector2i(2, 2))
	var target = dock._layer_session.get_active_target()
	var first: String = target.selected_layer_id
	check(target.find_node(first).material_payload.get_source().get_albedo_tint() == SHADE_A, "new strokes carry committed tint")
	panel._selection_resolved(choice.duplicate(), 0)
	set_tint(panel, SHADE_B)
	panel._apply_placement()
	stroke(dock, Vector2i(5, 2))
	target = dock._layer_session.get_active_target()
	var second: String = target.selected_layer_id
	check(second != first and target.find_node(first).material_payload.get_source().get_albedo_tint() == SHADE_A, "changing brush shade creates another layer and retains earlier strokes")
	dock._select_paint_layer(target.target_id, first)
	check(panel.albedo_tint.color == SHADE_A, "layer selection restores its tint")
	var coverage: PackedByteArray = target.find_node(first).material_payload.get_coverage_copy().get_data()
	set_tint(panel, SHADE_C)
	panel._apply_placement()
	check(target.find_node(first).material_payload.get_source().get_albedo_tint() == SHADE_C and target.find_node(first).material_payload.get_coverage_copy().get_data() == coverage, "Apply recolors selected layer while retaining coverage")
	check(target.find_node(second).material_payload.get_source().get_albedo_tint() == SHADE_B, "other material layers retain their shades")
	dock._undo()
	target = dock._layer_session.get_active_target()
	check(target.find_node(first).material_payload.get_source().get_albedo_tint() == SHADE_A, "undo restores previous tint")
	dock._redo()
	target = dock._layer_session.get_active_target()
	check(target.find_node(first).material_payload.get_source().get_albedo_tint() == SHADE_C, "redo restores edited tint")
	panel.reset_tint.pressed.emit()
	check(panel.albedo_tint.color == Color.WHITE and not panel.placement_button.disabled, "reset-to-white offers a reversible draft")
	panel._restore_placement()
	target.set_node_locked(first, true)
	dock._select_paint_layer(target.target_id, first)
	check(panel.albedo_tint.disabled and panel.placement_button.disabled, "locked layers reject tint edits")
	target.set_node_locked(first, false)
	dock._select_paint_layer(target.target_id, first)
	var channels: Dictionary = target.composite_channels()
	var document := folder.path_join("skin.gddraw")
	check(Document.save_session(dock._layer_session, document).ok, "tinted artwork saves")
	var restored := Session.new()
	restored.initialize_2d(Vector2i(16, 12))
	check(Document.load_into_session(document, restored).ok, "tinted artwork reloads")
	var restored_target = restored.get_active_target()
	var restored_source = restored_target.find_node(first).material_payload.get_source()
	check(restored_source.get_albedo_tint() == SHADE_C and restored_source.with_albedo_tint(Color.WHITE).get_image_copy(&"albedo").get_data() == original, "reload retains editable tint and original texture")
	check(restored_source.get_untinted_source() == restored_target.find_node(second).material_payload.get_source().get_untinted_source(), "reloaded shade variations share the original source")
	for channel in Source.CHANNELS:
		check(restored_target.composite_channels()[channel].get_data() == channels[channel].get_data(), "archive preserves exact " + str(channel))
	var build: Dictionary = Document._build_archive(dock._layer_session)
	var manifest: Dictionary = JSON.parse_string(build.files[Document.MANIFEST_PATH].get_string_from_utf8())
	check(manifest.format_version == 10, "editable tints declare the new document version")
	manifest.format_version = 9
	build.files[Document.MANIFEST_PATH] = JSON.stringify(manifest).to_utf8_buffer()
	check(not Document.load_into_session(write_archive(build.files, folder.path_join("wrong_version.gddraw")), restored).ok, "older document versions cannot silently discard tint")
	manifest.format_version = 10
	for node in manifest.session.paint_targets[0].nodes:
		if node.has("material"): node.material.source.albedo_tint = [1.0, 1.0, 1.0, 0.5]
	build.files[Document.MANIFEST_PATH] = JSON.stringify(manifest).to_utf8_buffer()
	check(not Document.load_into_session(write_archive(build.files, folder.path_join("invalid_tint.gddraw")), restored).ok, "malformed tint metadata is rejected")
	var export_path := folder.path_join("painted.tres")
	var pending := Export.write_textures(target, export_path, [], true)
	check(pending.status == "ok", "tinted artwork stages portable textures")
	if pending.status == "ok":
		var textures := {}
		for channel in Source.CHANNELS: textures[channel] = ImageTexture.create_from_image(pending.images[channel])
		var finished := Export.finish(target, [], pending, textures, null, true)
		check(finished.status == "ok", "portable tinted material saves")
		if finished.status == "ok":
			var output: Image = finished.material.albedo_texture.get_image()
			var matches := true
			for y in output.get_height():
				for x in output.get_width():
					var expected_pixel: Color = channels.albedo.get_pixel(x, y)
					var actual: Color = output.get_pixel(x, y)
					# Empty canvas pixels use transparent white, exported images
					# use transparent black. Compare visible color and all alpha.
					if actual.a != expected_pixel.a or (actual.a > 0 and actual != expected_pixel): matches = false
			check(matches, "exported material renders the tinted albedo without GDDraw")
	check(FileAccess.get_sha256(saved.path) == file_hash and base.get_image_copy(&"albedo").get_data() == original, "painting and exporting never rewrite the library material or original pixels")
	if DisplayServer.get_name() != "headless":
		await ready_preview(panel)
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://quick-albedo-tint.png")
	dock.queue_free()
	await process_frame
	print("Material tint: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)
