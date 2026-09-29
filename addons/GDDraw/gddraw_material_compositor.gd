@tool
extends RefCounted
## Pure CPU reference compositor. Inputs are topmost-first legacy layer nodes
## and phase-one MaterialLayer objects, including mixed legacy groups.
## It never edits targets, caches, source images, or scene resources.

const LayerNode := preload("res://addons/GDDraw/gddraw_layer_node.gd")
const MaterialLayer := preload("res://addons/GDDraw/gddraw_material_layer.gd")
const Source := preload("res://addons/GDDraw/gddraw_material_source.gd")
const CHANNELS := Source.CHANNELS
const MAX_DEPTH := 64


static func composite(nodes: Array, size: Vector2i, defaults: Dictionary = {}) -> Dictionary:
	return composite_region(nodes, size, Rect2i(Vector2i.ZERO, size), defaults)


static func composite_region(nodes: Array, size: Vector2i, region: Rect2i, defaults: Dictionary = {}) -> Dictionary:
	if size.x <= 0 or size.y <= 0 or size.x > Source.MAX_DIMENSION or size.y > Source.MAX_DIMENSION:
		return _error("Invalid material target dimensions.")
	if not region.has_area() or not Rect2i(Vector2i.ZERO, size).encloses(region):
		return _error("The composite region must be inside the target.")
	for channel in defaults:
		if channel not in [&"roughness", &"metallic"] or not Source.valid_unit(defaults[channel]):
			return _error("Invalid material channel default.")
	if not _valid_nodes(nodes, 0):
		return _error("Invalid material layer tree.")
	var output := _buffers(region.size)
	output.roughness.fill(Color(float(defaults.get(&"roughness", 1.0)), 0, 0, 1))
	output.metallic.fill(Color(float(defaults.get(&"metallic", 0.0)), 0, 0, 1))
	_composite_nodes(output, nodes, size, region)
	# Scalar alpha is only an internal group-contribution weight. It is never
	# exported as albedo alpha or interpreted as color data.
	output.roughness.convert(Image.FORMAT_R8)
	output.metallic.convert(Image.FORMAT_R8)
	output["ok"] = true
	output["region"] = region
	return output


static func _valid_nodes(nodes: Array, depth: int) -> bool:
	if depth > MAX_DEPTH:
		return false
	for node in nodes:
		if not (node is LayerNode or node is MaterialLayer) or not Source.valid_unit(node.opacity):
			return false
		if node is MaterialLayer:
			if not node.is_valid() or not node.uv_scale.is_finite() or not node.uv_offset.is_finite():
				return false
		elif node.is_group():
			if not _valid_nodes(node.children, depth + 1):
				return false
		elif not node.is_paint_layer() or not node.image or node.image.is_empty() or node.image.get_format() != Image.FORMAT_RGBA8 or node.image.is_compressed():
			return false
	return true


static func _buffers(size: Vector2i) -> Dictionary:
	var result := {}
	for channel in CHANNELS:
		var image := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
		image.fill(Color.TRANSPARENT)
		result[channel] = image
	return result


static func _composite_nodes(output: Dictionary, nodes: Array, size: Vector2i, region: Rect2i) -> void:
	for index in range(nodes.size() - 1, -1, -1):
		var node = nodes[index]
		if not node.visible or node.opacity <= 0.0:
			continue
		if node is MaterialLayer:
			var area: Rect2i = region.intersection(node.get_bounds())
			if not area.has_area():
				continue
			var material := _render_material(node, size, area)
			for channel in CHANNELS:
				_blend(output[channel], material[channel], node.opacity, area.position - region.position)
		elif node.is_group():
			# Empty scalar group buffers are transparent, never roughness=1 or
			# metallic=0. Thus albedo-only children cannot reset surface properties.
			var group := _buffers(region.size)
			_composite_nodes(group, node.children, size, region)
			for channel in CHANNELS:
				_blend(output[channel], group[channel], node.opacity, Vector2i.ZERO)
		else:
			var area := region.intersection(Rect2i(node.origin, node.image.get_size()))
			if area.has_area():
				var pixels: Image = node.image.get_region(Rect2i(area.position - node.origin, area.size))
				_blend(output.albedo, pixels, node.opacity, area.position - region.position)


static func _render_material(layer: MaterialLayer, size: Vector2i, area: Rect2i) -> Dictionary:
	var result := {}
	var coverage := layer.get_coverage_region(area).get_data()
	var source := layer.get_source()
	for channel in CHANNELS:
		if not source.has_image(channel):
			# Constants need no UV math or per-pixel color evaluation. Only the
			# shared alpha mask is copied; Image.fill supplies the channel values.
			var constant_image := Image.create_empty(area.size.x, area.size.y, false, Image.FORMAT_RGBA8)
			var color := source.sample(channel, Vector2.ZERO, false)
			constant_image.fill(color)
			var constant_bytes := constant_image.get_data()
			for pixel in range(coverage.size()):
				constant_bytes[pixel * 4 + 3] = coverage[pixel]
			constant_image.set_data(area.size.x, area.size.y, false, Image.FORMAT_RGBA8, constant_bytes)
			result[channel] = constant_image
			continue
		var bytes := PackedByteArray()
		bytes.resize(area.size.x * area.size.y * 4)
		for y in range(area.size.y):
			for x in range(area.size.x):
				var pixel := y * area.size.x + x
				if coverage[pixel] == 0:
					continue
				var uv := (Vector2(area.position + Vector2i(x, y)) + Vector2(0.5, 0.5)) / Vector2(size)
				var color := source.sample(channel, uv * layer.uv_scale + layer.uv_offset, layer.repeat_texture)
				var offset := pixel * 4
				bytes[offset] = roundi(color.r * 255.0)
				bytes[offset + 1] = roundi(color.g * 255.0)
				bytes[offset + 2] = roundi(color.b * 255.0)
				bytes[offset + 3] = coverage[pixel]
		result[channel] = Image.create_from_data(area.size.x, area.size.y, false, Image.FORMAT_RGBA8, bytes)
	return result


static func _blend(destination: Image, source: Image, opacity: float, position: Vector2i) -> void:
	# Match the legacy RGBA8 compositor exactly, including opacity quantization.
	if opacity < 0.999999:
		var bytes := source.get_data()
		for offset in range(3, bytes.size(), 4):
			bytes[offset] = roundi(float(bytes[offset]) * opacity)
		source = Image.create_from_data(source.get_width(), source.get_height(), false, Image.FORMAT_RGBA8, bytes)
	destination.blend_rect(source, Rect2i(Vector2i.ZERO, source.get_size()), position)


static func _error(message: String) -> Dictionary:
	return {"ok": false, "error": message}
