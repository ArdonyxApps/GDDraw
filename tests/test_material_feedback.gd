extends SceneTree
const Warning := preload("res://addons/GDDraw/gddraw_displacement_warning.gd")
const MaterialPanel := preload("res://addons/GDDraw/gddraw_material_panel.gd")
const Target := preload("res://addons/GDDraw/gddraw_paint_target.gd")
const Layer := preload("res://addons/GDDraw/gddraw_layer_node.gd")
const Payload := preload("res://addons/GDDraw/gddraw_material_layer.gd")
const Source := preload("res://addons/GDDraw/gddraw_material_source.gd")
const Warmup := preload("res://addons/GDDraw/gddraw_material_paint_warmup.gd")
const Dock := preload("res://addons/GDDraw/gddraw_dock.gd")
const Session := preload("res://addons/GDDraw/gddraw_layer_session.gd")
const Coordinator := preload("res://addons/GDDraw/gddraw_3d_layer_coordinator.gd")
var assertions := 0
var failures := 0

func _initialize() -> void:
	root.size = Vector2i(900, 700)
	root.gui_embed_subwindows = true
	_run.call_deferred()

func check(value: bool, message: String) -> void:
	assertions += 1
	if not value:
		failures += 1
		push_error(message)

func settings(preserve := true) -> Dictionary:
	return {"enabled": true, "amount": 0.08, "midlevel": 1.0, "preserve_edges": preserve, "center_displacement": true, "edge_width": 0.03}

func source(value: Dictionary):
	var height := Image.create_empty(2, 2, false, Image.FORMAT_RF)
	height.fill(Color(0.5, 0, 0))
	return Source.create(Color.WHITE, 1.0, 0.0, {&"heightmap": height}, 1.0, value)

