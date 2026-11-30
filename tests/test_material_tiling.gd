extends "res://tests/test_material_3d.gd"
const Export := preload("res://addons/GDDraw/gddraw_material_export.gd")
const Overlay := preload("res://addons/GDDraw/gddraw_uv_overlay.gd")

func _run() -> void:
	canvas_wrapping()
	seam_connectivity()
	await tiled_workflow()
	print("Material tiling: %d assertions, %d failures" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)

func coverage_canvas(side := 32):
	var canvas := Canvas.new()
	canvas.set_image(Image.create_empty(side, side, false, Image.FORMAT_RGBA8))
	canvas.material_coverage_mode = true
	canvas.active_tool = Canvas.ToolMode.BRUSH
	canvas.brush_size = 1
	canvas.pixel_perfect = true
	canvas.brush_touch_pixels = true
	return canvas

func canvas_wrapping() -> void:
	var canvas = coverage_canvas()
	canvas.begin_uv_triangle_stroke(Vector2(0.97, 0.2), PackedVector2Array(), null, true)
	canvas.continue_uv_triangle_stroke(Vector2(1.065, 0.2), PackedVector2Array(), true, true)
	canvas.end_uv_triangle_stroke()
	for x in range(32):
		check((canvas._image.get_pixel(x, 6).a > 0) == (x in [31, 0, 1, 2]), "wrapped line writes only seam-adjacent pixels: %d" % x)
	check(canvas.material_dirty_rect.position.x == 0 and canvas.material_dirty_rect.end.x == 32, "both sides participate in dirty region")
	canvas.active_tool = Canvas.ToolMode.ERASER
	canvas.begin_uv_triangle_stroke(Vector2(-0.01, 0.2), PackedVector2Array(), null, true)
	canvas.end_uv_triangle_stroke()
	check(canvas._image.get_pixel(31, 6).a == 0, "negative repeated UV erases correct texel")
	canvas.free()
	canvas = coverage_canvas(8)
	canvas.brush_size = 3
	canvas.material_texture_repeat = true
	canvas._stamp(Vector2i.ZERO)
	check(canvas._image.get_pixel(7, 7).a == 1 and canvas._image.get_pixel(1, 1).a == 1 and canvas._image.get_pixel(4, 4).a == 0, "flat Material brush wraps footprint across both axes")
	canvas.free()
	canvas = coverage_canvas(8)
	canvas.brush_size = 3
	canvas._has_selection = true
	canvas._selection_rect = Rect2i(7, 0, 1, 8)
	canvas.begin_uv_triangle_stroke(Vector2(0, 0.5), PackedVector2Array(), null, true)
	canvas.end_uv_triangle_stroke()
	check(canvas._image.get_pixel(7, 4).a == 1 and canvas._image.get_pixel(0, 4).a == 0, "selection clips wrapped destination pixels")
	canvas.free()
	canvas = coverage_canvas(8)
	canvas.brush_size = 24
	canvas.material_strength = 0.5
	canvas.stroke_overlap_enabled = true
	canvas.begin_uv_triangle_stroke(Vector2.ZERO, PackedVector2Array(), null, true)
	canvas.end_uv_triangle_stroke()
	var bytes: PackedByteArray = canvas._image.get_data()
	for offset in range(3, bytes.size(), 4): check(absf(bytes[offset] / 255.0 - 0.5) < 0.005, "oversized footprint applies coverage once per texel")
	canvas.free()
	canvas = coverage_canvas(16)
	canvas.brush_size = 5
	canvas.pixel_perfect = false
	canvas.brush_hardness = 0.2
	canvas.begin_uv_triangle_stroke(Vector2(0, 0.5), PackedVector2Array(), null, true)
	canvas.end_uv_triangle_stroke()
	check(canvas._image.get_pixel(15, 8).a > 0 and canvas._image.get_pixel(15, 8).a < 1 and canvas._image.get_pixel(8, 8).a == 0, "soft brush keeps falloff across wrapped edge")
	canvas.free()
	canvas = coverage_canvas(8)
	canvas.brush_touch_pixels = false
	canvas.brush_size = 3
	var triangle := PackedVector2Array([Vector2(1, 0), Vector2(2, 0), Vector2(1, 1)])
	canvas.begin_uv_triangle_stroke(Vector2(1.05, 0.1), triangle, null, true)
	canvas.end_uv_triangle_stroke()
	check(canvas._image.get_pixel(0, 0).a == 1 and canvas._image.get_pixel(6, 6).a == 0, "triangle clipping uses unwrapped triangle coordinates")
	canvas.free()
	for repeats in [false, true]:
		canvas = coverage_canvas(8)
		var reference := Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
		reference.fill(Color.BLUE)
		reference.fill_rect(Rect2i(0, 0, 1, 8), Color.RED)
		reference.fill_rect(Rect2i(7, 0, 1, 8), Color.RED)
		canvas.material_fill_reference = reference
		canvas.fill_tolerance = 0
		canvas.active_tool = Canvas.ToolMode.FILL
		canvas.begin_uv_triangle_stroke(Vector2(0.01, 0.2), PackedVector2Array(), null, repeats)
		check(canvas._image.get_pixel(0, 1).a == 1 and (canvas._image.get_pixel(7, 1).a == 1) == repeats and canvas._image.get_pixel(4, 1).a == 0, "Fill connects opposite edges only when repeat is enabled")
		check(not canvas._uv_stroke_repeat, "single-click repeat state cleared")
		canvas.free()
	var overlay := Overlay.texture_overlay([PackedVector2Array([Vector2(0.9, 0.2), Vector2(1.1, 0.2)])], PackedVector2Array(), Vector2.ONE, Vector2.ZERO, true)
	check(overlay.edges.size() == 2 and overlay.edges[0][1].is_equal_approx(Vector2(1, 0.2)) and overlay.edges[1][0].is_equal_approx(Vector2(0, 0.2)), "UV overlay splits seam without a false diagonal")
	var pieces := Overlay.tiled_triangle(PackedVector2Array([Vector2(-0.2, 0.2), Vector2(0.2, 0.2), Vector2(0.2, 0.7)]))
	check(pieces.size() == 2, "linked island overlay clips into both repeated tiles")
	for polygon in pieces:
		for uv in polygon: check(uv.x >= -0.00001 and uv.x <= 1.00001 and uv.y >= -0.00001 and uv.y <= 1.00001, "island polygon stays within texture")

