extends SceneTree
const Library := preload("res://addons/GDDraw/gddraw_material_library.gd")
const Importer := preload("res://addons/GDDraw/gddraw_material_import.gd")
const Task := preload("res://addons/GDDraw/gddraw_material_task.gd")
const Editor := preload("res://addons/GDDraw/gddraw_material_editor.gd")
const MaterialPanel := preload("res://addons/GDDraw/gddraw_material_panel.gd")
var failures := 0
var assertions := 0
var callbacks := 0

class CancelSecondMap extends Library.Job:
	var reports := 0
	func report(message: String, value: float) -> bool:
		reports += 1
		if reports == 2: cancel()
		return super.report(message, value)

func _initialize(): _run.call_deferred()
func check(condition: bool, message: String):
	assertions += 1
	if not condition:
		failures += 1
		push_error(message)
func wait_task(task):
	var deadline := Time.get_ticks_msec() + 10000
	while task.busy() and Time.get_ticks_msec() < deadline:
		await create_timer(0.01).timeout
	check(not task.busy(), "background task completes within timeout")
func wait_worker(task):
	var deadline := Time.get_ticks_msec() + 10000
	while task.job.running() and Time.get_ticks_msec() < deadline:
		await create_timer(0.01).timeout
	check(not task.job.running(), "worker completes before publication")
func completed(_result): callbacks += 1
func cancellable(job):
	job.report("Working", 0.5)
	while not job.cancelled(): OS.delay_usec(1000)
	return Library.Job.cancellation()
