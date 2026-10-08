@tool
extends RefCounted
## Material-only bucket worker. Discovery reads immutable albedo; writes affect R8 coverage.
const Prepare := preload("res://addons/GDDraw/gddraw_material_paint_prepare.gd")
var pixels := PackedInt32Array()
var visited := PackedByteArray()
var size := Vector2i.ZERO
var mask: Image
var selection: Image
var selection_rect := Rect2i()
var selected := false
var tolerance := 0
var lookup := PackedByteArray()
var strength := 1.0
var dirty := Rect2i()
var job

func run(target, reference: Image, options: Dictionary, worker) -> Dictionary:
	job = worker
	size = target.size
	var node = target.get_selected_layer()
	mask = node.material_payload.get_coverage_copy()
	strength = options.strength
	if strength <= 0: return {"ok": true, "changed": false}
	pixels = reference.get_data().to_int32_array()
	tolerance = options.tolerance
	selected = options.selected
	selection_rect = options.selection_rect
	selection = options.selection_mask
	var table := Image.create_empty(256, 1, false, Image.FORMAT_RGBA8)
	var bytes := PackedByteArray()
	bytes.resize(256 * 4)
	bytes.fill(255)
	for i in 256: bytes[i * 4 + 3] = i
	var bases := Image.create_from_data(256, 1, false, Image.FORMAT_RGBA8, bytes)
	lookup.resize(256)
	for i in 256:
		var base := bases.get_pixel(i, 0)
		var result := Color(1, 1, 1, strength + base.a * (1.0 - strength))
		# Match the brush's float32 Color arithmetic, no-change check and native
		# RGBA8 storage truncation, rather than rounding coverage differently.
		table.set_pixel(i, 0, base if result.to_rgba32() == base.to_rgba32() else result)
	var values := table.get_data()
	for i in 256: lookup[i] = values[i * 4 + 3]
	var seeds: Array = options.seeds
	var seed: Vector2i = seeds[0]
	var target_pixel: int = pixels[seed.y * size.x + seed.x]
	# Native uniform-image checks avoid millions of scripted visits for the
	# common "fill this empty/solid surface" operation.
	if pixels.count(target_pixel) == pixels.size() or reference.is_invisible():
		for y in size.y:
			if not job.report("Filling coverage…", 0.35 * y / size.y): return Prepare.Job.cancellation()
			_paint_span(0, size.x - 1, y)
	elif options.global:
		for y in size.y:
			if not job.report("Finding fill region…", 0.35 * y / size.y): return Prepare.Job.cancellation()
			var left := -1
			for x in size.x:
				if _matches(pixels[y * size.x + x], target_pixel):
					if left < 0: left = x
				elif left >= 0:
					_paint_span(left, x - 1, y)
					left = -1
			if left >= 0: _paint_span(left, size.x - 1, y)
	else:
		visited.resize(size.x * size.y)
		var rows := 0
		for start in seeds:
			var target_value: int = pixels[start.y * size.x + start.x]
			var stack: Array[Vector2i] = [start]
			while not stack.is_empty():
				if job.cancelled(): return Prepare.Job.cancellation()
				var p: Vector2i = stack.pop_back()
				if not _eligible(p.x, p.y, target_value): continue
				var left := p.x
				var right := p.x
				while left > 0 and _eligible(left - 1, p.y, target_value): left -= 1
				while right + 1 < size.x and _eligible(right + 1, p.y, target_value): right += 1
				for x in range(left, right + 1): visited[p.y * size.x + x] = 1
				_paint_span(left, right, p.y)
				if options.wrap:
					if left == 0: stack.append(Vector2i(size.x - 1, p.y))
					if right == size.x - 1: stack.append(Vector2i(0, p.y))
				for dy in [-1, 1]:
					var y: int = posmod(p.y + dy, size.y) if options.wrap else p.y + dy
					var open := false
					for x in range(left, right + 1):
						var eligible := _eligible(x, y, target_value)
						if eligible and not open: stack.append(Vector2i(x, y))
						open = eligible
				rows += 1
				if rows % 128 == 0: job.report("Finding fill region…", 0.3)
	if not dirty.has_area(): return {"ok": true, "changed": false}
	if not job.report("Compositing filled material…", 0.4): return Prepare.Job.cancellation()
	node.material_payload = node.material_payload.with_coverage_patch(mask.get_region(dirty), dirty.position)
	if node.material_payload == null: return {"ok": false, "message": "Could not update material coverage."}
	# Rebuild the node and final channels off-thread; mouse-up must not repeat it.
	for y in range(dirty.position.y, dirty.end.y, Prepare.Preview.TILE):
		for x in range(dirty.position.x, dirty.end.x, Prepare.Preview.TILE):
			if job.cancelled(): return Prepare.Job.cancellation()
			var area := Rect2i(x, y, mini(Prepare.Preview.TILE, dirty.end.x - x), mini(Prepare.Preview.TILE, dirty.end.y - y))
			node.image.blit_rect(target.material_preview.render_layer(node.material_payload, size, area), Rect2i(Vector2i.ZERO, area.size), area.position)
	var channels := {}
	for channel in options.get("channels", Prepare.Payload.Source.CHANNELS):
		if not job.report("Compositing " + Prepare.Payload.Source.channel_label(channel) + "…", 0.45 + 0.5 * Prepare.Payload.Source.CHANNELS.find(channel) / Prepare.Payload.Source.CHANNELS.size()): return Prepare.Job.cancellation()
		var image := Prepare.compose_channel(target, channel, job, options.get("baseline", {}).get(channel), dirty)
		if image == null: return Prepare.Job.cancellation()
		channels[channel] = {"image": image}
	return {"ok": true, "changed": true, "target": target, "channels": channels}

func _matches(value: int, target: int) -> bool:
	if (value & 0xff000000) == 0 and (target & 0xff000000) == 0: return true
	if tolerance == 0: return value == target
	for shift in [0, 8, 16, 24]:
		if absi(((value >> shift) & 255) - ((target >> shift) & 255)) > tolerance: return false
	return true

func _eligible(x: int, y: int, target: int) -> bool:
	if x < 0 or y < 0 or x >= size.x or y >= size.y: return false
	var index := y * size.x + x
	return visited[index] == 0 and _matches(pixels[index], target)

func _paint_span(left: int, right: int, y: int) -> void:
	var area := Rect2i(left, y, right - left + 1, 1)
	if selected: area = area.intersection(selection_rect)
	if not area.has_area(): return
	var old := mask.get_region(area).get_data()
	if strength == 1.0 and selection == null:
		if old.count(255) == old.size(): return
		mask.fill_rect(area, Color.WHITE)
	else:
		var changed := false
		for i in old.size():
			if selected and selection and selection.get_pixel(area.position.x + i - selection_rect.position.x, y - selection_rect.position.y).a <= 0: continue
			var next: int = lookup[old[i]]
			changed = changed or next != old[i]
			old[i] = next
		if not changed: return
		mask.blit_rect(Image.create_from_data(area.size.x, 1, false, Image.FORMAT_R8, old), Rect2i(Vector2i.ZERO, area.size), area.position)
	dirty = dirty.merge(area) if dirty.has_area() else area
