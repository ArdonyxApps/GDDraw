extends "res://tests/test_material_refinement.gd"

class SparsePreview extends "res://addons/GDDraw/gddraw_material_preview.gd":
	var pixels := 0
	func composite(target, area: Rect2i, channel: StringName = &"albedo", live_id := "", workspace: Image = null) -> Image:
		pixels += area.get_area()
		return super.composite(target, area, channel, live_id, workspace)

func _run() -> void:
	coverage_snapshot_isolation()
	sparse_coverage()
	sparse_channels()
	await publication_reuses_textures()
	if "--benchmark" in OS.get_cmdline_user_args(): benchmark_sparse_commit()
	print("Sparse material updates: %d assertions, %d failures" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)

func coverage_snapshot_isolation() -> void:
	for read_only in [false, true]:
		var mask := Image.create_empty(1024, 1024, false, Image.FORMAT_R8)
		mask.set_pixel(800, 100, Color.WHITE)
		mask.set_pixel(10, 800, Color.WHITE)
		var payload = Prepare.Payload.create(Source.create(), mask)
		var hashes: PackedStringArray = payload._coverage_tiles.duplicate()
		var kinds: PackedByteArray = payload._coverage_tile_kinds.duplicate()
		var fingerprint: String = payload.get_fingerprint()
		var workspace: PackedByteArray = payload.create_workspace().get_data()
		var copy = payload.copy(read_only)
		# The crossing preview resizes a private snapshot to 512, including its
		# coverage index. The next full-size visit must still find every old tile.
		var resized: Image = copy.get_coverage_copy()
		resized.resize(512, 512, Image.INTERPOLATE_BILINEAR)
		check(copy.replace_coverage(resized), "snapshot can resize its private coverage")
		check(payload._coverage.get_data() == mask.get_data(), "preview resize preserves authoritative mask")
		check(payload._coverage_tiles == hashes and payload._coverage_tile_kinds == kinds, "snapshot owns its coverage index")
		check(payload.get_fingerprint() == fingerprint, "preview resize preserves original fingerprint")
		check(payload.create_workspace().get_data() == workspace, "preview resize preserves every tile on revisit")
		var empty := Image.create_empty(256, 256, false, Image.FORMAT_R8)
		var edited = payload.with_coverage_patch(empty, Vector2i(768, 0))
		check(edited != null and edited._coverage.get_pixel(800, 100).r == 0, "edited copy owns erased pixels")
		check(payload._coverage_tiles == hashes and payload._coverage_tile_kinds == kinds, "coverage edits preserve earlier snapshot index")
		check(payload.create_workspace().get_data() == workspace, "coverage edits preserve earlier snapshot workspace")

func sparse_coverage() -> void:
	var target = base_target(Vector2i(263, 263))
	target.replace_material_source(target.selected_layer_id, Source.create(Color.RED, 0.2))
	var old_payload = target.get_selected_layer().material_payload
	var old_image: Image = target.get_selected_layer().image
	var full = Prepare.snapshot(target)
	var workspace: Image = old_payload.create_workspace()
	workspace.set_pixel(1, 1, Color.TRANSPARENT)
	workspace.set_pixel(261, 261, Color.TRANSPARENT)
	var bounds := Rect2i(1, 1, 261, 261)
	var tiles := {Vector2i.ZERO: true, Vector2i(2, 2): true}
	check(target.paint_material_coverage(target.selected_layer_id, workspace, bounds, tiles), "commit distant changed tiles")
	check(full.paint_material_coverage(full.selected_layer_id, workspace, bounds), "reference bounding-region commit")
	check(target.get_selected_layer().material_payload.get_fingerprint() == full.get_selected_layer().material_payload.get_fingerprint(), "sparse coverage hashes match complete commit")
	check(target.get_selected_layer().image.get_data() == full.get_selected_layer().image.get_data(), "sparse albedo matches complete commit")
	check(old_payload._coverage.get_pixel(1, 1).r == 1.0 and old_image.get_pixel(1, 1).a == 1.0, "commit preserves history-owned mask and image")
	check(not target.paint_material_coverage(target.selected_layer_id, workspace, bounds, tiles), "revisited unchanged tiles do not create a new revision")
	workspace.set_pixel(261, 261, Color.WHITE)
	check(target.paint_material_coverage(target.selected_layer_id, workspace, bounds, tiles), "repeated object visit commits new pixels")
	check(target.get_selected_layer().material_payload._coverage.get_pixel(1, 1).r == 0.0, "later visit retains previous tile changes")

func sparse_channels() -> void:
	var target = base_target(Vector2i(263, 263))
	var baseline := detail_baseline(target)
	var detail := image_filled(Vector2i(3, 5), Color(0.7, 0.3, 1))
	var height := image_filled(Vector2i(3, 5), Color(0.345678, 0, 0), Image.FORMAT_RF)
	var source = Source.create(Color.BLUE, 0.2, 0.7, {&"normal": Source.NormalMap.prepare(detail), &"heightmap": height}, 0.4)
	add_patch(target, source, Rect2i(0, 0, 2, 2))
	add_patch(target, source, Rect2i(261, 261, 2, 2))
	var expected: Dictionary = target.composite_channels()
	var counter := SparsePreview.new()
	counter.shared_cache = false
	target.material_preview = counter
	var tiles := {Vector2i.ZERO: true, Vector2i(2, 2): true}
	for channel in Source.CHANNELS:
		if channel == &"albedo": continue
		counter.pixels = 0
		var image := Prepare.compose_channel(target, channel, Prepare.Job.new(), baseline[channel], Rect2i(Vector2i.ZERO, target.size), false, true, tiles)
		check(image.get_data() == expected[channel].get_data(), "sparse refinement equals exact " + str(channel))
		check(counter.pixels == 128 * 128 + 7 * 7, "only touched tiles composite " + str(channel))
		var rebuilt := Prepare.compose_channel(target, channel, Prepare.Job.new(), null, Rect2i(0, 0, 1, 1), false, true, tiles)
		check(rebuilt.get_data() == expected[channel].get_data(), "missing baseline requires full rebuild " + str(channel))
	var cancelled := Prepare.Job.new()
	cancelled.cancel()
	check(Prepare.compose_channel(target, &"normal", cancelled, baseline.normal, Rect2i(Vector2i.ZERO, target.size), false, true, tiles) == null, "sparse bake remains cancellable")

func benchmark_sparse_commit() -> void:
	var target = base_target(Vector2i(2048, 2048))
	var workspace: Image = target.get_selected_layer().material_payload.create_workspace()
	workspace.set_pixel(1, 1, Color.TRANSPARENT)
	workspace.set_pixel(2046, 2046, Color.TRANSPARENT)
	var full = Prepare.snapshot(target)
	var bounds := Rect2i(1, 1, 2046, 2046)
	var started := Time.get_ticks_usec()
	full.paint_material_coverage(full.selected_layer_id, workspace, bounds)
	var rectangle_ms := (Time.get_ticks_usec() - started) / 1000.0
	started = Time.get_ticks_usec()
	target.paint_material_coverage(target.selected_layer_id, workspace, bounds, {Vector2i.ZERO: true, Vector2i(15, 15): true})
	var sparse_ms := (Time.get_ticks_usec() - started) / 1000.0
	check(target.get_selected_layer().image.get_data() == full.get_selected_layer().image.get_data(), "2K sparse benchmark preserves exact output")
	print("2K two-island coverage commit: bounding_ms=", rectangle_ms, " sparse_ms=", sparse_ms)
