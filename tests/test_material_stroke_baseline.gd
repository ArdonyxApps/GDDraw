extends "res://tests/test_material_refinement.gd"
const CanvasType := preload("res://addons/GDDraw/gddraw_canvas.gd")

func _run() -> void:
	for overlap in [false, true]:
		for erase in [false, true]: compare_strokes(overlap, erase)
	print("Material stroke baselines: %d assertions, %d failures" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)

func compare_strokes(overlap: bool, erase: bool) -> void:
	var original := image_filled(Vector2i(513, 513), Color(1, 1, 1, 0.4))
	var canvases := []
	for sparse in [false, true]:
		var canvas := CanvasType.new()
		canvas.set_image(original)
		canvas.material_coverage_mode = true
		canvas.material_external_history = sparse
		canvas.stroke_overlap_enabled = overlap
		canvas.material_strength = 0.6
		canvas.active_tool = CanvasType.ToolMode.ERASER if erase else CanvasType.ToolMode.BRUSH
		canvas.brush_size = 1
		canvas.begin_uv_triangle_stroke(Vector2(0.1, 0.1), PackedVector2Array([Vector2.ZERO, Vector2.RIGHT, Vector2.DOWN]))
		check((canvas._stroke_start_image == null) == sparse, "only external material history uses sparse original pixels")
		for strength in [0.2, 0.7, 0.4, 1.0]:
			for position in [Vector2i(1, 1), Vector2i(127, 127), Vector2i(128, 128), Vector2i(512, 512)]:
				canvas._paint_pixel(position.x, position.y, Color.WHITE, strength, erase)
		var state: Dictionary = canvas.suspend_uv_triangle_stroke()
		canvas.resume_uv_triangle_stroke(state, Vector2(0.1, 0.1), PackedVector2Array([Vector2.ZERO, Vector2.RIGHT, Vector2.DOWN]))
		canvas._paint_pixel(1, 1, Color.WHITE, 0.8, erase)
		canvases.append(canvas)
	check(canvases[0]._image.get_data() == canvases[1]._image.get_data(), "sparse baseline preserves overlap/erasing bytes across object visits")
	var bytes := 0
	for patch in canvases[1]._stroke_start_tiles.values(): bytes += patch.get_data_size()
	check(bytes < original.get_data_size() / 4, "small marks retain only a fraction of a full stroke-start image")
	for canvas in canvases:
		canvas._cancel_stroke()
		check(canvas._image.get_data() == original.get_data(), "cancel restores exact original workspace")
		canvas.free()
