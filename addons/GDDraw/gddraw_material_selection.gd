@tool
extends Node
## One resource load / CPU conversion at a time; newer requests replace queued work.
signal loading(index: int)
signal resolved(choice: Dictionary, index: int)
signal failed(message: String, index: int)
const Library := preload("res://addons/GDDraw/gddraw_material_library.gd")
const Source := Library.Source
const Job := Library.Job
const MAX_ENTRIES := 32
var cache_budget := 256 * 1024 * 1024
var cache_bytes := 0
var cache := {}
# Metadata and weak references do not retain another set of 4K maps. Layers and
# undo history may still own an immutable source after its strong LRU eviction.
var _resident := {}
var last_timings := {}
var requested := {}
var _pending := {}
var _active := {}
var _generation := 0
var _due := 0
var _job: Job
var _material: StandardMaterial3D
var _images := {}
var _channels: Array[StringName] = []
var _resource_requested := false

func request(entry: Dictionary, index: int) -> void:
	cancel()
	requested = {"entry": entry.duplicate(), "index": index}
	if entry.has("source"):
		last_timings = {"builtin": true}
		resolved.emit(entry.duplicate(), index)
		return
	var path: String = entry.path
	if _resident.has(path):
		var saved: Dictionary = _resident[path]
		var source = saved.source.get_ref()
		if source and saved.stamp == _stamp(saved.dependencies):
			_resident.erase(path)
			_resident[path] = saved
			var choice: Dictionary = saved.choice.duplicate()
			choice["source"] = source
			_touch_cache(path)
			last_timings = {"resident_hit": true}
			resolved.emit(choice, index)
			return
		_resident.erase(path)
	if cache.has(path):
		var saved: Dictionary = cache[path]
		if saved.stamp == _stamp(saved.dependencies):
			cache.erase(path)
			cache[path] = saved # Most recently used goes last.
			last_timings = {"cache_hit": true}
			resolved.emit(saved.choice.duplicate(), index)
			return
		_evict(path)
	_pending = requested.duplicate()
	_pending["generation"] = _generation
	_pending["started"] = Time.get_ticks_usec()
	_pending["timings"] = {}
	_due = Time.get_ticks_msec() + 100
	loading.emit(index)

func cancel() -> void:
	_generation += 1
	requested = {}
	_pending = {}
	if _job: _job.cancel()

func clear_cache() -> void:
	cache.clear()
	_resident.clear()
	cache_bytes = 0

func invalidate(paths: PackedStringArray) -> void:
	var affected := false
	for path in _resident.keys():
		if _intersects(_resident[path].dependencies, paths):
			affected = affected or requested.get("entry", {}).get("path", "") == path
			_resident.erase(path)
	for path in cache.keys():
		if _intersects(cache[path].dependencies, paths):
			affected = affected or requested.get("entry", {}).get("path", "") == path
			_evict(path)
	if not requested.is_empty() and requested.entry.has("path"):
		var dependencies := _dependencies(requested.entry.path)
		if affected or _intersects(dependencies, paths):
			request(requested.entry, requested.index)

func _process(_delta: float) -> void:
	if _job:
		if _job.running(): return
		var result := _job.finish()
		_job = null
		_finish(result)
		return
	if not _active.is_empty():
		if _material:
			if _active.generation != _generation:
				_release_active()
				return
			# Spread GPU readbacks across frames instead of reading all six maps at once.
			if not _channels.is_empty():
				var channel: StringName = _channels.pop_front()
				var texture: Texture2D = _material.get(str(channel) + "_texture")
				var started := Time.get_ticks_usec()
				_images[channel] = texture.get_image()
				_active.timings[str(channel) + "_read_ms"] = (Time.get_ticks_usec() - started) / 1000.0
				return
			var draft := Library.capture(_material, _images)
			_material = null
			_images = {}
			if not draft.ok:
				_finish(draft)
				return
			_job = Job.new()
			_active["cpu_started"] = Time.get_ticks_usec()
			if _job.start(func(job): return Library.resolve_draft(draft, job)) != OK:
				_job = null
				_finish({"ok": false, "message": "Could not start material preparation."})
			return
		var status := ResourceLoader.load_threaded_get_status(_active.entry.path)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS: return
		if status != ResourceLoader.THREAD_LOAD_LOADED:
			if status == ResourceLoader.THREAD_LOAD_FAILED:
				ResourceLoader.load_threaded_get(_active.entry.path)
			_resource_requested = false
			_finish({"ok": false, "message": "Could not load this material."})
			return
		var resource = ResourceLoader.load_threaded_get(_active.entry.path)
		_active.timings["resource_ms"] = (Time.get_ticks_usec() - int(_active.started)) / 1000.0
		_resource_requested = false
		if _active.generation != _generation:
			_release_active()
			return
		var validation := Library.validate_settings(resource)
		if not validation.ok:
			_finish(validation)
			return
		_material = Library.Displacement.standard(resource)
		_active["name"] = resource.resource_name if not resource.resource_name.is_empty() else _active.entry.name
		for channel in Source.CHANNELS:
			if channel in [&"normal", &"ao", &"heightmap"] and not _material.get(str(channel) + "_enabled"): continue
			if _material.get(str(channel) + "_texture"): _channels.append(channel)
		return
	if _pending.is_empty() or Time.get_ticks_msec() < _due: return
	_active = _pending
	_pending = {}
	_active["dependencies"] = _dependencies(_active.entry.path)
	_active["stamp"] = _stamp(_active.dependencies)
	if not FileAccess.file_exists(_active.entry.path):
		_finish({"ok": false, "message": "Material file no longer exists. Refresh the material library."})
		return
	# Independent dependencies prevent an edited texture's old cached resource
	# from being baked into a fresh source. Never replace resources on scene objects.
	var error := ResourceLoader.load_threaded_request(_active.entry.path, "Material", false, ResourceLoader.CACHE_MODE_IGNORE_DEEP)
	_resource_requested = error == OK
	if error != OK:
		_finish({"ok": false, "message": "Could not queue this material for loading."})

