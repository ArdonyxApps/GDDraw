extends "res://tests/test_material_3d.gd"
const Export := preload("res://addons/GDDraw/gddraw_material_export.gd")

func _run() -> void:
	await sharing_workflow()
	print("Material sharing: %d assertions, %d failures" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)

func sharing_workflow() -> void:
	var source := Node3D.new()
	source.name = "SharedSurfaces"
	root.add_child(source)
	var atlas := texture(32)
	var fixture := "res://material_sharing_fixture/run_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(fixture)
	var original_path := fixture + "/original.png"
	atlas.get_image().save_png(original_path)
	atlas.set_meta("gddraw_source_path", original_path)
	var objects: Array[MeshInstance3D] = []
	for index in range(3):
		var object := MeshInstance3D.new()
		object.name = "Object%d" % index
		object.mesh = mesh(atlas)
		object.position.x = index * 3
		var material: StandardMaterial3D = object.mesh.surface_get_material(0)
		material.roughness = 0.8 if index == 1 else 0.2
		material.resource_name = "Different label %d" % index
		source.add_child(object)
		objects.append(object)
	check(Support.sharing_key(objects[0].get_active_material(0)) == Support.sharing_key(objects[2].get_active_material(0)), "resource names do not separate matching surfaces")
	var changed: StandardMaterial3D = objects[2].get_active_material(0)
	for property in ["metallic", "uv1_scale", "uv1_offset", "texture_repeat", "normal_enabled", "cull_mode"]:
		var previous = changed.get(property)
		var value = {"metallic": 0.5, "uv1_scale": Vector3(0.5, 1, 1), "uv1_offset": Vector3(0.2, 0, 0), "texture_repeat": false, "normal_enabled": true, "cull_mode": BaseMaterial3D.CULL_DISABLED}[property]
		changed.set(property, value)
		check(Support.sharing_key(changed) != Support.sharing_key(objects[0].get_active_material(0)), "sharing considers " + property)
		changed.set(property, previous)
	changed.uv1_scale = Vector3(0.5, 1, 1)
	var probe := Coordinator.new()
	probe.begin(Discovery.new().discover([source], Discovery.Scope.SELECTED_HIERARCHY), null)
	check(probe.layer_session.paint_targets.size() == 3, "different UV placement creates its own target")
	probe.clear()
	changed.uv1_scale = Vector3.ONE
	changed.normal_enabled = true
	probe.begin(Discovery.new().discover([source], Discovery.Scope.SELECTED_HIERARCHY), null)
	check(probe.layer_session.paint_targets.size() == 3, "unsupported neighbor is isolated rather than blocking compatible surfaces")
	var compatible := probe.get_binding_for_source_node(objects[0])
	check(Support.inspect_members(probe.target_members[compatible.target_id]).ok, "supported partition remains material-paintable")
	probe.clear()
	changed.normal_enabled = false
	var dock = InputDock.new()
	root.add_child(dock)
	await process_frame
	dock._begin_3d_layer_session(Discovery.new().discover([source], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	dock._on_view_mode_selected(1)
	await process_frame
	var coordinator = dock._texture_3d_layer_coordinator
	check(dock._layer_session.paint_targets.size() == 2, "one albedo becomes two compatible material targets")
	var entries: Array = coordinator.get_preview_entries()
	var a: Dictionary
	var b: Dictionary
	var c: Dictionary
	for entry in entries:
		if entry.session.source_node == objects[0]: a = entry
		elif entry.session.source_node == objects[1]: b = entry
		else: c = entry
	check(a.target_id == c.target_id and a.target_id != b.target_id, "matching bindings share while different roughness separates")
	check(dock._layer_session._validate_ownership(), "partitioned hierarchy ownership is valid")
	check(not dock._layer_session.is_layered_dirty(), "fresh import starts clean")
	for entry in [a, b]:
		check(entry.session.save_image(atlas.get_image(), null).status == "error", "partition cannot overwrite its original albedo")
		check(entry.session.write_image_as(atlas.get_image(), original_path).status == "error", "Save As cannot overwrite the shared original either")
	var initial_state = dock._layer_session.get_script().new()
	initial_state.restore_state(dock._layer_session.capture_state())
	var initial_restore := Coordinator.new()
	check(initial_restore.restore_session(initial_state, null, source).status == "ok", "separate stacks reattach to a single original PNG before export")
	initial_restore.clear()
	dock._material_panel._choose(1)
	dock._set_material_mode(true)
	dock._canvas.brush_size = 1
	dock._canvas.brush_touch_pixels = true
	dock._canvas.pixel_perfect = true
	dock._canvas.active_tool = Canvas.ToolMode.BRUSH
	dock._history.clear()
	var uv := Vector2(0.125, 0.125)
	check(dock._on_3d_paint_uv_started(hit(dock, a, uv)), "material stroke starts on previously incompatible atlas")
	dock._on_3d_paint_uv_dragged(hit(dock, b, uv))
	dock._on_3d_paint_uv_finished()
	check(dock._history._undo_stack.size() == 1, "stroke across partitions has one undo entry")
	check(channel(dock, a.target_id, &"metallic", uv).r > 0.99 and channel(dock, b.target_id, &"metallic", uv).r > 0.99, "each partition receives material coverage")
	check(absf(channel(dock, a.target_id, &"roughness", Vector2(0.4, 0.4)).r - 0.2) < 0.01, "first partition retains original roughness")
	check(absf(channel(dock, b.target_id, &"roughness", Vector2(0.4, 0.4)).r - 0.8) < 0.01, "second partition retains different original roughness")
	dock._undo()
	check(dock._layer_session.paint_targets.size() == 2 and not dock._layer_session.get_target(a.target_id).binding.get("material_surface", false), "undo removes paint but retains safe sharing boundaries")
	dock._redo()
	check(channel(dock, b.target_id, &"metallic", uv).r > 0.99, "redo retains partitioned routing")
	var target = dock._layer_session.get_target(a.target_id)
	var output := fixture + "/painted.tres"
	var pending := Export.write_textures(target, output, coordinator.target_members[a.target_id])
	check(pending.status == "ok", "partition exports independently")
	var textures := {}
	for name in Export.CHANNELS: textures[name] = ImageTexture.create_from_image(pending.images[name])
	var result := Export.finish(target, coordinator.target_members[a.target_id], pending, textures)
	check(result.status == "ok", "partition assigns material")
	check(objects[0].get_active_material(0) == objects[2].get_active_material(0) and objects[1].get_surface_override_material(0) == null, "assignment affects matching bindings only")
	var document := output.get_base_dir() + "/artwork.gddraw"
	check(Document.save_session(dock._layer_session, document).ok, "partitioned artwork saves")
	var reopened = dock._layer_session.get_script().new()
	check(Document.load_into_session(document, reopened).ok, "partitioned artwork reloads")
	var restored := Coordinator.new()
	check(restored.restore_session(reopened, null, source).status == "ok", "partitioned bindings reattach after one group is exported")
	check(reopened.paint_targets.size() == 2, "reopening does not merge independent stacks")
	restored.clear()
	# Simulate an older Color document that has a single stack for the atlas.
	objects[0].set_surface_override_material(0, null)
	objects[2].set_surface_override_material(0, null)
	objects[1].get_active_material(0).roughness = 0.2
	var legacy := Coordinator.new()
	legacy.begin(Discovery.new().discover([source], Discovery.Scope.SELECTED_HIERARCHY), null)
	check(legacy.layer_session.paint_targets.size() == 1, "legacy fixture starts with one shared stack")
	var legacy_target = legacy.layer_session.get_active_target()
	var artwork := atlas.get_image().duplicate()
	artwork.set_pixel(4, 4, Color.RED)
	legacy_target.set_selected_layer_image(artwork)
	var legacy_id: String = legacy_target.selected_layer_id
	var saved = legacy.layer_session
	legacy.clear()
	objects[1].get_active_material(0).roughness = 0.8
	check(restored.restore_session(saved, null, source).status == "ok", "older shared document migrates when reopened")
	check(saved.paint_targets.size() == 2 and saved._validate_ownership(), "migration builds two valid stacks")
	for copy in saved.paint_targets:
		check(copy.selected_layer_id == legacy_id and copy.composite().get_pixel(4, 4) == Color.RED, "migration preserves artwork and selected layer")
	var first_target = saved.paint_targets[0]
	var edited: Image = first_target.get_selected_layer_image()
	edited.set_pixel(4, 4, Color.BLUE)
	first_target.set_selected_layer_image(edited)
	check(saved.paint_targets[1].composite().get_pixel(4, 4) == Color.RED, "migrated pixels are independently owned")
	var color_path := fixture + "/color_copy.png"
	var color_image: Image = first_target.composite()
	check(restored.get_texture_session(first_target.target_id).write_image_as(color_image, color_path).status == "ok", "partition Color Save As writes a fresh PNG")
	var color_texture := ImageTexture.create_from_image(color_image)
	color_texture.set_meta("gddraw_source_path", color_path)
	check(restored.assign_partition_texture(first_target.target_id, color_image, color_path, color_texture, null).status == "ok", "Color Save As reassigns the partition")
	check(objects[0].get_active_material(0).albedo_texture == color_texture and objects[2].get_active_material(0).albedo_texture == color_texture, "Color Save As updates every matching binding")
	check(objects[1].get_active_material(0).albedo_texture == atlas and atlas.get_image().get_pixel(4, 4) == Color.BLACK, "Color Save As leaves other partitions and source pixels untouched")
	objects[0].set_surface_override_material(0, null)
	check(restored.get_dirty_target_ids().has(first_target.target_id), "undoing a Color assignment makes its partition dirty")
	restored.clear()
	dock.free()
	source.free()
	await process_frame
