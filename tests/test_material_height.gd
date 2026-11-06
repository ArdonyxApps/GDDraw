extends "res://tests/test_material_detail.gd"
const DisplacementWarning := preload("res://addons/GDDraw/gddraw_displacement_warning.gd")

func _run() -> void:
	height_conversion()
	height_coverage()
	layered_displacement_protection()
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
	preview.convert(Image.FORMAT_RF)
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

func layered_displacement_protection() -> void:
	var session = make_session()
	var target = session.get_active_target()
	var settings := {"enabled": true, "amount": 0.2, "midlevel": 1.0, "preserve_edges": false, "center_displacement": false, "edge_width": 0.03}
	var protected_settings := settings.duplicate()
	protected_settings.preserve_edges = true
	var dark = Source.create(Color.WHITE, 1, 0, {&"heightmap": solid(Vector2i(2, 2), Color.BLACK, Image.FORMAT_RF)}, 1.0, settings)
	var light = Source.create(Color.WHITE, 1, 0, {&"heightmap": solid(Vector2i(2, 2), Color.WHITE, Image.FORMAT_RF)}, 1.0, protected_settings)
	var base: String = target.add_material_layer(Payload.create_uniform(dark, target.size, 255))
	check(Export.displacement_settings(target) == settings, "first displacement layer supplies whole-surface settings")
	var warning := DisplacementWarning.message(target, {})
	check(warning.contains("Preserve edges is off") and not warning.contains("settings differ"), "one unprotected material warns even without a settings conflict")
	var before: Image = target.composite_channels().heightmap
	target.add_paint_layer("Color only", solid(target.size, Color.RED))
	check(target.composite_channels().heightmap.get_data() == before.get_data() and Export.displacement_settings(target) == settings, "color-only layer neither repairs nor changes displacement")
	var mask := solid(target.size, Color.BLACK, Image.FORMAT_R8)
	mask.fill_rect(Rect2i(0, 0, 2, target.size.y), Color.WHITE)
	var top: String = target.add_material_layer(Payload.create(light, mask))
	check(Export.displacement_settings(target) == protected_settings, "topmost displacement layer changes protection for the entire unbound surface")
	var blended: Image = target.composite_channels().heightmap
	check(blended.get_pixel(0, 0).r == 1.0 and blended.get_pixel(4, 0).r == 0.0, "layer coverage changes height only inside the painted area")
	warning = DisplacementWarning.message(target, {})
	check(warning.contains("settings differ") and warning.contains("Preserve edges is off"), "mixed protection explains both the conflict and unprotected source")
	target.binding["material_displacement"] = settings.duplicate()
	check(Export.displacement_settings(target) == settings, "imported or saved settings retain priority over a protected layer")
	check(target.composite_channels().heightmap.get_data() == blended.get_data(), "settings priority does not change height blending")
	target.binding.erase("material_displacement")
	target.set_node_visible(base, false)
	check(DisplacementWarning.message(target, {}).is_empty(), "hidden unprotected layers do not warn")
	check(DisplacementWarning.message(target, {"name": "Selected unprotected", "source": dark}).contains("Selected unprotected"), "selected unprotected material warns before painting")
	check(DisplacementWarning.message(target, {}, [], {}, [{"name": "Neighbor", "settings": settings}]).contains("Neighbor"), "unprotected neighboring material warns")
	target.set_node_visible(top, false)
	check(DisplacementWarning.message(target, {}).is_empty(), "color-only surface has no displacement warning")
	check(DisplacementWarning.message(target, {}, [], settings).contains("Preserve edges is off"), "unprotected preview fallback warns")
	target.set_node_visible(top, true)
	check(DisplacementWarning.message(target, {}, [BoxMesh.new()]).contains("prepared geometry"), "protected unprepared meshes retain preparation guidance")
