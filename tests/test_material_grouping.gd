extends SceneTree
const Importer := preload("res://addons/GDDraw/gddraw_material_import.gd")
const Editor := preload("res://addons/GDDraw/gddraw_material_editor.gd")
var assertions := 0
var failures := 0
var base := "res://material_grouping_fixture/run_%d" % Time.get_ticks_usec()

func _initialize() -> void: run.call_deferred()

func check(value: bool, message: String) -> void:
	assertions += 1
	if not value:
		failures += 1
		push_error(message)

func write(path: String, bytes: PackedByteArray) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(bytes)

func pack(name: String, files: Dictionary) -> Dictionary:
	var path := base.path_join(name + ".zip")
	DirAccess.make_dir_recursive_absolute(base)
	var archive := ZIPPacker.new()
	archive.open(path)
	for filename in files:
		archive.start_file(filename)
		archive.write_file(files[filename])
		archive.close_file()
	archive.close()
	return Importer.discover(PackedStringArray([path]))

func group_index(result: Dictionary, name: String) -> int:
	for index in result.sets.size():
		if result.sets[index].name == name: return index
	return -1

func select_group(editor, result: Dictionary, name: String) -> void:
	editor._import_sets = result.sets
	editor.import_sets.clear()
	for group in result.sets: editor.import_sets.add_item(group.label)
	var index := group_index(result, name)
	check(index >= 0, "review contains " + name)
	editor.import_sets.select(index)
	editor._select_import_set(index)

func option_for(options: OptionButton, filename: String) -> int:
	for index in range(1, options.item_count):
		if options.get_item_metadata(index).label == filename: return index
	return -1

func wait_task(task) -> void:
	var deadline := Time.get_ticks_msec() + 10000
	while task.busy() and Time.get_ticks_msec() < deadline: await create_timer(0.01).timeout
	check(not task.busy(), "suggested import completes")