func _finish(result: Dictionary) -> void:
	var active := _active
	_release_active()
	if active.generation != _generation: return
	if active.stamp != _stamp(active.dependencies):
		request(active.entry, active.index)
		return
	if not result.get("ok", false):
		failed.emit(str(result.get("message", "Could not prepare this material.")), active.index)
		return
	result["name"] = active.name
	result["path"] = active.entry.path
	last_timings = active.timings
	last_timings["conversion"] = result.get("timings", {}).duplicate()
	last_timings["cpu_ms"] = (Time.get_ticks_usec() - int(active.cpu_started)) / 1000.0
	last_timings["total_ms"] = (Time.get_ticks_usec() - int(active.started)) / 1000.0
	var metadata := result.duplicate()
	metadata.erase("source")
	# Keep the metadata bounded too, pruning references that no longer have an owner.
	for path in _resident.keys():
		if _resident[path].source.get_ref() == null: _resident.erase(path)
	while _resident.size() >= MAX_ENTRIES: _resident.erase(_resident.keys()[0])
	_resident[result.path] = {"source": weakref(result.source), "choice": metadata, "dependencies": active.dependencies, "stamp": active.stamp}
	var bytes: int = result.source.get_memory_size()
	if bytes <= cache_budget:
		while not cache.is_empty() and (cache_bytes + bytes > cache_budget or cache.size() >= MAX_ENTRIES):
			_evict(cache.keys()[0])
		cache[result.path] = {"choice": result.duplicate(), "bytes": bytes, "dependencies": active.dependencies, "stamp": active.stamp}
		cache_bytes += bytes
	resolved.emit(result, active.index)

func _release_active() -> void:
	_active = {}
	_material = null
	_images = {}
	_channels.clear()

func _evict(path: String) -> void:
	cache_bytes -= int(cache[path].bytes)
	cache.erase(path)

func _touch_cache(path: String) -> void:
	if not cache.has(path): return
	var saved: Dictionary = cache[path]
	cache.erase(path)
	cache[path] = saved

static func _dependencies(path: String) -> PackedStringArray:
	var paths := PackedStringArray([path])
	var index := 0
	while index < paths.size():
		var current := paths[index]
		index += 1
		if not FileAccess.file_exists(current): continue
		# Texture resources can themselves wrap external maps (e.g. AtlasTexture).
		for dependency in ResourceLoader.get_dependencies(current):
			var parts := dependency.split("::")
			var dependency_path: String = parts[parts.size() - 1]
			if dependency_path not in paths: paths.append(dependency_path)
	return paths

static func _stamp(paths: PackedStringArray) -> PackedStringArray:
	var values := PackedStringArray()
	for path in paths:
		for candidate in [path, path + ".import"]:
			if not FileAccess.file_exists(candidate):
				values.append("missing")
				continue
			var file := FileAccess.open(candidate, FileAccess.READ)
			values.append("%s:%s" % [FileAccess.get_modified_time(candidate), file.get_length() if file else -1])
	return values

static func _intersects(dependencies: PackedStringArray, paths: PackedStringArray) -> bool:
	for path in paths:
		if path.trim_suffix(".import") in dependencies: return true
	return false

func _notification(what: int) -> void:
	if what != NOTIFICATION_PREDELETE: return
	# Panel reparenting is not destruction: keep work alive across tree exits.
	if _job:
		_job.cancel()
		_job.finish()
		_job = null
	elif _resource_requested:
		# Drain the resource request we own; never leave a loaded result retained.
		ResourceLoader.load_threaded_get(_active.entry.path)
