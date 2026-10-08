extends SceneTree
const Importer := preload("res://addons/GDDraw/gddraw_material_import.gd")
const Library := preload("res://addons/GDDraw/gddraw_material_library.gd")
const Editor := preload("res://addons/GDDraw/gddraw_material_editor.gd")
var assertions := 0
var failures := 0
var folder: String

func _initialize() -> void: _run.call_deferred()
func check(value: bool, message: String) -> void:
	assertions += 1
	if not value:
		failures += 1
		push_error(message)

func write(path: String, bytes: PackedByteArray) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(bytes)

func pixels(color: Color) -> Image:
	var image := Image.create(8, 4, false, Image.FORMAT_RGBA8)
	image.fill(color)
	return image

func zip(path: String, files: Dictionary) -> void:
	var packer := ZIPPacker.new()
	check(packer.open(path) == OK, "create ZIP fixture")
	for name in files:
		packer.start_file(name)
		packer.write_file(files[name])
		packer.close_file()
	packer.close()

func assignments(group: Dictionary) -> Dictionary:
	var selected := {}
	for channel in Library.Source.CHANNELS:
		if group.maps[channel].size() == 1: selected[channel] = group.maps[channel][0]
	return selected

func _run() -> void:
	folder = "res://material_import_fixture/run_%d" % Time.get_ticks_usec()
	var source := folder.path_join("source")
	var albedo := source.path_join("Copper_BaseColor_2K.png")
	write(albedo, pixels(Color(0.8, 0.2, 0.1)).save_png_to_buffer())
	write(source.path_join("Copper_Roughness_2K.png"), pixels(Color(0.3, 0.3, 0.3)).save_png_to_buffer())
	write(source.path_join("Copper_Metalness_2K.png"), pixels(Color.WHITE).save_png_to_buffer())
	write(source.path_join("Copper_NormalGL_2K.png"), pixels(Color(0.5, 0.5, 1)).save_png_to_buffer())
	write(source.path_join("Copper_AO_2K.png"), pixels(Color(0.6, 0.6, 0.6)).save_png_to_buffer())
	write(source.path_join("Copper_Disp_2K.png"), pixels(Color.GRAY).save_png_to_buffer())
	write(source.path_join("Copper_Emission_2K.png"), pixels(Color.BLACK).save_png_to_buffer())
	write(source.path_join("Other_Albedo_2K.png"), pixels(Color.BLUE).save_png_to_buffer())
	write(source.path_join("Copper_Albedo_4K.png"), pixels(Color.GREEN).save_png_to_buffer())
	var found := Importer.discover(PackedStringArray([albedo]))
	check(found.ok and found.sets.size() == 1, "single texture discovers only related material/resolution siblings")
	check(Importer.discover(PackedStringArray([ProjectSettings.globalize_path(albedo)])).ok, "filesystem dialog absolute paths supported")
	var group: Dictionary = found.sets[0]
	check(group.name == "Copper" and group.ignored.size() == 1, "derive name and report unsupported emission map")
	var imported := Importer.load_set(group, assignments(group))
	check(imported.ok and imported.material.metallic_texture != null and imported.material.roughness == 1 and imported.material.metallic == 1, "maps populate with nonzero scalar multipliers")
	check(imported.message.contains("Emission") and imported.material.normal_enabled and imported.material.ao_enabled and imported.material.heightmap_enabled, "normal, AO, height imported while unsupported maps are visible in review")
	var detail_pack := folder.path_join("broken_wall.zip")
	zip(detail_pack, {"broken_wall_diff_4k.jpg": pixels(Color.GRAY).save_jpg_to_buffer(), "broken_wall_nor_gl_4k.jpg": pixels(Color(0.8, 0.3, 1)).save_jpg_to_buffer(), "broken_wall_nor_dx_4k.jpg": pixels(Color(0.8, 0.7, 1)).save_jpg_to_buffer(), "broken_wall_ao_4k.jpg": pixels(Color(0.2, 0.2, 0.2)).save_jpg_to_buffer(), "broken_wall_disp_4k.jpg": pixels(Color.GRAY).save_jpg_to_buffer(), "broken_wall_rough_4k.jpg": pixels(Color.GRAY).save_jpg_to_buffer()})
	var detail_sets := Importer.discover(PackedStringArray([detail_pack]))
	check(detail_sets.ok and detail_sets.sets.size() == 1, "Broken Wall pack resolves to one material set")
	var detail_group: Dictionary = detail_sets.sets[0]
	check(detail_group.maps.normal.size() == 1 and detail_group.maps.normal[0].normal_convention == "gl", "OpenGL normal preferred over DirectX alternate")
	var detail := Importer.load_set(detail_group, assignments(detail_group))
	check(detail.ok and detail.material.normal_enabled and detail.material.ao_enabled and detail.material.heightmap_enabled and detail.material.heightmap_scale == 5.0, "Broken Wall imports normal, AO and displacement with conservative default depth")
	var metal_pack := folder.path_join("metal_0084.zip")
	var metal_files := {}
	for suffix in ["ao", "color", "height", "metallic", "normal_directx", "normal_opengl", "roughness", "preview"]:
		metal_files["metal_0084_" + suffix + "_4k.png"] = pixels(Color.GRAY).save_png_to_buffer()
	metal_files["metal_0084_description.txt"] = "Description".to_utf8_buffer()
	zip(metal_pack, metal_files)
	var metal_found := Importer.discover(PackedStringArray([metal_pack]))
	check(metal_found.ok and metal_found.sets.size() == 1, "metal material prefix and full normal suffixes remain one texture set")
	var metal_group: Dictionary = metal_found.sets[0]
	for channel in Library.Source.CHANNELS:
		check(metal_group.maps[channel].size() == 1, "metal pack auto-detects one " + str(channel) + " map")
	check(metal_group.maps.ao[0].label == "metal_0084_ao_4k.png" and metal_group.maps.metallic[0].label == "metal_0084_metallic_4k.png", "AO is not mistaken for metallic")
	check(metal_group.maps.normal[0].label == "metal_0084_normal_opengl_4k.png", "OpenGL preferred with full convention suffixes")
	check(Importer.identify("metal_0084_normal_directx_4k.png").normal_convention == "dx", "DirectX convention recognized for manual selection and conversion")
	check(metal_group.ignored.size() == 1 and metal_group.candidates.size() == 8, "preview skipped automatically but supported images remain available manually")
	check(Importer.identify("metal_0084.png").channel.is_empty(), "material name alone is not a metallic map")
	check(Importer.identify("metal_base_color_4k.png").channel == "albedo" and Importer.identify("metal_base_color_4k.png").name == "Metal", "compound base-color suffix is removed together")
	var review := Editor.new()
	root.add_child(review)
	review._import_sets = metal_found.sets
	review._select_import_set(0)
	for channel in Library.Source.CHANNELS:
		var options: OptionButton = review.import_channels[channel]
		check(options.item_count == 9 and options.selected == 1, "manual " + str(channel) + " dropdown lists all images once and defaults to matching map")
	review.queue_free()
	var exr_pack := folder.path_join("pebbles.zip")
	zip(exr_pack, {"textures/pebbles_diff_1k.jpg": pixels(Color.GRAY).save_jpg_to_buffer(), "textures/pebbles_disp_1k.png": pixels(Color.GRAY).save_png_to_buffer(), "textures/pebbles_nor_gl_1k.exr": PackedByteArray([1]), "textures/pebbles_rough_1k.exr": PackedByteArray([1])})
	var exr_sets := Importer.discover(PackedStringArray([exr_pack]))
	check(exr_sets.ok and exr_sets.sets.size() == 1 and exr_sets.sets[0].ignored.size() == 2, "EXR normal and roughness are reported rather than silently dropped")
	var exr_group: Dictionary = exr_sets.sets[0]
	var exr_result := Importer.load_set(exr_group, assignments(exr_group))
	check(exr_result.ok and exr_result.message.contains("EXR is not supported") and exr_result.message.contains("derive smooth lighting"), "import explains unsupported formats and height-normal fallback without decoding EXR")
	var dx_path := source.path_join("Direct_nor_dx_2K.png")
	write(dx_path, pixels(Color(0.8, 0.7, 1)).save_png_to_buffer())
	var dx_group: Dictionary = Importer.discover(PackedStringArray([dx_path])).sets[0]
	var dx_import := Importer.load_set(dx_group, assignments(dx_group))
	check(dx_import.ok and dx_import.material.normal_texture.get_image().get_pixel(0, 0).g < 0.31 and dx_import.message.contains("DirectX"), "DirectX-only pack flips green and explains conversion")
	for extension in ["png", "jpg", "webp"]:
		var image := pixels(Color(0.3, 0.6, 0.9))
		var bytes := image.save_png_to_buffer() if extension == "png" else (image.save_jpg_to_buffer() if extension == "jpg" else image.save_webp_to_buffer())
		var path := source.path_join("sample." + extension)
		write(path, bytes)
		var loaded := Importer.load_texture({"path": path, "label": path.get_file()})
		check(loaded.ok and loaded.texture.get_size() == Vector2(8, 4), "decode bounded " + extension + " image")
	var damaged := pixels(Color.WHITE).save_png_to_buffer()
	damaged[16] = 127
	write(source.path_join("huge.png"), damaged)
	check(not Importer.load_texture({"path": source.path_join("huge.png"), "label": "huge.png"}).ok, "reject oversized PNG before decoding")
	write(source.path_join("broken.png"), PackedByteArray([1, 2, 3]))
	check(not Importer.load_texture({"path": source.path_join("broken.png"), "label": "broken.png"}).ok, "reject invalid texture")
	var archive := folder.path_join("pack.zip")
	zip(archive, {"Copper/Copper_BaseColor_2K.png": pixels(Color.RED).save_png_to_buffer(), "Copper/Copper_Roughness_2K.png": pixels(Color.GRAY).save_png_to_buffer(), "Copper/Copper_BaseColor_4K.png": pixels(Color.GREEN).save_png_to_buffer(), "Stone/Stone_Albedo.png": pixels(Color.BLUE).save_png_to_buffer(), "readme.txt": "read me".to_utf8_buffer()})
	var pack := Importer.discover(PackedStringArray([archive]))
	check(pack.ok and pack.sets.size() == 3, "nested ZIP separates materials and resolution variants")
	for set in pack.sets:
		check(Importer.load_set(set, assignments(set)).ok, "selected ZIP set decodes without extracting files")
	check(not DirAccess.dir_exists_absolute(folder.path_join("Copper")), "ZIP import creates no extracted folders")
	var unsafe := folder.path_join("unsafe.zip")
	zip(unsafe, {"../escape.png": pixels(Color.RED).save_png_to_buffer()})
	check(not Importer.discover(PackedStringArray([unsafe])).ok, "ZIP traversal rejected")
	zip(unsafe, {"Map.png": pixels(Color.RED).save_png_to_buffer(), "map.png": pixels(Color.RED).save_png_to_buffer()})
	check(not Importer.discover(PackedStringArray([unsafe])).ok, "ZIP duplicate paths rejected case-insensitively")
	var bomb := FileAccess.get_file_as_bytes(archive)
	for index in range(bomb.size() - 46):
		if bomb.decode_u32(index) == 0x02014b50:
			bomb.encode_u32(index + 24, Importer.MAX_FILE_BYTES + 1)
			break
	write(unsafe, bomb)
	check(not Importer.zip_manifest(unsafe).ok, "expanded ZIP size checked before decompression")
	write(unsafe, PackedByteArray([1, 2, 3]))
	check(not Importer.zip_manifest(unsafe).ok, "truncated ZIP fails cleanly")
	var godot_material: StandardMaterial3D = imported.material.duplicate()
	godot_material.resource_name = "Copper native"
	godot_material.normal_enabled = true
	godot_material.emission_enabled = true
	godot_material.normal_texture = ImageTexture.create_from_image(pixels(Color(0.5, 0.5, 1)))
	godot_material.uv1_scale = Vector3(2, 3, 1)
	var native := source.path_join("native.tres")
	ResourceSaver.save(godot_material, native)
	var converted := Importer.discover(PackedStringArray([native]))
	check(converted.ok and converted.material.resource_name == "Copper native" and converted.material.uv1_scale == Vector3(2, 3, 1), "Godot import copies name and supported placement")
	check(converted.message.contains("Emission") and converted.material.normal_enabled and converted.material.ao_enabled and godot_material.emission_enabled, "supported detail maps retained and unsupported features reported without modifying source")
	var binary := source.path_join("native.res")
	ResourceSaver.save(godot_material, binary)
	check(Importer.discover(PackedStringArray([binary])).ok, "binary Godot material import")
	var shader := ShaderMaterial.new()
	ResourceSaver.save(shader, source.path_join("shader.tres"))
	check(not Importer.discover(PackedStringArray([source.path_join("shader.tres")])).ok, "shader material rejected")
	var missing_text := '[gd_resource type="StandardMaterial3D" load_steps=2 format=3]\n[ext_resource type="Texture2D" path="res://missing_material_texture.png" id="1"]\n[resource]\nalbedo_texture = ExtResource("1")\n'
	write(source.path_join("missing.tres"), missing_text.to_utf8_buffer())
	var missing := Importer.discover(PackedStringArray([source.path_join("missing.tres")]))
	check(not missing.ok and missing.message.contains("missing_material_texture"), "missing dependencies identified before resource loading")
	var choice := Library.resolve(imported.material)
	choice.name = "Imported Copper"
	var saved := Library.save_new(choice, folder.path_join("library"))
	check(saved.ok and saved.path.ends_with("Imported Copper/Imported Copper.tres"), "material folder and filename preserve entered spaces and capitalization")
	if not saved.ok:
		push_error(saved.message)
		quit(1)
		return
	var text := FileAccess.get_file_as_string(saved.path)
	check(text.contains("ext_resource") and not text.contains("PackedByteArray"), "saved material references external textures instead of embedding pixels")
	for channel in Library.Source.CHANNELS:
		check(FileAccess.file_exists(saved.path.get_base_dir().path_join("textures/" + str(channel) + Library.Source.HeightMap.extension(channel))), "owned texture saved: " + str(channel))
	var reload := Library.resolve(ResourceLoader.load(saved.path, "StandardMaterial3D", ResourceLoader.CACHE_MODE_IGNORE))
	check(reload.ok and reload.source.get_fingerprint() == choice.source.get_fingerprint(), "saved material reload preserves all supported channels")
	check(not Library.save_new(choice, folder.path_join("library")).ok, "duplicate material folder cannot overwrite originals")
	var legacy_choice := choice.duplicate()
	legacy_choice.name = "Legacy"
	write(folder.path_join("library/Legacy.tres"), "existing resource".to_utf8_buffer())
	check(not Library.save_new(legacy_choice, folder.path_join("library")).ok and FileAccess.get_file_as_string(folder.path_join("library/Legacy.tres")) == "existing resource", "legacy flat material is protected from name collision")
	DirAccess.remove_absolute(folder.path_join("library/Legacy.tres"))
	var failed := folder.path_join("failed")
	var partial := failed.path_join("textures/albedo.png")
	write(partial, pixels(Color.WHITE).save_png_to_buffer())
	Library._rollback_new(failed, [partial], "Simulated write failure")
	check(not DirAccess.dir_exists_absolute(failed) and FileAccess.file_exists(saved.path), "rollback removes only the newly owned partial output")
	var library := Library.new()
	library.scan(folder.path_join("library"), folder.path_join("absent"))
	check(library.entries.size() == 3 and library.entries[2].path == saved.path, "recursive library discovers folder-based material")
	var editor := Editor.new()
	root.add_child(editor)
	editor.popup_centered(Vector2i(760, 540))
	await process_frame
	editor._import_files(PackedStringArray([albedo]))
	await wait_task(editor.task)
	check(not editor.import_review.visible and editor.import_message.contains("Emission"), "skipped maps remain available in import feedback without interrupting automatic assignment")
	check(editor.title_edit.text == "Copper" and editor.textures.size() == 6, "unambiguous import populates editor draft")
	# Import completion schedules the separate, debounced live-preview worker.
	var preview_deadline := Time.get_ticks_msec() + 10000
	while (editor._preview_ready_key != editor._preview_key() or not editor.timer.is_stopped()) and Time.get_ticks_msec() < preview_deadline:
		await process_frame
	check(editor.preview.pending != null and not editor.import_review.visible, "unambiguous import refreshes sphere without extra selection step")
	editor._import_files(PackedStringArray([archive]))
	await wait_task(editor.task)
	await process_frame
	await process_frame
	check(editor.import_review.visible and editor.title_edit.text == "Copper", "multi-set import asks before replacing draft")
	check(editor.import_review.size.y <= 400, "material set review keeps confirmation buttons within a compact dialog")
	editor.import_sets.select(2)
	editor._select_import_set(2)
	check(editor.import_channels[&"roughness"].item_count == 5 and editor.import_channels[&"roughness"].selected == 0, "manual fallback includes other sets without auto-assigning an unrelated map")
	editor._accept_import_set()
	await wait_task(editor.task)
	check(editor.title_edit.text == "Stone" and editor.textures.size() == 1 and editor.metallic.value == 0, "choosing a new set clears stale maps and values")
	var before := editor.title_edit.text
	editor._import_files(PackedStringArray([archive]))
	await wait_task(editor.task)
	editor.import_review.canceled.emit()
	editor.import_review.hide()
	check(editor.title_edit.text == before, "canceling review preserves existing draft")
	write(source.path_join("Copper_Albedo_2K.png"), pixels(Color.BLUE).save_png_to_buffer())
	editor._import_files(PackedStringArray([albedo]))
	await wait_task(editor.task)
	check(editor.import_review.visible and editor.import_channels[&"albedo"].selected == 0, "ambiguous albedo candidates require an explicit assignment")
	editor.import_channels[&"albedo"].select(1)
	editor._accept_import_set()
	await wait_task(editor.task)
	check(editor.textures.has(&"albedo"), "review accepts an explicit ambiguous-map choice")
	check(editor.size.y <= 600, "import review does not expand main dialog beyond usable height")
	editor.hide()
	check(FileAccess.get_file_as_bytes(albedo) == pixels(Color(0.8, 0.2, 0.1)).save_png_to_buffer(), "import and review preserve original files")
	check(not DirAccess.dir_exists_absolute(folder.path_join("library/copper")), "canceling creation writes no material")
	editor.queue_free()
	await process_frame
	# A fresh process verifies these same outputs after Godot's real PNG import.
	write("res://material_import_fixture/latest.txt", saved.path.to_utf8_buffer())
	print("Material import: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)


func wait_task(task) -> void:
	var deadline := Time.get_ticks_msec() + 10000
	while task.busy() and Time.get_ticks_msec() < deadline:
		await create_timer(0.01).timeout
	check(not task.busy(), "material background work completes")
