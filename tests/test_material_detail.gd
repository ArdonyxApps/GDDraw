extends "res://tests/test_material_persistence.gd"

const Library := preload("res://addons/GDDraw/gddraw_material_library.gd")
const Preview := preload("res://addons/GDDraw/gddraw_material_preview.gd")
const Importer := preload("res://addons/GDDraw/gddraw_material_import.gd")
const Export := preload("res://addons/GDDraw/gddraw_material_export.gd")

func _run() -> void:
	normal_conversion()
	packed_normal_parity()
	composition_and_history()
	archive_detail()
	for path in temporary_paths: DirAccess.remove_absolute(path)
	print("Material detail: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)

func packed_normal_parity() -> void:
	# Cover every RG pair, with varying blue/alpha that reconstruction ignores.
	var bytes := PackedByteArray()
	bytes.resize(65536 * 4)
	for i in range(65536):
		bytes[i * 4] = i & 255
		bytes[i * 4 + 1] = i >> 8
		bytes[i * 4 + 2] = (i * 7) & 255
		bytes[i * 4 + 3] = (i * 3) & 255
	var input := Image.create_from_data(256, 256, false, Image.FORMAT_RGBA8, bytes)
	for strength in [0.0, 0.37, 1.0]:
		for directx in [false, true]:
			var expected := bytes.duplicate()
			for i in range(65536):
				var x := bytes[i * 4] / 127.5 - 1.0
				var y := bytes[i * 4 + 1] / 127.5 - 1.0
				if directx: y = -y
				var normal := Vector3(x, y, sqrt(maxf(0, 1.0 - x * x - y * y))).normalized()
				normal = Vector3(0, 0, 1).lerp(normal, strength).normalized()
				expected[i * 4] = roundi((normal.x * 0.5 + 0.5) * 255)
				expected[i * 4 + 1] = roundi((normal.y * 0.5 + 0.5) * 255)
				expected[i * 4 + 2] = roundi((normal.z * 0.5 + 0.5) * 255)
				expected[i * 4 + 3] = 255
			check(Source.NormalMap.prepare(input, strength, directx).get_data() == expected, "packed normals match legacy byte conversion for every RG pair")
	check(input.get_data() == bytes, "normal preparation preserves its input")
	var job := Library.Job.new()
	job.cancel()
	check(Source.NormalMap.prepare(input, 1.0, false, job) == null, "normal preparation remains cancellable")


func direction(color: Color) -> Vector3:
	return Vector3(color.r * 2 - 1, color.g * 2 - 1, color.b * 2 - 1)

func detail_source():
	var normal := Source.NormalMap.prepare(solid(Vector2i(2, 3), Color(0.8, 0.3, 1)))
	var ao := solid(Vector2i(2, 3), Color(0.2, 0, 0), Image.FORMAT_R8)
	return Source.create(Color.WHITE, 0.8, 0, {&"normal": normal, &"ao": ao})

func normal_conversion() -> void:
	var gl := solid(Vector2i(2, 3), Color(0.8, 0.3, 0))
	var dx := gl.duplicate() as Image
	var bytes := dx.get_data()
	for i in range(0, bytes.size(), 4): bytes[i + 1] = 255 - bytes[i + 1]
	dx.set_data(2, 3, false, Image.FORMAT_RGBA8, bytes)
	var expected := Source.NormalMap.prepare(gl)
	check(expected.get_data() == Source.NormalMap.prepare(dx, 1, true).get_data(), "DirectX flip reconstructs identical OpenGL directions")
	check(expected.get_data() == Source.NormalMap.prepare(expected).get_data(), "canonical normal maps survive repeated resolution")
	check(absf(direction(expected.get_pixel(0, 0)).length() - 1) < 0.01, "normal RG decoded and reconstructed to unit vector")
	check(Source.NormalMap.prepare(gl, 0).get_pixel(0, 0) == Source.NormalMap.FLAT, "zero normal strength produces flat map")
	check(Source.NormalMap.prepare(gl, 0.5).get_pixel(0, 0).r < expected.get_pixel(0, 0).r, "normal strength reduces surface slope")
	for name in ["broken_wall_diff_4k.jpg", "broken_wall_ao_4k.jpg", "broken_wall_disp_4k.jpg", "broken_wall_nor_dx_4k.jpg", "broken_wall_nor_gl_4k.jpg", "broken_wall_rough_4k.jpg"]:
		check(Importer.identify(name).key == Importer.identify("broken_wall_diff_4k.jpg").key, "pack groups by material and resolution: " + name)
	var native := StandardMaterial3D.new()
	native.normal_texture = ImageTexture.create_from_image(gl)
	native.ao_texture = ImageTexture.create_from_image(gl)
	check(not Library.resolve(native).source.has_image(&"normal") and not Library.resolve(native).source.has_image(&"ao"), "disabled Godot detail slots remain inactive")
	native.normal_enabled = true
	native.normal_scale = 0.5
	native.ao_enabled = true
	native.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	var resolved := Library.resolve(native)
	check(resolved.ok and resolved.source.get_image_copy(&"normal").get_data() == Source.NormalMap.prepare(gl, 0.5).get_data(), "Godot normal strength baked once into snapshot")
	check(absf(resolved.source.sample(&"ao", Vector2.ZERO, false).r - 0.3) < 0.01, "AO selector uses linear scalar channel")
	native.ao_on_uv2 = true
	check(not Library.resolve(native).ok, "unsupported AO UV2 mapping cannot silently change appearance")

func composition_and_history() -> void:
	var session = make_session()
	var target = session.get_active_target()
	var group: String = target.add_group("Detail group")
	var mask := solid(target.size, Color.WHITE, Image.FORMAT_R8)
	mask.fill_rect(Rect2i(0, 0, 2, 6), Color.BLACK)
	var layer = Payload.create(detail_source(), mask)
	var id: String = target.add_material_layer(layer, group)
	target.set_node_opacity(group, 0.5)
	var output: Dictionary = target.composite_channels()
	check(output.normal.get_pixel(0, 0) == Source.NormalMap.FLAT and output.ao.get_pixel(0, 0).r == 1, "unpainted pixels use flat normal and white AO")
	check(absf(output.ao.get_pixel(4, 3).r - 0.6) < 0.01, "AO blends with shared coverage and group opacity")
	var expected := Vector3(0, 0, 1).lerp(direction(layer.get_source().sample(&"normal", Vector2.ZERO, false)), 0.5).normalized()
	check(direction(output.normal.get_pixel(4, 3)).distance_to(expected) < 0.02, "normal coverage blends directions then normalizes")
	var color_group: String = target.add_group("Color overlay")
	target.add_paint_layer("Color", solid(target.size, Color.RED), color_group)
	check(target.composite_channels().normal.get_data() == output.normal.get_data() and target.composite_channels().ao.get_data() == output.ao.get_data(), "color-only group leaves surface detail intact")
	var preview := Preview.new()
	for channel in [&"normal", &"ao"]:
		var region := Rect2i(1, 1, 5, 4)
		var actual := preview.composite(target, region, channel)
		if channel == &"ao": actual.convert(Image.FORMAT_R8)
		check(actual.get_data() == output[channel].get_region(region).get_data(), "cached regional preview matches full compositor: " + str(channel))
	var state: Dictionary = session.capture_state()
	session.mark_layered_saved()
	check(target.replace_material_source(id, Source.create()), "replace normal/AO source")
	check(session.is_layered_dirty(), "detail-only edit marks artwork dirty")
	check(session.restore_state(state), "restore detailed history snapshot")
	target = session.get_active_target()
	check(target.composite_channels().normal.get_data() == output.normal.get_data(), "undo restores exact normal directions")
	target.replace_material_coverage(id, solid(target.size, Color.BLACK, Image.FORMAT_R8))
	check(target.composite_channels().normal.get_pixel(4, 3) == Source.NormalMap.FLAT and target.composite_channels().ao.get_pixel(4, 3).r == 1, "erasing shared coverage reveals neutral detail")

func archive_detail() -> void:
	var session = make_session()
	var target = session.get_active_target()
	target.add_material_layer(Payload.create(detail_source(), solid(target.size, Color.WHITE, Image.FORMAT_R8)))
	var expected: Dictionary = target.composite_channels()
	var path := path_for_test()
	check(Document.save_session(session, path).ok, "detail archive writes")
	var restored = make_session()
	check(Document.load_into_session(path, restored).ok, "detail archive opens independently of texture files")
	for channel in [&"normal", &"ao"]:
		check(restored.get_active_target().composite_channels()[channel].get_data() == expected[channel].get_data(), "archive preserves exact " + str(channel))
	var build: Dictionary = Document._build_archive(session)
	var manifest: Dictionary = JSON.parse_string(build.files[Document.MANIFEST_PATH].get_string_from_utf8())
	manifest.format_version = 6
	build.files[Document.MANIFEST_PATH] = JSON.stringify(manifest).to_utf8_buffer()
	check(not Document.load_into_session(write_archive(build.files), restored).ok, "detail maps require version seven archive")
	var textures := {}
	for channel in Source.CHANNELS: textures[channel] = ImageTexture.create_from_image(expected[channel])
	var material := Export.make_material(textures, StandardMaterial3D.new())
	check(material.normal_enabled and material.normal_scale == 1 and material.normal_texture == textures.normal, "export enables baked normal texture")
	check(material.ao_enabled and material.ao_texture == textures.ao and material.ao_texture_channel == BaseMaterial3D.TEXTURE_CHANNEL_RED, "export enables linear AO texture")
