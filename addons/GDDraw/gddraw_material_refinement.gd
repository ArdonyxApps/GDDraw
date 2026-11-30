@tool
extends Node
## Preview-only work. Artwork/history commit independently, on the input thread.
signal completed(target_id: String, key: String, channels: Dictionary)
signal failed(target_id: String, key: String, message: String)
signal changed
const Prepare := preload("res://addons/GDDraw/gddraw_material_paint_prepare.gd")
# Soft main-thread upload limits. One indivisible oversized map may proceed
# alone when input is idle, otherwise it could wait forever. GPU calls and the
# final publication callback cannot be interrupted to enforce a hard deadline.
const UPLOAD_BUDGET_USEC := 2000
const UPLOAD_BUDGET_BYTES := 32 * 1024 * 1024
const MAX_UPLOAD_ESTIMATES := 32
const MAX_PRIORITY_BYPASSES := 2
var accepts: Callable
var can_publish: Callable
var can_start: Callable
var can_compute: Callable
var reads_source_tickets := true
var preferred_target: Callable
var pending := {}
var _active := {}
var _job: Prepare.Job
var _upload := {}
var _channels: Array = []
var _upload_costs := {}
var _priority_bypasses := 0

func request(target_id: String, key: String, build: Callable, sources: Array = []) -> void:
	# Repeated promotion of the same revision must not cancel useful work or
	# reset its place in the queue. Replacing a pending value retains FIFO order.
	if pending.has(target_id):
		if pending[target_id].key == key: return
	elif _active.get("id", "") == target_id and _active.get("key", "") == key:
		return
	pending[target_id] = {"id": target_id, "key": key, "build": build, "sources": sources.duplicate()}
	if _active.get("id", "") == target_id:
		if _job: _job.cancel()
		_upload = {}
		_channels = []
	changed.emit()

func busy() -> bool:
	return not pending.is_empty() or not _active.is_empty()

func has_request(target_id: String, key: String) -> bool:
	return pending.get(target_id, {}).get("key", "") == key or (_active.get("id", "") == target_id and _active.get("key", "") == key)

func ready_cpu_channels(target_id: String, key: String) -> Dictionary:
	if _job or _active.get("id", "") != target_id or _active.get("key", "") != key or not _valid(): return {}
	return {"channels": _upload.duplicate()}

func clear() -> void:
	pending.clear()
	_priority_bypasses = 0
	_active = {}
	_upload = {}
	_channels = []
	if _job: _job.cancel()

func _valid() -> bool:
	return not _active.is_empty() and not pending.has(_active.id) and accepts.is_valid() and accepts.call(_active.id, _active.key)

func _process(_delta: float) -> void:
	var frame_started := _upload_ticks_usec()
	if _job:
		if _job.running(): return
		var result := _job.finish()
		_job = null
		if not _valid():
			_discard_uploads()
		elif not result.get("ok", false):
			var active := _active
			_discard_uploads()
			failed.emit(active.id, active.key, result.get("message", "Could not refine material preview."))
		else:
			_upload = result.channels
			_channels = _upload.keys()
		changed.emit()
		if _active.is_empty(): return
		# A ready batch can use this frame's remaining budget immediately.
	if not _active.is_empty():
		_drain_uploads(frame_started)
		return
	if pending.is_empty(): return
	if not can_compute.is_valid() and can_publish.is_valid() and not can_publish.call(): return
	# Yield to already-converted source maps before acquiring another snapshot
	# reader. Their main-thread publication must remain guarded by the owner.
	if can_start.is_valid() and not can_start.call(): return
	var id := _next_ready_id()
	if id.is_empty(): return
	_active = pending[id]
	pending.erase(id)
	if not _valid():
		_active = {}
		changed.emit()
		return
	# Snapshot only when a job starts. Queued targets retain no extra pixel maps.
	var input: Dictionary = _active.build.call()
	if input.is_empty():
		_active = {}
		changed.emit()
		return
	_job = Prepare.Job.new()
	reads_source_tickets = not input.get("sources_pinned", false)
	if _job.start(func(job): return compose(input, job), Prepare.Job.Priority.BACKGROUND, input.target.size.x * input.target.size.y * 32) != OK:
		_job = null
		var active := _active
		_discard_uploads()
		failed.emit(active.id, active.key, "Could not start material refinement.")
		changed.emit()

func _next_ready_id() -> String:
	var ready: Array[String] = []
	var removed := false
	for id in pending.keys():
		var entry: Dictionary = pending[id]
		if not accepts.is_valid() or not accepts.call(id, entry.key):
			pending.erase(id)
			removed = true
			continue
		var waiting := false
		for source in entry.sources:
			var error: String = source.loading_error()
			if not error.is_empty():
				pending.erase(id)
				# Dependency failures must not bake or silently publish the partial
				# source. The owner retains the albedo and reports the load error.
				failed.emit(id, entry.key, "Material detail failed: " + error)
				changed.emit()
				return ""
			waiting = waiting or source.is_loading()
		if not waiting and (not can_compute.is_valid() or can_compute.call(id)): ready.append(id)
	if removed: changed.emit()
	if ready.is_empty(): return ""
	var preferred: String = preferred_target.call() if preferred_target.is_valid() else ""
	var id := ready[0]
	if preferred != id and preferred in ready and _priority_bypasses < MAX_PRIORITY_BYPASSES:
		id = preferred
		_priority_bypasses += 1
	else:
		_priority_bypasses = 0
	return id

