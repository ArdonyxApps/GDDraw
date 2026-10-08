@tool
extends RefCounted
## Canonical white-high height. White is zero depth; scale is baked toward white
## so differently sized relief can share one material and one coverage mask.
const SCALE := 16.0
const DEFAULT_SCALE := 5.0

static func prepare(input: Image, scale: float, inverted: bool) -> Image:
	var image: Image = input.duplicate()
	image.convert(Image.FORMAT_RF)
	if scale == SCALE and not inverted: return image
	var values := image.get_data().to_float32_array()
	for i in range(values.size()):
		var height := 1.0 - values[i] if inverted else values[i]
		values[i] = 1.0 - (1.0 - height) * scale / SCALE
	image.set_data(image.get_width(), image.get_height(), false, Image.FORMAT_RF, values.to_byte_array())
	return image

static func valid(image: Image) -> bool:
	if image.get_format() == Image.FORMAT_R8: return true
	if image.get_format() != Image.FORMAT_RF: return false
	for value in image.get_data().to_float32_array():
		if not is_finite(value) or value < 0.0 or value > 1.0: return false
	return true

static func extension(channel: StringName) -> String:
	return ".exr" if channel == &"heightmap" else ".png"

static func save(image: Image, path: String) -> Error:
	return image.save_exr(path, true) if path.get_extension() == "exr" else image.save_png(path)

static func apply_coverage(image: Image, mask: PackedByteArray, rgba_mask := false) -> void:
	var values := image.get_data().to_float32_array()
	for i in range(image.get_width() * image.get_height()):
		values[i * 4 + 3] = mask[i * 4 + 3 if rgba_mask else i] / 255.0
	image.set_data(image.get_width(), image.get_height(), false, Image.FORMAT_RGBAF, values.to_byte_array())

static func configure(material: StandardMaterial3D, texture: Texture2D) -> void:
	material.heightmap_texture = texture
	material.heightmap_enabled = texture != null
	material.heightmap_scale = SCALE
	material.heightmap_flip_texture = false
	material.heightmap_flip_tangent = false
	material.heightmap_flip_binormal = false
	material.heightmap_deep_parallax = true
	material.heightmap_min_layers = 16
	material.heightmap_max_layers = 32
