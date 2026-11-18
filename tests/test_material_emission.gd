extends "res://tests/test_material_export.gd"
const EmissionMap := Payload.Source.Emission
const MaterialArchive := preload("res://addons/GDDraw/gddraw_material_archive.gd")
const MaterialImporter := preload("res://addons/GDDraw/gddraw_material_import.gd")
const MaterialEditor := preload("res://addons/GDDraw/gddraw_material_editor.gd")
const MaterialAsset := preload("res://addons/GDDraw/gddraw_material_asset.gd")
const Library := preload("res://addons/GDDraw/gddraw_material_library.gd")
const Reference := preload("res://addons/GDDraw/gddraw_material_compositor.gd")
const Preview := preload("res://addons/GDDraw/gddraw_material_preview.gd")
const Target := preload("res://addons/GDDraw/gddraw_paint_target.gd")
const Blend := preload("res://addons/GDDraw/gddraw_blend_model.gd")
const BlendFixture := preload("res://tests/blend_model_fixture.gd")
var folder := "res://emission_fixture/run_%d" % Time.get_ticks_usec()

func _run() -> void:
	if "--verify-imported-emission" in OS.get_cmdline_user_args():
		verify_imported_emission()
		print("Imported emission: %d assertions, %d failures" % [assertions, failures.size()])
		quit(0 if failures.is_empty() else 1)
		return
	root.size = Vector2i(1120, 820)
	root.gui_embed_subwindows = true
	DirAccess.make_dir_recursive_absolute(folder)
	values_and_blending()
	archive_roundtrip()
	await import_and_editor()
	blender_inputs()
	await painting_and_export()
	if DisplayServer.get_name() != "headless": await native_rendering()
	check(assertions >= 43, "all emission scenarios ran to completion")
	if failures.is_empty():
		var file := FileAccess.open("res://last-emission-run.txt", FileAccess.WRITE)
		file.store_string(folder)
		file.close()
	print("Material emission: %d assertions, %d failures" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)

func emissive(color := Color(4, 0, 0, 1)):
	return Payload.Source.create(Color(0.2, 0.2, 0.2), 0.6, 0.0, {}, 1.0, {}, false, color)

func channel(dock, id: String, name: StringName, uv: Vector2) -> Color:
	var target = dock._layer_session.get_target(id)
	return dock._material_surface_channels(target)[name].image.get_pixel(int(uv.x * target.size.x), int(uv.y * target.size.y))

