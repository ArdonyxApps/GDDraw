extends "res://tests/test_cross_object_gesture.gd"

const Support := preload("res://addons/GDDraw/gddraw_3d_material_support.gd")
const MaterialPreview := preload("res://addons/GDDraw/gddraw_material_preview.gd")
const Document := preload("res://addons/GDDraw/gddraw_layer_document.gd")
const Coordinator := preload("res://addons/GDDraw/gddraw_3d_layer_coordinator.gd")

func _run() -> void:
	primitive_geometry()
	await imported_surface_preview()
	await material_gesture(false)
	await material_gesture(true)
	print("3D materials: %d assertions, %d failures" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)

func primitive_geometry() -> void:
	var sphere := MeshInstance3D.new()
	sphere.mesh = SphereMesh.new()
	var material := StandardMaterial3D.new()
	material.albedo_texture = texture(32)
	sphere.mesh.material = material
	root.add_child(sphere)
	var surface = load("res://addons/GDDraw/gddraw_3d_surface_target.gd").new()
	check(surface.inspect(sphere).status == "ok", "built-in sphere geometry validates")
	check(surface.discover_material_slots().size() == 1, "built-in sphere material discovered")
	var overlay = load("res://addons/GDDraw/gddraw_uv_overlay.gd").new()
	check(not overlay.extract_from_mesh(sphere.mesh).vertices.is_empty(), "built-in sphere UV overlay extracted")
	var cache = load("res://addons/GDDraw/gddraw_mesh_paint_cache.gd").new()
	cache.build(sphere.mesh)
	check(cache.is_valid(), "built-in sphere supports ray and UV picking")
	sphere.free()

func channel(dock, id: String, name: StringName, uv: Vector2) -> Color:
	var target = dock._layer_session.get_target(id)
	return dock._material_surface_channels(target)[name].image.get_pixel(int(uv.x * target.size.x), int(uv.y * target.size.y))


