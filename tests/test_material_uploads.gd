extends "res://tests/test_material_refinement.gd"

class FinishedJob extends "res://addons/GDDraw/gddraw_material_job.gd":
	var result := {}
	func running() -> bool: return false
	func finish() -> Dictionary: return result

class SimulatedUploads extends Refinement:
	var clock := 0
	var cost := 100
	var costs := {}
	var uploaded: Array = []
	var allowed := true
	var valid := true
	var after_upload: Callable
	func _upload_ticks_usec() -> int: return clock
	func _upload_channel(channel: StringName, entry: Dictionary) -> void:
		uploaded.append(channel)
		clock += int(costs.get(channel, cost))
		entry["uploaded"] = true
		if after_upload.is_valid(): after_upload.call(channel)

class MeasuredUploads extends Refinement:
	var upload_usec := 0
	var upload_calls := 0
	func _upload_channel(channel: StringName, entry: Dictionary) -> void:
		var started := Time.get_ticks_usec()
		super._upload_channel(channel, entry)
		upload_usec += Time.get_ticks_usec() - started
		upload_calls += 1

class PreviousUploads extends MeasuredUploads:
	# Previous scheduling only: keep the same native upload/height-statistics work.
	func _process(_delta: float) -> void:
		if _job:
			_upload = _job.finish().channels
			_job = null
			_channels = _upload.keys()
			return
		if not _channels.is_empty():
			var channel: StringName = _channels.pop_front()
			_upload_channel(channel, _upload[channel])
			return
		var active := _active
		var channels := _upload
		_discard_uploads()
		completed.emit(active.id, active.key, channels)


func _run() -> void:
	small_batches_and_finished_jobs()
	time_and_estimates()
	byte_budget_and_oversized_maps()
	paused_cancelled_and_replaced()
	estimate_history()
	await navigation_gate()
	if "--benchmark" in OS.get_cmdline_user_args(): await benchmark_uploads()
	print("Material uploads: %d assertions, %d failures" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)


func stage(worker, images: Dictionary, publications: Array) -> void:
	worker.accepts = func(_id, _key): return true
	worker._active = {"id": "target", "key": "revision"}
	for channel in images: worker._upload[channel] = {"image": images[channel]}
	worker._channels = worker._upload.keys()
	worker.completed.connect(func(_id, key, channels): publications.append({"key": key, "channels": channels}))
	worker.set_process(false)


func simulated(images: Dictionary, publications: Array):
	var worker := SimulatedUploads.new()
	stage(worker, images, publications)
	worker.accepts = func(_id, _key): return worker.valid
	worker.can_publish = func(): return worker.allowed
	return worker


func small_images() -> Dictionary:
	var image := image_filled(Vector2i(16, 16), Color.WHITE, Image.FORMAT_R8)
	return {&"roughness": image, &"metallic": image, &"normal": image, &"ao": image, &"heightmap": image}


func finished_job(worker) -> void:
	var job := FinishedJob.new()
	job.result = {"ok": true, "channels": worker._upload}
	worker._upload = {}
	worker._channels = []
	worker._job = job


func small_batches_and_finished_jobs() -> void:
	var publications: Array = []
	var worker = simulated(small_images(), publications)
	worker._process(0.0)
	check(worker.uploaded.size() == 5 and publications.size() == 1 and not worker.busy(), "small maps upload and publish in one callback")
	check(publications[0].channels.values().all(func(entry): return entry.get("uploaded", false)), "publication contains every completed map")
	worker.free()
	publications.clear()
	worker = simulated(small_images(), publications)
	finished_job(worker)
	worker._process(0.0)
	check(worker._job == null and worker.uploaded.size() == 5 and publications.size() == 1, "finished CPU work uploads and publishes without extra frame gaps")
	worker.free()
	publications.clear()
	worker = simulated({}, publications)
	finished_job(worker)
	worker._process(0.0)
	check(publications.size() == 1 and publications[0].channels.is_empty() and not worker.busy(), "no-change worker result publishes immediately")
	worker.free()


