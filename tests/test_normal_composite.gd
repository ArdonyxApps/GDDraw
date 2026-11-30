extends "res://tests/test_material_model.gd"
## Byte parity against the pre-fast-path normalizer, including tiled worker output.

const NormalMap := Source.NormalMap
const Preview := preload("res://addons/GDDraw/gddraw_material_preview.gd")
const Prepare := preload("res://addons/GDDraw/gddraw_material_paint_prepare.gd")


func _run() -> void:
	flat_and_mixed_tiles()
	layered_parity()
	if "--benchmark" in OS.get_cmdline_user_args(): benchmark_normalization()
	print("Normal composite: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)


func flat_and_mixed_tiles() -> void:
	for size in [Vector2i.ONE, Vector2i(7, 3), Vector2i(128, 128), Vector2i(129, 133)]:
		var image := solid(size, NormalMap.FLAT)
		check_parity(image, "opaque flat " + str(size))
		for index in [0, size.x * size.y / 2, size.x * size.y - 1]:
			var mixed: Image = image.duplicate()
			mixed.set_pixel(index % size.x, index / size.x, Color8(200, 80, 180, 255))
			check_parity(mixed, "one non-flat pixel at " + str(index))
	# Cover all alpha values, including invisible RGB and partially covered flat
	# normals. None may be treated as an opaque flat tile.
	var bytes := PackedByteArray()
	for alpha in range(256): bytes.append_array(PackedByteArray([128, 128, 255, alpha]))
	check_parity(Image.create_from_data(16, 16, false, Image.FORMAT_RGBA8, bytes), "flat RGB with every alpha")
	var varied := varied_image()
	check_parity(varied, "every RG pair with varied blue and alpha")
	bytes = varied.get_data()
	for i in range(3, bytes.size(), 4): bytes[i] = 0
	check_parity(Image.create_from_data(256, 256, false, Image.FORMAT_RGBA8, bytes), "transparent varied RGB")
	var almost_flat := solid(Vector2i(128, 128), NormalMap.FLAT)
	for pixel in [Color8(127, 128, 255), Color8(128, 127, 255), Color8(128, 128, 254), Color8(128, 128, 128)]:
		almost_flat.set_pixel(127, 127, pixel)
		check_parity(almost_flat, "near-flat or degenerate final pixel " + str(pixel))


func check_parity(input: Image, label: String) -> void:
	var before := input.get_data()
	var actual: Image = input.duplicate()
	var expected: Image = input.duplicate()
	legacy_normalize(expected)
	NormalMap.normalize_composite(actual)
	check(actual.get_data() == expected.get_data(), "legacy byte parity: " + label)
	check(actual.get_size() == input.get_size() and actual.get_format() == Image.FORMAT_RGBA8, "dimensions and format: " + label)
	check(input.get_data() == before, "shared source untouched: " + label)


func layered_parity() -> void:
	# Cross a 128px tile boundary; leave flat tiles alongside overlapping normals,
	# soft coverage, nested group opacity and an albedo-only layer.
	var size := Vector2i(263, 133)
	var target := PaintTarget.new()
	target.size = size
	var outer: String = target.add_group("Outer")
	var inner: String = target.add_group("Inner", outer)
	target.set_node_opacity(outer, 0.7)
	target.set_node_opacity(inner, 0.6)
	var mask := solid(size, Color.BLACK, Image.FORMAT_R8)
	mask.fill_rect(Rect2i(116, 9, 27, 49), Color(0.43, 0, 0))
	var map := NormalMap.prepare(solid(Vector2i(7, 3), Color(0.8, 0.3, 1)))
	var source = Source.create(Color.WHITE, 1.0, 0.0, {&"normal": map})
	var lower: String = target.add_material_layer(MaterialLayer.create(source, mask), inner)
	mask = solid(size, Color.BLACK, Image.FORMAT_R8)
	mask.fill_rect(Rect2i(124, 25, 36, 60), Color(0.72, 0, 0))
	map = NormalMap.prepare(solid(Vector2i(3, 7), Color(0.3, 0.6, 1)))
	source = Source.create(Color.WHITE, 1.0, 0.0, {&"normal": map})
	target.add_material_layer(MaterialLayer.create(source, mask), inner)
	target.add_paint_layer("Color only", solid(size, Color.RED), outer)
	for erased in [false, true]:
		if erased: target.replace_material_coverage(lower, solid(size, Color.BLACK, Image.FORMAT_R8))
		var expected := legacy_composite(target)
		var reference := MaterialCompositor.composite(target.nodes, size)
		check(reference.ok and reference.normal.get_data() == expected.get_data(), "layered reference matches legacy; erased=" + str(erased))
		var preview := Preview.new()
		preview.shared_cache = false
		for region in [Rect2i(Vector2i.ZERO, size), Rect2i(116, 15, 63, 81), Rect2i(190, 0, 73, 133)]:
			check(preview.composite(target, region, &"normal").get_data() == expected.get_region(region).get_data(), "regional preview matches legacy: " + str(region))
		var snapshot = Prepare.snapshot(target)
		check(Prepare.compose_channel(snapshot, &"normal", Prepare.Job.new()).get_data() == expected.get_data(), "tiled preparation matches legacy")


func legacy_composite(target) -> Image:
	var region := Rect2i(Vector2i.ZERO, target.size)
	# Use the reference blend stages, then the old normalizer. This catches both
	# preview and worker-tile integration without comparing two optimized paths.
	var output := MaterialCompositor._buffers(target.size)
	output.normal.fill(NormalMap.FLAT)
	MaterialCompositor._composite_nodes(output, target.nodes, target.size, region)
	legacy_normalize(output.normal)
	return output.normal


func varied_image() -> Image:
	var bytes := PackedByteArray()
	bytes.resize(65536 * 4)
	for i in range(65536):
		bytes[i * 4] = i & 255
		bytes[i * 4 + 1] = i >> 8
		bytes[i * 4 + 2] = (i * 7) & 255
		bytes[i * 4 + 3] = (i * 3) & 255
	return Image.create_from_data(256, 256, false, Image.FORMAT_RGBA8, bytes)


static func legacy_normalize(image: Image) -> void:
	# Frozen pre-optimization implementation: keep as an exact output oracle.
	var bytes := image.get_data()
	for i in range(0, bytes.size(), 4):
		if bytes[i + 3] == 0 or (bytes[i] == 128 and bytes[i + 1] == 128 and bytes[i + 2] == 255): continue
		var normal := Vector3(bytes[i] / 127.5 - 1, bytes[i + 1] / 127.5 - 1, bytes[i + 2] / 127.5 - 1)
		if normal.length_squared() < 0.0001: normal = Vector3(0, 0, 1)
		else: normal = normal.normalized()
		bytes[i] = roundi((normal.x * 0.5 + 0.5) * 255)
		bytes[i + 1] = roundi((normal.y * 0.5 + 0.5) * 255)
		bytes[i + 2] = roundi((normal.z * 0.5 + 0.5) * 255)
	image.set_data(image.get_width(), image.get_height(), false, Image.FORMAT_RGBA8, bytes)


func benchmark_normalization() -> void:
	var varied := varied_image().get_region(Rect2i(0, 0, 128, 128))
	var first_flat: Image = varied.duplicate()
	first_flat.set_pixel(0, 0, NormalMap.FLAT)
	var cases := {"flat": solid(Vector2i(128, 128), NormalMap.FLAT), "varied": varied, "varied_first_flat": first_flat}
	for label in cases:
		var timings := {"legacy": [], "optimized": []}
		for round_index in range(5):
			var order := ["legacy", "optimized"] if round_index % 2 == 0 else ["optimized", "legacy"]
			for mode in order:
				var started := Time.get_ticks_usec()
				for tile in range(256):
					var image: Image = cases[label].duplicate()
					if mode == "legacy": legacy_normalize(image)
					else: NormalMap.normalize_composite(image)
				timings[mode].append((Time.get_ticks_usec() - started) / 1000.0)
		for mode in timings: timings[mode].sort()
		print("NORMAL_BENCH %s: median of 5 x 256 tiles, legacy=%.3f ms optimized=%.3f ms" % [label, timings.legacy[2], timings.optimized[2]])
