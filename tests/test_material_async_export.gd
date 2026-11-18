extends "res://tests/test_material_refinement.gd"
const Exporter := preload("res://addons/GDDraw/gddraw_material_export.gd")

class CancelAfterMap extends Prepare.Job:
	var calls := 0
	func report(message: String, value: float) -> bool:
		calls += 1
		if calls == 2: cancel()
		return super.report(message, value)

func _run() -> void:
	await snapshot_and_cancel()
	await share_pending_bake()
	print("Asynchronous material export: %d assertions, %d failures" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)

func snapshot_and_cancel() -> void:
	var target = base_target(Vector2i(16, 16))
	target.replace_material_source(target.selected_layer_id, Source.create(Color.RED, 0.2))
	var exact: Dictionary = target.composite_channels()
	var directory := "res://async_export_%d" % Time.get_ticks_usec()
	var prepared := Exporter.prepare_write(target, directory + "/material.tres", [], true)
	check(prepared.status == "ok", "scene validation creates export snapshot")
	target.replace_material_source(target.selected_layer_id, Source.create(Color.BLUE, 0.8))
	var job := Prepare.Job.new()
	job.start(func(task): return Exporter.write_prepared(prepared, task))
	while job.running(): await process_frame
	var result := job.finish()
	check(result.status == "ok", "worker bakes and writes all channels")
	for channel in Source.CHANNELS:
		check(result.images[channel].get_data() == exact[channel].get_data(), "snapshot isolates concurrent artwork edits: " + str(channel))
	check(result.content_key != Exporter.content_key(target), "export receipt retains original revision for publication validation")
	var textures := {}
	for channel in Source.CHANNELS: textures[channel] = ImageTexture.create_from_image(result.images[channel])
	check(Exporter.finish(target, [], result, textures, null, true).status == "error", "changed artwork cannot publish the stale export")
	Exporter.discard_pending(result)
	prepared = Exporter.prepare_write(target, directory + "/cancelled.tres", [], true)
	var cancelled := CancelAfterMap.new()
	cancelled.start(func(task): return Exporter.write_prepared(prepared, task))
	while cancelled.running(): await process_frame
	check(cancelled.finish().status == "error", "writer reports cancellation between maps")
	for channel in Source.CHANNELS:
		check(not FileAccess.file_exists(prepared.paths[channel]) and not FileAccess.file_exists(prepared.paths[channel] + ".import"), "cancellation removes staged output only: " + str(channel))

func share_pending_bake() -> void:
	var dock := ResponsiveDock.new()
	root.add_child(dock)
	await process_frame
	var target = base_target(Vector2i(16, 16))
	target.target_id = "export-refinement"
	dock._layer_session.paint_targets.append(target)
	var albedo: Image = target.composite()
	dock._material_3d_channels[target.target_id] = {&"albedo": {"image": albedo, "texture": ImageTexture.create_from_image(albedo)}, "deferred": true}
	dock._promote_deferred_material_preview(target)
	check(dock._material_export_preview(target).get("waiting", false), "save shares an existing pending revision")
	var worker = dock._material_refinement
	worker.can_publish = func(): return false
	var deadline := Time.get_ticks_msec() + 5000
	while (worker._job or worker._active.is_empty()) and Time.get_ticks_msec() < deadline: await process_frame
	var preview: Dictionary = dock._material_export_preview(target)
	check(not preview.get("waiting", false) and preview.get("cache", {}).size() >= Source.CHANNELS.size(), "save can consume completed CPU maps before GPU uploads")
	var prepared := Exporter.prepare_write(target, "res://shared_bake_%d/material.tres" % Time.get_ticks_usec(), [], true, preview.cache)
	check(prepared.cached.size() == Source.CHANNELS.size() and prepared.target == null, "all current channels avoid another snapshot and bake")
	var job := Prepare.Job.new()
	job.start(func(task): return Exporter.write_prepared(prepared, task))
	while job.running(): await process_frame
	var result := job.finish()
	check(result.status == "ok" and result.timings.cached_channels == Source.CHANNELS.size(), "shared revision exports without recomposition")
	Exporter.discard_pending(result)
	dock.free()
	await process_frame