func time_and_estimates() -> void:
	var publications: Array = []
	var worker = simulated(small_images(), publications)
	worker.cost = 2500
	for frame in 5:
		worker._process(0.0)
		check(worker.uploaded.size() == frame + 1, "one slow call stops further uploads for this frame")
		check(publications.size() == (1 if frame == 4 else 0), "slow batch publishes atomically on its last upload")
	worker.free()
	publications.clear()
	var images := small_images()
	worker = simulated({&"roughness": images.roughness, &"normal": image_filled(Vector2i(16, 16), Color.WHITE)}, publications)
	worker.costs = {&"roughness": 800, &"normal": 1500}
	worker._record_upload_cost(worker._upload.normal.image, 1500)
	worker._process(0.0)
	check(worker.uploaded == [&"roughness"] and worker.clock == 800, "estimate defers the next call before it would exceed the time budget")
	worker._process(0.0)
	check(publications.size() == 1 and worker.uploaded.size() == 2, "deferred estimated cost progresses next frame")
	worker.free()
	publications.clear()
	worker = simulated(small_images(), publications)
	worker.cost = 3000
	worker._record_upload_cost(worker._upload.roughness.image, 3000)
	worker._process(0.0)
	check(worker.uploaded.size() == 1, "an estimate above the entire budget cannot starve the first upload")
	worker.free()


func byte_budget_and_oversized_maps() -> void:
	var publications: Array = []
	var image := image_filled(Vector2i(4096, 4096), Color.WHITE, Image.FORMAT_R8)
	var worker = simulated({&"roughness": image, &"metallic": image, &"ao": image}, publications)
	worker._process(0.0)
	check(worker.uploaded.size() == 2 and publications.is_empty(), "32 MiB byte budget allows exactly two 16 MiB maps")
	worker._process(0.0)
	check(publications.size() == 1 and worker.uploaded.size() == 3, "last byte-limited map publishes without another frame")
	worker.free()
	var oversized := image_filled(Vector2i(4096, 4096), Color.WHITE)
	var small := image_filled(Vector2i.ONE, Color.WHITE, Image.FORMAT_R8)
	for large_first in [false, true]:
		publications.clear()
		var images := {&"normal": oversized, &"ao": small} if large_first else {&"ao": small, &"normal": oversized}
		worker = simulated(images, publications)
		worker._record_upload_cost(oversized, 100)
		worker._process(0.0)
		check(worker.uploaded.size() == 1 and publications.is_empty(), "oversized map never shares a frame, regardless of order")
		worker._process(0.0)
		check(worker.uploaded.size() == 2 and publications.size() == 1, "oversized map makes progress and batch publishes")
		worker.free()


func paused_cancelled_and_replaced() -> void:
	var publications: Array = []
	var worker = simulated(small_images(), publications)
	finished_job(worker)
	worker.allowed = false
	worker._process(0.0)
	check(worker._job == null and worker.uploaded.is_empty() and publications.is_empty() and worker.busy(), "input gate allows completed CPU handoff but prevents uploads")
	worker.allowed = true
	worker.after_upload = func(channel):
		if channel == &"roughness": worker.allowed = false
	worker._process(0.0)
	check(worker.uploaded.size() == 1 and publications.is_empty(), "input gate is checked between uploads")
	worker.allowed = true
	worker._process(0.0)
	check(worker.uploaded.size() == 5 and publications.size() == 1, "remaining batch resumes after input")
	worker.free()
	publications.clear()
	worker = simulated(small_images(), publications)
	worker.after_upload = func(channel):
		if channel == &"heightmap": worker.allowed = false
	worker._process(0.0)
	check(worker.uploaded.size() == 5 and publications.is_empty() and worker.busy(), "input beginning on the last upload still delays publication")
	worker.allowed = true
	worker._process(0.0)
	check(worker.uploaded.size() == 5 and publications.size() == 1, "delayed final publication does not repeat uploads")
	worker.free()
	for last_channel in [&"roughness", &"heightmap"]:
		publications.clear()
		worker = simulated(small_images(), publications)
		worker.after_upload = func(channel):
			if channel == last_channel: worker.valid = false
		worker._process(0.0)
		check(publications.is_empty() and not worker.busy() and worker._upload.is_empty(), "stale batch discarded during upload or just before publication")
		worker.free()
	publications.clear()
	worker = simulated(small_images(), publications)
	worker.after_upload = func(_channel): worker.clear()
	worker._process(0.0)
	check(worker.uploaded.size() == 1 and publications.is_empty() and not worker.busy(), "clear during upload cannot publish a partial batch")
	worker.free()
	worker = simulated(small_images(), publications)
	worker.after_upload = func(_channel): worker.request("target", "new", func(): return {})
	worker._process(0.0)
	check(publications.is_empty() and worker._active.is_empty() and worker.pending.target.key == "new", "replacement retains new request and discards old uploads")
	worker.free()
	worker = simulated(small_images(), publications)
	finished_job(worker)
	worker._job.result = {"ok": false, "message": "Expected failure"}
	var errors: Array = []
	worker.failed.connect(func(_id, _key, message): errors.append(message))
	worker._process(0.0)
	check(errors == ["Expected failure"] and publications.is_empty() and worker.uploaded.is_empty() and not worker.busy(), "failed CPU batch produces no uploads or publication")
	worker.free()


