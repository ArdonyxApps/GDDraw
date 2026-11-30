extends SceneTree
const Paths := preload("res://addons/GDDraw/gddraw_storage_paths.gd")
const Library := preload("res://addons/GDDraw/gddraw_material_library.gd")
const Store := preload("res://addons/GDDraw/gddraw_palette_store.gd")
const PalettePanel := preload("res://addons/GDDraw/gddraw_palette_panel.gd")
const Dock := preload("res://addons/GDDraw/gddraw_dock.gd")
var assertions := 0
var failures := 0

class Settings extends RefCounted:
	var values := {}
	func get_project_metadata(_section, key, fallback = null): return values.get(key, fallback)
	func set_project_metadata(_section, key, value): values[key] = value
	func has_setting(_key): return false

class TestDock extends Dock:
	var settings: Object
	func _get_editor_settings() -> Object: return settings
	func _get_system_font_paths() -> Array[String]: return []
	func _process(_delta): pass

func _initialize(): _run.call_deferred()
func check(value: bool, message: String):
	assertions += 1
	if not value:
		failures += 1
		push_error(message)

func write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()

func _run():
	root.size = Vector2i(1100, 850)
	root.gui_embed_subwindows = true
	var base := "res://search_folders/run_%d" % Time.get_ticks_usec()
	var primary := base + "/primary"
	var extra := base + "/blendkit/materials"
	var nested := extra + "/nested"
	for folder in [primary, extra, nested]: DirAccess.make_dir_recursive_absolute(folder)
	for path in [primary + "/one.tres", extra + "/two.tres", nested + "/three.tres"]:
		check(ResourceSaver.save(StandardMaterial3D.new(), path) == OK, "create material fixture")
	var source_hash := FileAccess.get_sha256(extra + "/two.tres")
	var external := Paths.normalize_path(OS.get_environment("TEMP")).path_join("gddraw-search-%d" % Time.get_ticks_usec())
	write(extra + "/ignored/.gdignore", "")
	ResourceSaver.save(StandardMaterial3D.new(), extra + "/ignored/hidden.tres")
	var settings := Settings.new()
	settings.values = {"material_directory": primary, "palette_directory": base + "/palettes", "default_font_directory": base + "/fonts"}
	check(Paths.get_search_folders(settings, "materials").is_empty(), "older preferences have no extra roots")
	Paths.set_search_folders(settings, "materials", PackedStringArray([extra + "/", ProjectSettings.globalize_path(extra), nested, base + "/missing"]))
	check(Paths.get_search_folders(settings, "materials") == PackedStringArray([extra, nested, base + "/missing"]), "project and absolute aliases normalize and deduplicate")
	check(settings.values.material_directory == primary and not DirAccess.dir_exists_absolute(base + "/missing"), "extra roots leave save destination intact and create no folders")
	var restored := Settings.new()
	restored.values = settings.values.duplicate(true)
	check(Paths.get_search_folders(restored, "materials") == Paths.get_search_folders(settings, "materials"), "extra roots restore from project metadata")
	check(not Paths.search_folder_error(ProjectSettings.globalize_path("user://"), true).is_empty(), "external material roots are rejected")
	check(not Paths.search_folder_error("relative/folder").is_empty(), "ambiguous relative roots are rejected")
	var library := Library.new()
	library.scan(primary, Paths.get_search_folders(settings, "materials"))
	check(library.entries.size() == 3 and library.entries.any(func(entry): return entry.get("path") == nested + "/three.tres"), "recursive material discovery includes all roots once and skips ignored folders")
	check(FileAccess.get_sha256(extra + "/two.tres") == source_hash, "scanning leaves external library material bytes untouched")
	var limited := Paths.discover_files(PackedStringArray([primary, extra]), PackedStringArray(["tres"]), 1)
	check(limited.paths.size() == 1 and limited.warnings.size() == 1, "scan cap applies across all roots")
	write(base + "/palettes/local.hex", "ff0000\n00ff00")
	write(base + "/colors/nested/external.hex", "0000ff\nffffff")
	var store := Store.new(base + "/collection.json")
	var roots := PackedStringArray([base + "/palettes", base + "/colors", base + "/colors/nested", ProjectSettings.globalize_path(base + "/colors")])
	check(store.scan_folders(roots).warnings.is_empty() and store.palettes.size() == 2, "palette roots recurse and deduplicate source references")
	var active := store.active_id
	store.edit_swatch(0, Color.YELLOW)
	check(store.scan_folders(roots).warnings.is_empty() and store.active_id == active and store.get_palette(active).dirty, "rescanning roots preserves selection and unsaved palette edits")
	Paths.set_search_folders(settings, "palettes", PackedStringArray([base + "/colors"]))
	var palettes := PalettePanel.new()
	palettes.model = Store.new(base + "/panel_collection.json")
	palettes.bundled_folder = base + "/no_bundle"
	root.add_child(palettes)
	palettes.configure(settings, base + "/palettes")
	await process_frame
	check(palettes.model.palettes.size() == 2 and palettes.palette_folder == base + "/palettes", "palette panel applies extra roots while keeping default save folder")
	# Use an installed font only as a local fixture; no font asset is shipped.
	var font_path := OS.get_system_font_path("Arial")
	check(FileAccess.file_exists(font_path), "font fixture is available")
	if not FileAccess.file_exists(font_path):
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(base + "/fonts")
	DirAccess.make_dir_recursive_absolute(base + "/more_fonts/sub")
	DirAccess.copy_absolute(font_path, base + "/fonts/z.ttf")
	DirAccess.copy_absolute(font_path, base + "/more_fonts/sub/a.ttf")
	write(external + "/remote.hex", "aabbcc")
	DirAccess.copy_absolute(font_path, external + "/remote.ttf")
	var external_store := Store.new(base + "/external_collection.json")
	check(external_store.scan_folders(PackedStringArray([external])).warnings.is_empty() and external_store.palettes.size() == 1, "palette discovery supports external filesystem roots")
	var dock := TestDock.new()
	dock.settings = settings
	root.add_child(dock)
	dock._material_panel.configure(settings)
	var fonts: Array[String] = dock._get_custom_font_paths(base + "/fonts", PackedStringArray([base + "/more_fonts", base + "/more_fonts/sub"]))
	check(fonts.size() == 2, "font discovery includes nested extra roots without duplicates")
	var external_fonts: Array[String] = dock._get_custom_font_paths(base + "/fonts", PackedStringArray([external]))
	check(external_fonts.has(external + "/remote.ttf") and dock._load_text_font(external + "/remote.ttf") != null, "font discovery and loading support external filesystem roots")
	var primary_id := -1
	for id in dock._text_font_sources:
		if dock._text_font_sources[id].path == base + "/fonts/z.ttf": primary_id = id
	check(primary_id >= 0, "primary custom font is selectable")
	dock._on_text_font_selected(dock._text_font_selector.get_item_index(primary_id))
	var active_font = dock._canvas.text_font
	dock._apply_search_folder_preferences(PackedStringArray([base + "/more_fonts"]), "fonts")
	check(dock._text_font_sources[dock._text_font_selected_id].path == base + "/fonts/z.ttf" and dock._canvas.text_font == active_font, "adding earlier-sorted fonts preserves actual selection and canvas font")
	check(Paths.get_search_folders(settings, "materials").size() == 3 and Paths.get_search_folders(settings, "fonts").size() == 1, "resource categories retain independent folder lists")
	# Exercise the actual Preferences control and its persistence/rescan callback.
	var list = dock.find_child("MaterialsSearchFolders", true, false)
	check(list != null and list.folders == Paths.get_search_folders(settings, "materials"), "Preferences restores material search rows")
	list.add_button.pressed.emit()
	var row = list.rows.get_child(list.rows.get_child_count() - 1)
	var field: LineEdit = row.get_child(0)
	field.text = ProjectSettings.globalize_path(extra)
	field.text_submitted.emit(field.text)
	check(list.message.visible and list.folders.size() == 3, "duplicate row shows feedback without changing stored roots")
	field.text = base + "/new_materials"
	DirAccess.make_dir_recursive_absolute(field.text)
	ResourceSaver.save(StandardMaterial3D.new(), field.text + "/new.tres")
	field.text_submitted.emit(field.text)
	check(Paths.get_search_folders(settings, "materials").has(field.text) and dock._material_panel.library.entries.any(func(entry): return entry.get("path") == field.text + "/new.tres"), "adding a preference root immediately persists and discovers materials")
	row.get_child(2).pressed.emit()
	check(not Paths.get_search_folders(settings, "materials").has(base + "/new_materials") and FileAccess.file_exists(base + "/new_materials/new.tres"), "removing a search root keeps original asset files")
	ResourceSaver.save(StandardMaterial3D.new(), extra + "/downloaded.tres")
	dock._material_panel._filesystem_changed()
	await process_frame
	check(dock._material_panel.library.entries.any(func(entry): return entry.get("path") == extra + "/downloaded.tres"), "new materials in additional roots appear after filesystem notification")
	var panel = dock._material_panel
	for index in panel.library.entries.size():
		if panel.library.entries[index].get("path") == extra + "/two.tres": panel._choose(index, false)
	ResourceSaver.save(StandardMaterial3D.new(), extra + "/another_download.tres")
	panel._filesystem_changed()
	await process_frame
	var deadline := Time.get_ticks_msec() + 10000
	while panel.selection_loading and Time.get_ticks_msec() < deadline: await process_frame
	check(panel.chosen.get("path") == extra + "/two.tres", "new download during material loading preserves the pending selection")
	check(settings.values.material_directory == primary and settings.values.palette_directory == base + "/palettes", "preferences keep original save folders")
	if DisplayServer.get_name() != "headless":
		dock.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		dock._open_preferences()
		for child in dock._settings_panel.get_children():
			if child is TabContainer:
				var files = child.get_node("Files")
				child.current_tab = files.get_index()
				await process_frame
				files.ensure_control_visible(list)
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://search-folders-preferences.png")
	dock.queue_free()
	palettes.queue_free()
	await process_frame
	print("Search folders: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)
