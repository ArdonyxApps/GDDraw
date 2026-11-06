@tool
extends RefCounted
## Runtime materials use ordinary roughness maps. Editing metadata retains
## the input map so inversion stays reversible after saving or copying.
const DRAFT_INVERT := &"gddraw_roughness_draft_invert"
const EDIT_META := &"gddraw_roughness_edit"
const INPUT_FILE := "roughness_input.png"

static func inverted(input: Image, job = null) -> Image:
	var image: Image = input.duplicate()
	if image.is_compressed() and image.decompress() != OK: return null
	image.clear_mipmaps()
	image.convert(Image.FORMAT_RGBA8)
	var bytes := image.get_data()
	for i in bytes.size():
		if i % 65536 == 0 and job and job.cancelled(): return null
		bytes[i] = 255 - bytes[i]
	return Image.create_from_data(image.get_width(), image.get_height(), false, Image.FORMAT_RGBA8, bytes)

static func attach(material: StandardMaterial3D, recipe: Dictionary) -> void:
	if recipe.is_empty() or not recipe.get("image") is Image: return
	var stored := recipe.duplicate()
	stored.erase("image")
	stored["texture"] = ImageTexture.create_from_image(recipe.image)
	material.set_meta(EDIT_META, stored)

static func recipe(material: StandardMaterial3D) -> Dictionary:
	var stored = material.get_meta(EDIT_META, {})
	if not stored is Dictionary or not stored.get("texture") is Texture2D: return {}
	if stored.get("channel", -1) not in range(5): return {}
	var value = stored.get("value", -1.0)
	if not (value is float or value is int) or not is_finite(value) or value < 0 or value > 1: return {}
	return stored

static func bind_path(material: StandardMaterial3D, directory: String) -> void:
	var stored := recipe(material)
	if not stored.is_empty(): stored.texture.take_over_path(directory.path_join(INPUT_FILE))
