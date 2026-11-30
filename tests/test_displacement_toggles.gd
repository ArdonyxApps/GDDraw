extends SceneTree
const MaterialPanel := preload("res://addons/GDDraw/gddraw_material_panel.gd")
const Adapter := preload("res://addons/GDDraw/gddraw_material_displacement.gd")
const Controller := preload("res://addons/GDDraw/gddraw_viewport_displacement.gd")
const Canvas := preload("res://addons/GDDraw/gddraw_canvas.gd")
const Sphere := preload("res://addons/GDDraw/gddraw_material_sphere.gd")
var assertions := 0
var failures := 0
class Settings extends RefCounted:
	var values := {}
	func get_project_metadata(_section, key, fallback): return values.get(key, fallback)
	func set_project_metadata(_section, key, value): values[key] = value

func _initialize(): _run.call_deferred()
func check(value: bool, message: String):
	assertions += 1
	if not value:
		failures += 1
		push_error(message)

func _run():
	var panel := MaterialPanel.new()
	root.add_child(panel)
	panel.size = Vector2(420, 580)
	var settings := Settings.new()
	panel.configure(settings)
	check(panel.displacement_previews and panel.grid.displacement_enabled and not panel.selected_preview.displacement_enabled, "library visibility defaults on without inventing displacement for an empty preview")
	var generation: int = panel.grid.generation
	panel._menu_action(4)
	check(not panel.displacement_previews and not panel.grid.displacement_enabled and not panel.selected_preview.displacement_enabled, "menu disables both library previews")
	check(panel.grid.generation > generation, "display changes reject in-flight old thumbnails")
	check(settings.values.material_displacement_previews == false, "library preference persists")
	panel.configure(settings)
	check(not panel.displacement_previews, "configure restores the saved library preference")
	panel._menu_action(4)
	check(panel.menu.get_popup().is_item_checked(panel.menu.get_popup().get_item_index(4)), "menu check reflects current setting")
	check(not panel.displacement_controls.toggle.visible, "legacy text toggle remains hidden")
	var material := StandardMaterial3D.new()
	var heights := Image.create_empty(64, 32, false, Image.FORMAT_R8)
	for y in range(32):
		for x in range(64):
			var value := 0.5 + 0.45 * sin(TAU * x / 8.0) * sin(PI * y / 31.0)
			heights.set_pixel(x, y, Color(value, value, value))
	material.heightmap_enabled = true
	material.heightmap_texture = ImageTexture.create_from_image(heights)
	material.heightmap_scale = 16.0
	material.albedo_color = Color(0.6, 0.25, 0.08)
	panel.chosen = MaterialPanel.Library.resolve(material)
	panel.chosen["name"] = "Height"
	panel.settings_button.button_pressed = true
	check(not panel.selected_preview.displacement_enabled and panel.selected_preview.sphere.material_override is StandardMaterial3D, "height-only material uses parallax and cannot enable displacement through a display toggle")
	panel._menu_action(4)
	panel._menu_action(4)
	check(not panel.selected_preview.displacement_enabled, "show displacement leaves parallax-only material geometry unchanged")
	var authored := {"enabled": true, "amount": 0.08, "midlevel": 0.5, "preserve_edges": false}
	Adapter.attach(material, authored)
	panel.chosen = MaterialPanel.Library.resolve(material)
	panel.chosen["name"] = "Displaced"
	panel._update_preview()
	var source = panel.chosen.source
	var fingerprint: String = source.get_fingerprint()
	panel.settings_button.button_pressed = true
	check(panel.selected_preview.displacement_enabled, "authored displacement is shown by default")
	panel._menu_action(4)
	check(not panel.grid.displacement_enabled and not panel.selected_preview.displacement_enabled, "menu disables sphere and thumbnail displacement")
	check(not panel.menu.get_popup().is_item_checked(panel.menu.get_popup().get_item_index(4)) and not settings.values.material_displacement_previews, "menu updates its check and persisted preference")
	panel._menu_action(4)
	check(panel.selected_preview.displacement_enabled, "menu restores authored displacement preview")
	panel.preview_mode.select(1)
	panel._update_preview()
	check(panel.displacement_previews, "flat channel inspection preserves visibility preference")
	panel.preview_mode.select(0)
	panel._update_preview()
	check(panel.selected_preview.displacement_enabled, "returning to sphere restores authored displacement")
	check(source.get_fingerprint() == fingerprint and source.get_displacement() == authored, "preview toggles preserve saved source and displacement settings")
	panel._choose(0, false)
	panel.settings_button.button_pressed = false
	var path := "res://toggle-material.tres"
	ResourceSaver.save(material, path)
	panel.grid.set_entries([{"name": "Height", "path": path}])
	if DisplayServer.get_name() != "headless":
		await wait_grid(panel.grid)
		var on: Image = panel.grid.cache[0].get_image()
		panel._menu_action(4)
		await wait_grid(panel.grid)
		var off: Image = panel.grid.cache[0].get_image()
		check(on.get_data() != off.get_data(), "menu changes rendered thumbnail geometry")
		panel._menu_action(4)
		panel._menu_action(4)
		panel._menu_action(4)
		await wait_grid(panel.grid)
		check(panel.grid.cache[0].get_image().get_data() == on.get_data(), "rapid toggles end with the latest requested preview")
		check(panel.grid._renderer.displacement_enabled, "shared renderer receives the current preference even when reusing a cached thumbnail")
		var parallax: StandardMaterial3D = material.duplicate()
		Adapter.attach(parallax, {})
		var parallax_path := "res://toggle-parallax.tres"
		ResourceSaver.save(parallax, parallax_path)
		panel.grid.set_entries([{"name": "Parallax", "path": parallax_path}])
		await wait_grid(panel.grid)
		var parallax_on: Image = panel.grid.cache[0].get_image()
		check(not panel.grid._renderer._sphere.displacement_enabled, "thumbnail renderer does not invent displacement for height-only material")
		panel._menu_action(4)
		await wait_grid(panel.grid)
		check(parallax_on.get_data() == panel.grid.cache[0].get_image().get_data(), "preview visibility has no geometry effect on parallax-only thumbnail")
	panel.queue_free()
	await process_frame
	# Use the actual dock surface assignment so the toggle covers imported and
	# painted materials, multiple objects, and hidden material slots.
	var dock = load("res://addons/GDDraw/gddraw_dock.tscn").instantiate()
	dock._canvas_2d_host = Control.new()
	dock.add_child(dock._canvas_2d_host)
	dock._canvas_3d_host = Control.new()
	dock.add_child(dock._canvas_3d_host)
	dock._canvas = Canvas.new()
	dock._canvas_2d_host.add_child(dock._canvas)
	dock._paint_3d_view = dock._create_3d_paint_view()
	dock._canvas_3d_host.add_child(dock._paint_3d_view)
	dock._build_canvas_view_controls()
	check(dock._preview_3d_displacement, "viewport displacement visibility defaults on")
	var mesh := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radial_segments = 128
	sphere.rings = 64
	mesh.mesh = sphere
	dock._paint_3d_root.add_child(mesh)
	dock._paint_3d_mesh = mesh
	dock._paint_3d_material = material
	dock._apply_3d_target_preview_materials(mesh, {"preview_surface_slots": [0], "skeleton_pose_baked": false, "source_node": null}, material)
	var controller = mesh.get_node("DisplacementPreview")
	var displayed: ShaderMaterial = mesh.get_surface_override_material(0)
	check(displayed is ShaderMaterial and displayed.get_shader_parameter("amount") == authored.amount, "viewport uses the saved displacement amount")
	check(mesh.mesh == sphere and dock._paint_3d_material == material, "render switch preserves CPU mesh and material used for painting/export")
	var context := MeshInstance3D.new()
	context.mesh = sphere
	dock._paint_3d_root.add_child(context)
	dock._paint_3d_context_meshes.append(context)
	dock._apply_3d_target_preview_materials(context, {"preview_surface_slots": [0], "skeleton_pose_baked": false, "source_node": null}, material)
	dock._set_3d_preview_displacement(false)
	check(mesh.get_surface_override_material(0) == material and context.get_surface_override_material(0) == material, "off restores original materials on active and context objects")
	check(mesh.extra_cull_margin == 0.0 and not dock._preview_3d_displacement, "off restores bounds and visibility state")
	dock._set_3d_preview_displacement(true)
	check(mesh.get_surface_override_material(0) == displayed, "toggle reuses its shader material")
	# Material updates can change texture references as well as ImageTexture pixels.
	var replacement := ImageTexture.create_from_image(heights)
	material.set_meta("gddraw_original_displacement", authored)
	material.set_meta("gddraw_original_surface", {"heightmap_texture": replacement, "heightmap_enabled": true})
	material.set_meta("gddraw_original_tint", Color.BLUE)
	dock._configure_material_surface_preview(material, {"binding": {"material_surface": false}})
	for i in range(3): await process_frame
	check(displayed.get_shader_parameter("height_map") == replacement, "live channel replacement reaches the shader")
	check(displayed.get_shader_parameter("albedo_color") == Color.BLUE, "live tint update reaches the shader")
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	dock._set_preview_light_enabled(false)
	for i in range(3): await process_frame
	check(displayed.shader.code.contains(", unshaded") and displayed.shader.code.contains(", cull_disabled"), "shader follows viewport lighting and culling")
	material.set_meta("gddraw_original_surface", {"heightmap_enabled": false})
	dock._configure_material_surface_preview(material, {"binding": {"material_surface": false}})
	for i in range(3): await process_frame
	check(mesh.get_surface_override_material(0) == material, "removing height restores the ordinary preview")
	material.set_meta("gddraw_original_surface", {"heightmap_enabled": true})
	dock._configure_material_surface_preview(material, {"binding": {"material_surface": false}})
	dock._set_preview_light_enabled(true)
	for i in range(3): await process_frame
	check(mesh.get_surface_override_material(0) is ShaderMaterial, "new height data reactivates displacement")
	# Render the viewport controller itself with an actual GPU, including its
	# double-sided / unshaded variants and live updates.
	if DisplayServer.get_name() != "headless":
		var view := Sphere.new()
		root.add_child(view)
		view.pending = material
		var display := Controller.new()
		view.sphere.add_child(display)
		display.configure(view.sphere, material, PackedInt32Array([0]), true)
		view.viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		for i in range(4): await RenderingServer.frame_post_draw
		var on := view.viewport.get_texture().get_image()
		display.set_enabled(false)
		for i in range(4): await RenderingServer.frame_post_draw
		var off := view.viewport.get_texture().get_image()
		check(on.get_data() != off.get_data(), "viewport controller changes rendered object")
		display.set_enabled(true)
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.emit_changed()
		for i in range(4): await RenderingServer.frame_post_draw
		check(view.viewport.get_texture().get_image().get_data() != on.get_data(), "lighting toggle updates rendered displaced object")
		view.queue_free()
	dock._set_3d_preview_displacement(false)
	dock.free()
	await process_frame
	print("Displacement toggles: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)

func wait_grid(grid) -> void:
	var deadline := Time.get_ticks_msec() + 10000
	while (not grid.cache.has(0) or not grid.pending.is_empty()) and Time.get_ticks_msec() < deadline: await process_frame
	check(grid.cache.has(0), "thumbnail refresh completes")
