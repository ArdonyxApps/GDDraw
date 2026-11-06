extends "res://tests/test_displacement_workflow.gd"
const Export := preload("res://addons/GDDraw/gddraw_material_export.gd")
const Support := preload("res://addons/GDDraw/gddraw_3d_material_support.gd")
const Document := preload("res://addons/GDDraw/gddraw_layer_document.gd")
const Prepare := preload("res://addons/GDDraw/gddraw_material_paint_prepare.gd")

func _run():
	root.size = Vector2i(1100, 800)
	root.gui_embed_subwindows = true
	var scene := Node3D.new()
	scene.name = "OverrideScene"
	root.add_child(scene)
	var source := MeshInstance3D.new()
	source.name = "PaintedObject"
	source.mesh = BoxMesh.new()
	var original := material()
	source.material_override = original
	scene.add_child(source)
	source.owner = scene
	var dock := TestDock.new()
	root.add_child(dock)
	var coordinator = open_source(dock, source)
	var target = coordinator.layer_session.get_active_target()
	var members: Array = coordinator.target_members[target.target_id]
	Support.convert(target, Support.inspect_members(members))
	target.add_paint_layer("Artwork", pixels(Color.RED))
	dock._sync_canvas_to_active_layer()
	dock._sync_3d_paint_view()
	dock._sync_displacement_notice()
	var artwork: PackedByteArray = target.composite().get_data()
	var settings := Export.displacement_settings(target)
	var key := Export.content_key(target)
	check(dock._material_panel.displacement_action.visible, "status details offer displacement override")
	var panel = dock._material_panel
	panel.chosen = {}
	check(panel.surface_displacement is CheckBox and panel.surface_displacement.text == "Displacement" and panel.surface_displacement.button_pressed, "quick checkbox reflects enabled surface without a chosen brush")
	panel.surface_displacement.button_pressed = false
	dock._sync_displacement_notice()
	check(not Export.displacement_disabled(target) and not panel.placement_button.disabled and not panel.surface_displacement.button_pressed, "checkbox stages a surface change and status polling retains the draft")
	panel.cancel_button.pressed.emit()
	check(panel.surface_displacement.button_pressed and panel.placement_button.disabled and not Export.displacement_disabled(target), "Cancel restores committed displacement without changing the surface")
	panel._selection_resolved({"name": "Brush", "source": Support.Library.Source.create()}, -1)
	var material_mode: bool = dock._material_mode
	panel.surface_displacement.button_pressed = false
	panel.placement_button.pressed.emit()
	check(dock._material_mode == material_mode, "surface-only Apply retains the current Color/Material painting mode")
	await process_frame
	check(Export.displacement_disabled(target) and Export.displacement_settings(target).is_empty(), "disable action overrides effective displacement")
	check(Export.authored_displacement_settings(target) == settings and Export.content_key(target) != key, "disabled surface preserves settings and becomes dirty")
	check(not dock._paint_3d_material.heightmap_enabled and dock._paint_3d_material.heightmap_texture != null, "preview disables height effects without deleting height")
	check(dock._material_panel.preparation_state == "Displacement disabled" and dock._material_panel.displacement_action.text.begins_with("Re-enable"), "status explains disabled state and offers reversal")
	check(Adapter.settings(original) == settings and original.heightmap_enabled and target.composite().get_data() == artwork, "source material and artwork stay intact")
	dock._undo()
	await process_frame
	target = coordinator.layer_session.get_active_target()
	check(not Export.displacement_disabled(target) and Export.displacement_settings(target) == settings, "undo restores displacement settings")
	check(not dock._paint_3d_material.get_meta(Adapter.DISABLED, false), "undo restores preview behavior")
	check(panel.surface_displacement.button_pressed, "undo restores checked displacement")
	dock._redo()
	await process_frame
	target = coordinator.layer_session.get_active_target()
	check(Export.displacement_disabled(target) and not dock._paint_3d_material.heightmap_enabled, "redo restores disabled preview")
	check(not panel.surface_displacement.button_pressed, "redo restores unchecked displacement")
	await combined_layer_apply(dock, target, original)
	target = coordinator.layer_session.get_active_target()
	panel.status_notice.custom_action.emit(&"toggle_displacement")
	# Skin presence blocks protected assignment, but disabling must allow saving.
	source.skin = Skin.new()
	check(Export.validate_target(target, members).is_empty(), "disabled displacement permits assigning to a rigged mesh")
	var path := "res://displacement_override/run_%d/material.tres" % Time.get_ticks_usec()
	var pending := Export.write_textures(target, path, members)
	check(pending.status == "ok", "disabled surface stages all texture channels")
	if pending.status == "ok":
		var textures := {}
		for channel in Export.CHANNELS: textures[channel] = ImageTexture.create_from_image(pending.images[channel])
		var finished := Export.finish(target, members, pending, textures)
		check(finished.status == "ok", "disabled material saves and assigns to rigged source")
		if finished.status == "ok":
			coordinator.material_exports[target.target_id] = finished.record.duplicate(true)
			var saved: StandardMaterial3D = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
			check(saved != null and not saved.heightmap_enabled and saved.heightmap_texture != null, "saved material has no displacement/parallax and retains height")
			check(saved.get_meta(Adapter.SUSPENDED_SETTINGS, {}) == settings and saved.get_meta(Adapter.DISABLED, false), "saved resource preserves reversible override")
			check(not Export.is_dirty(target, members), "saved override has a clean export baseline")
			var imported := Export.inspect_live_members(members)
			check(imported.ok and imported.displacement_disabled and imported.source.has_image(&"heightmap"), "reopening the saved surface retains height and disabled state")
			var fresh := Coordinator.new()
			check(fresh.begin(Discovery.new().discover([source], Discovery.Scope.SELECTED_SURFACE), null).status == "ok", "saved disabled material opens in a fresh painting session")
			var fresh_target = fresh.layer_session.get_active_target()
			var captured_material := Support.paint_material(fresh.get_active_texture_session())
			var prepared := Prepare.prepare_surface(Prepare.snapshot(fresh_target), [Support.Library.capture(captured_material)], false, Support.Library.Job.new())
			check(prepared.ok and Export.displacement_disabled(prepared.target) and prepared.target.binding.material_surface_key == imported.key, "background material preparation retains override and surface identity")
			Support.convert(fresh_target, Support.inspect_members(fresh.target_members[fresh_target.target_id]))
			check(Export.displacement_disabled(fresh_target) and Export.authored_displacement_settings(fresh_target) == settings, "freshly imported surface restores suspended settings")
			fresh.clear()
			var reload_dock := TestDock.new()
			root.add_child(reload_dock)
			var reload_coordinator = open_source(reload_dock, source)
			var reload_target = reload_coordinator.layer_session.get_active_target()
			Support.convert(reload_target, Support.inspect_members(reload_coordinator.target_members[reload_target.target_id]))
			reload_dock._sync_3d_paint_view()
			reload_dock._sync_displacement_notice()
			var quick_button = reload_dock._material_panel.surface_displacement
			check(not quick_button.disabled and not quick_button.button_pressed, "quick checkbox restores disabled state after reopening saved surface")
			quick_button.button_pressed = true
			check(Export.displacement_disabled(reload_target), "re-enable stays a draft until Apply after reload")
			reload_dock._material_panel.placement_button.pressed.emit()
			await process_frame
			check(not Export.displacement_disabled(reload_target) and Export.displacement_settings(reload_target) == settings, "quick settings restore suspended displacement after reload")
			check(reload_dock._material_panel.preparation_state == "Protected displacement unavailable", "quick re-enable restores unsupported-object warning")
			reload_dock.queue_free()
			await process_frame
			var document_path := path.get_basename() + ".gddraw"
			check(Document.save_session(coordinator.layer_session, document_path).ok, "layered override document saves")
			var reopened := Coordinator.LayerSession.new()
			check(Document.load_into_session(document_path, reopened).ok and Export.displacement_disabled(reopened.get_active_target()), "layered document reopens with displacement disabled")
			var restored := Coordinator.new()
			check(restored.restore_session(reopened, null, scene).status == "ok", "disabled artwork reattaches to saved surface")
			restored.clear()
	dock._toggle_surface_displacement()
	await process_frame
	check(not Export.displacement_disabled(target) and Export.displacement_settings(target) == settings, "re-enable restores exact previous settings after save")
	check(not Export.validate_target(target, members).is_empty(), "re-enabling restores rigged compatibility validation")
	check(dock._material_panel.preparation_state == "Protected displacement unavailable", "re-enable shows rigged warning again")
	source.skin = null
	var update := Export.write_textures(target, path, members)
	check(update.status == "ok" and update.updating and update.reused.size() == Export.CHANNELS.size(), "re-enabling updates the same material and reuses every unchanged texture")
	if update.status == "ok":
		var textures := {}
		for channel in Export.CHANNELS: textures[channel] = ImageTexture.create_from_image(update.images[channel])
		var enabled_save := Export.finish(target, members, update, textures)
		check(enabled_save.status == "ok" and enabled_save.material is ShaderMaterial and enabled_save.material.resource_path == path, "supported surface saves re-enabled displacement at the original destination")
		if enabled_save.status == "ok":
			check(Adapter.settings(Adapter.standard(enabled_save.material)) == settings, "re-enabled saved material restores original displacement parameters")
	dock.queue_free()
	scene.queue_free()
	await process_frame
	print("Displacement override: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)

func combined_layer_apply(dock, target, original) -> void:
	var mask := Image.create_empty(target.size.x, target.size.y, false, Image.FORMAT_R8)
	mask.fill(Color.WHITE)
	var layer = preload("res://addons/GDDraw/gddraw_material_layer.gd").create(Support.Library.resolve(original).source, mask)
	var id: String = target.add_material_layer(layer)
	dock._select_paint_layer(target.target_id, id)
	var panel = dock._material_panel
	panel.surface_displacement.button_pressed = true
	panel._load_placement(Vector2(2, 2), Vector2.ZERO, true)
	panel.placement_button.pressed.emit()
	check(not Export.displacement_disabled(target) and target.find_node(id).material_payload.uv_scale == Vector2(2, 2), "Apply commits displacement and selected layer mapping together")
	check(target.find_node(id).material_payload.get_coverage_copy().get_data() == mask.get_data(), "combined Apply retains painted coverage")
	dock._undo()
	await process_frame
	target = dock._layer_session.get_active_target()
	check(Export.displacement_disabled(target) and target.find_node(id).material_payload.uv_scale == Vector2.ONE, "one undo restores both surface displacement and layer mapping")
	dock._redo()
	await process_frame
	target = dock._layer_session.get_active_target()
	check(not Export.displacement_disabled(target) and target.find_node(id).material_payload.uv_scale == Vector2(2, 2), "one redo restores both applied settings")
