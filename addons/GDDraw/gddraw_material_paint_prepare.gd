@tool
extends RefCounted
## CPU preparation on a private snapshot. Results are adopted only at mouse-down.
const Target := preload("res://addons/GDDraw/gddraw_paint_target.gd")
const Layer := preload("res://addons/GDDraw/gddraw_layer_node.gd")
const Payload := preload("res://addons/GDDraw/gddraw_material_layer.gd")
const Preview := preload("res://addons/GDDraw/gddraw_material_preview.gd")
const Support := preload("res://addons/GDDraw/gddraw_3d_material_support.gd")
const Library := Support.Library
const Job := Library.Job

static func snapshot(target, details_only := false, pin_sources := false):
	var copy := Target.new()
	for property in ["target_id", "owner_group_id", "label", "channel_id", "size", "selected_layer_id", "_next_node_serial"]:
		copy.set(property, target.get(property))
	copy.binding = target.binding.duplicate(true)
	copy.channel_defaults = target.channel_defaults.duplicate()
	copy.nodes = _copy_nodes(target.nodes, details_only, pin_sources)
	copy.material_preview.shared_cache = false
	return copy

static func _copy_nodes(nodes: Array, details_only := false, pin_sources := false) -> Array:
	var copies := []
	for node in nodes:
		if details_only and not node.is_material_layer() and not node.is_group(): continue
		var copy := Layer.new()
		for property in ["id", "kind", "name", "visible", "opacity", "locked", "origin", "albedo_tint", "albedo_opaque"]:
			copy.set(property, node.get(property))
		for property in ["image", "eraser_source", "text_mask", "gradient_mask"]:
			if details_only: continue
			var image: Image = node.get(property)
			copy.set(property, image.duplicate() if image else null)
		copy.text_recipe = node.text_recipe.duplicate(true)
		copy.gradient_recipe = node.gradient_recipe.duplicate(true)
		copy.material_payload = node.material_payload.copy(details_only) if node.material_payload else null
		if (details_only or pin_sources) and copy.material_payload:
			# Pin the immutable source itself, never a mutable loading ticket.
			copy.material_payload._source = node.material_payload.get_source()
		copy.children = _copy_nodes(node.children, details_only, pin_sources)
		copies.append(copy)
	return copies

static func prepare_surface(target, drafts: Array, initialize_channels: bool, job, compact := false, defer_details := false, conversion: Dictionary = {}) -> Dictionary:
	var timings := {}
	var started := Time.get_ticks_usec()
	var converted := not drafts.is_empty() or not conversion.is_empty()
	var first := conversion
	if converted:
		for draft in drafts:
			if job.cancelled(): return Job.cancellation()
			var resolved := Library.resolve_draft(draft, job)
			if not resolved.ok: return resolved
			var tint: Color = draft.albedo
			tint.a = 1.0
			var key: String = resolved.source.get_fingerprint() + JSON.stringify([resolved.scale.x, resolved.scale.y, resolved.offset.x, resolved.offset.y, resolved.repeat])
			if resolved.get("displacement_disabled", false): key += ":displacement_disabled"
			if tint != Color.WHITE: key += var_to_str(tint)
			if first.is_empty():
				first = resolved
				first["key"] = key
				first["albedo_tint"] = tint
			elif first.key != key:
				return {"ok": false, "message": "Shared surface settings changed. Reopen the hierarchy before painting."}
		if not Support.convert(target, first): return {"ok": false, "message": "Could not prepare this surface."}
	timings["surface_ms"] = (Time.get_ticks_usec() - started) / 1000.0
	var channels := {}
	if initialize_channels:
		for channel in Payload.Source.CHANNELS:
			if defer_details and channel != &"albedo": continue
			if not job.report("Preparing " + Payload.Source.channel_label(channel) + " preview...", 0.4 + 0.5 * Payload.Source.CHANNELS.find(channel) / Payload.Source.CHANNELS.size()): return Job.cancellation()
			started = Time.get_ticks_usec()
			var image := compose_channel(target, channel, job, null, Rect2i(), compact)
			if image == null: return Job.cancellation()
			timings[str(channel) + "_ms"] = (Time.get_ticks_usec() - started) / 1000.0
			channels[channel] = {"image": image}
	if job.cancelled(): return Job.cancellation()
	var result := {"ok": true, "target": target, "channels": channels, "converted": converted, "timings": timings, "compact": compact}
	if converted: result["conversion"] = first
	if compact:
		# Allocate the next stroke's empty layer off-thread, independently of the
		# selected material. It belongs exclusively to this consumable preload.
		var empty := Target.new()
		empty.size = target.size
		empty.material_preview.shared_cache = false
		var payload = Payload.create_uniform(Payload.Source.create(), target.size, 0)
		var id: String = empty.add_material_layer(payload)
		if not id.is_empty():
			result["empty_brush"] = {"node": empty.find_node(id), "workspace": payload.create_workspace()}
	if job.cancelled(): return Job.cancellation()
	return result

