extends SceneTree
const Reader := preload("res://addons/GDDraw/gddraw_blend_images.gd")
const Importer := preload("res://addons/GDDraw/gddraw_material_import.gd")
const MaterialPanel := preload("res://addons/GDDraw/gddraw_material_panel.gd")
var checks := 0
var failures := 0
var base := "res://blend_images_fixture/run_%d" % Time.get_ticks_usec()

func _initialize() -> void: run.call_deferred()
func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func number(bytes: PackedByteArray, value: int, size: int) -> void:
	for index in size: bytes.append((value >> (8 * index)) & 255)

func pad(bytes: PackedByteArray) -> void:
	while bytes.size() % 4: bytes.append(0)

func block(code: String, bytes: PackedByteArray, address: int, schema: int, pointer: int, modern: bool) -> PackedByteArray:
	var result := code.to_ascii_buffer()
	if modern:
		number(result, schema, 4)
		number(result, address, 8)
		number(result, bytes.size(), 8)
		number(result, 1, 8)
	else:
		number(result, bytes.size(), 4)
		number(result, address, pointer)
		number(result, schema, 4)
		number(result, 1, 4)
	result.append_array(bytes)
	return result

func fixture(image: PackedByteArray, pointer := 8, modern := false, filename := "Stone_BaseColor.png", packed := true, payload_address := 300) -> PackedByteArray:
	var names := ["byte", "size", "seek", "*data", "*next", "*prev", "*packedfile", "filepath[128]"]
	var types := ["char", "int", "void", "Raw", "PackedFile", "ImagePackedFile"]
	var dna := "SDNANAME".to_ascii_buffer()
	number(dna, names.size(), 4)
	for name in names: dna.append_array(name.to_ascii_buffer()); dna.append(0)
	pad(dna)
	dna.append_array("TYPE".to_ascii_buffer())
	number(dna, types.size(), 4)
	for type in types: dna.append_array(type.to_ascii_buffer()); dna.append(0)
	pad(dna)
	dna.append_array("TLEN".to_ascii_buffer())
	for size in [1, 4, 0, 1, 8 + pointer, 3 * pointer + 128]: number(dna, size, 2)
	pad(dna)
	dna.append_array("STRC".to_ascii_buffer())
	number(dna, 3, 4)
	for definition in [[3, 1, 0, 0], [4, 3, 1, 1, 1, 2, 2, 3], [5, 4, 5, 4, 5, 5, 4, 6, 0, 7]]:
		for value in definition: number(dna, value, 2)
	var result := ("BLENDER17-01v0502" if modern else ("BLENDER-v405" if pointer == 8 else "BLENDER_v280")).to_ascii_buffer()
	var record := PackedByteArray()
	number(record, 0, pointer)
	number(record, 0, pointer)
	number(record, 200 if packed else 0, pointer)
	var label := filename.to_utf8_buffer()
	label.resize(128)
	record.append_array(label)
	result.append_array(block("DATA", record, 100, 2, pointer, modern))
	var packed_file := PackedByteArray()
	number(packed_file, image.size(), 4)
	number(packed_file, 0, 4)
	number(packed_file, payload_address, pointer)
	result.append_array(block("DATA", packed_file, 200, 1, pointer, modern))
	result.append_array(block("DATA", image, 300, 0, pointer, modern))
	result.append_array(block("DNA1", dna, 400, 0, pointer, modern))
	result.append_array(block("ENDB", PackedByteArray(), 0, 0, pointer, modern))
	return result

func write(name: String, bytes: PackedByteArray) -> String:
	var path := base.path_join(name)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(bytes)
	file.close()
	return path

func wait_task(task) -> void:
	var deadline := Time.get_ticks_msec() + 15000
	while task.busy() and Time.get_ticks_msec() < deadline: await process_frame
	check(not task.busy(), "background import completes")

