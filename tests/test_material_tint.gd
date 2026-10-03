extends "res://tests/test_material_3d.gd"
const Export := preload("res://addons/GDDraw/gddraw_material_export.gd")
const Session := preload("res://addons/GDDraw/gddraw_layer_session.gd")
const GradientRaster := preload("res://addons/GDDraw/gddraw_gradient.gd")

func _run() -> void:
	await tinted_gesture()
	await black_fill()
	print("Material tint: %d assertions, %d failures" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)

func expected_tint(raw: Image, tint: Color) -> Image:
	var result := raw.duplicate()
	for y in range(raw.get_height()):
		for x in range(raw.get_width()):
			var value := (raw.get_pixel(x, y).srgb_to_linear() * tint.srgb_to_linear()).linear_to_srgb()
			value.a = 1.0
			value = Color(roundi(value.r * 255) / 255.0, roundi(value.g * 255) / 255.0, roundi(value.b * 255) / 255.0, 1)
			result.set_pixel(x, y, value)
	return result

func solid(color: Color) -> Image:
	var result := Image.create_empty(32, 32, false, Image.FORMAT_RGBA8)
	result.fill(color)
	return result

func tinted_gesture() -> void:
	var source := Node3D.new()
	root.add_child(source)
	var atlas := ImageTexture.create_from_image(solid(Color(0.8, 0.7, 0.6, 0.4)))
	var tint := Color(0.35, 0.65, 0.9, 0.2)
	for i in range(2):
		var object := MeshInstance3D.new()
		object.name = "Object%d" % i
		object.mesh = mesh(atlas)
		object.position.x = i * 5
		var material: StandardMaterial3D = object.mesh.surface_get_material(0)
		material.albedo_color = tint
		material.roughness = 0.6
		material.metallic = 0.25
		source.add_child(object)
	var original: StandardMaterial3D = source.get_child(0).get_active_material(0)
	var dock = InputDock.new()
	root.add_child(dock)
	await process_frame
	dock._begin_3d_layer_session(Discovery.new().discover([source], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	dock._on_view_mode_selected(1)
	await process_frame
	var target = dock._layer_session.get_active_target()
	var entry: Dictionary = dock._texture_3d_layer_coordinator.get_preview_entries()[0]
	var members: Array = dock._texture_3d_layer_coordinator.target_members[target.target_id]
	check(Support.inspect_members(members).ok, "opaque tint accepts ignored color alpha")
	check(dock._paint_3d_material.albedo_color == Color(tint.r, tint.g, tint.b, 1), "Color preview retains original RGB tint")
	# Overlapping translucent Color, Gradient and Text content must stay editable.
	var paint_id: String = target.add_paint_layer("Translucent color", solid(Color(0.9, 0.1, 0.3, 0.4)))
	var group_id: String = target.add_group("Existing group")
	var gradient_id: String = target.add_paint_layer("Gradient", solid(Color.TRANSPARENT), group_id)
	var recipe := {"start": [0, 0], "end": [31, 0], "stops": [{"position": 0.0, "color": [0.0, 0.8, 0.2, 0.3]}, {"position": 1.0, "color": [1.0, 0.2, 0.0, 0.6]}], "radial": false, "reverse": false, "opacity": 0.8}
	var mask := solid(Color.WHITE)
	check(target.update_gradient_layer(gradient_id, recipe, mask, GradientRaster.render_recipe(recipe, target.size, mask), Vector2i.ZERO), "editable gradient fixture")
	var text_id: String = target.add_paint_layer("Text", solid(Color(0.2, 0.5, 0.9, 0.2)), group_id)
	var text_recipe := {"text": "Tint", "box": [0, 0, 32, 32], "color": [0.2, 0.5, 0.9, 0.2], "background": [0, 0, 0, 0], "font_size": 12, "rotation": 0, "alignment": 0, "wrapping": 0, "fill": 0}
	check(target.update_text_layer(text_id, text_recipe, solid(Color(0.2, 0.5, 0.9, 0.2)), Vector2i.ZERO), "editable text fixture")
	target.select_layer(gradient_id)
	var raw: Image = target.composite()
	var expected := expected_tint(raw, tint)
	var color_bytes: PackedByteArray = target.find_node(paint_id).image.get_data()
	dock._sync_canvas_to_active_layer()
	dock._canvas.brush_size = 1
	dock._canvas.brush_touch_pixels = true
	dock._canvas.pixel_perfect = true
	dock._canvas.active_tool = Canvas.ToolMode.BRUSH
	dock._material_panel._choose(1)
	dock._set_material_mode(true)
	dock._history.clear()
	var uv := Vector2(0.125, 0.125)
	dock._canvas.material_strength = 0
	dock._on_3d_paint_uv_started(hit(dock, entry, uv))
	dock._on_3d_paint_uv_finished()
	target = dock._layer_session.get_active_target()
	check(target.nodes.size() == 3 and not target.binding.get("material_surface", false), "zero strength leaves original hierarchy")
	dock._canvas.material_strength = 1
	dock._on_3d_paint_uv_started(hit(dock, entry, uv))
	dock._resolve_3d_brush_gesture(true)
	check(not dock._layer_session.get_active_target().binding.get("material_surface", false), "cancel removes tint conversion")
	check(dock._on_3d_paint_uv_started(hit(dock, entry, uv)), "tinted surface brush starts")
	dock._on_3d_paint_uv_finished()
	target = dock._layer_session.get_active_target()
	var wrapper = target.get_albedo_effect_ancestor(gradient_id)
	check(wrapper != null and wrapper.children.size() == 3, "original hierarchy wrapped once")
	check(target.get_node_location(target.selected_layer_id).parent_group_id == "", "new material above tint group")
	check(target.find_node(paint_id).image.get_data() == color_bytes, "raw Color pixels unchanged")
	check(target.find_node(gradient_id).gradient_recipe == recipe and target.find_node(text_id).text_recipe == text_recipe, "Gradient and Text recipes unchanged")
	check(target.composite().get_pixel(12, 12) == expected.get_pixel(12, 12), "unpainted overlapping translucent artwork retains opaque tinted RGB")
	var painted_color: Color = target.composite().get_pixel(4, 4)
	var chosen_color: Color = dock._material_panel.chosen.source.sample(&"albedo", uv, false)
	check(absf(painted_color.r - chosen_color.r) < 0.005 and absf(painted_color.g - chosen_color.g) < 0.005 and absf(painted_color.b - chosen_color.b) < 0.005, "new material receives no scene tint")
	check(dock._paint_3d_material.albedo_color == Color.WHITE, "converted preview uses baked tint once")
	for material in dock._paint_3d_context_material_by_target.values():
		check(material.albedo_color == Color.WHITE, "inactive shared binding uses baked tint once")
	check(original.albedo_color == tint and atlas.get_image().get_pixel(12, 12) == solid(Color(0.8, 0.7, 0.6, 0.4)).get_pixel(12, 12), "scene material and source texture untouched")
	check(dock._history._undo_stack.size() == 1, "conversion and brush one undo action")
	dock._undo()
	target = dock._layer_session.get_active_target()
	check(target.nodes.size() == 3 and target.composite().get_data() == raw.get_data(), "undo restores raw hierarchy and pixels")
	check(dock._paint_3d_material.albedo_color == Color(tint.r, tint.g, tint.b, 1), "undo restores preview tint")
	dock._redo()
	dock._canvas.active_tool = Canvas.ToolMode.ERASER
	dock._on_3d_paint_uv_started(hit(dock, entry, uv))
	dock._on_3d_paint_uv_finished()
	target = dock._layer_session.get_active_target()
	check(target.composite().get_data() == expected.get_data(), "eraser restores original tinted appearance at every pixel")
	var reference: Dictionary = target.composite_channels()
	for name in Export.CHANNELS:
		var preview := MaterialPreview.new().composite(target, Rect2i(Vector2i.ZERO, target.size), name)
		if name != &"albedo": preview.convert(Image.FORMAT_R8)
		check(preview.get_data() == reference[name].get_data(), "preview and reference agree: " + str(name))
	check(absf(reference.roughness.get_pixel(12, 12).r - 0.6) < 0.005 and absf(reference.metallic.get_pixel(12, 12).r - 0.25) < 0.005, "tint does not change scalar channels")
	var region := Rect2i(3, 3, 8, 7)
	check(MaterialPreview.new().composite(target, region, &"albedo").get_data() == expected.get_region(region).get_data(), "regional preview matches full tint composite")
	var fixture := "res://material_tint_fixture/run_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(fixture)
	check(Document.save_session(dock._layer_session, fixture + "/tint.gddraw").ok, "tint archive saves")
	var reopened := Session.new()
	check(Document.load_into_session(fixture + "/tint.gddraw", reopened).ok, "tint archive loads")
	check(reopened.get_active_target().composite().get_data() == expected.get_data(), "archive retains tinted appearance")
	var coordinator := Coordinator.new()
	check(coordinator.restore_session(reopened, null, source).status == "ok", "tinted original scene reattaches")
	coordinator.clear()
	var restored = reopened.get_active_target()
	var restored_wrapper = restored.get_albedo_effect_ancestor(gradient_id)
	var duplicate_id: String = restored.duplicate_node(restored_wrapper.id)
	check(restored.find_node(duplicate_id).albedo_tint == restored_wrapper.albedo_tint, "duplicate retains tint effect")
	var copy := Session.new()
	copy.initialize_2d(target.size)
	var pasted: String = copy.get_active_target().insert_node_state(restored.capture_node_state(restored_wrapper.id))
	check(not pasted.is_empty() and copy.get_active_target().composite_node(pasted).get_data() == expected.get_data(), "clipboard group retains recipes and tint")
	var old_key := Export.content_key(target)
	wrapper = target.get_albedo_effect_ancestor(gradient_id)
	var saved_tint: Color = wrapper.albedo_tint
	wrapper.albedo_tint = Color.RED
	check(Export.content_key(target) != old_key and dock._layer_session.is_layered_dirty(), "tint changes invalidate output and layered fingerprints")
	wrapper.albedo_tint = saved_tint
	var pending := Export.write_textures(target, fixture + "/painted.tres", members)
	check(pending.status == "ok" and pending.images.albedo.get_data() == expected.get_data(), "export bakes original tint exactly once")
	var textures := {}
	for name in Export.CHANNELS: textures[name] = ImageTexture.create_from_image(pending.images[name])
	var result := Export.finish(target, members, pending, textures)
	check(result.status == "ok" and source.get_child(0).get_active_material(0).albedo_color == Color.WHITE, "export assigns white-tint baked material")
	check(source.get_child(1).get_active_material(0) == source.get_child(0).get_active_material(0), "tinted export assigns all matching bindings")
	check(Document.save_session(dock._layer_session, fixture + "/assigned.gddraw").ok, "assigned tint artwork saves")
	check(Document.load_into_session(fixture + "/assigned.gddraw", reopened).ok and coordinator.restore_session(reopened, null, source).status == "ok", "assigned white material reattaches tinted artwork")
	coordinator.clear()
	archive_validation(dock._layer_session, fixture)
	# Opaque scene shaders also sample the RGB of fully transparent canvas pixels.
	var empty := Session.new()
	empty.initialize_2d(Vector2i(4, 4))
	for node in empty.get_active_target().nodes: node.image.fill(Color.TRANSPARENT)
	var empty_expected := expected_tint(empty.get_active_target().composite(), tint)
	var surface: Dictionary = Support.Library.resolve(original)
	surface["key"] = "empty"
	surface["albedo_tint"] = Color(tint.r, tint.g, tint.b, 1)
	var converted := Support.convert(empty.get_active_target(), surface)
	check(converted and empty.get_active_target().composite().get_data() == empty_expected.get_data(), "empty legacy pixels preserve opaque shader RGB")
	check(MaterialPreview.new().composite(empty.get_active_target(), Rect2i(0, 0, 4, 4), &"albedo").get_data() == empty_expected.get_data(), "empty RGB consistent in cached preview and export")
	var expanded := MaterialPreview.new().composite(empty.get_active_target(), Rect2i(-1, -1, 6, 6), &"albedo")
	check(expanded.get_pixel(0, 0).a == 0 and expanded.get_pixel(1, 1).a == 1, "opaque import effect stays inside canvas bounds")
	var invalid_state: Dictionary = empty.get_active_target().capture_state()
	invalid_state.nodes[0].albedo_tint = "red"
	check(not empty.get_active_target().restore_state(invalid_state), "malformed effect rejected before typed state restoration")
	dock.free()
	source.free()
	await process_frame

func archive_validation(session, fixture: String) -> void:
	var build := Document._build_archive(session)
	for defect in ["version", "range", "type", "leaf"]:
		var files: Dictionary = build.files.duplicate(true)
		var manifest: Dictionary = JSON.parse_string(files[Document.MANIFEST_PATH].get_string_from_utf8())
		var group: Dictionary = manifest.session.paint_targets[0].nodes[1]
		match defect:
			"version": manifest.format_version = 5
			"range": group.albedo_tint = [2, 0, 0]
			"type": group.albedo_opaque = "yes"
			"leaf": group.children[1].albedo_tint = [1, 0, 0]; group.children[1].albedo_opaque = true
		files[Document.MANIFEST_PATH] = JSON.stringify(manifest).to_utf8_buffer()
		var path: String = fixture + "/bad-" + defect + ".gddraw"
		var writer := ZIPPacker.new()
		writer.open(path)
		for name in files:
			writer.start_file(name)
			writer.write_file(files[name])
			writer.close_file()
		writer.close()
		check(not Document.load_state(path).ok, "reject invalid tint archive: " + defect)

func black_fill() -> void:
	var object := MeshInstance3D.new()
	var pixels := solid(Color.RED)
	pixels.fill_rect(Rect2i(16, 0, 16, 32), Color.BLUE)
	object.mesh = mesh(ImageTexture.create_from_image(pixels))
	object.mesh.surface_get_material(0).albedo_color = Color.BLACK
	root.add_child(object)
	var dock = InputDock.new()
	root.add_child(dock)
	await process_frame
	dock._begin_3d_layer_session(Discovery.new().discover([object], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	dock._on_view_mode_selected(1)
	await process_frame
	dock._material_panel._choose(1)
	dock._set_material_mode(true)
	dock._canvas.active_tool = Canvas.ToolMode.FILL
	dock._canvas.fill_tolerance = 0
	var entry: Dictionary = dock._texture_3d_layer_coordinator.get_preview_entries()[0]
	dock._on_3d_paint_uv_started(hit(dock, entry, Vector2(0.1, 0.1)))
	check(channel(dock, entry.target_id, &"metallic", Vector2(0.8, 0.1)).r > 0.99, "first Fill matches tinted black across different raw RGB regions")
	dock.free()
	object.free()
	await process_frame