func _run() -> void:
	conflicts()
	warmup_feedback()
	dock_context()
	await feedback()
	print("Material feedback: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)

func conflicts() -> void:
	var custom := ShaderMaterial.new()
	custom.shader = Shader.new()
	custom.shader.code = "shader_type spatial;"
	check(Warning.material_settings(custom).is_empty(), "unrelated shaders are ignored without reading missing metadata")
	var target := Target.new()
	target.initialize(Vector2i(2, 2))
	var protected = source(settings())
	var unprotected = source(settings(false))
	var choice := {"name": "Rough stone", "source": unprotected}
	check(Warning.message(target, choice).contains("Preserve edges is off"), "an unprotected first material still explains its seam risk")
	target.binding["material_displacement"] = settings()
	var before := target.binding.duplicate(true)
	var warning := Warning.message(target, choice)
	check(warning.contains("Rough stone") and warning.contains("Preserve edges is off (target: on)"), "warn before the first conflicting stroke with exact settings")
	check(target.binding == before and unprotected.get_displacement() == settings(false), "advice never changes target or source settings")
	choice.source = protected
	check(Warning.message(target, choice).is_empty(), "matching settings clear the warning")
	var nested := Layer.new()
	nested.kind = Layer.Kind.GROUP
	var child := Layer.new()
	child.kind = Layer.Kind.MATERIAL
	child.name = "Older material"
	child.material_payload = Payload.create_uniform(unprotected, Vector2i(2, 2), 255)
	nested.children.append(child)
	target.nodes.append(nested)
	check(Warning.message(target, choice).contains("Older material"), "nested visible material conflicts are included")
	nested.visible = false
	check(Warning.message(target, choice).is_empty(), "hidden groups do not warn")
	nested.visible = true
	nested.opacity = 0
	check(Warning.message(target, choice).is_empty(), "zero opacity groups do not warn")
	var mesh := BoxMesh.new()
	check(Warning.message(target, choice, [mesh]).contains("prepared geometry"), "unprepared geometry has actionable advice")
	mesh.set_meta(Warning.Edges.META, Warning.Edges.VERSION)
	check(Warning.message(target, choice, [mesh]).is_empty(), "prepared geometry clears preparation advice")
	var different := settings()
	different.amount = 0.12
	check(Warning.differences(settings(), different)[0].contains("Amount"), "amount differences are explained")
	different = settings()
	different.midlevel = 0.2
	check(Warning.differences(settings(), different).is_empty(), "automatic centering ignores unused manual midlevels")
	check(Warning.message(target, choice, [], {}, [{"name": "Adjacent surface", "settings": settings(false)}]).contains("Adjacent surface"), "other material slots on the same mesh can warn")
	target.binding["material_displacement"] = {}
	check(Warning.message(target, choice).contains("Use displacement"), "explicit target opt out is not replaced by brush defaults")

func warmup_feedback() -> void:
	var warmup := Warmup.new()
	warmup.surface_key = "surface"
	warmup._brush_job = true
	warmup._active_generation = warmup._generation
	warmup._active_choice_generation = warmup._choice_generation
	warmup._job = Warmup.Job.new()
	warmup._job.report("Allocating coverage", 0.5)
	var state := warmup.activity()
	check(state.busy and state.message.begins_with("Preparing material brush") and state.progress == 0.5, "brush worker reports a caption and real phase progress")
	warmup.cancel()
	check(not warmup.activity().busy, "cancelling work stops its activity")
	warmup.reject_surface("failed", "Surface preparation failed")
	check(not warmup.activity().busy and warmup.activity().message == "Surface preparation failed", "failed work is a message, not endless progress")
	warmup.free()

func dock_context() -> void:
	# Exercise the dock's real context adapter without starting unrelated workers.
	var dock := Dock.new()
	dock._material_panel = MaterialPanel.new()
	dock.add_child(dock._material_panel)
	dock._layer_session = Session.new()
	dock._layer_session.initialize_2d(Vector2i(2, 2))
	dock._layer_session.session_kind = "3d"
	var target = dock._layer_session.get_active_target()
	target.binding["material_displacement"] = settings()
	dock._material_panel.chosen = {"name": "Stone", "source": source(settings(false))}
	dock._sync_displacement_notice()
	check(dock._material_panel.status_info.visible, "dock detects the selected brush conflict before painting")
	dock._material_panel.chosen.source = source(settings())
	var node := MeshInstance3D.new()
	var mesh := ArrayMesh.new()
	var box := BoxMesh.new()
	for i in range(2): mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, box.surface_get_arrays(0))
	mesh.set_meta(Warning.Edges.META, Warning.Edges.VERSION)
	node.mesh = mesh
	var material := StandardMaterial3D.new()
	material.heightmap_enabled = true
	material.heightmap_texture = ImageTexture.create_from_image(source(settings()).get_image_copy(&"heightmap"))
	Warning.Export.Displacement.attach(material, settings(false))
	node.set_surface_override_material(1, Warning.Export.Displacement.output(material))
	dock._texture_3d_layer_coordinator = Coordinator.new()
	dock._texture_3d_layer_coordinator.target_members[target.target_id] = [{"session": {"source_node": node, "material": material, "material_slot": 0}}]
	dock._sync_displacement_notice()
	check(dock._material_panel.status_info.tooltip_text.contains("surface 2"), "dock checks neighboring shader material slots on this mesh")
	Warning.Export.Displacement.attach(material, settings())
	node.set_surface_override_material(1, Warning.Export.Displacement.output(material))
	dock._sync_displacement_notice()
	check(dock._material_panel._displacement_notice.is_empty(), "matching neighboring settings clear the dock warning")
	var other := Target.new()
	other.initialize(Vector2i(2, 2))
	other.binding["material_displacement"] = settings(false)
	dock._layer_session.add_target(target.owner_group_id, other)
	dock._layer_session.active_target_id = other.target_id
	dock._sync_displacement_notice()
	check(dock._material_panel.status_info.visible, "changing the active target reevaluates the warning")
	dock._layer_session.session_kind = "2d"
	dock._sync_displacement_notice()
	check(dock._material_panel._displacement_notice.is_empty(), "leaving 3D clears mesh displacement advice")
	dock.free()
	node.free()