func run() -> void:
	root.size = Vector2i(820, 700)
	root.gui_embed_subwindows = true
	var pixels := Image.create(8, 4, false, Image.FORMAT_RGB8)
	pixels.fill(Color(0.5, 0.5, 1))
	var png := pixels.save_png_to_buffer()
	var files := {}
	for suffix in ["albedo", "roughness", "normal", "height_exported"]:
		files["painted_stone_001_" + suffix + "_2k.png"] = png
	files["unrelated_height_2k.png"] = png
	var found := pack("suggested", files)
	check(found.ok and found.sets.size() == 3, "uncertain matches remain separate material sets")
	var group: Dictionary = found.sets[group_index(found, "Painted Stone 001")]
	check(group.maps.heightmap.is_empty() and group.suggestions.heightmap.size() == 1 and group.requires_review, "nearby name supplies a suggestion without assigning it")
	check(group.suggestions.heightmap[0].file.label == "painted_stone_001_height_exported_2k.png" and not group.suggestions.has(&"albedo"), "suggestions fill missing channels only")
	var original := Importer.identify("painted_stone_001_normal_2k.png")
	check(not Importer._group_match(original, Importer.identify("painted_stonee_001_height_2k.png")).is_empty(), "small material-name spelling differences can be reviewed")
	for filename in ["painted_stone_002_height_exported_2k.png", "painted_stone_001_height_exported_4k.png", "other/painted_stone_001_height_exported_2k.png", "unrelated_height_2k.png", "painted_stone_001_height_1001_2k.png", "painted_stone_001_height_exported.png"]:
		check(Importer._group_match(original, Importer.identify(filename)).is_empty(), "do not suggest across material numbers, resolutions, folders or unrelated names: " + filename)
	var folder := base.path_join("loose")
	for filename in files: write(folder.path_join(filename), files[filename])
	var single := Importer.discover(PackedStringArray([folder.path_join("painted_stone_001_normal_2k.png")]))
	check(single.sets[0].name == "Painted Stone 001" and single.sets[0].suggestions.heightmap.size() == 1 and single.sets.size() == 2, "single-image discovery offers nearby siblings and keeps the selected material first")
	var folder_found := Importer.discover(PackedStringArray([folder]))
	check(folder_found.sets[group_index(folder_found, "Painted Stone 001")].suggestions.heightmap.size() == 1, "folder and ZIP imports use the same validation")
	var cancelled := Importer.Library.Job.new()
	cancelled.cancel()
	check(not Importer.discover(PackedStringArray([folder]), cancelled).ok, "group validation respects cancellation")
	var editor := Editor.new()
	root.add_child(editor)
	editor._discovered(found)
	check(editor.import_review.visible and editor.textures.is_empty(), "uncertain matches open review before loading textures")
	select_group(editor, found, "Painted Stone 001")
	var height: OptionButton = editor.import_channels[&"heightmap"]
	var normal: OptionButton = editor.import_channels[&"normal"]
	check(height.selected == 0 and editor.import_summary.text.contains("Additional matching maps found") and editor.import_suggestions_button.visible and not editor.import_suggestions_button.disabled, "review explains suggestions and leaves them unassigned")
	var proposed := option_for(height, "painted_stone_001_height_exported_2k.png")
	check(height.get_item_text(proposed).contains("suggested") and height.get_item_tooltip(proposed).contains("same folder and resolution"), "suggested dropdown entry explains its source and reason")
	if DisplayServer.get_name() != "headless":
		for frame in 3: await process_frame
		root.get_texture().get_image().save_png(base.path_join("review.png"))
	var manual := option_for(height, "unrelated_height_2k.png")
	height.select(manual)
	editor.import_suggestions_button.pressed.emit()
	check(height.selected == manual and normal.selected == 1, "accepting suggestions preserves existing manual and detected choices")
	height.select(0)
	height.item_selected.emit(0)
	check(not editor.import_suggestions_button.disabled, "clearing a choice makes the suggestion action available again")
	editor.import_suggestions_button.pressed.emit()
	check(height.selected == proposed and normal.selected == 1 and editor.import_suggestions_button.disabled, "explicit action fills the missing height channel once")
	editor._accept_import_set()
	await wait_task(editor.task)
	check(editor.textures.size() == 4 and editor.texture_labels[&"heightmap"].text == "painted_stone_001_height_exported_2k.png", "accepted suggestion loads the actual map into the draft")
	check(editor.info_button.tooltip_text.contains("Used suggested Height") and editor._import_sets.is_empty() and not editor.import_suggestions_button.visible, "import details retain the explanation and release review candidates")
	editor.hide()
	files["painted_stone_001_height_exported - Copy (2)_2k.png"] = png
	var duplicates := pack("duplicate", files)
	select_group(editor, duplicates, "Painted Stone 001")
	check(height.selected == 0 and editor.import_suggestions_button.disabled, "multiple suggested height maps require an explicit dropdown choice")
	editor._use_suggested_maps()
	check(height.selected == 0, "bulk suggestion action never chooses between duplicate maps")
	select_group(editor, duplicates, "Unrelated")
	check(not editor.import_suggestions_button.visible and not editor.import_summary.text.contains("Additional matching maps found"), "switching to an unrelated group clears the suggestions")
	var normalized := pack("normalized", {"sample_stone_albedo_2k.png": png, "sample_stone_height_16bit - Copy (2)_2k.png": png})
	check(normalized.sets.size() == 1 and normalized.sets[0].has("grouping_note") and not normalized.sets[0].has("requires_review"), "known suffixes auto-group with an explanation without requiring uncertain review")
	select_group(editor, normalized, "Sample Stone")
	check(editor.import_summary.text.contains("precision or copy suffixes") and not editor.import_suggestions_button.visible, "review explains automatic filename cleanup")
	var decoded := Importer.decode_set(normalized.sets[0], {&"albedo": normalized.sets[0].maps.albedo[0], &"heightmap": normalized.sets[0].maps.heightmap[0]})
	check(decoded.ok and decoded.message.contains("Original filenames are unchanged"), "automatic grouping explanation survives decoding")
	editor.reset_session()
	check(editor._review_group_index == -1 and editor.import_summary.text.is_empty() and not editor.import_suggestions_button.visible, "new import session clears suggestion state")
	check(FileAccess.get_file_as_bytes(folder.path_join("painted_stone_001_height_exported_2k.png")) == png, "validation and acceptance leave source files untouched")
	editor.queue_free()
	await process_frame
	print("Material grouping: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)
