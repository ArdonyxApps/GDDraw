shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_map : source_color, hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_map : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D metallic_map : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D ao_map : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D height_map : hint_default_white, filter_linear, repeat_enable;
uniform sampler2D emission_map : source_color, hint_default_black, filter_linear_mipmap, repeat_enable;
uniform vec4 emission_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float emission_strength = 1.0;
uniform int emission_operator = 1;
uniform bool use_emission = false;
uniform bool has_emission_map = false;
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
uniform bool preserve_edges = false;
uniform float edge_width = 0.03;
uniform bool center_displacement = false;
uniform float height_mean = 0.5;
varying float edge_weight;
varying vec3 original_view_position;
varying vec3 displacement_direction;

vec2 map_uv(vec2 uv, ivec2 dimensions) {
	vec2 mapped = uv * uv_scale + uv_offset;
	vec2 edge = 0.5 / vec2(dimensions);
	return repeat_texture ? mapped : clamp(mapped, edge, vec2(1.0) - edge);
}

vec4 read_map(sampler2D map, vec2 uv) {
	return texture(map, map_uv(uv, textureSize(map, 0)));
}

float neutral_height() {
	float reference = invert_height ? 1.0 - height_mean : height_mean;
	return center_displacement ? mix(1.0, reference, height_strength) : midlevel;
}

void vertex() {
	// Missing preparation is deliberately flat when protection is requested.
	// CUSTOM0.x is surface distance / mesh size; y identifies our prepared data.
	edge_weight = preserve_edges ? (abs(CUSTOM0.y - 17.0) < 0.01 ? smoothstep(0.0, max(edge_width, 0.00001), CUSTOM0.x) : 0.0) : 1.0;
	original_view_position = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	displacement_direction = (MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	float height = textureLod(height_map, map_uv(UV, textureSize(height_map, 0)), 0.0).r;
	if (invert_height) { height = 1.0 - height; }
	// Match GDDraw's canonical height: white is zero depth, strength is baked
	// toward white. Raw creation-dialog maps use the same conversion here.
	height = mix(1.0, height, height_strength);
	VERTEX += NORMAL * ((height - neutral_height()) * amount * edge_weight);
}

float displacement_at(vec2 uv) {
	float height = textureLod(height_map, map_uv(uv, textureSize(height_map, 0)), 0.0).r;
	if (invert_height) { height = 1.0 - height; }
	return (mix(1.0, height, height_strength) - neutral_height()) * amount;
}

// Differentiate the continuous height field rather than the displaced triangles.
// Original positions supply the UV-to-surface metric, including object scale.
vec3 height_normal(vec3 base_normal, vec2 uv) {
	vec2 dx = dFdx(uv);
	vec2 dy = dFdy(uv);
	float determinant = dx.x * dy.y - dx.y * dy.x;
	vec3 px = dFdx(original_view_position);
	vec3 py = dFdy(original_view_position);
	if (abs(determinant) < 1e-12) { return base_normal; }
	vec3 pu = (px * dy.y - py * dx.y) / determinant;
	vec3 pv = (py * dx.x - px * dy.x) / determinant;
	vec2 step_uv = 1.0 / (vec2(textureSize(height_map, 0)) * max(abs(uv_scale), vec2(1e-6)));
	float hu = (displacement_at(uv + vec2(step_uv.x, 0.0)) - displacement_at(uv - vec2(step_uv.x, 0.0))) / (2.0 * step_uv.x);
	float hv = (displacement_at(uv + vec2(0.0, step_uv.y)) - displacement_at(uv - vec2(0.0, step_uv.y))) / (2.0 * step_uv.y);
	float offset = displacement_at(uv);
	float wu = (dFdx(edge_weight) * dy.y - dFdy(edge_weight) * dx.y) / determinant;
	float wv = (dFdy(edge_weight) * dx.x - dFdx(edge_weight) * dy.x) / determinant;
	hu = hu * edge_weight + offset * wu;
	hv = hv * edge_weight + offset * wv;
	offset *= edge_weight;
	// Displacement is in local units. Transform its direction to view space,
	// separately from the inverse-transpose normal used for lighting.
	vec3 direction = displacement_direction;
	vec3 du = (dFdx(displacement_direction) * dy.y - dFdy(displacement_direction) * dx.y) / determinant;
	vec3 dv = (dFdy(displacement_direction) * dx.x - dFdx(displacement_direction) * dy.x) / determinant;
	vec3 result = cross(pu + direction * hu + du * offset, pv + direction * hv + dv * offset);
	if (dot(result, result) < 1e-16) { return base_normal; }
	// Preserve authored smooth normals when height is constant, even on spheres.
	vec3 original = cross(pu, pv);
	if (dot(original, original) < 1e-16) { return base_normal; }
	original = normalize(original);
	if (dot(original, base_normal) < 0.0) { original = -original; result = -result; }
	return normalize(base_normal + normalize(result) - original);
}

void fragment() {
	if (use_emission) {
		vec3 map = has_emission_map ? read_map(emission_map, UV).rgb : vec3(0.0);
		vec3 radiance = emission_operator == 0 ? emission_color.rgb + map : emission_color.rgb * map;
		EMISSION = radiance * emission_strength;
	}
	ALBEDO = read_map(albedo_map, UV).rgb * albedo_color.rgb;
	ROUGHNESS = dot(read_map(roughness_map, UV), roughness_channel) * roughness_value;
	METALLIC = dot(read_map(metallic_map, UV), metallic_channel) * metallic_value;
	SPECULAR = specular_value;
	// A matching normal map already describes the surface's slopes. Apply it
	// in the authored tangent frame, without adding those slopes a second time.
	if (use_normal) {
		NORMAL_MAP = read_map(normal_map, UV).rgb;
		NORMAL_MAP_DEPTH = normal_strength;
	} else {
		NORMAL = height_normal(normalize(NORMAL), UV);
	}
	if (use_ao) {
		AO = dot(read_map(ao_map, UV), ao_channel);
		AO_LIGHT_AFFECT = ao_light_affect;
	}
}
