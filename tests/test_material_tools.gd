extends SceneTree
const Source := preload("res://addons/GDDraw/gddraw_material_source.gd")
const Payload := preload("res://addons/GDDraw/gddraw_material_layer.gd")
const Library := preload("res://addons/GDDraw/gddraw_material_library.gd")
const Preview := preload("res://addons/GDDraw/gddraw_material_preview.gd")
const Session := preload("res://addons/GDDraw/gddraw_layer_session.gd")
const Document := preload("res://addons/GDDraw/gddraw_layer_document.gd")
var assertions := 0
var failures := 0

func _initialize() -> void: _run.call_deferred()

func check(value: bool, message: String) -> void:
	assertions += 1
	if not value:
		failures += 1
		push_error(message)

func solid(size: Vector2i, color: Color, format := Image.FORMAT_RGBA8) -> Image:
	var result := Image.create_empty(size.x, size.y, false, format)
	result.fill(color)
	return result

func _run() -> void:
	import_and_discovery()
	preview_parity()
	await tools_workflow()
	print("Material tools: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)

func import_and_discovery() -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.5, 0.7, 0.9, 0.2)
	material.roughness = 0.6
	material.metallic = 0.8
	material.uv1_scale = Vector3(2, -3, 1)
	material.uv1_offset = Vector3(0.1, -0.2, 0)
	material.texture_repeat = false
	var input := solid(Vector2i(2, 3), Color(0.2, 0.4, 0.6, 0.5))
	material.albedo_texture = ImageTexture.create_from_image(input)
	material.roughness_texture = material.albedo_texture
	material.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	material.metallic_texture = material.albedo_texture
	material.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_ALPHA
	var resolved := Library.resolve(material)
	check(resolved.ok, "supported StandardMaterial3D resolves")
	if not resolved.ok: return
	var source = resolved.source
	check(source.get_image_copy(&"roughness").get_format() == Image.FORMAT_R8, "scalar maps become independent R8 data")
	check(absf(source.sample(&"roughness", Vector2.ZERO, false).r - 0.24) < 0.006, "roughness selector and factor resolved")
	check(absf(source.sample(&"metallic", Vector2.ZERO, false).r - 0.4) < 0.006, "metallic alpha selector and factor resolved")
	var expected := (input.get_pixel(0, 0).srgb_to_linear() * material.albedo_color.srgb_to_linear()).linear_to_srgb()
	check(absf(source.sample(&"albedo", Vector2.ZERO, false).r - expected.r) < 0.006, "albedo tint resolves in linear space")
	check(source.sample(&"albedo", Vector2.ZERO, false).a == 1, "opaque source alpha does not become coverage")
	check(resolved.scale == Vector2(2, -3) and resolved.offset.is_equal_approx(Vector2(0.1, -0.2)) and not resolved.repeat, "UV placement preserved")
	var frozen: String = source.get_fingerprint()
	material.roughness = 0
	material.albedo_texture.set_image(solid(Vector2i(2, 3), Color.BLACK))
	check(source.get_fingerprint() == frozen and source.sample(&"roughness", Vector2.ZERO, false).r > 0.2, "library edits cannot change an existing snapshot")
	for feature in ["normal_enabled", "ao_enabled", "heightmap_enabled", "emission_enabled"]:
		var supported := StandardMaterial3D.new()
		supported.set(feature, true)
		check(Library.resolve(supported).ok, "supported channel without a map uses its default: " + feature)
	for feature in ["clearcoat_enabled", "detail_enabled", "uv1_triplanar", "vertex_color_use_as_albedo"]:
		var unsupported := StandardMaterial3D.new()
		unsupported.set(feature, true)
		check(not Library.resolve(unsupported).ok, "reject unsupported feature " + feature)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	check(not Library.resolve(material).ok, "transparent material rejected")
	check(not Library.resolve(ShaderMaterial.new()).ok, "shader material rejected")
	var directory := "res://.material-library-%d" % Time.get_ticks_usec()
	DirAccess.make_dir_absolute(directory)
	var path := directory.path_join("sample.tres")
	check(ResourceSaver.save(StandardMaterial3D.new(), path) == OK, "save library fixture")
	var library := Library.new()
	library.scan(directory)
	check(library.entries.size() == 1 and library.issues.is_empty(), "discover only the project material")
	check(not library.entries[0].has("source") and library.resolve_entry(0).ok, "library resolves texture data only when chosen")
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(directory)
	library.scan(directory)
	check(library.entries.is_empty(), "missing library adds no default materials")
	library.scan("res://../outside")
	check(not library.issues.is_empty(), "reject non-project traversal")