static func expand_surface(surface: Dictionary, job, keep_uniform_details := false) -> Dictionary:
	var result := surface.duplicate()
	result["channels"] = {}
	for channel in surface.channels:
		if job.cancelled(): return Job.cancellation()
		var image: Image = surface.channels[channel].image
		if image.get_size() != surface.target.size and not (keep_uniform_details and channel != &"albedo" and image.get_size() == Vector2i.ONE):
			var expanded := Image.create_empty(surface.target.size.x, surface.target.size.y, false, image.get_format())
			expanded.fill(image.get_pixel(0, 0))
			image = expanded
		result.channels[channel] = {"image": image}
	result["compact"] = keep_uniform_details
	return result

static func prepare_brush(target, choice: Dictionary, placement: Dictionary, erase: bool, job, force_new := false, empty_brush: Dictionary = {}) -> Dictionary:
	var started := Time.get_ticks_usec()
	if not job.report("Preparing coverage…", 0.3): return Job.cancellation()
	var node = target.get_selected_layer()
	var tint_group = target.get_albedo_effect_ancestor(node.id)
	var reuse: bool = not force_new and tint_group == null and node.is_material_layer() and node.material_payload.get_source().get_fingerprint() == choice.source.get_fingerprint()
	if reuse:
		reuse = node.material_payload.uv_scale == placement.scale and node.material_payload.uv_offset == placement.offset and node.material_payload.repeat_texture == placement.repeat
	var workspace: Image
	if not reuse and not erase and not empty_brush.is_empty():
		var location: Dictionary = target.get_node_location(tint_group.id if tint_group else node.id)
		var container: Array = target._get_child_container(location.parent_group_id)
		if container == null or (not location.parent_group_id.is_empty() and target.is_node_effectively_locked(location.parent_group_id)):
			return {"ok": false, "message": "Could not prepare the material layer."}
		# This node already passed add_material_layer validation on the worker.
		# Transfer ownership once; its zero coverage stays valid for any source.
		node = empty_brush.node
		workspace = empty_brush.workspace
		empty_brush.clear()
		# Large cache entries may retain only the validated coverage and workspace.
		if node.image == null: node.image = Image.create_empty(target.size.x, target.size.y, false, Image.FORMAT_RGBA8)
		if node.eraser_source == null: node.eraser_source = Image.create_empty(target.size.x, target.size.y, false, Image.FORMAT_RGBA8)
		node.id = target._allocate_node_id("layer")
		node.name = str(choice.name)
		node.material_payload.replace_source(choice.source)
		node.material_payload.name = node.name
		node.material_payload.uv_scale = placement.scale
		node.material_payload.uv_offset = placement.offset
		node.material_payload.repeat_texture = placement.repeat
		container.insert(clampi(location.index, 0, container.size()), node)
		target.selected_layer_id = node.id
		target._content_revision += 1
	elif not reuse and not erase:
		var payload = Payload.create_uniform(choice.source, target.size, 0)
		payload.name = str(choice.name)
		payload.uv_scale = placement.scale
		payload.uv_offset = placement.offset
		payload.repeat_texture = placement.repeat
		var location: Dictionary = target.get_node_location(tint_group.id if tint_group else node.id)
		var id: String = target.add_material_layer(payload, location.parent_group_id, location.index)
		if id.is_empty(): return {"ok": false, "message": "Could not prepare the material layer."}
		node = target.find_node(id)
	if not node.is_material_layer(): return {"ok": false, "message": "Select a Material layer to erase coverage."}
	if workspace == null: workspace = node.material_payload.create_workspace()
	if job.cancelled(): return Job.cancellation()
	return {"ok": true, "target": target, "workspace": workspace, "new_layer": not reuse and not erase, "changed_structure": not reuse and not erase, "timings": {"coverage_ms": (Time.get_ticks_usec() - started) / 1000.0}}

