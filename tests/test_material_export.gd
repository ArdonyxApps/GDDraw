extends "res://tests/test_cross_object_gesture.gd"
const Export := preload("res://addons/GDDraw/gddraw_material_export.gd")
const Support := preload("res://addons/GDDraw/gddraw_3d_material_support.gd")
const Payload := preload("res://addons/GDDraw/gddraw_material_layer.gd")
const Document := preload("res://addons/GDDraw/gddraw_layer_document.gd")
const Coordinator := preload("res://addons/GDDraw/gddraw_3d_layer_coordinator.gd")

class EditorHistory:
	extends RefCounted
	var history := UndoRedo.new()
	func create_action(label: String): history.create_action(label)
	func add_do_method(object: Object, method: String, a, b): history.add_do_method(Callable(object, method).bind(a, b))
	func add_undo_method(object: Object, method: String, a, b): history.add_undo_method(Callable(object, method).bind(a, b))
	func add_do_property(object: Object, property: String, value): history.add_do_property(object, property, value)
	func add_undo_property(object: Object, property: String, value): history.add_undo_property(object, property, value)
	func commit_action(): history.commit_action()

var output_dir := ""

func _run() -> void:
	if "--finish-update" in OS.get_cmdline_user_args():
		finish_imported_update()
	elif "--verify-update" in OS.get_cmdline_user_args():
		verify_imported_update()
	elif "--imported" in OS.get_cmdline_user_args():
		imported_round_trip()
	else:
		output_dir = "res://material_export_fixture/run_%d" % Time.get_ticks_usec()
		await export_workflow()
		await export_2d()
	print("Material export: %d assertions, %d failures" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)

func export_2d() -> void:
	var dock = InputDock.new()
	root.add_child(dock)
	await process_frame
	dock._layer_session.initialize_2d(Vector2i(8, 8))
	var target = dock._layer_session.get_active_target()
	var mask := Image.create_empty(8, 8, false, Image.FORMAT_R8)
	mask.fill(Color.WHITE)
	target.add_material_layer(Payload.create(Payload.Source.create(Color.RED, 0.2, 0.8), mask))
	dock._sync_canvas_to_active_layer()
	dock._show_material_export_review()
	var rows: Array[Dictionary] = dock._save_3d_batch_dialog.get_plan()
	check(rows.size() == 1 and rows[0].export_only, "2D panel opens material export review")
	rows[0].destination = output_dir + "/flat.tres"
	dock._save_3d_batch_dialog.set_plan(rows, true, true, true, output_dir + "/flat.gddraw", false)
	check(dock._validate_3d_batch_save_dialog(), "2D export review validates without scene")
	dock._on_3d_batch_save_all_requested()
	for frame in range(600):
		dock._advance_3d_batch_save_workflow()
		await process_frame
		if dock._batch_texture_save_stage == dock.BatchTextureSaveStage.IDLE: break
	check(FileAccess.file_exists(output_dir + "/flat.tres") and FileAccess.file_exists(output_dir + "/flat.gddraw"), "2D export saves material plus editable document")
	var material: StandardMaterial3D = ResourceLoader.load(output_dir + "/flat.tres", "StandardMaterial3D", ResourceLoader.CACHE_MODE_IGNORE)
	check(material.uv1_scale == Vector3.ONE and absf(material.metallic_texture.get_image().get_pixel(2, 2).r - 0.8) < 0.005, "2D material uses baked scalar maps and identity placement")
	check(not target.binding.has("material_surface") and target.binding.has("material_export"), "2D remembers export without creating a scene binding")
	var reopened = dock._layer_session.get_script().new()
	check(Document.load_into_session(output_dir + "/flat.gddraw", reopened).ok, "2D exported artwork reopens")
	dock._layer_session = reopened
	target = reopened.get_active_target()
	check(Export.remembered_destination(target) == output_dir + "/flat.tres", "reopened 2D artwork remembers destination")
	var before_edit: Dictionary = reopened.capture_state()
	target.set_node_opacity(target.selected_layer_id, 0.5)
	dock._sync_canvas_to_active_layer()
	dock._show_material_export_review()
	rows = dock._save_3d_batch_dialog.get_plan()
	check(rows[0].destination == output_dir + "/flat.tres", "2D review defaults to previous export")
	var item: TreeItem = dock._save_3d_batch_dialog._item_by_target_id[target.target_id]
	check(item.get_text(dock._save_3d_batch_dialog.COLUMN_ACTION) == "Update Material", "2D review labels repeat export Update Material")
	dock._on_3d_batch_save_all_requested()
	for frame in range(600):
		dock._advance_3d_batch_save_workflow()
		await process_frame
		if dock._batch_texture_save_stage == dock.BatchTextureSaveStage.IDLE: break
	check(dock._batch_texture_save_context.get("failures", []).is_empty() and target.binding.material_export.content_key == Export.content_key(target), "2D batch updates saved export")
	var latest_receipt: Dictionary = target.binding.material_export.duplicate(true)
	dock._restore_layer_session(before_edit)
	target = dock._layer_session.get_active_target()
	check(target.binding.material_export == latest_receipt and Export.content_key(target) != latest_receipt.content_key, "2D artwork undo preserves latest external export receipt")
	check(Document.load_into_session(output_dir + "/flat.gddraw", reopened).ok and reopened.get_active_target().binding.material_export == latest_receipt, "updated 2D receipt persists in layered save")
	dock.free()
	await process_frame

