@tool
extends RefCounted
## Bounded source-tile cache. Coverage and hierarchy are applied after sampling.
const Source := preload("res://addons/GDDraw/gddraw_material_source.gd")
const Reference := preload("res://addons/GDDraw/gddraw_material_compositor.gd")
const AlbedoTint := preload("res://addons/GDDraw/gddraw_albedo_tint.gd")
const TILE := 128
const MAX_CACHE_BYTES := 32 * 1024 * 1024
static var _tiles := {}
static var _bytes := 0
static var samples := 0
## Workers use private samplers and never touch the shared UI tile cache.
var shared_cache := true


static func workspace(mask: Image) -> Image:
	var input := mask.get_data()
	if input.count(0) == input.size() or input.count(255) == input.size():
		var result := Image.create_empty(mask.get_width(), mask.get_height(), false, Image.FORMAT_RGBA8)
		result.fill(Color(1, 1, 1, input[0] / 255.0))
		return result
	if mask.get_width() > TILE or mask.get_height() > TILE:
		var result := Image.create_empty(mask.get_width(), mask.get_height(), false, Image.FORMAT_RGBA8)
		result.fill(Color.TRANSPARENT)
		for y in range(0, mask.get_height(), TILE):
			for x in range(0, mask.get_width(), TILE):
				var area := Rect2i(x, y, mini(TILE, mask.get_width() - x), mini(TILE, mask.get_height() - y))
				var part := mask.get_region(area)
				if part.get_data().count(0) == area.size.x * area.size.y: continue
				result.blit_rect(workspace(part), Rect2i(Vector2i.ZERO, area.size), area.position)
		return result
	var bytes := PackedByteArray()
	bytes.resize(input.size() * 4)
	for i in range(input.size()):
		bytes[i * 4] = 255
		bytes[i * 4 + 1] = 255
		bytes[i * 4 + 2] = 255
		bytes[i * 4 + 3] = input[i]
	return Image.create_from_data(mask.get_width(), mask.get_height(), false, Image.FORMAT_RGBA8, bytes)


static func coverage(image: Image) -> Image:
	var input := image.get_data()
	var bytes := PackedByteArray()
	bytes.resize(image.get_width() * image.get_height())
	for i in range(bytes.size()): bytes[i] = input[i * 4 + 3]
	return Image.create_from_data(image.get_width(), image.get_height(), false, Image.FORMAT_R8, bytes)


func render_layer(payload, size: Vector2i, area: Rect2i, channel: StringName = &"albedo", mask_workspace: Image = null) -> Image:
	var result := Image.create_empty(area.size.x, area.size.y, false, Image.FORMAT_RGBAF if channel in [&"heightmap", &"emission"] else Image.FORMAT_RGBA8)
	if area.size.x > TILE or area.size.y > TILE:
		for y in range(area.position.y, area.end.y, TILE):
			for x in range(area.position.x, area.end.x, TILE):
				var part := Rect2i(Vector2i(x, y), Vector2i(TILE, TILE)).intersection(area)
				result.blit_rect(render_layer(payload, size, part, channel, mask_workspace), Rect2i(Vector2i.ZERO, part.size), part.position - area.position)
		return result
	var mask_image: Image = mask_workspace.get_region(area) if mask_workspace else payload.get_coverage_region(area)
	if mask_workspace and mask_image.is_invisible(): return result
	var mask := mask_image.get_data()
	if not mask_workspace and mask.count(0) == mask.size(): return result
	var first := area.position / TILE
	var last := (area.end - Vector2i.ONE) / TILE
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var tile_area := Rect2i(Vector2i(x, y) * TILE, Vector2i(TILE, TILE)).intersection(Rect2i(Vector2i.ZERO, size))
			var tile := _source_tile(payload, size, tile_area, channel)
			var part := area.intersection(tile_area)
			result.blit_rect(tile, Rect2i(part.position - tile_area.position, part.size), part.position - area.position)
	if mask_workspace:
		if mask_image.detect_alpha() == Image.ALPHA_NONE: return result
	elif mask.count(255) == mask.size(): return result
	if channel in [&"heightmap", &"emission"]:
		Source.HeightMap.apply_coverage(result, mask, mask_workspace != null)
		return result
	var bytes := result.get_data()
	for i in range(area.size.x * area.size.y): bytes[i * 4 + 3] = mask[i * 4 + 3] if mask_workspace else mask[i]
	result.set_data(area.size.x, area.size.y, false, Image.FORMAT_RGBA8, bytes)
	return result