## reuse_unchanged returns the supplied baseline itself if every tile matches.
## Callers opting in must keep that image read-only and retain its GPU texture.
static func compose_channel(target, channel: StringName, job, baseline: Image = null, region := Rect2i(), compact := false, reuse_unchanged := false, dirty_tiles: Dictionary = {}) -> Image:
	if job.cancelled(): return null
	var format := Image.FORMAT_RGBA8
	if channel == &"emission": format = Image.FORMAT_RGBAF
	if channel in Payload.Source.SCALAR_CHANNELS: format = Image.FORMAT_RF if channel == &"heightmap" else Image.FORMAT_R8
	var image: Image
	if baseline and baseline.get_size() in [target.size, Vector2i.ONE] and baseline.get_format() == format and region.has_area():
		image = baseline if reuse_unchanged else _expanded_baseline(baseline, target.size)
		region = region.intersection(Rect2i(Vector2i.ZERO, target.size))
	else:
		region = Rect2i(Vector2i.ZERO, target.size)
		dirty_tiles = {}
		if channel != &"albedo":
			var direct := _direct_detail(target, channel, compact)
			if direct: return direct
			var seed := _sparse_detail_seed(target, channel, job)
			if not seed.is_empty():
				if seed.tiles.is_empty(): return seed.image if compact else _expanded_baseline(seed.image, target.size)
				return compose_channel(target, channel, job, seed.image, region, compact, compact, seed.tiles)
		image = Image.create_empty(target.size.x, target.size.y, false, format)
		# Composite uniform channels once, retaining the normal compositor's
		# group opacity and byte rounding instead of processing every tile.
		if channel != &"albedo":
			var uniform := _uniform_nodes(target.nodes, channel, target.size)
			if uniform.ok:
				var miniature := Target.new()
				miniature.size = Vector2i.ONE
				miniature.nodes = uniform.nodes
				miniature.channel_defaults = target.channel_defaults
				miniature.material_preview.shared_cache = false
				var pixel: Image = miniature.material_preview.composite(miniature, Rect2i(Vector2i.ZERO, Vector2i.ONE), channel)
				if compact:
					pixel.convert(format)
					return pixel
				image.fill(pixel.get_pixel(0, 0))
				return image
	for area in preload("res://addons/GDDraw/gddraw_dirty_regions.gd").regions(target.size, region, dirty_tiles):
		if job.cancelled(): return null
		var part: Image = target.material_preview.composite(target, area, channel)
		if part.get_format() != format: part.convert(format)
		if reuse_unchanged and image == baseline:
			# Compare encoded values before copying a full unchanged image.
			var previous := baseline.get_region(area) if baseline.get_size() == target.size else _expanded_baseline(baseline, area.size)
			if previous.get_data() == part.get_data(): continue
			image = _expanded_baseline(baseline, target.size)
		image.blit_rect(part, Rect2i(Vector2i.ZERO, area.size), area.position)
	return image

static func _expanded_baseline(baseline: Image, size: Vector2i) -> Image:
	if baseline.get_size() == size: return baseline.duplicate()
	var image := Image.create_empty(size.x, size.y, false, baseline.get_format())
	image.fill(baseline.get_pixel(0, 0))
	return image

static func _sparse_detail_seed(target, channel: StringName, job) -> Dictionary:
	# A cold target has no baked baseline yet, but its opaque imported surface
	# is already resolved. Copy that surface and blend only occupied coverage
	# tiles above it. Never trust the latest stroke's dirty set here: older
	# painted layers and newly resolved sources must be included as well.
	var tiles := {}
	var bounds := Rect2i(Vector2i.ZERO, target.size)
	for node in target.nodes:
		if job.cancelled(): return {}
		if not node.visible or node.opacity <= 0: continue
		if node.is_group(): return {} # Group opacity needs the regular compositor.
		if not node.is_material_layer(): continue
		var payload = node.material_payload
		payload._ensure_coverage_tiles()
		if payload._coverage_uniform == 0: continue
		if payload.origin != Vector2i.ZERO or payload._coverage.get_size() != target.size: return {}
		if node.opacity == 1.0 and payload._coverage_uniform == 255:
			# Large/fully covered overlays are cheaper through the existing path.
			if tiles.size() * Preview.TILE * Preview.TILE >= bounds.get_area(): return {}
			var base := Target.new()
			base.size = target.size
			base.nodes = [node]
			var image := _direct_detail(base, channel, true)
			return {"image": image, "tiles": tiles} if image else {}
		var columns := ceili(float(payload._coverage.get_width()) / Payload.COVERAGE_TILE)
		for index in payload._coverage_tile_kinds.size():
			if payload._coverage_tile_kinds[index] == 0: continue
			var local := Rect2i(Vector2i(index % columns, index / columns) * Payload.COVERAGE_TILE, Vector2i.ONE * Payload.COVERAGE_TILE)
			local = local.intersection(Rect2i(Vector2i.ZERO, payload._coverage.get_size()))
			var area := Rect2i(local.position + payload.origin, local.size).intersection(bounds)
			if not area.has_area(): continue
			var first := area.position / Preview.TILE
			var last := (area.end - Vector2i.ONE) / Preview.TILE
			for y in range(first.y, last.y + 1):
				for x in range(first.x, last.x + 1): tiles[Vector2i(x, y)] = true
	return {}

