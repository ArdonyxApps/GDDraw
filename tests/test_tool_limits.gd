extends SceneTree
const Limits := preload("res://addons/GDDraw/gddraw_tool_limits.gd")
const Dock := preload("res://addons/GDDraw/gddraw_dock.gd")
const Canvas := preload("res://addons/GDDraw/gddraw_canvas.gd")
const Adapter := preload("res://addons/GDDraw/gddraw_material_displacement.gd")
const Sphere := preload("res://addons/GDDraw/gddraw_material_sphere.gd")
const Controls := preload("res://addons/GDDraw/gddraw_displacement_controls.gd")
const Document := preload("res://addons/GDDraw/gddraw_layer_document.gd")
const Session := preload("res://addons/GDDraw/gddraw_layer_session.gd")
const Recipe := preload("res://addons/GDDraw/gddraw_text_recipe.gd")
const Source := preload("res://addons/GDDraw/gddraw_material_source.gd")
const Payload := preload("res://addons/GDDraw/gddraw_material_layer.gd")

class Settings extends RefCounted:
	var values := {}
	func get_project_metadata(section, key, fallback = null): return values.get(section + "/" + key, fallback)
	func set_project_metadata(section, key, value): values[section + "/" + key] = value
	func has_setting(_key): return false

class PreferenceDock extends Dock:
	var settings: Object
	func _get_editor_settings() -> Object: return settings

var assertions := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func check(condition: bool, message: String) -> void:
	assertions += 1
	if not condition:
		failures += 1
		push_error(message)

func displacement(amount: float) -> Dictionary:
	return {"enabled": true, "amount": amount, "midlevel": 0.5, "preserve_edges": true, "center_displacement": true, "edge_width": 0.03}

func height() -> Image:
	var image := Image.create_empty(2, 2, false, Image.FORMAT_RF)
	image.fill(Color(0.75, 0, 0))
	return image

