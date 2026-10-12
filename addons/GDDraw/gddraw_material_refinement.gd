@tool
extends Node
## Preview-only work. Artwork/history commit independently, on the input thread.
signal completed(target_id: String, key: String, channels: Dictionary)
signal failed(target_id: String, key: String, message: String)
signal changed
const Prepare := preload("res://addons/GDDraw/gddraw_material_paint_prepare.gd")
var accepts: Callable
var can_publish: Callable
var pending := {}
var _active := {}
var _job: Prepare.Job
var _upload := {}
var _channels: Array = []

func request(target_id: String, key: String, build: Callable) -> void:
	pending[target_id] = {"id": target_id, "key": key, "build": build}
	if _active.get("id", "") == target_id:
		if _job: _job.cancel()
		_upload = {}
		_channels = []
	changed.emit()

func busy() -> bool:
	return not pending.is_empty() or not _active.is_empty()

func clear() -> void:
	pending.clear()
	_active = {}
	_upload = {}
	_channels = []
	if _job: _job.cancel()

func _valid() -> bool:
	return not _active.is_empty() and not pending.has(_active.id) and accepts.is_valid() and accepts.call(_active.id, _active.key)

func _process(_delta: float) -> void:
	if _job:
		if _job.running(): return
		var result := _job.finish()
		_job = null
		if not _valid():
			_active = {}
		elif not result.get("ok", false):
			failed.emit(_active.id, _active.key, result.get("message", "Could not refine material preview."))
			_active = {}
		else:
			_upload = result.channels
			_channels = _upload.keys()
		changed.emit()
		return
	if not _active.is_empty():
		if not _valid():
			_active = {}
			_upload = {}
			_channels = []
			changed.emit()
			return
		if can_publish.is_valid() and not can_publish.call(): return
		if not _channels.is_empty():
			var channel = _channels.pop_front()
			var entry: Dictionary = _upload[channel]
			entry["texture"] = ImageTexture.create_from_image(entry.image)
			if channel == &"heightmap": preload("res://addons/GDDraw/gddraw_displacement_center.gd").remember(entry.texture, entry.image)
			return
		var active := _active
		var channels := _upload
		_active = {}
		_upload = {}
		completed.emit(active.id, active.key, channels)
		changed.emit()
		return
	if pending.is_empty() or (can_publish.is_valid() and not can_publish.call()): return
	var id = pending.keys()[0]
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
	if _job.start(func(job): return compose(input, job)) != OK:
		_job = null
		failed.emit(_active.id, _active.key, "Could not start material refinement.")
		_active = {}

static func compose(input: Dictionary, job) -> Dictionary:
	var channels := {}
	for channel in Prepare.Payload.Source.CHANNELS:
		if channel == &"albedo": continue
		var image := Prepare.compose_channel(input.target, channel, job, input.baseline.get(channel), input.region)
		if image == null: return Prepare.Job.cancellation()
		channels[channel] = {"image": image}
	return {"ok": true, "channels": channels}

func _exit_tree() -> void:
	clear()
	if _job:
		_job.finish()
		_job = null