static func pending_sources(nodes: Array) -> Array:
	# Tickets only: no pixel copies, worker snapshots or provisional detail maps.
	# Include hidden layers too, matching save/load dependency validation.
	var sources := {}
	_collect_pending_sources(nodes, sources)
	return sources.keys()

static func _collect_pending_sources(nodes: Array, sources: Dictionary) -> void:
	for node in nodes:
		if node.is_material_layer():
			var source = node.material_payload._source
			if source.is_loading() or not source.loading_error().is_empty(): sources[source] = true
		_collect_pending_sources(node.children, sources)

func _discard_uploads() -> void:
	_active = {}
	_upload = {}
	_channels = []

func _drain_uploads(frame_started: int) -> void:
	var uploaded_bytes := 0
	while true:
		# Recheck between calls and before publication: a signal handler may
		# invalidate the revision or start input while a batch is in progress.
		if not _valid():
			_discard_uploads()
			changed.emit()
			return
		if can_publish.is_valid() and not can_publish.call(): return
		if _channels.is_empty(): break
		var entry: Dictionary = _upload[_channels[0]]
		var image: Image = entry.image
		var bytes := image.get_data_size()
		var elapsed := _upload_ticks_usec() - frame_started
		if uploaded_bytes > 0:
			if elapsed >= UPLOAD_BUDGET_USEC: return
			if uploaded_bytes + bytes > UPLOAD_BUDGET_BYTES: return
			if elapsed + _estimate_upload_usec(image) > UPLOAD_BUDGET_USEC: return
		var channel: StringName = _channels.pop_front()
		var started := _upload_ticks_usec()
		_upload_channel(channel, entry)
		_record_upload_cost(image, _upload_ticks_usec() - started)
		uploaded_bytes += bytes
	# Publish all changed channels together in the same callback as the last
	# upload, including a no-upload batch. Retained channels remain untouched.
	var active := _active
	var channels := _upload
	_discard_uploads()
	completed.emit(active.id, active.key, channels)
	changed.emit()

func _upload_channel(channel: StringName, entry: Dictionary) -> void:
	entry["texture"] = ImageTexture.create_from_image(entry.image)
	if channel == &"heightmap": preload("res://addons/GDDraw/gddraw_displacement_center.gd").remember(entry.texture, entry.image)

func _upload_ticks_usec() -> int:
	return Time.get_ticks_usec()

func _estimate_upload_usec(image: Image) -> float:
	var key := Vector3i(image.get_format(), image.get_width(), image.get_height())
	# Until this shape/format is measured, allow 0.1 ms plus 8 MiB/ms. This is
	# admission guidance, not a hardware timing guarantee.
	return _upload_costs.get(key, 100.0 + image.get_data_size() * 1000.0 / (8 * 1024 * 1024))

func _record_upload_cost(image: Image, elapsed: int) -> void:
	var key := Vector3i(image.get_format(), image.get_width(), image.get_height())
	var measured := maxf(100.0, elapsed)
	var previous: float = _upload_costs.get(key, measured)
	if not _upload_costs.has(key) and _upload_costs.size() >= MAX_UPLOAD_ESTIMATES:
		_upload_costs.erase(_upload_costs.keys()[0])
	# React immediately to slower calls; recover gradually when they get faster.
	# Keep the small history across batches and cancellations.
	_upload_costs[key] = maxf(measured, lerpf(previous, measured, 0.25))

static func compose(input: Dictionary, job) -> Dictionary:
	# Only changed channels enter the upload queue. An omitted channel retains
	# its existing CPU image and GPU texture when this revision is published.
	var channels := {}
	for channel in Prepare.Payload.Source.CHANNELS:
		if channel == &"albedo": continue
		var baseline: Image = input.baseline.get(channel)
		var image := Prepare.compose_channel(input.target, channel, job, baseline, input.region, false, true, input.get("dirty_tiles", {}))
		if image == null: return Prepare.Job.cancellation()
		if image == baseline and not input.get("needs_upload", {}).has(channel): continue
		# CPU-only compact preload maps need no resampling to become the final
		# full-size channel. Expand natively instead of recomposing every tile.
		if image.get_size() == Vector2i.ONE and image.get_size() != input.target.size:
			image = Prepare._expanded_baseline(image, input.target.size)
		channels[channel] = {"image": image}
	return {"ok": true, "channels": channels}

func _exit_tree() -> void:
	clear()
	if _job:
		_job.finish()
		_job = null