func _run() -> void:
	preferences()
	large_brushes()
	displacement_round_trip()
	await dock_and_documents()
	print("Tool limits: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)

func preferences() -> void:
	var settings := Settings.new()
	var limits := Limits.new()
	limits.load_settings(settings)
	check(limits.value(Limits.BRUSH) == 256 and limits.value(Limits.TEXT) == 256 and limits.value(Limits.DISPLACEMENT) == 1, "default editing limits match the requested baseline")
	for kind in Limits.DEFAULTS:
		limits.set_limit(kind, Limits.CEILINGS[kind] * 2)
		check(limits.value(kind) == Limits.CEILINGS[kind], "preferences cannot exceed the hard ceiling for " + str(kind))
	var restored := Limits.new()
	restored.load_settings(settings)
	check(restored.value(Limits.DISPLACEMENT) == 10 and restored.value(Limits.TEXT) == 1024 and restored.value(Limits.BRUSH) == 1024, "limits persist across recreation")
	for invalid in [NAN, INF, "not a number", null, true]:
		for kind in Limits.DEFAULTS:
			check(Limits.sanitize(kind, invalid) == Limits.DEFAULTS[kind], "invalid preference falls back safely")
	check(Limits.sanitize(Limits.BRUSH, -3) == 1 and Limits.sanitize(Limits.TEXT, 300.9) == 300, "size limits are positive whole pixels")
	var field := SpinBox.new()
	field.min_value = 1
	var changes := [0]
	field.value_changed.connect(func(_value): changes[0] += 1)
	Limits.apply_field(field, 256, 1024, 800)
	check(field.value == 800 and field.max_value == 800 and changes[0] == 0, "loading above preference preserves the value without editing artwork")
	field.free()

func large_brushes() -> void:
	var canvas := Canvas.new()
	for side in [256, 1024]:
		canvas.set_image(Image.create_empty(1024, 1024, false, Image.FORMAT_RGBA8))
		canvas.brush_size = side
		canvas.brush_color = Color.WHITE
		canvas._begin_live_stroke_state()
		canvas._stroke_start_image = canvas.get_image_copy()
		canvas._begin_stroke_coverage()
		var started := Time.get_ticks_usec()
		canvas._draw_line(Vector2i(512, 512), Vector2i(512, 512))
		canvas._end_stroke()
		print("Brush %d dab: %.1f ms" % [side, (Time.get_ticks_usec() - started) / 1000.0])
		check(canvas.get_image_copy().get_pixel(512 - side / 2, 512).a > 0.0, "brush reaches its full requested diameter")
	canvas.free()

func displacement_round_trip() -> void:
	var surface := StandardMaterial3D.new()
	surface.heightmap_enabled = true
	surface.heightmap_texture = ImageTexture.create_from_image(height())
	Adapter.attach(surface, displacement(10.0))
	var material := Adapter.output(surface)
	check(material is ShaderMaterial and material.get_shader_parameter("amount") == 10.0, "shader receives the complete displacement ceiling")
	var path := "user://tool-limit-material.tres"
	check(ResourceSaver.save(material, path) == OK, "high displacement material saves")
	var loaded = Adapter.standard(ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE))
	check(loaded != null and Adapter.settings(loaded).amount == 10.0, "high displacement survives material save and reload")
	check(not Adapter.valid_settings(displacement(10.01)), "material validation rejects values above the hard ceiling")
	check(not Adapter.valid_settings(displacement(NAN)) and not Adapter.valid_settings(displacement(INF)), "displacement rejects nonfinite values")
	var controls := Controls.new()
	var preview := Sphere.new()
	root.add_child(controls)
	root.add_child(preview)
	controls.bind_preview(preview)
	check(controls.amount.max_value == 1.0, "standalone material controls use the new default maximum")
	controls.load_settings(displacement(10.0))
	check(controls.amount.value == 10.0 and preview.displacement_amount == 10.0, "loaded displacement bypasses only the preference, including preview")
	controls.set_preferred_maximum(0.5)
	check(controls.amount.value == 10.0 and preview.displacement_amount == 10.0, "lowering the preference does not change saved material depth")
	controls.amount.value = 0.25
	check(controls.amount.max_value == 0.5, "range returns to the preference after reducing the loaded value")
	controls.load_settings({})
	check(controls.amount.value == Adapter.DEFAULT_AMOUNT, "new material keeps the modest initial amount")
	preview.set_displacement(true, 20.0, 0.5)
	check(preview.displacement_amount == 10.0, "preview obeys the application ceiling")
	controls.free()
	preview.free()