func preview_parity() -> void:
	var session := Session.new()
	session.initialize_2d(Vector2i(17, 13))
	var target = session.get_active_target()
	var group: String = target.add_group("Group")
	var map := solid(Vector2i(3, 2), Color.RED)
	map.set_pixel(1, 1, Color.BLUE)
	var mask := solid(target.size, Color(0.5, 0, 0), Image.FORMAT_R8)
	var payload = Payload.create(Source.create(Color.WHITE, 0.3, 0.7, {"albedo": map}), mask)
	payload.uv_scale = Vector2(-2, 3)
	payload.uv_offset = Vector2(0.13, -0.5)
	var id: String = target.add_material_layer(payload, group)
	target.set_node_opacity(id, 0.7)
	target.set_node_opacity(group, 0.6)
	var preview := Preview.new()
	var reference: Dictionary = target.composite_channels()
	for channel in Source.CHANNELS:
		var result: Image = preview.composite(target, Rect2i(Vector2i.ZERO, target.size), channel)
		result.convert(reference[channel].get_format())
		check(result.get_data() == reference[channel].get_data(), "cached preview matches reference: " + str(channel))
	var sampled := Preview.samples
	preview.composite(target, Rect2i(Vector2i(2, 3), Vector2i(5, 5)), &"albedo")
	check(Preview.samples == sampled, "bounded region reuses sampled source tile")
	var workspace := Preview.workspace(mask)
	workspace.set_pixel(4, 5, Color(1, 1, 1, 0.1))
	var live := preview.composite(target, Rect2i(Vector2i.ZERO, target.size), &"albedo", id, workspace)
	target.replace_material_coverage(id, Preview.coverage(workspace))
	check(live.get_data() == target.composite().get_data(), "live mask preview equals committed albedo")
	check(Preview.samples == sampled, "coverage changes do not resample source")
	check(Preview._bytes <= Preview.MAX_CACHE_BYTES, "cache respects global memory bound")
	check(Preview.coverage(Preview.workspace(mask)).get_data() == mask.get_data(), "mask/workspace bytes round trip")
	workspace.set_pixel(1, 1, Color.TRANSPARENT)
	workspace.set_pixel(15, 11, Color.TRANSPARENT)
	check(target.paint_material_coverage(id, workspace, Rect2i(1, 1, 1, 1)), "regional coverage commit")
	check(target.find_node(id).material_payload.get_coverage_copy().get_pixel(15, 11).r > 0, "regional commit preserves coverage outside its area")
	check(target.composite().get_data() == target.composite_channels().albedo.get_data(), "regional commit cache matches reference")

func stroke(dock, pixel: Vector2i, erase := false, cancel := false) -> void:
	var canvas = dock._canvas
	dock._select_tool(canvas.ToolMode.ERASER if erase else canvas.ToolMode.BRUSH)
	check(dock._prepare_drawing_layer(canvas.active_tool), "prepare material stroke")
	check(canvas.editing_enabled and canvas.material_coverage_mode, "coverage workspace is editable")
	canvas._begin_live_stroke_state()
	canvas._stroke_start_image = canvas.get_image_copy()
	canvas._begin_stroke_coverage()
	canvas._stamp(pixel)
	canvas._refresh_texture()
	if cancel: canvas._cancel_stroke()
	else: canvas._end_stroke()
	dock._finish_auto_layer_if_idle()

