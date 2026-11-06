extends "res://tests/test_cross_object_gesture.gd"

const Document := preload("res://addons/GDDraw/gddraw_layer_document.gd")
const Coordinator := preload("res://addons/GDDraw/gddraw_3d_layer_coordinator.gd")

func _run() -> void:
	await batch_save(false)
	await batch_save(true)
	await batch_material_update()
	print("Albedo batch save: %d assertions, %d failures" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)

func batch_save(shared: bool) -> void:
	var directory := "res://albedo_batch_fixture/%d_%s" % [Time.get_ticks_usec(), shared]
	var source := Node3D.new()
	source.name = "AlbedoBatch"
	root.add_child(source)
	var shared_texture := texture(8)
	var objects: Array[MeshInstance3D] = []
	for index in range(2):
		var object := MeshInstance3D.new()
		object.name = "Object%d" % index
		object.mesh = mesh(shared_texture if shared else texture(8))
		source.add_child(object)
		object.owner = source
		objects.append(object)
	var dock := InputDock.new()
	root.add_child(dock)
	await process_frame

	dock._begin_3d_layer_session(Discovery.new().discover([source], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	var coordinator = dock._texture_3d_layer_coordinator
	check(coordinator != null, "albedo hierarchy opens")
	var targets: Array = dock._layer_session.paint_targets
	check(targets.size() == (1 if shared else 2), "shared albedo groups once; separate albedos stay independent")
	var colors := [Color.GREEN, Color.YELLOW]
	for index in range(targets.size()):
		var pixels := Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
		pixels.fill(colors[index])
		targets[index].set_selected_layer_image(pixels)
	dock._sync_canvas_to_active_layer()
	dock._show_3d_batch_save_dialog(dock.SessionTransition.NONE, PackedStringArray(), true, true)
	var rows: Array[Dictionary] = dock._save_3d_batch_dialog.get_plan()
	check(rows.size() == targets.size(), "review includes every changed albedo destination")
	for index in range(rows.size()):
		rows[index].destination = directory + "/texture%d.png" % index
		rows[index].save_as_destination = rows[index].destination
	dock._save_3d_batch_dialog.set_plan(rows, true, true, true, directory + "/artwork.gddraw", false)
	check(dock._validate_3d_batch_save_dialog(), "albedo batch validates")
	dock._on_3d_batch_save_all_requested()
	for step in range(600):
		dock._advance_3d_batch_save_workflow()
		await process_frame
		if dock._batch_texture_save_stage == dock.BatchTextureSaveStage.IDLE: break
	check(dock._batch_texture_save_stage == dock.BatchTextureSaveStage.IDLE and dock._batch_texture_save_context.get("failures", []).is_empty(), "albedo batch completes all selected outputs")
	for index in range(objects.size()):
		var expected: Color = colors[0 if shared else index]
		check(objects[index].get_active_material(0).albedo_texture.get_image().get_pixel(2, 2) == expected, "every scene object receives saved albedo: %s / %d" % [shared, index])
	for index in range(targets.size()):
		var path := directory + "/texture%d.png" % index
		var saved := Image.new()
		check(saved.load(path) == OK and saved.get_pixel(2, 2) == colors[index], "each PNG contains its own edited pixels")
		for member in coordinator.target_members[targets[index].target_id]:
			check(member.session.texture_path == path and member.session.baseline_image.get_pixel(2, 2) == colors[index], "each shared binding adopts saved path and baseline")
	check(not coordinator.is_dirty(), "completed batch leaves every albedo baseline clean")
	var reopened = dock._layer_session.get_script().new()
	var restored := Coordinator.new()
	check(Document.load_into_session(directory + "/artwork.gddraw", reopened).ok, "batch artwork reopens")
	check(restored.restore_session(reopened, null, source).status == "ok", "saved albedo bindings reattach")
	check(not restored.is_dirty(), "reopened albedo batch is clean")
	restored.clear()
	if shared:
		# Scene undo can restore a previous binding without changing layer pixels.
		var assigned: Material = objects[1].get_surface_override_material(0)
		objects[1].set_surface_override_material(0, null)
		check(coordinator.is_dirty(), "restoring an old shared assignment marks the target dirty")
		objects[1].set_surface_override_material(0, assigned)
		check(not coordinator.is_dirty(), "restoring the saved shared assignment returns to clean")
		var pixels := Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
		pixels.fill(Color.CYAN)
		targets[0].set_selected_layer_image(pixels)
		dock._sync_canvas_to_active_layer()
		dock._show_3d_batch_save_dialog(dock.SessionTransition.NONE, PackedStringArray(), true, true)
		rows = dock._save_3d_batch_dialog.get_plan()
		rows[0].destination = directory + "/second.png"
		rows[0].save_as_destination = rows[0].destination
		dock._save_3d_batch_dialog.set_plan(rows, true, true, true, directory + "/artwork.gddraw", false)
		dock._on_3d_batch_save_all_requested()
		for step in range(600):
			dock._advance_3d_batch_save_workflow()
			await process_frame
			if dock._batch_texture_save_stage == dock.BatchTextureSaveStage.IDLE: break
		check(dock._batch_texture_save_context.get("failures", []).is_empty(), "repeat shared-albedo save completes")
		for object in objects:
			check(object.get_active_material(0).albedo_texture.get_image().get_pixel(2, 2) == Color.CYAN, "repeat Save As updates every shared object")
		check(shared_texture.get_image().get_pixel(2, 2) == Color.BLACK, "shared Save As preserves original source texture")
	dock.free()
	source.free()
	await process_frame

func batch_material_update() -> void:
	var directory := "res://albedo_batch_fixture/materials_%d" % Time.get_ticks_usec()
	var source := Node3D.new()
	source.name = "MaterialBatch"
	root.add_child(source)
	for index in range(2):
		var object := MeshInstance3D.new()
		object.name = "Object%d" % index
		object.mesh = mesh(texture(8))
		source.add_child(object)
		object.owner = source
	var dock := InputDock.new()
	root.add_child(dock)
	await process_frame
	dock._begin_3d_layer_session(Discovery.new().discover([source], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	var coordinator = dock._texture_3d_layer_coordinator
	var targets: Array = dock._layer_session.paint_targets
	check(targets.size() == 2, "material batch has two independent targets")
	var support = load("res://addons/GDDraw/gddraw_3d_material_support.gd")
	var payload = load("res://addons/GDDraw/gddraw_material_layer.gd")
	for index in range(targets.size()):
		var target = targets[index]
		check(support.convert(target, support.inspect_members(coordinator.target_members[target.target_id])), "material batch target converts")
		var mask := Image.create_empty(8, 8, false, Image.FORMAT_R8)
		mask.fill(Color.WHITE)
		target.add_material_layer(payload.create(payload.Source.create(Color.RED if index == 0 else Color.BLUE, 0.3, 0.7), mask))
	for iteration in range(2):
		if iteration == 1:
			for target in targets: target.set_node_opacity(target.selected_layer_id, 0.5)
		dock._sync_canvas_to_active_layer()
		for target in targets: dock._material_surface_channels(target)
		dock._show_material_export_review()
		var rows: Array[Dictionary] = dock._save_3d_batch_dialog.get_plan()
		check(rows.size() == 2, "material review contains both changed outputs")
		for index in range(rows.size()):
			var destination := directory + "/material%d.tres" % index
			if iteration == 0:
				rows[index].destination = destination
				rows[index].save_as_destination = destination
			else:
				check(rows[index].destination == destination, "both materials remember their update destination")
		dock._save_3d_batch_dialog.set_plan(rows, true, true, true, directory + "/artwork.gddraw", false)
		dock._on_3d_batch_save_all_requested()
		for step in range(600):
			dock._advance_3d_batch_save_workflow()
			await process_frame
			if dock._batch_texture_save_stage == dock.BatchTextureSaveStage.IDLE: break
		check(dock._batch_texture_save_context.get("failures", []).is_empty() and not coordinator.is_dirty(), "both material exports finish cleanly")
		check(dock._last_material_save_timings.materials.size() == 2, "batch captures separate timing records for both materials")
		for timing in dock._last_material_save_timings.materials:
			check(timing.cached_channels == 6 and timing.has("import_wait_ms") and timing.has("publish_assign_ms"), "batch uses committed previews and records import and assignment stages")
		for target in targets:
			var expected: Image = target.composite_channels().albedo
			var exported := Image.new()
			check(exported.load(target.binding.material_export.paths.albedo) == OK and exported.get_data() == expected.get_data(), "each exported albedo matches its own current artwork")
			for member in coordinator.target_members[target.target_id]:
				var assigned: Material = member.session.target.get_material_for_slot(member.session.material_slot)
				check(assigned.albedo_texture.get_image().get_data() == expected.get_data(), "every material assignment receives its own updated albedo")
	dock.free()
	source.free()
	await process_frame
