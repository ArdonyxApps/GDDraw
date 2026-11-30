@tool
extends RefCounted
## Canonical white-high height. White is zero depth; scale is baked toward white
## so differently sized relief can share one material and one coverage mask.
const SCALE := 16.0
const DEFAULT_SCALE := 5.0
const PARALLAX := &"gddraw_parallax_enabled"
const EDIT_META := &"gddraw_height_edit"
const INPUT_FILE := "height_input.exr"

static func has_height(material: StandardMaterial3D) -> bool:
	return material != null and material.heightmap_texture != null and (material.heightmap_enabled or material.has_meta(PARALLAX))

static func parallax_enabled(material: StandardMaterial3D) -> bool:
	return material.get_meta(PARALLAX, material.heightmap_enabled) == true

static func set_parallax(material: StandardMaterial3D, enabled: bool) -> void:
	material.set_meta(PARALLAX, enabled)
	material.heightmap_enabled = enabled and material.heightmap_texture != null

static func attach_recipe(material: StandardMaterial3D, recipe: Dictionary) -> void:
	if recipe.is_empty() or not recipe.get("image") is Image: return
	var stored := recipe.duplicate()
	stored.erase("image")
	stored["texture"] = ImageTexture.create_from_image(recipe.image)
	material.set_meta(EDIT_META, stored)

static func recipe(material: StandardMaterial3D) -> Dictionary:
	var stored = material.get_meta(EDIT_META, {})
	if not stored is Dictionary or not stored.get("texture") is Texture2D: return {}
	var depth = stored.get("depth", -1.0)
	if not (depth is float or depth is int) or not is_finite(depth) or depth < 0 or depth > SCALE: return {}
	return stored

static func bind_path(material: StandardMaterial3D, directory: String) -> void:
	var stored := recipe(material)
	if not stored.is_empty(): stored.texture.take_over_path(directory.path_join(INPUT_FILE))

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
	return ".exr" if channel in [&"heightmap", &"emission"] else ".png"

static func save(image: Image, path: String) -> Error:
	return image.save_exr(path, image.get_format() == Image.FORMAT_RF) if path.get_extension() == "exr" else image.save_png(path)

static func apply_coverage(image: Image, mask: PackedByteArray, rgba_mask := false) -> void:
	var values := image.get_data().to_float32_array()
	for i in range(image.get_width() * image.get_height()):
		values[i * 4 + 3] = mask[i * 4 + 3 if rgba_mask else i] / 255.0
	image.set_data(image.get_width(), image.get_height(), false, Image.FORMAT_RGBAF, values.to_byte_array())

static func configure(material: StandardMaterial3D, texture: Texture2D, parallax := true) -> void:
	material.heightmap_texture = texture
	set_parallax(material, parallax)
	material.heightmap_scale = SCALE
	material.heightmap_flip_texture = false
	material.heightmap_flip_tangent = false
	material.heightmap_flip_binormal = false
	material.heightmap_deep_parallax = true
	material.heightmap_min_layers = 16
	material.heightmap_max_layers = 32
