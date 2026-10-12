extends "res://tests/test_material_tools.gd"
const MaterialPanel := preload("res://addons/GDDraw/gddraw_material_panel.gd")
var folder: String

func _run() -> void:
	folder = "res://selection_fixture/run_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(folder)
	await switching()
	await resident_sources()
	await invalidation()
	await painting_guard()
	await status_layout()
	print("Material selection: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)

func make_entry(title: String, color: Color, side := 128) -> Dictionary:
	var material := StandardMaterial3D.new()
	material.resource_name = title
	material.albedo_texture = ImageTexture.create_from_image(solid(Vector2i(side,side),color))
	material.normal_enabled = true
	material.normal_texture = ImageTexture.create_from_image(solid(Vector2i(side,side),Source.NormalMap.FLAT))
	var path := folder.path_join(title + ".res")
	check(ResourceSaver.save(material,path) == OK,"save selection fixture")
	return {"name":title,"path":path}

func settle(panel) -> void:
	var deadline := Time.get_ticks_msec() + 10000
	while (panel.selection_loading or panel.selection.details_busy() or panel.selection._job or not panel.selection._active.is_empty() or not panel.selection._pending.is_empty()) and Time.get_ticks_msec() < deadline:
		await process_frame
	check(not panel.selection_loading and panel.selection._active.is_empty() and panel.selection._pending.is_empty(),"selection work drains")

func switching() -> void:
	var panel := MaterialPanel.new()
	root.add_child(panel)
	panel.library.entries = [make_entry("red",Color.RED),make_entry("blue",Color.BLUE),make_entry("green",Color.GREEN)]
	panel.grid.set_entries(panel.library.entries)
	var published := []
	panel.material_chosen.connect(func(): published.append(panel.chosen.name))
	panel._choose(0)
	check(panel.selection_loading and panel.chosen.is_empty(),"uncached choice returns before preparation and clears previous brush source")
	panel._choose(1)
	panel._choose(2)
	await settle(panel)
	check(published == ["green"],"rapid queued clicks publish only the last selection")
	var original = panel.chosen.source
	var expected := Library.resolve(ResourceLoader.load(panel.chosen.path,"Material",ResourceLoader.CACHE_MODE_IGNORE_DEEP))
	check(original.get_fingerprint() == expected.source.get_fingerprint(),"async source matches synchronous channels exactly")
	panel._choose(0)
	await settle(panel)
	panel._choose(2)
	check(not panel.selection_loading and panel.chosen.source == original,"revisited material reuses its immutable source immediately")
	panel.chosen["scale"] = Vector2(3,3)
	panel._choose(2)
	check(panel.chosen.scale == Vector2.ONE,"placement edits do not mutate cached library defaults")
	# Two equal-sized sources fit; selecting the third evicts the least recent.
	panel.selection.cache_budget = original.get_memory_size() * 2
	panel._choose(1)
	await settle(panel)
	check(panel.selection.cache_bytes <= panel.selection.cache_budget and panel.selection.cache.size() == 2,"cache respects byte budget")
	check(not panel.selection.cache.has(panel.library.entries[0].path),"least recently used source is evicted")
	check(original.sample(&"albedo",Vector2.ZERO,false) == Color.GREEN,"eviction cannot mutate a source held by painting history")
	panel.selection.cache_budget = 1
	panel.selection.clear_cache()
	panel._choose(0)
	await settle(panel)
	check(panel.selection.cache.is_empty() and not panel.chosen.is_empty(),"oversized source stays usable without entering the cache")
	# Replace an active conversion, then ensure its result cannot publish late.
	panel.library.entries.append(make_entry("large",Color.YELLOW,1024))
	panel._choose(3)
	var deadline := Time.get_ticks_msec() + 10000
	while not panel.selection._job and Time.get_ticks_msec() < deadline: await process_frame
	check(panel.selection._job != null,"exercise cancellation during CPU preparation")
	var count := published.size()
	panel._choose(1)
	_detach_and_attach(panel)
	await settle(panel)
	check(published.slice(count) == ["blue"],"superseded worker cannot overwrite the latest choice across reparenting")
	panel._choose(3)
	panel.selection.invalidate(PackedStringArray([panel.library.entries[3].path]))
	panel.library.entries.append({"name":"builtin","source":Source.create()})
	panel._choose(4)
	await settle(panel)
	check(panel.chosen.name == "builtin" and not panel.selection_loading,"built-in selection cancels invalidated file work immediately")
	panel._choose(3)
	deadline = Time.get_ticks_msec() + 10000
	while not panel.selection._job and Time.get_ticks_msec() < deadline: await process_frame
	check(panel.selection._job != null,"exercise destruction with an active worker")
	panel.free()
	await process_frame
	check(true,"freeing a panel with active work is safe")

func resident_sources() -> void:
	var panel := MaterialPanel.new()
	root.add_child(panel)
	panel.selection.cache_budget = 1
	var entry := make_entry("resident", Color.CORAL)
	panel.library.entries = [entry, {"name": "builtin", "source": Source.create()}]
	panel._choose(0)
	await settle(panel)
	var held_source = panel.chosen.source # Represents ownership by a layer/history.
	panel._choose(1)
	panel._choose(0)
	check(not panel.selection_loading and panel.chosen.source == held_source, "evicted source still owned by artwork is immediately reusable")
	check(panel.selection.cache_bytes == 0 and panel.selection.cache.is_empty(), "weak reuse does not enlarge the strong cache budget")
	panel._choose(1)
	panel.selection.invalidate(PackedStringArray([entry.path]))
	panel._choose(0)
	check(panel.selection_loading, "reimport invalidates even externally owned sources")
	await settle(panel)
	check(panel.chosen.source != held_source, "invalidated resident source is rebuilt")
	var weak_source = weakref(panel.chosen.source)
	panel._choose(1)
	await process_frame
	check(weak_source.get_ref() == null, "weak metadata does not retain unused maps")
	panel._choose(0)
	check(panel.selection_loading, "released maps load normally")
	await settle(panel)
	panel.selection.clear_cache()
	check(panel.selection._resident.is_empty(), "explicit refresh clears weak metadata")
	panel.free()


func _detach_and_attach(panel) -> void:
	root.remove_child(panel)
	root.add_child(panel)

func invalidation() -> void:
	var panel := MaterialPanel.new()
	root.add_child(panel)
	var image_path := folder.path_join("external.res")
	var texture := ImageTexture.create_from_image(solid(Vector2i(8,8),Color.RED))
	ResourceSaver.save(texture,image_path)
	texture.take_over_path(image_path)
	var material := StandardMaterial3D.new()
	material.albedo_texture = texture
	var path := folder.path_join("external_material.tres")
	ResourceSaver.save(material,path)
	panel.library.entries = [{"name":"external","path":path}]
	panel._choose(0)
	await settle(panel)
	check(panel.chosen.source.sample(&"albedo",Vector2.ZERO,false) == Color.RED,"external texture loaded")
	var replacement := ImageTexture.create_from_image(solid(Vector2i(8,8),Color.BLUE))
	ResourceSaver.save(replacement,image_path)
	panel._material_files_changed(PackedStringArray([image_path]))
	check(panel.selection_loading and panel.chosen.is_empty(),"texture reimport invalidates active source immediately")
	await settle(panel)
	check(panel.chosen.source.sample(&"albedo",Vector2.ZERO,false) == Color.BLUE,"reload bypasses stale dependency resources")
	check(texture.get_image().get_pixel(0,0) == Color.RED,"independent loading leaves existing scene texture resources untouched")
	material.albedo_color = Color(0.5,0.5,0.5)
	material.resource_name = "changed material with a different file length"
	ResourceSaver.save(material,path)
	panel._choose(0)
	check(panel.selection_loading,"changed material file invalidates cache without an editor signal")
	await settle(panel)
	check(panel.chosen.source.sample(&"albedo",Vector2.ZERO,false).b < 0.6,"edited material settings are re-resolved")
	panel.folder = folder
	panel.rescan()
	check(panel.selection_loading,"explicit Refresh rebuilds the selected library source")
	await settle(panel)
	check(panel.chosen.path == path,"Refresh keeps the requested material selected")
	var atlas := AtlasTexture.new()
	atlas.atlas = texture
	atlas.region = Rect2(0,0,4,4)
	var atlas_path := folder.path_join("atlas.res")
	ResourceSaver.save(atlas,atlas_path)
	atlas.take_over_path(atlas_path)
	material.albedo_texture = atlas
	material.albedo_color = Color.WHITE
	var wrapped_path := folder.path_join("wrapped.tres")
	ResourceSaver.save(material,wrapped_path)
	panel.library.entries.append({"name":"wrapped","path":wrapped_path})
	panel._choose(panel.library.entries.size()-1)
	await settle(panel)
	ResourceSaver.save(ImageTexture.create_from_image(solid(Vector2i(8,8),Color.GREEN)),image_path)
	panel._material_files_changed(PackedStringArray([image_path]))
	check(panel.selection_loading,"nested texture dependencies invalidate cached sources")
	await settle(panel)
	check(panel.chosen.source.sample(&"albedo",Vector2.ZERO,false) == Color.GREEN,"wrapped texture reload follows its updated underlying map")
	panel.library.entries.append({"name":"invalid","path":folder.path_join("missing.tres")})
	panel._choose(panel.library.entries.size()-1)
	await settle(panel)
	check(panel.chosen.is_empty() and panel.description.visible,"failed choice cannot silently restore the old painting source")
	panel.free()

func painting_guard() -> void:
	var dock = load("res://addons/GDDraw/gddraw_dock.gd").new()
	root.add_child(dock)
	await process_frame
	dock._layer_session.initialize_2d(Vector2i(16,16))
	dock._sync_canvas_to_active_layer()
	var panel = dock._material_panel
	dock._canvas._has_preview = true
	dock._canvas._update_canvas_mouse_visibility()
	panel.library.entries.append(make_entry("guard",Color.CYAN,512))
	panel._choose(panel.library.entries.size()-1)
	check(dock._material_mode and panel.selection_loading,"click switches to Material immediately while source loads")
	check(dock._canvas.mouse_default_cursor_shape == Control.CURSOR_BUSY and not dock._canvas._mouse_hidden_by_canvas,"loading replaces the hidden 2D brush cursor with a visible busy cursor")
	check(panel.grid.mouse_default_cursor_shape == Control.CURSOR_BUSY,"material grid shows loading cursor while remaining selectable")
	dock._update_3d_paint_cursor(true)
	check(dock._paint_3d_view.mouse_default_cursor_shape == Control.CURSOR_BUSY and not dock._paint_3d_surface_cursor_hidden,"3D surface hover keeps the busy cursor visible")
	dock._paint_3d_panning = true
	dock._update_3d_paint_cursor(true)
	check(dock._paint_3d_view.mouse_default_cursor_shape == Control.CURSOR_DRAG,"3D navigation keeps its drag cursor while a material loads")
	dock._paint_3d_panning = false
	check(not dock._prepare_material_gesture(dock._canvas.ToolMode.BRUSH) and dock._material_gesture_node.is_empty(),"pending source blocks strokes instead of painting the previous material")
	dock._set_material_mode(false)
	check(not dock._canvas.is_material_loading() and dock._canvas.mouse_default_cursor_shape != Control.CURSOR_BUSY,"Color mode immediately clears material busy feedback")
	await settle(panel)
	check(not dock._material_mode,"late completion does not switch the user back from Color")
	panel._choose(panel.library.entries.size()-1)
	check(dock._material_mode and not panel.selection_loading,"cached selection switches to Material immediately")
	check(dock._canvas.mouse_default_cursor_shape != Control.CURSOR_BUSY and panel.grid.mouse_default_cursor_shape == Control.CURSOR_ARROW,"ready cached material restores normal cursors")
	stroke(dock,Vector2i(3,3))
	var node = dock._layer_session.get_active_target().get_selected_layer()
	var layer_source = node.material_payload.get_source()
	panel.selection.clear_cache()
	panel._choose(panel.library.entries.size()-1)
	panel.select_layer(node,true)
	await settle(panel)
	check(panel._editing_layer and panel.chosen.source == layer_source,"selecting a material layer cancels pending library selection and retains its own source")
	dock.queue_free()
	await process_frame

func status_layout() -> void:
	var panel := MaterialPanel.new()
	root.add_child(panel)
	panel.size = Vector2(330,520)
	for frame in range(3): await process_frame
	var grid_rect := panel.scroll.get_rect()
	panel.library.entries = [{"name":"An extremely long material name ".repeat(8),"source":Source.create()}]
	panel._selection_loading(0)
	for frame in range(3): await process_frame
	check(panel.scroll.get_rect() == grid_rect,"loading status never changes the material grid position or height")
	check(panel.status_footer.position.y >= grid_rect.end.y and panel.description.get_parent() == panel.status_footer,"status is placed in a reserved row below the grid")
	panel._selection_failed("A long error message ".repeat(20),0)
	for frame in range(3): await process_frame
	check(panel.scroll.get_rect() == grid_rect and panel.description.tooltip_text == panel.description.text,"long errors remain in the fixed footer with full text available on hover")
	check(panel.grid.mouse_default_cursor_shape == Control.CURSOR_ARROW,"failure clears the loading cursor")
	panel._selection_resolved(panel.library.entries[0],0)
	for frame in range(3): await process_frame
	check(not panel.description.visible and panel.status_footer.visible and panel.scroll.get_rect() == grid_rect,"idle status hides text while retaining footer space")
	panel.free()