func run() -> void:
	var image := Image.create(8, 4, false, Image.FORMAT_RGB8)
	image.fill(Color(0.2, 0.4, 0.6))
	var png := image.save_png_to_buffer()
	var raw := fixture(png)
	var path := ""
	for variant in [fixture(png, 4), raw, fixture(png, 8, true), raw.compress(FileAccess.COMPRESSION_GZIP), raw.compress(FileAccess.COMPRESSION_ZSTD)]:
		path = write("version_%d.blend" % checks, variant)
		var parsed := Reader.read(path)
		check(parsed.ok, "old/new/32-bit and compressed headers read: " + parsed.get("message", ""))
		if parsed.ok:
			check(parsed.files.size() == 1 and parsed.files[0].bytes == png, "packed image bytes recovered exactly")
	var concatenated := raw.slice(0, 31).compress(FileAccess.COMPRESSION_ZSTD)
	concatenated.append_array(raw.slice(31).compress(FileAccess.COMPRESSION_ZSTD))
	var packed_path := write("material/Stone.blend", concatenated)
	var packed_result := Reader.read(packed_path)
	check(packed_result.ok and packed_result.files[0].bytes == png, "concatenated Zstandard frames preserve block boundaries")
	var sets := Importer.discover(PackedStringArray([packed_path]))
	check(sets.ok and sets.sets[0].requires_review and sets.sets[0].maps.albedo.size() == 1, "embedded names classify channels and always require review")
	var decoded := Importer.load_set(sets.sets[0], {&"albedo": sets.sets[0].maps.albedo[0]})
	check(decoded.ok and decoded.images[&"albedo"].get_size() == Vector2i(8, 4) and decoded.message.contains("without Blender"), "embedded pixels decode through existing import pipeline with conversion limitations")
	check(Importer.discover(PackedStringArray([packed_path.get_base_dir()])).ok, "download folder automatically discovers its one blend file")
	write("material/Other.blend", raw)
	check(not Importer.discover(PackedStringArray([packed_path.get_base_dir()])).ok, "multiple blend files require an explicit selection")
	for cut in [0, 7, 12, 30, raw.size() - 10]:
		check(not Reader.read(write("truncated.blend", raw.slice(0, cut))).ok, "truncated blend rejected")
	check(not Reader.read(write("missing-pointer.blend", fixture(png, 8, false, "Stone_BaseColor.png", true, 999))).ok, "unresolved packed data pointer rejected")
	var external := Reader.read(write("external.blend", fixture(png, 8, false, "C:/private/image.png", false)))
	check(not external.ok and external.message.contains("external"), "external image references are not followed")
	var excessive := PackedByteArray([0x28, 0xb5, 0x2f, 0xfd, 0xe0])
	number(excessive, Reader.MAX_OUTPUT + 1, 8)
	check(not Reader.read(write("oversized.blend", excessive)).ok, "oversized decompression refused before allocating")
	var unsafe_name := Reader.read(write("name.blend", fixture(png, 8, false, "../../outside/Stone_BaseColor.png")))
	check(unsafe_name.ok and unsafe_name.files[0].label == "Stone_BaseColor.png" and not FileAccess.file_exists("res://outside/Stone_BaseColor.png"), "embedded paths used as labels only, never extracted to disk")
	var job := Importer.Library.Job.new()
	job.cancel()
	check(not Reader.read(packed_path, job).ok, "cancelled extraction returns without decoding")
	var panel := MaterialPanel.new()
	root.add_child(panel)
	check(panel.can_drop_sources(PackedStringArray([packed_path])), "blend file drag accepted")
	panel.drop_sources(PackedStringArray([packed_path]))
	await wait_task(panel.editor.task)
	check(panel.editor.import_review.visible and panel.editor.textures.is_empty(), "drop opens review before changing draft")
	panel.editor._accept_import_set()
	await wait_task(panel.editor.task)
	for frame in 4: await process_frame
	check(panel.editor.textures.has(&"albedo") and panel.editor.size.y <= 650, "accepted blend image appears in compact material editor")
	for channel in [&"albedo", &"normal"]:
		panel.editor.texture_labels[channel].pressed.emit()
		check(Importer.Paths.path_key(panel.editor.picker.current_dir) == Importer.Paths.path_key(packed_path.get_base_dir()), "packed blend channel picker starts beside the blend for " + str(channel))
		panel.editor.picker.hide()
	panel.editor.reassign_button.pressed.emit()
	await wait_task(panel.editor.task)
	check(panel.editor.import_review.visible and panel.editor.import_channels[&"albedo"].get_selected_metadata().blend_image == "Stone_BaseColor.png", "source button rereads packed blend maps and restores the assignment")
	panel.editor.import_channels[&"emission"].select(1)
	panel.editor._accept_import_set()
	await wait_task(panel.editor.task)
	check(panel.editor.textures.has(&"emission") and panel.editor.emission_color.color == Color.WHITE, "packed texture can be reassigned to a new emission channel")
	check(FileAccess.get_file_as_bytes(packed_path) == concatenated, "source blend unchanged after import")
	panel.editor.hide()
	panel.queue_free()
	await process_frame
	# Optional local corpus: no proprietary asset is committed with the tests.
	var corpus := OS.get_environment("GDDRAW_BLEND_FIXTURES")
	if not corpus.is_empty():
		for folder in DirAccess.get_directories_at(corpus):
			for file in DirAccess.get_files_at(corpus.path_join(folder)):
				if file.get_extension() != "blend": continue
				var source := corpus.path_join(folder).path_join(file)
				var before := FileAccess.get_sha256(source)
				var result := Importer.discover(PackedStringArray([source]))
				check(result.ok, "real download reads: " + file + " " + result.get("message", ""))
				if result.ok:
					if folder == "prismcrest-dragon-scales":
						check(result.sets.size() == 1 and result.sets[0].name == "Prismcrest Scale Hide", "real Prismcrest precision suffix stays with its other maps")
						for channel in Importer.Library.Source.CHANNELS:
							check(result.sets[0].maps[channel].size() == (0 if channel == &"emission" else 1), "real Prismcrest auto-assigns available " + str(channel))
					if folder == "dragon-emission-scales":
						check(result.sets.size() == 1 and result.sets[0].name == "Dragon Scales 001", "real Dragon copy suffix stays with the other maps")
						for channel in [&"heightmap", &"normal", &"roughness"]:
							check(result.sets[0].maps[channel].size() == 1, "real Dragon auto-assigns " + str(channel))
						check(result.sets[0].maps.emission.size() == 1 and result.sets[0].ignored.is_empty() and result.sets[0].maps.albedo.is_empty() and result.sets[0].maps.metallic.is_empty() and result.sets[0].maps.ao.is_empty(), "real Dragon imports emission without inventing missing maps")
					for candidate in result.sets[0].candidates:
						check(Importer.load_image(candidate, {}).ok, "real packed image decodes: " + candidate.label)
				check(FileAccess.get_sha256(source) == before, "real source unchanged")
	print("Blend images: %d assertions, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)
