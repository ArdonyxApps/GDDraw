extends "res://tests/test_material_quality.gd"

class HandoffDock extends ResponsiveDock:
	func _advance_material_standby_preparation() -> void: pass

class DenseCoverage extends "res://addons/GDDraw/gddraw_stroke_coverage.gd":
	var pixels := PackedFloat32Array()
	func resize(length: int) -> void: pixels.resize(length)
	func size() -> int: return pixels.size()
	func read(index: int) -> float: return pixels[index]
	func write(index: int, value: float) -> void: pixels[index] = value

class DenseCanvas extends Canvas:
	func _begin_stroke_coverage() -> void:
		_stroke_coverage = DenseCoverage.new()
		if not stroke_overlap_enabled: _stroke_coverage.resize(_image.get_width() * _image.get_height())

func _run() -> void:
	await handoff(false, false)
	await handoff(true, false)
	await handoff(false, true)
	await handoff(false, false, "source")
	await handoff(false, false, "undo")
	await handoff(false, false, "next")
	await handoff(true, false, "next", true)
	await background_preparation()
	sparse_coverage()
	stroke_parity()
	print("Material handoff: %d assertions, %d failures" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)

func wait_handoff(dock) -> void:
	var deadline := Time.get_ticks_msec() + 60000
	while dock._material_3d_active and Time.get_ticks_msec() < deadline: await process_frame
	check(not dock._material_3d_active, "queued gesture completes after release")

