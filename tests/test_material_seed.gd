extends "res://tests/test_material_refinement.gd"

func _run() -> void:
	seed_equivalence()
	compact_regional_baseline()
	cold_sparse_baseline()
	if "--benchmark" in OS.get_cmdline_user_args(): benchmark_compact_baseline()
	await publication_reuses_textures()
	print("Original detail baselines: %d assertions, %d failures" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)

func seed_equivalence() -> void:
	var size := Vector2i(19, 13)
	var normal := image_filled(size, Color(0.7, 0.3, 0.9))
	var scalar := image_filled(size, Color(0.45, 0, 0), Image.FORMAT_R8)
	var height := image_filled(size, Color(0.3456789, 0, 0), Image.FORMAT_RF)
	for x in size.x:
		normal.set_pixel(x, 3, Color(float(x) / size.x, 0.65, 0.95))
		scalar.set_pixel(x, 3, Color(float(x) / size.x, 0, 0))
		height.set_pixel(x, 3, Color(0.123456 + x * 0.012345, 0, 0))
	for textured in [false, true]:
		var target = base_target(size)
		var source = Source.create(Color.BLUE, 0.2345, 0.8765, {&"normal": normal, &"roughness": scalar, &"ao": scalar, &"heightmap": height} if textured else {}, 0.5678)
		target.replace_material_source(target.selected_layer_id, source)
		var exact: Dictionary = target.composite_channels()
		for channel in Source.CHANNELS:
			if channel == &"albedo": continue
			var seeded := Prepare._direct_detail(target, channel, false)
			check(seeded != null and seeded.get_data() == exact[channel].get_data(), "identity source seeds exact " + str(channel))
			var normal_path := Prepare.compose_channel(target, channel, Prepare.Job.new())
			check(normal_path.get_data() == exact[channel].get_data(), "default compositor uses equivalent seed " + str(channel))
		var payload = target.get_selected_layer().material_payload
		payload.uv_scale = Vector2(2, 1)
		check(Prepare._direct_detail(target, &"normal", false) == null, "nonidentity mapping retains compositor fallback")
		payload.uv_scale = Vector2.ONE
		target.get_selected_layer().opacity = 0.4
		check(Prepare._direct_detail(target, &"normal", false) == null, "partial opacity retains blend fallback")
		target.get_selected_layer().opacity = 1.0
		add_patch(target, source, Rect2i(0, 0, 1, 1))
		check(Prepare._direct_detail(target, &"normal", false) == null, "painted coverage retains layered compositor")
	var target = base_target(size)
	var baseline := detail_baseline(target)
	var result := Refinement.compose({"target": Prepare.snapshot(target, true), "baseline": baseline, "region": Rect2i(0, 0, 1, 1), "needs_upload": {&"normal": true}}, Prepare.Job.new())
	check(result.channels.size() == 1 and result.channels.normal.image == baseline.normal, "current CPU baseline is uploaded without being baked or copied again")

func compact_regional_baseline() -> void:
	var target = base_target(Vector2i(263, 263))
	var baseline := {}
	for channel in Source.CHANNELS:
		if channel != &"albedo": baseline[channel] = Prepare.compose_channel(target, channel, Prepare.Job.new(), null, Rect2i(), true)
	add_patch(target, Source.create(Color.RED, 0.2, 0.7), Rect2i(130, 130, 3, 3))
	var counter := preload("res://tests/test_material_sparse.gd").SparsePreview.new()
	counter.shared_cache = false
	target.material_preview = counter
	for channel in baseline:
		counter.pixels = 0
		var image := Prepare.compose_channel(target, channel, Prepare.Job.new(), baseline[channel], Rect2i(130, 130, 3, 3), false, true)
		check(counter.pixels == 9, "compact baseline composites only the changed region: " + str(channel))
		var exact: Image = target.material_preview.composite(target, Rect2i(Vector2i.ZERO, target.size), channel)
		exact.convert(baseline[channel].get_format())
		var expanded := Prepare._expanded_baseline(image, target.size)
		check(expanded.get_data() == exact.get_data(), "compact regional baseline preserves exact " + str(channel))
		if channel not in [&"roughness", &"metallic"]: check(image == baseline[channel], "unchanged constant map retains its compact baseline")

