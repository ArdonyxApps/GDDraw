extends "res://tests/test_material_export.gd"

func _run() -> void:
	output_dir = "res://material_save_performance/run_%d" % Time.get_ticks_usec()
	await reuse_workflow()
	print("Material save performance: %d assertions, %d failures" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)

func complete(target, pending: Dictionary) -> Dictionary:
	var textures := {}
	for channel in Export.CHANNELS: textures[channel] = ImageTexture.create_from_image(pending.images[channel])
	return Export.finish(target, [], pending, textures, null, true)

func reuse_workflow() -> void:
	var dock := InputDock.new()
	root.add_child(dock)
	await process_frame
	dock._layer_session.initialize_2d(Vector2i(16, 16))
	var target = dock._layer_session.get_active_target()
	var mask := Image.create_empty(16, 16, false, Image.FORMAT_R8)
	mask.fill(Color.WHITE)
	var layer_id: String = target.add_material_layer(Payload.create(Payload.Source.create(Color.RED, 0.3, 0.7), mask))
	var cache: Dictionary = dock._material_surface_channels(target)
	var cold := Export.write_textures(target, output_dir + "/cold.tres", [], true)
	var pending := Export.write_textures(target, output_dir + "/cached.tres", [], true, cache)
	check(cold.status == "ok" and pending.status == "ok", "cached and cold saves prepare")
	check(pending.timings.cached_channels == Export.CHANNELS.size() and cold.timings.cached_channels == 0, "matching preview skips all material channel bakes")
	for channel in Export.CHANNELS:
		check(cold.images[channel].get_data() == pending.images[channel].get_data(), "cached export exactly matches compositor: " + str(channel))
	var path: String = pending.paths.material
	var finished := complete(target, pending)
	check(finished.status == "ok" and finished.record.channel_receipts.size() == Export.CHANNELS.size(), "saved material records every channel fingerprint")
	var first_paths: Dictionary = finished.record.paths.duplicate()
	Export.discard_pending(cold)
	# No changed pixels means no new files and no unnecessary import work.
	pending = Export.write_textures(target, path, [], true, cache)
	check(pending.timings.reused_channels == Export.CHANNELS.size() and pending.written.is_empty(), "unchanged update reuses every channel texture")
	check(pending.paths == first_paths, "unchanged update retains exact texture paths")
	Export.discard_pending(pending)
	for channel in Export.CHANNELS: check(FileAccess.file_exists(first_paths[channel]), "cleanup never removes reused channel: " + str(channel))
	dock._sync_canvas_to_active_layer()
	dock._show_material_export_review()
	dock._save_3d_batch_dialog.save_layered.set_pressed_no_signal(false)
	dock._start_3d_batch_save(false)
	var requested_import := false
	for step in range(600):
		if dock._batch_texture_save_stage == dock.BatchTextureSaveStage.WAITING_TO_SCAN: requested_import = true
		dock._advance_3d_batch_save_workflow()
		await process_frame
		if dock._batch_texture_save_stage == dock.BatchTextureSaveStage.IDLE: break
	check(not requested_import and dock._batch_texture_save_stage == dock.BatchTextureSaveStage.IDLE, "unchanged batch skips pre-import filesystem scan")
	check(dock._last_material_save_timings.materials[0].written_channels == 0 and dock._last_material_save_timings.materials[0].reused_channels == Export.CHANNELS.size(), "unchanged batch publishes with zero new texture imports")
	# Change only albedo. A stale preview must not be reused, even at the same size.
	target.replace_material_source(layer_id, Payload.Source.create(Color.BLUE, 0.3, 0.7))
	pending = Export.write_textures(target, path, [], true, cache)
	check(pending.timings.cached_channels == 0, "stale preview revision falls back to baking")
	check(pending.timings.written_channels == 1 and pending.timings.reused_channels == Export.CHANNELS.size() - 1, "albedo-only edit writes one map")
	check(pending.paths.albedo != first_paths.albedo and pending.images.albedo.get_pixel(2, 2) == Color.BLUE, "new albedo reflects current artwork")
	for channel in Export.CHANNELS:
		if channel != &"albedo": check(pending.paths[channel] == first_paths[channel], "unchanged map retains previous file: " + str(channel))
	check(complete(target, pending).status == "ok", "mixed old and new channel paths publish")
	var archive := output_dir + "/artwork.gddraw"
	var reopened = dock._layer_session.get_script().new()
	check(Document.save_session(dock._layer_session, archive).ok and Document.load_into_session(archive, reopened).ok, "channel receipts survive archive round trip")
	var reopened_pending := Export.write_textures(reopened.get_active_target(), path, [], true)
	check(reopened_pending.timings.reused_channels == Export.CHANNELS.size(), "reopened project can reuse all unchanged channels")
	Export.discard_pending(reopened_pending)
	# Live brush previews and malformed cached channels must never reach output.
	cache = dock._material_surface_channels(target)
	cache.live = true
	pending = Export.write_textures(target, path, [], true, cache)
	check(pending.timings.cached_channels == 0 and pending.timings.reused_channels == Export.CHANNELS.size(), "uncommitted stroke preview is ignored")
	Export.discard_pending(pending)
	cache.live = false
	var valid_image: Image = cache.roughness.image
	cache.roughness.image = Image.create_empty(4, 4, false, Image.FORMAT_R8)
	pending = Export.write_textures(target, path, [], true, cache)
	check(pending.timings.cached_channels == Export.CHANNELS.size() - 1 and pending.timings.reused_channels == Export.CHANNELS.size(), "wrong-size cached channel is recomposed correctly")
	Export.discard_pending(pending)
	cache.roughness.image = valid_image
	pending = Export.write_textures(target, path, [], true, cache)
	cache.albedo.image.fill(Color.GREEN)
	check(pending.images.albedo.get_pixel(2, 2) == Color.BLUE, "pending export owns pixels independent of mutable preview")
	Export.discard_pending(pending)
	dock._material_3d_channels.clear()
	# A changed external PNG is preserved and replaced by a new owned revision.
	var old_roughness: String = target.binding.material_export.paths.roughness
	var original_bytes := FileAccess.get_file_as_bytes(old_roughness)
	var altered := Image.create_empty(16, 16, false, Image.FORMAT_R8)
	altered.fill(Color.WHITE)
	altered.save_png(old_roughness)
	var external_hash := FileAccess.get_sha256(old_roughness)
	pending = Export.write_textures(target, path, [], true)
	check(pending.timings.written_channels == 1 and pending.paths.roughness != old_roughness, "externally modified PNG is not reused")
	Export.discard_pending(pending)
	check(FileAccess.get_sha256(old_roughness) == external_hash and not FileAccess.file_exists(pending.paths.roughness), "failed export preserves external edit and removes only new output")
	var file := FileAccess.open(old_roughness, FileAccess.WRITE)
	file.store_buffer(original_bytes)
	file.close()
	# Editing a reused map between staging and publishing invalidates the save.
	pending = Export.write_textures(target, path, [], true)
	altered.save_png(old_roughness)
	var material_hash := FileAccess.get_sha256(path)
	check(complete(target, pending).status == "error" and FileAccess.get_sha256(path) == material_hash, "reuse race cannot publish altered channel files")
	Export.discard_pending(pending)
	file = FileAccess.open(old_roughness, FileAccess.WRITE)
	file.store_buffer(original_bytes)
	file.close()
	var config := ConfigFile.new()
	config.load(old_roughness + ".import")
	config.set_value("params", "process/channel_remap/red", 1)
	config.save(old_roughness + ".import")
	pending = Export.write_textures(target, path, [], true)
	check(pending.paths.roughness != old_roughness and pending.timings.reused_channels == Export.CHANNELS.size() - 1, "changed import settings require a fresh map")
	Export.discard_pending(pending)
	dock.free()
	await process_frame
