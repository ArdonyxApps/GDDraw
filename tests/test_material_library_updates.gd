extends "res://tests/test_material_ui.gd"
const SHADE := Color(0.7, 0.4, 0.3)

func drain(previews, grid) -> void:
	for frame in 160:
		if not previews.requests.is_empty(): previews.finish(ImageTexture.create_from_image(solid(Vector2i(16, 16), Color.WHITE)))
		elif grid.pending.is_empty(): break
		await process_frame

func _run() -> void:
	await incremental_grid()
	await panel_updates()
	await removal_updates()
	print("Material library updates: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)

func incremental_grid() -> void:
	var previews := Previews.new()
	var scroll := ScrollContainer.new()
	scroll.size = Vector2(760, 500)
	root.add_child(scroll)
	var grid := Grid.new()
	grid.previewer = previews
	grid.scroll = scroll
	grid.custom_minimum_size.x = 760
	scroll.add_child(grid)
	var a := {"name": "A", "path": "res://a.tres"}
	var b := {"name": "B", "path": "res://b.tres"}
	var c := {"name": "C", "path": "res://c.tres"}
	var d := {"name": "D", "path": "res://d.tres"}
	grid.set_entries([a, b])
	await process_frame
	await drain(previews, grid)
	check(grid.cache.size() == 2, "initial thumbnails finish")
	var a_texture: Texture2D = grid.cache[0]
	var b_texture: Texture2D = grid.cache[1]
	var generation: int = grid.generation
	grid.set_entries([c, a, b], true)
	check(grid.generation == generation and grid.cache[1] == a_texture and grid.cache[2] == b_texture, "insertion remaps existing thumbnails without reloading")
	check(previews.requests.size() == 1 and previews.requests[0].path == c.path, "only the newly visible material requests a preview")
	await drain(previews, grid)
	grid.set_entries([d, c, a, b], true)
	check(previews.requests.size() == 1 and previews.requests[0].path == d.path, "new material can be loading during a list update")
	grid.set_entries([a, b, c, d], true)
	var d_texture := ImageTexture.create_from_image(solid(Vector2i(16, 16), Color.BLUE))
	previews.finish(d_texture)
	check(grid.cache[3] == d_texture and grid.cache[0] == a_texture and grid.cache[1] == b_texture, "in-flight callback follows its resource through reordering")
	grid.set_albedo_tint(0, SHADE)
	check(not grid.cache.has(0) and grid.cache[1] == b_texture and grid.cache[3] == d_texture, "tint invalidates only its material tile")
	check(previews.requests.size() == 1 and previews.requests[0].data.albedo_tint == SHADE, "thumbnail renderer receives the applied shade")
	grid.set_albedo_tint(0, Color(0.2, 0.8, 0.4))
	previews.finish(a_texture)
	check(not grid.cache.has(0) and previews.requests[0].data.albedo_tint == Color(0.2, 0.8, 0.4), "stale tint callback cannot overwrite a newer shade")
	await drain(previews, grid)
	grid.set_entries([b, a, c, d], true)
	check(grid.get_albedo_tint(1) == Color(0.2, 0.8, 0.4), "shade follows the material identity across insertion and refresh")
	await drain(previews, grid)
	var shaded: Texture2D = grid.cache[1]
	var c_texture: Texture2D = grid.cache[2]
	grid.set_entries([a, c, d], true)
	check(grid.generation == generation and grid.cache[0] == shaded and grid.cache[1] == c_texture and grid.cache[2] == d_texture and previews.requests.is_empty(), "removal retains every surviving thumbnail and its tint without requesting replacements")
	var e := {"name": "E", "path": "res://e.tres"}
	var f := {"name": "F", "path": "res://f.tres"}
	grid.set_entries([a, c, d, e, f], true)
	check(previews.requests.size() == 2, "two new previews can be pending during removal")
	grid.set_entries([a, d, f], true)
	previews.finish(ImageTexture.create_from_image(solid(Vector2i(16, 16), Color.RED)))
	check(not grid.cache.has(2) and grid.cache[0] == shaded and grid.cache[1] == d_texture, "removed preview callback is discarded without disturbing surviving tiles")
	var f_texture := ImageTexture.create_from_image(solid(Vector2i(16, 16), Color.GREEN))
	previews.finish(f_texture)
	check(grid.cache[2] == f_texture and previews.requests.is_empty(), "surviving in-flight preview follows its identity after removal")
	scroll.queue_free()
	await process_frame

func panel_updates() -> void:
	var folder := "res://library_updates/run_%d" % Time.get_ticks_usec()
	var source = Source.create(Color.WHITE, 1.0, 0.0, {&"albedo": solid(Vector2i(8, 4), Color(0.8, 0.6, 0.4)), &"normal": solid(Vector2i(8, 4), Source.NormalMap.FLAT)})
	DirAccess.make_dir_recursive_absolute(folder)
	# Embed this fixture so asynchronous deep loads do not depend on an editor
	# import pass for newly written PNGs.
	var path := folder.path_join("Skin.res")
	var saved := {"ok": ResourceSaver.save(Library.material_from_choice({"source": source, "name": "Skin"}), path) == OK, "path": path}
	check(saved.ok, "library material fixture saves")
	var file_hash := FileAccess.get_sha256(saved.path)
	var previews := Previews.new()
	var settings := Settings.new()
	settings.values.material_directory = folder
	var panel := MaterialPanel.new()
	preload("res://tests/material_fixtures.gd").use_library(panel)
	panel.references = panel.References.new(folder.path_join("library.json"))
	panel.size = Vector2(760, 650)
	root.add_child(panel)
	panel.configure(settings, previews)
	await drain(previews, panel.grid)
	panel._choose(0, false)
	check(panel.albedo_tint.disabled and panel.reset_tint.disabled, "material without an Albedo texture disables tint controls")
	panel.albedo_tint.color = SHADE
	panel._draft_changed()
	check(panel.placement_button.disabled and panel._draft_source() == panel.chosen.source, "unavailable tint cannot become an applied change")
	var index := -1
	for i in panel.library.entries.size():
		if panel.library.entries[i].get("path", "") == saved.path: index = i
	panel._choose(index, false)
	var deadline := Time.get_ticks_msec() + 20000
	while (panel.selection_loading or panel.chosen.is_empty() or panel.chosen.source.is_loading()) and Time.get_ticks_msec() < deadline: await process_frame
	check(not panel.albedo_tint.disabled, "assigned Albedo texture enables tint")
	panel.albedo_tint.color = SHADE
	panel.albedo_tint.color_changed.emit(SHADE)
	panel._apply_placement()
	check(panel.grid.get_albedo_tint(index) == SHADE, "Apply updates the matching library tile")
	panel._choose(0, false)
	panel._choose(index, false)
	check(panel.chosen.source.get_albedo_tint() == SHADE and panel.selection.last_timings.get("resident_hit", false), "reselecting the shaded tile restores its brush shade using loaded source data")
	panel.selection.clear_cache()
	panel._choose(index, false)
	check(panel.selection.requested.entry.get("require_full_detail", false), "cold shaded material cannot publish an untinted partial brush")
	deadline = Time.get_ticks_msec() + 20000
	while (panel.selection_loading or panel.chosen.is_empty() or panel.chosen.source.is_loading()) and Time.get_ticks_msec() < deadline: await process_frame
	check(not panel.chosen.is_empty() and panel.chosen.source.get_albedo_tint() == SHADE, "cold reload retains the applied shade before painting")
	await drain(previews, panel.grid)
	var cache: Dictionary = panel.grid.cache.duplicate()
	var identities: Array = panel.grid._entry_ids.duplicate()
	var resident: Dictionary = panel.selection._resident.duplicate()
	var another := Library.save_new({"source": Source.create(), "name": "New material"}, folder)
	panel._select_saved({"source": Source.create(), "name": "New material"}, another.path)
	for old_index in cache:
		var old_identity: String = identities[old_index]
		var new_index: int = panel.grid._entry_ids.find(old_identity)
		check(new_index >= 0 and panel.grid.cache.get(new_index) == cache[old_index], "saving a new material retains an existing thumbnail")
	check(panel.selection._resident.has(saved.path) and panel.selection._resident[saved.path].source == resident[saved.path].source, "adding a material retains unrelated loaded sources")
	panel._filesystem_changed()
	await process_frame
	check(panel.selection._resident.has(saved.path), "filesystem scan after saving retains loaded materials")
	check(FileAccess.get_sha256(saved.path) == file_hash, "tile tint never rewrites the material asset")
	var tinted = source.with_albedo_tint(SHADE)
	var copy := Library.save_new({"source": tinted, "name": "Tinted copy"}, folder)
	panel._select_saved({"source": tinted, "name": "Tinted copy"}, copy.path)
	check(panel.chosen.source.get_albedo_tint() == Color.WHITE and panel.grid.get_albedo_tint(panel.grid.selected_index) == Color.WHITE, "newly saved tinted copy starts with neutral quick settings")
	check(panel.chosen.source.get_fingerprint() == Library.resolve(copy.material).source.get_fingerprint(), "saved shade cannot be applied twice when reselecting its tile")
	panel.queue_free()
	await process_frame
	if DisplayServer.get_name() != "headless": await native_tint(saved.path)

func settle_selection(panel) -> void:
	var deadline := Time.get_ticks_msec() + 15000
	while panel.selection_loading and Time.get_ticks_msec() < deadline: await process_frame
	check(not panel.selection_loading and not panel.chosen.is_empty(), "remaining material selection finishes")

func remove_entry(panel, path: String) -> void:
	panel._context_entry = {"path": path, "name": path.get_file().get_basename()}
	panel._delete_path = path
	panel._delete_material()

func retain_checks(grid, previous: Dictionary, ids: Array, removed: String) -> void:
	for index in previous:
		if ids[index] == "file:" + removed: continue
		var current: int = grid._entry_ids.find(ids[index])
		check(current >= 0 and grid.cache.get(current) == previous[index], "removing a library material preserves a surviving texture object")

func removal_updates() -> void:
	var folder := "res://library_removal/run_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(folder)
	var material := StandardMaterial3D.new()
	material.albedo_texture = ImageTexture.create_from_image(solid(Vector2i(8, 4), Color.WHITE))
	for name in ["A", "B", "C", "D"]:
		check(ResourceSaver.save(material, folder.path_join(name + ".res")) == OK, "embedded removal fixture saves")
	var previews := Previews.new()
	var settings := Settings.new()
	settings.values.material_directory = folder
	# The real production library can become empty; no built-in test fixtures.
	var panel := MaterialPanel.new()
	panel.references = panel.References.new(folder.path_join("references.json"))
	panel.selection.progressive = false
	panel.size = Vector2(760, 650)
	root.add_child(panel)
	panel.configure(settings, previews)
	await settle_selection(panel)
	panel._choose(2, false)
	await settle_selection(panel)
	await drain(previews, panel.grid)
	var source = panel.chosen.source
	var generation: int = panel.grid.generation
	var source_generation: int = panel.selection._generation
	var cache: Dictionary = panel.grid.cache.duplicate()
	var ids: Array = panel.grid._entry_ids.duplicate()
	var b := folder.path_join("B.res")
	remove_entry(panel, b)
	retain_checks(panel.grid, cache, ids, b)
	check(panel.grid.generation == generation and previews.requests.is_empty(), "panel removal does not regenerate other thumbnails")
	check(panel.chosen.source == source and panel.selection._generation == source_generation and panel.selection._resident[folder.path_join("C.res")].source.get_ref() == source, "unselected removal preserves the selected brush and loaded source cache")
	check(panel.grid.selected_index == 1 and panel.selection.requested.index == 1, "loaded selection index follows its surviving tile")
	panel._choose(2, false)
	check(panel.selection_loading, "cold selection can be pending while another material is removed")
	source_generation = panel.selection._generation
	var a := folder.path_join("A.res")
	remove_entry(panel, a)
	check(panel.selection._generation == source_generation and panel.selection.requested.index == 1, "pending selection is reindexed without canceling or restarting its load")
	await settle_selection(panel)
	check(panel.chosen.path == folder.path_join("D.res") and panel.grid.selected_index == 1, "pending selection resolves on the correct remaining tile")
	cache = panel.grid.cache.duplicate()
	ids = panel.grid._entry_ids.duplicate()
	var d := folder.path_join("D.res")
	remove_entry(panel, d)
	await settle_selection(panel)
	retain_checks(panel.grid, cache, ids, d)
	check(panel.chosen.path == folder.path_join("C.res") and panel.chosen.source == source and previews.requests.is_empty(), "removing the selected material reuses the remaining brush and its preview")
	var pending := folder.path_join("Pending.res")
	ResourceSaver.save(material, pending)
	panel.rescan(false)
	panel._choose(1, false)
	check(panel.selection_loading, "removed material may itself have a pending load")
	remove_entry(panel, pending)
	await settle_selection(panel)
	for frame in 10: await process_frame
	check(panel.chosen.path == folder.path_join("C.res") and panel.selection.requested.entry.path != pending, "removed selection cannot become active through a stale load callback")
	await drain(previews, panel.grid)
	remove_entry(panel, folder.path_join("C.res"))
	check(panel.library.entries.is_empty() and panel.grid.cache.is_empty() and panel.chosen.is_empty() and panel.selection.requested.is_empty(), "removing the last material clears library, preview cache and selection")
	check(panel.edit_button.disabled and panel._sphere_key.is_empty() and panel._preview_key.is_empty(), "empty library clears quick-edit preview state")
	for name in ["A", "B", "C", "D", "Pending"]:
		check(FileAccess.file_exists(folder.path_join(name + ".res")), "removing a library entry keeps its source file")
	panel._filesystem_changed()
	await process_frame
	check(panel.library.entries.is_empty(), "filesystem refresh does not restore hidden materials")
	panel.queue_free()
	await process_frame

func native_tint(path: String) -> void:
	var scroll := ScrollContainer.new()
	scroll.size = Vector2(400, 300)
	root.add_child(scroll)
	var grid := Grid.new()
	grid.scroll = scroll
	grid.custom_minimum_size.x = 400
	scroll.add_child(grid)
	grid.set_entries([{"name": "Skin", "path": path}])
	var deadline := Time.get_ticks_msec() + 20000
	while not grid.cache.has(0) and Time.get_ticks_msec() < deadline: await process_frame
	check(grid.cache.has(0), "native thumbnail renders the original material")
	if grid.cache.has(0):
		var original: PackedByteArray = grid.cache[0].get_image().get_data()
		grid.set_albedo_tint(0, SHADE)
		deadline = Time.get_ticks_msec() + 20000
		while not grid.cache.has(0) and Time.get_ticks_msec() < deadline: await process_frame
		check(grid.cache.has(0) and grid.cache[0].get_image().get_data() != original, "native material tile visibly renders its applied shade")
		check(ResourceLoader.load(path).albedo_color == Color.WHITE, "native tint preview leaves the source resource unchanged")
	scroll.queue_free()
	await process_frame
	await RenderingServer.frame_post_draw
