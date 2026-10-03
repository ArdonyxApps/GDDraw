@tool
extends RefCounted
## Canonical white-high height. White is zero depth; scale is baked toward white
## so differently sized relief can share one material and one coverage mask.
const SCALE := 16.0
const DEFAULT_SCALE := 5.0

static func prepare(input: Image, scale: float, inverted: bool) -> Image:
	var image: Image = input.duplicate()
	image.convert(Image.FORMAT_R8)
	if scale == SCALE and not inverted: return image
	var table := PackedByteArray()
	table.resize(256)
	for i in range(256):
		var height := (255 - i if inverted else i) / 255.0
		table[i] = roundi((1.0 - (1.0 - height) * scale / SCALE) * 255.0)
	var bytes := image.get_data()
	for i in range(bytes.size()): bytes[i] = table[bytes[i]]
	image.set_data(image.get_width(), image.get_height(), false, Image.FORMAT_R8, bytes)
	return image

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