func _run():
	root.size = Vector2i(1000, 800)
	root.gui_embed_subwindows = true
	var folder := "res://material_job_fixture/run_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(folder)
	var image := Image.create_empty(1024, 512, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.6, 0.3, 0.1))
	var raw_path := folder.path_join("wall_diff_1k.png")
	image.save_png(raw_path)
	var editor := Editor.new()
	root.add_child(editor)
	editor.popup_centered()
	editor._import_files(PackedStringArray([raw_path]))
	await wait_task(editor.task)
	check(editor.textures[&"albedo"].get_size() == Vector2(512, 256), "preview texture is bounded and keeps aspect ratio")
	check(editor._draft_images[&"albedo"].get_size() == Vector2i(1024, 512), "original image remains full resolution")
	await preview_checks(editor, raw_path)
	await replacement_import_checks(editor, raw_path, folder)
	var draft := Library.capture(editor.material(), editor._draft_images)
	var choice := Library.resolve_draft(draft)
	check(choice.source.get_image_copy(&"albedo").get_data() == image.get_data(), "preview reduction never changes saved pixels")
	for control in editor.texture_labels[&"albedo"].get_parent().get_children():
		if control is Button and control.tooltip_text == "Clear albedo texture": control.pressed.emit()
	check(not editor._draft_images.has(&"albedo") and not editor.textures.has(&"albedo"), "clearing a map releases both preview and full-resolution draft")
	editor.picking = &"albedo"
	editor.picker.popup_centered()
	editor.picker.file_selected.emit(raw_path)
	check(not editor.picker.visible, "channel file picker closes before texture-loading progress")
	await wait_task(editor.task)
	check(editor.textures[&"albedo"].get_size() == Vector2(512, 256) and editor._draft_images[&"albedo"].get_size() == Vector2i(1024, 512), "manual texture selection uses the same bounded preview and original image")
	await resolution_checks(editor, folder)
	choice.name = "Owned"
	var staged := Library.prepare_save(choice, folder)
	check(staged.ok and FileAccess.file_exists(staged.destination.path_join(".gdignore")), "staged output stays hidden from the importer")
	var library := Library.new()
	library.scan(folder)
	check(library.entries.all(func(entry): return entry.get("path", "") != staged.path), "staged material stays out of the library")
	var saved := Library.finish_save(staged)
	check(saved.ok and not FileAccess.file_exists(staged.destination.path_join(".gdignore")), "complete material is published")
	var original := FileAccess.get_file_as_bytes(saved.path)
	check(not Library.prepare_save(choice, folder).ok and FileAccess.get_file_as_bytes(saved.path) == original, "existing material survives duplicate save")
	choice.name = "Cancelled"
	var cancelled := Library.prepare_save(choice, folder, CancelSecondMap.new())
	check(cancelled.get("cancelled", false) and not DirAccess.dir_exists_absolute(folder.path_join("Cancelled")), "cancellation between maps removes partial files and staging marker")
	choice.name = "Precancelled"
	var job := Library.Job.new()
	job.cancel()
	check(Library.prepare_save(choice, folder, job).get("cancelled", false) and not DirAccess.dir_exists_absolute(folder.path_join("Precancelled")), "cancellation before save creates no output")
	# Closing or reopening the editor cannot apply a stale import result.
	editor.task.run(cancellable, completed, "Cancellation Test")
	await create_timer(0.03).timeout
	check(editor.task.busy(), "main loop continues while worker is active")
	check(not editor.task.run(cancellable, completed, "Duplicate"), "duplicate requests cannot start a second job")
	editor.hide()
	editor.popup_centered()
	await wait_task(editor.task)
	check(callbacks == 0 and editor.title_edit.text.is_empty(), "cancelled work cannot alter reopened editor")
	# Cancel after disk work finishes but before its main-thread completion callback.
	choice.name = "Late Cancel"
	editor.task.run(func(worker): return Library.prepare_save(choice, folder, worker), completed, "Late Cancellation")
	editor.task.set_process(false)
	await wait_worker(editor.task)
	check(DirAccess.dir_exists_absolute(folder.path_join("Late Cancel")), "late-cancel fixture has staged output")
	editor.task.cancel()
	editor.task._process(0)
	check(callbacks == 0 and not DirAccess.dir_exists_absolute(folder.path_join("Late Cancel")), "late cancellation rolls back without publishing")
	# A failed worker returns to a usable UI.
	editor.task.run(func(_worker): return {"ok": false, "message": "Simulated failure"}, completed, "Failure")
	await wait_task(editor.task)
	check(callbacks == 1 and not editor.task.visible, "failure ends progress and delivers one completion")
	# Freeing the owner joins the worker and removes completed staging.
	choice.name = "Teardown"
	editor.task.run(func(worker): return Library.prepare_save(choice, folder, worker), completed, "Teardown")
	editor.task.set_process(false)
	await wait_worker(editor.task)
	editor.free()
	check(callbacks == 1 and not DirAccess.dir_exists_absolute(folder.path_join("Teardown")), "owner teardown joins and rolls back unpublished output")
	check(FileAccess.get_file_as_bytes(saved.path) == original and FileAccess.get_file_as_bytes(raw_path) == image.save_png_to_buffer(), "cancellation preserves existing assets and input")
	var panel := MaterialPanel.new()
	root.add_child(panel)
	panel.folder = folder
	panel.chosen = choice
	panel.save_name.text = "Saved Copy"
	panel.save_dialog.popup_centered()
	panel._save_copy()
	var first_job = panel._save_task.job
	panel._save_copy()
	check(panel._save_task.job == first_job, "repeated Save Copy uses only the active job")
	await wait_task(panel._save_task)
	check(panel.chosen.get("path", "").ends_with("Saved Copy/Saved Copy.tres") and not panel.save_dialog.visible, "Save Copy preserves entered spaces and capitalization and selects its completed material")
	panel.queue_free()
	await process_frame
	print("Material jobs: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)

func wait_preview(editor):
	var deadline := Time.get_ticks_msec() + 10000
	while (editor._preview_ready_key != editor._preview_key() or not editor.timer.is_stopped()) and Time.get_ticks_msec() < deadline:
		await create_timer(0.01).timeout
	check(editor._preview_ready_key == editor._preview_key(), "live preview catches up with current output size")

func preview_checks(editor, raw_path: String):
	await wait_preview(editor)
	check(editor.preview.pending.albedo_texture.get_size() == Vector2(1024,512), "Original preview uses full source resolution")
	editor.texture_size.width.value = 64
	await wait_preview(editor)
	check(editor.preview.pending.albedo_texture.get_size() == Vector2(64,32), "lowered resolution reaches the sphere before Create")
	var texture: Texture2D = editor.preview.pending.albedo_texture
	editor.roughness.value = 0.4
	await wait_preview(editor)
	check(editor.preview.pending.albedo_texture == texture and is_equal_approx(editor.preview.pending.roughness,0.4), "property adjustments reuse resized preview textures")
	editor.texture_size.width.value = 128
	editor._refresh_material_preview()
	editor.texture_size.width.value = 256
	await wait_preview(editor)
	check(editor.preview.pending.albedo_texture.get_size() == Vector2(256,128), "stale background preview cannot replace the newest size")
	editor.hide()
	check(editor._preview_textures.is_empty() and editor.preview.pending == null, "closing editor releases full-resolution preview textures")
	check(editor.textures.is_empty() and editor._draft_images.is_empty(), "closing clears full-resolution inputs as well as preview textures")
	editor.popup_centered()
	editor._import_files(PackedStringArray([raw_path]))
	await wait_task(editor.task)
	await wait_preview(editor)
	check(editor.preview.pending.albedo_texture.get_size() == Vector2(1024,512), "fresh import starts at Original resolution")

func replacement_import_checks(editor, original_path: String, folder: String):
	var replacement := Image.create_empty(1024, 512, false, Image.FORMAT_RGBA8)
	replacement.fill(Color.GREEN)
	var next_path := folder.path_join("replacement_basecolor.png")
	replacement.save_png(next_path)
	# Keep the earlier preview job active while the new import completes, to
	# exercise replacement without relying on worker timing or large files.
	var release := Semaphore.new()
	var previous := Library.Job.new()
	var stale: Image = editor.preview.pending.albedo_texture.get_image()
	editor._preview_job = previous
	editor._preview_work_key = editor._preview_key()
	check(previous.start(func(job):
		job.report("Waiting", 0.0)
		release.wait()
		return {"ok": true, "images": {&"albedo": stale}}
	) == OK, "start delayed preview before reimport")
	var deadline := Time.get_ticks_msec() + 5000
	while previous.status().message != "Waiting" and Time.get_ticks_msec() < deadline:
		await create_timer(0.001).timeout
	check(previous.status().message == "Waiting", "earlier preview is running during reimport")
	editor.import_button.pressed.emit()
	editor.import_picker.files_selected.emit(PackedStringArray([next_path]))
	check(not editor.import_picker.visible, "import closes file picker before opening progress")
	await wait_task(editor.task)
	check(previous.cancelled() and editor._preview_textures.is_empty(), "replacement cancels earlier preview and clears its cached maps")
	check(editor.preview.pending != null and editor.preview.pending.albedo_texture != null and editor.preview.pending.albedo_texture.get_image().get_pixel(0, 0).g > 0.9, "replacement import shows its own bounded preview before full-size work completes")
	if DisplayServer.get_name() != "headless":
		for frame in 4: await RenderingServer.frame_post_draw
		var pixel: Color = editor.preview.texture.get_image().get_pixel(192, 192)
		check(pixel.g > pixel.r + 0.2, "replacement sphere visibly renders the new green map while older work is pending")
	release.post()
	await wait_preview(editor)
	check(editor.preview.pending.albedo_texture.get_size() == Vector2(1024, 512), "replacement reaches original resolution after cancelled work drains")
	check(editor.preview.pending.albedo_texture.get_image().get_pixel(0, 0).g > 0.9, "late previous-material pixels cannot overwrite the replacement")
	var current: Material = editor.preview.pending
	editor.import_button.pressed.emit()
	editor.import_picker.canceled.emit()
	editor.import_picker.hide()
	check(editor.preview.pending == current, "cancelling reselection preserves the current preview")
	editor.import_button.pressed.emit()
	editor.import_picker.files_selected.emit(PackedStringArray([original_path]))
	await wait_task(editor.task)
	await wait_preview(editor)
	check(editor.preview.pending.albedo_texture.get_image().get_pixel(0, 0).r > 0.5 and editor.preview.pending.albedo_texture.get_image().get_pixel(0, 0).g < 0.5, "third import replaces the preview again without closing the editor")

func resolution_checks(editor, folder: String):
	check(editor.texture_size.output_size() == Vector2i.ZERO, "Original is the default output resolution")
	var original := Library.resolve_draft(Library.capture(editor.material(), editor._draft_images))
	var outputs: Array[Dictionary] = []
	var receive := func(result): outputs.append(result)
	editor.created.connect(receive)
	editor.texture_size.slider.value = editor.texture_size._stops.find(512)
	check(editor.texture_size.width.value == 512 and editor.texture_size.height.value == 256, "slider reports output dimensions in linked X/Y fields")
	editor._create()
	await wait_task(editor.task)
	check(outputs.size() == 1 and outputs[0].source.get_image_copy(&"albedo").get_size() == Vector2i(512, 256), "Create hands the reduced source to painting and saving")
	outputs[0].name = "Reduced"
	var saved := Library.save_new(outputs[0], folder)
	var pixels := Image.new()
	pixels.load_png_from_buffer(FileAccess.get_file_as_bytes(saved.path.get_base_dir().path_join("textures/albedo.png")))
	check(saved.ok and pixels.get_size() == Vector2i(512, 256), "saved PNG uses selected output dimensions")
	editor.texture_size.width.value = 333
	check(editor.texture_size.output_size() == Vector2i(333, 167), "custom X keeps proportions without overwriting the entered value")
	editor.texture_size.height.value = 100
	check(editor.texture_size.output_size() == Vector2i(200, 100), "custom Y updates linked X")
	editor.texture_size.link.button_pressed = false
	editor.texture_size.width.value = 300
	check(editor.texture_size.output_size() == Vector2i(300, 100), "unlink permits independent dimensions")
	editor.texture_size.link.button_pressed = true
	editor.texture_size.height.value = 50
	check(editor.texture_size.output_size() == Vector2i(150, 50), "relink preserves the current custom proportions")
	editor._create()
	await wait_task(editor.task)
	check(outputs.size() == 2 and outputs[1].source.get_image_copy(&"albedo").get_size() == Vector2i(150, 50), "custom non-square dimensions reach the creation worker")
	editor.texture_size._buttons[-1].pressed.emit()
	check(editor.texture_size.width.value == 1024 and editor.texture_size.height.value == 512, "Original restores the detected X/Y values")
	editor._create()
	await wait_task(editor.task)
	check(outputs.size() == 3 and outputs[2].source.get_fingerprint() == original.source.get_fingerprint(), "returning to Original restores exact pixels without cumulative resizing")
	check(editor._draft_images[&"albedo"].get_size() == Vector2i(1024, 512), "Create never replaces full-resolution draft images")
	editor.created.disconnect(receive)
	check(Library.fitted_size(Vector2i(3000, 2000), 1024) == Vector2i(1024, 683), "non-square dimensions retain aspect ratio to nearest pixel")
	check(Library.fitted_size(Vector2i(1, 4096), 512) == Vector2i(1, 512), "very thin maps never collapse to zero")
	check(Library.fitted_size(Vector2i(128, 64), 512) == Vector2i(128, 64), "smaller maps are never enlarged")
	# Channel conversion still applies factors, selectors and normal reconstruction after resizing.
	var material := StandardMaterial3D.new()
	var map := Image.create_empty(8, 4, false, Image.FORMAT_RGBA8)
	map.fill(Color(0.75, 0.5, 1, 1))
	for channel in Library.Source.CHANNELS: material.set(str(channel) + "_texture", ImageTexture.create_from_image(map))
	var small_map := Image.create_empty(2, 1, false, Image.FORMAT_RGBA8)
	small_map.fill(Color(0.75, 0.5, 1, 1))
	material.heightmap_texture = ImageTexture.create_from_image(small_map)
	material.normal_enabled = true
	material.ao_enabled = true
	material.emission_enabled = true
	material.emission = Color.WHITE
	material.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	material.heightmap_enabled = true
	material.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	material.roughness = 0.6
	material.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	material.metallic = 0.8
	material.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	var draft := Library.capture(material)
	draft.texture_size = Vector2i(4, 2)
	var reduced := Library.resolve_draft(draft)
	check(reduced.ok, "all six channels resolve with a size limit")
	for channel in Library.Source.CHANNELS:
		var result: Image = reduced.source.get_image_copy(channel)
		check(result.get_size() == Vector2i(4, 2) and not result.has_mipmaps(), "all maps use shared X/Y dimensions: " + str(channel))
	check(absf(reduced.source.get_image_copy(&"roughness").get_pixel(0, 0).r - 0.3) < 0.01, "roughness selector and factor survive resizing")
	check(absf(reduced.source.get_image_copy(&"metallic").get_pixel(0, 0).r - 0.6) < 0.01, "metallic factor survives resizing")
	check(absf(reduced.source.get_image_copy(&"ao").get_pixel(0, 0).r - 0.5) < 0.01, "AO selector survives resizing")
	check(absf(reduced.source.get_image_copy(&"heightmap").get_pixel(0, 0).r - (1.0 - 0.25 * material.heightmap_scale / 16.0)) < 0.01, "height retains its depth with a mixed-resolution set")
	var normal: Color = reduced.source.get_image_copy(&"normal").get_pixel(0, 0)
	check(absf(Vector3(normal.r * 2 - 1, normal.g * 2 - 1, normal.b * 2 - 1).length() - 1) < 0.02, "resized normals are reconstructed as unit directions")
	check(map.get_size() == Vector2i(8, 4) and material.normal_texture.get_size() == Vector2(8, 4), "Godot material textures and captured input remain unchanged")
	draft.texture_size = Vector2i.ZERO
	var restored := Library.resolve_draft(draft)
	check(restored.source.get_image_copy(&"heightmap").get_size() == Vector2i(2, 1) and restored.source.get_image_copy(&"albedo").get_size() == Vector2i(8, 4), "Original restores each map's own size in mixed packs")
	draft.texture_size = Vector2i(0, 2)
	check(not Library.resolve_draft(draft).ok, "partial zero dimensions are rejected")
	draft.texture_size = Vector2i(16384, 16384)
	check(not Library.resolve_draft(draft).ok, "oversized custom output is rejected before allocation")
	draft.texture_size = Vector2i.ZERO
	draft.max_texture_size = -1
	check(not Library.resolve_draft(draft).ok, "invalid size limits fail without modifying sources")