func values_and_blending() -> void:
	var legacy = Payload.Source.create()
	check(legacy.get_value(&"emission") == Color.BLACK and not Library.material_from_choice({"source": legacy}).emission_enabled, "existing sources default to emission off")
	legacy._values.erase(&"emission")
	check(legacy.is_valid() and legacy.sample(&"emission", Vector2.ZERO, true) == Color.BLACK, "existing in-memory sources remain non-emissive after script reload")
	var material := StandardMaterial3D.new()
	material.emission_enabled = true
	material.emission = Color.RED
	material.emission_energy_multiplier = 4
	var captured := Library.resolve(material)
	check(captured.ok and captured.source.get_value(&"emission").is_equal_approx(Color(4, 0, 0)), "constant emission retains strength above one")
	var input := Image.create_empty(2, 2, false, Image.FORMAT_RGBA8)
	input.fill(Color.BLUE)
	material.emission_texture = ImageTexture.create_from_image(input)
	material.emission_operator = BaseMaterial3D.EMISSION_OP_ADD
	captured = Library.resolve(material)
	check(captured.ok and captured.source.get_image_copy(&"emission").get_pixel(0, 0).is_equal_approx(Color(4, 0, 4)), "import honors additive emission color and texture")
	material.emission = Color.WHITE
	material.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	input.fill(Color(0.5, 0.25, 0.75))
	material.emission_texture = ImageTexture.create_from_image(input)
	captured = Library.resolve(material)
	var expected := input.get_pixel(0, 0).srgb_to_linear() * 4
	check(captured.ok and absf(captured.source.sample(&"emission", Vector2.ZERO, true).r - expected.r) < 0.00001, "LDR emission converts to linear light before tint and strength")
	material.emission_on_uv2 = true
	check(not Library.resolve(material).ok, "UV2 emission is rejected explicitly rather than painted using UV1")
	material.emission_on_uv2 = false
	material.emission_energy_multiplier = NAN
	check(not Library.resolve(material).ok, "non-finite emission strength is rejected")
	check(emissive(Color(-1, 0, 0)) == null and emissive(Color(INF, 0, 0)) == null, "negative and non-finite radiance is rejected")
	var target := Target.new()
	target.size = Vector2i(8, 8)
	var mask := Image.create_empty(8, 8, false, Image.FORMAT_R8)
	mask.fill(Color(128.0 / 255, 0, 0))
	var layer = Payload.create(emissive(), mask)
	target.add_material_layer(layer)
	var reference := Reference.composite(target.nodes, target.size)
	var preview := Preview.new()
	var optimized := preview.composite(target, Rect2i(Vector2i.ZERO, target.size), &"emission")
	check(absf(reference.emission.get_pixel(0, 0).r - 4.0 * 128 / 255) < 0.00001, "material coverage blends HDR radiance without clipping")
	check(optimized.get_data() == reference.emission.get_data(), "tile preview matches the reference HDR compositor")
	var off = Payload.create(legacy, mask)
	target.add_material_layer(off)
	var covered := Reference.composite(target.nodes, target.size)
	check(covered.emission.get_pixel(0, 0).r < reference.emission.get_pixel(0, 0).r, "painting a non-emissive material replaces emission through coverage")
	var materialized := Library.material_from_choice({"source": captured.source})
	var displaced := materialized.duplicate() as StandardMaterial3D
	displaced.heightmap_texture = ImageTexture.create_from_image(input)
	Library.Displacement.attach(displaced, {"enabled": true, "amount": 0.1, "midlevel": 0.5, "preserve_edges": false, "edge_width": 0.03, "center_displacement": false})
	var output := Library.Displacement.output(displaced)
	var reopened := Library.Displacement.standard(output)
	check(reopened != null and reopened.emission_texture != null and reopened.emission_enabled and reopened.emission_operator == BaseMaterial3D.EMISSION_OP_MULTIPLY, "displacement adapter round-trips the emission channel")
	check(output.shader.code.contains("EMISSION ="), "portable displacement shader renders emission")
	var old_source := displaced.duplicate() as StandardMaterial3D
	old_source.emission_enabled = false
	var old := Library.Displacement.output(old_source) as ShaderMaterial
	old.shader = Library.Displacement._shader_variant(old_source, 5)
	old.set_meta(Library.Displacement.VERSION, 5)
	check(Library.Displacement.standard(old) != null, "previous displacement shader version remains readable")
	var was_physical: bool = ProjectSettings.get_setting(EmissionMap.PHYSICAL_UNITS, false)
	ProjectSettings.set_setting(EmissionMap.PHYSICAL_UNITS, true)
	material.emission = Color.RED
	material.emission_energy_multiplier = 2
	material.emission_intensity = 2000
	material.emission_texture = null
	material.emission_operator = BaseMaterial3D.EMISSION_OP_ADD
	var physical := Library.resolve(material)
	check(physical.ok and physical.source.get_value(&"emission").r == 4, "physical emission intensity is normalized without losing brightness")
	var physical_output := Library.material_from_choice(physical)
	check(physical_output.emission_intensity == EmissionMap.REFERENCE_INTENSITY, "canonical emission uses one reference intensity")
	physical_output.heightmap_texture = ImageTexture.create_from_image(input)
	Library.Displacement.attach(physical_output, {"enabled": true, "amount": 0.0, "midlevel": 0.5})
	var physical_shader := Library.Displacement.output(physical_output) as ShaderMaterial
	check(physical_shader.get_shader_parameter("emission_strength") == EmissionMap.energy(physical_output) and Library.Displacement.standard(physical_shader).emission_energy_multiplier == physical_output.emission_energy_multiplier, "displacement adapter preserves physical emission units without double multiplication")
	ProjectSettings.set_setting(EmissionMap.PHYSICAL_UNITS, was_physical)

