extends "res://tests/test_material_tools.gd"
const Editor := preload("res://addons/GDDraw/gddraw_material_editor.gd")
const MaterialPanel := preload("res://addons/GDDraw/gddraw_material_panel.gd")
const ChannelView := preload("res://addons/GDDraw/gddraw_material_channel_view.gd")
var editor: Editor

func choose(view, channel: StringName) -> void:
	for index in view.dropdown.item_count:
		if view.dropdown.get_item_metadata(index) == channel:
			view.dropdown.select(index)
			view.dropdown.item_selected.emit(index)
			return
	check(false, "requested channel is available: " + str(channel))

func ready_channel(view) -> void:
	var deadline := Time.get_ticks_msec() + 20000
	while (view._job != null or not view._pending.is_empty()) and Time.get_ticks_msec() < deadline: await process_frame
	check(view.channel_view.texture != null and view._image_key == view._wanted_key, "latest channel preview finishes")

func _run() -> void:
	root.gui_embed_subwindows = true
	root.size = Vector2i(1120, 800)
	editor = Editor.new()
	root.add_child(editor)
	editor.open_new()
	check(editor.preview_mode.item_count == 1, "empty material offers Material only")
	var raw := solid(Vector2i(64, 32), Color(0.2, 0.4, 0.8))
	var texture := ImageTexture.create_from_image(raw)
	editor._set_texture(&"roughness", texture, "Stone_Smoothness.png")
	check(editor.preview_mode.item_count == 2 and editor.preview_mode.get_item_metadata(1) == &"roughness", "assigned file adds its channel immediately")
	editor.selectors[&"roughness"].select(BaseMaterial3D.TEXTURE_CHANNEL_BLUE)
	editor.roughness.value = 0.5
	choose(editor.preview_view, &"roughness")
	await ready_channel(editor.preview_view)
	check(absf(editor.preview_view.channel_view.texture.get_image().get_pixel(0, 0).r - 0.1) < 0.007, "channel matches inverted blue component multiplied by roughness")
	check(not editor.preview.visible and editor.preview_view.channel_view.visible, "channel replaces 3D preview")
	check(editor.preview_view.channel_view.texture.get_size() == Vector2(64, 32), "channel retains native resolution and non-square aspect")
	var canvas: ChannelView = editor.preview_view.channel_view
	var expected := editor.material()
	var original_scale := expected.uv1_scale
	canvas.actual_size()
	check(canvas.zoom_factor == 1.0 and canvas.image_rect().size == Vector2(64, 32), "100% maps each texture pixel to one screen pixel")
	var anchor := Vector2(45, 50)
	var before := (anchor - canvas.image_rect().position) / canvas.zoom_factor
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	wheel.position = anchor
	canvas._gui_input(wheel)
	check(before.distance_to((anchor - canvas.image_rect().position) / canvas.zoom_factor) < 0.001, "mouse wheel keeps the texture point beneath the cursor")
	var middle := InputEventMouseButton.new()
	middle.button_index = MOUSE_BUTTON_MIDDLE
	middle.pressed = true
	canvas._gui_input(middle)
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(23, -14)
	var position := canvas.pan_offset
	canvas._gui_input(motion)
	check(canvas.pan_offset == position + motion.relative, "middle-drag pans preview")
	middle.pressed = false
	canvas._gui_input(middle)
	editor.zoom.pan.button_pressed = true
	var left := InputEventMouseButton.new()
	left.button_index = MOUSE_BUTTON_LEFT
	left.pressed = true
	canvas._gui_input(left)
	position = canvas.pan_offset
	canvas._gui_input(motion)
	check(canvas.pan_offset == position + motion.relative, "Move tool pans with left-drag")
	left.pressed = false
	canvas._gui_input(left)
	check(editor.material().uv1_scale == original_scale and editor.offset_x.value == 0 and editor.offset_y.value == 0, "navigation leaves material placement intact")
	editor.zoom.reset.pressed.emit()
	check(canvas.pan_offset == Vector2.ZERO and canvas.image_rect().size.x <= canvas.size.x and canvas.image_rect().size.y <= canvas.size.y, "Fit centers the complete texture")
	editor.roughness_invert.button_pressed = false
	editor._refresh_material_preview()
	await ready_channel(editor.preview_view)
	check(absf(canvas.texture.get_image().get_pixel(0, 0).r - 0.4) < 0.007, "changing inversion refreshes inspected result")
	editor._set_texture(&"normal", texture, "Stone_Normal.png")
	check(editor.preview_mode.item_count == 3 and editor.preview_view.selected_channel() == &"roughness", "adding a file preserves the active available channel")
	editor.textures.erase(&"roughness")
	editor._schedule()
	check(editor.preview_view.selected_channel() == &"" and editor.preview.visible and canvas.texture == null, "removing active file falls back to Material and clears old image")
	choose(editor.preview_view, &"normal")
	await ready_channel(editor.preview_view)
	var normal_key: String = editor.preview_view._image_key
	editor.normal_strength.value = 0
	editor._refresh_material_preview()
	await ready_channel(editor.preview_view)
	var flat := canvas.texture.get_image().get_pixel(0, 0)
	check(editor.preview_view._image_key != normal_key and absf(flat.r - 0.5) < 0.007 and flat.b > 0.99, "normal preview reflects strength")
	var height := solid(Vector2i(64, 32), Color(0.25, 0, 0), Image.FORMAT_RF)
	editor._set_texture(&"heightmap", ImageTexture.create_from_image(height), "Stone_Height.png")
	editor.height_depth.value = 8
	editor.height_invert.button_pressed = true
	choose(editor.preview_view, &"heightmap")
	await ready_channel(editor.preview_view)
	check(absf(canvas.texture.get_image().get_pixel(0, 0).r - 0.875) < 0.001, "height preview reflects depth and inversion as saved")
	editor.height_depth.value = 12
	editor._refresh_material_preview()
	var host := editor.preview_view.get_parent()
	host.remove_child(editor.preview_view)
	host.add_child(editor.preview_view)
	await ready_channel(editor.preview_view)
	check(absf(canvas.texture.get_image().get_pixel(0, 0).r - 0.8125) < 0.001, "pending inspection resumes after panel reparenting")
	await material_navigation()
	choose(editor.preview_view, &"heightmap")
	await ready_channel(editor.preview_view)
	if DisplayServer.get_name() != "headless":
		await process_frame
		await RenderingServer.frame_post_draw
		editor.get_texture().get_image().save_png("res://channel-inspection.png")
	editor._populate_import({"material": StandardMaterial3D.new(), "labels": {}, "images": {}})
	check(editor.preview_mode.item_count == 1 and canvas.texture == null and editor.preview.visible, "replacement import drops unavailable channels and stale preview")
	editor.hide()
	editor.open_new()
	check(editor.preview_mode.item_count == 1 and editor.zoom.value == 1 and not editor.zoom.pan.button_pressed, "New clears channel selection and navigation")
	editor.hide()
	editor.queue_free()
	await panel_channels(raw)
	await process_frame
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		await process_frame
		await RenderingServer.frame_post_draw
	print("Material channel view: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)

func panel_channels(raw: Image) -> void:
	var panel := MaterialPanel.new()
	root.add_child(panel)
	panel.position = Vector2(8, 8)
	panel.size = Vector2(760, 600)
	panel.chosen = {"name": "Preview", "source": Source.create(Color.WHITE, 1.0, 0.0, {&"albedo": raw})}
	panel.settings_button.button_pressed = true
	panel._update_preview()
	check(panel.preview_mode.item_count == 2 and panel.preview_mode.get_item_metadata(1) == &"albedo", "placement panel filters channels using assigned textures")
	choose(panel.preview_view, &"albedo")
	var first: Texture2D = panel.channel_preview.texture
	check(first.get_size() == Vector2(64, 32), "placement panel inspects native texture dimensions")
	choose(panel.preview_view, &"")
	choose(panel.preview_view, &"albedo")
	check(panel.channel_preview.texture != null, "returning to a channel does not leave a blank cached view")
	panel.settings_button.button_pressed = false
	check(panel.channel_preview.texture == null, "closing placement details releases the full-resolution preview")
	panel.settings_button.button_pressed = true
	check(panel.channel_preview.texture != null, "reopening placement details restores channel inspection")
	panel.scale_x.value = 2
	panel._update_preview()
	check(panel.channel_preview.material.get_shader_parameter("uv_scale").x == 2, "placement shader previews draft mapping independently of navigation")
	panel.chosen.source = Source.create()
	panel._update_preview()
	check(panel.preview_mode.item_count == 1 and panel.selected_preview.visible and panel.channel_preview.texture == null, "constant-only selection clears previous file preview")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://quick-material-settings.png")
	panel.queue_free()

func gui_click(control: Control) -> void:
	var hover := InputEventMouseMotion.new()
	hover.position = control.get_global_rect().get_center() + Vector2(editor.position)
	hover.global_position = hover.position
	root.push_input(hover, true)
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = hover.position
	event.global_position = event.position
	event.pressed = true
	root.push_input(event, true)
	event.pressed = false
	root.push_input(event, true)
	await process_frame

func gui_drag(control: Control, delta: Vector2, button: MouseButton) -> void:
	var start := control.get_global_rect().get_center() + Vector2(editor.position)
	var hover := InputEventMouseMotion.new()
	hover.position = start
	hover.global_position = start
	root.push_input(hover, true)
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.position = start
	event.global_position = start
	event.pressed = true
	root.push_input(event, true)
	var motion := InputEventMouseMotion.new()
	motion.position = start + delta
	motion.global_position = motion.position
	motion.relative = delta
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT if button == MOUSE_BUTTON_LEFT else MOUSE_BUTTON_MASK_MIDDLE
	root.push_input(motion, true)
	event.position = motion.position
	event.global_position = motion.position
	event.pressed = false
	root.push_input(event, true)
	await process_frame

func material_navigation() -> void:
	choose(editor.preview_view, &"")
	while editor._preview_job != null: await process_frame
	editor.zoom.set_zoom(4.0)
	editor.zoom.pan.button_pressed = false
	await process_frame
	check(not editor.zoom.pan.disabled, "Move is available for the zoomed Material view")
	await gui_click(editor.zoom.pan)
	check(editor.zoom.pan.button_pressed, "real pointer click activates Move")
	var before := editor.preview.pan_offset
	var pixels := PackedByteArray()
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		pixels = editor.preview.viewport.get_texture().get_image().get_data()
	await gui_drag(editor.preview, Vector2(24, -12), MOUSE_BUTTON_LEFT)
	check(editor.preview.pan_offset == before + Vector2(24, -12), "real left-drag pans Material at 400%")
	check(not is_zero_approx(editor.preview._camera.h_offset), "Material drag moves the render camera")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		check(editor.preview.viewport.get_texture().get_image().get_data() != pixels, "Material panning changes the rendered image")
	await gui_click(editor.zoom.pan)
	before = editor.preview.pan_offset
	await gui_drag(editor.preview, Vector2(-10, 16), MOUSE_BUTTON_MIDDLE)
	check(editor.preview.pan_offset == before + Vector2(-10, 16), "middle-drag pans Material with Move off")
	await gui_click(editor.zoom.reset)
	check(editor.preview.pan_offset == Vector2.ZERO and editor.preview.zoom == 1.0, "Fit restores Material framing and zoom")
	choose(editor.preview_view, &"heightmap")
	await ready_channel(editor.preview_view)
	editor.zoom.set_zoom(8.0)
	await gui_click(editor.zoom.pan)
	before = editor.preview_view.channel_view.pan_offset
	await gui_drag(editor.preview_view.channel_view, Vector2(17, 9), MOUSE_BUTTON_LEFT)
	check(editor.preview_view.channel_view.pan_offset == before + Vector2(17, 9), "real left-drag also pans a zoomed channel")
