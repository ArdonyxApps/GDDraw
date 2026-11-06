extends SceneTree
## Run with a native renderer; headless has no framebuffer to validate.
const MaterialPanel := preload("res://addons/GDDraw/gddraw_material_panel.gd")
const Source := preload("res://addons/GDDraw/gddraw_material_source.gd")
const Canvas := preload("res://addons/GDDraw/gddraw_canvas.gd")
var failures := 0
var assertions := 0
func _initialize(): _run.call_deferred()
func check(value: bool, message: String):
	assertions += 1
	if not value:
		failures += 1
		push_error(message)
func wait_preview(editor):
	var deadline := Time.get_ticks_msec() + 10000
	while (editor._preview_ready_key != editor._preview_key() or not editor.timer.is_stopped()) and Time.get_ticks_msec() < deadline:
		await process_frame
	check(editor._preview_ready_key == editor._preview_key(), "preview worker completes")
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
func _run():
	if DisplayServer.get_name() == "headless":
		print("Material rendered previews: skipped (requires native renderer)")
		quit()
		return
	var panel := MaterialPanel.new()
	preload("res://tests/material_fixtures.gd").use_library(panel)
	root.add_child(panel)
	panel.size = Vector2(470, 580)
	panel.configure(null)
	var entries: Array[Dictionary] = [
		{"name":"White","source":Source.create()},
		{"name":"Metal","source":Source.create(Color(0.6,0.65,0.7),0.1,1.0)},
		{"name":"Red","source":Source.create(Color(0.8,0.08,0.03))},
		{"name":"Blue","source":Source.create(Color(0.03,0.08,0.8))}
	]
	var folder := "res://material_render_fixture/run_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(folder)
	var external := StandardMaterial3D.new()
	external.albedo_color = Color(0.02,0.65,0.15)
	var path := folder.path_join("green.tres")
	ResourceSaver.save(external, path)
	entries.append({"name":"File Green","path":path})
	panel.grid.set_entries(entries)
	# PanelHost parks/reparents content when rebuilding its tabs. Requests queued
	# before the move must still finish, without creating another renderer.
	var tab_container := Control.new()
	root.add_child(tab_container)
	var renderer = panel.grid._renderer
	panel.reparent(tab_container)
	check(RenderingServer.frame_post_draw.is_connected(renderer._frame_drawn), "thumbnail renderer reconnects after panel reparenting")
	var deadline := Time.get_ticks_msec() + 10000
	while panel.grid.cache.size() < entries.size() and Time.get_ticks_msec() < deadline: await process_frame
	check(panel.grid.cache.size() == entries.size(), "all visible thumbnails render, including a threaded resource load")
	var digests := {}
	for index in panel.grid.cache:
		var pixels: Image = panel.grid.cache[index].get_image()
		digests[Source.digest(pixels.get_data())] = true
	check(digests.size() == entries.size(), "each thumbnail owns distinct pixels after renderer reuse")
	if panel.grid.cache.has(0):
		var white: Image = panel.grid.cache[0].get_image()
		check(white.get_pixel(64,64).get_luminance() > white.get_pixel(135,135).get_luminance() + 0.1, "sphere thumbnail has readable directional shading")
	panel.grid.set_entries(entries)
	deadline = Time.get_ticks_msec() + 1000
	while renderer._frames == 0 and Time.get_ticks_msec() < deadline: await process_frame
	check(renderer._frames > 0, "exercise panel move during active thumbnail rendering")
	panel.hide()
	panel.reparent(root)
	panel.show()
	deadline = Time.get_ticks_msec() + 10000
	while panel.grid.cache.size() < entries.size() and Time.get_ticks_msec() < deadline: await process_frame
	check(panel.grid.cache.size() == entries.size() and panel.grid.pending.is_empty(), "in-flight previews finish after hiding and reparenting")
	check(panel.grid._renderer == renderer, "panel moves reuse the same renderer")
	if panel.grid.cache.has(0):
		var white: Image = panel.grid.cache[0].get_image()
		check(white.get_pixel(64,64).get_luminance() > white.get_pixel(135,135).get_luminance() + 0.1, "reparented viewport still renders a shaded sphere")
	var pixels := Image.create_empty(128,128,false,Image.FORMAT_RGBA8)
	for y in range(128):
		for x in range(128): pixels.set_pixel(x,y,Color.WHITE if (x + y) % 2 == 0 else Color.BLACK)
	var image_path := folder.path_join("checker_diff.png")
	pixels.save_png(image_path)
	panel.editor.popup_centered(Vector2i(760,540))
	panel.editor._import_files(PackedStringArray([image_path]))
	while panel.editor.task.busy(): await process_frame
	await wait_preview(panel.editor)
	var original := panel.editor.preview.viewport.get_texture().get_image()
	panel.editor.texture_size.width.value = 8
	await wait_preview(panel.editor)
	var reduced := panel.editor.preview.viewport.get_texture().get_image()
	check(panel.editor.preview.pending.albedo_texture.get_size() == Vector2(8,8), "preview uploads selected resolution before saving")
	check(Source.digest(original.get_data()) != Source.digest(reduced.get_data()), "resolution reduction changes the rendered sphere")
	check(panel.editor._draft_images[&"albedo"].get_data() == pixels.get_data(), "live preview preserves original source pixels")
	panel.editor.texture_size.restore_original()
	await wait_preview(panel.editor)
	check(panel.editor.preview.pending.albedo_texture.get_size() == Vector2(128,128), "Original preview restores the full texture")
	panel.editor.hide()
	panel.hide()
	await process_frame
	check(not panel.grid.cache.is_empty() and panel.editor._preview_textures.is_empty(), "hidden library retains bounded thumbnails while importer releases working maps")
	await preview_shapes(panel)
	panel.queue_free()
	tab_container.queue_free()
	await process_frame
	await check_hover_render()
	print("Material rendered previews: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)

func capture(viewport: SubViewport) -> PackedByteArray:
	for frame in range(3): await RenderingServer.frame_post_draw
	return viewport.get_texture().get_image().get_data()

func preview_shapes(panel) -> void:
	panel.show()
	panel._choose(0)
	panel.settings_button.button_pressed = true
	var preview = panel.selected_preview
	var surface := StandardMaterial3D.new()
	surface.albedo_color = Color(0.16, 0.42, 0.7)
	preview.show_material(surface)
	var shapes := {}
	for shape in 4:
		preview.set_preview_options(shape, 1)
		shapes[Source.digest(await capture(preview.viewport))] = true
		preview.viewport.get_texture().get_image().save_png("res://preview_shape_%d.png" % shape)
	check(shapes.size() == 4, "all four preview objects produce distinct rendered geometry")
	var lighting := {}
	for lights in 4:
		preview.set_preview_options(0, lights)
		lighting[Source.digest(await capture(preview.viewport))] = true
	check(lighting.size() == 4, "key and fill toggles produce distinct preview lighting")
	var height := Image.create_empty(32, 32, false, Image.FORMAT_RF)
	for y in 32:
		for x in 32: height.set_pixel(x, y, Color(0.5 + 0.4 * sin(x * 0.5) * cos(y * 0.5), 0, 0))
	surface.heightmap_enabled = true
	surface.heightmap_texture = ImageTexture.create_from_image(height)
	surface.heightmap_scale = 16
	preview.show_material(surface)
	preview.set_displacement(true, 0.12, 0.5)
	for shape in 4:
		preview.set_preview_options(shape, 1)
		var displaced := Source.digest(await capture(preview.viewport))
		var dense: Mesh = preview.sphere.mesh
		check(dense.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size() < 100000, "preview displacement geometry stays bounded")
		preview.set_displacement(false, 0.12, 0.5)
		check(displaced != Source.digest(await capture(preview.viewport)), "displacement renders on preview shape %d" % shape)
		preview.set_displacement(true, 0.12, 0.5)
	preview.set_preview_options(1, 1, true)
	await capture(preview.viewport)
	panel.get_viewport().get_texture().get_image().save_png("res://preview_controls.png")
	panel.settings_button.button_pressed = false
	panel._menu_action(23)
	var deadline := Time.get_ticks_msec() + 10000
	while panel.grid.cache.size() < panel.grid.wanted.size() and Time.get_ticks_msec() < deadline: await process_frame
	var cached: Dictionary = panel.grid.cache.duplicate()
	panel.settings_button.button_pressed = true
	panel.settings_button.button_pressed = false
	check(panel.grid.cache == cached and panel.grid.pending.is_empty(), "rendered thumbnails survive a quick-settings round trip")

func check_hover_render() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(320,320)
	viewport.disable_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var canvas := Canvas.new()
	canvas.size = Vector2(320,320)
	viewport.add_child(canvas)
	var pixels := Image.create_empty(64,64,false,Image.FORMAT_RGBA8)
	pixels.fill(Color.WHITE)
	canvas.set_image(pixels)
	canvas.brush_color = Color.BLUE
	canvas.brush_size = 8
	var baseline := await capture(viewport)
	canvas.set_external_hover_uv(Vector2(0.5,0.5))
	var brush_only := await capture(viewport)
	check(baseline != brush_only, "3D hover still shows the brush cursor on the 2D canvas")
	# Separate pole triangles previously produced a dense orange island outline.
	var triangles: Array = []
	for i in range(100):
		triangles.append(PackedVector2Array([Vector2(i / 100.0,0), Vector2((i + 0.5) / 100.0,0.2), Vector2((i + 1) / 100.0,0)]))
	canvas.set_external_hover_triangles(triangles)
	check(await capture(viewport) == brush_only, "hovered UV islands no longer add orange lines to the canvas")
	check(canvas._image.get_data() == pixels.get_data(), "hover feedback does not change painted pixels")
	viewport.queue_free()
	await process_frame
