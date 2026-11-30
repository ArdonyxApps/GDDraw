extends "res://tests/test_model_tools.gd"
const BlendModel := preload("res://addons/GDDraw/gddraw_blend_model.gd")
const Fixture := preload("res://tests/blend_model_fixture.gd")
const Job := preload("res://addons/GDDraw/gddraw_material_job.gd")
var folder := "res://blend_models/run_%d" % Time.get_ticks_usec()

class ImportDock extends Dock:
	var scene: Node3D
	var undo := preload("res://tests/test_displacement_workflow.gd").History.new()
	func _get_model_drop_context() -> Dictionary: return {"root": scene, "undo": undo}

class CancelDuringMesh extends RefCounted:
	var stopped := false
	func cancelled() -> bool: return stopped
	func report(message: String, _value: float) -> bool:
		if message.contains("Triangulating"): stopped = true
		return not stopped

func write_fixture(name: String, bytes: PackedByteArray) -> String:
	DirAccess.make_dir_recursive_absolute(folder)
	var path := folder.path_join(name + ".blend")
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(bytes)
	file.close()
	return path

func _run() -> void:
	root.size = Vector2i(1120, 820)
	root.gui_embed_subwindows = true
	await supported()
	materials_and_slots()
	rejected()
	await workflow()
	await failed_imports()
	var horse := OS.get_environment("GDDRAW_BLEND_MODEL_FIXTURE")
	if not horse.is_empty(): await real_model(horse)
	print("Blend models: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)

func supported() -> void:
	for header in [[8, false], [4, false], [8, true]]:
		var fixture := Fixture.new(header[0], header[1])
		fixture.basic()
		var path := write_fixture("header_%d_%s" % [header[0], header[1]], fixture.build())
		var hash := FileAccess.get_sha256(path)
		var decoded := BlendModel.read_model(path)
		check(decoded.ok, "static model decodes 32/64-bit and modern headers: " + decoded.get("message", ""))
		if not decoded.ok: continue
		var result := BlendModel.materialize(decoded)
		var scene := Node3D.new()
		root.add_child(scene)
		Drop.attach(result.node, scene)
		var object: MeshInstance3D = result.node.get_child(0)
		var arrays := object.mesh.surface_get_arrays(0)
		check(arrays[Mesh.ARRAY_INDEX].size() == 6 and arrays[Mesh.ARRAY_TEX_UV].size() >= 5, "triangulated geometry preserves a split UV seam")
		check(arrays[Mesh.ARRAY_TANGENT].size() == arrays[Mesh.ARRAY_VERTEX].size() * 4, "import generates tangents for painted normal maps")
		var normal: Vector3 = arrays[Mesh.ARRAY_NORMAL][0]
		check(normal.dot(Vector3.UP) > 0.99, "Blender Z-up geometry converts to Godot Y-up with outward normals")
		var material: StandardMaterial3D = object.get_active_material(0)
		check(material.albedo_texture != null and material.albedo_texture.get_image().get_pixel(0, 0) == Color.RED and is_equal_approx(material.roughness, 0.4) and is_equal_approx(material.metallic, 0.3), "Principled image/roughness/metallic use the shared packed-image decoder")
		var session := TextureSession.new()
		check(session.begin_from_target(object, null).status == "ok", "imported mesh supports the standard painting session")
		session.clear()
		check(Discovery.new().discover([result.node], Discovery.Scope.SELECTED_HIERARCHY).status == "ok", "imported model participates in hierarchy surface selection")
		var packed := PackedScene.new()
		check(packed.pack(scene) == OK, "generated mesh and packed image serialize in the destination scene")
		var saved := folder.path_join("saved_%d_%s.scn" % [header[0], header[1]])
		check(ResourceSaver.save(packed, saved, ResourceSaver.FLAG_COMPRESS) == OK, "model saves without a Blender resource dependency")
		var reopened: Node = load(saved).instantiate()
		check(reopened.get_child(0).get_child(0).mesh.surface_get_material(0).albedo_texture.get_image().get_pixel(0, 0) == Color.RED, "saved scene reloads geometry and embedded texture")
		reopened.free()
		scene.free()
		check(FileAccess.get_sha256(path) == hash, "model import does not modify its Blend source")
	var fixture := Fixture.new()
	var info := fixture.basic()
	var parent_values := fixture.object_values("OBParent", 0)
	parent_values.loc = [1, 2, 3]
	var parent := fixture.add("Object", parent_values)
	fixture.values(info.object).parent = parent
	fixture.values(info.object).loc = [2, 0, 0]
	fixture.values(info.object).rotmode = 1
	fixture.values(info.object).rot = [0, 0, PI / 2]
	var decoded := BlendModel.read_model(write_fixture("parented", fixture.build()))
	check(decoded.ok, "parented static objects decode")
	if decoded.ok:
		var built := BlendModel.materialize(decoded)
		root.add_child(built.node)
		var child: Node3D = built.node.find_child("Model", true, false)
		check(child.get_parent().name == "Parent" and child.global_position.is_equal_approx(Vector3(3, 3, -2)), "parent order and converted local transforms are retained")
		check((child.transform.basis * Vector3.RIGHT).is_equal_approx(Vector3.FORWARD), "Blender XYZ rotation converts consistently with geometry axes")
		built.node.free()
	var raw := fixture.build()
	for compression in [FileAccess.COMPRESSION_GZIP, FileAccess.COMPRESSION_ZSTD]:
		check(BlendModel.read_model(write_fixture("compressed_%d" % compression, raw.compress(compression))).ok, "model reader reuses gzip and Zstandard decompression")
	var constant := Fixture.new()
	constant.basic(false)
	var result := BlendModel.read_model(write_fixture("constant", constant.build()))
	check(result.ok and result.materials.values()[0].images.is_empty(), "materials without packed images retain saved constants")
	var n_gon := PackedVector3Array([Vector3(0, 0, 0), Vector3(2, 0, 0), Vector3(2, 0, 2), Vector3(1, 0, 1), Vector3(0, 0, 2)])
	check(BlendModel.triangulate(n_gon, PackedInt32Array([0, 1, 2, 3, 4])).size() == 9, "concave polygons use real triangulation rather than a fan")
	var legacy := Fixture.new()
	info = legacy.basic(false)
	var old_mesh := legacy.values(info.mesh)
	old_mesh.vdata = {}
	old_mesh.poly_offset_indices = 0
	old_mesh.mvert = legacy.add("MVert", [{"co": [0, 0, 0]}, {"co": [1, 0, 0]}, {"co": [1, 1, 0]}, {"co": [0, 1, 0]}], 4)
	old_mesh.mloop = legacy.add("MLoop", [{"v": 0}, {"v": 1}, {"v": 2}, {"v": 0}, {"v": 2}, {"v": 3}], 6)
	old_mesh.mpoly = legacy.add("MPoly", [{"loopstart": 0, "totloop": 3, "flag": 1}, {"loopstart": 3, "totloop": 3, "flag": 1}], 2)
	var old_uv := legacy.add("MLoopUV", [{"uv": [0, 0]}, {"uv": [1, 0]}, {"uv": [1, 1]}, {"uv": [0.5, 0]}, {"uv": [1, 1]}, {"uv": [0, 1]}], 6)
	old_mesh.ldata = {"layers": legacy.add("CustomDataLayer", {"type": 16, "name": "UVMap", "data": old_uv}), "totlayer": 1}
	decoded = BlendModel.read_model(write_fixture("legacy", legacy.build()))
	check(decoded.ok and decoded.objects[0].surfaces[0].arrays[Mesh.ARRAY_INDEX].size() == 6, "legacy MVert/MLoop/MPoly and MLoopUV layouts retain topology")
	await process_frame

func materials_and_slots() -> void:
	var fixture := Fixture.new()
	var info := fixture.basic()
	var factor := fixture.socket("Fac", "bNodeSocketValueFloat", 0.5)
	var a := fixture.socket("Color1", "bNodeSocketValueRGBA", [1, 1, 1, 1])
	var b := fixture.socket("Color2", "bNodeSocketValueRGBA", [0, 1, 0, 1])
	fixture.values(factor).next = a
	fixture.values(a).next = b
	var mix := fixture.add("bNode", {"idname": "ShaderNodeMixRGB", "custom1": 0, "inputs": {"first": factor, "last": b}})
	fixture.values(info.texture).next = mix
	fixture.values(info.color_link).tosock = a
	var mixed := fixture.add("bNodeLink", {"fromnode": mix, "fromsock": info.color_output, "tosock": info.base_socket})
	fixture.values(info.shader_link).next = mixed
	var decoded := BlendModel.read_model(write_fixture("mix", fixture.build()))
	check(decoded.ok and decoded.materials.values()[0].images[&"albedo"].get_pixel(0, 0).is_equal_approx(Color(188.0 / 255, 188.0 / 255, 0)), "Color Mix with a constant is baked in linear light")
	fixture.values(mix).custom1 = 2
	decoded = BlendModel.read_model(write_fixture("multiply", fixture.build()))
	check(decoded.ok and decoded.materials.values()[0].images[&"albedo"].get_pixel(0, 0).is_equal_approx(Color(188.0 / 255, 0, 0)), "Multiply color adjustment retains the source image")
	var scalar := fixture.add("bNodeLink", {"fromnode": info.texture, "fromsock": info.color_output, "tosock": info.rough_socket})
	fixture.values(mixed).next = scalar
	decoded = BlendModel.read_model(write_fixture("scalar", fixture.build()))
	check(decoded.ok and absf(decoded.materials.values()[0].images[&"roughness"].get_pixel(0, 0).r - 0.2126) < 0.005, "image Color to scalar converts luminance rather than using the red channel")
	fixture.values(info.image).packedfile = 0
	decoded = BlendModel.read_model(write_fixture("external_image", fixture.build()))
	check(decoded.ok and decoded.materials.values()[0].images.is_empty() and not decoded.warnings.is_empty(), "unpacked images are reported without accessing external files")
	fixture = Fixture.new()
	info = fixture.basic()
	fixture.values(info.image).colorspace_settings.name = "Non-Color"
	var normal_input := fixture.add("bNodeSocket", {"identifier": "Normal"})
	fixture.values(fixture.values(info.principled).inputs.last).next = normal_input
	fixture.values(info.principled).inputs.last = normal_input
	var color_input := fixture.socket("Color", "bNodeSocketValueRGBA", [0.5, 0.5, 1, 1])
	var strength := fixture.socket("Strength", "bNodeSocketValueFloat", 0)
	fixture.values(color_input).next = strength
	var normal_node := fixture.add("bNode", {"idname": "ShaderNodeNormalMap", "inputs": {"first": color_input, "last": strength}, "storage": fixture.add("NodeShaderNormalMap", {"space": 0})})
	fixture.values(info.texture).next = normal_node
	var normal_output := fixture.add("bNodeSocket", {"identifier": "Normal"})
	var normal_link := fixture.add("bNodeLink", {"fromnode": normal_node, "fromsock": normal_output, "tosock": normal_input})
	var texture_link := fixture.add("bNodeLink", {"fromnode": info.texture, "fromsock": info.color_output, "tosock": color_input})
	fixture.values(info.shader_link).next = normal_link
	fixture.values(normal_link).next = texture_link
	decoded = BlendModel.read_model(write_fixture("normal", fixture.build()))
	check(decoded.ok and decoded.materials.values()[0].images.has(&"normal") and decoded.materials.values()[0].images[&"normal"].get_pixel(0, 0).b > 0.99, "tangent normal input bakes its saved strength through the shared normal-map preparation")
	fixture = Fixture.new()
	info = fixture.basic(false)
	var second := fixture.add("Material", {"id": {"name": "MASecond"}, "r": 0.1, "g": 0.2, "b": 0.3})
	fixture.values(info.mesh).totcol = 2
	fixture.values(info.mesh).mat = fixture.pointers([info.material, second])
	fixture.values(info.mesh).pdata = {"layers": fixture.add("CustomDataLayer", {"type": 11, "name": "material_index", "data": fixture.raw_ints([0, 1])}), "totlayer": 1}
	var duplicate := fixture.object_values("OBInstance", info.mesh)
	duplicate.loc = [2, 0, 0]
	fixture.add("Object", duplicate)
	decoded = BlendModel.read_model(write_fixture("slots", fixture.build()))
	check(decoded.ok and decoded.objects[0].surfaces.size() == 2, "face material indices create distinct surfaces")
	if decoded.ok:
		var built := BlendModel.materialize(decoded)
		check(built.node.get_child(0).mesh == built.node.get_child(1).mesh, "repeated objects share generated mesh resources")
		built.node.free()
	fixture.values(info.object).totcol = 2
	fixture.values(info.object).mat = fixture.pointers([second, info.material])
	fixture.values(info.object).matbits = fixture.add("Raw", PackedByteArray([1, 0]))
	decoded = BlendModel.read_model(write_fixture("object_slots", fixture.build()))
	check(decoded.ok and decoded.objects[0].materials[0] == str(second) and decoded.objects[0].materials[1] == str(second), "object material overrides and mesh slot fallback are resolved independently")

func rejected() -> void:
	for mode in ["modifier", "animation", "rig", "instance", "constraints", "shape_keys", "linked", "linked_mesh", "missing_uv", "indices", "offsets", "excessive", "zero_scale", "parent_cycle", "nan_uv", "missing_slot", "shader_cycle"]:
		var fixture := Fixture.new()
		var info := fixture.basic()
		match mode:
			"modifier": fixture.values(info.object).modifiers = {"first": 1234}
			"animation": fixture.values(info.object).adt = 1234
			"rig": fixture.values(info.object).pose = 1234
			"instance": fixture.values(info.object).dup_group = 1234
			"constraints": fixture.values(info.object).constraints = {"first": 1234}
			"shape_keys": fixture.values(info.mesh).key = 1234
			"linked": fixture.values(info.object).id.lib = 1234
			"linked_mesh": fixture.values(info.mesh).id.lib = 1234
			"missing_uv": fixture.values(info.mesh).ldata.totlayer = 1
			"indices": fixture.records[info.corners / 65536 - 1].values.encode_s32(0, 99)
			"offsets": fixture.records[info.offsets / 65536 - 1].values.encode_s32(4, 9999)
			"excessive": fixture.values(info.mesh).totvert = BlendModel.MAX_VERTICES + 1
			"zero_scale": fixture.values(info.object).size = [0, 1, 1]
			"parent_cycle": fixture.values(info.object).parent = info.object
			"nan_uv": fixture.records[info.uvs / 65536 - 1].values.encode_float(0, NAN)
			"missing_slot": fixture.values(info.mesh).totcol = 2
			"shader_cycle": fixture.values(info.texture).next = info.principled
		var result := BlendModel.read_model(write_fixture(mode, fixture.build()))
		check(not result.ok and not result.get("message", "").is_empty(), "unsupported or damaged input is rejected with a reason: " + mode)
	var fixture := Fixture.new()
	var info := fixture.basic()
	fixture.values(info.texture).idname = "ShaderNodeTexNoise"
	var unsupported := BlendModel.read_model(write_fixture("shader", fixture.build()))
	check(unsupported.ok and not unsupported.warnings.is_empty() and unsupported.materials.values()[0].images.is_empty(), "unsupported shader effects are reported without inventing image assignments")
	var job := Job.new()
	job.cancel()
	check(not BlendModel.read_model(write_fixture("cancel", fixture.build()), job).ok, "cancellation is honored before reading")
	check(not BlendModel.read_model(write_fixture("cancel_mesh", fixture.build()), CancelDuringMesh.new()).ok, "cancellation interrupts geometry preparation")
	for size in [0, 11, 48]: check(not BlendModel.read_model(write_fixture("truncated_%d" % size, fixture.build().slice(0, size))).ok, "truncated Blend data is rejected")

func wait_import(dock) -> void:
	var deadline := Time.get_ticks_msec() + 20000
	while dock._model_import_task.busy() and Time.get_ticks_msec() < deadline: await process_frame
	for frame in 3: await process_frame
	check(not dock._model_import_task.busy(), "background import completes")

func workflow() -> void:
	var fixture := Fixture.new()
	fixture.basic()
	var path := write_fixture("drop", fixture.build())
	check(Drop.blend_source({"files": [path]}) == path, "raw Blend drops choose static recovery")
	var single := write_fixture("single/model", fixture.build())
	check(Drop.blend_source(single.get_base_dir()) == single, "a downloaded folder containing one Blend model resolves automatically")
	check(not Drop.folder_model(folder).ok, "folders containing several models require a specific file")
	var direct := Drop.load_model(path)
	check(direct.ok, "model-drop API supports synchronous static recovery")
	if direct.ok: direct.node.free()
	var scene := Node3D.new()
	root.add_child(scene)
	var dock := ImportDock.new()
	dock.scene = scene
	root.add_child(dock)
	dock._select_canvas_mode(Dock.CANVAS_MODE_3D)
	dock._load_dropped_3d_model(path)
	check(dock._model_import_task.busy() and scene.get_child_count() == 0, "drop prepares in the shared background task before changing the scene")
	await wait_import(dock)
	check(scene.get_child_count() == 1 and dock._session_picker_dialog.visible and dock._session_picker_import_notes.visible, "drop opens the surface picker with import limitations")
	if scene.get_child_count() == 0:
		dock.queue_free()
		scene.queue_free()
		return
	var object: Node = scene.get_child(0)
	check(object.owner == scene and object.get_child(0).owner == scene, "dropped Blend hierarchy belongs to the destination scene")
	dock._session_picker_dialog.hide()
	dock._begin_3d_layer_session(Discovery.new().discover([object], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	await painting(dock)
	dock._finalize_3d_session_exit()
	dock.undo.history.undo()
	check(scene.get_child_count() == 0, "one undo removes the imported model")
	dock.undo.history.redo()
	check(scene.get_child(0) == object, "redo restores the same imported hierarchy")
	dock._clear_3d_session_picker()
	dock._load_dropped_3d_model(path)
	dock._model_import_task.cancel()
	await wait_import(dock)
	check(scene.get_child_count() == 1, "cancelling import leaves scene contents unchanged")
	check(not dock._model_import_error_dialog or not dock._model_import_error_dialog.visible, "cancelled imports do not show failure popups")
	var other := Node3D.new()
	root.add_child(other)
	dock._load_dropped_3d_model(path)
	dock.scene = other
	await wait_import(dock)
	check(other.get_child_count() == 0 and scene.get_child_count() == 1, "scene changes discard pending import without redirecting it")
	dock.undo.history.clear_history()
	dock.undo.history.free()
	dock.queue_free()
	await process_frame
	scene.free()
	other.free()

func failed_imports() -> void:
	var fixture := Fixture.new()
	var info := fixture.basic()
	fixture.values(info.object).modifiers = {"first": fixture.add("SubsurfModifierData", {"modifier": {"name": "Subdivision", "mode": 7}})}
	var path := write_fixture("unsupported_car", fixture.build())
	var rejected := BlendModel.read_model(path)
	check(not rejected.ok and rejected.message.contains("Model") and rejected.message.contains("Subdivision") and rejected.message.contains("GLB/glTF") and not rejected.message.contains("animation"), "modifier failure identifies the object, exact feature and recovery without unrelated causes")
	var scene := Node3D.new()
	var sentinel := Node3D.new()
	scene.add_child(sentinel)
	root.add_child(scene)
	var dock := ImportDock.new()
	dock.scene = scene
	root.add_child(dock)
	dock._load_dropped_3d_model(path)
	await wait_import(dock)
	var dialog: AcceptDialog = dock._model_import_error_dialog
	check(dialog != null and dialog.visible and dialog.title == "Model Import Failed", "failed background import opens an explicit failure popup")
	if dialog:
		check(dialog.dialog_text.contains(path.get_file()) and dialog.dialog_text.contains("Subdivision") and dialog.dialog_text.contains("GLB/glTF"), "failure popup retains the source file, exact reason and corrective guidance")
		check(not dock._model_import_task.visible, "failure popup appears after progress closes")
		if DisplayServer.get_name() != "headless":
			await process_frame
			root.get_texture().get_image().save_png(folder.path_join("import-failure.png"))
		dialog.hide()
	check(scene.get_child_count() == 1 and scene.get_child(0) == sentinel and not dock.undo.history.has_undo(), "failed import leaves existing scene contents and history unchanged")
	dock._load_dropped_3d_model(folder)
	for frame in 4: await process_frame
	check(dialog != null and dialog.visible and dialog.dialog_text.contains("several model files"), "synchronous folder failures use the same popup with fresh details")
	if dialog: dialog.hide()
	var malformed := write_fixture("damaged_model", PackedByteArray([1, 2, 3]))
	dock._load_dropped_3d_model(malformed)
	await wait_import(dock)
	check(dialog != null and dialog.visible and dialog.dialog_text.contains("damaged_model.blend") and not dialog.dialog_text.contains("Subdivision"), "damaged files show their own failure instead of stale modifier details")
	if dialog: dialog.hide()
	var good := Fixture.new()
	good.basic()
	dock._load_dropped_3d_model(write_fixture("after_failure", good.build()))
	await wait_import(dock)
	check(not dialog.visible and dock._session_picker_dialog.visible and scene.get_child_count() == 2, "a successful retry opens surface selection without an error popup")
	dock._session_picker_dialog.hide()
	dock._clear_3d_session_picker()
	dock.undo.history.clear_history()
	dock.undo.history.free()
	dock.queue_free()
	await process_frame
	scene.free()

func painting(dock) -> void:
	await process_frame
	var cache = dock._paint_3d_mesh_cache
	if not cache or not cache.is_valid():
		check(false, "imported geometry builds a paint picking cache")
		return
	var triangle: Dictionary = cache.get_triangle(0)
	var center: Vector3 = (triangle.a + triangle.b + triangle.c) / 3.0
	var preview: MeshInstance3D = dock._paint_3d_mesh
	var outward: Vector3 = (preview.global_basis.inverse().transposed() * triangle.normal).normalized()
	var target = dock._layer_session.get_active_target()
	var before: PackedByteArray = target.composite().get_data()
	var ray_offset: float = maxf(0.0000001, minf(triangle.a.distance_to(triangle.b), triangle.a.distance_to(triangle.c)) * 0.05)
	var hit: Dictionary = dock._query_3d_preview_mesh_hit(preview, cache, preview.to_global(center) + outward * ray_offset, -outward, target.target_id, dock._paint_3d_material)
	check(not hit.is_empty(), "converted winding and normals support front-facing brush ray hits")
	if hit.is_empty(): return
	var expected_uv: Vector2 = (triangle.uv_a + triangle.uv_b + triangle.uv_c) / 3.0
	check(hit.uv.distance_to(expected_uv) < 0.001, "ray hit retains the imported per-corner UV coordinates")
	dock._canvas.active_tool = preload("res://addons/GDDraw/gddraw_canvas.gd").ToolMode.BRUSH
	dock._canvas.brush_color = Color.GREEN
	dock._canvas.brush_size = 3
	check(dock._on_3d_paint_uv_started(hit), "imported model accepts a paint stroke")
	dock._on_3d_paint_uv_finished()
	check(dock._layer_session.get_active_target().composite().get_data() != before, "stroke changes imported texture pixels")
	dock._undo()
	check(dock._layer_session.get_active_target().composite().get_data() == before, "undo restores the imported texture pixels")
	dock._redo()
	check(dock._layer_session.get_active_target().composite().get_data() != before, "redo restores the stroke on the imported model")

func real_model(path: String) -> void:
	var hash := FileAccess.get_sha256(path)
	var job := Job.new()
	check(job.start(func(work): return BlendModel.read_model(path, work)) == OK, "real model starts on the shared material worker pool")
	while job.running(): await process_frame
	var decoded := job.finish()
	check(decoded.ok, "real static download decodes: " + decoded.get("message", ""))
	if not decoded.ok: return
	var built := BlendModel.materialize(decoded)
	var scene := Node3D.new()
	root.add_child(scene)
	Drop.attach(built.node, scene)
	var discovery := Discovery.new().discover([built.node], Discovery.Scope.SELECTED_HIERARCHY)
	check(discovery.status == "ok", "real model retains UVs and paintable materials")
	check(FileAccess.get_sha256(path) == hash, "real downloaded asset stays unchanged")
	if DisplayServer.get_name() != "headless":
		var dock := Dock.new()
		root.add_child(dock)
		dock.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		dock._select_canvas_mode(Dock.CANVAS_MODE_3D)
		dock._begin_3d_layer_session(discovery, false, false)
		dock._frame_created_primitive()
		for frame in 12: await process_frame
		root.get_texture().get_image().save_png(folder.path_join("real-model.png"))
		check(dock._texture_3d_session.has_active_session(), "real model opens in the GDDraw viewport")
		await painting(dock)
		dock._finalize_3d_session_exit()
		dock.queue_free()
		await process_frame
	scene.free()