func _source_tile(payload, size: Vector2i, area: Rect2i, channel: StringName) -> Image:
	var source = payload.get_source()
	if not shared_cache: return source.sample_region(channel, size, area, payload.uv_scale, payload.uv_offset, payload.repeat_texture)
	var key: String = source.get_fingerprint() + JSON.stringify([size.x, size.y, area.position.x, area.position.y, payload.uv_scale.x, payload.uv_scale.y, payload.uv_offset.x, payload.uv_offset.y, payload.repeat_texture, channel])
	if _tiles.has(key):
		var cached: Image = _tiles[key]
		_tiles.erase(key)
		_tiles[key] = cached
		return cached
	var result: Image = source.sample_region(channel, size, area, payload.uv_scale, payload.uv_offset, payload.repeat_texture)
	samples += 1
	var storage := area.size.x * area.size.y * (16 if channel in [&"heightmap", &"emission"] else 4)
	while _bytes + storage > MAX_CACHE_BYTES and not _tiles.is_empty():
		var oldest: String = _tiles.keys()[0]
		var image: Image = _tiles[oldest]
		_bytes -= image.get_width() * image.get_height() * (16 if image.get_format() == Image.FORMAT_RGBAF else 4)
		_tiles.erase(oldest)
	_tiles[key] = result
	_bytes += storage
	return result


func composite(target, region: Rect2i, channel: StringName, override_id := "", mask_workspace: Image = null) -> Image:
	var result := _compose_nodes(target.nodes, target.size, region, channel, override_id, mask_workspace)
	if channel != &"albedo":
		var background := Image.create_empty(region.size.x, region.size.y, false, Image.FORMAT_RGBAF if channel in [&"heightmap", &"emission"] else Image.FORMAT_RGBA8)
		var value: float = target.channel_defaults.get(channel, 0.0 if channel in [&"metallic", &"emission"] else 1.0)
		background.fill(Source.NormalMap.FLAT if channel == &"normal" else Color(value, value, value, 1))
		background.blend_rect(result, Rect2i(Vector2i.ZERO, region.size), Vector2i.ZERO)
		if channel == &"normal" and Source.NormalMap.has_maps(target.nodes): Source.NormalMap.normalize_composite(background)
		return background
	return result


func _compose_nodes(nodes: Array, size: Vector2i, region: Rect2i, channel: StringName, override_id: String, mask_workspace: Image, legacy_transparent := false) -> Image:
	var result := Image.create_empty(region.size.x, region.size.y, false, Image.FORMAT_RGBAF if channel in [&"heightmap", &"emission"] else Image.FORMAT_RGBA8)
	# Legacy canvas buffers use transparent white. Opaque imported groups expose
	# that otherwise invisible RGB, so their empty pixels must use the same seed.
	if legacy_transparent: result.fill(Color.TRANSPARENT)
	for index in range(nodes.size() - 1, -1, -1):
		var node = nodes[index]
		if not node.visible or node.opacity <= 0: continue
		var pixels: Image
		var position := Vector2i.ZERO
		if node.is_group():
			pixels = _compose_nodes(node.children, size, region, channel, override_id, mask_workspace, channel == &"albedo" and node.albedo_opaque)
			if channel == &"albedo": AlbedoTint.apply(pixels, node.albedo_tint, node.albedo_opaque, Rect2i(-region.position, size))
		elif node.is_material_layer():
			var area := region.intersection(Rect2i(Vector2i.ZERO, size))
			if not area.has_area(): continue
			if channel == &"albedo" and not (node.id == override_id and mask_workspace):
				pixels = node.image.get_region(area)
			else:
				pixels = render_layer(node.material_payload, size, area, channel, mask_workspace if node.id == override_id else null)
			position = area.position - region.position
		elif channel == &"albedo":
			var area := region.intersection(Rect2i(node.origin, node.image.get_size()))
			if not area.has_area(): continue
			pixels = node.image.get_region(Rect2i(area.position - node.origin, area.size))
			position = area.position - region.position
		if pixels: Reference._blend(result, pixels, node.opacity, position)
	return result