func imported_round_trip() -> void:
	output_dir = FileAccess.get_file_as_string("user://material-export-fixture.txt")
	var source := Node3D.new()
	source.name = "ExportScene"
	root.add_child(source)
	var original: StandardMaterial3D = load(output_dir + "/source.tres")
	for name in ["First", "Second"]:
		var object := MeshInstance3D.new()
		object.name = name
		object.mesh = mesh(original.albedo_texture)
		object.mesh.surface_set_material(0, original)
		source.add_child(object)
		object.owner = source
	var session = load("res://addons/GDDraw/gddraw_layer_session.gd").new()
	check(Document.load_into_session(output_dir + "/batch.gddraw", session).ok, "native import fixture reopens")
	var coordinator := Coordinator.new()
	check(coordinator.restore_session(session, null, source).status == "ok", "native fixture bindings reattach")
	var target = session.get_active_target()
	var paths := Export.output_paths(output_dir + "/native.tres")
	var textures := {}
	for channel in Export.CHANNELS:
		paths[channel] = Export.output_paths(output_dir + "/painted.tres")[channel]
		textures[channel] = ResourceLoader.load(paths[channel], "Texture2D", ResourceLoader.CACHE_MODE_REPLACE)
		check(textures[channel] is CompressedTexture2D, "real Godot texture import: " + str(channel))
	var pending := {"paths": paths, "content_key": Export.content_key(target)}
	var result := Export.finish(target, coordinator.target_members[target.target_id], pending, textures)
	check(result.status == "ok", "real imported textures produce assigned material")
	if result.status != "ok": source.free(); return
	var disk_material: StandardMaterial3D = ResourceLoader.load(paths.material, "StandardMaterial3D", ResourceLoader.CACHE_MODE_IGNORE)
	for channel in Export.CHANNELS:
		check(disk_material.get(str(channel) + "_texture").resource_path == paths[channel], "material resource references external PNG: " + str(channel))
	check(absf(disk_material.roughness_texture.get_image().get_pixel(2, 2).r - 0.18) < 0.005 and disk_material.metallic_texture.get_image().get_pixel(2, 2).r > 0.99, "real imports retain linear scalar values")
	var scene := PackedScene.new()
	check(scene.pack(source) == OK and ResourceSaver.save(scene, output_dir + "/applied.tscn") == OK, "assigned scene saves")
	check(Document.save_session(session, output_dir + "/applied.gddraw").ok, "applied artwork saves")
	coordinator.clear()
	source.free()
	var loaded_scene: PackedScene = ResourceLoader.load(output_dir + "/applied.tscn", "PackedScene", ResourceLoader.CACHE_MODE_IGNORE)
	var instance := loaded_scene.instantiate()
	root.add_child(instance)
	check(instance.get_node("First").get_active_material(0).resource_path == paths.material, "saved scene reopens with exported material")
	check(Document.load_into_session(output_dir + "/applied.gddraw", session).ok and coordinator.restore_session(session, null, instance).status == "ok", "saved scene and editable material artwork reattach together")
	check(not coordinator.is_dirty(), "imported resource round trip keeps export baseline")
	target = session.get_active_target()
	target.set_node_opacity(target.selected_layer_id, 0.5)
	pending = Export.write_textures(target, paths.material, coordinator.target_members[target.target_id])
	check(pending.status == "ok" and pending.updating, "real imported material stages update")
	if pending.status == "ok":
		pending.erase("images")
		var file := FileAccess.open(output_dir + "/pending-update.json", FileAccess.WRITE)
		file.store_string(JSON.stringify(pending))
		file.close()
		check(Document.save_session(session, output_dir + "/pending-update.gddraw").ok, "save update artwork for import restart")
	coordinator.clear()
	instance.free()

