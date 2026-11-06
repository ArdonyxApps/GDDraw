extends SceneTree
const Library := preload("res://addons/GDDraw/gddraw_material_library.gd")
const Asset := preload("res://addons/GDDraw/gddraw_material_asset.gd")
const MaterialPanel :=  preload("res://addons/GDDraw/gddraw_material_panel.gd")
const Editor := preload("res://addons/GDDraw/gddraw_material_editor.gd")
var checks := 0
var failures := 0

class Settings extends RefCounted:
	var values := {}
	func get_project_metadata(_section, key, fallback): return values.get(key, fallback)
	func set_project_metadata(_section, key, value): values[key] = value

func _initialize() -> void: _run.call_deferred()
func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)
func wait_task(task) -> void:
	var deadline := Time.get_ticks_msec() + 20000
	while task.busy() and Time.get_ticks_msec() < deadline: await create_timer(0.01).timeout
	check(not task.busy(), "task finishes")

func _run() -> void:
	if "--reload" in OS.get_cmdline_user_args():
		_reload()
		return
	await preview_reset()
	var folder := "res://material_edit_fixture/run_%d" % Time.get_ticks_usec()
	var image := Image.create_empty(32, 32, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.6, 0.3, 0.2))
	var height := Image.create_empty(32, 32, false, Image.FORMAT_RF)
	height.fill(Color(0.85, 0, 0))
	var initial := StandardMaterial3D.new()
	initial.albedo_texture = ImageTexture.create_from_image(image)
	Library.Source.HeightMap.configure(initial, ImageTexture.create_from_image(height))
	var choice := Library.resolve(initial)
	choice.name = "Original Name"
	choice.import_sources = PackedStringArray([folder.path_join("original.zip")])
	var saved := Library.save_new(choice, folder)
	check(saved.ok, "fixture creates material")
	var path: String = saved.path
	saved.material.cull_mode = BaseMaterial3D.CULL_DISABLED
	ResourceSaver.save(saved.material, path)
	var source_texture: String = path.get_base_dir().path_join("textures/albedo.png")
	var texture_hash := FileAccess.get_sha256(source_texture)
	var uid := ResourceLoader.get_resource_uid(path)
	if uid == -1:
		uid = ResourceUID.create_id()
		Asset.Export._set_material_uid(path, uid)
		ResourceUID.add_id(uid, path)
	var rename := Asset.rename_material(path, "My Display Name")
	check(rename.ok and rename.path == path and rename.material.resource_name == "My Display Name", "rename preserves file path")
	check(ResourceLoader.get_resource_uid(path) == uid, "rename preserves UID")
	check(FileAccess.get_sha256(source_texture) == texture_hash, "rename leaves texture bytes unchanged")
	check(not Asset.rename_material(path, " ").ok, "blank rename rejected")
	check(not Asset.writable("res://addons/GDDraw/resources/materials/test.tres"), "plugin assets protected")
	var settings := Settings.new()
	settings.values.material_directory = folder
	var panel := MaterialPanel.new()
	preload("res://tests/material_fixtures.gd").use_library(panel)
	panel.references = panel.References.new(folder + "/library.json")
	root.add_child(panel)
	panel.configure(settings)
	panel.chosen = choice.duplicate()
	panel.chosen.path = path
	panel._update_labels()
	panel.material_name.text = "Stone Surface"
	panel._rename_material()
	check(settings.values.material_display_names[path] == "Stone Surface", "display names persisted for lazy discovery")
	panel.rescan(false)
	panel.grid.set_filter("stone surface")
	check(panel.grid.visible_indices.size() == 1, "search uses renamed display name without eager texture loads")
	panel.grid.set_filter("")
	var selected := panel.chosen.duplicate()
	panel._context_requested(1, Vector2.ZERO)
	check(panel.chosen == selected and panel._context_entry.name == "Polished metal", "right click targets tile without changing paint material")
	check(panel.context_menu.is_item_disabled(panel.context_menu.get_item_index(4)), "built-in delete disabled")
	panel.context_menu.hide()
	panel.editor.open_material({"path": path})
	check(panel.editor.edit_path == path and panel.editor.title_edit.text == "Stone Surface", "editor loads saved material")
	check(panel.editor.import_sources == choice.import_sources, "original import source retained")
	panel.editor.title_edit.text = "Updated Stone"
	panel.editor.displacement_controls.toggle.button_pressed = true
	panel.editor.displacement_controls.amount.value = 0.12
	panel.editor.displacement_controls.center_displacement.button_pressed = true
	var before := FileAccess.get_sha256(path)
	panel.editor._create()
	await wait_task(panel.editor.task)
	check(not panel.editor.visible and panel.chosen.path == path, "Save Changes closes and keeps material path")
	check(FileAccess.get_sha256(path) != before and ResourceLoader.get_resource_uid(path) == uid, "update publishes new resource with stable UID")
	check(panel._saved_material is ShaderMaterial, "existing standard material can enable displacement")
	check(FileAccess.get_sha256(source_texture) == texture_hash, "edited textures never overwrite shared originals")
	check(panel.chosen.source.get_displacement().amount == 0.12, "saved displacement amount survives resolve")
	check(panel.chosen.source.get_displacement().center_displacement and panel._saved_material.get_shader_parameter("center_displacement"), "Save Changes persists centered displacement")
	var authored := Library.Displacement.standard(panel._saved_material)
	check(authored.cull_mode == BaseMaterial3D.CULL_DISABLED, "editing preserves culling outside exposed controls")
	check(authored.heightmap_texture.get_image().get_format() == Image.FORMAT_RF, "float height preserved through edit")
	check(authored.albedo_texture.resource_path.contains("/revisions/"), "update uses separate texture revision")
	check(panel.library.entries.size() == 3, "texture revisions create no duplicate library tiles")
	var update := panel.chosen.duplicate()
	var hash := FileAccess.get_sha256(path)
	var staged := Asset.prepare_update(update, path, hash)
	var changed := Asset.rename_material(path, "Concurrent Edit")
	check(changed.ok, "concurrent edit fixture saved")
	var conflict := Asset.finish_update(staged)
	check(not conflict.ok and not DirAccess.dir_exists_absolute(staged.destination), "concurrent update rejected and staged files removed")
	check(ResourceLoader.load(path, "Material", ResourceLoader.CACHE_MODE_IGNORE).resource_name == "Concurrent Edit", "concurrent changes preserved")
	var before_copy := FileAccess.get_sha256(path)
	panel.editor.open_material({"path": path})
	panel.editor.custom_action.emit("copy")
	check(panel.editor.destination_picker.visible, "Save Copy reviews a destination before writing")
	panel.editor.destination_picker.file_selected.emit(path.get_base_dir().path_join("Concurrent Edit copy.tres"))
	await wait_task(panel.editor.task)
	check(panel.chosen.path != path and panel.chosen.name == "Concurrent Edit copy", "Save Copy creates independent material with suggested name")
	check(FileAccess.get_sha256(path) == before_copy, "Save Copy leaves original material unchanged")
	panel.editor.open_material({"path": path})
	panel.editor.zoom.set_zoom(2)
	check(panel.editor.preview.zoom == 2, "editor zoom controls sphere")
	panel.editor.title_edit.text = "Discard Me"
	panel.editor.hide()
	check(panel.editor.textures.is_empty() and panel.editor._draft_images.is_empty() and panel.editor.title_edit.text.is_empty(), "close clears form and source images")
	check(panel.editor.preview.pending == null and panel.editor.zoom.value == 1, "close clears preview and zoom")
	panel.editor.open_new()
	check(panel.editor.edit_path.is_empty() and panel.editor.color.color == Color.WHITE and panel.editor.texture_size.output_size() == Vector2i.ZERO, "New starts with defaults")
	panel.editor.show_message("Skipped extra files", false)
	check(not panel.editor.notice.visible and panel.editor.info_button.tooltip_text == "Skipped extra files", "import details stay in info control")
	panel.editor.show_message("Cannot save")
	check(panel.editor.notice.visible, "blocking errors remain visible")
	panel.editor.hide()
	panel.zoom.set_zoom(2)
	check(panel.selected_preview.zoom == 2 and panel.zoom.value == 2, "panel zoom updates the active material preview")
	var scene := Node3D.new()
	var box := CSGBox3D.new()
	box.material = saved.material
	scene.add_child(box)
	var mesh := MeshInstance3D.new()
	mesh.mesh = PlaneMesh.new()
	mesh.mesh.material = saved.material
	scene.add_child(mesh)
	var other := MeshInstance3D.new()
	other.material_override = StandardMaterial3D.new()
	scene.add_child(other)
	var assignments := Asset.scene_assignments(scene, path, saved.material)
	check(assignments.size() == 2, "type conversion finds CSG and mesh assignments without touching unrelated materials")
	for assignment in assignments:
		if assignment.has("slot"): assignment.node.set_surface_override_material(assignment.slot, panel._saved_material)
		else: assignment.node.set(assignment.property, panel._saved_material)
	check(box.material is ShaderMaterial and mesh.get_surface_override_material(0) is ShaderMaterial, "type conversion installs the saved shader")
	check(mesh.mesh.material == saved.material, "type conversion preserves shared mesh resources")
	scene.free()
	var marker := FileAccess.open("res://material-edit-latest.txt", FileAccess.WRITE)
	marker.store_string(path)
	marker.close()
	panel.queue_free()
	await process_frame
	print("Material editing: %d assertions, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)

func preview_reset() -> void:
	root.size = Vector2i(1000, 800)
	root.gui_embed_subwindows = true
	var editor := Editor.new()
	root.add_child(editor)
	editor.open_new()
	var image := Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
	image.fill(Color.RED)
	var previous := StandardMaterial3D.new()
	previous.albedo_texture = ImageTexture.create_from_image(image)
	editor.textures[&"albedo"] = previous.albedo_texture
	editor.preview.show_material(previous)
	if DisplayServer.get_name() != "headless":
		for frame in 4: await RenderingServer.frame_post_draw
		var pixel := editor.preview.texture.get_image().get_pixel(192, 192)
		check(pixel.r > pixel.g + 0.2, "previous material is visibly red before reset")
	# Hold real worker output until after New opens, even if cancellation arrives.
	var release := Semaphore.new()
	var old_job := Library.Job.new()
	editor._preview_work_key = editor._preview_key()
	editor._preview_job = old_job
	check(old_job.start(func(job):
		job.report("Waiting for reset", 0.0)
		release.wait()
		return {"ok": true, "images": {&"albedo": image}}
	) == OK, "start previous session preview work")
	var deadline := Time.get_ticks_msec() + 5000
	while old_job.status().message != "Waiting for reset" and Time.get_ticks_msec() < deadline:
		await create_timer(0.001).timeout
	check(old_job.status().message == "Waiting for reset", "preview job is in flight before reset")
	editor.hide()
	check(editor.preview.pending == null and editor.preview.texture == null, "closing detaches the old rendered image immediately")
	editor.open_new()
	check(editor.preview.pending != null and editor.preview.pending.albedo_texture == null and editor.preview.pending.albedo_color == Color.WHITE, "New displays a fresh material without waiting for an edit or timer")
	release.post()
	deadline = Time.get_ticks_msec() + 5000
	while editor._preview_job and Time.get_ticks_msec() < deadline:
		await create_timer(0.001).timeout
	check(editor._preview_job == null and old_job.cancelled(), "cancelled worker is drained after New opens")
	check(editor._preview_textures.is_empty() and editor.preview.pending != null and editor.preview.pending.albedo_texture == null, "late preview result cannot restore the previous texture")
	if DisplayServer.get_name() != "headless":
		for frame in 4: await RenderingServer.frame_post_draw
		var pixel := editor.preview.texture.get_image().get_pixel(192, 192)
		check(pixel.g > 0.3 and absf(pixel.r - pixel.g) < 0.15, "New renders a neutral sphere instead of the previous red material")
	editor.hide()
	editor.queue_free()
	await process_frame

func _reload() -> void:
	var path := FileAccess.get_file_as_string("res://material-edit-latest.txt")
	var material := ResourceLoader.load(path, "Material", ResourceLoader.CACHE_MODE_IGNORE)
	check(material is ShaderMaterial, "edited shader loads in a fresh process")
	check(material.resource_name == "Concurrent Edit", "renamed display name persists")
	check(ResourceLoader.get_resource_uid(path) != -1, "edited resource has a stable UID")
	var standard := Library.Displacement.standard(material)
	check(standard != null and standard.cull_mode == BaseMaterial3D.CULL_DISABLED, "saved shader preserves surface flags")
	check(standard.heightmap_texture is CompressedTexture2D and standard.albedo_texture is CompressedTexture2D, "edited external maps import and reload")
	check(absf(standard.heightmap_texture.get_image().get_pixel(0, 0).r - 0.85) < 0.00001, "edited height retains float precision after Godot import")
	check(material.has_meta("gddraw_import_sources"), "import provenance persists")
	print("Material editing reload: %d assertions, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)
