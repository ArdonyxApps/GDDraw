@tool
extends RefCounted
## Adapter for GDDraw's supported opaque, UV1 StandardMaterial channels.
const SHADER := preload("res://addons/GDDraw/gddraw_material_displacement.gdshader")
const LEGACY_SHADER := preload("res://addons/GDDraw/gddraw_material_displacement_v1.gdshader")
const LEGACY_SHADER_V2 := preload("res://addons/GDDraw/gddraw_material_displacement_v2.gdshader")
const LEGACY_SHADER_V3 := preload("res://addons/GDDraw/gddraw_material_displacement_v3.gdshader")
const LEGACY_SHADER_V4 := preload("res://addons/GDDraw/gddraw_material_displacement_v4.gdshader")
const LEGACY_SHADER_V5 := preload("res://addons/GDDraw/gddraw_material_displacement_v5.gdshader")
const Center := preload("res://addons/GDDraw/gddraw_displacement_center.gd")
const CURRENT_VERSION := 6
const DEFAULT_AMOUNT := 0.08
const ToolLimits := preload("res://addons/GDDraw/gddraw_tool_limits.gd")
const HeightMap := preload("res://addons/GDDraw/gddraw_height_map.gd")
static var _variants := {}
const SETTINGS := "gddraw_displacement"
const DISABLED := "gddraw_displacement_disabled"
const SUSPENDED_SETTINGS := "gddraw_suspended_displacement"
const VERSION := "gddraw_displacement_version"
const SURFACE := "gddraw_displacement_surface"

static func settings(material: Material) -> Dictionary:
	return material.get_meta(SETTINGS, {}).duplicate() if material else {}

static func valid_settings(value: Dictionary) -> bool:
	if value.is_empty(): return true
	if not value.get("preserve_edges", false) is bool: return false
	if not value.get("center_displacement", false) is bool: return false
	var width = value.get("edge_width", 0.03)
	if not width is float or not is_finite(width) or width < 0.001 or width > 0.5: return false
	return value.get("enabled") == true and value.get("amount") is float and is_finite(value.amount) and value.amount >= 0.0 and value.amount <= ToolLimits.MAX_DISPLACEMENT and value.get("midlevel") is float and is_finite(value.midlevel) and value.midlevel >= 0.0 and value.midlevel <= 1.0

static func attach(material: StandardMaterial3D, value: Dictionary) -> void:
	if value.is_empty():
		if material.has_meta(SETTINGS): material.remove_meta(SETTINGS)
	else: material.set_meta(SETTINGS, value.duplicate())

## A portable material: the shader has no resource path, so ResourceSaver embeds
## its code in the .tres. Textures are shared with an authored surface snapshot.
static func output(source: StandardMaterial3D) -> Material:
	var value := settings(source)
	if value.is_empty(): return source
	var result := create(source)
	result.resource_name = source.resource_name
	result.resource_local_to_scene = source.resource_local_to_scene
	result.set_shader_parameter("amount", value.amount)
	result.set_shader_parameter("midlevel", value.midlevel)
	result.set_meta(VERSION, CURRENT_VERSION)
	result.set_meta(SURFACE, source.duplicate())
	return result