func finish_imported_update() -> void:
	output_dir = FileAccess.get_file_as_string("user://material-export-fixture.txt")
	var packed: PackedScene = load(output_dir + "/applied.tscn")
	var instance := packed.instantiate()
	root.add_child(instance)
	var session = load("res://addons/GDDraw/gddraw_layer_session.gd").new()
	var coordinator := Coordinator.new()
	check(Document.load_into_session(output_dir + "/pending-update.gddraw", session).ok and coordinator.restore_session(session, null, instance).status == "ok", "native update artwork reattaches after imports")
	var target = session.get_active_target()
	var pending: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(output_dir + "/pending-update.json"))
	var textures := {}
	for channel in Export.CHANNELS:
		textures[channel] = load(pending.paths[channel])
		check(textures[channel] is CompressedTexture2D, "updated channel imported by Godot: " + str(channel))
	var uid := ResourceLoader.get_resource_uid(pending.paths.material)
	check(uid != -1, "editor import establishes a real material UID")
	var history := EditorHistory.new()
	var result := Export.finish(target, coordinator.target_members[target.target_id], pending, textures, history)
	check(result.status == "ok", "native update publishes after imports: " + result.get("message", ""))
	if result.status == "ok":
		coordinator.material_exports[target.target_id] = result.record.duplicate(true)
		check(ResourceLoader.get_resource_uid(pending.paths.material) == uid, "real material UID survives update")
		for channel in Export.CHANNELS:
			check(result.material.get(str(channel) + "_texture").resource_path == pending.paths[channel], "updated material references new PNG: " + str(channel))
		packed = PackedScene.new()
		check(packed.pack(instance) == OK and ResourceSaver.save(packed, output_dir + "/updated.tscn") == OK and Document.save_session(session, output_dir + "/updated-native.gddraw").ok, "updated scene and artwork save")
		history.history.undo()
		packed = PackedScene.new()
		check(packed.pack(instance) == OK and ResourceSaver.save(packed, output_dir + "/undone-native.tscn") == OK, "native undone scene saves")
		history.history.redo()
		check(not coordinator.is_dirty(), "native redo restores clean updated baseline")
		var unchanged := Export.write_textures(target, pending.paths.material, coordinator.target_members[target.target_id])
		check(unchanged.status == "ok" and unchanged.timings.reused_channels == 6 and unchanged.written.is_empty(), "actual Godot imports retain reusable PNG receipts and settings")
		Export.discard_pending(unchanged)
	history.history.clear_history()
	coordinator.clear()
	instance.free()

func verify_imported_update() -> void:
	output_dir = FileAccess.get_file_as_string("user://material-export-fixture.txt")
	var packed: PackedScene = load(output_dir + "/updated.tscn")
	var instance := packed.instantiate()
	root.add_child(instance)
	var session = load("res://addons/GDDraw/gddraw_layer_session.gd").new()
	var coordinator := Coordinator.new()
	check(Document.load_into_session(output_dir + "/updated-native.gddraw", session).ok and coordinator.restore_session(session, null, instance).status == "ok", "fresh process reopens updated scene and artwork")
	check(not coordinator.is_dirty() and Export.validate_export_destination(session.get_active_target(), output_dir + "/native.tres").is_empty(), "reopened native update is clean and reusable")
	var material: StandardMaterial3D = instance.get_node("First").get_active_material(0)
	check(absf(material.roughness_texture.get_image().get_pixel(2, 2).r - 0.39) < 0.01, "updated scene retains edited roughness pixels")
	coordinator.clear()
	instance.free()
	packed = load(output_dir + "/undone-native.tscn")
	instance = packed.instantiate()
	material = instance.get_node("First").get_active_material(0)
	check(absf(material.roughness_texture.get_image().get_pixel(2, 2).r - 0.18) < 0.01, "fresh process opens undone scene with previous roughness")
	check(material.roughness_texture.resource_path == Export.output_paths(output_dir + "/painted.tres").roughness, "undone native scene keeps old immutable texture reference")
	instance.free()

