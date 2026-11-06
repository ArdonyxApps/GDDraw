extends "res://tests/test_material_export.gd"
const Library := preload("res://addons/GDDraw/gddraw_material_library.gd")
const Author := preload("res://addons/GDDraw/gddraw_material_editor.gd")
const Displacement := Library.Displacement
const Selection := preload("res://addons/GDDraw/gddraw_material_selection.gd")
const Sphere := preload("res://addons/GDDraw/gddraw_material_sphere.gd")
var choice := {}
var saved := {}

func _run() -> void:
	if "--reload" in OS.get_cmdline_user_args():
		await reload_files()
	else:
		output_dir = "res://displacement_materials/run_%d" % Time.get_ticks_usec()
		await creation()
		if not saved.is_empty():
			await library_round_trip()
			await paint_and_export()
			var file := FileAccess.open("res://last-displacement-run.txt", FileAccess.WRITE)
			file.store_string(output_dir)
			file.close()
	print("Displacement materials: %d assertions, %d failures" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)

func creation() -> void:
	var editor := Author.new()
	root.add_child(editor)
	editor.popup_centered(Vector2i(760, 540))
	check(editor.displacement_controls.toggle.text == "Use displacement", "creation control describes saved behavior")
	check(editor.displacement_controls.toggle.disabled, "height is required")
	var albedo := Image.create_empty(32, 32, false, Image.FORMAT_RGBA8)
	albedo.fill(Color(0.6, 0.3, 0.1))
	var height := Image.create_empty(32, 32, false, Image.FORMAT_R8)
	for y in range(32):
		for x in range(32):
			var h := (sin(x * TAU / 8.0) * sin(y * PI / 31.0) + 1.0) * 0.5
			height.set_pixel(x, y, Color(h, h, h))
	editor.title_edit.text = "Displaced Wall"
	editor.textures[&"albedo"] = ImageTexture.create_from_image(albedo)
	editor.textures[&"heightmap"] = ImageTexture.create_from_image(height)
	editor.preview.show_material(editor.material())
	editor.displacement_controls.toggle.button_pressed = true
	editor.displacement_controls.amount.value = 0.13
	editor.displacement_controls.midlevel.value = 0.6
	editor.displacement_controls.preserve_edges.button_pressed = true
	editor.displacement_controls.center_displacement.button_pressed = true
	editor.displacement_controls.edge_width.value = 4.0
	editor.created.connect(func(result): choice = result)
	editor._create()
	var deadline := Time.get_ticks_msec() + 10000
	while editor.task.busy() and Time.get_ticks_msec() < deadline: await process_frame
	check(not choice.is_empty() and not choice.get("displacement", {}).is_empty(), "Create carries displacement through background preparation")
	if choice.is_empty(): editor.queue_free(); return
	saved = Library.save_new(choice, output_dir)
	check(saved.ok and saved.material is ShaderMaterial, "Use displacement creates ShaderMaterial")
	if not saved.ok: saved = {}; editor.queue_free(); return
	check(saved.material.shader.resource_path.is_empty(), "shader is embedded rather than linked to addon")
	check(not FileAccess.get_file_as_string(saved.path).contains("res://addons/"), "saved asset has no addon dependency")
	check(is_equal_approx(saved.material.get_shader_parameter("amount"), 0.13) and is_equal_approx(saved.material.get_shader_parameter("midlevel"), 0.6), "created shader saves custom Amount and Midlevel")
	var decoded := Displacement.standard(saved.material)
	check(decoded != null and decoded.heightmap_scale == 16.0, "canonical saved height decodes")
	check(saved.material.get_meta(Displacement.VERSION) == Displacement.CURRENT_VERSION, "new exports use current displacement shading")
	for nearest in [false, true]:
		var authored: StandardMaterial3D = decoded.duplicate()
		authored.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST if nearest else BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		authored.cull_mode = BaseMaterial3D.CULL_DISABLED
		var legacy := Displacement.output(authored)
		legacy.shader = Displacement._shader_variant(authored, 1)
		legacy.set_meta(Displacement.VERSION, 1)
		legacy.set_shader_parameter("amount", 0.27)
		var legacy_v2: ShaderMaterial = legacy.duplicate()
		legacy_v2.shader = Displacement._shader_variant(authored, 2)
		legacy_v2.set_meta(Displacement.VERSION, 2)
		check(Displacement.standard(legacy_v2) != null, "second-generation shaders remain editable")
		var restored := Displacement.standard(legacy)
		check(restored != null, "recognize exact legacy shader variants")
		if restored:
			var upgraded := Displacement.output(restored)
			check(upgraded.get_meta(Displacement.VERSION) == Displacement.CURRENT_VERSION and upgraded.shader.code != legacy.shader.code, "regenerate legacy shader with current code")
			check(upgraded.get_shader_parameter("height_map") == legacy.get_shader_parameter("height_map") and upgraded.get_shader_parameter("amount") == 0.27 and upgraded.get_shader_parameter("midlevel") == 0.6, "upgrade retains texture references and live controls")
		legacy.shader = legacy.shader.duplicate()
		legacy.shader.code += "\n// edited legacy shader"
		check(Displacement.standard(legacy) == null, "modified legacy shaders remain unsupported")
	check(Library.resolve(saved.material).source.get_fingerprint() == choice.source.get_fingerprint(), "shader round trip preserves source channels and settings")
	editor._populate_import(Author.Importer.import_material(saved.path))
	check(editor.displacement_controls.toggle.button_pressed and is_equal_approx(editor.displacement_controls.amount.value, 0.13), "import repopulates creation controls")
	editor.displacement_controls.toggle.button_pressed = false
	check(Displacement.settings(editor.material()).is_empty(), "creation toggle off clears output shader choice")
	var plain := choice.duplicate()
	plain.name = "Plain Wall"
	plain.displacement = {}
	var ordinary := Library.save_new(plain, output_dir)
	check(ordinary.ok and ordinary.material is StandardMaterial3D, "disabled creation remains StandardMaterial3D")
	var invalid_choice := choice.duplicate()
	invalid_choice.name = "Invalid"
	invalid_choice.displacement = {"enabled": true, "amount": -1.0, "midlevel": 1.0}
	check(not Library.save_new(invalid_choice, output_dir).ok and not DirAccess.dir_exists_absolute(output_dir + "/Invalid"), "invalid settings fail before writing output")
	var invalid := ShaderMaterial.new()
	invalid.shader = Shader.new()
	invalid.shader.code = "shader_type spatial;"
	check(not Library.resolve(invalid).ok, "arbitrary shaders remain unsupported")
	var edited: ShaderMaterial = saved.material.duplicate()
	edited.shader = saved.material.shader.duplicate()
	edited.shader.code += "\n// modified\n"
	check(not Library.resolve(edited).ok, "metadata cannot disguise modified shader code")
	edited = saved.material.duplicate()
	edited.set_shader_parameter("amount", 0.25)
	check(Displacement.settings(Displacement.standard(edited)).amount == 0.25, "live shader uniforms override the authored snapshot")
	check(Support.sharing_key(edited) != Support.sharing_key(saved.material), "different displacement settings stay separate")
	editor.queue_free()
	await process_frame

