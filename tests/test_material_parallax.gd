extends "res://tests/test_material_detail.gd"
const Editor := preload("res://addons/GDDraw/gddraw_material_editor.gd")
const Asset := preload("res://addons/GDDraw/gddraw_material_asset.gd")
const Warning := preload("res://addons/GDDraw/gddraw_displacement_warning.gd")
var captured := {}

func wait_task(task) -> void:
	var deadline := Time.get_ticks_msec() + 20000
	while task.busy() and Time.get_ticks_msec() < deadline: await process_frame
	check(not task.busy(), "material job completes")

func _run() -> void:
	var editor := Editor.new()
	root.add_child(editor)
	editor.created.connect(func(choice): captured = choice)
	if "--reload" in OS.get_cmdline_user_args():
		editor.open_material({"path": FileAccess.get_file_as_string("res://parallax_fixture/latest.txt")})
		check(not editor.use_parallax.button_pressed and not editor.use_parallax.disabled, "fresh process restores disabled parallax with height available")
		check(editor.height_depth.value == 0 and editor.height_invert.button_pressed, "fresh process restores zero depth and inversion")
		check(absf(editor.textures[&"heightmap"].get_image().get_pixel(0, 0).r - 0.25) < 0.001, "fresh process retains original height even at zero depth")
	else:
		await exercise(editor)
	editor.hide()
	editor.queue_free()
	await process_frame
	print("Material parallax: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)

func exercise(editor) -> void:
	var base := "res://parallax_fixture/run_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(base)
	var input := solid(Vector2i(8, 4), Color(0.25, 0, 0), Image.FORMAT_RF)
	var texture := ImageTexture.create_from_image(input)
	var legacy := StandardMaterial3D.new()
	legacy.heightmap_texture = texture
	legacy.heightmap_enabled = true
	legacy.heightmap_scale = 5
	var old_choice := Library.resolve(legacy)
	check(old_choice.ok and old_choice.source.get_parallax(), "existing native materials retain enabled parallax")
	editor.open_new()
	check(not editor.use_parallax.button_pressed and editor.use_parallax.disabled, "new material defaults parallax off")
	var imported := Importer.materialize_set({"ok": true, "name": "Height", "images": {&"heightmap": input}, "labels": {&"heightmap": "Stone_Height.png"}, "message": ""})
	editor._populate_import(imported)
	check(not editor.use_parallax.button_pressed and not editor.use_parallax.disabled, "new texture import retains height without enabling parallax")
	check(editor.height_depth.value == 5 and editor.textures.has(&"heightmap"), "new import keeps default depth and map")
	editor.displacement_controls.toggle.set_pressed_no_signal(false)
	var off := Library.resolve(editor.material())
	check(off.ok and off.source.has_image(&"heightmap") and not off.source.get_parallax(), "painting source retains height independently of parallax")
	editor.use_parallax.button_pressed = true
	var on := Library.resolve(editor.material())
	check(on.source.get_fingerprint() != off.source.get_fingerprint(), "parallax changes invalidate cached source")
	check(on.source.get_image_copy(&"heightmap").get_data() == off.source.get_image_copy(&"heightmap").get_data(), "parallax toggle does not alter height values")
	check(editor.material().heightmap_enabled, "parallax on enables native height rendering")
	editor.use_parallax.button_pressed = false
	editor.height_depth.value = 0
	editor.height_invert.button_pressed = true
	editor._create()
	await wait_task(editor.task)
	check(captured.get("ok", false) and not captured.source.get_parallax(), "creation retains explicit off setting")
	var saved := Library.save_new(captured, base.path_join("library"))
	check(saved.ok and saved.material is StandardMaterial3D and not saved.material.heightmap_enabled, "saved standard material disables parallax")
	editor.hide()
	editor.open_material({"path": saved.path})
	check(not editor.use_parallax.button_pressed and editor.height_depth.value == 0 and editor.height_invert.button_pressed, "reopen restores toggle, zero depth and inversion")
	check(absf(editor.textures[&"heightmap"].get_image().get_pixel(0, 0).r - 0.25) < 0.001, "zero-depth save retains original input for later edits")
	editor.height_depth.value = 7
	editor.use_parallax.button_pressed = true
	editor._create()
	await wait_task(editor.task)
	var updated := Asset.finish_update(Asset.prepare_update(captured, saved.path, FileAccess.get_sha256(saved.path)))
	check(updated.ok and updated.material.heightmap_enabled, "Save Changes enables parallax in saved material")
	editor.hide()
	editor.open_material({"path": saved.path})
	check(editor.use_parallax.button_pressed and editor.height_depth.value == 7, "Save Changes preserves editable depth")
	editor.use_parallax.button_pressed = false
	editor.height_depth.value = 0
	editor._create(true)
	await wait_task(editor.task)
	captured.name = "Copy"
	var copy := Library.save_new(captured, base.path_join("copies"))
	check(copy.ok and not copy.material.heightmap_enabled, "Save Copy retains parallax off")
	var marker := FileAccess.open("res://parallax_fixture/latest.txt", FileAccess.WRITE)
	marker.store_string(copy.path)
	marker.close()
	var settings := {"enabled": true, "amount": 0.1, "midlevel": 0.5, "preserve_edges": true, "edge_width": 0.1, "center_displacement": true}
	var material := Library.material_from_choice(off)
	Library.Displacement.attach(material, settings)
	check(Library.validate_settings(material).ok, "displacement accepts retained height while parallax is off")
	check(not Warning.material_settings(material).is_empty(), "displacement warnings still see disabled-parallax materials")
	var shader := Library.Displacement.output(material)
	var recovered := Library.Displacement.standard(shader)
	check(shader is ShaderMaterial and not recovered.heightmap_enabled and Source.HeightMap.has_height(recovered), "displacement shader restores independent parallax preference")
	editor.preview.show_material(material)
	check(editor.preview.has_displacement_map(), "sphere still offers mesh displacement")
	layers(off.source, on.source)
	if DisplayServer.get_name() != "headless":
		editor.hide()
		editor.open_material({"path": saved.path})
		await process_frame
		await RenderingServer.frame_post_draw
		check(editor.size.x <= 820 and editor.size.y <= 650, "height controls fit the compact editor")
		editor.get_texture().get_image().save_png("res://parallax-controls.png")
	editor.hide()
	editor.open_new()
	check(not editor.use_parallax.button_pressed and editor.use_parallax.disabled, "new session clears previous parallax state")

func layers(off, on) -> void:
	var session = make_session()
	var target = session.get_active_target()
	target.binding["material_surface"] = true
	var id: String = target.add_material_layer(Payload.create(off, solid(target.size, Color.WHITE, Image.FORMAT_R8)))
	var surface := Library.material_from_choice({"source": off})
	Export.apply_surface_displacement(surface, target)
	check(not surface.heightmap_enabled and surface.heightmap_texture != null, "painted surface keeps parallax off and height present")
	var path := path_for_test()
	check(Document.save_session(session, path).ok, "layered document saves parallax preference")
	var restored = make_session()
	check(Document.load_into_session(path, restored).ok and not Export.parallax_enabled(restored.get_active_target()), "layered document reload preserves off preference")
	target.replace_material_source(id, on)
	Export.apply_surface_displacement(surface, target)
	check(surface.heightmap_enabled, "replacing painted source with parallax-on updates output")
	target.binding["material_displacement_disabled"] = true
	Export.apply_surface_displacement(surface, target)
	check(not surface.heightmap_enabled, "surface disable still suppresses parallax")
	target.binding["material_displacement_disabled"] = false
	Export.apply_surface_displacement(surface, target)
	check(surface.heightmap_enabled, "surface re-enable restores authored parallax preference")
	# The codec itself defaults older recipes without this key to enabled.
	var codec := preload("res://addons/GDDraw/gddraw_material_archive.gd")
	var files := {}
	var encoded := codec.encode(Payload.create(on, solid(target.size, Color.WHITE, Image.FORMAT_R8)).capture_state(), files)
	encoded.material.source.erase("parallax")
	var archive_path := write_archive(files)
	var reader := ZIPReader.new()
	reader.open(archive_path)
	var decoded := codec.decode(encoded.material, reader, reader.get_files(), {})
	check(decoded.ok and Payload.from_state(decoded.state).get_source().get_parallax(), "old archives retain legacy enabled parallax")
	reader.close()