func benchmark_compact_baseline() -> void:
	var target = base_target(Vector2i(2048, 2048))
	var baseline := Prepare.compose_channel(target, &"roughness", Prepare.Job.new(), null, Rect2i(), true)
	var area := Rect2i(1020, 1020, 16, 16)
	add_patch(target, Source.create(Color.RED, 0.2), area)
	var started := Time.get_ticks_usec()
	var full: Image = target.material_preview.composite(target, Rect2i(Vector2i.ZERO, target.size), &"roughness")
	full.convert(Image.FORMAT_R8)
	var full_ms := (Time.get_ticks_usec() - started) / 1000.0
	started = Time.get_ticks_usec()
	var regional := Prepare.compose_channel(target, &"roughness", Prepare.Job.new(), baseline, area, false, true)
	check(full.get_data() == regional.get_data(), "compact baseline benchmark retains exact output")
	print("2K constant baseline refinement: full_ms=", full_ms, " regional_ms=", (Time.get_ticks_usec() - started) / 1000.0)
	started = Time.get_ticks_usec()
	var cold := Prepare.compose_channel(target, &"roughness", Prepare.Job.new())
	var cold_ms := (Time.get_ticks_usec() - started) / 1000.0
	check(cold.get_data() == full.get_data(), "cold baseline benchmark retains exact output")
	print("2K first refinement: full_ms=", full_ms, " seeded_ms=", cold_ms)

func cold_sparse_baseline() -> void:
	var size := Vector2i(529, 521)
	var source = Source.create(Color.RED, 0.25, 0.75, {&"normal": image_filled(Vector2i(3, 5), Color(0.7, 0.3, 0.9)), &"heightmap": image_filled(Vector2i(3, 5), Color(0.345678, 0, 0), Image.FORMAT_RF)}, 0.4)
	for textured in [false, true]:
		var target = base_target(size)
		if textured:
			target.replace_material_source(target.selected_layer_id, Source.create(Color.BLUE, 0.5, 0.3, {&"normal": image_filled(size, Color(0.6, 0.4, 0.9)), &"heightmap": image_filled(size, Color(0.123456, 0, 0), Image.FORMAT_RF)}))
		add_patch(target, source, Rect2i(2, 2, 4, 4), 0.5)
		var distant := add_patch(target, source, Rect2i(522, 515, 3, 3))
		target.find_node(distant).opacity = 0.7
		var expected: Dictionary = target.composite_channels()
		var counter := preload("res://tests/test_material_sparse.gd").SparsePreview.new()
		counter.shared_cache = false
		target.material_preview = counter
		for channel in Source.CHANNELS:
			if channel == &"albedo": continue
			counter.pixels = 0
			var result := Prepare.compose_channel(target, channel, Prepare.Job.new(), null, Rect2i(2, 2, 4, 4), false, true, {Vector2i.ZERO: true})
			check(result.get_data() == expected[channel].get_data(), "cold seed includes distant patches on all layers: " + str(channel))
			check(counter.pixels < size.x * size.y / 2, "cold seed skips untouched pixels: " + str(channel))
		# Incompatible base mapping must retain exact fallback.
		target.nodes.back().material_payload.uv_scale = Vector2(2, 1)
		check(Prepare._sparse_detail_seed(target, &"heightmap", Prepare.Job.new()).is_empty(), "mapped base keeps fallback")
		var fallback := Prepare.compose_channel(target, &"heightmap", Prepare.Job.new())
		var reference: Image = target.material_preview.composite(target, Rect2i(Vector2i.ZERO, size), &"heightmap")
		reference.convert(Image.FORMAT_RF)
		check(fallback.get_data() == reference.get_data(), "mapped base fallback remains exact")