func dock_and_documents() -> void:
	var settings := Settings.new()
	var dock := PreferenceDock.new()
	dock.settings = settings
	root.add_child(dock)
	for frame in range(3): await process_frame
	check(dock._brush_size.max_value == 256 and dock._text_font_size.max_value == 256, "toolbar defaults match preferences")
	var tools_tab := dock._settings_panel.find_child("Tools", true, false)
	for kind in Limits.DEFAULTS:
		check(tools_tab.is_ancestor_of(dock._tool_limit_fields[kind]), "limit lives in Tools preferences")
		dock._tool_limit_fields[kind].value = Limits.CEILINGS[kind]
	check(dock._brush_size.max_value == 1024 and dock._text_font_size.max_value == 1024, "preferences update toolbar limits immediately")
	check(dock._material_panel.editor.displacement_controls.amount.max_value == 10 and dock._material_panel.displacement_controls.amount.max_value == 10, "material editor and library preview share the configured limit")
	dock._brush_size.value = 1024
	dock._text_font_size.value = 1024
	dock._on_tool_limit_changed(256, Limits.BRUSH)
	dock._on_tool_limit_changed(256, Limits.TEXT)
	check(dock._canvas.brush_size == 1024 and dock._canvas.text_font_size == 1024 and dock._brush_size.value == 1024 and dock._text_font_size.value == 1024, "lowering limits leaves current tools intact")
	dock._brush_size.value = 128
	dock._text_font_size.value = 128
	check(dock._brush_size.max_value == 256 and dock._text_font_size.max_value == 256, "reduced tool values restore the preferred range")
	var preset := dock._normalize_custom_brush_preset({"name": "Large brush", "size": 768})
	dock._apply_brush_preset(preset, preset.name)
	check(preset.size == 768 and dock._brush_size.value == 768 and dock._canvas.brush_size == 768, "large brush presets survive normalization and restoration")
	dock._on_recent_brush_size_menu_selected(1024)
	check(dock._canvas.brush_size == 1024 and dock._brush_size.value == 1024, "recent sizes are restored above the preference")
	dock._canvas.brush_size = 4096
	dock._canvas.text_font_size = 4096
	check(dock._canvas.brush_size == 1024 and dock._canvas.text_font_size == 1024, "canvas enforces hard limits independently of toolbar")
	# Create real editable text at the ceiling and round-trip it together with
	# a high-displacement layer. Loading must not depend on editing preferences.
	dock._layer_session.initialize_2d(Vector2i(512, 512))
	dock._sync_canvas_to_active_layer()
	dock._select_tool(Canvas.ToolMode.TEXT)
	dock._canvas.text_font_size = 1024
	dock._canvas.create_text_draft(Rect2i(0, 0, 512, 512), "A")
	check(dock._canvas.commit_text_draft(), "1024 px text can be committed")
	var target = dock._layer_session.get_active_target()
	var text_id: String = target.selected_layer_id
	var text_node = target.find_node(text_id)
	check(text_node.is_text_layer() and Recipe.valid_recipe(text_node.text_recipe) and text_node.text_recipe.font_size == 1024, "text recipe accepts the full ceiling")
	var invalid: Dictionary = text_node.text_recipe.duplicate(true)
	invalid.font_size = 1025
	check(not Recipe.valid_recipe(invalid), "text validation rejects values above the ceiling")
	var material_source = Source.create(Color.WHITE, 1.0, 0.0, {&"heightmap": height()}, 1.0, displacement(10.0))
	var material_id: String = target.add_material_layer(Payload.create_uniform(material_source, target.size, 255))
	var restored := Session.new()
	var path := "user://tool-limit-document.gddraw"
	check(Document.save_session(dock._layer_session, path).ok and Document.load_into_session(path, restored).ok, "high tool values survive a layered document round trip")
	var restored_target = restored.get_active_target()
	check(restored_target.find_node(text_id).text_recipe.font_size == 1024 and restored_target.find_node(material_id).material_payload.get_source().get_displacement().amount == 10, "archive restores exact text and displacement values")
	dock._canvas.cancel_text_draft()
	dock._layer_session = restored
	restored_target.selected_layer_id = text_id
	dock._sync_canvas_to_active_layer()
	dock._open_selected_text_layer()
	check(dock._text_font_size.value == 1024, "loaded text is faithfully displayed above the preferred maximum")
	var scaled := Session.new()
	check(scaled.restore_state(restored.capture_state()), "copy large text for resize")
	var scaled_target = scaled.get_active_target()
	scaled_target.remove_node(material_id)
	scaled_target.find_node(text_id).text_recipe.font_size = 512
	check(scaled_target.scale_layers(Vector2i(1024, 1024), Image.INTERPOLATE_NEAREST) and scaled_target.find_node(text_id).text_recipe.font_size == 1024, "resizing text uses the new hard ceiling rather than the preference or old 512 cap")
	var reloaded := Limits.new()
	reloaded.load_settings(settings)
	check(reloaded.value(Limits.BRUSH) == 256 and reloaded.value(Limits.DISPLACEMENT) == 10, "preference edits were persisted")
	dock.queue_free()
	await process_frame
	var reopened := PreferenceDock.new()
	reopened.settings = settings
	root.add_child(reopened)
	check(reopened._brush_size.max_value == 256 and reopened._material_panel.editor.displacement_controls.amount.max_value == 10, "reopening the dock restores persisted editing limits")
	reopened.queue_free()
	await process_frame
