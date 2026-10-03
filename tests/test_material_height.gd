extends "res://tests/test_material_detail.gd"

func _run() -> void:
	height_conversion()
	height_coverage()
	for path in temporary_paths: DirAccess.remove_absolute(path)
	print("Material height: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)

func height_conversion() -> void:
	var map := solid(Vector2i(3, 2), Color.BLACK)
	map.set_pixel(1, 0, Color.GRAY)
	map.set_pixel(2, 0, Color.WHITE)
	var original := map.get_data()
	var material := StandardMaterial3D.new()
	material.heightmap_texture = ImageTexture.create_from_image(map)
	check(not Library.resolve(material).source.has_image(&"heightmap"), "disabled height slot is ignored")
	material.heightmap_enabled = true
	material.heightmap_scale = 8
	var choice := Library.resolve(material)
	check(choice.ok, "native Godot height material is accepted")
	var height: Image = choice.source.get_image_copy(&"heightmap")
	check(absf(height.get_pixel(0, 0).r - 0.5) < 0.005 and height.get_pixel(2, 0).r == 1, "depth baked toward neutral white using common scale")
	var saved := Library.material_from_choice(choice)
	check(saved.heightmap_enabled and saved.heightmap_scale == 16 and saved.heightmap_deep_parallax, "owned material uses canonical height settings")
	check(Library.resolve(saved).source.get_fingerprint() == choice.source.get_fingerprint(), "height strength is not applied twice on resource roundtrip")
	material.heightmap_flip_texture = true
	var inverted := Library.resolve(material)
	check(inverted.source.get_image_copy(&"heightmap").get_pixel(0, 0).r == 1 and inverted.source.get_image_copy(&"heightmap").get_pixel(2, 0).r < 0.51, "inverted depth maps bake to white-high height")
	material.heightmap_scale = 0
	check(Library.resolve(material).source.get_image_copy(&"heightmap").get_pixel(1, 0).r == 1, "zero depth is flat")
	material.heightmap_scale = -1
	check(not Library.resolve(material).ok, "unsupported negative depth is reported")
	material.heightmap_scale = 5
	material.heightmap_flip_tangent = true
	check(not Library.resolve(material).ok, "custom tangent convention is not silently changed by painting")
	check(map.get_data() == original, "height conversion leaves source pixels intact")
	for name in ["wall_height_4k.png", "wall_disp_4k.png", "wall_displacement_4k.png", "wall_heightmap_4k.png"]:
		check(Importer.identify(name).channel == "heightmap", "height filename recognized: " + name)

func height_coverage() -> void:
	var session = make_session()
	var target = session.get_active_target()
	var mask := solid(target.size, Color.WHITE, Image.FORMAT_R8)
	mask.fill_rect(Rect2i(0, 0, 2, 6), Color.BLACK)
	var source = Source.create(Color.WHITE, 1, 0, {&"heightmap": solid(Vector2i(2, 2), Color.BLACK, Image.FORMAT_R8)})
	var group: String = target.add_group("Height")
	var id: String = target.add_material_layer(Payload.create(source, mask), group)
	target.set_node_opacity(group, 0.5)
	var output: Dictionary = target.composite_channels()
	check(output.heightmap.get_pixel(0, 0).r == 1, "unpainted height causes no parallax shift")
	check(absf(output.heightmap.get_pixel(4, 3).r - 0.5) < 0.01, "shared coverage and group opacity blend height depth")
	var preview := Preview.new().composite(target, Rect2i(1, 1, 5, 4), &"heightmap")
	preview.convert(Image.FORMAT_R8)
	check(preview.get_data() == output.heightmap.get_region(Rect2i(1, 1, 5, 4)).get_data(), "cached region matches reference height")
	target.add_paint_layer("Color", solid(target.size, Color.RED))
	check(target.composite_channels().heightmap.get_data() == output.heightmap.get_data(), "color painting does not change depth")
	var before: Dictionary = session.capture_state()
	target.replace_material_coverage(id, solid(target.size, Color.BLACK, Image.FORMAT_R8))
	check(target.composite_channels().heightmap.get_pixel(4, 3).r == 1, "erasing reveals neutral height")
	check(session.restore_state(before) and session.get_active_target().composite_channels().heightmap.get_data() == output.heightmap.get_data(), "undo restores height exactly")
	var path := path_for_test()
	check(Document.save_session(session, path).ok, "height archive saves")
	var restored = make_session()
	check(Document.load_into_session(path, restored).ok and restored.get_active_target().composite_channels().heightmap.get_data() == output.heightmap.get_data(), "height archive reopens without library files")
	var build: Dictionary = Document._build_archive(session)
	var manifest: Dictionary = JSON.parse_string(build.files[Document.MANIFEST_PATH].get_string_from_utf8())
	manifest.format_version = 7
	build.files[Document.MANIFEST_PATH] = JSON.stringify(manifest).to_utf8_buffer()
	check(not Document.load_into_session(write_archive(build.files), restored).ok, "height payload requires version eight")
