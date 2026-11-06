@tool
extends RefCounted
## Disposable albedo feedback while the authoritative, full-size stroke queues.
## Uses the same brush and layer compositor, but never writes to the document.
const Prepare := preload("res://addons/GDDraw/gddraw_material_paint_prepare.gd")
const MAX_SIDE := 512

class MaskCanvas extends "res://addons/GDDraw/gddraw_canvas.gd":
	# This canvas is a rasterizer only: no UI, history, signals or GPU mask upload.
	func _refresh_texture() -> void: pass

var canvas: MaskCanvas
var target
var image: Image
var texture: ImageTexture
var scale := 1.0

func initialize(original, baseline: Image, tint: Color, choice: Dictionary, placement: Dictionary, brush) -> bool:
	scale = minf(1.0, float(MAX_SIDE) / maxi(original.size.x, original.size.y))
	target = Prepare.snapshot(original)
	target.size = Vector2i(maxi(1, roundi(original.size.x * scale)), maxi(1, roundi(original.size.y * scale)))
	_resize_nodes(target.nodes)
	if not target.binding.get("material_surface", false):
		# Imported color layers already contain the source albedo. Other channels
		# are irrelevant to this private preview and need no readback/conversion.
		if not Prepare.Support.convert(target, {"ok": true, "source": Prepare.Payload.Source.create(tint), "key": "handoff", "albedo_tint": tint}): return false
	var prepared := Prepare.prepare_brush(target, choice, placement, brush.active_tool == brush.ToolMode.ERASER, Prepare.Job.new())
	if not prepared.get("ok", false): return false
	canvas = MaskCanvas.new()
	canvas._image = prepared.workspace
	canvas._document_rect = Rect2i(Vector2i.ZERO, target.size)
	canvas.material_coverage_mode = true
	canvas.editing_enabled = true
	image = baseline.duplicate()
	image.resize(target.size.x, target.size.y, Image.INTERPOLATE_BILINEAR)
	image.convert(Image.FORMAT_RGBA8)
	if not original.binding.get("material_surface", false):
		Prepare.Preview.AlbedoTint.apply(image, tint, true, Rect2i(Vector2i.ZERO, target.size))
	texture = ImageTexture.create_from_image(image)
	return true

func _resize_nodes(nodes: Array) -> void:
	for node in nodes:
		node.origin = Vector2i((Vector2(node.origin) * scale).round())
		for property in ["image", "eraser_source", "text_mask", "gradient_mask"]:
			var pixels: Image = node.get(property)
			if pixels:
				pixels.resize(maxi(1, roundi(pixels.get_width() * scale)), maxi(1, roundi(pixels.get_height() * scale)), Image.INTERPOLATE_BILINEAR)
		if node.material_payload:
			var payload = node.material_payload
			var mask: Image = payload.get_coverage_copy()
			mask.resize(target.size.x, target.size.y, Image.INTERPOLATE_BILINEAR)
			var locked: bool = payload.locked
			payload.locked = false
			payload.replace_coverage(mask)
			payload.locked = locked
		_resize_nodes(node.children)

func draw_hit(hit: Dictionary, brush, connect: bool, shift: Vector2, previous_triangle: PackedVector2Array) -> void:
	for property in ["active_tool", "brush_head", "brush_hardness", "brush_touch_pixels", "pixel_perfect", "stroke_overlap_enabled", "material_strength"]:
		canvas.set(property, brush.get(property))
	canvas.brush_size = maxi(1, roundi(brush.brush_size * scale))
	canvas.material_texture_repeat = bool(hit.get("texture_repeat", false))
	canvas._has_selection = brush._has_selection
	if canvas._has_selection:
		canvas._selection_rect = Rect2i(Vector2i((Vector2(brush._selection_rect.position) * scale).round()), Vector2i((Vector2(brush._selection_rect.size) * scale).ceil()))
		canvas._selection_mask = brush._selection_mask.duplicate() if brush._selection_mask else null
		if canvas._selection_mask: canvas._selection_mask.resize(maxi(1, canvas._selection_rect.size.x), maxi(1, canvas._selection_rect.size.y), Image.INTERPOLATE_NEAREST)
	var uv: Vector2 = hit.get("texture_uv", hit.get("uv", Vector2.ZERO))
	var triangle: PackedVector2Array = hit.get("texture_triangle_uvs", hit.get("triangle_uvs", PackedVector2Array()))
	if canvas.is_uv_stroke_active():
		canvas.continue_uv_triangle_stroke(uv, triangle, connect, canvas.material_texture_repeat, shift, previous_triangle)
	else:
		canvas.begin_uv_triangle_stroke(uv, triangle, null, canvas.material_texture_repeat)
	var area: Rect2i = canvas.material_preview_dirty_rect
	if not area.has_area(): return
	var pixels: Image = target.material_preview.composite(target, area, &"albedo", target.selected_layer_id, canvas._image)
	image.blit_rect(pixels, Rect2i(Vector2i.ZERO, area.size), area.position)
	texture.update(image)
	canvas.material_preview_dirty_rect = Rect2i()

func dispose() -> void:
	if is_instance_valid(canvas): canvas.free()
	canvas = null
