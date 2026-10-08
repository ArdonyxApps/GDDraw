extends "res://tests/test_material_paint_prepare.gd"
const Fill := preload("res://addons/GDDraw/gddraw_material_fill.gd")
const Prepare := Fill.Prepare

func _run() -> void:
	fill_parity()
	await fill_workflow(1024)
	await fill_2d()
	if "--fill-benchmark" in OS.get_cmdline_user_args(): await fill_workflow(4096)
	print("Material fill: %d assertions, %d failures" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)

func fill_2d() -> void:
	var dock := WarmDock.new()
	root.add_child(dock)
	await process_frame
	var original := Image.create_empty(1024, 1024, false, Image.FORMAT_RGBA8)
	original.fill(Color.BLACK)
	dock._reset_layer_session_for_image(original)
	dock._sync_canvas_to_active_layer()
	dock._canvas.active_tool = Canvas.ToolMode.FILL
	dock._material_panel._choose(1)
	check(await wait_ready(dock), "2D fill ready")
	check(dock._prepare_material_gesture(Canvas.ToolMode.FILL), "2D fill destination prepared")
	dock._canvas._flood_fill(Vector2i(1, 1), Color.WHITE)
	check(dock._material_fill_task != null and dock._material_fill_task.busy(), "2D fill uses worker")
	while dock._material_fill_task.busy(): await process_frame
	var target = dock._layer_session.get_active_target()
	check(dock._canvas.get_display_image_reference().get_data() == target.composite().get_data(), "2D fill displays committed albedo")
	check(target.get_selected_layer().material_payload.get_coverage_copy().get_data().count(255) == 1024 * 1024, "2D fill coverage complete")
	dock._undo()
	check(dock._layer_session.get_active_target().composite().get_data() == original.get_data(), "2D fill undo preserves original")
	dock.queue_free()
	await process_frame

func fill_parity() -> void:
	var size := Vector2i(17, 13)
	var reference := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	var mask := Image.create_empty(size.x, size.y, false, Image.FORMAT_R8)
	for y in size.y:
		for x in size.x:
			reference.set_pixel(x, y, Color(0.4 if x % 5 < 3 else 0.8, 0.2, 0.6, 0 if y == 4 else 1))
			mask.set_pixel(x, y, Color(float((x * 53 + y * 17) % 256) / 255, 0, 0))
	for amount in [0.0, 0.001, 0.1, 0.2, 0.37, 0.5, 0.99, 1.0]:
		for tolerance in [0, 110]:
			for global in [false, true]:
				for wrap in [false, true]:
					for selected in [false, true]:
						var canvas := Canvas.new()
						canvas.set_image(MaterialPreview.workspace(mask))
						canvas.material_coverage_mode = true
						canvas.material_strength = amount
						canvas.material_fill_reference = reference
						canvas.fill_tolerance = tolerance
						canvas.fill_mode = Canvas.FillMode.GLOBAL if global else Canvas.FillMode.CONTIGUOUS
						canvas.mirror_mode = Canvas.MirrorMode.BOTH
						canvas._has_selection = selected
						canvas._selection_rect = Rect2i(1, 1, 12, 10)
						if selected:
							canvas._selection_mask = Image.create_empty(12, 10, false, Image.FORMAT_RGBA8)
							canvas._selection_mask.fill(Color.WHITE)
							canvas._selection_mask.fill_rect(Rect2i(3, 2, 2, 3), Color.TRANSPARENT)
						var start := Vector2i(1, 1)
						var options := {"seeds": canvas._get_mirrored_pixels(start), "global": global, "wrap": wrap, "strength": amount, "tolerance": tolerance, "selected": selected, "selection_rect": canvas._selection_rect, "selection_mask": canvas._selection_mask}
						canvas._flood_fill(start, Color.WHITE, true, false, wrap)
						var target := Prepare.Target.new()
						target.initialize(size)
						target.material_preview.shared_cache = false
						target.add_material_layer(Payload.create(Source.create(Color.RED, 0.2, 0.8), mask))
						options["baseline"] = {}
						for channel in Source.CHANNELS:
							options.baseline[channel] = Prepare.compose_channel(target, channel, Prepare.Job.new())
						var result: Dictionary = Fill.new().run(target, reference, options, Prepare.Job.new())
						check(result.ok, "fill worker succeeds")
						var actual: Image = target.get_selected_layer().material_payload.get_coverage_copy()
						check(actual.get_data() == MaterialPreview.coverage(canvas._image).get_data(), "fill parity %s/%s/%s/%s/%s" % [amount, tolerance, global, wrap, selected])
						if result.get("changed", false):
							# Match the existing live compositor's RGBA8 quantization,
							# comparing tiled worker output to its full-region result.
							for channel in Source.CHANNELS:
								var expected: Image = MaterialPreview.new().composite(target, Rect2i(Vector2i.ZERO, size), channel)
								if channel in Source.SCALAR_CHANNELS: expected.convert(Image.FORMAT_RF if channel == &"heightmap" else Image.FORMAT_R8)
								check(result.channels[channel].image.get_data() == expected.get_data(), "filled channel matches full preview " + str(channel))
						canvas.free()

func fill_workflow(side: int) -> void:
	var source := MeshInstance3D.new()
	source.mesh = mesh(texture(side))
	root.add_child(source)
	var dock := WarmDock.new()
	root.add_child(dock)
	await process_frame
	dock._begin_3d_layer_session(Discovery.new().discover([source], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	dock._on_view_mode_selected(1)
	dock._canvas.active_tool = Canvas.ToolMode.FILL
	dock._material_panel._choose(1)
	check(await wait_ready(dock), "fill preparation ready")
	var binding: Dictionary = dock._texture_3d_layer_coordinator.get_preview_entries()[0]
	var before: PackedByteArray = dock._layer_session.get_active_target().composite().get_data()
	var t := Time.get_ticks_usec()
	dock._on_3d_paint_uv_started(hit(dock, binding, Vector2(0.2, 0.2)))
	check(dock._material_fill_task != null and dock._material_fill_task.busy(), "large fill runs as job")
	var click_ms := (Time.get_ticks_usec() - t) / 1000.0
	var frames := 0
	while dock._material_fill_task.busy() and frames < 10000:
		frames += 1
		await process_frame
	check(not dock._material_fill_task.busy(), "fill finishes")
	print("Fill ", side, " click_ms=", click_ms, " total_ms=", (Time.get_ticks_usec() - t) / 1000.0, " responsive_frames=", frames)
	check(frames > 0, "editor frames continue during fill")
	var target = dock._layer_session.get_active_target()
	check(target.get_selected_layer().material_payload.get_coverage_copy().get_data().count(255) == side * side, "whole surface filled")
	if side == 1024:
		verify_channels(dock, "async fill")
		dock._undo()
		check(dock._layer_session.get_active_target().composite().get_data() == before, "fill undo restores surface")
		dock._redo()
		verify_channels(dock, "async fill redo")
		dock._material_panel._choose(0)
		check(await wait_ready(dock), "cancel test preparation ready")
		before = dock._layer_session.get_active_target().composite().get_data()
		dock._on_3d_paint_uv_started(hit(dock, binding, Vector2(0.2, 0.2)))
		dock._material_fill_task.cancel()
		while dock._material_fill_task.busy(): await process_frame
		check(dock._layer_session.get_active_target().composite().get_data() == before, "cancelled fill preserves artwork")
	dock.queue_free()
	source.queue_free()
	await process_frame
