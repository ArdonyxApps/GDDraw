extends "res://tests/test_displacement_workflow.gd"
const Warning := preload("res://addons/GDDraw/gddraw_displacement_warning.gd")
const Library := preload("res://addons/GDDraw/gddraw_material_library.gd")

func _run():
	root.size = Vector2i(1100, 800)
	root.gui_embed_subwindows = true
	var scene := Node3D.new()
	scene.name = "PreflightScene"
	root.add_child(scene)
	var rig := MeshInstance3D.new()
	rig.name = "UntouchedRig"
	rig.mesh = BoxMesh.new()
	rig.skin = Skin.new()
	var plain := StandardMaterial3D.new()
	plain.albedo_texture = ImageTexture.create_from_image(pixels(Color.WHITE))
	rig.material_override = plain
	scene.add_child(rig)
	rig.owner = scene
	var dock := TestDock.new()
	root.add_child(dock)
	var coordinator = open_source(dock, rig)
	var target = coordinator.layer_session.get_active_target()
	var binding: Dictionary = target.binding.duplicate(true)
	var layers: int = target.nodes.size()
	check(dock._material_panel.preparation_state.is_empty() and dock._material_panel.displacement_action.disabled, "untouched rig with ordinary material has no warning")
	var authored := material()
	var settings := Adapter.settings(authored)
	var path := "res://preflight_%d.res" % Time.get_ticks_usec()
	check(ResourceSaver.save(authored, path) == OK, "save selected material fixture")
	var panel = dock._material_panel
	panel.library.entries.assign([{"name": "Protected stone", "path": path}])
	panel.grid.set_entries(panel.library.entries)
	panel.selection.can_read_details = func(): return false
	panel._choose(0)
	var deadline := Time.get_ticks_msec() + 10000
	while panel.selection_loading and Time.get_ticks_msec() < deadline: await process_frame
	check(not panel.chosen.is_empty() and panel.chosen.source.is_loading(), "selecting material publishes albedo before detail maps")
	check(panel.chosen.source.get_displacement().is_empty() and Warning.selected_settings(panel.chosen) == settings, "authored metadata provides advice without enabling incomplete displacement")
	check(panel.preparation_state == "Protected displacement unavailable" and panel.status_info.tooltip_text.contains("Protected stone") and panel.displacement_action.visible, "selecting a protected material warns on the rig before the first stroke")
	panel.set_paint_preparation_message("Ready to paint · loading material detail…", true)
	check(panel._status_color == Color("#efbd69") and panel.status_progress.visible, "known incompatibility stays amber while loading text and progress continue")
	check(target.binding == binding and target.nodes.size() == layers and rig.material_override == plain, "preflight does not alter artwork or scene material")
	var pending: Dictionary = panel.chosen.duplicate()
	panel.chosen = {"name": "Plain", "source": Library.Source.create()}
	panel.material_chosen.emit()
	check(panel.preparation_state.is_empty() and panel.displacement_action.disabled, "switching to a plain material clears the prospective warning")
	panel.chosen = pending
	panel.material_chosen.emit()
	dock._set_3d_preview_displacement(false)
	var view_toggle: int = dock._view_menu.get_item_index(Dock.MenuCommand.VIEW_DISPLACEMENT)
	check(view_toggle >= 0 and not dock._view_menu.is_item_checked(view_toggle), "View menu reflects preview-only displacement visibility")
	dock._on_menu_command(Dock.MenuCommand.VIEW_DISPLACEMENT)
	check(dock._preview_3d_displacement and dock._view_menu.is_item_checked(view_toggle) and not target.binding.has("material_displacement_disabled"), "View command changes visibility without creating a saved surface override")
	dock._set_3d_preview_displacement(false)
	dock._sync_displacement_notice()
	check(panel.preparation_state == "Protected displacement unavailable", "preview visibility does not suppress preflight saving advice")
	panel.status_notice.custom_action.emit(&"toggle_displacement")
	check(Warning.Export.displacement_disabled(target) and Warning.Export.authored_displacement_settings(target) == settings, "pre-stroke disable retains the selected material settings")
	check(panel.preparation_state == "Displacement disabled" and panel.displacement_action.text.begins_with("Re-enable"), "disabled override suppresses prospective warning and offers reversal")
	panel.status_notice.custom_action.emit(&"toggle_displacement")
	check(Warning.Export.displacement_settings(target) == settings and panel.preparation_state == "Protected displacement unavailable", "re-enable restores settings and preflight warning")
	panel.selection.can_read_details = func(): return true
	deadline = Time.get_ticks_msec() + 10000
	while panel.selection.details_busy() and Time.get_ticks_msec() < deadline: await process_frame
	dock._sync_displacement_notice()
	check(not panel.chosen.source.is_loading() and panel.preparation_state == "Protected displacement unavailable", "completed detail loading retains the compatibility warning")
	var static_mesh := MeshInstance3D.new()
	static_mesh.name = "StaticObject"
	static_mesh.mesh = BoxMesh.new()
	static_mesh.material_override = plain
	scene.add_child(static_mesh)
	static_mesh.owner = scene
	open_source(dock, static_mesh)
	dock._sync_displacement_notice()
	check(panel.preparation_state == "Preparation required" and panel.status_prepare.visible, "selected protected material offers preparation on an untouched static object")
	dock.queue_free()
	await legacy_height_preflight(scene)
	scene.queue_free()
	await process_frame
	print("Displacement preflight: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)

func legacy_height_preflight(scene: Node3D) -> void:
	# Matches older height-only materials: parallax, no saved vertex settings.
	var legacy := material()
	Adapter.attach(legacy, {})
	legacy.heightmap_scale = 16.0
	legacy.heightmap_deep_parallax = true
	var rig := MeshInstance3D.new()
	rig.name = "LegacyHeightRig"
	rig.mesh = BoxMesh.new()
	rig.skin = Skin.new()
	var plain := StandardMaterial3D.new()
	plain.albedo_texture = legacy.albedo_texture
	rig.material_override = plain
	scene.add_child(rig)
	rig.owner = scene
	var dock := TestDock.new()
	root.add_child(dock)
	open_source(dock, rig)
	var panel = dock._material_panel
	var path := "res://legacy_preflight_%d.res" % Time.get_ticks_usec()
	check(ResourceSaver.save(legacy, path) == OK, "save height-only material fixture")
	panel.library.entries.assign([{"name": "Legacy metal", "path": path}])
	panel.grid.set_entries(panel.library.entries)
	panel.selection.can_read_details = func(): return false
	panel._choose(0)
	var deadline := Time.get_ticks_msec() + 10000
	while panel.selection_loading and Time.get_ticks_msec() < deadline: await process_frame
	check(panel.chosen.source.is_loading() and Warning.selected_settings(panel.chosen).is_empty(), "pending height-only material has no authored displacement")
	check(panel.preparation_state.is_empty() and panel._displacement_notice.is_empty() and panel.displacement_action.disabled, "height-only selection does not warn about vertex displacement")
	panel.selection.can_read_details = func(): return true
	deadline = Time.get_ticks_msec() + 10000
	while panel.selection.details_busy() and Time.get_ticks_msec() < deadline: await process_frame
	dock._sync_displacement_notice()
	check(not panel.chosen.source.is_loading() and panel.preparation_state.is_empty() and panel._displacement_notice.is_empty(), "completed parallax-only selection stays free of displacement warnings")
	rig.material_override = legacy
	open_source(dock, rig)
	check(panel.preparation_state.is_empty() and panel.displacement_action.disabled, "existing height-only rig does not need edge preparation or displacement override")
	var controller = dock._paint_3d_mesh.get_node("DisplacementPreview")
	check(controller._shader == null and dock._paint_3d_mesh.get_surface_override_material(0) == dock._paint_3d_material, "height-only object uses its standard material without vertex displacement")
	dock._set_3d_preview_displacement(false)
	dock._set_3d_preview_displacement(true)
	check(controller._shader == null and Adapter.settings(dock._paint_3d_material).is_empty() and dock._paint_3d_material.heightmap_enabled, "show displacement does not promote parallax to vertex displacement")
	# Retain compatibility with an override saved before this behavior changed.
	var suspended: StandardMaterial3D = legacy.duplicate()
	suspended.heightmap_enabled = false
	suspended.set_meta(Adapter.DISABLED, true)
	suspended.set_meta(Adapter.SUSPENDED_SETTINGS, {})
	rig.material_override = suspended
	var coordinator = open_source(dock, rig)
	check(panel.preparation_state == "Displacement disabled" and panel.displacement_action.visible, "older saved height-only override remains reversible")
	panel.status_notice.custom_action.emit(&"toggle_displacement")
	check(not Warning.Export.displacement_disabled(coordinator.layer_session.get_active_target()) and dock._paint_3d_material.heightmap_enabled and Adapter.settings(dock._paint_3d_material).is_empty(), "reenabling an old override restores parallax without inventing displacement")
	check(panel.preparation_state.is_empty() and panel._displacement_notice.is_empty(), "restored parallax-only surface has no displacement warning")
	# Authored unprotected displacement still warns on a rig, even before painting.
	var authored := material()
	var settings := Adapter.settings(authored)
	settings.preserve_edges = false
	Adapter.attach(authored, settings)
	panel.chosen = Library.resolve(authored)
	panel.chosen["name"] = "Unprotected stone"
	panel.material_chosen.emit()
	check(panel.preparation_state == "Unprotected displacement" and panel.displacement_action.visible, "authored unprotected displacement still warns on selection")
	panel.status_info.pressed.emit()
	await process_frame
	check(panel.status_notice.size.y <= root.size.y and panel.displacement_action.get_global_rect().end.y < panel.status_notice.size.y, "displacement warning and disable action fit on first open")
	panel.status_notice.hide()
	check(legacy.heightmap_enabled and Adapter.settings(legacy).is_empty(), "height-only library material remains unchanged")
	dock.queue_free()
	await process_frame
