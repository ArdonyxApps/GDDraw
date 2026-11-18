extends "res://tests/test_material_performance.gd"

class MixedDock extends InputDock:
	var full_composites := 0
	func _compose_active_layer_for_canvas(editable_image: Image) -> Image:
		full_composites += 1
		return super._compose_active_layer_for_canvas(editable_image)

func _run() -> void:
	await mixed_document(64)
	if "--mixed-benchmark" in OS.get_cmdline_user_args(): await mixed_document(4096)
	print("Mixed painting: %d assertions, %d failures" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)

func verify_channels(dock, label: String) -> void:
	var target = dock._layer_session.get_active_target()
	var expected: Dictionary = target.composite_channels()
	var actual: Dictionary = dock._material_surface_channels(target)
	for name in Source.CHANNELS:
		var pixels: Image = actual[name].image
		if pixels.get_size() == Vector2i.ONE and expected[name].get_size() != Vector2i.ONE:
			var expanded := Image.create_empty(expected[name].get_width(), expected[name].get_height(), false, pixels.get_format())
			expanded.fill(pixels.get_pixel(0, 0))
			pixels = expanded
		check(pixels.get_data() == expected[name].get_data(), label + ": " + str(name))

func mixed_document(side: int) -> void:
	var source := MeshInstance3D.new()
	source.mesh = mesh(texture(side))
	root.add_child(source)
	var dock := MixedDock.new()
	root.add_child(dock)
	await process_frame
	dock._begin_3d_layer_session(Discovery.new().discover([source], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	dock._on_view_mode_selected(1)
	var binding: Dictionary = dock._texture_3d_layer_coordinator.get_preview_entries()[0]
	var counter := CountingPreview.new()
	dock._material_preview = counter
	dock._canvas.brush_size = 96 if side == 4096 else 4
	dock._canvas.brush_touch_pixels = true
	dock._canvas.pixel_perfect = true
	var detail := Image.create_empty(7, 5, false, Image.FORMAT_RGBA8)
	detail.fill(Color(0.7, 0.3, 1))
	var scalar := detail.duplicate()
	scalar.convert(Image.FORMAT_R8)
	dock._material_panel.library.entries[1].source = Source.create(Color(0.4, 0.7, 0.2), 0.2, 0.8, {&"normal": Source.NormalMap.prepare(detail), &"ao": scalar, &"heightmap": scalar})
	var material_ids := []
	for index in [0, 1]:
		dock._material_panel._choose(index)
		dock._set_material_mode(true)
		counter.scalar_regions.clear()
		dock.full_composites = 0
		var start := Time.get_ticks_usec()
		check(dock._on_3d_paint_uv_started(hit(dock, binding, Vector2(0.15 + index * 0.15, 0.15))), "material start")
		var press_ms := (Time.get_ticks_usec() - start) / 1000.0
		dock._sync_3d_paint_texture()
		if index == 1:
			check(dock.full_composites == 0, "new empty material retains displayed composite")
			for region in counter.scalar_regions: check(region.size != Vector2i(side, side), "new material updates only dab region")
		dock._on_3d_paint_uv_finished()
		material_ids.append(dock._layer_session.get_active_target().selected_layer_id)
		print("Mixed ", side, " material ", index, " press_ms=", press_ms)
	if side == 64: verify_channels(dock, "two materials")
	var target = dock._layer_session.get_active_target()
	var preview_mesh = dock._paint_3d_mesh
	var roughness = dock._paint_3d_material.roughness_texture
	counter.scalar_regions.clear()
	# Repeating a fully opaque dab changes nothing and must not restore/rebuild.
	var cached_workspace: Image = dock._material_workspace_cache.get("image")
	dock._on_3d_paint_uv_started(hit(dock, binding, Vector2(0.3, 0.15)))
	check(cached_workspace != null and dock._canvas._image == cached_workspace, "repeat stroke reuses committed coverage workspace")
	check(dock._material_workspace_cache.is_empty(), "mutable workspace is removed from cache during stroke")
	dock._on_3d_paint_uv_finished()
	check(dock._layer_session.get_active_target() == target, "unchanged material dab retains target")
	check(dock._paint_3d_mesh == preview_mesh, "unchanged material dab retains geometry")
	check(counter.scalar_regions.is_empty(), "unchanged material dab retains channels")
	if side == 64: verify_channels(dock, "unchanged material")
	dock._set_material_mode(false)
	dock._canvas.brush_color = Color.RED
	for erasing in [false, true]:
		dock._canvas.active_tool = Canvas.ToolMode.ERASER if erasing else Canvas.ToolMode.BRUSH
		counter.scalar_regions.clear()
		dock.full_composites = 0
		var start := Time.get_ticks_usec()
		check(dock._on_3d_paint_uv_started(hit(dock, binding, Vector2(0.3, 0.15))), "color/eraser start")
		var press_ms := (Time.get_ticks_usec() - start) / 1000.0
		dock._sync_3d_paint_texture()
		var drags := []
		for step in 6:
			start = Time.get_ticks_usec()
			dock._on_3d_paint_uv_dragged(hit(dock, binding, Vector2(0.3 + (step + 1) * 2.0 / side, 0.15)))
			dock._sync_3d_paint_texture()
			drags.append((Time.get_ticks_usec() - start) / 1000.0)
			await process_frame
		check(dock._paint_3d_material.albedo_texture == dock._canvas.get_display_texture_reference(), "color shares canvas upload")
		check(dock._paint_3d_material.roughness_texture == roughness, "color retains surface texture allocation")
		start = Time.get_ticks_usec()
		dock._on_3d_paint_uv_finished()
		print("Mixed ", side, " erasing=", erasing, " press_ms=", press_ms, " release_ms=", (Time.get_ticks_usec() - start) / 1000.0, " updates=", stats(drags))
		check(counter.scalar_regions.is_empty(), "color and eraser never recompose surface channels")
		check(dock.full_composites == 0, "color and eraser use dirty composite regions")
		if side == 64: verify_channels(dock, "color/eraser committed")
	if side == 64:
		dock._undo()
		verify_channels(dock, "undo eraser")
		dock._redo()
		verify_channels(dock, "redo eraser")
		dock._canvas.active_tool = Canvas.ToolMode.BRUSH
		var before: PackedByteArray = dock._layer_session.get_active_target().composite().get_data()
		dock._on_3d_paint_uv_started(hit(dock, binding, Vector2(0.2, 0.4)))
		dock._sync_3d_paint_texture()
		dock._resolve_3d_brush_gesture(true)
		check(dock._layer_session.get_active_target().composite().get_data() == before, "cancel restores mixed document")
		verify_channels(dock, "cancel color")
		target = dock._layer_session.get_active_target()
		var export = preload("res://addons/GDDraw/gddraw_material_export.gd")
		var key: String = export.surface_preview_key(target)
		target.set_node_visible(material_ids[1], false)
		check(export.surface_preview_key(target) != key, "material visibility invalidates surface key")
		verify_channels(dock, "hidden material")
		target.set_node_visible(material_ids[1], true)
		var group: String = target.group_nodes([material_ids[0], material_ids[1]])
		key = export.surface_preview_key(target)
		target.set_node_opacity(group, 0.5)
		check(export.surface_preview_key(target) != key, "parent opacity invalidates surface key")
		verify_channels(dock, "group opacity")
		key = export.surface_preview_key(target)
		target.replace_material_source(material_ids[1], Source.create(Color.BLUE, 0.9, 0.1))
		check(export.surface_preview_key(target) != key, "source replacement invalidates surface key")
		verify_channels(dock, "source replacement")
		var material_node = target.find_node(material_ids[1])
		var stale_workspace: Image = dock._material_workspace_cache.get("image")
		var workspace: Image = dock._take_material_workspace(target, material_node)
		check(workspace != stale_workspace, "changed payload rejects cached coverage workspace")
		check(MaterialPreview.coverage(workspace).get_data() == material_node.material_payload.get_coverage_copy().get_data(), "rebuilt coverage matches changed payload")
	dock.queue_free()
	source.queue_free()
	await process_frame
