extends SceneTree

const Source := preload("res://addons/GDDraw/gddraw_material_source.gd")
const MaterialLayer := preload("res://addons/GDDraw/gddraw_material_layer.gd")
const MaterialCompositor := preload("res://addons/GDDraw/gddraw_material_compositor.gd")
const LayerNode := preload("res://addons/GDDraw/gddraw_layer_node.gd")
const PaintTarget := preload("res://addons/GDDraw/gddraw_paint_target.gd")

var assertions := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, message: String) -> void:
	assertions += 1
	if not condition:
		failures += 1
		push_error(message)


func close(actual: float, expected: float) -> bool:
	return absf(actual - expected) <= 2.0 / 255.0


func solid(size: Vector2i, color: Color, format := Image.FORMAT_RGBA8) -> Image:
	var image := Image.create_empty(size.x, size.y, false, format)
	image.fill(color)
	return image


func material(size := Vector2i(4, 3), amount := 1.0):
	return MaterialLayer.create(Source.create(Color.RED, 0.2, 0.8), solid(size, Color(amount, 0, 0), Image.FORMAT_R8))


func _run() -> void:
	coverage_and_defaults()
	mixed_groups()
	snapshots_and_ownership()
	sampling_and_regions()
	legacy_equivalence()
	validation()
	if "--benchmark" in OS.get_cmdline_user_args():
		benchmark()
	print("Material model: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)


func coverage_and_defaults() -> void:
	var size := Vector2i(4, 3)
	var empty := MaterialCompositor.composite([], size)
	check(empty.ok and empty.albedo.get_pixel(0, 0) == Color.TRANSPARENT, "empty albedo is transparent")
	check(empty.roughness.get_format() == Image.FORMAT_R8 and empty.metallic.get_format() == Image.FORMAT_R8, "scalar outputs are linear R8 data")
	check(empty.roughness.get_pixel(0, 0).r == 1 and empty.metallic.get_pixel(0, 0).r == 0, "neutral defaults")
	var layer = material(size, 0.5)
	layer.opacity = 0.5
	var result := MaterialCompositor.composite([layer], size)
	var weight: float = result.albedo.get_pixel(0, 0).a
	check(close(weight, 0.25), "mask and layer opacity multiply")
	check(close(result.roughness.get_pixel(0, 0).r, 1.0 - 0.8 * weight), "roughness interpolates over fallback")
	check(close(result.metallic.get_pixel(0, 0).r, 0.8 * weight), "metallic uses same coverage")
	layer.locked = true
	check(MaterialCompositor.composite([layer], size).albedo.get_data() == result.albedo.get_data(), "locking never changes appearance")
	layer.locked = false
	layer.visible = false
	check(MaterialCompositor.composite([layer], size).roughness.get_data() == empty.roughness.get_data(), "hidden material contributes nothing")
	layer.visible = true
	layer.opacity = 1.0
	var under = MaterialLayer.create(Source.create(Color.BLUE, 0.6, 0.3), solid(size, Color.WHITE, Image.FORMAT_R8))
	layer.replace_coverage(solid(size, Color.BLACK, Image.FORMAT_R8))
	result = MaterialCompositor.composite([layer, under], size)
	check(result.albedo.get_pixel(0, 0) == Color.BLUE and close(result.roughness.get_pixel(0, 0).r, 0.6), "erased mask reveals underlying material")
	result = MaterialCompositor.composite([], size, {"roughness": 0.4, "metallic": 0.7})
	check(close(result.roughness.get_pixel(0, 0).r, 0.4) and close(result.metallic.get_pixel(0, 0).r, 0.7), "explicit target defaults")


func mixed_groups() -> void:
	var size := Vector2i(4, 3)
	var lower = material(size)
	var group := LayerNode.new()
	group.kind = LayerNode.Kind.GROUP
	group.opacity = 0.5
	var upper = MaterialLayer.create(Source.create(Color.BLUE, 0.0, 1.0), solid(size, Color.WHITE, Image.FORMAT_R8))
	group.children = [upper, lower]
	var result := MaterialCompositor.composite([group], size)
	check(close(result.albedo.get_pixel(0, 0).a, 0.5), "group opacity is applied once after children composite")
	check(close(result.roughness.get_pixel(0, 0).r, 0.5) and close(result.metallic.get_pixel(0, 0).r, 0.5), "group scalar coverage is applied once")
	var outer := LayerNode.new()
	outer.kind = LayerNode.Kind.GROUP
	outer.opacity = 0.5
	outer.children = [group]
	result = MaterialCompositor.composite([outer], size)
	check(close(result.roughness.get_pixel(0, 0).r, 0.75) and close(result.metallic.get_pixel(0, 0).r, 0.25), "nested group weights")
	for kind in [LayerNode.Kind.PAINT, LayerNode.Kind.GRADIENT, LayerNode.Kind.TEXT]:
		var paint := LayerNode.new()
		paint.kind = kind
		paint.image = solid(size, Color.GREEN)
		group.children = [paint]
		result = MaterialCompositor.composite([group, lower], size)
		check(close(result.roughness.get_pixel(0, 0).r, 0.2) and close(result.metallic.get_pixel(0, 0).r, 0.8), "color-only group leaves scalar channels unchanged: %d" % kind)
		check(result.albedo.get_pixel(0, 0).g > 0.4, "color-only layer still composites albedo")
	group.visible = false
	check(MaterialCompositor.composite([group, lower], size).albedo.get_pixel(0, 0) == Color.RED, "hidden group hides descendants")


func snapshots_and_ownership() -> void:
	var size := Vector2i(4, 3)
	var image := solid(size, Color.BLUE)
	var source = Source.create(Color.WHITE, 1, 0, {"albedo": image})
	image.fill(Color.RED)
	check(source.sample(&"albedo", Vector2.ZERO, false) == Color.BLUE, "material snapshots own input textures")
	var returned: Image = source.get_image_copy(&"albedo")
	returned.fill(Color.GREEN)
	check(source.sample(&"albedo", Vector2.ZERO, false) == Color.BLUE, "source access cannot mutate stored texture")
	var mask := solid(size, Color.WHITE, Image.FORMAT_R8)
	var layer = MaterialLayer.create(source, mask)
	mask.fill(Color.BLACK)
	check(layer.get_coverage_copy().get_pixel(0, 0).r == 1, "layer owns mask")
	var state: Dictionary = layer.capture_state()
	var replacement = Source.create(Color.GREEN, 0.1, 0.9)
	check(layer.replace_source(replacement), "explicit replacement accepted")
	check(layer.get_coverage_copy().get_data() == state.coverage.get_data(), "replacement preserves coverage")
	check(layer.replace_coverage(mask), "coverage replacement accepted")
	var restored = MaterialLayer.from_state(state)
	check(restored.get_source() == source and restored.get_coverage_copy().get_pixel(0, 0).r == 1, "snapshot restores source identity and coverage")
	state.coverage.fill(Color.BLACK)
	check(restored.get_coverage_copy().get_pixel(0, 0).r == 1, "restoration owns mask independently of history")
	check(not layer.replace_source(replacement) and not layer.replace_coverage(mask), "no-op replacements return false")
	layer.locked = true
	check(not layer.replace_source(source) and not layer.replace_coverage(restored.get_coverage_copy()), "locked model rejects material and mask edits")


func sampling_and_regions() -> void:
	var size := Vector2i(8, 6)
	var albedo := solid(Vector2i(2, 1), Color.RED)
	albedo.set_pixel(1, 0, Color.BLUE)
	var roughness := solid(Vector2i(1, 2), Color.BLACK, Image.FORMAT_R8)
	roughness.set_pixel(0, 1, Color.WHITE)
	var source = Source.create(Color.WHITE, 1, 0.7, {"albedo": albedo, "roughness": roughness})
	var layer = MaterialLayer.create(source, solid(Vector2i(9, 7), Color.WHITE, Image.FORMAT_R8))
	layer.origin = Vector2i(-1, -1)
	layer.uv_scale = Vector2(2, 1)
	layer.uv_offset = Vector2(-0.25, 0)
	var full := MaterialCompositor.composite([layer], size)
	check(full.albedo.get_pixel(0, 0) == Color.BLUE and full.albedo.get_pixel(1, 0) == Color.RED, "normalized repeat handles negative offsets and tiling")
	check(full.roughness.get_pixel(0, 0).r == 0 and full.roughness.get_pixel(0, 5).r == 1, "different map sizes sample the same destination UV")
	for region in [Rect2i(0, 0, 3, 2), Rect2i(2, 1, 4, 4), Rect2i(7, 5, 1, 1)]:
		var tile := MaterialCompositor.composite_region([layer], size, region)
		for channel in Source.CHANNELS:
			check(tile[channel].get_data() == full[channel].get_region(region).get_data(), "region equals full crop: %s %s" % [channel, region])
	layer.repeat_texture = false
	check(MaterialCompositor.composite([layer], size).albedo.get_pixel(0, 0) == Color.RED, "clamp differs from repeat outside zero-one")
	layer.origin = Vector2i(7, 5)
	full = MaterialCompositor.composite([layer], size)
	check(full.albedo.get_pixel(6, 5).a == 0 and full.albedo.get_pixel(7, 5).a == 1, "offset coverage clips at document boundary")


func legacy_equivalence() -> void:
	var size := Vector2i(11, 7)
	var base := solid(size, Color(0.2, 0.4, 0.8, 0.65))
	var target := PaintTarget.new()
	target.initialize(size, base)
	var group_id: String = target.add_group("Mixed legacy")
	var group = target.find_node(group_id)
	group.opacity = 0.37
	for i in range(3):
		var id: String = target.add_paint_layer("Legacy", solid(Vector2i(7, 5), Color(0.8, 0.3, 0.2, 0.6)), group_id, 0, Vector2i(i - 1, i))
		var node = target.find_node(id)
		node.kind = [LayerNode.Kind.PAINT, LayerNode.Kind.GRADIENT, LayerNode.Kind.TEXT][i]
		node.opacity = [1.0, 0.41, 0.0][i]
	var result := MaterialCompositor.composite(target.nodes, size)
	check(result.ok and result.albedo.get_data() == target.composite().get_data(), "legacy RGBA output is byte-identical including partial group/layer opacity and origins")
	check(result.roughness.get_pixel(4, 3).r == 1 and result.metallic.get_pixel(4, 3).r == 0, "legacy pixels never become scalar values")
	var region := Rect2i(3, 2, 5, 3)
	result = MaterialCompositor.composite_region(target.nodes, size, region)
	check(result.albedo.get_data() == target.composite().get_region(region).get_data(), "legacy region is byte-identical")
	check(base.get_pixel(0, 0) == target.nodes.back().image.get_pixel(0, 0), "composition preserves source artwork")


func validation() -> void:
	check(Source.create(Color.WHITE, -0.1, 0) == null, "reject out-of-range scalar")
	check(Source.create(Color.WHITE, NAN, 0) == null, "reject nonfinite scalar")
	check(Source.create(Color(1, 1, 1, 0.5)) == null, "opaque material contract")
	check(Source.create(Color.WHITE, 1, 0, {"normal": solid(Vector2i.ONE, Color.WHITE)}) == null, "reject unsupported channel")
	check(Source.create(Color.WHITE, 1, 0, {"roughness": solid(Vector2i.ONE, Color.WHITE)}) == null, "reject undecoded scalar map")
	check(MaterialLayer.create(Source.create(), solid(Vector2i.ONE, Color.WHITE)) == null, "mask must be R8")
	check(MaterialLayer.create(Source.new(), solid(Vector2i.ONE, Color.WHITE, Image.FORMAT_R8)) == null, "uninitialized source is rejected")
	check(not MaterialCompositor.composite([MaterialLayer.new()], Vector2i.ONE).ok, "uninitialized layer is rejected")
	check(not MaterialCompositor.composite([], Vector2i.ZERO).ok, "reject empty target")
	check(not MaterialCompositor.composite_region([], Vector2i(4, 3), Rect2i(-1, 0, 2, 2)).ok, "reject out-of-bounds region")
	check(not MaterialCompositor.composite([], Vector2i.ONE, {"roughness": INF}).ok, "reject nonfinite default")
	check(not MaterialCompositor.composite([null], Vector2i.ONE).ok, "reject invalid tree")
	var layer = material()
	layer.opacity = NAN
	check(not MaterialCompositor.composite([layer], Vector2i(4, 3)).ok, "reject invalid opacity without touching inputs")
	var group := LayerNode.new()
	group.kind = LayerNode.Kind.GROUP
	group.children = [group]
	check(not MaterialCompositor.composite([group], Vector2i.ONE).ok, "reject cyclic group tree with depth bound")
	group.children.clear()


func benchmark() -> void:
	for side in [2048, 4096]:
		benchmark_case(side, false)
		benchmark_case(side, true)


func benchmark_case(side: int, textured: bool) -> void:
	var size := Vector2i(side, side)
	var base := LayerNode.new()
	base.image = solid(size, Color(0.2, 0.3, 0.4))
	var layer = material(size, 0.5)
	if textured:
		var maps := {
			"albedo": solid(Vector2i(64, 32), Color(0.6, 0.2, 0.1)),
			"roughness": solid(Vector2i(32, 64), Color(0.4, 0, 0), Image.FORMAT_R8),
			"metallic": solid(Vector2i(16, 16), Color(0.8, 0, 0), Image.FORMAT_R8),
		}
		layer.replace_source(Source.create(Color.WHITE, 1, 0, maps))
	var nodes := [layer, base]
	var before_memory := OS.get_static_memory_usage()
	var started := Time.get_ticks_usec()
	var result := MaterialCompositor.composite(nodes, size)
	var full_ms := (Time.get_ticks_usec() - started) / 1000.0
	var result_bytes: int = result.albedo.get_data_size() + result.roughness.get_data_size() + result.metallic.get_data_size()
	var memory_delta := OS.get_static_memory_usage() - before_memory
	var region := Rect2i(side / 2, side / 2, 64, 64)
	var timings: Array[float] = []
	for iteration in range(12):
		started = Time.get_ticks_usec()
		var tile := MaterialCompositor.composite_region(nodes, size, region)
		timings.append((Time.get_ticks_usec() - started) / 1000.0)
		for channel in Source.CHANNELS:
			check(tile[channel].get_data() == result[channel].get_region(region).get_data(), "benchmark tile parity: %s" % channel)
	timings.sort()
	print("Material benchmark %dx%d %s: full=%.2f ms; tile64 median=%.2f ms max=%.2f ms; outputs=%.1f MiB; retained delta=%.1f MiB" % [side, side, "textured" if textured else "constant", full_ms, timings[6], timings.back(), result_bytes / 1048576.0, memory_delta / 1048576.0])