func archive_roundtrip() -> void:
	var map := Image.create_empty(2, 2, false, Image.FORMAT_RGBAF)
	map.fill(Color(3.25, 0.125, 7.5))
	var source = Payload.Source.create(Color.WHITE, 1, 0, {&"emission": map})
	var payload = Payload.create_uniform(source, Vector2i(8, 8), 255)
	var files := {}
	var encoded := MaterialArchive.encode(payload.capture_state(), files)
	check(encoded.ok and encoded.material.source.maps.emission.encoding == "rgba32f", "project archive stores emission as lossless float data")
	var path := folder.path_join("emission.gddraw")
	var writer := ZIPPacker.new()
	writer.open(path)
	for file in files:
		writer.start_file(file)
		writer.write_file(files[file])
		writer.close_file()
	writer.close()
	var reader := ZIPReader.new()
	reader.open(path)
	var decoded := MaterialArchive.decode(encoded.material, reader, reader.get_files(), {})
	check(decoded.ok and decoded.state.source.get_image_copy(&"emission").get_data() == map.get_data(), "archive reopen preserves HDR emission pixels exactly")
	reader.close()
	var legacy_files := {}
	var legacy := MaterialArchive.encode(Payload.create_uniform(Payload.Source.create(), Vector2i(8, 8), 255).capture_state(), legacy_files)
	check(legacy.ok and not legacy.material.source.has("emission") and not legacy.material.source.maps.has(&"emission"), "non-emissive projects retain their existing archive recipe")

func import_and_editor() -> void:
	for name in ["Suit_emissive.png", "Suit_Emission.png", "Suit_emissive_color.png", "Suit_EmissionColor.png"]:
		check(MaterialImporter.identify(name).channel == "emission", "filename alias maps to emission: " + name)
	var png := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
	png.fill(Color(0, 0.5, 1))
	var path := folder.path_join("Suit_emissive.png")
	png.save_png(path)
	var found := MaterialImporter.discover(PackedStringArray([path]))
	var loaded := MaterialImporter.load_set(found.sets[0], {&"emission": found.sets[0].maps.emission[0]})
	check(loaded.ok and loaded.material.emission_enabled and loaded.material.emission_texture != null, "texture-set import enables an emissive map")
	var editor := MaterialEditor.new()
	root.add_child(editor)
	editor.open_new()
	editor._populate_import(loaded)
	editor.emission_strength.value = 4
	var resolved := Library.resolve(editor.material())
	check(resolved.ok and resolved.source.get_image_copy(&"emission").get_pixel(0, 0).b > 3.99, "editor color/map/strength controls resolve to HDR emission")
	check(editor.preview_mode.item_count == 2 and editor.preview_mode.get_item_metadata(1) == &"emission", "shared preview dropdown exposes the assigned emission channel")
	var saved := Library.save_new({"name": "Suit", "source": resolved.source}, folder.path_join("library"))
	check(saved.ok and saved.material.emission_texture != null, "library material saves emission")
	if saved.ok:
		var reloaded := ResourceLoader.load(saved.path, "Material", ResourceLoader.CACHE_MODE_IGNORE)
		var again := Library.resolve(reloaded)
		check(again.ok and absf(again.source.get_image_copy(&"emission").get_pixel(0, 0).b - 4) < 0.01, "saved .tres reloads emission brightness without applying strength twice")
		var height := Image.create_empty(16, 16, false, Image.FORMAT_RF)
		height.fill(Color.WHITE)
		var displacement := {"enabled": true, "amount": 0.1, "midlevel": 0.5, "preserve_edges": false}
		var displaced = Payload.Source.create(Color.WHITE, 1, 0, {&"emission": resolved.source.get_image_copy(&"emission"), &"heightmap": height}, 1.0, displacement, false)
		var saved_displaced := Library.save_new({"name": "Emissive Displaced", "source": displaced}, folder.path_join("library"))
		check(saved_displaced.ok and saved_displaced.material is ShaderMaterial and not FileAccess.get_file_as_string(saved_displaced.path).contains("res://addons/"), "saved emissive displacement material has no addon dependency")
		var editable := Library.save_new({"name": "Editable Emission", "source": resolved.source}, folder.path_join("library"))
		var update := MaterialAsset.prepare_update({"name": "Editable Emission", "source": emissive(Color(2, 0, 0))}, editable.path, FileAccess.get_sha256(editable.path))
		var updated := MaterialAsset.finish_update(update) if update.ok else update
		var edited := Library.resolve(updated.material) if updated.ok else updated
		check(edited.ok and not edited.source.has_image(&"emission") and absf(edited.source.get_value(&"emission").r - 2) < 0.00001, "editing a saved asset replaces its emission map/color without restoring stale settings")
	if DisplayServer.get_name() != "headless":
		for frame in 4: await process_frame
		var scroll: Node = editor.emission_color.get_parent()
		while scroll and not scroll is ScrollContainer: scroll = scroll.get_parent()
		if scroll: scroll.ensure_control_visible(editor.emission_color)
		for frame in 8: await process_frame
		root.get_texture().get_image().save_png(folder.path_join("editor.png"))
	editor.open_new()
	check(not editor.material().emission_enabled and editor.emission_color.color == Color.BLACK, "new material clears the previous emission controls")
	editor.hide()
	editor.queue_free()
	await process_frame