func feedback() -> void:
	var panel := MaterialPanel.new()
	root.add_child(panel)
	panel.size = Vector2(340, 520)
	for frame in range(3): await process_frame
	var grid_rect := panel.scroll.get_rect()
	panel.library.entries = [{"name": "Stone ".repeat(40), "source": Source.create()}]
	panel._selection_loading(0)
	check(panel.description.text.begins_with("Loading material brush:"), "brush loading has a clear text label")
	check(panel.status_progress.visible and panel.status_progress.indeterminate, "unknown duration uses an animated bar")
	panel.set_displacement_notice("Preserve edges differs. Review material settings.")
	check(panel.status_info.visible and panel.status_info.tooltip_text.contains("Preserve edges"), "info remains available while loading")
	if DisplayServer.get_name() != "headless":
		panel.status_info.pressed.emit()
		check(panel.status_notice.visible, "click opens displacement advice")
	check(panel.status_notes.text.begins_with(panel.status_info.tooltip_text), "model menu contains the same complete advice as hover")
	panel.status_notice.hide()
	panel._selection_failed("Load failed", 0)
	check(not panel.status_progress.visible and panel.description.text == "Load failed", "failure stops progress and keeps its explanation")
	panel._selection_resolved(panel.library.entries[0], 0)
	panel.set_paint_preparation_message("Preparing material brush…", true, 0.4)
	check(panel.status_progress.visible and not panel.status_progress.indeterminate and is_equal_approx(panel.status_progress.value, 0.4), "known phase progress uses the worker value")
	check(panel.status_info.visible, "progress changes do not overwrite displacement advice")
	panel.set_paint_preparation_message("")
	check(not panel.status_progress.visible and not panel.description.visible, "completion clears activity")
	panel.set_displacement_notice("")
	check(panel.status_info.visible and panel._status_color == Color("#929292") and not panel.status_notice.visible, "resolved conflicts leave a neutral status dot")
	panel.set_preparation_status("Preview prepared only", "Private preview only; scene needs preparation.", true)
	panel.set_model_tools(true)
	check(not panel.status_prepare.disabled and not panel.status_subdivide.disabled and panel._status_color == Color("#929292"), "model menu offers actions without an urgent warning")
	var actions: Array[String] = []
	panel.prepare_edges_requested.connect(func(): actions.append("prepare"))
	panel.subdivide_requested.connect(func(): actions.append("subdivide"))
	panel.status_prepare.pressed.emit()
	panel.status_subdivide.pressed.emit()
	check(actions == ["prepare", "subdivide"], "model menu routes preparation and subdivision separately")
	panel.set_preparation_status("Preparation required", "Prepare this object before using protected displacement.", true)
	check(panel._status_color == Color("#efbd69"), "required preparation has an amber status dot")
	panel.set_paint_preparation_message("Loading material brush…", true, 0.4)
	check(panel._status_color == Color("#79b9dd") and panel.status_prepare.disabled and panel.status_info.tooltip_text.contains("Prepare this object"), "loading keeps text and progress while disabling geometry actions")
	panel.set_paint_preparation_message("")
	check(not panel.status_prepare.disabled and panel._status_idle.text == "Prepare edges", "geometry actions enable again after loading")
	panel.set_preparation_status("Preparation failed", "Unsupported CUSTOM0 data.", false)
	panel.set_model_tools(false, "Unsupported CUSTOM0 data.")
	check(panel._status_color == Color("#ed6767") and panel.status_prepare.disabled and panel.status_info.tooltip_text.contains("CUSTOM0"), "failed preparation explains unavailable geometry action")
	panel.set_preparation_status("Protected displacement unavailable", "GDDraw does not currently support Preserve edges for rigged meshes.", false)
	check(panel._status_color == Color("#efbd69") and panel.status_prepare.disabled and panel._status_idle.text == "Protected displacement unavailable", "rigged capability limit keeps unsupported action disabled")
	panel.set_preparation_status("", "", false)
	check(panel._status_color == Color("#929292") and panel._status_idle.text == "Ready", "ordinary painting clears rigged capability advice")
	panel.set_preparation_status("Prepared", "Object is prepared.", true)
	panel.set_model_tools(true)
	check(panel._status_color == Color("#929292") and not panel.status_prepare.disabled and not panel.status_subdivide.disabled, "prepared objects retain available model tools")
	panel.set_preparation_status("Preparation required", "Source scene is closed.", false)
	panel.set_model_tools(false, "Source scene is closed.")
	check(panel.status_prepare.disabled, "detached objects cannot invoke scene preparation")
	panel.set_preparation_status("Preview prepared only", "Private preview only.", true)
	for frame in range(3): await process_frame
	check(not panel.status_footer.is_ancestor_of(panel.status_prepare) and not panel.status_footer.is_ancestor_of(panel.status_subdivide), "geometry actions do not occupy the narrow status line")
	check(panel.scroll.get_rect() == grid_rect, "activity and advice never resize the grid")
	panel.queue_free()
	await process_frame