func imported_surface_preview() -> void:
	var source := Node3D.new()
	root.add_child(source)
	var pixels := Image.create_empty(32, 32, false, Image.FORMAT_RGBA8)
	pixels.fill(Color(0.3, 0.6, 0.8))
	pixels.fill_rect(Rect2i(16, 0, 16, 32), Color(0.7, 0.2, 0.1))
	var original := StandardMaterial3D.new()
	original.albedo_texture = ImageTexture.create_from_image(pixels)
	original.albedo_color = Color(0.8, 0.9, 0.7)
	original.roughness = 0.45
	original.metallic = 0.85
	original.roughness_texture = texture(32)
	original.metallic_texture = original.roughness_texture
	original.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	original.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_ALPHA
	var detail := Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
	detail.fill(Color(0.7, 0.3, 0.9))
	original.normal_enabled = true
	original.normal_texture = ImageTexture.create_from_image(detail)
	original.normal_scale = 0.6
	original.ao_enabled = true
	original.ao_texture = original.normal_texture
	original.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	original.heightmap_enabled = true
	original.heightmap_texture = original.normal_texture
	original.heightmap_scale = 5
	original.heightmap_flip_texture = true
	var box := CSGBox3D.new()
	box.material = original
	source.add_child(box)
	var object := MeshInstance3D.new()
	object.mesh = mesh(original.albedo_texture)
	object.mesh.surface_set_material(0, original)
	object.position.x = 5
	source.add_child(object)
	var dock = InputDock.new()
	root.add_child(dock)
	await process_frame
	dock._begin_3d_layer_session(Discovery.new().discover([source], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	dock._on_view_mode_selected(1)
	await process_frame
	var target = dock._layer_session.get_active_target()
	check(target.composite().get_data() == pixels.get_data(), "fresh import retains original 2D albedo pixels")
	check(not target.binding.get("material_surface", false) and not dock._history.can_undo(), "previewing imported channels does not convert artwork or create history")
	check(not dock._texture_3d_layer_coordinator.is_dirty() and not dock._layer_session.is_layered_dirty(), "fresh material preview leaves save baselines clean")
	var previews: Array = [dock._paint_3d_material]
	previews.append_array(dock._paint_3d_context_material_by_target.values())
	check(previews.size() == 2, "CSG and mesh both have material previews")
	for preview in previews:
		check(preview.albedo_texture.get_image().get_data() == pixels.get_data() and preview.albedo_color == original.albedo_color, "active/context previews use imported albedo and tint")
		check(preview.roughness_texture == original.roughness_texture and preview.metallic_texture == original.metallic_texture, "active/context previews retain imported scalar maps before painting")
		check(is_equal_approx(preview.roughness, original.roughness) and is_equal_approx(preview.metallic, original.metallic), "active/context previews retain imported scalar factors")
		check(preview.roughness_texture_channel == original.roughness_texture_channel and preview.metallic_texture_channel == original.metallic_texture_channel, "active/context previews retain original map selectors")
		check(preview.specular_mode == original.specular_mode, "imported specular lighting available before painting")
		check(preview.normal_enabled and preview.normal_texture == original.normal_texture and is_equal_approx(preview.normal_scale, 0.6), "original normal map and strength retained on active/context preview")
		check(preview.ao_enabled and preview.ao_texture == original.ao_texture and preview.ao_texture_channel == BaseMaterial3D.TEXTURE_CHANNEL_GREEN, "original AO map and selector retained")
		check(preview.heightmap_enabled and preview.heightmap_texture == original.heightmap_texture and preview.heightmap_scale == 5 and preview.heightmap_flip_texture, "original height map, inversion and depth retained on active/context previews")
	dock._material_panel._choose(0)
	dock._set_material_mode(true)
	check(dock._paint_3d_material.albedo_texture.get_image().get_data() == pixels.get_data(), "choosing Matte white does not replace imported albedo")
	dock._material_panel._choose(1)
	dock._canvas.active_tool = Canvas.ToolMode.BRUSH
	dock._canvas.brush_size = 1
	dock._canvas.brush_touch_pixels = true
	dock._canvas.pixel_perfect = true
	var entry: Dictionary = dock._texture_3d_layer_coordinator.get_preview_entries()[0]
	check(dock._on_3d_paint_uv_started(hit(dock, entry, Vector2(0.125, 0.125))), "imported mapped material accepts first stroke")
	dock._on_3d_paint_uv_finished()
	check(dock._paint_3d_material.get_meta("gddraw_surface_channels", false), "first stroke switches preview to painted channel outputs")
	check(dock._paint_3d_material.normal_enabled and dock._paint_3d_material.normal_scale == 1.0 and dock._paint_3d_material.ao_enabled, "painted detail channels configured with baked strength")
	check(channel(dock, entry.target_id, &"normal", Vector2(0.8, 0.8)).r > 0.6 and absf(channel(dock, entry.target_id, &"ao", Vector2(0.8, 0.8)).r - 0.3) < 0.01, "unpainted normal and AO survive first material stroke")
	check(absf(channel(dock, entry.target_id, &"heightmap", Vector2(0.8, 0.8)).r - (1.0 - 0.7 * 5.0 / 16.0)) < 0.01, "unpainted inverted height retains its original depth after conversion")
	var painted_target = dock._layer_session.get_active_target()
	var mask: Image = painted_target.get_selected_layer().material_payload.get_coverage_copy()
	var covered := false
	for y in range(mask.get_height()):
		for x in range(mask.get_width()):
			if mask.get_pixel(x, y).r < 0.99: continue
			covered = true
			var outputs: Dictionary = dock._material_surface_channels(painted_target)
			check(outputs.normal.image.get_pixel(x, y).b > 0.99 and outputs.ao.image.get_pixel(x, y).r > 0.99, "plain material replaces detail at painted CSG texture coordinates")
	check(covered, "imported surface receives nonempty material coverage")
	dock._undo()
	check(dock._paint_3d_material.roughness_texture == original.roughness_texture and dock._paint_3d_material.metallic_texture == original.metallic_texture, "undo restores original preview maps")
	check(is_equal_approx(dock._paint_3d_material.metallic, original.metallic) and dock._paint_3d_material.metallic_texture_channel == original.metallic_texture_channel, "undo restores original factor and selector")
	check(dock._paint_3d_material.normal_texture == original.normal_texture and is_equal_approx(dock._paint_3d_material.normal_scale, 0.6) and dock._paint_3d_material.ao_texture == original.ao_texture, "undo first stroke restores original detail textures and normal strength")
	check(dock._paint_3d_material.heightmap_texture == original.heightmap_texture and dock._paint_3d_material.heightmap_scale == 5 and dock._paint_3d_material.heightmap_flip_texture, "undo restores original height settings")
	for preview in dock._paint_3d_context_material_by_target.values():
		check(preview.roughness_texture == original.roughness_texture and preview.metallic_texture == original.metallic_texture, "undo restores inactive imported maps")
	check(box.material == original and object.get_active_material(0) == original and original.albedo_texture.get_image().get_data() == pixels.get_data(), "preview and painting leave scene material untouched")
	dock.free()
	source.free()
	await process_frame

func material_gesture(shared: bool) -> void:
	var source := Node3D.new()
	root.add_child(source)
	var first := MeshInstance3D.new()
	first.name = "First"
	var atlas := texture(32)
	first.mesh = mesh(atlas)
	source.add_child(first)
	var second := MeshInstance3D.new()
	second.name = "Second"
	second.position.x = 5
	second.mesh = mesh(atlas if shared else texture(64))
	source.add_child(second)
	for object in [first, second]:
		var material: StandardMaterial3D = object.mesh.surface_get_material(0)
		material.roughness = 0.6
		material.metallic = 0.25
	var dock = InputDock.new()
	root.add_child(dock)
	await process_frame
	dock._begin_3d_layer_session(Discovery.new().discover([source], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	dock._on_view_mode_selected(1)
	await process_frame
	var entries: Array = dock._texture_3d_layer_coordinator.get_preview_entries()
	var a: Dictionary = entries[0]
	var b: Dictionary = entries.back()
	var uv_a := Vector2(0.125, 0.125)
	var uv_b := Vector2(0.625, 0.125)
	var uv_return := Vector2(0.125, 0.625)
	dock._canvas.brush_size = 1
	dock._canvas.brush_touch_pixels = true
	dock._canvas.pixel_perfect = true
	dock._canvas.active_tool = Canvas.ToolMode.BRUSH
	var detail_normal := Image.create_empty(2, 2, false, Image.FORMAT_RGBA8)
	detail_normal.fill(Color(0.8, 0.5, 0.9))
	var detail_ao := Image.create_empty(2, 2, false, Image.FORMAT_R8)
	detail_ao.fill(Color(0.2, 0, 0))
	var material_source = preload("res://addons/GDDraw/gddraw_material_source.gd")
	dock._material_panel.library.entries[1].source = material_source.create(Color(0.65, 0.68, 0.72), 0.18, 1.0, {&"normal": material_source.NormalMap.prepare(detail_normal), &"ao": detail_ao, &"heightmap": detail_ao})
	dock._material_panel._choose(1)
	dock._set_material_mode(true)
	dock._history.clear()
	var original_material: StandardMaterial3D = first.mesh.surface_get_material(0)
	original_material.emission_enabled = true
	original_material.emission = Color.WHITE
	check(not dock._on_3d_paint_uv_started(hit(dock, a, uv_a)), "unsupported source cannot begin material gesture")
	check(not dock._layer_session.get_target(a.target_id).binding.get("material_surface", false) and not dock._history.can_undo(), "rejected gesture changes no document data")
	original_material.emission_enabled = false
	dock._canvas.material_strength = 0
	dock._on_3d_paint_uv_started(hit(dock, a, uv_a))
	dock._on_3d_paint_uv_dragged(hit(dock, b, uv_b))
	dock._on_3d_paint_uv_finished()
	check(not dock._layer_session.get_target(a.target_id).binding.get("material_surface", false) and not dock._layer_session.get_target(b.target_id).binding.get("material_surface", false), "zero-strength first gesture removes all conversions")
	dock._canvas.material_strength = 1
	dock._on_3d_paint_uv_started(hit(dock, a, uv_a))
	dock._on_3d_paint_uv_dragged(hit(dock, b, uv_b))
	dock._resolve_3d_brush_gesture(true)
	check(not dock._layer_session.get_target(a.target_id).binding.get("material_surface", false) and not dock._history.can_undo(), "cancel first gesture removes conversion and empty layers")
	check(dock._on_3d_paint_uv_started(hit(dock, a, uv_a)), "material brush starts")
	check(dock._material_3d_active and dock._canvas.material_coverage_mode, "3D brush edits coverage workspace")
	dock._on_3d_paint_uv_dragged(hit(dock, b, uv_b))
	check(not dock._history.can_undo(), "crossing does not commit partial history")
	dock._on_3d_paint_uv_dragged(hit(dock, a, uv_return))
	dock._on_3d_paint_uv_finished()
	check(dock._history._undo_stack.size() == 1, "cross-object Material gesture has one history entry")
	for entry in [a, b]:
		var target = dock._layer_session.get_target(entry.target_id)
		check(target.binding.get("material_surface", false), "surface conversion recorded")
		check(target.get_selected_layer().is_material_layer(), "painting creates selected material layer")
		check(absf(channel(dock, entry.target_id, &"roughness", Vector2(0.4, 0.4)).r - 0.6) < 0.01, "unpainted roughness preserved")
		check(absf(channel(dock, entry.target_id, &"metallic", Vector2(0.4, 0.4)).r - 0.25) < 0.01, "unpainted metallic preserved")
	check(channel(dock, a.target_id, &"metallic", uv_a).r > 0.99, "first segment paints metallic")
	check(channel(dock, b.target_id, &"metallic", uv_b).r > 0.99, "crossed target paints metallic")
	check(channel(dock, a.target_id, &"metallic", uv_return).r > 0.99, "return paints metallic")
	check(channel(dock, a.target_id, &"roughness", uv_a).r < 0.3, "same coverage paints roughness")
	check(channel(dock, a.target_id, &"normal", uv_a).r > 0.75 and channel(dock, b.target_id, &"normal", uv_b).r > 0.75, "normal direction paints across targets with shared coverage")
	check(absf(channel(dock, b.target_id, &"ao", uv_b).r - 0.2) < 0.01, "AO paints across targets")
	check(absf(channel(dock, b.target_id, &"heightmap", uv_b).r - 0.2) < 0.01 and dock._paint_3d_material.heightmap_enabled and dock._paint_3d_material.heightmap_scale == 16, "height paints across targets and binds canonical parallax preview")
	check(dock._paint_3d_material.roughness_texture != null and dock._paint_3d_material.metallic_texture != null, "private preview uses actual scalar textures")
	for preview_material in dock._paint_3d_context_material_by_target.values():
		check(preview_material.roughness_texture != null and preview_material.metallic_texture != null, "inactive bindings receive scalar textures too")
	for object in [first, second]:
		var material: StandardMaterial3D = object.mesh.surface_get_material(0)
		check(is_equal_approx(material.roughness, 0.6) and is_equal_approx(material.metallic, 0.25) and material.roughness_texture == null, "source scene material unchanged")
	check(atlas.get_image().get_pixel(4, 4) == Color.BLACK, "source albedo unchanged")
	check(dock._texture_3d_layer_coordinator.is_dirty() and dock._is_layered_session_save_required(), "material edits require export and layered save")
	var material_rows: Array = dock._build_3d_batch_save_plan(PackedStringArray(), true, true)
	check(not material_rows.is_empty() and material_rows[0].action == dock._save_3d_batch_dialog.ACTION_MATERIAL, "converted surfaces use whole-material save action")
	dock._set_material_channel(&"metallic")
	dock._sync_3d_paint_texture()
	check(dock._paint_3d_material.albedo_texture.get_image().get_pixel(12, 12) == Color.BLACK, "channel selection cannot turn model albedo into scalar preview")
	dock._material_panel._choose(0)
	var browsed_source = dock._material_panel.chosen.source
	dock._undo()
	check(not dock._layer_session.get_target(a.target_id).binding.get("material_surface", false), "undo removes first-stroke conversion")
	check(dock._paint_3d_material.metallic_texture == null, "undo clears scalar preview maps")
	check(dock._material_panel.chosen.source == browsed_source and dock._material_panel.grid.selected_index == 0, "3D cross-object undo preserves the separately chosen material")
	dock._redo()
	check(channel(dock, b.target_id, &"metallic", uv_b).r > 0.99, "redo restores every target channel")
	check(dock._material_panel.chosen.source == browsed_source and dock._material_panel.grid.selected_index == 0, "3D cross-object redo preserves the separately chosen material")
	dock._material_panel._choose(1)
	dock._canvas.active_tool = Canvas.ToolMode.ERASER
	check(dock._on_3d_paint_uv_started(hit(dock, a, uv_a)), "material eraser starts")
	dock._on_3d_paint_uv_dragged(hit(dock, b, uv_b))
	dock._on_3d_paint_uv_finished()
	check(absf(channel(dock, a.target_id, &"metallic", uv_a).r - 0.25) < 0.01, "eraser reveals original surface")
	check(absf(channel(dock, b.target_id, &"roughness", uv_b).r - 0.6) < 0.01, "eraser restores roughness across targets")
	check(channel(dock, b.target_id, &"normal", uv_b).b == 1 and channel(dock, b.target_id, &"ao", uv_b).r == 1, "eraser reveals original flat normal and white AO")
	check(channel(dock, b.target_id, &"heightmap", uv_b).r == 1, "eraser reveals original flat height")
	dock._undo()
	check(channel(dock, b.target_id, &"metallic", uv_b).r > 0.99, "eraser undo restores paint")
	dock._canvas.active_tool = Canvas.ToolMode.BRUSH
	dock._on_3d_paint_uv_started(hit(dock, a, uv_a))
	dock._on_3d_paint_uv_finished()
	check(dock._history.can_redo(), "no-op preserves redo history")
	dock._canvas.active_tool = Canvas.ToolMode.ERASER
	dock._on_3d_paint_uv_started(hit(dock, a, uv_a))
	dock._on_3d_paint_uv_dragged(hit(dock, b, uv_b))
	dock._resolve_3d_brush_gesture(true)
	check(channel(dock, a.target_id, &"metallic", uv_a).r > 0.99 and channel(dock, b.target_id, &"metallic", uv_b).r > 0.99, "cancel restores all channels")
	# Fill is a single-click operation and must use visible albedo for matching.
	dock._canvas.active_tool = Canvas.ToolMode.FILL
	dock._canvas.fill_tolerance = 0
	dock._on_3d_paint_uv_started(hit(dock, a, Vector2(0.4, 0.4)))
	check(channel(dock, a.target_id, &"metallic", Vector2(0.4, 0.4)).r > 0.99, "3D Fill commits all surface channels")
	check(channel(dock, a.target_id, &"normal", Vector2(0.4, 0.4)).r > 0.75 and channel(dock, a.target_id, &"ao", Vector2(0.4, 0.4)).r < 0.21, "3D Fill commits normal and AO")
	check(channel(dock, a.target_id, &"heightmap", Vector2(0.4, 0.4)).r < 0.21, "3D Fill commits height")
	dock._undo()
	check(absf(channel(dock, a.target_id, &"metallic", Vector2(0.4, 0.4)).r - 0.25) < 0.01, "Fill undo restores surface")
	# The same target also accepts strokes in its flat texture canvas.
	dock._on_view_mode_selected(0)
	dock._select_tool(Canvas.ToolMode.BRUSH)
	await process_frame
	var pointer: Vector2 = dock._canvas._image_pixel_center_to_local(Vector2i(12, 12))
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = pointer
	dock._canvas._gui_input(press)
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.position = pointer
	dock._canvas._gui_input(release)
	check(channel(dock, a.target_id, &"metallic", Vector2(0.4, 0.4)).r > 0.99, "flat texture canvas paints same 3D channels")
	dock._undo()
	dock._on_view_mode_selected(1)
	var path := "res://.material-3d-%d.gddraw" % Time.get_ticks_usec()
	check(Document.save_session(dock._layer_session, path).ok, "3D material archive saves")
	var reopened = dock._layer_session.get_script().new()
	check(Document.load_into_session(path, reopened).ok, "3D material archive loads")
	check(reopened.get_target(a.target_id).binding.get("material_surface", false), "archive retains material binding kind")
	check(reopened.get_target(a.target_id).composite_channels().metallic.get_pixel(4, 4).r > 0.99, "archive retains painted channels")
	var coordinator := Coordinator.new()
	check(coordinator.restore_session(reopened, null, source).status == "ok", "saved material bindings reattach")
	var saved_target = coordinator.layer_session.get_active_target()
	first.mesh.surface_get_material(0).roughness = 0.35
	check(coordinator.restore_session(reopened, null, source).status != "ok", "changed source material rejects reattachment")
	check(coordinator.layer_session.get_active_target() == saved_target, "failed reattachment leaves existing coordinator intact")
	first.mesh.surface_get_material(0).roughness = 0.6
	coordinator.clear()
	DirAccess.remove_absolute(path)
	# Even a stale/crafted batch row cannot use the albedo-only writer.
	var rows: Array[Dictionary] = [{"target_id": a.target_id, "included": true, "action": 1, "destination": "res://material-loss.png", "original_path": "", "label": "Material"}]
	dock._save_3d_batch_dialog.set_plan(rows, true, true, true, "res://material.gddraw", false)
	check(not dock._validate_3d_batch_save_dialog(), "batch validation blocks albedo-only material export")
	# Surface sharing is validated before conversion, including UV placement.
	var members: Array = dock._texture_3d_layer_coordinator.target_members[a.target_id]
	check(Support.inspect_members(members).ok, "compatible members accepted")
	var original: StandardMaterial3D = first.mesh.surface_get_material(0)
	original.albedo_color = Color.RED
	check(Support.inspect_members(members).ok == not shared, "tinted source accepted; stale mixed tint sharing rejected")
	original.albedo_color = Color.WHITE
	original.uv1_scale = Vector3(2, 1, 1)
	check(Support.inspect_members(members).ok == not shared, "repeating UV range accepted; incompatible shared transforms rejected")
	original.texture_repeat = false
	check(not Support.inspect_members(members).ok, "out-of-range clamped UVs remain rejected")
	original.texture_repeat = true
	original.uv1_scale = Vector3.ONE
	if shared:
		original.roughness = 0.4
		check(not Support.inspect_members(members).ok, "shared albedo with different scalars rejected")
		original.roughness = 0.6
	else:
		original.uv1_scale = Vector3(-1, 1, 1)
		original.uv1_offset = Vector3(1, 0, 0)
		check(Support.inspect_members(members).ok, "in-range mirrored UV placement accepted")
		original.uv1_scale = Vector3.ONE
		original.uv1_offset = Vector3.ZERO
	dock.free()
	source.free()
	await process_frame