func seam_connectivity() -> void:
	var dock = InputDock.new()
	dock._canvas = coverage_canvas()
	var a := {"target_id": "a", "binding_key": "a", "preview_id": "a", "surface_index": 0, "triangle_index": 0, "texture_repeat": true, "texture_uv": Vector2(0.98, 0.2), "triangle_positions": PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP]), "texture_triangle_uvs": PackedVector2Array([Vector2(1, 0), Vector2(1, 1), Vector2(0, 0)])}
	var b: Dictionary = a.duplicate(true)
	b.triangle_index = 1
	b.texture_uv = Vector2(0.02, 0.2)
	b.triangle_positions = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.DOWN])
	b.texture_triangle_uvs = PackedVector2Array([Vector2(0, 0), Vector2(0, 1), Vector2(1, 0)])
	check(dock._should_connect_3d_stroke_hits(a, b) and dock._3d_stroke_uv_shift(a, b) == Vector2(-1, 0), "integer-shifted shared UV edge connects across tiles")
	dock._canvas.brush_touch_pixels = false
	a.texture_uv = Vector2(0.9, 0.2)
	b.texture_uv = Vector2(0.1, 0.2)
	dock._canvas.begin_uv_triangle_stroke(a.texture_uv, a.texture_triangle_uvs, null, true)
	dock._paint_3d_last_stroke_hit = a
	dock._continue_3d_canvas_stroke(b)
	dock._canvas.end_uv_triangle_stroke()
	check(dock._canvas._image.get_pixel(31, 6).a == 1 and dock._canvas._image.get_pixel(0, 6).a == 1 and dock._canvas._image.get_pixel(16, 6).a == 0, "triangle-clipped seam stroke covers both neighboring charts without a middle bridge")
	b.texture_triangle_uvs[1] = Vector2(0.2, 1)
	check(not dock._should_connect_3d_stroke_hits(a, b), "unrelated UV chart cannot bridge through texture")
	b = a.duplicate(true)
	b.binding_key = "other"
	check(not dock._should_connect_3d_stroke_hits(a, b), "repeat does not connect different objects")
	var negative_uvs := PackedVector2Array([Vector2(-2, -2), Vector2(-1, -2), Vector2(-2, -1)])
	var arrays: Array = mesh(texture(32)).surface_get_arrays(0)
	arrays[Mesh.ARRAY_TEX_UV] = negative_uvs
	var negative_mesh := ArrayMesh.new()
	negative_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var cache = load("res://addons/GDDraw/gddraw_mesh_paint_cache.gd").new()
	cache.build(negative_mesh)
	var query: Dictionary = cache.query_texture_uv_candidates(Vector2(0.2, 0.2), Vector2.ONE, Vector2.ZERO, true, Vector2.ZERO)
	check(query.candidates.size() == 1 and not cache.make_uv_hit(query.candidates[0].triangle_id, query.candidates[0].uv).is_empty(), "native negative mesh UVs resolve through repeated hover query")
	check(dock._get_3d_preview_uv_on_triangle(Vector2(-1.8, -1.8), negative_uvs[0], negative_uvs[1], negative_uvs[2], Vector2i(32, 32)).is_finite(), "negative mesh UV is a valid hover location")
	check(cache.query_texture_uv_candidates(Vector2(0.2, 0.2), Vector2(10000, 10000), Vector2.ZERO, true, Vector2.ZERO).truncated, "extreme linked hover work is bounded")
	dock._canvas.free()
	dock._canvas = null
	dock.free()