func library_round_trip() -> void:
	var imported := Author.Importer.import_material(saved.path)
	check(imported.ok and Displacement.settings(imported.material) == choice.displacement, "Import restores shader creation settings")
	var selection := Selection.new()
	root.add_child(selection)
	var result := {}
	selection.resolved.connect(func(value, _index): result.merge(value))
	selection.details_resolved.connect(func(_ticket, value): result.merge(value, true))
	# A regular headless game cannot import newly written PNGs. Exercise threaded
	# selection with embedded textures here, then real imported files in --reload.
	var embedded := Displacement.standard(saved.material)
	for channel in Export.CHANNELS:
		var texture: Texture2D = embedded.get(str(channel) + "_texture")
		if texture: embedded.set(str(channel) + "_texture", ImageTexture.create_from_image(texture.get_image()))
	var selection_path := output_dir + "/selection.tres"
	ResourceSaver.save(Displacement.output(embedded), selection_path)
	selection.request({"name": "Wall", "path": selection_path}, 0)
	var deadline := Time.get_ticks_msec() + 10000
	while (result.is_empty() or selection.details_busy()) and Time.get_ticks_msec() < deadline: await process_frame
	check(result.get("ok", false) and result.get("displacement", {}) == choice.displacement, "async library selection supports shader materials")
	selection.queue_free()
	await process_frame
	var session := Coordinator.LayerSession.new()
	session.initialize_2d(Vector2i(32, 32))
	var target = session.get_active_target()
	var mask := Image.create_empty(32, 32, false, Image.FORMAT_R8)
	mask.fill(Color.WHITE)
	target.add_material_layer(Payload.create(choice.source, mask))
	var archive := output_dir + "/paint.gddraw"
	check(Document.save_session(session, archive).ok, "shader brush source saves in layered document")
	var reopened := Coordinator.LayerSession.new()
	check(Document.load_into_session(archive, reopened).ok, "shader brush source reopens")
	check(Export.displacement_settings(reopened.get_active_target()) == choice.displacement, "layered round trip retains output settings")
	var pending := Export.write_textures(target, output_dir + "/flat.tres", [], true)
	check(pending.status == "ok", "2D painted shader source bakes")
	if pending.status == "ok":
		var finished := Export.finish(target, [], pending, pending_textures(pending), null, true)
		check(finished.status == "ok" and finished.material is ShaderMaterial, "2D export retains shader format")
		check(not finished.material.get_shader_parameter("use_normal"), "placeholder normal channel does not suppress height-derived lighting")
		target.set_node_opacity(target.selected_layer_id, 0.0)
		check(Export.displacement_settings(target) == choice.displacement, "hiding artwork retains the authored shader output settings")