func estimate_history() -> void:
	var worker := SimulatedUploads.new()
	var image := image_filled(Vector2i(8, 8), Color.WHITE)
	worker._record_upload_cost(image, 500)
	worker._record_upload_cost(image, 1000)
	check(worker._estimate_upload_usec(image) == 1000, "slowdown updates estimate immediately")
	worker._record_upload_cost(image, 100)
	check(worker._estimate_upload_usec(image) == 775, "faster calls relax estimate gradually")
	worker.clear()
	check(worker._estimate_upload_usec(image) == 775, "cost history survives batch cancellation")
	for side in range(1, 40): worker._record_upload_cost(image_filled(Vector2i(side, 1), Color.WHITE), 100)
	check(worker._upload_costs.size() == Refinement.MAX_UPLOAD_ESTIMATES, "cost history is bounded")
	worker.free()


func navigation_gate() -> void:
	var dock := ResponsiveDock.new()
	# Exercise the actual input gate without starting unrelated thumbnail jobs.
	dock._canvas = Canvas.new()
	dock.add_child(dock._canvas)
	check(dock._can_publish_material_refinement(), "idle editor permits publication")
	for property in ["_paint_3d_orbiting", "_paint_3d_panning", "_paint_3d_freelooking", "_paint_3d_gizmo_dragging"]:
		dock.set(property, true)
		check(not dock._can_publish_material_refinement(), property + " pauses uploads")
		dock.set(property, false)
	for property in ["_is_panning", "_canvas_scrollbar_dragging"]:
		dock._canvas.set(property, true)
		check(not dock._can_publish_material_refinement(), property + " pauses uploads")
		dock._canvas.set(property, false)
	dock._canvas._navigator_drag_mode = 1
	check(not dock._can_publish_material_refinement(), "2D navigator drag pauses uploads")
	dock._canvas._navigator_drag_mode = 0
	check(dock._can_publish_material_refinement(), "navigation release resumes publication")
	dock.free()


func native_batch(images: Dictionary, previous: bool) -> Dictionary:
	var worker = PreviousUploads.new() if previous else MeasuredUploads.new()
	var publications: Array = []
	stage(worker, images, publications)
	finished_job(worker)
	var started := Time.get_ticks_usec()
	var peak := 0
	var ticks := 0
	var deadline := Time.get_ticks_msec() + 10000
	while worker.busy() and Time.get_ticks_msec() < deadline:
		var tick_started := Time.get_ticks_usec()
		worker._process(0.0)
		peak = maxi(peak, Time.get_ticks_usec() - tick_started)
		ticks += 1
		if worker.busy(): await process_frame
	var result := {"wall_ms": (Time.get_ticks_usec() - started) / 1000.0, "peak_ms": peak / 1000.0, "upload_ms": worker.upload_usec / 1000.0, "ticks": ticks}
	check(not worker.busy() and publications.size() == 1 and worker.upload_calls == images.size(), "native upload batch completes atomically")
	if not publications.is_empty():
		for channel in images:
			check(publications[0].channels[channel].texture.get_image().get_data() == images[channel].get_data(), "native upload preserves " + str(channel))
	worker.free()
	return result


func benchmark_uploads() -> void:
	var previous_limit := Engine.max_fps
	Engine.max_fps = 60
	for side in [512, 2048, 4096]:
		var size := Vector2i(side, side)
		var scalar := image_filled(size, Color(0.3, 0, 0), Image.FORMAT_R8)
		var normal := image_filled(size, Source.NormalMap.FLAT)
		var height := image_filled(size, Color(0.7, 0, 0), Image.FORMAT_RF)
		var images := {&"roughness": scalar, &"metallic": scalar, &"normal": normal, &"ao": scalar, &"heightmap": height}
		for round_index in 3:
			for previous in ([true, false] if round_index % 2 == 0 else [false, true]):
				await process_frame
				var metrics := await native_batch(images, previous)
				print("UPLOAD_BENCH side=", side, " previous=", previous, " round=", round_index, " ", metrics)
	Engine.max_fps = previous_limit