## Only our exact generated shader is editable. Metadata alone never grants
## support to an arbitrary or manually modified ShaderMaterial.
static func standard(resource: Resource) -> StandardMaterial3D:
	if resource is StandardMaterial3D: return resource
	if not resource is ShaderMaterial or resource.get_script() or resource.next_pass or resource.get_meta(VERSION, 0) not in [1, 2, 3, 4, 5, CURRENT_VERSION]: return null
	var authored = resource.get_meta(SURFACE, null)
	if not authored is StandardMaterial3D or authored.get_script() or authored.next_pass or not resource.shader: return null
	if resource.shader.code != _shader_variant(authored, resource.get_meta(VERSION)).code: return null
	var result: StandardMaterial3D = authored.duplicate()
	result.resource_name = resource.resource_name
	for channel in ["albedo", "roughness", "metallic", "normal", "ao"]:
		result.set(channel + "_texture", resource.get_shader_parameter(channel + "_map"))
	result.heightmap_texture = resource.get_shader_parameter("height_map")
	if resource.get_meta(VERSION) >= 6:
		result.emission_texture = resource.get_shader_parameter("emission_map")
		for pair in [["emission_enabled", "use_emission"], ["emission", "emission_color"], ["emission_energy_multiplier", "emission_strength"], ["emission_operator", "emission_operator"]]:
			result.set(pair[0], resource.get_shader_parameter(pair[1]))
		if ProjectSettings.get_setting("rendering/lights_and_shadows/use_physical_light_units", false):
			result.emission_energy_multiplier = result.emission_energy_multiplier / authored.emission_intensity if authored.emission_intensity > 0 else 0.0
	HeightMap.set_parallax(result, HeightMap.parallax_enabled(authored))
	for pair in [["albedo_color", "albedo_color"], ["roughness", "roughness_value"], ["metallic", "metallic_value"], ["metallic_specular", "specular_value"], ["normal_enabled", "use_normal"], ["normal_scale", "normal_strength"], ["ao_enabled", "use_ao"], ["ao_light_affect", "ao_light_affect"], ["texture_repeat", "repeat_texture"], ["heightmap_flip_texture", "invert_height"]]:
		var parameter = resource.get_shader_parameter(pair[1])
		if parameter != null: result.set(pair[0], parameter)
	for channel in ["roughness", "metallic", "ao"]:
		var mask = resource.get_shader_parameter(channel + "_channel")
		var found := false
		for selector in range(5):
			if mask == channel_mask(selector):
				result.set(channel + "_texture_channel", selector)
				found = true
		if not found: return null
	var scale = resource.get_shader_parameter("uv_scale")
	var offset = resource.get_shader_parameter("uv_offset")
	if not scale is Vector2 or not offset is Vector2: return null
	result.uv1_scale = Vector3(scale.x, scale.y, 1)
	result.uv1_offset = Vector3(offset.x, offset.y, 0)
	var strength = resource.get_shader_parameter("height_strength")
	if not strength is float or not is_finite(strength) or strength < 0.0 or strength > 1.0: return null
	result.heightmap_scale = strength * HeightMap.SCALE
	var value := {"enabled": true, "amount": resource.get_shader_parameter("amount"), "midlevel": resource.get_shader_parameter("midlevel")}
	if resource.get_meta(VERSION) >= 4:
		var preserve = resource.get_shader_parameter("preserve_edges")
		var width = resource.get_shader_parameter("edge_width")
		if settings(authored).has("preserve_edges") or preserve != false: value["preserve_edges"] = preserve
		if settings(authored).has("edge_width") or width != 0.03: value["edge_width"] = width
	if resource.get_meta(VERSION) >= 5:
		var centered = resource.get_shader_parameter("center_displacement")
		if settings(authored).has("center_displacement") or centered != false: value["center_displacement"] = centered
		var mean = resource.get_shader_parameter("height_mean")
		if not mean is float or not is_finite(mean) or mean < 0.0 or mean > 1.0: return null
	if not valid_settings(value) or not result.heightmap_texture: return null
	attach(result, value)
	return result

static func create(source: StandardMaterial3D) -> ShaderMaterial:
	var result := ShaderMaterial.new()
	update(result, source)
	return result

static func _shader_variant(source: StandardMaterial3D, version: int) -> Shader:
	# Reuse compiled variants when viewport lighting/culling/filtering changes.
	var modes := "diffuse_burley, specular_schlick_ggx"
	if source.cull_mode == BaseMaterial3D.CULL_DISABLED: modes += ", cull_disabled"
	elif source.cull_mode == BaseMaterial3D.CULL_FRONT: modes += ", cull_front"
	if source.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED: modes += ", unshaded"
	if source.disable_fog: modes += ", fog_disabled"
	if source.disable_receive_shadows: modes += ", shadows_disabled"
	var nearest := source.texture_filter == BaseMaterial3D.TEXTURE_FILTER_NEAREST
	var key := modes + str(nearest) + str(version)
	if not _variants.has(key):
		var variant := Shader.new()
		var template: Shader = {1: LEGACY_SHADER, 2: LEGACY_SHADER_V2, 3: LEGACY_SHADER_V3, 4: LEGACY_SHADER_V4, 5: LEGACY_SHADER_V5}.get(version, SHADER)
		variant.code = template.code.replace("render_mode diffuse_burley, specular_schlick_ggx;", "render_mode " + modes + ";")
		if nearest: variant.code = variant.code.replace("filter_linear_mipmap", "filter_nearest")
		_variants[key] = variant
	return _variants[key]

