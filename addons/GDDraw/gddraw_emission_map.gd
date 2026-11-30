@tool
extends RefCounted
## Canonical emission is opaque linear RGB radiance, including values above 1.
const MAX_VALUE := 65504.0 # Portable half-float EXR range.
const MAX_STRENGTH := 64.0
const PHYSICAL_UNITS := "rendering/lights_and_shadows/use_physical_light_units"
const REFERENCE_INTENSITY := 1000.0

static func energy(material: StandardMaterial3D) -> float:
	return material.emission_energy_multiplier * (material.emission_intensity if ProjectSettings.get_setting(PHYSICAL_UNITS, false) else 1.0)

static func normalized_strength(material: StandardMaterial3D) -> float:
	return energy(material) / (REFERENCE_INTENSITY if ProjectSettings.get_setting(PHYSICAL_UNITS, false) else 1.0)

static func has_values(nodes: Array) -> bool:
	for node in nodes:
		if not node.visible or node.opacity <= 0: continue
		if node.has_method("is_group") and node.is_group():
			if has_values(node.children): return true
			continue
		var payload = node if node.has_method("get_source") else (node.material_payload if node.is_material_layer() else null)
		if payload:
			payload._ensure_coverage_tiles()
			if payload._coverage_uniform == 0: continue
			var source = payload.get_source()
			if source.has_image(&"emission") or source.get_value(&"emission") != Color.BLACK: return true
	return false

static func valid_color(color: Color) -> bool:
	for channel in 3:
		if not is_finite(color[channel]) or color[channel] < 0 or color[channel] > MAX_VALUE: return false
	return color.a == 1.0

static func valid(image: Image) -> bool:
	if not image or image.is_empty() or image.get_format() != Image.FORMAT_RGBAF: return false
	var pixels := image.get_data().to_float32_array()
	for index in range(0, pixels.size(), 4):
		for channel in 3:
			if not is_finite(pixels[index + channel]) or pixels[index + channel] < 0 or pixels[index + channel] > MAX_VALUE: return false
		if pixels[index + 3] != 1.0: return false
	return true

static func prepare(input: Image, color: Color, strength: float, operator: int, job = null) -> Image:
	color.a = 1.0 # Godot's emission uniform uses RGB only.
	if not valid_color(color) or not is_finite(strength) or strength < 0 or strength > MAX_STRENGTH or operator not in [BaseMaterial3D.EMISSION_OP_ADD, BaseMaterial3D.EMISSION_OP_MULTIPLY]: return null
	var linear := color.srgb_to_linear()
	if not input:
		var image := Image.create_empty(1, 1, false, Image.FORMAT_RGBAF)
		linear = linear * strength if operator == BaseMaterial3D.EMISSION_OP_ADD else Color.BLACK
		linear.a = 1
		if not valid_color(linear): return null
		image.fill(linear)
		return image
	var image := input.duplicate() as Image
	image.clear_mipmaps()
	var hdr := image.get_format() in [Image.FORMAT_RGBF, Image.FORMAT_RGBAF, Image.FORMAT_RGBH, Image.FORMAT_RGBAH]
	if not hdr and image.get_format() not in [Image.FORMAT_R8, Image.FORMAT_RG8, Image.FORMAT_RGB8, Image.FORMAT_RGBA8, Image.FORMAT_L8, Image.FORMAT_LA8]: return null
	image.convert(Image.FORMAT_RGBAF)
	var pixels := image.get_data().to_float32_array()
	for index in range(0, pixels.size(), 4):
		if index % 65536 == 0 and job and job.cancelled(): return null
		var value := Color(pixels[index], pixels[index + 1], pixels[index + 2], 1)
		if not valid_color(value): return null
		if not hdr: value = value.srgb_to_linear()
		value = (value + linear if operator == BaseMaterial3D.EMISSION_OP_ADD else value * linear) * strength
		value.a = 1
		if not valid_color(value): return null
		for channel in 4: pixels[index + channel] = value[channel]
	image.set_data(image.get_width(), image.get_height(), false, Image.FORMAT_RGBAF, pixels.to_byte_array())
	return image

static func configure(material: StandardMaterial3D, texture: Texture2D, color := Color.BLACK) -> void:
	material.emission_texture = texture
	# Keep constant brightness in the energy parameter, preserving a useful
	# color/strength pair when reopening a material instead of an HDR color alone.
	var strength := minf(MAX_STRENGTH, maxf(color.r, maxf(color.g, color.b))) if not texture else 1.0
	if strength <= 0: strength = 1.0
	var tint := color / strength
	tint.a = 1.0
	material.emission = Color.WHITE if texture else tint.linear_to_srgb()
	material.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY if texture else BaseMaterial3D.EMISSION_OP_ADD
	if ProjectSettings.get_setting(PHYSICAL_UNITS, false): material.emission_intensity = REFERENCE_INTENSITY
	material.emission_energy_multiplier = strength
	material.emission_on_uv2 = false
	material.emission_enabled = texture != null or color.r > 0 or color.g > 0 or color.b > 0
