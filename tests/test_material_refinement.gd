extends "res://tests/test_material_quality.gd"

const Refinement := preload("res://addons/GDDraw/gddraw_material_refinement.gd")
const Prepare := Refinement.Prepare


func _run() -> void:
	regional_channel_reuse()
	flat_paint_and_erasing()
	precision_and_fallbacks()
	await empty_batch_lifecycle()
	await publication_reuses_textures()
	if "--benchmark" in OS.get_cmdline_user_args(): benchmark_reuse()
	print("Material refinement: %d assertions, %d failures" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)


func image_filled(size: Vector2i, color: Color, format := Image.FORMAT_RGBA8) -> Image:
	var image := Image.create_empty(size.x, size.y, false, format)
	image.fill(color)
	return image


func base_target(size := Vector2i(263, 133)):
	var target := Prepare.Target.new()
	target.size = size
	target.material_preview.shared_cache = false
	target.add_material_layer(Payload.create_uniform(Source.create(), size, 255))
	return target


func detail_baseline(target) -> Dictionary:
	var images := {}
	for channel in Source.CHANNELS:
		if channel != &"albedo": images[channel] = Prepare.compose_channel(target, channel, Prepare.Job.new())
	return images


func add_patch(target, source, region: Rect2i, amount := 1.0, parent := "") -> String:
	var mask := image_filled(target.size, Color.BLACK, Image.FORMAT_R8)
	mask.fill_rect(region, Color(amount, 0, 0))
	return target.add_material_layer(Payload.create(source, mask), parent)


func refine(target, baseline: Dictionary, region: Rect2i) -> Dictionary:
	return Refinement.compose({"target": Prepare.snapshot(target), "baseline": baseline, "region": region}, Prepare.Job.new())


func verify_result(target, baseline: Dictionary, result: Dictionary, label: String) -> void:
	check(result.ok, label + " completes")
	var expected: Dictionary = target.composite_channels()
	for channel in Source.CHANNELS:
		if channel == &"albedo": continue
		var actual: Image = result.channels[channel].image if result.channels.has(channel) else baseline.get(channel)
		check(actual != null and actual.get_data() == expected[channel].get_data(), label + " exact merged " + str(channel))


func regional_channel_reuse() -> void:
	var target = base_target()
	var baseline := detail_baseline(target)
	var region := Rect2i(122, 12, 19, 17)
	add_patch(target, Source.create(Color.RED), region)
	var result := refine(target, baseline, region)
	check(result.channels.is_empty(), "albedo-only difference uploads no detail channels")
	verify_result(target, baseline, result, "albedo-only difference")
	var normal: Image = Prepare.compose_channel(target, &"normal", Prepare.Job.new(), baseline.normal, region, false, true)
	check(normal == baseline.normal, "unchanged path returns original image without copying its storage")
	normal = Prepare.compose_channel(target, &"normal", Prepare.Job.new(), baseline.normal, region)
	check(normal != baseline.normal, "existing callers still receive an independent image")
	normal.set_pixel(0, 0, Color.RED)
	check(baseline.normal.get_pixel(0, 0) == Source.NormalMap.FLAT, "existing caller mutation cannot modify baseline")
	# Quantization is compared after converting the composited patch to R8.
	target = base_target()
	target.channel_defaults[&"roughness"] = 0.5
	target.replace_material_source(target.selected_layer_id, Source.create(Color.WHITE, 0.5))
	baseline = detail_baseline(target)
	add_patch(target, Source.create(Color.RED, 0.500001), region)
	result = refine(target, baseline, region)
	check(not result.channels.has(&"roughness"), "sub-quantization roughness change reuses identical encoded pixels")
	verify_result(target, baseline, result, "R8 quantization")
	# The first differing tile can be at either end of a multi-tile region.
	for patch in [Rect2i(1, 1, 3, 3), Rect2i(260, 130, 3, 3)]:
		target = base_target()
		baseline = detail_baseline(target)
		var before: PackedByteArray = baseline.roughness.get_data()
		var group: String = target.add_group("Half strength")
		target.set_node_opacity(group, 0.5)
		add_patch(target, Source.create(Color.BLUE, 0.2), patch, 0.6, group)
		result = refine(target, baseline, Rect2i(Vector2i.ZERO, target.size))
		check(result.channels.size() == 1 and result.channels.has(&"roughness"), "only changed roughness enters upload queue")
		check(baseline.roughness.get_data() == before, "changed channel preserves private baseline")
		verify_result(target, baseline, result, "soft group at " + str(patch.position))


