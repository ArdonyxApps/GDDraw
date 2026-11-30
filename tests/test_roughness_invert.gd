extends SceneTree
const Library := preload("res://addons/GDDraw/gddraw_material_library.gd")
const Importer := preload("res://addons/GDDraw/gddraw_material_import.gd")
const Editor := preload("res://addons/GDDraw/gddraw_material_editor.gd")
const Asset := preload("res://addons/GDDraw/gddraw_material_asset.gd")
var checks := 0
var failures := 0
var captured := {}

func _initialize() -> void: run.call_deferred()
func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)
func near(value: float, expected: float) -> bool: return absf(value - expected) < 0.007
func wait_task(task) -> void:
	var deadline := Time.get_ticks_msec() + 20000
	while task.busy() and Time.get_ticks_msec() < deadline: await process_frame
	check(not task.busy(), "background task finishes")
func preview_ready(editor) -> void:
	editor._refresh_material_preview()
	var deadline := Time.get_ticks_msec() + 15000
	while editor._preview_ready_key != editor._preview_key() and Time.get_ticks_msec() < deadline: await process_frame
	check(editor._preview_ready_key == editor._preview_key(), "preview finishes")

func run() -> void:
	if "--reload" in OS.get_cmdline_user_args():
		var path := FileAccess.get_file_as_string("res://roughness_invert_fixture/latest.txt")
		var editor := Editor.new()
		root.add_child(editor)
		editor.open_material({"path": path})
		check(editor.roughness_invert.button_pressed and editor.texture_labels[&"roughness"].text == "Stone_Smoothness.png", "fresh process restores inversion and filename")
		check(near(editor._draft_images[&"roughness"].get_pixel(0, 0).b, 0.8), "fresh process restores original selected component")
		var resolved := Library.resolve(ResourceLoader.load(path))
		check(resolved.ok and near(resolved.source.get_image_copy(&"roughness").get_pixel(0, 0).r, 0.1), "fresh process renders saved roughness without a second inversion")
		editor.hide()
		editor.queue_free()
		await process_frame
		finish()
		return
	var base := "res://roughness_invert_fixture/run_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(base)
	var smooth := base.path_join("Stone_Smoothness.png")
	var image := Image.create_empty(8, 4, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.2, 0.4, 0.8, 0.6))
	image.save_png(smooth)
	var original := FileAccess.get_sha256(smooth)
	var found := Importer.discover(PackedStringArray([smooth]))
	check(found.ok and found.sets[0].maps[&"roughness"].size() == 1 and found.sets[0].maps[&"roughness"][0].roughness_invert, "smoothness recognized as inverse roughness")
	var rough := base.path_join("Stone_Roughness.png")
	image.save_png(rough)
	var both := Importer.discover(PackedStringArray([smooth, rough]))
	check(both.ok and both.sets.size() == 1 and both.sets[0].maps[&"roughness"][0].path == rough, "roughness preferred when both maps supplied")
	check(both.sets[0].candidates.size() == 2, "smoothness remains available for manual assignment")
	var editor := Editor.new()
	root.add_child(editor)
	editor.created.connect(func(choice): captured = choice)
	editor.open_new()
	# Use the single-map discovery from before the roughness alternative existed.
	editor._discovered(found)
	await wait_task(editor.task)
	check(editor.roughness_invert.button_pressed and not editor.roughness_invert.disabled, "smoothness import automatically enables visible Invert")
	check(editor.texture_labels[&"roughness"].text == "Stone_Smoothness.png", "original source filename stays visible")
	check(editor.import_message.contains("Invert enabled"), "import details explain smoothness detection")
	editor.selectors[&"roughness"].select(BaseMaterial3D.TEXTURE_CHANNEL_BLUE)
	editor.roughness.value = 0.5
	await preview_ready(editor)
	check(near(editor.preview.pending.roughness_texture.get_image().get_pixel(0, 0).b, 0.2) and editor.preview.pending.roughness == 0.5, "preview inverts selected component before scalar multiplier")
	check(near(editor._draft_images[&"roughness"].get_pixel(0, 0).b, 0.8), "preview leaves original draft pixels intact")
	var inverted_key := editor._preview_key()
	editor.roughness_invert.button_pressed = false
	await preview_ready(editor)
	check(inverted_key != editor._preview_key() and near(editor.preview.pending.roughness_texture.get_image().get_pixel(0, 0).b, 0.8), "toggle off invalidates preview and restores raw map")
	editor.roughness_invert.button_pressed = true
	editor._create()
	await wait_task(editor.task)
	check(captured.get("ok", false) and near(captured.source.get_image_copy(&"roughness").get_pixel(0, 0).r, 0.1), "save preparation matches inverted preview")
	var saved := Library.save_new(captured, base.path_join("library"))
	check(saved.ok, "save material with reversible roughness recipe")
	check(not saved.material.get_meta(Library.RoughnessMap.DRAFT_INVERT, false) and near(saved.material.roughness_texture.get_image().get_pixel(0, 0).r, 0.1), "saved material works in Godot with already-resolved roughness")
	editor.hide()
	editor.open_material({"path": saved.path})
	check(editor.roughness_invert.button_pressed and editor.selectors[&"roughness"].selected == BaseMaterial3D.TEXTURE_CHANNEL_BLUE and editor.roughness.value == 0.5, "reopen restores inversion, component and value")
	check(editor.texture_labels[&"roughness"].text == "Stone_Smoothness.png" and near(editor._draft_images[&"roughness"].get_pixel(0, 0).b, 0.8), "reopen restores filename and unmodified input values")
	editor.roughness_invert.button_pressed = false
	editor._create()
	await wait_task(editor.task)
	var updated := Asset.finish_update(Asset.prepare_update(captured, saved.path, FileAccess.get_sha256(saved.path)))
	check(updated.ok and near(Library.resolve(updated.material).source.get_image_copy(&"roughness").get_pixel(0, 0).r, 0.4), "saving changes with Invert off updates rendered material")
	editor.hide()
	editor.open_material({"path": saved.path})
	check(not editor.roughness_invert.button_pressed and editor.texture_labels[&"roughness"].text == "Stone_Smoothness.png", "off setting persists with input identity retained")
	editor.roughness_invert.button_pressed = true
	editor._create(true)
	await wait_task(editor.task)
	captured.name = "Copy"
	var copy := Library.save_new(captured, base.path_join("copies"))
	check(copy.ok and Library.RoughnessMap.recipe(Library.Displacement.standard(copy.material)).invert, "Save Copy retains inversion recipe")
	var marker := FileAccess.open("res://roughness_invert_fixture/latest.txt", FileAccess.WRITE)
	marker.store_string(copy.path)
	marker.close()
	# Shader output retains the same recipe without applying inversion again.
	var with_height := captured.duplicate()
	var height := Image.create_empty(8, 4, false, Image.FORMAT_RF)
	height.fill(Color(0.5, 0, 0))
	var maps := {&"roughness": captured.source.get_image_copy(&"roughness"), &"heightmap": height}
	with_height.source = Library.Source.create(Color.WHITE, 1.0, 0.0, maps)
	with_height.displacement = {"enabled": true, "amount": 0.1, "midlevel": 0.5, "preserve_edges": true, "edge_width": 0.1, "center_displacement": true}
	with_height.name = "Displaced"
	var displaced := Library.save_new(with_height, base.path_join("displaced"))
	check(displaced.ok and not Library.RoughnessMap.recipe(Library.Displacement.standard(displaced.material)).is_empty(), "displacement shader retains editable roughness input")
	check(FileAccess.get_sha256(smooth) == original, "source file never overwritten")
	if DisplayServer.get_name() != "headless":
		await preview_ready(editor)
		await RenderingServer.frame_post_draw
		editor.get_texture().get_image().save_png("res://roughness-invert.png")
	editor.hide()
	editor.open_new()
	check(not editor.roughness_invert.button_pressed and editor.roughness_invert.disabled, "new material clears stale inversion")
	editor.hide()
	editor.queue_free()
	await process_frame
	finish()

func finish() -> void:
	print("Roughness invert: %d assertions, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)
