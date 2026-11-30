shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_map : source_color, hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_map : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D metallic_map : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D ao_map : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D height_map : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform float roughness_value = 1.0;
uniform float metallic_value = 0.0;
uniform float specular_value = 0.5;
uniform vec4 roughness_channel = vec4(1.0, 0.0, 0.0, 0.0);
uniform vec4 metallic_channel = vec4(1.0, 0.0, 0.0, 0.0);
uniform vec4 ao_channel = vec4(1.0, 0.0, 0.0, 0.0);
uniform bool use_normal = false;
uniform bool use_ao = false;
uniform float normal_strength = 1.0;
uniform float ao_light_affect = 0.0;
uniform vec2 uv_scale = vec2(1.0);
uniform vec2 uv_offset = vec2(0.0);
uniform bool repeat_texture = true;
uniform float height_strength = 1.0;
uniform bool invert_height = false;
uniform float amount = 0.2;
uniform float midlevel = 1.0;
varying vec3 original_view_position;

vec2 map_uv(vec2 uv, ivec2 dimensions) {
	vec2 mapped = uv * uv_scale + uv_offset;
	vec2 edge = 0.5 / vec2(dimensions);
	return repeat_texture ? mapped : clamp(mapped, edge, vec2(1.0) - edge);
}

vec4 read_map(sampler2D map, vec2 uv) {
	return texture(map, map_uv(uv, textureSize(map, 0)));
}

void vertex() {
	original_view_position = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float height = textureLod(height_map, map_uv(UV, textureSize(height_map, 0)), 0.0).r;
	if (invert_height) { height = 1.0 - height; }
	// Match GDDraw's canonical height: white is zero depth, strength is baked
	// toward white. Raw creation-dialog maps use the same conversion here.
	height = mix(1.0, height, height_strength);
	VERTEX += NORMAL * ((height - midlevel) * amount);
}

void fragment() {
	ALBEDO = read_map(albedo_map, UV).rgb * albedo_color.rgb;
	ROUGHNESS = dot(read_map(roughness_map, UV), roughness_channel) * roughness_value;
	METALLIC = dot(read_map(metallic_map, UV), metallic_channel) * metallic_value;
	SPECULAR = specular_value;
	// Apply the change in face normal to the interpolated authored normal. This
	// preserves smooth shading wherever displacement is flat (including unpainted
	// white height), even on a low-poly imported mesh.
	vec3 geometric_normal = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	vec3 original_normal = normalize(cross(dFdx(original_view_position), dFdy(original_view_position)));
	if (dot(geometric_normal, NORMAL) < 0.0) { geometric_normal = -geometric_normal; }
	if (dot(original_normal, NORMAL) < 0.0) { original_normal = -original_normal; }
	float handedness = dot(cross(NORMAL, TANGENT), BINORMAL) < 0.0 ? -1.0 : 1.0;
	NORMAL = normalize(NORMAL + geometric_normal - original_normal);
	TANGENT = normalize(TANGENT - NORMAL * dot(TANGENT, NORMAL));
	BINORMAL = normalize(cross(NORMAL, TANGENT)) * handedness;
	if (use_normal) {
		NORMAL_MAP = read_map(normal_map, UV).rgb;
		NORMAL_MAP_DEPTH = normal_strength;
	}
	if (use_ao) {
		AO = dot(read_map(ao_map, UV), ao_channel);
		AO_LIGHT_AFFECT = ao_light_affect;
	}
}