func blender_inputs() -> void:
	var fixture := BlendFixture.new()
	var info := fixture.basic()
	var emission := fixture.socket("Emission Color", "bNodeSocketValueRGBA", [0, 1, 0, 1])
	var strength := fixture.socket("Emission Strength", "bNodeSocketValueFloat", 5)
	fixture.values(fixture.values(info.principled).inputs.last).next = emission
	fixture.values(emission).next = strength
	fixture.values(info.principled).inputs.last = strength
	var path := folder.path_join("emissive.blend")
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(fixture.build())
	file.close()
	var decoded := Blend.read_model(path)
	check(decoded.ok and decoded.materials.values()[0].emission.is_equal_approx(Color(0, 5, 0)), "Principled emission color and strength convert from Blender")
	if decoded.ok:
		var built := Blend.materialize(decoded)
		check(built.node.get_child(0).mesh.surface_get_material(0).emission_enabled, "static model material retains emission")
		built.node.free()
	var image_link := fixture.add("bNodeLink", {"fromnode": info.texture, "fromsock": info.color_output, "tosock": emission})
	fixture.values(info.shader_link).next = image_link
	file = FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(fixture.build())
	file.close()
	decoded = Blend.read_model(path)
	check(decoded.ok and decoded.materials.values()[0].images.emission.get_pixel(0, 0).r > 4.99, "packed Principled emission image retains its strength")