func tools_workflow() -> void:
	var dock = load("res://tests/material_test_dock.gd").new()
	root.add_child(dock)
	for frame in range(5): await process_frame
	dock._layer_session.initialize_2d(Vector2i(8, 6))
	dock._sync_canvas_to_active_layer()
	var canvas = dock._canvas
	canvas.brush_size = 1
	canvas.pixel_perfect = true
	canvas.brush_color = Color(0, 0, 0, 0) # Material strength is independent of color alpha.
	canvas.alpha_lock = true # Coverage edits must not inherit Color alpha-lock.
	dock._panel_host.activate_panel("palettes")
	dock._material_panel._choose(1)
	check(dock._material_mode and dock._panel_host.is_panel_open("palettes") and dock._panel_host.is_panel_open("materials"), "independent Palettes and Materials panels")
	stroke(dock, Vector2i(2, 2))
	var target = dock._layer_session.get_active_target()
	var node = target.get_selected_layer()
	var id: String = node.id
	check(node.is_material_layer() and node.material_payload.get_coverage_copy().get_pixel(2, 2).r == 1, "brush paints actual material coverage")
	check(node.material_payload.get_source().get_value(&"metallic") == 1, "painted material retains metallic")
	check(target.get_paint_layer_count() == 2, "first stroke creates one material layer")
	canvas.material_strength = 0.4
	stroke(dock, Vector2i(1, 1))
	check(absf(target.find_node(id).material_payload.get_coverage_copy().get_pixel(1, 1).r - 0.4) < 0.006, "coverage strength adds partial coverage")
	stroke(dock, Vector2i(1, 1), true)
	check(absf(target.find_node(id).material_payload.get_coverage_copy().get_pixel(1, 1).r - 0.24) < 0.006, "eraser strength reduces existing coverage")
	canvas.material_strength = 1
	stroke(dock, Vector2i(3, 2))
	check(target.get_paint_layer_count() == 2 and target.selected_layer_id == id, "same source continues selected layer")
	dock._undo()
	target = dock._layer_session.get_active_target()
	check(target.find_node(id).material_payload.get_coverage_copy().get_pixel(3, 2).r == 0 and target.find_node(id).material_payload.get_coverage_copy().get_pixel(2, 2).r == 1, "undo affects just the last stroke")
	dock._redo()
	target = dock._layer_session.get_active_target()
	check(target.find_node(id).material_payload.get_coverage_copy().get_pixel(3, 2).r == 1, "redo restores coverage")
	stroke(dock, Vector2i(2, 2), true)
	check(target.find_node(id).material_payload.get_coverage_copy().get_pixel(2, 2).r == 0, "material eraser removes coverage")
	var reference: String = dock._layer_session._make_layered_fingerprint()
	stroke(dock, Vector2i(5, 2), false, true)
	check(dock._layer_session._make_layered_fingerprint() == reference, "cancel restores exact material artwork")
	dock._material_panel._choose(0)
	stroke(dock, Vector2i(4, 2), false, true)
	target = dock._layer_session.get_active_target()
	check(target.get_paint_layer_count() == 2, "canceled new-material stroke removes its new layer")
	stroke(dock, Vector2i(4, 2))
	target = dock._layer_session.get_active_target()
	check(target.get_paint_layer_count() == 3, "different material creates a separate layer")
	var new_id: String = target.selected_layer_id
	var mask: PackedByteArray = target.find_node(new_id).material_payload.get_coverage_copy().get_data()
	dock._material_panel._choose(1)
	dock._replace_selected_material()
	check(target.find_node(new_id).material_payload.get_source().get_value(&"metallic") == 1 and target.find_node(new_id).material_payload.get_coverage_copy().get_data() == mask, "explicit replacement preserves coverage")
	dock._undo()
	target = dock._layer_session.get_active_target()
	check(target.find_node(new_id).material_payload.get_source().get_value(&"metallic") == 0, "replacement is undoable")
	dock._set_material_channel(&"metallic")
	var output: Image = dock._get_canvas_output_image()
	check(output.get_data() == target.composite().get_data(), "channel preview cannot become PNG output")
	check(canvas.get_display_image_reference().get_pixel(3, 2).r == 1, "metallic preview shows channel data")
	stroke(dock, Vector2i(5, 2))
	check(target.find_node(new_id).material_payload.get_coverage_copy().get_pixel(5, 2).r == 1, "painting while viewing metallic still edits shared coverage")
	dock._set_material_channel(&"albedo")
	canvas._has_selection = true
	canvas._selection_rect = Rect2i(0, 0, 1, 1)
	stroke(dock, Vector2i(6, 2))
	target = dock._layer_session.get_active_target()
	check(target.find_node(new_id).material_payload.get_coverage_copy().get_pixel(6, 2).r == 0, "selection clips coverage")
	check(canvas._has_selection and canvas._selection_rect == Rect2i(0, 0, 1, 1), "selection survives no-op rollback")
	canvas._selection_rect = Rect2i(0, 0, 2, 2)
	canvas._selection_mask = solid(Vector2i(2, 2), Color.TRANSPARENT)
	canvas._selection_mask.set_pixel(1, 1, Color.WHITE)
	stroke(dock, Vector2i(0, 0))
	target = dock._layer_session.get_active_target()
	check(target.find_node(new_id).material_payload.get_coverage_copy().get_pixel(0, 0).r == 0, "lasso mask clips coverage inside its bounding rectangle")
	canvas._clear_selection()
	target.set_node_locked(new_id, true)
	check(not dock._prepare_drawing_layer(canvas.ToolMode.BRUSH), "locked material rejects strokes")
	target.set_node_locked(new_id, false)
	# Fill samples visible albedo, not the empty mask or the selected preview channel.
	dock._layer_session.initialize_2d(Vector2i(8, 6))
	target = dock._layer_session.get_active_target()
	var background := solid(target.size, Color.BLUE)
	background.fill_rect(Rect2i(0, 0, 4, 6), Color.RED)
	target.set_selected_layer_image(background)
	dock._sync_canvas_to_active_layer()
	dock._material_panel._choose(1)
	dock._select_tool(canvas.ToolMode.FILL)
	canvas.fill_tolerance = 0
	check(dock._prepare_drawing_layer(canvas.ToolMode.FILL), "prepare material fill")
	var previous: Image = canvas.get_image_copy()
	check(canvas._flood_fill(Vector2i(1, 1), Color.TRANSPARENT), "material fill changes coverage")
	canvas._refresh_texture()
	canvas.stroke_committed.emit(previous)
	target = dock._layer_session.get_active_target()
	var fill_mask: Image = target.get_selected_layer().material_payload.get_coverage_copy()
	check(fill_mask.get_pixel(2, 3).r == 1 and fill_mask.get_pixel(6, 3).r == 0, "fill uses visible albedo boundary")
	dock._select_tool(canvas.ToolMode.BRUSH)
	for frame in range(2): await process_frame
	var pointer: Vector2 = canvas._image_pixel_center_to_local(Vector2i(6, 3))
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = pointer
	canvas._gui_input(press)
	check(canvas._is_drawing, "real canvas pointer press starts material stroke")
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.position = pointer
	canvas._gui_input(release)
	fill_mask = target.get_selected_layer().material_payload.get_coverage_copy()
	check(fill_mask.get_pixel(6, 3).r == 1 and not canvas.material_coverage_mode, "pointer release commits material coverage")
	var path := "res://.material-tools-%d.gddraw" % Time.get_ticks_usec()
	check(Document.save_session(dock._layer_session, path).ok, "painted material saves")
	var reopened := Session.new()
	check(Document.load_into_session(path, reopened).ok, "painted material reopens")
	check(reopened.get_active_target().get_selected_layer().material_payload.get_coverage_copy().get_data() == fill_mask.get_data(), "painted coverage survives persistence")
	DirAccess.remove_absolute(path)
	dock._layer_session.session_kind = "3d"
	check(not dock._prepare_drawing_layer(canvas.ToolMode.BRUSH), "3D material painting requires validated scene bindings")
	dock._layer_session.session_kind = "2d"
	dock._set_material_mode(false)
	check(not canvas.material_coverage_mode and dock._color_set.visible, "Color controls restored")
	dock.free()
	for frame in range(3): await process_frame
