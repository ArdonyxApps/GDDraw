@tool
extends TextureRect
## One on-demand viewport for the material being edited, never one per tile.
var viewport: SubViewport
var sphere: MeshInstance3D
var pending: StandardMaterial3D
var environment: Environment
var _checker_material: ShaderMaterial

func _init() -> void:
	custom_minimum_size = Vector2(200, 200)
	size_flags_horizontal = SIZE_EXPAND_FILL
	size_flags_vertical = SIZE_EXPAND_FILL
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	viewport = SubViewport.new()
	viewport.size = Vector2i(384, 384)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(viewport)
	texture = viewport.get_texture()
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	environment = world.environment
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color("#292929")
	var sky := Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	world.environment.sky = sky
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	world.environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	viewport.add_child(world)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-35, -35, 0)
	light.light_energy = 1.6
	viewport.add_child(light)
	sphere = MeshInstance3D.new()
	sphere.mesh = SphereMesh.new()
	sphere.mesh.radius = 0.5
	sphere.mesh.height = 1.0
	viewport.add_child(sphere)
	var camera := Camera3D.new()
	camera.position = Vector3(0, 0, 2.5)
	camera.fov = 35
	viewport.add_child(camera)
	visibility_changed.connect(_refresh)
	resized.connect(_refresh)

func show_material(material: StandardMaterial3D) -> void:
	pending = material
	sphere.material_override = material
	_refresh()

func set_background_color(value: Color) -> void:
	environment.background_color = value
	_refresh()

func set_checker_colors(light: Color, dark: Color) -> void:
	if not _checker_material:
		_checker_material = ShaderMaterial.new()
		var shader := Shader.new()
		shader.code = """shader_type canvas_item;
uniform vec4 checker_light : source_color;
uniform vec4 checker_dark : source_color;
void fragment() {
	vec4 sphere = texture(TEXTURE, UV);
	vec2 cell = floor(UV * 16.0);
	vec4 checker = mix(checker_light, checker_dark, mod(cell.x + cell.y, 2.0));
	COLOR = vec4(mix(checker.rgb, sphere.rgb, sphere.a), 1.0);
}
"""
		_checker_material.shader = shader
		material = _checker_material
		viewport.transparent_bg = true
		_refresh()
	_checker_material.set_shader_parameter("checker_light", light)
	_checker_material.set_shader_parameter("checker_dark", dark)

func _refresh() -> void:
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE if is_visible_in_tree() and pending else SubViewport.UPDATE_DISABLED