func pending_textures(pending: Dictionary) -> Dictionary:
	var textures := {}
	for channel in Export.CHANNELS:
		if pending.get("reused", {}).has(channel): textures[channel] = ResourceLoader.load(pending.paths[channel])
		else:
			var texture := ImageTexture.create_from_image(pending.images[channel])
			texture.take_over_path(pending.paths[channel])
			textures[channel] = texture
	return textures

func paint_and_export() -> void:
	var scene := Node3D.new()
	scene.name = "ShaderScene"
	root.add_child(scene)
	for node_name in ["First", "Second"]:
		var object := MeshInstance3D.new()
		object.name = node_name
		object.mesh = SphereMesh.new()
		object.set_surface_override_material(0, saved.material)
		scene.add_child(object)
		object.owner = scene
	var coordinator := Coordinator.new()
	var imported := coordinator.begin(Discovery.new().discover([scene], Discovery.Scope.SELECTED_HIERARCHY), null)
	check(imported.status == "ok", "shader-assigned scene opens for painting")
	if imported.status != "ok": scene.free(); return
	var target = coordinator.layer_session.get_active_target()
	var members: Array = coordinator.target_members[target.target_id]
	check(members.size() == 2, "matching shader surfaces share a paint target")
	var shared_pixels: Image = members[0].session.material.albedo_texture.get_image()
	var shared_texture := ImageTexture.create_from_image(shared_pixels)
	var shared_path := output_dir + "/shared-albedo.png"
	shared_pixels.save_png(shared_path)
	shared_texture.take_over_path(shared_path)
	check(coordinator.assign_target_texture(target.target_id, shared_pixels, shared_path, shared_texture, null).status == "ok", "shared albedo Save As accepts shader bindings")
	var original_assignment: Material = scene.get_node("First").get_active_material(0)
	check(original_assignment is ShaderMaterial and scene.get_node("Second").get_active_material(0) == original_assignment, "shared albedo Save As retains shader on all bindings")
	check(Support.convert(target, Support.inspect_members(members)), "shader surface converts to material artwork")
	check(target.binding.material_displacement == choice.displacement, "target retains authored displacement settings")
	var mask := Image.create_empty(32, 32, false, Image.FORMAT_R8)
	mask.fill_rect(Rect2i(0, 0, 16, 32), Color.WHITE)
	target.add_material_layer(Payload.create(choice.source, mask))
	var path := output_dir + "/painted.tres"
	var pending := Export.write_textures(target, path, members)
	check(pending.status == "ok", "painted shader target bakes")
	if pending.status != "ok": scene.free(); return
	var history := EditorHistory.new()
	var original_mesh: Mesh = scene.get_node("First").mesh
	var finished := Export.finish(target, members, pending, pending_textures(pending), history)
	check(finished.status == "ok" and finished.material is ShaderMaterial, "painted export assigns ShaderMaterial")
	if finished.status != "ok": scene.free(); return
	check(scene.get_node("First").get_active_material(0) == scene.get_node("Second").get_active_material(0), "all shared objects receive shader")
	check(not Export.is_dirty(target, members), "saved shader target is clean")
	check(preload("res://addons/GDDraw/gddraw_displacement_edges.gd").prepared(scene.get_node("First").mesh) and preload("res://addons/GDDraw/gddraw_displacement_edges.gd").prepared(scene.get_node("Second").mesh), "export prepares each shared material mesh")
	check(Displacement.settings(Displacement.standard(finished.material)) == choice.displacement, "export retains displacement parameters")
	history.history.undo()
	check(scene.get_node("First").get_active_material(0) == original_assignment, "undo restores original shader")
	check(scene.get_node("First").mesh == original_mesh, "export undo restores original mesh")
	history.history.redo()
	target.set_node_opacity(target.selected_layer_id, 0.5)
	pending = Export.write_textures(target, path, members)
	check(pending.status == "ok" and pending.updating, "repeat save stages a shader update")
	if pending.status == "ok":
		finished = Export.finish(target, members, pending, pending_textures(pending), history)
		check(finished.status == "ok" and finished.material is ShaderMaterial and not Export.is_dirty(target, members), "update preserves shader type and clean receipt")
	var packed := PackedScene.new()
	check(packed.pack(scene) == OK and ResourceSaver.save(packed, output_dir + "/scene.tscn") == OK, "assigned shader scene saves")
	check(Document.save_session(coordinator.layer_session, output_dir + "/scene.gddraw").ok, "shader artwork saves")
	var reopened := Coordinator.LayerSession.new()
	check(Document.load_into_session(output_dir + "/scene.gddraw", reopened).ok, "saved shader artwork reopens")
	var restored := Coordinator.new()
	check(restored.restore_session(reopened, null, scene).status == "ok", "shader bindings reattach to layered artwork")
	# Albedo Save As also keeps the shader, rather than substituting StandardMaterial.
	var replacement := ImageTexture.create_from_image(Displacement.standard(finished.material).albedo_texture.get_image())
	check(members[0].session.target.assign_texture(null, replacement), "albedo Save As can reassign shader texture")
	check(scene.get_node("First").get_active_material(0) is ShaderMaterial, "albedo assignment retains shader type")
	var csg := CSGSphere3D.new()
	csg.material = saved.material
	root.add_child(csg)
	await process_frame
	await process_frame
	var csg_session := Coordinator.TextureSession.new()
	var opened: Dictionary = csg_session.begin_from_target(csg, null)
	check(opened.status == "ok", "CSG shader material opens for painting")
	if opened.status == "ok":
		check(csg_session.target.assign_texture(null, replacement) and csg.material is ShaderMaterial, "CSG albedo assignment retains shader")
	csg_session.clear()
	csg.free()
	history.history.clear_history()
	restored.clear()
	coordinator.clear()
	scene.free()
	await process_frame