static func update(result: ShaderMaterial, source: StandardMaterial3D) -> void:
	result.shader = _shader_variant(source, CURRENT_VERSION)
	for channel in ["albedo", "roughness", "metallic", "normal", "ao"]:
		result.set_shader_parameter(channel + "_map", source.get(channel + "_texture"))
	result.set_shader_parameter("height_map", source.heightmap_texture)
	result.set_shader_parameter("emission_map", source.emission_texture)
	result.set_shader_parameter("use_emission", source.emission_enabled)
	result.set_shader_parameter("has_emission_map", source.emission_texture != null)
	result.set_shader_parameter("emission_color", source.emission)
	result.set_shader_parameter("emission_strength", preload("res://addons/GDDraw/gddraw_emission_map.gd").energy(source))
	result.set_shader_parameter("emission_operator", source.emission_operator)
	result.set_shader_parameter("albedo_color", source.albedo_color)
	result.set_shader_parameter("roughness_value", source.roughness)
	result.set_shader_parameter("metallic_value", source.metallic)
	result.set_shader_parameter("specular_value", 0.0 if source.specular_mode == BaseMaterial3D.SPECULAR_DISABLED else source.metallic_specular)
	for channel in ["roughness", "metallic", "ao"]:
		result.set_shader_parameter(channel + "_channel", channel_mask(source.get(channel + "_texture_channel")))
	result.set_shader_parameter("use_normal", source.normal_enabled and source.normal_texture != null)
	result.set_shader_parameter("normal_strength", source.normal_scale)
	result.set_shader_parameter("use_ao", source.ao_enabled and source.ao_texture != null)
	result.set_shader_parameter("ao_light_affect", source.ao_light_affect)
	result.set_shader_parameter("uv_scale", Vector2(source.uv1_scale.x, source.uv1_scale.y))
	result.set_shader_parameter("uv_offset", Vector2(source.uv1_offset.x, source.uv1_offset.y))
	result.set_shader_parameter("repeat_texture", source.texture_repeat)
	result.set_shader_parameter("height_strength", clampf(source.heightmap_scale / HeightMap.SCALE, 0.0, 1.0))
	result.set_shader_parameter("invert_height", source.heightmap_flip_texture)
	var value := settings(source)
	result.set_shader_parameter("preserve_edges", value.get("preserve_edges", false))
	result.set_shader_parameter("edge_width", value.get("edge_width", 0.03))
	set_centered(result, source, value.get("center_displacement", false))

static func set_centered(result: ShaderMaterial, source: StandardMaterial3D, enabled: bool) -> void:
	result.set_shader_parameter("center_displacement", enabled)
	result.set_shader_parameter("height_mean", Center.mean_height(source.heightmap_texture) if enabled else 0.5)

static func channel_mask(channel: int) -> Vector4:
	match channel:
		BaseMaterial3D.TEXTURE_CHANNEL_GREEN: return Vector4(0, 1, 0, 0)
		BaseMaterial3D.TEXTURE_CHANNEL_BLUE: return Vector4(0, 0, 1, 0)
		BaseMaterial3D.TEXTURE_CHANNEL_ALPHA: return Vector4(0, 0, 0, 1)
		BaseMaterial3D.TEXTURE_CHANNEL_GRAYSCALE: return Vector4(0.333333, 0.333333, 0.333333, 0)
	return Vector4(1, 0, 0, 0)
