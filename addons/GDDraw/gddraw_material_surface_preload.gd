@tool
extends Node
## One low-priority worker, compact CPU channel baselines, bounded cache.
signal changed
const Warmup := preload("res://addons/GDDraw/gddraw_material_paint_warmup.gd")
var budget := 512 * 1024 * 1024
var bytes := 0
var paused := false
var allow_gpu_work := true
var pending := {}
var cache := {}
var errors := {}
var active := {}
var total := 0
var processed := 0
var worker := Warmup.new()
# One prepared next object, including the current brush and required GPU maps.
# Responsive painting retains CPU detail baselines and uploads albedo first.
# Larger targets keep the compact path rather than allocating a huge standby.
var standby := Warmup.new()
var standby_pixel_limit := 4096 * 4096

func _ready() -> void:
	worker.job_priority = Warmup.Job.Priority.BACKGROUND
	standby.job_priority = Warmup.Job.Priority.NORMAL
	add_child(worker)
	add_child(standby)
	standby.changed.connect(func(): changed.emit())

func request_standby(surface_key: String, brush_key: String, choice: Dictionary, placement: Dictionary, erase: bool) -> void:
	if standby.surface_key != surface_key:
		if not cache.has(surface_key):
			prioritize(surface_key)
			return
		standby.request_cached_surface(surface_key, take(surface_key))
	standby.request_choice(brush_key, choice, placement, erase)

func take_standby(brush_key: String) -> Dictionary:
	return standby.take() if standby.key == brush_key and not standby.prepared_result.is_empty() else {}

func enqueue(key: String, build: Callable) -> void:
	if pending.has(key) or cache.has(key) or active.get("key", "") == key: return
	pending[key] = build
	total += 1
	changed.emit()

func prioritize(key: String) -> void:
	if not pending.has(key): return
	var reordered := {key: pending[key]}
	for other in pending:
		if other != key: reordered[other] = pending[other]
	pending = reordered

func waiting(key: String) -> bool:
	return pending.has(key) or active.get("key", "") == key

func take(key: String) -> Dictionary:
	if not cache.has(key): return {}
	var entry: Dictionary = cache[key]
	cache.erase(key)
	bytes -= int(entry.bytes)
	return entry.surface

func reset() -> void:
	worker.cancel()
	standby.cancel()
	pending.clear()
	cache.clear()
	errors.clear()
	active = {}
	bytes = 0
	total = 0
	processed = 0
	changed.emit()

func busy() -> bool:
	return not pending.is_empty() or not active.is_empty() or standby.busy()

func _process(_delta: float) -> void:
	worker.allow_gpu_work = allow_gpu_work
	standby.allow_gpu_work = allow_gpu_work
	worker.set_process(not paused)
	standby.set_process(not paused)
	if paused: return
	if not active.is_empty():
		if worker._surface.is_empty() and worker.error.is_empty(): return
		if not worker._surface.is_empty():
			var surface: Dictionary = worker._surface
			surface["build"] = active.build
			var cost := surface_bytes(surface)
			# Keep the expensive surface baseline when its optional empty brush
			# would push a large object beyond the cache's memory budget.
			if cost > budget and surface.has("empty_brush"):
				# Empty RGBA layer images are cheap to allocate on adoption. Keep
				# the hashed coverage and, when possible, the brush workspace.
				surface.empty_brush.node.image = null
				surface.empty_brush.node.eraser_source = null
				cost = surface_bytes(surface)
				if cost > budget:
					surface.empty_brush.workspace = null
					cost = surface_bytes(surface)
				if cost > budget:
					surface.erase("empty_brush")
					cost = surface_bytes(surface)
			if cost > budget:
				var trimmed := conversion_surface(surface)
				if not trimmed.is_empty():
					surface = trimmed
					cost = surface_bytes(surface)
			if cost <= budget:
				# Preserve expensive, resolved source maps before evicting an object.
				# Brush buffers, duplicate layer previews, and channel composites can
				# be rebuilt from this small conversion record without decoding again.
				if bytes + cost > budget:
					for cached_key in cache.keys():
						var entry: Dictionary = cache[cached_key]
						var trimmed := conversion_surface(entry.surface)
						if trimmed.is_empty(): continue
						bytes -= int(entry.bytes)
						entry.surface = trimmed
						entry.bytes = surface_bytes(trimmed)
						bytes += int(entry.bytes)
						if bytes + cost <= budget: break
				if bytes + cost > budget:
					var trimmed := conversion_surface(surface)
					if not trimmed.is_empty():
						surface = trimmed
						cost = surface_bytes(surface)
				while not cache.is_empty() and bytes + cost > budget:
					var oldest = cache.keys()[0]
					bytes -= int(cache[oldest].bytes)
					cache.erase(oldest)
				cache[active.key] = {"surface": surface, "bytes": cost}
				bytes += cost
		elif not worker.error.is_empty():
			errors[active.key] = worker.error
		worker.cancel()
		active = {}
		processed += 1
		changed.emit()
		return
	# Completed CPU jobs can be harvested while drawing. Capturing new scene
	# textures waits for a gap, so readbacks do not interrupt active dabs.
	if pending.is_empty() or not allow_gpu_work: return
	var key = pending.keys()[0]
	var build: Callable = pending[key]
	pending.erase(key)
	var input: Dictionary = build.call()
	if input.is_empty() or input.has("error"):
		if input.has("error"): errors[key] = input.error
		processed += 1
		changed.emit()
		return
	active = {"key": key, "build": build}
	worker.request_surface(key, input.target, input.materials, true, true)
	changed.emit()

static func surface_bytes(surface: Dictionary) -> int:
	if surface.get("conversion_only", false): return surface.conversion.source.get_memory_size()
	var result := 0
	for entry in surface.channels.values(): result += entry.image.get_data().size()
	var sources := {}
	var nodes: Array = surface.target.nodes.duplicate()
	var empty_brush: Dictionary = surface.get("empty_brush", {})
	if not empty_brush.is_empty():
		nodes.append(empty_brush.node)
		if empty_brush.workspace: result += empty_brush.workspace.get_data().size()
	while not nodes.is_empty():
		var node = nodes.pop_back()
		nodes.append_array(node.children)
		for property in ["image", "eraser_source", "text_mask", "gradient_mask"]:
			var image: Image = node.get(property)
			if image: result += image.get_data().size()
		if node.is_material_layer():
			result += node.material_payload.get_coverage_copy().get_data().size()
			var source = node.material_payload.get_source()
			if not sources.has(source):
				sources[source] = true
				result += source.get_memory_size()
	return result

static func conversion_surface(surface: Dictionary) -> Dictionary:
	if surface.get("conversion_only", false) or not surface.has("conversion") or not surface.has("build"): return {}
	return {"conversion_only": true, "conversion": surface.conversion, "build": surface.build}
