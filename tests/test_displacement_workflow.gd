extends SceneTree
const Dock := preload("res://addons/GDDraw/gddraw_dock.gd")
const Coordinator := preload("res://addons/GDDraw/gddraw_3d_layer_coordinator.gd")
const Discovery := preload("res://addons/GDDraw/gddraw_3d_layer_discovery.gd")
const Edges := preload("res://addons/GDDraw/gddraw_displacement_edges.gd")
const SceneEdges := preload("res://addons/GDDraw/gddraw_displacement_edge_scene.gd")
const Adapter := preload("res://addons/GDDraw/gddraw_material_displacement.gd")
const PrepareDialog := preload("res://addons/GDDraw/gddraw_displacement_prepare_dialog.gd")
const Subdivision := preload("res://addons/GDDraw/gddraw_displacement_subdivision.gd")
var assertions := 0
var failures := 0

class TestDock extends Dock:
	func _process(_delta): pass

class History extends RefCounted:
	var history := UndoRedo.new()
	func create_action(label): history.create_action(label)
	func add_do_property(object, property, value): history.add_do_property(object, property, value)
	func add_undo_property(object, property, value): history.add_undo_property(object, property, value)
	func add_do_method(object, method, a, b = null): history.add_do_method(Callable(object, method).bind(a, b) if b != null else Callable(object, method).bind(a))
	func add_undo_method(object, method, a, b = null): history.add_undo_method(Callable(object, method).bind(a, b) if b != null else Callable(object, method).bind(a))
	func add_do_reference(object): history.add_do_reference(object)
	func commit_action(): history.commit_action()

func _initialize(): _run.call_deferred()
func check(value: bool, message: String):
	assertions += 1
	if not value:
		failures += 1
		push_error(message)

func pixels(color: Color) -> Image:
	var image := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
	image.fill(color)
	return image

func material() -> StandardMaterial3D:
	var result := StandardMaterial3D.new()
	result.albedo_texture = ImageTexture.create_from_image(pixels(Color.WHITE))
	result.heightmap_enabled = true
	result.heightmap_texture = ImageTexture.create_from_image(pixels(Color.GRAY))
	Adapter.attach(result, {"enabled": true, "amount": 0.1, "midlevel": 1.0, "preserve_edges": true, "edge_width": 0.03})
	return result

func open_source(dock, source):
	var coordinator := Coordinator.new()
	var result := coordinator.begin(Discovery.new().discover([source], Discovery.Scope.SELECTED_SURFACE), null)
	check(result.status == "ok", "source opens for layered painting")
	dock._texture_3d_layer_coordinator = coordinator
	dock._layer_session = coordinator.layer_session
	dock._texture_3d_session = coordinator.get_active_texture_session()
	dock._canvas_mode_3d = true
	dock._sync_canvas_to_active_layer()
	dock._sync_3d_paint_view()
	dock._sync_displacement_preparation_status()
	check(dock._preview_orientation_controls.offset_top == 8.0, "preparation status leaves preview space free")
	return coordinator

