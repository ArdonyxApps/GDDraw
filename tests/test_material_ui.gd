extends "res://tests/test_material_tools.gd"
const MaterialPanel :=  preload("res://addons/GDDraw/gddraw_material_panel.gd")
const Grid := preload("res://addons/GDDraw/gddraw_material_grid.gd")

class Settings extends RefCounted:
	var values := {}
	func get_project_metadata(_section, key, fallback): return values.get(key, fallback)
	func set_project_metadata(_section, key, value): values[key] = value

class Previews extends RefCounted:
	var requests: Array[Dictionary] = []
	func queue_resource_preview(path, receiver, method, data):
		requests.append({"path": path, "receiver": weakref(receiver), "method": method, "data": data})
	func queue_edited_resource_preview(_resource, receiver, method, data):
		queue_resource_preview("", receiver, method, data)
	func finish(texture: Texture2D):
		var request: Dictionary = requests.pop_front()
		var receiver = request.receiver.get_ref()
		if receiver: receiver.call(request.method, request.path, texture, null, request.data)

func _run() -> void:
	await library_and_editor()
	await search_workflow()
	await preview_budget()
	await preview_preferences_and_reuse()
	await dock_workflow()
	print("Material UI: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)

func library_and_editor() -> void:
	var folder := "res://material_ui_fixture/run_%d" % Time.get_ticks_usec()
	var panel := MaterialPanel.new()
	preload("res://tests/material_fixtures.gd").use_library(panel)
	root.add_child(panel)
	var settings := Settings.new()
	settings.values["material_directory"] = folder
	panel.configure(settings)
	for view in [panel, panel.editor]:
		check(view.scale_link.button_pressed and not view.offset_link.button_pressed, "scale starts linked and offset starts independent")
		view.scale_link.button_pressed = false
		view.scale_x.value = 2
		view.scale_y.value = 4
		view.scale_link.button_pressed = true
		check(view.scale_x.value == 2 and view.scale_y.value == 4, "linking does not change mapping")
		view.scale_x.value = 3
		check(view.scale_y.value == 6, "linked scale preserves nonuniform proportions")
		view.scale_y.value = 2
		check(view.scale_x.value == 1, "linked scale works from Y")
		view.scale_link.button_pressed = false
		view.scale_x.value = 0
		view.scale_y.value = 0
		view.scale_link.button_pressed = true
		view.scale_x.value = 1
		check(view.scale_y.value == 1, "zero scale can recover while linked")
		view.offset_x.value = -1
		view.offset_y.value = 2
		view.offset_link.button_pressed = true
		view.offset_y.value = 3
		check(view.offset_x.value == 0, "linked offsets use matching deltas across zero")
		view.offset_link.button_pressed = false
		view.offset_x.value = -2
		check(view.offset_y.value == 3, "unlinked offsets remain independent")
	panel._load_placement(Vector2(2, 3), Vector2.ZERO, true)
	panel.scale_x.value = 4
	check(panel.scale_y.value == 6, "loading another mapping refreshes linked proportions")
	panel.scale_link.button_pressed = false
	panel._load_placement(Vector2.ONE, Vector2.ZERO, true)
	panel.editor.reset_session()
	check(panel.editor.scale_link.button_pressed and not panel.editor.offset_link.button_pressed, "new import restores linked scale and independent offset")
	check(panel.editor.texture_size.link.custom_minimum_size == Vector2(20, 20) and panel.editor.texture_size.link.get_theme_constant("icon_max_width") == 16, "texture size uses compact link control")
	check(panel.folder == folder, "library folder comes from settings")
	panel._menu_action(12)
	check(settings.values.material_tile_size == 2, "tile size persists")
	panel._choose(1)
	var original: String = panel.chosen.source.get_fingerprint()
	panel.editor.popup_centered(Vector2i(760, 540))
	await process_frame
	await process_frame
	check(panel.editor.size.y <= 600, "new material dialog fits controls and preview without runaway minimum size")
	panel.editor.color.color = Color.RED
	panel.editor.hide()
	check(panel.chosen.source.get_fingerprint() == original, "canceling authoring leaves next-stroke material unchanged")
	panel.scale_x.value = 3
	check(panel.placement().scale == Vector2.ONE, "draft placement does not affect painting")
	panel._restore_placement()
	check(panel.scale_x.value == 1, "Cancel restores placement")
	panel.scale_x.value = 2
	panel._apply_placement()
	check(panel.placement().scale == Vector2(2, 1), "Apply changes next-stroke placement")
	panel.editor.title_edit.text = "Painted copper"
	panel.editor.color.color = Color(0.8, 0.3, 0.1)
	panel.editor.metallic.value = 0.7
	panel.editor.roughness.value = 0.5
	panel.editor.textures[&"roughness"] = ImageTexture.create_from_image(solid(Vector2i(3, 2), Color(0.1, 0.5, 0.9)))
	panel.editor.selectors[&"roughness"].select(1)
	panel.editor._create()
	await wait_task(panel.editor.task)
	check(panel.chosen.name == "Painted copper" and panel.chosen.has("path"), "Create saves and selects a library material")
	var saved := Library.resolve(ResourceLoader.load(panel.chosen.path, "StandardMaterial3D", ResourceLoader.CACHE_MODE_IGNORE))
	check(saved.ok, "created resource reloads")
	for channel in Source.CHANNELS:
		check(saved.source.sample_region(channel, Vector2i(7, 5), Rect2i(0, 0, 7, 5), Vector2.ONE, Vector2.ZERO, false).get_data() == panel.chosen.source.sample_region(channel, Vector2i(7, 5), Rect2i(0, 0, 7, 5), Vector2.ONE, Vector2.ZERO, false).get_data(), "saved maps, factors and selectors preserve rendered " + str(channel))
	check(absf(saved.source.sample(&"roughness", Vector2.ZERO, false).r - 0.25) < 0.01, "scalar texture retains selected channel and factor")
	var bytes := FileAccess.get_file_as_bytes(panel.chosen.path)
	panel.editor._create()
	await wait_task(panel.editor.task)
	check(FileAccess.get_file_as_bytes(panel.chosen.path) == bytes and panel.editor.notice.text.contains("exists"), "Create refuses to overwrite an existing material")
	check(not Library.save_new(panel.chosen, "res://addons/GDDraw/materials").ok, "plugin assets cannot be overwritten")
	var library := Library.new()
	library.scan(folder, PackedStringArray([folder]))
	check(library.entries.size() == 1, "overlapping scan roots are deduplicated")
	var bundled := folder.path_join("bundle")
	DirAccess.make_dir_recursive_absolute(bundled)
	ResourceSaver.save(StandardMaterial3D.new(), bundled.path_join("bundled.tres"))
	library.scan(folder.path_join("missing"), PackedStringArray([bundled]))
	check(library.entries.size() == 1 and library.entries[0].path.ends_with("bundled.tres"), "additional root works with a missing primary folder")
	panel._choose(1)
	check(panel.chosen.source.get_fingerprint() == original, "authoring did not mutate built-in material")
	panel.queue_free()
	await process_frame

func search_workflow() -> void:
	var panel := MaterialPanel.new()
	preload("res://tests/material_fixtures.gd").use_library(panel)
	root.add_child(panel)
	panel.configure(null)
	panel._choose(0)
	var source = panel.chosen.source
	panel.search.text = "  PoLiShEd  "
	panel.search.text_changed.emit(panel.search.text)
	check(panel.grid.visible_indices == [1], "search matches names regardless of case or surrounding spaces")
	check(panel.chosen.source == source, "search preserves the active painting material")
	check(panel.grid._get_tooltip(Vector2(panel.grid.content_left + 5, 5)).begins_with("Polished metal"), "filtered tile tooltip uses the library entry")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = Vector2(panel.grid.content_left + 5, 5)
	panel.grid._gui_input(click)
	check(panel.chosen.name == "Polished metal" and panel.grid.selected_index == 1, "filtered tile selects the correct original library entry")
	panel.search.text = "no matching material"
	panel.search.text_changed.emit(panel.search.text)
	check(panel.grid.visible_indices.is_empty() and panel.chosen.name == "Polished metal", "empty results preserve the selected material")
	panel.rescan()
	check(panel.grid.visible_indices.is_empty(), "refresh retains the search filter")
	panel._choose(1)
	panel.search.clear()
	panel.search.text_changed.emit("")
	check(panel.grid.visible_indices.size() == panel.library.entries.size() and panel.grid.selected_index == 1, "clearing search restores the library and selected tile")
	panel.queue_free()
	await process_frame

func preview_budget() -> void:
	var panel := MaterialPanel.new()
	preload("res://tests/material_fixtures.gd").use_library(panel)
	panel.size = Vector2(270, 430)
	root.add_child(panel)
	var previews := Previews.new()
	panel.configure(null, previews)
	var entries: Array[Dictionary] = []
	for i in range(200): entries.append({"name": "Material %d" % i, "path": "res://dummy_%d.tres" % i})
	panel.grid.set_entries(entries)
	await process_frame
	await process_frame
	panel.grid._refresh()
	check(previews.requests.size() == Grid.MAX_PENDING, "preview requests are bounded")
	check(panel.grid.wanted.size() < entries.size(), "only visible rows and buffer are considered")
	var old_generation: int = panel.grid.generation
	panel.grid.set_entries(entries)
	var icon := ImageTexture.create_from_image(solid(Vector2i(16, 16), Color.WHITE))
	previews.finish(icon)
	check(panel.grid.generation > old_generation and panel.grid.cache.is_empty(), "obsolete preview callback cannot populate refreshed grid")
	for i in range(30):
		if not previews.requests.is_empty(): previews.finish(icon)
	check(panel.grid.cache.size() <= Grid.MAX_CACHED, "thumbnail cache is bounded")
	var generation: int = panel.grid.generation
	panel.grid.invalidate_preview(entries[0].path)
	check(panel.grid.generation > generation and not panel.grid.cache.has(0), "changed resources invalidate thumbnails and old pending results")
	panel.scroll.scroll_vertical = 3000
	panel.grid._refresh()
	check(not panel.grid.cache.is_empty(), "recent offscreen thumbnails remain cached")
	for row in range(0, 70, 7):
		panel.scroll.scroll_vertical = row * 112
		panel.grid._refresh()
		for request in range(100):
			if previews.requests.is_empty(): break
			previews.finish(icon)
	check(panel.grid._thumbnails.size() == Grid.MAX_CACHED, "scrolling fills but never exceeds the shared LRU budget")
	panel.hide()
	check(not panel.grid.cache.is_empty() and panel.grid.wanted.is_empty(), "hiding the panel retains thumbnails and stops new requests")
	panel.queue_free()
	await process_frame
	while not previews.requests.is_empty(): previews.finish(icon)

func preview_preferences_and_reuse() -> void:
	var panel := MaterialPanel.new()
	preload("res://tests/material_fixtures.gd").use_library(panel)
	var previews := Previews.new()
	var settings := Settings.new()
	panel.configure(settings, previews)
	panel.size = Vector2(470, 580)
	root.add_child(panel)
	await process_frame
	await process_frame
	var icon := ImageTexture.create_from_image(solid(Vector2i(16, 16), Color.WHITE))
	for request in 20:
		if previews.requests.is_empty(): break
		previews.finish(icon)
	check(panel.grid.cache.has(0), "initial material thumbnail is cached")
	var saved: Texture2D = panel.grid.cache.get(0)
	panel.settings_button.button_pressed = true
	panel.settings_button.button_pressed = false
	check(panel.grid.cache.get(0) == saved and previews.requests.is_empty(), "quick settings round trip reuses thumbnails without new requests")
	panel._menu_action(21)
	check(settings.values.material_preview_shape == 1 and panel.selected_preview.preview_shape == 1, "menu shape persists and updates panel preview surfaces")
	for request in 20:
		if previews.requests.is_empty(): break
		previews.finish(icon)
	panel._menu_action(20)
	check(panel.grid.cache.get(0) == saved and previews.requests.is_empty(), "returning to a cached shape reuses its thumbnail")
	var generation: int = panel.grid.generation
	var preferences: Dictionary = settings.values.duplicate()
	panel.editor.open_new()
	check(panel.editor.preview.preview_shape == 0 and panel.editor.preview.preview_lights == 1, "new material inherits current panel preview options")
	panel.editor.preview.set_preview_options(3, 3, true)
	check(panel.editor.preview.preview_shape == 3 and panel.editor.preview.preview_lights == 3, "authoring preview changes locally")
	check(panel.grid.preview_shape == 0 and panel.selected_preview.preview_shape == 0 and panel.grid.preview_lights == 1 and panel.selected_preview.preview_lights == 1, "authoring preview leaves panel previews unchanged")
	check(settings.values == preferences, "authoring preview does not persist library preferences")
	check(panel.grid.generation == generation and panel.grid.cache.get(0) == saved and previews.requests.is_empty(), "authoring preview keeps cached thumbnails without regeneration")
	panel.editor.hide()
	panel.editor.open_new()
	check(panel.editor.preview.preview_shape == 0 and panel.editor.preview.preview_lights == 1, "reopening discards local preview choices")
	panel.editor.hide()
	panel._menu_action(23)
	panel._menu_action(30)
	panel._menu_action(31)
	check(panel.grid.preview_lights == 2 and not panel.selected_preview._lights[0].visible and panel.selected_preview._lights[1].visible, "top and bottom lights are independently toggleable")
	panel.editor.open_material(panel.library.entries[0], false)
	check(panel.editor.preview.preview_shape == 3 and panel.editor.preview.preview_lights == 2, "material authoring inherits updated panel defaults")
	panel.editor.preview.set_preview_options(1, 1, true)
	check(panel.grid.preview_shape == 3 and panel.grid.preview_lights == 2, "material authoring keeps local options isolated")
	panel.editor.hide()
	check(panel.menu.get_popup().is_item_checked(panel.menu.get_popup().get_item_index(23)), "menu marks selected preview object")
	var material := StandardMaterial3D.new()
	panel.selected_preview.show_material(material)
	panel.selected_preview.set_preview_options(2, 0, true)
	check(panel.selected_preview.sphere.mesh is PlaneMesh and panel.selected_preview.pending == material, "changing preview geometry preserves the authored material")
	panel.hide()
	while not previews.requests.is_empty(): previews.finish(icon)
	check(not panel.grid._thumbnails.is_empty(), "in-flight thumbnails are retained even when completed while hidden")
	check(0 in panel.grid.preview_indices(), "hidden cached variants remain eligible for dependency invalidation")
	panel.grid.entries[0]["path"] = "res://mock_material.tres"
	panel.grid.invalidate_preview("res://mock_material.tres")
	for key: String in panel.grid._thumbnails:
		check(int(key.get_slice(":", 3)) != 0, "resource edits invalidate every cached shape and lighting variant")
	panel.configure(settings, previews)
	check(panel.grid.preview_shape == 2 and panel.grid.preview_lights == 0, "saved shape and light preferences restore together")
	panel.free()

func dock_workflow() -> void:
	var dock = load("res://tests/material_test_dock.gd").new()
	root.add_child(dock)
	await process_frame
	dock._layer_session.initialize_2d(Vector2i(16, 16))
	dock._sync_canvas_to_active_layer()
	var panel = dock._material_panel
	panel._choose(1)
	check(dock._material_mode_button.button_pressed, "material selection updates one-click toggle")
	check(not panel.description.visible, "library selection has no redundant next-stroke line")
	var chosen_source = panel.chosen.source
	for background in [false, true]:
		panel._choose(1)
		dock._palette_panel.color_requested.emit(Color.RED, background)
		check(not dock._material_mode and not dock._canvas.material_paint_mode and not dock._material_mode_button.button_pressed, "palette color selection switches the toolbar and canvas to Color")
		check((dock._canvas.background_color if background else dock._canvas.brush_color) == Color.RED, "palette selection still assigns the requested foreground/background color")
	dock._record_recent_color(Color.BLUE)
	panel._choose(1)
	dock._recent_colors_row.get_child(0).pressed.emit()
	check(not dock._material_mode and not dock._material_strength_control.visible and dock._canvas.brush_color == Color.BLUE, "recent color click switches to Color and hides Material strength")
	check(panel.chosen.source.get_fingerprint() == chosen_source.get_fingerprint(), "color selection preserves the chosen material for later use")
	panel._choose(1)
	check(dock._material_mode and dock._canvas.material_paint_mode and dock._material_mode_button.button_pressed, "selecting a material switches back to Material")
	dock._material_strength.value = 40
	check(is_equal_approx(dock._canvas.material_strength, 0.4), "toolbar Strength percentage controls material coverage")
	dock._material_mode_button.button_pressed = false
	check(not dock._material_mode, "one click switches to Color")
	check(not dock._material_strength_control.visible, "Color mode hides Material strength")
	dock._material_mode_button.button_pressed = true
	check(dock._material_mode, "one click switches to Material")
	check(dock._material_strength.value == 40, "mode switching retains material strength")
	for tool in [dock._canvas.ToolMode.BRUSH, dock._canvas.ToolMode.ERASER, dock._canvas.ToolMode.FILL]:
		dock._select_tool(tool)
		check(dock._material_mode_control.visible, "toggle available on supported tool")
		check(dock._material_strength_control.visible, "Strength available for Material brush, eraser and fill")
	dock._select_tool(dock._canvas.ToolMode.BRUSH)
	var before: PackedByteArray = dock._canvas.get_display_image_reference().get_data()
	panel.settings_button.button_pressed = true
	check(panel.selected_preview.pending != null and panel.selected_preview.pending.metallic == 1.0, "settings sphere shows selected material")
	var sphere_material: Material = panel.selected_preview.pending
	panel._update_preview()
	check(panel.selected_preview.pending == sphere_material, "unchanged settings reuse sphere material")
	check(panel.preview_mode.selected == 0 and panel.selected_preview.visible and not panel.channel_preview.visible, "default preview shows only the material sphere")
	check(panel.preview_mode.item_count == 1, "constant-only material offers no file channels")
	var maps := {}
	for channel in Source.CHANNELS:
		maps[channel] = solid(Vector2i(8, 4), chosen_source.sample(channel, Vector2.ZERO, false), Image.FORMAT_RF if channel == &"heightmap" else (Image.FORMAT_RGBAF if channel == &"emission" else (Image.FORMAT_R8 if channel in Source.SCALAR_CHANNELS else Image.FORMAT_RGBA8)))
	chosen_source = Source.create(Color.WHITE, 1.0, 1.0, maps)
	panel.chosen.source = chosen_source
	panel._sphere_key = ""
	panel._update_preview()
	panel.preview_mode.select(3)
	panel.preview_mode.item_selected.emit(3)
	check(not panel.selected_preview.visible and panel.channel_preview.visible and panel.scale_x.is_visible_in_tree(), "channel replaces sphere while placement settings remain visible")
	check(panel.selected_preview.pending == null and panel.selected_preview.viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED, "channel mode releases the sphere material and stops rendering")
	check(panel.channel_preview.texture != null, "selected material channel has a preview")
	var channel_texture: Texture2D = panel.channel_preview.texture
	panel._update_preview()
	check(panel.channel_preview.texture == channel_texture, "unchanged channel previews reuse their texture")
	check(dock._material_channel == &"albedo" and dock._canvas.get_display_image_reference().get_data() == before, "channel inspection leaves 2D canvas unchanged")
	check(panel.preview_mode.item_count == Source.CHANNELS.size() + 1, "preview dropdown contains every assigned texture channel")
	for index in [4, 5, 6]:
		panel.preview_mode.select(index)
		panel.preview_mode.item_selected.emit(index)
		var channel_name: StringName = panel.preview_mode.get_selected_metadata()
		check(channel_name in [&"normal", &"ao", &"heightmap"] and panel.channel_preview.texture.get_image().get_pixel(0, 0).r == chosen_source.sample(channel_name, Vector2.ZERO, false).r, "detail dropdown shows the selected material channel")
	panel.preview_mode.select(0)
	panel.preview_mode.item_selected.emit(0)
	check(panel.selected_preview.visible and not panel.channel_preview.visible and panel.selected_preview.pending.metallic == 1.0, "switching back restores the sphere in the same preview area")
	dock._canvas.brush_size = 1
	dock._canvas.pixel_perfect = true
	stroke(dock, Vector2i(2, 2))
	var target = dock._layer_session.get_active_target()
	var node = target.get_selected_layer()
	var coverage: PackedByteArray = node.material_payload.get_coverage_copy().get_data()
	dock._panel_host.activate_panel("layers")
	dock._select_paint_layer(target.target_id, node.id)
	check(dock._panel_host.is_panel_active("layers") and dock._material_mode, "material layer selection keeps Layers visible while restoring material controls")
	dock._panel_host.activate_panel("materials")
	check(absf(node.material_payload.get_coverage_copy().get_pixel(2, 2).r - 0.4) < 0.01, "toolbar Strength affects actual painted coverage")
	check(panel._editing_layer and panel.settings_button.tooltip_text.begins_with("Layer:"), "settings tooltip identifies selected layer")
	panel.scale_x.value = 4
	panel._apply_placement()
	check(node.material_payload.uv_scale.x == 4 and node.material_payload.get_coverage_copy().get_data() == coverage, "Apply changes layer placement without coverage changes")
	dock._undo()
	target = dock._layer_session.get_active_target()
	check(target.get_selected_layer().material_payload.uv_scale.x == 1, "placement Apply is undoable")
	panel._choose(0)
	check(panel.selected_preview.pending.metallic == 0.0, "settings sphere follows changed material selection")
	check(not panel._editing_layer and panel.settings_button.tooltip_text.begins_with("Material:"), "library choice targets next material without a redundant label")
	panel._menu_action(3)
	check(target.get_selected_layer().material_payload.get_source().get_value(&"metallic") == 0, "menu replacement updates selected layer")
	panel.select_layer(target.get_selected_layer(), false)
	check(panel.menu.get_popup().is_item_disabled(panel.menu.get_popup().get_item_index(3)), "locked layer disables replacement")
	panel.settings_button.button_pressed = false
	check(panel.selected_preview.pending == null and panel.selected_preview.viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED, "closing settings releases preview material and stops rendering")
	dock.queue_free()
	await process_frame


func wait_task(task) -> void:
	var deadline := Time.get_ticks_msec() + 10000
	while task.busy() and Time.get_ticks_msec() < deadline:
		await create_timer(0.01).timeout
	check(not task.busy(), "material background work completes")