func flat_paint_and_erasing() -> void:
	var target = base_target()
	var map := Source.NormalMap.prepare(image_filled(Vector2i(3, 5), Color(0.8, 0.3, 1)))
	var source = Source.create(Color.WHITE, 1.0, 0.0, {&"normal": map})
	var id: String = target.add_material_layer(Payload.create_uniform(source, target.size, 255))
	var baseline := detail_baseline(target)
	var region := Rect2i(122, 21, 21, 19)
	var flat: String = add_patch(target, Source.create(Color.RED), region)
	var result := refine(target, baseline, region)
	check(result.channels.has(&"normal"), "source without a normal map still erases existing normal detail")
	check(result.channels.normal.image.get_pixelv(region.position) == Source.NormalMap.FLAT, "flat paint removes underlying normal")
	verify_result(target, baseline, result, "flat over detailed")
	baseline.normal = result.channels.normal.image
	target.replace_material_coverage(flat, image_filled(target.size, Color.BLACK, Image.FORMAT_R8))
	result = refine(target, baseline, region)
	check(result.channels.has(&"normal"), "erasing flat paint restores underlying detail")
	verify_result(target, baseline, result, "erased flat layer")
	baseline.normal = result.channels.normal.image
	# Erasing a detailed layer must also expose the flat background.
	target.replace_material_coverage(id, image_filled(target.size, Color.BLACK, Image.FORMAT_R8))
	result = refine(target, baseline, Rect2i(Vector2i.ZERO, target.size))
	check(result.channels.has(&"normal"), "erasing detailed coverage produces a changed flat normal map")
	verify_result(target, baseline, result, "erased detailed layer")


func precision_and_fallbacks() -> void:
	var target = base_target()
	var region := Rect2i(5, 7, 13, 9)
	var height := image_filled(Vector2i(3, 5), Color(0.6, 0, 0), Image.FORMAT_RF)
	target.replace_material_source(target.selected_layer_id, Source.create(Color.WHITE, 1.0, 0.0, {&"heightmap": height}))
	var baseline := detail_baseline(target)
	height = image_filled(Vector2i(3, 5), Color(0.600001, 0, 0), Image.FORMAT_RF)
	add_patch(target, Source.create(Color.RED, 1.0, 0.0, {&"heightmap": height}), region)
	var result := refine(target, baseline, region)
	check(result.channels.has(&"heightmap") and result.channels.size() == 1, "RF height difference below an 8-bit step is preserved")
	check(result.channels.heightmap.image.get_format() == Image.FORMAT_RF, "height retains full float precision")
	verify_result(target, baseline, result, "RF height precision")
	target = base_target()
	baseline = detail_baseline(target)
	for replacement in [null, image_filled(Vector2i(2, 2), Color.WHITE, Image.FORMAT_R8), image_filled(target.size, Color.WHITE)]:
		var incomplete := baseline.duplicate()
		if replacement == null: incomplete.erase(&"roughness")
		else: incomplete.roughness = replacement
		result = refine(target, incomplete, region)
		check(result.channels.has(&"roughness"), "missing, incompatible-size or wrong-format baseline is rebuilt")
		verify_result(target, incomplete, result, "invalid baseline")
	result = refine(target, {}, region)
	check(result.channels.size() == Source.CHANNELS.size() - 1, "cold target still builds every detail channel")
	verify_result(target, {}, result, "cold target")
	result = refine(target, baseline, Rect2i())
	check(result.channels.size() == Source.CHANNELS.size() - 1, "unknown dirty region conservatively rebuilds all channels")
	verify_result(target, baseline, result, "unknown region")
	var job := Prepare.Job.new()
	job.cancel()
	result = Refinement.compose({"target": target, "baseline": baseline, "region": region}, job)
	check(not result.ok and result.get("cancelled", false), "cancelled comparison never returns a successful empty batch")


func empty_batch_lifecycle() -> void:
	var target = base_target(Vector2i(17, 13))
	var input := {"target": target, "baseline": detail_baseline(target), "region": Rect2i(1, 1, 3, 3)}
	var state := {"key": "old", "publish": true}
	var completions: Array = []
	var worker := Refinement.new()
	root.add_child(worker)
	worker.set_process(false)
	worker.accepts = func(_id, key): return key == state.key
	worker.can_publish = func(): return state.publish
	worker.completed.connect(func(_id, key, channels): completions.append({"key": key, "channels": channels}))
	worker.request("target", "old", func(): return input)
	worker._process(0.0)
	state.publish = false
	var deadline := Time.get_ticks_msec() + 5000
	while worker._job != null and Time.get_ticks_msec() < deadline:
		worker._process(0.0)
		await process_frame
	check(worker._job == null and worker.busy(), "empty batch waits after computation")
	worker._process(0.0)
	check(completions.is_empty() and worker.busy(), "empty batch obeys publication gate")
	state.key = "new"
	worker.request("target", "new", func(): return input)
	state.publish = true
	deadline = Time.get_ticks_msec() + 5000
	while worker.busy() and Time.get_ticks_msec() < deadline:
		worker._process(0.0)
		await process_frame
	check(not worker.busy() and completions.size() == 1, "superseded empty batch cannot publish")
	check(completions.size() == 1 and completions[0].key == "new" and completions[0].channels.is_empty(), "newest all-unchanged revision still completes")
	worker.free()


