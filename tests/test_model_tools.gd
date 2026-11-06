extends "res://tests/test_displacement_workflow.gd"
const Drop := preload("res://addons/GDDraw/gddraw_model_drop.gd")
const TextureSession := preload("res://addons/GDDraw/gddraw_3d_texture_session.gd")
const MaterialPanel := preload("res://addons/GDDraw/gddraw_material_panel.gd")

class OldPreferences extends RefCounted:
	func get_project_metadata(_section, key, fallback): return false if key == "material_displacement_previews" else fallback
	func set_project_metadata(_section, _key, _value): pass

func _run() -> void:
	root.size = Vector2i(1120, 820)
	root.gui_embed_subwindows = true
	await empty_material()
	await model_files()
	await viewport_tools()
	print("Model tools: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)

func empty_material() -> void:
	var mesh := ArrayMesh.new()
	var arrays := BoxMesh.new().surface_get_arrays(0)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var existing := StandardMaterial3D.new()
	existing.albedo_texture = ImageTexture.create_from_image(pixels(Color.RED))
	mesh.surface_set_material(1, existing)
	var first := MeshInstance3D.new()
	first.mesh = mesh
	root.add_child(first)
	var other := MeshInstance3D.new()
	other.mesh = mesh
	root.add_child(other)
	var probe := TextureSession.new()
	var pending := probe.begin_from_mesh(first, null, false, "res://blank_mesh", Vector2i(16, 16), 0)
	check(pending.status == "needs_create" and pending.missing_material and first.get_active_material(0) == null, "empty mesh offers existing material/PNG creation workflow without changing inspection")
	var discovery := Discovery.new().discover([first], Discovery.Scope.SELECTED_HIERARCHY)
	check(discovery.status == "ok" and discovery.targets.size() == 2 and discovery.targets[0].missing_material, "empty mesh slots participate in hierarchy discovery")
	var opened := probe.begin_from_mesh(first, null, true, "res://blank_mesh/run_%d" % Time.get_ticks_usec(), Vector2i(16, 16), 0)
	check(opened.status == "ok" and probe.has_active_session(), "creation opens a paintable session")
	check(first.get_surface_override_material(0) is StandardMaterial3D and first.get_surface_override_material(0).resource_local_to_scene, "new material is a local per-surface override")
	check(mesh.surface_get_material(0) == null and other.get_active_material(0) == null and first.get_active_material(1) == existing, "material creation leaves shared mesh, other instances, and other slots intact")
	check(FileAccess.file_exists(probe.texture_path), "new surface receives a saved albedo PNG")
	for frame in 2: await process_frame
	probe.clear()
	# Avoid dummy-renderer material queries on the remaining empty instance
	# while its shared mesh/override fixture is being released.
	other.material_override = StandardMaterial3D.new()
	first.free()
	other.free()
	await process_frame

func model_files() -> void:
	var model := Node3D.new()
	model.name = "DroppedModel"
	var mesh := MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	model.add_child(mesh)
	mesh.owner = model
	var packed := PackedScene.new()
	packed.pack(model)
	var path := "res://drop_model_%d.tscn" % Time.get_ticks_usec()
	ResourceSaver.save(packed, path)
	var result := Drop.load_model({"type": "files", "files": PackedStringArray([path])})
	check(result.ok and result.node.get_child(0) is MeshInstance3D, "project scene file drops resolve hierarchy without a selected instance")
	var scene := Node3D.new()
	root.add_child(scene)
	var history := History.new()
	Drop.attach(result.node, scene, history)
	check(result.node.owner == scene and scene.get_child_count() == 1, "drop inserts a scene-owned model")
	history.history.undo()
	check(scene.get_child_count() == 0, "adding a dropped model is undoable")
	history.history.redo()
	check(result.node.get_parent() == scene and result.node.owner == scene, "redo restores ownership and model hierarchy")
	var gltf := GLTFDocument.new()
	var state := GLTFState.new()
	check(gltf.append_from_scene(model, state) == OK and gltf.write_to_filesystem(state, ProjectSettings.globalize_path("user://drop_model.glb")) == OK, "external GLB fixture saves")
	var external := Drop.load_model("user://drop_model.glb")
	check(external.ok, "external GLB loads through built-in reader")
	if external.ok:
		Drop.attach(external.node, scene)
		check(external.node.get_child(0).owner == scene, "external hierarchy descendants serialize in the destination scene")
		check(Discovery.new().discover([external.node], Discovery.Scope.SELECTED_HIERARCHY).status == "ok", "external GLB retains paintable UVs")
	var fbx_file := FileAccess.open("user://drop_model.fbx", FileAccess.WRITE)
	fbx_file.store_string(fbx_fixture())
	fbx_file.close()
	var fbx := Drop.load_model("user://drop_model.fbx")
	check(fbx.ok, "external FBX loads without Blender or a preexisting scene instance")
	if fbx.ok:
		Drop.attach(fbx.node, scene)
		check(Discovery.new().discover([fbx.node], Discovery.Scope.SELECTED_HIERARCHY).status == "ok", "FBX hierarchy retains usable triangle UVs")
	var invalid := Drop.load_model("user://model.obj")
	check(not invalid.ok and invalid.message.contains("FileSystem"), "external formats needing editor import explain how to load them")
	var host := Dock.MeshDropHost.new()
	check(host._might_contain_mesh(PackedStringArray([path])), "3D host accepts native file-array payload")
	host.free()
	var receiver := Dock.MeshDropViewport.new()
	check(receiver._can_drop_data(Vector2.ZERO, {"type": "files", "files": [path]}), "3D viewport accepts FileSystem scene drops")
	receiver.free()
	var saved := PackedScene.new()
	check(saved.pack(scene) == OK, "dropped project and runtime models can be packed together")
	var reopened := saved.instantiate()
	check(Discovery.new().discover([reopened], Discovery.Scope.SELECTED_HIERARCHY).targets.size() >= 3, "scene round trip retains dropped models and their geometry")
	reopened.free()
	history.history.clear_history()
	history.history.free()
	scene.free()
	model.free()
	await process_frame

func viewport_tools() -> void:
	var scene := Node3D.new()
	root.add_child(scene)
	var source := MeshInstance3D.new()
	source.name = "Model tools sample"
	source.mesh = BoxMesh.new()
	source.material_override = material()
	scene.add_child(source)
	source.owner = scene
	var dock := TestDock.new()
	root.add_child(dock)
	dock.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	open_source(dock, source)
	dock._select_canvas_mode(Dock.CANVAS_MODE_3D)
	dock._panel_host.activate_panel("materials")
	var panel = dock._material_panel
	var deadline := Time.get_ticks_msec() + 10000
	while panel.status_progress.visible and Time.get_ticks_msec() < deadline:
		await process_frame
		dock._sync_material_loading_feedback()
	check(panel.status_prepare.get_parent() == panel.model_actions and not panel.status_footer.is_ancestor_of(panel.status_subdivide), "object actions live in model menu instead of status line")
	check(not panel.status_prepare.disabled and not panel.status_subdivide.disabled, "static model tools are available independently of warnings")
	var controller = dock._paint_3d_mesh.get_node("DisplacementPreview")
	controller.preparation_error = "Unsupported CUSTOM0 data."
	dock._sync_displacement_notice()
	check(panel.status_prepare.disabled and panel.status_prepare.tooltip_text.contains("CUSTOM0"), "known preparation failure disables geometry actions with its actual reason")
	controller.preparation_error = ""
	dock._sync_displacement_notice()
	check(dock._preview_model_tools != null, "3D viewport has dedicated model tools control")
	panel.set_preparation_status("Prepared", "Edges already prepared.", true)
	check(not panel.status_prepare.disabled and not panel.status_subdivide.disabled and not panel.has_object_warning(), "prepared model keeps tools available without warning dot")
	panel.set_preparation_status("Preparation required", "Prepare this object for Preserve edges.", true)
	check(panel.has_object_warning(), "actionable edge warning enables icon indicator")
	dock._preview_model_tools.pressed.emit()
	check(panel.status_notice.visible, "viewport tools icon opens shared model menu")
	panel.status_notice.hide()
	panel.status_info.pressed.emit()
	check(panel.status_notice.visible, "status dot opens the same model menu")
	check(panel.status_notice.size.y < root.size.y and panel.displacement_action.get_global_rect().end.y < panel.status_notice.size.y, "model menu actions fit above scrollable notes")
	panel.status_notice.hide()
	source.skin = Skin.new()
	dock._sync_3d_paint_view()
	dock._sync_displacement_notice()
	check(panel.status_prepare.disabled and panel.status_subdivide.disabled and panel.status_prepare.visible, "rigged model retains visible disabled geometry actions")
	check(not panel.displacement_action.disabled and panel.has_object_warning(), "rigged model offers displacement workaround and warning")
	check(panel.reset_adjustments.text == "Reset Material", "quick reset uses requested label")
	var preferences := OldPreferences.new()
	var standalone := MaterialPanel.new()
	preload("res://tests/material_fixtures.gd").use_library(standalone)
	root.add_child(standalone)
	standalone.configure(preferences)
	check(standalone.displacement_previews and standalone.grid.displacement_enabled, "retired false preference cannot hide authored material displacement")
	standalone.settings_button.button_pressed = true
	standalone._selection_resolved(standalone.Library.resolve(material()), -1)
	check(standalone.selected_preview.displacement_enabled and standalone.selected_preview.sphere.material_override is ShaderMaterial, "quick material preview renders authored displacement geometry")
	standalone.settings_button.button_pressed = false
	standalone.size = Vector2(580, 500)
	standalone.grid.set_filter("")
	standalone.grid.size.x = 580
	standalone.grid._layout()
	check(standalone.grid.content_left > 0, "material tile block centers in unused panel width")
	var grid = standalone.grid
	var chosen: Array[int] = []
	grid.selected.connect(func(index): chosen.append(index))
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = Vector2(grid.content_left + 8, 8)
	grid._gui_input(event)
	check(chosen == [0], "centered material tiles retain correct hit positions")
	event.position.x = grid.content_left - 1
	grid._gui_input(event)
	check(chosen == [0], "centered margin does not select a material")
	standalone.selection.cancel()
	standalone.grid.set_entries([])
	standalone.queue_free()
	if DisplayServer.get_name() != "headless":
		panel.open_model_tools()
		for frame in 10: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://model-tools-menu.png")
	dock._clear_3d_texture_session_state(false)
	dock.queue_free()
	scene.queue_free()
	await process_frame
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		await process_frame

func fbx_fixture() -> String:
	return '''; FBX 7.4.0 project file
FBXHeaderExtension: {
 FBXHeaderVersion: 1003
 FBXVersion: 7400
}
Objects: {
 Geometry: 1, "Geometry::Triangle", "Mesh" {
  Vertices: *9 { a: 0,0,0,100,0,0,0,100,0 }
  PolygonVertexIndex: *3 { a: 0,1,-3 }
  LayerElementNormal: 0 {
   Version: 101
   Name: ""
   MappingInformationType: "ByPolygonVertex"
   ReferenceInformationType: "Direct"
   Normals: *9 { a: 0,0,1,0,0,1,0,0,1 }
  }
  LayerElementUV: 0 {
   Version: 101
   Name: "UVMap"
   MappingInformationType: "ByPolygonVertex"
   ReferenceInformationType: "IndexToDirect"
   UV: *6 { a: 0,0,1,0,0,1 }
   UVIndex: *3 { a: 0,1,2 }
  }
  Layer: 0 {
   Version: 100
   LayerElement: { Type: "LayerElementNormal"
    TypedIndex: 0 }
   LayerElement: { Type: "LayerElementUV"
    TypedIndex: 0 }
  }
 }
 Model: 2, "Model::Triangle", "Mesh" {
  Version: 232
  Properties70: {
   P: "Lcl Scaling", "Lcl Scaling", "", "A",1,1,1
  }
  Shading: T
  Culling: "CullingOff"
 }
}
Connections: {
 C: "OO",1,2
 C: "OO",2,0
}
'''