func _run():
	root.size = Vector2i(1100, 800)
	root.gui_embed_subwindows = true
	var scene := Node3D.new()
	scene.name = "PreparationScene"
	root.add_child(scene)
	var source := MeshInstance3D.new()
	source.name = "ActiveObject"
	source.mesh = BoxMesh.new()
	source.material_override = material()
	scene.add_child(source)
	source.owner = scene
	var unrelated := MeshInstance3D.new()
	unrelated.name = "UnrelatedSelection"
	unrelated.mesh = source.mesh
	scene.add_child(unrelated)
	unrelated.owner = scene
	var dock := TestDock.new()
	root.add_child(dock)
	var coordinator = open_source(dock, source)
	var target = coordinator.layer_session.get_active_target()
	target.add_paint_layer("Unsaved artwork", pixels(Color.RED))
	dock._sync_canvas_to_active_layer()
	var artwork: PackedByteArray = target.composite().get_data()
	var camera: Dictionary = dock._capture_3d_camera_state()
	check(dock._material_panel.preparation_state == "Preview prepared only", "badge distinguishes private preview preparation")
	check(not Edges.prepared(source.mesh), "preview preparation does not modify the scene")
	var controller = dock._paint_3d_mesh.get_node("DisplacementPreview")
	controller.preparation_error = "Unsupported CUSTOM0 data."
	dock._sync_displacement_preparation_status()
	check(dock._material_panel.preparation_state == "Preparation failed" and dock._material_panel.status_info.tooltip_text.contains("CUSTOM0"), "failure badge explains the actual preparation failure")
	controller.preparation_error = ""
	dock._sync_displacement_preparation_status()
	var captured: Dictionary = dock._capture_current_displacement_object(scene)
	check(captured.ok and captured.changes.size() == 1 and captured.changes[0].node == source, "preparation targets the GDDraw object only")
	var dialog := PrepareDialog.new()
	root.add_child(dialog)
	dialog.configure(captured)
	check(dialog.get_child(dialog.get_child_count() - 1).get_child(0).text.contains("ActiveObject"), "preparation dialog names its object")
	check(dialog.density.get_selected_id() == 0, "Prepare defaults to keeping current geometry")
	dialog.queue_free()
	var subdivision_dialog := PrepareDialog.new()
	root.add_child(subdivision_dialog)
	subdivision_dialog.configure(captured, true)
	check(subdivision_dialog.density.get_selected_id() == 16 and subdivision_dialog.get_ok_button().disabled, "Subdivide selects low density and waits for the estimate before confirmation")
	subdivision_dialog.queue_free()
	var foreign_scene := Node3D.new()
	check(not dock._capture_current_displacement_object(foreign_scene).ok, "wrong source scene refuses preparation without a selection fallback")
	foreign_scene.free()
	var original: Mesh = source.mesh
	var history := History.new()
	SceneEdges.apply(SceneEdges.finish(captured), history, dock._on_displacement_source_prepared)
	await process_frame
	await process_frame
	check(Edges.prepared(source.mesh) and unrelated.mesh == original, "only the current scene object is prepared")
	check(dock._texture_3d_session.mesh_snapshot == source.mesh and Edges.prepared(dock._paint_3d_mesh.mesh), "session and displayed geometry refresh after preparation")
	check(dock._material_panel.preparation_state == "Prepared", "badge reports actual prepared mesh")
	check(target.composite().get_data() == artwork and target.get_paint_layer_count() == 2, "preparation retains unsaved artwork and layers")
	check(dock._capture_3d_camera_state() == camera, "preparation preserves camera framing")
	history.history.undo()
	await process_frame
	await process_frame
	check(source.mesh == original and dock._texture_3d_session.mesh_snapshot == original and dock._material_panel.preparation_state == "Preview prepared only", "undo refreshes session geometry and status")
	history.history.redo()
	await process_frame
	await process_frame
	check(dock._material_panel.preparation_state == "Prepared", "redo refreshes prepared status")
	history.history.clear_history()
	history.history.free()
	var old_uv_count: int = dock._texture_3d_session.uv_vertices.size()
	captured = dock._capture_current_displacement_object(scene)
	var subdivision := Subdivision.compute(Subdivision.snapshot(source.mesh), 8)
	history = History.new()
	SceneEdges.apply(SceneEdges.finish(captured, [subdivision]), history, dock._on_displacement_source_prepared)
	await process_frame
	await process_frame
	check(dock._texture_3d_session.uv_vertices.size() > old_uv_count and dock._texture_3d_session.mesh_snapshot == source.mesh, "subdivision refreshes painting geometry and UVs")
	check(target.composite().get_data() == artwork, "subdivision retains painted pixels")
	history.history.undo()
	await process_frame
	await process_frame
	check(dock._texture_3d_session.uv_vertices.size() == old_uv_count, "subdivision undo restores painting geometry")
	history.history.clear_history()
	history.history.free()
	# CSG conversion must move the existing painting session to the static copy.
	var csg := CSGBox3D.new()
	csg.name = "PaintedCSG"
	csg.material = material()
	scene.add_child(csg)
	csg.owner = scene
	await process_frame
	await physics_frame
	coordinator = open_source(dock, csg)
	target = coordinator.layer_session.get_active_target()
	target.add_paint_layer("CSG artwork", pixels(Color.BLUE))
	dock._sync_canvas_to_active_layer()
	artwork = target.composite().get_data()
	var plan := SceneEdges.finish(dock._capture_current_displacement_object(scene))
	history = History.new()
	var prepared := SceneEdges.apply(plan, history, dock._on_displacement_source_prepared)
	await process_frame
	await process_frame
	check(dock._texture_3d_session.source_node == prepared[0] and not csg.visible, "CSG painting session follows the prepared copy")
	check(target.composite().get_data() == artwork and target.get_paint_layer_count() == 2, "CSG conversion retains painted layers")
	check(target.binding.source_relative_path == str(scene.get_path_to(prepared[0])) and target.binding.material_slot == -1, "saved artwork binding follows the static copy")
	check(dock._material_panel.preparation_state == "Prepared", "converted CSG preview reports prepared")
	var restored := Coordinator.new()
	var saved_session := Coordinator.LayerSession.new()
	check(saved_session.restore_state(coordinator.layer_session.capture_state()), "prepared artwork snapshot remains valid")
	check(restored.restore_session(saved_session, null, scene).status == "ok", "prepared CSG artwork reattaches to the static scene copy")
	restored.clear()
	history.history.undo()
	await process_frame
	await process_frame
	check(dock._texture_3d_session.source_node == csg and csg.visible and target.binding.material_slot == 0, "undo rebinds artwork to editable CSG")
	history.history.redo()
	await process_frame
	await process_frame
	check(dock._texture_3d_session.source_node == prepared[0] and target.composite().get_data() == artwork, "redo returns to prepared copy without losing artwork")
	history.history.clear_history()
	history.history.free()
	dock.queue_free()
	scene.queue_free()
	await process_frame
	print("Displacement workflow: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)