func reload_files() -> void:
	output_dir = FileAccess.get_file_as_string("res://last-displacement-run.txt")
	for filename in ["Displaced Wall/Displaced Wall.tres", "flat.tres", "painted.tres"]:
		var resource = ResourceLoader.load(output_dir.path_join(filename), "Material", ResourceLoader.CACHE_MODE_IGNORE_DEEP)
		check(resource is ShaderMaterial and Displacement.standard(resource) != null, "fresh process loads portable shader: " + filename)
		if not resource is ShaderMaterial: continue
		check(not FileAccess.get_file_as_string(output_dir.path_join(filename)).contains("res://addons/"), "saved shader is independent of addon: " + filename)
		var standard := Displacement.standard(resource)
		check(standard.albedo_texture is CompressedTexture2D and standard.heightmap_texture is CompressedTexture2D, "shader uses imported external textures")
		if DisplayServer.get_name() != "headless":
			var sphere := Sphere.new()
			root.add_child(sphere)
			sphere.pending = standard
			sphere.sphere.mesh.radial_segments = 128
			sphere.sphere.mesh.rings = 64
			sphere.sphere.material_override = resource
			sphere.viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			for i in range(4): await RenderingServer.frame_post_draw
			var image := sphere.viewport.get_texture().get_image()
			check(image.get_pixel(192,192).r > 0.05, "portable shader renders")
			sphere.queue_free()
			await process_frame
	var scene = load(output_dir + "/scene.tscn").instantiate()
	root.add_child(scene)
	var session := Coordinator.LayerSession.new()
	check(Document.load_into_session(output_dir + "/scene.gddraw", session).ok, "fresh process reopens layered shader artwork")
	var coordinator := Coordinator.new()
	check(coordinator.restore_session(session, null, scene).status == "ok", "fresh process reattaches shader scene")
	var target = session.get_active_target()
	check(not Export.is_dirty(target, coordinator.target_members[target.target_id]), "fresh process recognizes saved shader as clean")
	coordinator.clear()
	scene.free()
	await process_frame