func tiled_workflow() -> void:
	var source := Node3D.new()
	source.name = "TiledObjects"
	root.add_child(source)
	for i in range(2):
		var object := MeshInstance3D.new()
		object.name = "Object%d" % i
		object.position.x = i * 5
		object.mesh = mesh(texture(32))
		var material: StandardMaterial3D = object.get_active_material(0)
		material.uv1_scale = Vector3(2 if i == 0 else -2, 2, 1)
		material.uv1_offset = Vector3(0 if i == 0 else -1, 0, 0)
		material.roughness = 0.6
		material.metallic = 0.25
		source.add_child(object)
	var dock = InputDock.new()
	root.add_child(dock)
	await process_frame
	dock._begin_3d_layer_session(Discovery.new().discover([source], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	dock._on_view_mode_selected(1)
	await process_frame
	var entries: Array = dock._texture_3d_layer_coordinator.get_preview_entries()
	var a: Dictionary = entries[0]
	var b: Dictionary = entries[1]
	check(dock._paint_3d_material.texture_repeat, "active preview retains scene repeat")
	for preview in dock._paint_3d_context_material_by_target.values(): check(preview.texture_repeat, "inactive preview retains scene repeat")
	for entry in entries:
		check(Support.inspect_members(dock._texture_3d_layer_coordinator.target_members[entry.target_id]).ok, "tiling including negative UV placement accepted")
	dock._material_panel._choose(1)
	dock._set_material_mode(true)
	dock._canvas.brush_size = 1
	dock._canvas.brush_touch_pixels = true
	dock._canvas.pixel_perfect = true
	dock._canvas.active_tool = Canvas.ToolMode.BRUSH
	dock._history.clear()
	var first_hit := hit(dock, a, Vector2(0.45, 0.1))
	var next_hit := hit(dock, a, Vector2(0.55, 0.1))
	check(first_hit.texture_uv.is_equal_approx(Vector2(0.9, 0.2)) and next_hit.texture_uv.is_equal_approx(Vector2(1.1, 0.2)), "ray hits retain unwrapped transformed UV")
	check(dock._on_3d_paint_uv_started(first_hit), "tiled material brush starts")
	dock._on_3d_paint_uv_dragged(next_hit)
	dock._on_3d_paint_uv_dragged(hit(dock, b, Vector2(0.1, 0.1)))
	dock._on_3d_paint_uv_finished()
	check(dock._history._undo_stack.size() == 1, "cross-object repeated stroke remains one history action")
	check(channel(dock, a.target_id, &"metallic", Vector2(0.98, 0.2)).r > 0.99 and channel(dock, a.target_id, &"metallic", Vector2(0.02, 0.2)).r > 0.99, "stroke paints both sides of texture seam")
	check(absf(channel(dock, a.target_id, &"metallic", Vector2(0.5, 0.2)).r - 0.25) < 0.005, "stroke does not bridge through texture middle")
	check(channel(dock, b.target_id, &"metallic", Vector2(0.8, 0.2)).r > 0.99, "negative scale and offset paint wrapped texel")
	dock._undo()
	check(not dock._layer_session.get_target(a.target_id).binding.get("material_surface", false) and not dock._layer_session.get_target(b.target_id).binding.get("material_surface", false), "undo restores all unconverted tiled surfaces")
	dock._redo()
	check(channel(dock, a.target_id, &"metallic", Vector2(0.02, 0.2)).r > 0.99, "redo restores wrapped coverage")
	dock._canvas.active_tool = Canvas.ToolMode.ERASER
	dock._canvas.brush_size = 3
	dock._on_3d_paint_uv_started(hit(dock, a, Vector2(0.5, 0.1)))
	dock._on_3d_paint_uv_finished()
	check(absf(channel(dock, a.target_id, &"metallic", Vector2(0.98, 0.2)).r - 0.25) < 0.005 and absf(channel(dock, a.target_id, &"metallic", Vector2(0.02, 0.2)).r - 0.25) < 0.005, "eraser footprint restores both texture edges")
	dock._undo()
	dock._on_3d_paint_uv_started(hit(dock, a, Vector2(0.5, 0.1)))
	dock._resolve_3d_brush_gesture(true)
	check(channel(dock, a.target_id, &"metallic", Vector2(0.02, 0.2)).r > 0.99, "cancel restores wrapped pixels")
	var cache = dock._paint_3d_mesh_cache
	var queries: Dictionary = cache.query_texture_uv_candidates(Vector2(0.2, 0.2), Vector2(-2, 2), Vector2(-1, 0), true, Vector2.ZERO)
	check(not queries.candidates.is_empty(), "linked hover searches repeated negative texture placements")
	var hover: Dictionary = dock._find_3d_paint_hit_from_uv(Vector2(0.02, 0.2))
	check(not hover.is_empty() and is_equal_approx(fposmod(hover.texture_uv.x, 1.0), 0.02), "linked 2D hover resolves a repeated 3D texture coordinate")
	dock._on_view_mode_selected(0)
	dock._select_tool(Canvas.ToolMode.BRUSH)
	await process_frame
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = dock._canvas._image_pixel_center_to_local(Vector2i(0, 20))
	event.pressed = true
	dock._canvas._gui_input(event)
	event.pressed = false
	dock._canvas._gui_input(event)
	check(channel(dock, a.target_id, &"metallic", Vector2(0.98, 0.64)).r > 0.99 and channel(dock, a.target_id, &"metallic", Vector2(0.02, 0.64)).r > 0.99, "flat texture GUI stroke wraps the same material coverage")
	var target = dock._layer_session.get_target(a.target_id)
	var before: Dictionary = target.composite_channels()
	var fixture := "res://material_tiling_fixture/run_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(fixture)
	check(Document.save_session(dock._layer_session, fixture + "/tiled.gddraw").ok, "tiled artwork saves")
	var reopened = dock._layer_session.get_script().new()
	check(Document.load_into_session(fixture + "/tiled.gddraw", reopened).ok and reopened.get_target(a.target_id).binding.material_texture_repeat, "archive restores repeat behavior")
	var coordinator := Coordinator.new()
	check(coordinator.restore_session(reopened, null, source).status == "ok", "tiled original scene reattaches")
	coordinator.clear()
	var members: Array = dock._texture_3d_layer_coordinator.target_members[a.target_id]
	var pending := Export.write_textures(target, fixture + "/tiled.tres", members)
	check(pending.status == "ok", "tiled material exports")
	var textures := {}
	for name in Export.CHANNELS:
		check(pending.images[name].get_data() == before[name].get_data(), "export keeps one texture tile: " + str(name))
		textures[name] = ImageTexture.create_from_image(pending.images[name])
	check(Export.finish(target, members, pending, textures).status == "ok", "tiled export assigns")
	var exported: StandardMaterial3D = source.get_child(0).get_active_material(0)
	check(exported.texture_repeat and exported.uv1_scale == Vector3(2, 2, 1), "assigned material retains repeat and original UV transform")
	dock.free()
	source.free()
	await process_frame