func export_workflow() -> void:
	var source := Node3D.new()
	source.name = "ExportScene"
	root.add_child(source)
	var atlas := texture(32)
	var objects: Array[MeshInstance3D] = []
	for name in ["First", "Second"]:
		var object := MeshInstance3D.new()
		object.name = name
		object.mesh = mesh(atlas)
		source.add_child(object)
		object.owner = source
		object.mesh.surface_get_material(0).roughness = 0.6
		objects.append(object)
	var dock = InputDock.new()
	root.add_child(dock)
	await process_frame
	dock._begin_3d_layer_session(Discovery.new().discover([source], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	var coordinator = dock._texture_3d_layer_coordinator
	var target = dock._layer_session.get_active_target()
	var members: Array = coordinator.target_members[target.target_id]
	var before_conversion: Dictionary = dock._layer_session.capture_state()
	check(members.size() == 2, "shared target has both scene bindings")
	check(Support.convert(target, Support.inspect_members(members)), "surface converts")
	var mask := Image.create_empty(32, 32, false, Image.FORMAT_R8)
	mask.fill_rect(Rect2i(0, 0, 16, 32), Color.WHITE)
	var normal := Image.create_empty(2, 2, false, Image.FORMAT_RGBA8)
	normal.fill(Color(0.8, 0.4, 1))
	var ao := Image.create_empty(2, 2, false, Image.FORMAT_R8)
	ao.fill(Color(0.3, 0, 0))
	var payload = Payload.create(Payload.Source.create(Color(0.7, 0.5, 0.2), 0.18, 1, {&"normal": Payload.Source.NormalMap.prepare(normal), &"ao": ao, &"heightmap": ao}), mask)
	target.add_material_layer(payload)
	dock._sync_canvas_to_active_layer()
	var artwork_before: Dictionary = dock._layer_session.capture_state()
	check(Export.is_dirty(target, members), "unexported material is dirty")
	var path := output_dir + "/painted.tres"
	check(not Export.validate_destination("res://addons/GDDraw/no.tres").is_empty(), "plugin output rejected")
	check(not Export.validate_destination("user://no.tres").is_empty(), "non-project output rejected")
	check(not Export.validate_destination("res://wrong.png").is_empty(), "material suffix required")
	check(Export.validate_target(target, members).is_empty(), "live compatible bindings accepted")
	var result := Export.write_textures(target, path, members)
	check(result.status == "ok", "six texture files written")
	if result.status != "ok": dock.free(); source.free(); return
	check(not FileAccess.file_exists(path), "material is not published before textures import")
	check(objects[0].get_surface_override_material(0) == null, "baking does not assign a partial material")
	var textures := {}
	for channel in Export.CHANNELS:
		var baked := Image.load_from_file(result.paths[channel])
		check(baked != null and baked.get_size() == Vector2i(32, 32), "channel PNG readable: " + str(channel))
		baked.convert(result.images[channel].get_format())
		check(baked.get_data() == result.images[channel].get_data(), "lossless channel PNG matches composite: " + str(channel))
		textures[channel] = ImageTexture.create_from_image(baked)
		var config := ConfigFile.new()
		check(config.load(result.paths[channel] + ".import") == OK and config.get_value("params", "compress/mode") == 0, "lossless import configured")
	check(absf(result.images.roughness.get_pixel(2, 2).r - 0.18) < 0.005 and absf(result.images.roughness.get_pixel(20, 2).r - 0.6) < 0.005, "bake includes painted and imported roughness")
	check(result.images.metallic.get_pixel(2, 2).r == 1 and result.images.metallic.get_pixel(20, 2).r == 0, "bake includes metallic coverage")
	check(result.images.normal.get_format() == Image.FORMAT_RGBA8 and result.images.normal.get_pixel(2, 2).r > 0.75 and result.images.normal.get_pixel(20, 2).b == 1.0, "normal PNG retains RGB directions and unpainted flat background")
	check(absf(result.images.ao.get_pixel(2, 2).r - 0.3) < 0.01 and result.images.ao.get_pixel(20, 2).r == 1.0, "AO PNG retains scalar coverage and white background")
	check(not Export.validate_destination(path).is_empty(), "existing channel files cannot be overwritten")
	var original: Material = objects[0].mesh.surface_get_material(0)
	var history := EditorHistory.new()
	var finished := Export.finish(target, members, result, textures, history)
	check(finished.status == "ok", "material saved and assigned")
	if finished.status != "ok": dock.free(); source.free(); return
	coordinator.material_exports[target.target_id] = finished.record.duplicate(true)
	check(objects[0].get_active_material(0) == objects[1].get_active_material(0), "shared bindings get one exported material")
	check(objects[0].get_active_material(0) != original and original.roughness_texture == null and original.albedo_texture == atlas, "original material and texture stay intact")
	check(FileAccess.file_exists(path) and finished.material.resource_path == path, "assigned material is a saved resource")
	check(finished.material.metallic == 1 and finished.material.roughness == 1 and finished.material.albedo_color == Color.WHITE, "baked values are not multiplied twice")
	check(finished.material.normal_enabled and finished.material.ao_enabled and finished.material.normal_scale == 1.0, "assigned material enables normal and AO without multiplying strength twice")
	check(finished.material.heightmap_enabled and finished.material.heightmap_deep_parallax and finished.material.heightmap_scale == 16.0 and finished.material.heightmap_texture == textures.heightmap, "assigned material enables canonical height without scaling depth twice")
	check(not coordinator.is_dirty(), "export baseline recognizes all six channels")
	check(history.history.undo(), "scene assignment can undo")
	check(objects[0].get_active_material(0) == original and objects[1].get_surface_override_material(0) == null, "one scene undo restores both bindings")
	check(coordinator.is_dirty(), "scene undo makes assignment dirty")
	history.history.redo()
	check(not coordinator.is_dirty(), "scene redo restores export baseline")
	var archive := output_dir + "/artwork.gddraw"
	check(Document.save_session(dock._layer_session, archive).ok, "layered save retains export metadata")
	var reopened = dock._layer_session.get_script().new()
	check(Document.load_into_session(archive, reopened).ok, "exported document reloads")
	var reattached := Coordinator.new()
	check(reattached.restore_session(reopened, null, source).status == "ok", "exported scene reattaches to editable layers")
	check(not reattached.is_dirty(), "reopened export baseline is clean")
	reattached.clear()
	dock._restore_layer_session(before_conversion)
	target = dock._layer_session.get_active_target()
	check(target.binding.get("material_surface", false) and coordinator.is_dirty(), "undo before first paint retains a material target needing export")
	check(absf(target.composite_channels().roughness.get_pixel(2, 2).r - 0.6) < 0.005, "undo after export can bake original scalar values")
	dock._restore_layer_session(artwork_before)
	target = dock._layer_session.get_active_target()
	check(not coordinator.is_dirty(), "artwork history restoration retains external export baseline")
	var selected: String = target.selected_layer_id
	target.set_node_opacity(selected, 0.5)
	check(coordinator.is_dirty(), "coverage opacity change requires a new export")
	target.set_node_opacity(selected, 1)
	check(not coordinator.is_dirty(), "restoring artwork matches saved export")
	export_updates(dock, target, members, objects, history)
	# Failed imports and changes during export never assign a partial material.
	var second := Export.write_textures(target, output_dir + "/retry.tres", members)
	check(second.status == "ok", "second fresh export writes")
	check(Export.finish(target, members, second, {}).status == "error", "missing imported channel rejects assignment")
	var assigned: Material = objects[0].get_active_material(0)
	target.set_node_opacity(selected, 0.5)
	check(Export.finish(target, members, second, textures).status == "error", "artwork changed during import rejects assignment")
	check(objects[0].get_active_material(0) == assigned, "failed export preserves assigned material")
	target.set_node_opacity(selected, 1)
	# Save review includes all bindings and all channels, and rejects collisions.
	var rows: Array[Dictionary] = dock._build_3d_batch_save_plan(PackedStringArray(), true, true)
	check(rows.size() == 1 and rows[0].action == dock._save_3d_batch_dialog.ACTION_MATERIAL, "save review has one whole-material row")
	check(rows[0].source_path.contains("First") and rows[0].source_path.contains("Second"), "review names every affected binding")
	rows[0].destination = output_dir + "/batch.tres"
	dock._save_3d_batch_dialog.set_plan(rows, true, true, true, output_dir + "/batch.gddraw", false)
	check(dock._validate_3d_batch_save_dialog(), "material save review validates")
	for channel_index in range(Export.CHANNELS.size()):
		dock._save_3d_batch_dialog.preview_channel.select(channel_index)
		dock._save_3d_batch_dialog._refresh_preview()
		check(dock._save_3d_batch_dialog._preview_image != null, "review displays channel %d" % channel_index)
	dock._start_3d_batch_save(false)
	for frame in range(600):
		dock._advance_3d_batch_save_workflow()
		await process_frame
		if dock._batch_texture_save_stage == dock.BatchTextureSaveStage.IDLE: break
	check(dock._batch_texture_save_stage == dock.BatchTextureSaveStage.IDLE and FileAccess.file_exists(output_dir + "/batch.gddraw"), "batch completes material assignment plus layered save")
	check(objects[0].get_active_material(0).resource_path == output_dir + "/batch.tres", "batch assigns exported resource")
	check(not coordinator.is_dirty() and not dock._layer_session.is_layered_dirty(), "successful batch advances both baselines")
	# Assignment uses scene-owned properties for CSG and mesh-wide overrides.
	var csg := CSGBox3D.new()
	csg.material = original
	root.add_child(csg)
	var surface = load("res://addons/GDDraw/gddraw_3d_surface_target.gd").new()
	surface.source_node = csg
	surface.is_csg = true
	var csg_members: Array = [{"session": {"target": surface, "source_node": csg, "material": original, "material_slot": 0, "uv_vertices": PackedVector2Array([Vector2.ZERO, Vector2.ONE])}}]
	var csg_pending := Export.write_textures(target, output_dir + "/csg.tres", csg_members)
	check(csg_pending.status == "ok", "CSG output can be prepared")
	var csg_result := Export.finish(target, csg_members, csg_pending, textures, history)
	check(csg_result.status == "ok" and csg.material != original, "CSG receives fresh material")
	history.history.undo()
	check(csg.material == original, "CSG assignment undo restores original material")
	history.history.clear_history()
	csg.free()
	var overridden := MeshInstance3D.new()
	overridden.mesh = mesh(atlas, 2)
	overridden.material_override = original
	root.add_child(overridden)
	var override_members: Array = []
	for slot in range(2):
		var binding = load("res://addons/GDDraw/gddraw_3d_surface_target.gd").new()
		binding.source_node = overridden
		binding.source_mesh = overridden.mesh
		override_members.append({"session": {"target": binding, "source_node": overridden, "material": original, "material_slot": slot, "uv_vertices": PackedVector2Array([Vector2.ZERO, Vector2.ONE])}})
	check(Export.assignment_plan([override_members[0]]).status == "error", "partial mesh-wide override assignment is blocked")
	check(Export.assignment_plan(override_members).assignments.size() == 1, "whole mesh-wide override is assigned once")
	overridden.free()
	# Keep a small fixture for a real editor import and dependency round trip.
	var file := FileAccess.open("user://material-export-fixture.txt", FileAccess.WRITE)
	file.store_string(output_dir)
	file.close()
	check(ResourceSaver.save(original, output_dir + "/source.tres") == OK, "save original fixture")
	history.history.clear_history()
	dock.free()
	source.free()
	await process_frame

func export_updates(dock, target, members: Array, objects: Array[MeshInstance3D], history) -> void:
	var previous: Dictionary = target.binding.material_export.duplicate(true)
	var path: String = previous.paths.material
	var previous_material: Material = objects[0].get_active_material(0)
	var original_uid := ResourceLoader.get_resource_uid(path)
	var hashes := {}
	for channel in Export.CHANNELS: hashes[channel] = FileAccess.get_sha256(previous.paths[channel])
	target.binding.material_export.erase("material_sha256")
	check(not Export.validate_export_destination(target, path).is_empty(), "legacy unverified receipt cannot overwrite an existing export")
	target.binding.material_export = previous.duplicate(true)
	check(Export.validate_export_destination(target, path).is_empty(), "verified owned export can be updated")
	target.set_node_opacity(target.selected_layer_id, 0.5)
	var pending := Export.write_textures(target, path, members)
	check(pending.status == "ok" and pending.updating, "repeat export stages new texture revision")
	if pending.status != "ok": return
	check(FileAccess.get_sha256(path) == previous.material_sha256, "staging retains prior material file")
	for channel in Export.CHANNELS:
		check((pending.paths[channel] != previous.paths[channel] or pending.reused.has(channel)) and FileAccess.get_sha256(previous.paths[channel]) == hashes[channel], "update preserves previous texture: " + str(channel))
	check(Export.finish(target, members, pending, {}).status == "error" and FileAccess.get_sha256(path) == previous.material_sha256, "missing imported channels preserve previous export")
	var textures := {}
	for channel in Export.CHANNELS: textures[channel] = ImageTexture.create_from_image(pending.images[channel])
	var finished := Export.finish(target, members, pending, textures, history)
	check(finished.status == "ok", "update publishes and assigns the same material destination")
	if finished.status != "ok": return
	dock._texture_3d_layer_coordinator.material_exports[target.target_id] = finished.record.duplicate(true)
	check(finished.material.resource_path == path and Export.remembered_destination(target) == path, "updated destination stays stable")
	check(original_uid != -1 and ResourceLoader.get_resource_uid(path) == original_uid, "update preserves resource UID")
	check(not dock._texture_3d_layer_coordinator.is_dirty(), "updated artwork and assignment match saved baseline")
	check(history.history.undo(), "update assignment can undo")
	var undone: Material = objects[0].get_active_material(0)
	check(undone != finished.material and undone.resource_path.is_empty() and undone.albedo_texture == previous_material.albedo_texture, "update undo restores pathless snapshot with previous textures")
	check(objects[1].get_active_material(0) == undone, "update undo preserves shared assignment")
	var packed := PackedScene.new()
	check(packed.pack(objects[0].get_parent()) == OK and ResourceSaver.save(packed, output_dir + "/undone.tscn") == OK, "undone scene saves")
	var reloaded: PackedScene = ResourceLoader.load(output_dir + "/undone.tscn", "PackedScene", ResourceLoader.CACHE_MODE_IGNORE)
	var instance := reloaded.instantiate()
	check(instance.get_node("First").get_active_material(0).albedo_texture.get_image().get_data() == previous_material.albedo_texture.get_image().get_data(), "saved undone scene reopens with previous appearance")
	instance.free()
	history.history.redo()
	check(not dock._texture_3d_layer_coordinator.is_dirty(), "redo restores latest exported assignment")
	var rows: Array[Dictionary] = dock._build_3d_batch_save_plan(PackedStringArray(), true, true)
	check(rows[0].destination == path, "3D review remembers updated destination")
	var archive := output_dir + "/updated.gddraw"
	var reopened = dock._layer_session.get_script().new()
	check(Document.save_session(dock._layer_session, archive).ok and Document.load_into_session(archive, reopened).ok and Export.validate_export_destination(reopened.get_active_target(), path).is_empty(), "reopened artwork can update the same destination")
	# External edits between staging and publishing must also be protected.
	pending = Export.write_textures(target, path, members)
	var saved := FileAccess.get_file_as_bytes(path)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(saved)
	file.store_string("\n; External editor change\n")
	file.close()
	var external_hash := FileAccess.get_sha256(path)
	check(not Export.validate_export_destination(target, path).is_empty(), "external material edits block repeat export")
	check(Export.finish(target, members, pending, textures, history).status == "error" and FileAccess.get_sha256(path) == external_hash, "external edit during import is preserved")
	Export.discard_pending(pending)
	var cleaned := true
	for written in pending.written:
		if FileAccess.file_exists(written): cleaned = false
	check(cleaned and FileAccess.file_exists(finished.record.paths.albedo), "failed update cleans only its uncommitted textures")
	file = FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(saved)
	file.close()
	# Restore test artwork, then update again to exercise repeated receipts.
	target.set_node_opacity(target.selected_layer_id, 1.0)
	pending = Export.write_textures(target, path, members)
	textures.clear()
	for channel in Export.CHANNELS: textures[channel] = ImageTexture.create_from_image(pending.images[channel])
	finished = Export.finish(target, members, pending, textures, history)
	check(finished.status == "ok", "subsequent update reuses latest receipt")
	if finished.status == "ok": dock._texture_3d_layer_coordinator.material_exports[target.target_id] = finished.record.duplicate(true)