func publication_reuses_textures() -> void:
	var object := MeshInstance3D.new()
	object.mesh = mesh(texture(64))
	root.add_child(object)
	var dock := ResponsiveDock.new()
	root.add_child(dock)
	await process_frame
	dock._begin_3d_layer_session(Discovery.new().discover([object], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	dock._on_view_mode_selected(1)
	dock._material_panel._choose(0)
	var binding: Dictionary = dock._texture_3d_layer_coordinator.get_preview_entries()[0]
	check(dock._on_3d_paint_uv_started(hit(dock, binding, Vector2(0.1, 0.1))), "initialize real refinement target")
	dock._sync_3d_paint_texture()
	dock._on_3d_paint_uv_finished()
	await wait_refinement(dock)
	var target = dock._layer_session.get_active_target()
	var region := Rect2i(20, 20, 5, 5)
	var id := add_patch(target, Source.create(Color.RED), region)
	var batches: Array = []
	dock._material_refinement.completed.connect(func(_id, _key, channels): batches.append(channels))
	for roughness in [1.0, 0.2]:
		target.replace_material_source(id, Source.create(Color.RED, roughness))
		var cache: Dictionary = dock._material_3d_channels[target.target_id]
		# Simulate the already-committed albedo stage before queuing detail work.
		var albedo: Image = target.composite()
		cache[&"albedo"] = {"image": albedo, "texture": ImageTexture.create_from_image(albedo)}
		var original := cache.duplicate()
		cache["deferred"] = true
		cache["deferred_rect"] = region
		check(dock._promote_deferred_material_preview(target), "queue regional refinement")
		await wait_refinement(dock)
		cache = dock._material_3d_channels[target.target_id]
		check(not cache.get("deferred", false), "empty or partial batch completes target readiness")
		check(batches.back().size() == (0 if roughness == 1.0 else 1), "only changed maps are published")
		for channel in Source.CHANNELS:
			if channel == &"albedo": continue
			if channel == &"roughness" and roughness != 1.0:
				check(cache[channel].texture != original[channel].texture, "changed roughness receives new GPU texture")
			else:
				check(cache[channel].image == original[channel].image and cache[channel].texture == original[channel].texture, "unchanged CPU/GPU identity retained: " + str(channel))
		var expected: Dictionary = target.composite_channels()
		for channel in Source.CHANNELS:
			if channel != &"albedo": check(cache[channel].image.get_data() == expected[channel].get_data(), "published detail exact: " + str(channel))
	var exported: Dictionary = dock.MaterialExport.write_textures(target, "res://refinement_export_%d/material.tres" % Time.get_ticks_usec(), [], true, dock._material_3d_channels[target.target_id])
	check(exported.status == "ok" and exported.timings.cached_channels == Source.CHANNELS.size(), "export reuses the completed mixed batch")
	var exact: Dictionary = target.composite_channels()
	for channel in Source.CHANNELS:
		check(exported.images[channel].get_data() == exact[channel].get_data(), "export retains exact " + str(channel))
	dock.MaterialExport.discard_pending(exported)
	# An image without its matching GPU texture cannot be skipped.
	var cache: Dictionary = dock._material_3d_channels[target.target_id]
	for replacement in [null, ImageTexture.create_from_image(image_filled(Vector2i.ONE, Source.NormalMap.FLAT))]:
		cache.normal = {"image": cache.normal.image, "texture": replacement}
		cache["deferred"] = true
		cache["deferred_rect"] = region
		dock._promote_deferred_material_preview(target)
		await wait_refinement(dock)
		check(cache.normal.get("texture") is Texture2D and batches.back().has(&"normal"), "missing or wrong-size GPU texture forces a rebuild and upload")
	dock.free()
	object.free()
	await process_frame


func benchmark_reuse() -> void:
	var target = base_target(Vector2i(4096, 4096))
	var baseline := detail_baseline(target)
	var region := Rect2i(2000, 2000, 12, 12)
	var id := add_patch(target, Source.create(Color.RED), region)
	var normal := Source.NormalMap.prepare(image_filled(Vector2i(3, 5), Color(0.8, 0.3, 1)))
	var height := image_filled(Vector2i(3, 5), Color(0.3, 0, 0), Image.FORMAT_RF)
	var cases := {
		"albedo_only": Source.create(Color.RED),
		"roughness_only": Source.create(Color.RED, 0.2),
		"all_detail": Source.create(Color.RED, 0.2, 0.8, {&"normal": normal, &"heightmap": height}, 0.3),
	}
	for label in cases:
		target.replace_material_source(id, cases[label])
		var timings := {"previous": [], "reuse": []}
		var upload_bytes := {}
		for round_index in range(5):
			for mode in (["previous", "reuse"] if round_index % 2 == 0 else ["reuse", "previous"]):
				var channels := {}
				var started := Time.get_ticks_usec()
				if mode == "reuse": channels = refine(target, baseline, region).channels
				else:
					for channel in baseline: channels[channel] = {"image": Prepare.compose_channel(target, channel, Prepare.Job.new(), baseline[channel], region)}
				timings[mode].append((Time.get_ticks_usec() - started) / 1000.0)
				var bytes := 0
				for entry in channels.values(): bytes += entry.image.get_data_size()
				upload_bytes[mode] = bytes
		for mode in timings: timings[mode].sort()
		print("REUSE_BENCH case=", label, " median_ms previous=", timings.previous[2], " reuse=", timings.reuse[2], " queued_image_bytes=", upload_bytes)