static func _direct_detail(target, channel: StringName, compact: bool) -> Image:
	# A single opaque identity-mapped surface already contains resolved factors,
	# tint and channel selectors. Raster layers affect albedo only.
	var found := []
	if not _direct_payloads(target.nodes, target.size, found) or found.size() != 1: return null
	var source = found[0].get_source()
	var format := Image.FORMAT_RF if channel == &"heightmap" else (Image.FORMAT_RGBAF if channel == &"emission" else (Image.FORMAT_RGBA8 if channel == &"normal" else Image.FORMAT_R8))
	var image: Image = source._images.get(channel)
	if image:
		if image.get_size() != target.size: return null
		image = image.duplicate()
		if image.get_format() != format: image.convert(format)
		if channel == &"normal": Payload.Source.NormalMap.normalize_composite(image)
		return image
	var size: Vector2i = Vector2i.ONE if compact else target.size
	image = Image.create_empty(size.x, size.y, false, format)
	image.fill(source.sample(channel, Vector2.ZERO, false))
	return image

static func _direct_payloads(nodes: Array, size: Vector2i, found: Array) -> bool:
	for node in nodes:
		if not node.visible or node.opacity <= 0: continue
		if node.is_group():
			var children := []
			if not _direct_payloads(node.children, size, children): return false
			if not children.is_empty() and node.opacity != 1.0: return false
			found.append_array(children)
		elif node.is_material_layer():
			var payload = node.material_payload
			payload._ensure_coverage_tiles()
			if payload._coverage_uniform == 0: continue
			if node.opacity != 1.0 or payload._coverage_uniform != 255 or payload.origin != Vector2i.ZERO or payload._coverage.get_size() != size: return false
			if payload.uv_scale != Vector2.ONE or payload.uv_offset != Vector2.ZERO: return false
			found.append(payload)
		if found.size() > 1: return false
	return true

static func _uniform_nodes(nodes: Array, channel: StringName, size: Vector2i) -> Dictionary:
	var result := []
	for node in nodes:
		if not node.visible or node.opacity <= 0: continue
		var copy := Layer.new()
		copy.kind = node.kind
		copy.opacity = node.opacity
		if node.is_group():
			var children := _uniform_nodes(node.children, channel, size)
			if not children.ok: return {"ok": false}
			copy.children = children.nodes
		elif node.is_material_layer():
			var payload = node.material_payload
			payload._ensure_coverage_tiles()
			if payload.origin != Vector2i.ZERO or payload._coverage.get_size() != size or payload._coverage_uniform < 0: return {"ok": false}
			if payload._coverage_uniform != 0 and payload.get_source().has_image(channel): return {"ok": false}
			var single := Image.create_from_data(1, 1, false, Image.FORMAT_R8, PackedByteArray([payload._coverage_uniform]))
			copy.material_payload = Payload.create(payload.get_source(), single)
		else:
			continue # Raster artwork affects albedo only.
		result.append(copy)
	return {"ok": true, "nodes": result}


static func adopt(target, prepared) -> void:
	# Keep the live target identity and saved baseline. Only the prepared artwork
	# and binding conversion enter the already-open stroke's undo transaction.
	for property in ["nodes", "selected_layer_id", "_next_node_serial", "binding", "channel_defaults"]:
		target.set(property, prepared.get(property))
	target._content_revision += 1