func painting_and_export() -> void:
	var scene := Node3D.new()
	root.add_child(scene)
	var object := MeshInstance3D.new()
	object.mesh = mesh(texture(32))
	scene.add_child(object)
	var original: StandardMaterial3D = object.get_active_material(0)
	original.emission_enabled = true
	original.emission = Color.RED
	original.emission_energy_multiplier = 2
	var dock := InputDock.new()
	root.add_child(dock)
	await process_frame
	dock._begin_3d_layer_session(Discovery.new().discover([scene], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	dock._on_view_mode_selected(1)
	await process_frame
	check(dock._paint_3d_material.emission_enabled and dock._paint_3d_material.emission == Color.RED, "original emission is visible before the first paint stroke")
	dock._material_panel.library.entries[1].source = emissive(Color(0, 4, 0))
	dock._material_panel._choose(1)
	dock._set_material_mode(true)
	dock._canvas.active_tool = Canvas.ToolMode.BRUSH
	dock._canvas.brush_size = 3
	var entry: Dictionary = dock._texture_3d_layer_coordinator.get_preview_entries()[0]
	var uv := Vector2(0.125, 0.125)
	check(dock._on_3d_paint_uv_started(hit(dock, entry, uv)), "emissive scene material accepts material painting")
	dock._on_3d_paint_uv_finished()
	while dock._material_3d_active: await process_frame
	check(channel(dock, entry.target_id, &"emission", uv).g > 3.99, "material stroke paints emission with the shared coverage")
	check(channel(dock, entry.target_id, &"emission", Vector2(0.8, 0.8)).r > 1.99, "unpainted imported emission remains intact")
	check(dock._paint_3d_material.emission_enabled and dock._paint_3d_material.emission_texture != null, "viewport receives the painted emission texture")
	dock._undo()
	check(dock._paint_3d_material.emission == Color.RED and dock._paint_3d_material.emission_texture == null, "undo restores original authored emission")
	dock._redo()
	check(channel(dock, entry.target_id, &"emission", uv).g > 3.99, "redo restores painted emission")
	var target = dock._layer_session.get_active_target()
	var project_path := folder.path_join("painted.gddraw")
	var restored = dock._layer_session.get_script().new()
	check(Document.save_session(dock._layer_session, project_path).ok and Document.load_into_session(project_path, restored).ok, "complete painted project saves and reopens emission")
	var archive_reader := ZIPReader.new()
	archive_reader.open(project_path)
	var manifest: Dictionary = JSON.parse_string(archive_reader.read_file("manifest.json").get_string_from_utf8())
	archive_reader.close()
	check(manifest.format_version == Document.EMISSION_FORMAT_VERSION, "emission projects declare their required archive format")
	check(restored.get_active_target().composite_channels().emission.get_pixel(4, 4).g > 3.99, "reopened .gddraw retains painted HDR brightness")
	var members: Array = dock._texture_3d_layer_coordinator.target_members[target.target_id]
	var output := Export.write_textures(target, folder.path_join("painted.tres"), members)
	check(output.status == "ok", "painted emission exports with all material channels")
	if output.status == "ok":
		var baked := Image.load_from_file(output.paths[&"emission"])
		check(baked != null and baked.get_pixel(4, 4).g > 3.9 and output.paths.emission.ends_with(".exr"), "EXR export retains RGB brightness above one")
		Export.discard_pending(output)
	check(original.emission == Color.RED and original.emission_energy_multiplier == 2 and original.emission_texture == null, "painting and export leave the original scene material unchanged")
	dock._canvas.active_tool = Canvas.ToolMode.ERASER
	check(dock._on_3d_paint_uv_started(hit(dock, entry, uv)), "emission coverage can be erased")
	dock._on_3d_paint_uv_finished()
	while dock._material_3d_active: await process_frame
	check(channel(dock, entry.target_id, &"emission", uv).r > 1.99 and channel(dock, entry.target_id, &"emission", uv).g < 0.01, "erasing emission reveals the imported surface underneath")
	dock._undo()
	check(channel(dock, entry.target_id, &"emission", uv).g > 3.99, "undo restores erased emission")
	dock._finalize_3d_session_exit()
	dock.queue_free()
	await process_frame
	scene.free()

func native_rendering() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(192, 192)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color.BLACK
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_energy = 0
	world.environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	viewport.add_child(world)
	var camera := Camera3D.new()
	camera.position.z = 3
	viewport.add_child(camera)
	var object := MeshInstance3D.new()
	object.mesh = BoxMesh.new()
	viewport.add_child(object)
	var source = emissive(Color.BLACK)
	var material := Library.material_from_choice({"source": source})
	material.albedo_color = Color.BLACK
	object.material_override = material
	for frame in 4: await RenderingServer.frame_post_draw
	var dark := viewport.get_texture().get_image().get_pixel(96, 96)
	var constant := Library.material_from_choice({"source": emissive(Color(0, 0.25, 0))})
	constant.albedo_color = Color.BLACK
	object.material_override = constant
	for frame in 4: await RenderingServer.frame_post_draw
	check(viewport.get_texture().get_image().get_pixel(96, 96).g > dark.g + 0.2, "native constant emission works without assigning a texture")
	var emission := Image.create_empty(2, 2, false, Image.FORMAT_RGBAF)
	emission.fill(Color(0, 0.25, 0))
	EmissionMap.configure(material, ImageTexture.create_from_image(emission))
	object.material_override = material
	for frame in 4: await RenderingServer.frame_post_draw
	var lit_image := viewport.get_texture().get_image()
	var lit := lit_image.get_pixel(96, 96)
	check(lit.g > dark.g + 0.15 and lit.r < 0.02, "native emission map lights the painted surface without scene lights: " + str(lit))
	lit_image.save_png(folder.path_join("emission-render.png"))
	var height := Image.create_empty(2, 2, false, Image.FORMAT_RF)
	height.fill(Color.WHITE)
	material.heightmap_texture = ImageTexture.create_from_image(height)
	Library.Displacement.attach(material, {"enabled": true, "amount": 0.0, "midlevel": 1.0, "preserve_edges": false})
	object.material_override = Library.Displacement.output(material)
	for frame in 4: await RenderingServer.frame_post_draw
	var displaced := viewport.get_texture().get_image().get_pixel(96, 96)
	check(absf(displaced.g - lit.g) < 0.02 and displaced.r < 0.02, "native portable displacement shader matches standard emission color")
	emission.fill(Color(0, 2, 0))
	EmissionMap.configure(material, ImageTexture.create_from_image(emission))
	object.material_override = material
	for frame in 4: await RenderingServer.frame_post_draw
	check(viewport.get_texture().get_image().get_pixel(96, 96).g > lit.g + 0.3, "native HDR emission retains visible brightness above the low-energy map")
	viewport.queue_free()
	await process_frame

func verify_imported_emission() -> void:
	var path := FileAccess.get_file_as_string("res://last-emission-run.txt").strip_edges()
	for name in ["Suit", "Emissive Displaced"]:
		var material_path := path.path_join("library").path_join(name).path_join(name + ".tres")
		var material: Material = ResourceLoader.load(material_path, "Material", ResourceLoader.CACHE_MODE_IGNORE_DEEP)
		var standard := Library.Displacement.standard(material)
		check(standard != null and standard.emission_texture is CompressedTexture2D, "actual Godot importer loads the emitted EXR: " + name)
		if not standard: continue
		check(standard.emission_texture.get_image().get_pixel(0, 0).b > 3.99, "Godot texture import retains emission brightness: " + name)
		var resolved := Library.resolve(standard)
		check(resolved.ok and resolved.source.get_image_copy(&"emission").get_pixel(0, 0).b > 3.99, "reimported material resolves without double strength: " + name)
		var scene := Node3D.new()
		var mesh := MeshInstance3D.new()
		mesh.mesh = BoxMesh.new()
		mesh.material_override = material
		scene.add_child(mesh)
		mesh.owner = scene
		var packed := PackedScene.new()
		packed.pack(scene)
		var scene_path := path.path_join(name + ".scn")
		check(ResourceSaver.save(packed, scene_path) == OK, "scene saves the imported emission resource: " + name)
		var reopened: Node = ResourceLoader.load(scene_path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE).instantiate()
		check(Library.Displacement.standard(reopened.get_child(0).material_override).emission_enabled, "scene reopens with emission enabled: " + name)
		reopened.free()
		scene.free()
