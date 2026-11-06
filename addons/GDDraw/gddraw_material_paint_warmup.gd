@tool
extends Node
## A private surface baseline survives material switches until artwork changes.
## Surface preparation overlaps the independent material selection loader.
signal changed
const Prepare := preload("res://addons/GDDraw/gddraw_material_paint_prepare.gd")
const Library := Prepare.Library
const Job := Library.Job
var key := ""
# Cold object crossings prepare albedo first; the refinement queue completes
# detail after the retained stroke. Active/standby preloads prepare every map.
var defer_detail_compositing := false
var defer_detail_uploads := false
var allow_gpu_work := true
var debounce_msec := 75
var job_priority := Job.Priority.FOREGROUND
var surface_key := ""
var prepared_result := {}
var error := ""
var message := ""
var last_timings := {}
var _surface := {}
var _pending := {}
var _choice := {}
var _generation := 0
var _choice_generation := 0
var _active_generation := -1
var _active_choice_generation := -1
var _brush_job := false
var _provisional_job := false
var _job: Job
var _images := {}
var _drafts: Array = []
var _channels: Array = []
var _material_index := 0
var _upload := {}
var _due := 0
var _timings := {}
var _started := 0
var _worker_started := 0

func request_surface(next_key: String, target, materials: Array, initialize_channels: bool, compact := false) -> void:
	if surface_key == next_key: return
	cancel()
	surface_key = next_key
	_started = Time.get_ticks_usec()
	_timings = {"readback_ms": 0.0, "upload_ms": 0.0}
	if materials.is_empty() and not initialize_channels:
		# Existing channel textures already match this target. There is no surface
		# job or upload to wait for; only the selected brush needs preparation.
		_surface = {"ok": true, "target": target, "channels": {}, "converted": false, "timings": _timings.duplicate()}
	else:
		_pending = {"target": target, "materials": materials, "initialize": initialize_channels, "compact": compact, "defer_details": defer_detail_compositing}
		_due = Time.get_ticks_msec() + debounce_msec
	message = "Preparing paint surface…"
	changed.emit()

func request_cached_surface(next_key: String, surface: Dictionary) -> void:
	if surface.get("conversion_only", false):
		cancel()
		var input: Dictionary = surface.build.call()
		if input.is_empty() or input.has("error"):
			reject_surface(next_key, input.get("error", "The prepared surface changed."))
			return
		request_surface(next_key, input.target, [], true)
		_pending["conversion"] = surface.conversion
		return
	cancel()
	# The async brush path allocates its own reusable workspace; this seed is
	# reserved for crossing into a compact preload during an active stroke.
	surface.erase("empty_brush")
	surface_key = next_key
	_started = Time.get_ticks_usec()
	_timings = {"readback_ms": 0.0, "upload_ms": 0.0}
	_pending = {"prepared": surface}
	_due = 0
	message = "Preparing paint preview…"
	changed.emit()

func request_choice(next_key: String, choice: Dictionary, placement: Dictionary, erase: bool) -> void:
	if key == next_key: return
	# An unadopted new layer still has zero coverage. Changing its source does
	# not change a single pixel, so keep the allocated workspace and GPU maps.
	if not erase and prepared_result.get("new_layer", false) and not _reuse_original_layer(choice, placement):
		_choice_generation += 1
		key = next_key
		_choice = {"choice": choice.duplicate(), "placement": placement.duplicate(), "erase": erase}
		var node = prepared_result.target.get_selected_layer()
		node.material_payload.replace_source(choice.source)
		node.name = str(choice.name)
		node.material_payload.name = str(choice.name)
		node.material_payload.uv_scale = placement.scale
		node.material_payload.uv_offset = placement.offset
		node.material_payload.repeat_texture = placement.repeat
		prepared_result.erase("provisional")
		last_timings = {"reused_empty_workspace": true, "total_ms": 0.0}
		changed.emit()
		return
	clear_choice()
	key = next_key
	_choice = {"choice": choice.duplicate(), "placement": placement.duplicate(), "erase": erase}
	if not _surface.is_empty(): message = "Preparing coverage…"
	changed.emit()

func _reuse_original_layer(choice: Dictionary, placement: Dictionary) -> bool:
	var node = _surface.target.get_selected_layer()
	return node != null and node.is_material_layer() and _surface.target.get_albedo_effect_ancestor(node.id) == null and node.material_payload.get_source().get_fingerprint() == choice.source.get_fingerprint() and node.material_payload.uv_scale == placement.scale and node.material_payload.uv_offset == placement.offset and node.material_payload.repeat_texture == placement.repeat

func prepare_empty_brush() -> void:
	if not _choice.is_empty() or not prepared_result.is_empty(): return
	# Allocate a private empty layer while the source loader is still decoding.
	# Force a new layer even if the existing surface happens to be matte white.
	_choice = {"choice": {"source": Prepare.Payload.Source.create(), "name": "Material"}, "placement": {"scale": Vector2.ONE, "offset": Vector2.ZERO, "repeat": true}, "erase": false, "provisional": true}

func clear_choice(keep_empty_workspace := false) -> void:
	_choice_generation += 1
	if _job and _brush_job: _job.cancel()
	key = ""
	_choice = {}
	if not keep_empty_workspace or not prepared_result.get("new_layer", false): prepared_result = {}
	# Keep a surface failure visible; a brush failure belongs to its choice.
	if not _surface.is_empty(): error = ""

func busy() -> bool:
	return not surface_key.is_empty() and (prepared_result.is_empty() or prepared_result.get("provisional", false)) and error.is_empty()

