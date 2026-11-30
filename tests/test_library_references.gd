extends SceneTree
const References := preload("res://addons/GDDraw/gddraw_library_references.gd")
const MaterialPanel := preload("res://addons/GDDraw/gddraw_material_panel.gd")
const Palettes := preload("res://addons/GDDraw/gddraw_palette_store.gd")
const PalettePanel := preload("res://addons/GDDraw/gddraw_palette_panel.gd")
var checks := 0
var failures := 0

class FileIndex extends RefCounted:
	var type := "StandardMaterial3D"
	func get_file_type(_path: String) -> String: return type

func _initialize() -> void: _run.call_deferred()
func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)

func write(path: String, value: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(value)
	file.close()

func settle(panel) -> void:
	var deadline := Time.get_ticks_msec() + 15000
	while (panel.selection_loading or panel.selection.details_busy() or panel.editor.task.busy()) and Time.get_ticks_msec() < deadline:
		await create_timer(0.01).timeout
	check(not panel.selection_loading and not panel.editor.task.busy(), "material work finishes")

func _run() -> void:
	var folder := "res://link_fixture_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(folder + "/organized")
	var path := folder + "/organized/stone.tres"
	var material := StandardMaterial3D.new()
	material.resource_name = "Stone"
	material.albedo_color = Color.CORAL
	check(ResourceSaver.save(material, path) == OK, "create project material")
	var uid := ResourceUID.create_id()
	MaterialPanel.Asset.Export._set_material_uid(path, uid)
	ResourceUID.add_id(uid, path)
	check(ResourceLoader.get_resource_uid(path) == uid, "assign material identity")
	var hash := FileAccess.get_sha256(path)
	var index := References.new(folder + "/index.json")
	check(not FileAccess.file_exists(index.path), "opening reference index writes no files")
	check(index.remember(path, "Stone").ok, "persist material reference")
	check(index.remember(path, "Stone").ok and index.records.size() == 1, "repeated add deduplicates")
	check(FileAccess.get_sha256(path) == hash, "linking leaves material bytes unchanged")
	var restored := References.new(index.path)
	check(restored.records.size() == 1 and restored.records[0].uid == ResourceUID.id_to_text(uid), "reference survives restart with UID")
	var moved := folder + "/organized/renamed.tres"
	check(DirAccess.rename_absolute(path, moved) == OK, "move material fixture")
	ResourceUID.set_id(uid, moved)
	check(References.resolved_path(restored.records[0]) == moved and References.available(restored.records[0]), "UID follows moved material")
	check(restored.refresh_paths().ok and restored.records[0].path == moved, "new location persists")
	check(not index.remember(moved).ok, "stale index cannot overwrite another writer")
	var panel := MaterialPanel.new()
	panel.references = restored
	panel.folder = folder + "/library"
	root.add_child(panel)
	panel.rescan()
	check(panel.library.entries.any(func(entry): return entry.get("path", "") == moved), "linked material outside library appears")
	check(panel._can_drop_data(Vector2.ZERO, {"type": "files", "files": PackedStringArray([moved])}), "material file drop accepted")
	var file_index := FileIndex.new()
	panel._filesystem = file_index
	check(panel._can_drop_data(Vector2.ZERO, {"type": "files", "files": [moved]}), "indexed material recognized without loading textures")
	file_index.type = "MultiMesh"
	check(not panel._can_drop_data(Vector2.ZERO, {"type": "files", "files": [moved]}), "non-material resource rejected using editor index")
	file_index.type = "StandardMaterial3D"
	check(panel.add_reference(moved).ok, "drop selects material")
	await settle(panel)
	check(panel.chosen.get("path", "") == moved and panel.references.records.size() == 1, "duplicate drop selects existing entry")
	panel.editor.open_material({"path": moved})
	check(panel.editor.location.field.text == moved and not panel.editor.destination.visible, "edit dialog shows original location")
	check(panel.editor.location.info.tooltip_text.contains("scenes"), "editing explains shared source effect")
	panel.editor.custom_action.emit("copy")
	panel.editor.destination_picker.canceled.emit()
	panel.editor.destination_picker.hide()
	check(panel.editor.title_edit.text == "Stone" and not panel.editor._choosing_copy, "canceling copy preserves original draft name")
	panel.editor.hide()
	panel.editor.open_material({"path": moved}, false)
	check(panel.editor.proposed_path() == folder + "/organized/Stone copy.tres", "copy starts next to source")
	check(panel.editor.destination.visible, "copy destination visible")
	var copy_path := folder + "/organized/Custom copy.tres"
	panel.editor.save_path = copy_path
	panel.editor._create()
	await settle(panel)
	check(FileAccess.file_exists(copy_path) and panel.chosen.get("path", "") == copy_path, "copy saved to selected filename")
	check(FileAccess.get_sha256(moved) == hash, "copy leaves original bytes unchanged")
	check(ResourceLoader.get_resource_uid(copy_path) != uid, "copy has independent identity")
	var source_index := -1
	for i in panel.library.entries.size():
		if panel.library.entries[i].get("path", "") == moved: source_index = i
	panel._context_requested(source_index, Vector2.ZERO)
	panel.context_menu.hide()
	panel._delete_path = moved
	panel._delete_material()
	check(FileAccess.get_sha256(moved) == hash, "remove keeps original material")
	check(not panel.library.entries.any(func(entry): return entry.get("path", "") == moved), "removed entry hidden")
	panel.references = References.new(restored.path)
	panel.folder = folder
	panel.rescan(false)
	check(not panel.library.entries.any(func(entry): return entry.get("path", "") == moved), "removed entry stays hidden on restart and scan")
	panel.add_reference(moved)
	await settle(panel)
	check(panel.references.records[panel.references.find(moved)].hidden == false, "explicit add restores removed entry")
	var missing_path := folder + "/organized/lost.tres"
	DirAccess.rename_absolute(moved, missing_path)
	ResourceUID.remove_id(uid)
	panel._refresh_references()
	check(panel.chosen.is_empty() and panel.description.text.contains("Locate File"), "missing selected source disables painting and explains relinking")
	panel._locate_entry = panel._context_entry.duplicate()
	panel._relink_material(missing_path)
	await settle(panel)
	check(panel.chosen.get("path", "") == missing_path, "Locate reconnects material")
	check(panel.references.records.size() == 2, "relink retains entry identity without duplicate")
	var plain_path := folder + "/organized/plain.tres"
	write(plain_path, "[gd_resource type=\"StandardMaterial3D\" format=3]\n\n[resource]\nresource_name = \"Plain\"\n")
	panel.add_reference(plain_path)
	await settle(panel)
	check(panel.references.records[panel.references.find(plain_path)].uid.is_empty(), "path-only material is supported")
	var plain_moved := folder + "/organized/plain-moved.tres"
	DirAccess.rename_absolute(plain_path, plain_moved)
	panel.source_moved(plain_path, plain_moved)
	await process_frame
	await process_frame
	check(panel.chosen.get("path", "") == plain_moved, "editor move updates selected path-only material")
	var assigned_uid := ResourceUID.create_id()
	MaterialPanel.Asset.Export._set_material_uid(plain_moved, assigned_uid)
	ResourceUID.add_id(assigned_uid, plain_moved)
	panel._refresh_references()
	check(panel.references.records[panel.references.find(plain_moved)].uid == ResourceUID.id_to_text(assigned_uid), "reference adopts UID when Godot later assigns it")
	var replacement_uid := ResourceUID.create_id()
	MaterialPanel.Asset.Export._set_material_uid(plain_moved, replacement_uid)
	ResourceUID.add_id(replacement_uid, plain_moved)
	panel.rescan(false)
	check(panel.chosen.is_empty() and panel.description.text.contains("Locate File"), "different resource at the same scanned path requires explicit relinking")
	var scanned_path := folder + "/scanned.tres"
	write(scanned_path, "[gd_resource type=\"StandardMaterial3D\" format=3]\n\n[resource]\nresource_name = \"Scanned\"\n")
	panel.rescan(false)
	var outside := folder + "_elsewhere.tres"
	DirAccess.rename_absolute(scanned_path, outside)
	panel.source_moved(scanned_path, outside)
	await process_frame
	await process_frame
	check(panel.library.entries.any(func(entry): return entry.get("path", "") == outside), "moving a discovered material out of library folder keeps its entry")
	panel.queue_free()
	await process_frame
	var palette_path := folder + "/organized/colors.hex"
	write(palette_path, "ff0000ff\n00ff00ff\n")
	var palette_hash := FileAccess.get_sha256(palette_path)
	var palettes := Palettes.new(folder + "/palettes.json")
	check(palettes.import_file(palette_path).ok, "link HEX palette")
	var id := palettes.active_id
	check(palettes.import_file(palette_path).ok and palettes.active_id == id and palettes.palettes.size() == 1, "duplicate palette selects same entry")
	check(FileAccess.get_sha256(palette_path) == palette_hash, "palette add leaves source unchanged")
	check(palettes.get_palette(id).source.begins_with("res://"), "project palette references are portable")
	palettes = Palettes.new(palettes.path)
	check(palettes.active_id == id, "palette reference survives restart")
	var palette_moved := folder + "/organized/moved.hex"
	DirAccess.rename_absolute(palette_path, palette_moved)
	check(palettes.source_moved(palette_path, palette_moved).ok, "palette follows editor move")
	check(palettes.get_palette(id).source == Palettes.canonical_source(palette_moved), "palette move stores new path")
	write(palette_moved, "0000ffff\n")
	check(palettes.refresh_links().ok and palettes.get_palette(id).swatches[0].color == "0000ffff", "clean palette refreshes external changes")
	check(palettes.edit_swatch(0, Color.YELLOW).ok, "edit linked palette draft")
	write(palette_moved, "ffffffff\n")
	var refreshed := palettes.refresh_links()
	check(refreshed.ok and not refreshed.warnings.is_empty() and palettes.get_palette(id).swatches[0].color == "ffff00ff", "external update preserves dirty draft")
	check(not palettes.save_palette(palette_moved, "Colors").ok, "conflicting source cannot be overwritten")
	var palette_ui := PalettePanel.new(palettes)
	root.add_child(palette_ui)
	check(palette_ui.source_info.visible, "palette conflict uses information icon")
	check(palette_ui._source_folder() == ProjectSettings.globalize_path(folder + "/organized"), "palette copy starts next to source")
	check(palette_ui._can_drop_data(Vector2.ZERO, {"type": "files", "files": [palette_moved]}), "palette drag accepted")
	var palette_copy := folder + "/organized/colors-copy.hex"
	check(palettes.save_palette(palette_copy, "Colors Copy", true).ok, "save independent HEX copy")
	check(FileAccess.get_file_as_string(palette_moved) == "ffffffff\n", "palette copy preserves original")
	palettes.select_palette(id)
	var lost := folder + "/organized/lost.hex"
	DirAccess.rename_absolute(palette_moved, lost)
	palette_ui._refresh_links()
	check(not palette_ui.menu.get_popup().is_item_disabled(palette_ui.menu.get_popup().get_item_index(7)), "missing palette keeps colors and offers Locate in menu")
	check(not palettes.save_palette(palette_moved, "Colors").ok, "save cannot recreate a missing source accidentally")
	check(palettes.relink(id, lost).ok and palettes.get_palette(id).source == Palettes.canonical_source(lost), "Locate reconnects palette")
	check(not palettes.save_palette(lost, "Colors").ok, "relink preserves dirty conflict guard")
	check(palettes.discard_changes().ok and palettes.refresh_links().ok and palettes.get_palette(id).swatches[0].color == "ffffffff", "discard then refresh adopts source changes")
	check(palettes.remove_palette(id).ok and FileAccess.file_exists(lost), "palette removal preserves source")
	check(palettes.scan_folder(folder + "/organized").ok and palettes.get_palette(id).is_empty(), "scan does not restore removed palette")
	check(not palettes.palettes.any(func(entry): return entry.get("source", "") == Palettes.canonical_source(lost)), "removed source stays excluded")
	check(palettes.import_file(lost).ok, "explicit palette add restores source")
	write(lost, "invalid palette")
	palette_ui._refresh_links()
	check(palette_ui.source_info.visible and not palette_ui.source_info.tooltip_text.is_empty(), "invalid external palette displays information and retains cached colors")
	palette_ui.queue_free()
	await process_frame
	print("Library references: %d assertions, %d failures" % [checks, failures])
	quit(1 if failures else 0)