func handoff(cold: bool, cancel: bool, interruption := "", tinted := false) -> void:
	var side := 1024
	var hierarchy := Node3D.new()
	root.add_child(hierarchy)
	for i in 3:
		var object := MeshInstance3D.new()
		object.mesh = mesh(texture(side))
		object.mesh.surface_get_material(0).metallic = 0.35
		if tinted: object.mesh.surface_get_material(0).albedo_color = Color(0.5, 0.7, 0.8)
		hierarchy.add_child(object)
	var dock := HandoffDock.new()
	root.add_child(dock)
	await process_frame
	dock._material_surface_preload.budget = 3 * side * side * 4
	dock._begin_3d_layer_session(Discovery.new().discover([hierarchy], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	dock._on_view_mode_selected(1)
	await wait_preloads(dock)
	dock._material_panel._choose(1)
	check(await wait_ready(dock), "active brush ready")
	var bindings: Array = dock._texture_3d_layer_coordinator.get_preview_entries()
	dock._canvas.brush_size = 8
	var counter := CountingPreview.new()
	dock._material_preview = counter
	# Put the first mark outside the 512px feedback preview's coverage index.
	# Sharing that index with the document used to lose this mark on return.
	check(dock._on_3d_paint_uv_started(hit(dock, bindings[0], Vector2(0.2, 0.7))), "gesture begins")
	if cold: dock._material_surface_preload.reset()
	dock._on_3d_paint_uv_dragged(hit(dock, bindings[2], Vector2(0.3, 0.3)))
	check(not dock._material_crossing_hits.is_empty(), "unready destination retains the first sample")
	check(not dock._layer_session.get_target(bindings[2].target_id).binding.get("material_surface", false), "worker has not mutated live artwork")
	check(is_equal_approx(dock._paint_3d_material.metallic, 0.35), "original surface detail remains visible while preparing")
	dock._material_crossing_warmup.set_process(false)
	var feedback = dock._material_crossing_previews.get(bindings[2].target_id)
	check(feedback != null, "cold destination gets immediate albedo feedback")
	if feedback:
		check(feedback.texture == dock._paint_3d_material.albedo_texture, "feedback is bound to the displayed object before preparation completes")
		check(feedback.image.get_size() == Vector2i(512, 512), "temporary preview bounds its image and upload size")
		check(feedback.canvas._image.get_pixel(153, 153).a > 0, "first pending dab is visible without advancing the worker")
	dock._on_3d_paint_uv_dragged(hit(dock, bindings[2], Vector2(0.31, 0.3)))
	dock._on_3d_paint_uv_dragged(hit(dock, bindings[1], Vector2(0.4, 0.4)))
	dock._on_3d_paint_uv_dragged(hit(dock, bindings[0], Vector2(0.5, 0.5)))
	for index in 3:
		var preview = dock._material_crossing_previews.get(bindings[index].target_id)
		check(preview != null, "queued input previews independently on each object")
		if preview:
			var uv: Vector2 = [Vector2(0.5, 0.5), Vector2(0.4, 0.4), Vector2(0.31, 0.3)][index]
			check(preview.canvas._image.get_pixelv(Vector2i(uv * Vector2(preview.target.size))).a > 0, "visible coverage reaches the latest mouse sample while preparation is stopped")
			var displayed = dock._material_crossing_target_material(bindings[index].target_id)
			check(displayed.albedo_texture == preview.texture, "all affected objects display their pending samples")
			check(dock._layer_session.get_target(bindings[index].target_id).size == Vector2i(side, side), "temporary feedback cannot resize document data")
	if feedback:
		dock._on_3d_paint_uv_dragged({})
		dock._on_3d_paint_uv_dragged(hit(dock, bindings[2], Vector2(0.6, 0.3)))
		check(feedback.canvas._image.get_pixel(307, 153).a > 0, "feedback resumes at the mouse after a miss")
		check(feedback.canvas._image.get_pixel(230, 153).a == 0, "feedback does not bridge a pointer gap")
	dock._material_crossing_warmup.set_process(true)
	if interruption == "source":
		var original_source: String = dock._material_panel.chosen.source.get_fingerprint()
		dock._material_panel._choose(0)
		await process_frame
		check(dock._material_crossing_hits.is_empty() and not dock._material_3d_active, "source change finishes pending samples before switching")
		for target in dock._layer_session.paint_targets:
			check(target.get_selected_layer().material_payload.get_source().get_fingerprint() == original_source, "queued samples retain their original material on source switch")
		dock._undo()
		cancel = true
	elif interruption == "undo":
		dock._undo()
		check(dock._history.can_redo(), "undo during preparation keeps the complete stroke available for redo")
		cancel = true
	elif interruption == "next":
		dock._on_3d_paint_uv_finished()
		var accepted := dock._on_3d_paint_uv_started(hit(dock, bindings[0], Vector2(0.7, 0.7)))
		check(dock._history.can_undo(), "next press resolves the previous gesture before starting another")
		if accepted: dock._resolve_3d_brush_gesture(true)
		for target in dock._layer_session.paint_targets:
			check(target.binding.get("material_surface", false) and not target.get_selected_layer().image.is_invisible(), "next press never drops pending marks on other objects")
		dock._undo()
		cancel = true
	check(counter.scalar_regions.is_empty(), "handoff and explicit interruptions never rebuild detail channels in the input handler")
	if cancel:
		dock._resolve_3d_brush_gesture(true)
		for frame in 20: await process_frame
		check(dock._material_crossing_hits.is_empty(), "cancel clears pending samples")
		for target in dock._layer_session.paint_targets:
			check(not target.binding.get("material_surface", false), "cancel restores every target and ignores late worker results: " + interruption)
	else:
		dock._on_3d_paint_uv_finished()
		check(not dock._history.can_undo(), "pending release does not commit a partial gesture")
		await wait_handoff(dock)
		check(dock._material_crossing_previews.is_empty() and dock._material_crossing_preview_materials.is_empty(), "complete gesture releases temporary previews")
		for index in 3:
			var target = dock._layer_session.get_target(bindings[index].target_id)
			check(target.binding.get("material_surface", false), "queued destination converted")
			var uv: Vector2 = [Vector2(0.2, 0.7), Vector2(0.4, 0.4), Vector2(0.3, 0.3)][index]
			check(target.get_selected_layer().material_payload.get_coverage_copy().get_pixelv(Vector2i(uv * side)).r > 0, "first sample survives on every object")
			check(dock._material_3d_channels[target.target_id].albedo.image.get_data() == target.composite().get_data(), "queued strokes preserve exact albedo")
		var first = dock._layer_session.get_target(bindings[0].target_id)
		check(first.get_selected_layer().material_payload.get_coverage_copy().get_pixel(512, 512).r > 0, "queued return to the first target is retained")
		await wait_refinement(dock)
		var thumbnail_deadline := Time.get_ticks_msec() + 5000
		var selected := dock._get_selected_layers_context()
		while (not dock._layer_thumbnail_pending.is_empty() or dock._layer_thumbnail_job != null) and Time.get_ticks_msec() < thumbnail_deadline: await process_frame
		check(dock._layer_thumbnail_pending.is_empty() and dock._layer_thumbnail_job == null, "thumbnail worker drains")
		check(dock._get_selected_layers_context() == selected, "thumbnail publication preserves tree selection")
		var thumbnail: Texture2D = dock._get_layer_thumbnail_texture(first, first.get_selected_layer())
		var expected: Texture2D = dock._decorate_layer_thumbnail(first.get_selected_layer(), first.render_node_thumbnail(first.selected_layer_id, dock.LAYER_THUMBNAIL_SIZE - 4))
		check(thumbnail.get_image().get_data() == expected.get_image().get_data(), "worker thumbnail equals the focused albedo reference")
		dock._undo()
		for target in dock._layer_session.paint_targets:
			check(not target.binding.get("material_surface", false), "one undo restores every queued segment")
		dock._redo()
		for target in dock._layer_session.paint_targets:
			check(target.binding.get("material_surface", false), "redo restores every queued segment")
	check(dock._material_crossing_previews.is_empty(), "interruption/cancel leaves no temporary paint")
	dock.free()
	hierarchy.free()
	await process_frame

func sparse_coverage() -> void:
	var coverage = preload("res://addons/GDDraw/gddraw_stroke_coverage.gd").new()
	coverage.resize(4096 * 4096)
	check(coverage.blocks.is_empty(), "4K stroke starts without a full-image float allocation")
	for index in [0, 1023, 1024, 4096 * 4096 - 1]: coverage.write(index, 0.5)
	for index in [0, 1023, 1024, 4096 * 4096 - 1]: check(coverage.read(index) == 0.5, "sparse coverage preserves block-edge values")
	check(coverage.read(2048) == 0.0, "untouched block reads as zero")
	check(coverage.blocks.size() == 3, "only touched blocks consume memory")

func background_preparation() -> void:
	var warmup = preload("res://addons/GDDraw/gddraw_material_paint_warmup.gd").new()
	root.add_child(warmup)
	var target = warmup.Prepare.Target.new()
	target.initialize(Vector2i(32, 32))
	warmup.allow_gpu_work = false
	warmup.request_surface("background", target, [], true)
	warmup.request_choice("brush", {"name": "Test", "source": Source.create()}, {"scale": Vector2.ONE, "offset": Vector2.ZERO, "repeat": true}, false)
	var deadline := Time.get_ticks_msec() + 5000
	while warmup._upload.is_empty() and Time.get_ticks_msec() < deadline: await process_frame
	check(not warmup._upload.is_empty(), "CPU surface preparation advances while uploads are deferred")
	check(warmup.prepared_result.is_empty(), "deferred upload is not advertised as GPU ready")
	for entry in warmup._upload.get("channels", {}).values(): check(not entry.has("texture"), "no GPU uploads while drawing")
	warmup.allow_gpu_work = true
	deadline = Time.get_ticks_msec() + 5000
	while warmup.busy() and Time.get_ticks_msec() < deadline: await process_frame
	check(not warmup.prepared_result.is_empty(), "preparation completes after uploads resume")
	warmup.free()

func stroke_parity() -> void:
	var triangle := PackedVector2Array([Vector2.ZERO, Vector2(2, 0), Vector2(0, 2)])
	for material in [false, true]:
		for erase in [false, true]:
			for head in [Canvas.BrushHead.SQUARE, Canvas.BrushHead.CIRCLE]:
				var actual := Canvas.new()
				var reference := DenseCanvas.new()
				for canvas in [actual, reference]:
					root.add_child(canvas)
					var base := Image.create_empty(65, 33, false, Image.FORMAT_RGBA8)
					base.fill(Color(0.2, 0.3, 0.5, 0.4))
					canvas.set_image(base)
					canvas.material_coverage_mode = material
					canvas.material_strength = 0.6
					canvas.stroke_overlap_enabled = false
					canvas.active_tool = Canvas.ToolMode.ERASER if erase else Canvas.ToolMode.BRUSH
					canvas.brush_color = Color(0.8, 0.7, 0.2, 0.7)
					canvas.brush_size = 12
					canvas.brush_head = head
					canvas.brush_hardness = 0.3
					canvas.pixel_perfect = false
					canvas.begin_uv_triangle_stroke(Vector2(0.45, 0.45), triangle)
					canvas.continue_uv_triangle_stroke(Vector2(0.55, 0.55), triangle)
					var state: Dictionary = canvas.suspend_uv_triangle_stroke()
					canvas.resume_uv_triangle_stroke(state, Vector2(0.5, 0.5), triangle)
					canvas.end_uv_triangle_stroke()
				check(actual.get_image_copy().get_data() == reference.get_image_copy().get_data(), "sparse strokes match dense overlap accumulation across suspension, color/material and erasing")
				actual.free()
				reference.free()