func activity() -> Dictionary:
	if not busy(): return {"message": error, "busy": false, "progress": -1.0}
	var caption := "Preparing material brush…" if _brush_job or not _surface.is_empty() else "Preparing paint surface…"
	var progress := -1.0
	if _job and _active_generation == _generation and (not _brush_job or _active_choice_generation == _choice_generation):
		var state := _job.status()
		caption += " " + str(state.message)
		progress = float(state.value)
	elif not message.is_empty():
		caption = message
	return {"message": caption, "busy": true, "progress": progress}

func reject_surface(next_key: String, reason: String) -> void:
	if surface_key == next_key and error == reason: return
	cancel()
	surface_key = next_key
	error = reason
	changed.emit()

func cancel() -> void:
	_generation += 1
	if _job: _job.cancel()
	clear_choice()
	surface_key = ""
	_surface = {}
	error = ""
	message = ""
	_pending = {}
	_images = {}
	_drafts = []
	_channels = []
	_material_index = 0
	_upload = {}

func take() -> Dictionary:
	var result := prepared_result
	# The stroke mutates channel images; never retain them as a baseline.
	cancel()
	return result

func _process(_delta: float) -> void:
	if _job:
		if _job.running():
			if _active_generation == _generation and (not _brush_job or _active_choice_generation == _choice_generation):
				var next_message: String = _job.status().message
				if message != next_message:
					message = next_message
					changed.emit()
			return
		var result := _job.finish()
		_job = null
		if _active_generation != _generation or (_brush_job and _active_choice_generation != _choice_generation): return
		if not result.get("ok", false):
			error = result.get("message", "Could not prepare the paint surface.")
			changed.emit()
			return
		if _brush_job:
			if _provisional_job: result["provisional"] = true
			result["converted"] = _surface.converted
			result.changed_structure = result.changed_structure or _surface.converted
			result["channels"] = _surface.channels
			result.timings.merge(_surface.timings)
			result.timings["total_ms"] = (Time.get_ticks_usec() - _started) / 1000.0
			last_timings = result.timings.duplicate()
			prepared_result = result
			message = ""
			changed.emit()
		else:
			_timings["surface_worker_ms"] = (Time.get_ticks_usec() - _worker_started) / 1000.0
			if result.get("compact", false):
				_surface = result
				return
			_upload = result
			_channels = result.channels.keys()
			if defer_detail_uploads: _channels = _channels.filter(func(channel): return channel == &"albedo")
			message = "Uploading paint preview…"
		return
	if not _upload.is_empty():
		if not _channels.is_empty():
			if not allow_gpu_work: return
			var channel = _channels.pop_front()
			var entry: Dictionary = _upload.channels[channel]
			var started := Time.get_ticks_usec()
			entry["texture"] = ImageTexture.create_from_image(entry.image)
			if channel == &"heightmap": preload("res://addons/GDDraw/gddraw_displacement_center.gd").remember(entry.texture, entry.image)
			_timings.upload_ms += (Time.get_ticks_usec() - started) / 1000.0
			return
		_surface = _upload
		_upload = {}
		_surface.timings.merge(_timings)
		return
	if not _surface.is_empty():
		if _choice.is_empty() or not prepared_result.is_empty() or not error.is_empty(): return
		var choice := _choice
		var target = Prepare.snapshot(_surface.target)
		_brush_job = true
		_provisional_job = choice.get("provisional", false)
		_active_generation = _generation
		_active_choice_generation = _choice_generation
		_job = Job.new()
		if _job.start(func(job): return Prepare.prepare_brush(target, choice.choice, choice.placement, choice.erase, job, choice.get("provisional", false)), job_priority, target.size.x * target.size.y * 16) != OK: _start_failed()
		return
	if _pending.is_empty() or Time.get_ticks_msec() < _due: return
	if _pending.has("prepared"):
		var surface: Dictionary = _pending.prepared
		_pending = {}
		_active_generation = _generation
		_brush_job = false
		_job = Job.new()
		_worker_started = Time.get_ticks_usec()
		var keep_uniform := defer_detail_uploads
		if _job.start(func(job): return Prepare.expand_surface(surface, job, keep_uniform), job_priority, surface.target.size.x * surface.target.size.y * 32) != OK: _start_failed()
		return
	var materials: Array = _pending.materials
	if _material_index < materials.size():
		var material: StandardMaterial3D = materials[_material_index]
		if _images.is_empty() and _channels.is_empty():
			for channel in Prepare.Payload.Source.CHANNELS:
				if channel in [&"normal", &"ao"] and not material.get(str(channel) + "_enabled"): continue
				if channel == &"heightmap" and not Prepare.Payload.Source.HeightMap.has_height(material): continue
				if material.get(str(channel) + "_texture"): _channels.append(channel)
		if not _channels.is_empty():
			if not allow_gpu_work: return
			var channel = _channels.pop_front()
			var started := Time.get_ticks_usec()
			_images[channel] = material.get(str(channel) + "_texture").get_image()
			_timings.readback_ms += (Time.get_ticks_usec() - started) / 1000.0
			return
		var draft := Library.capture(material, _images)
		if not draft.ok:
			error = draft.message
			_pending = {}
			changed.emit()
			return
		_drafts.append(draft)
		_images = {}
		_material_index += 1
		return
	var pending := _pending
	_pending = {}
	var drafts := _drafts
	_drafts = []
	_active_generation = _generation
	_brush_job = false
	_job = Job.new()
	_worker_started = Time.get_ticks_usec()
	if _job.start(func(job): return Prepare.prepare_surface(pending.target, drafts, pending.initialize, job, pending.compact, pending.defer_details, pending.get("conversion", {})), job_priority, pending.target.size.x * pending.target.size.y * 32) != OK: _start_failed()

func _start_failed() -> void:
	_job = null
	error = "Could not start paint preparation."
	changed.emit()

func _exit_tree() -> void:
	cancel()
	if _job:
		_job.finish()
		_job = null
