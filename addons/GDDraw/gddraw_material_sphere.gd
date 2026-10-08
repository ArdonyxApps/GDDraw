@tool
extends TextureRect
## One on-demand viewport for the material being edited, never one per tile.
signal material_changed
const Displacement := preload("res://addons/GDDraw/gddraw_material_displacement.gd")
var displacement_enabled := false
var displacement_amount := 0.2
var displacement_midlevel := 1.0
var _plain_mesh: SphereMesh
var _dense_mesh: SphereMesh
var _displaced_material: ShaderMaterial
var _protected_mesh: Mesh
var _preserve_edges := false
var _edge_width := 0.03
var _center_displacement := false
var viewport: SubViewport
var sphere: MeshInstance3D
var pending: StandardMaterial3D
var environment: Environment
var _camera: Camera3D
var _checker_material: ShaderMaterial
var zoom := 1.0

func set_zoom(value: float) -> void:
	zoom = clampf(value, 0.5, 4.0)
	_camera.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(35.0) * 0.5) / zoom))
	_refresh()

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
	world.environment.ambient_light_energy = 0.35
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
	_plain_mesh = sphere.mesh
	viewport.add_child(sphere)
	var camera := Camera3D.new()
	_camera = camera
	camera.position = Vector3(0, 0, 2.1)
	camera.fov = 35
	viewport.add_child(camera)
	visibility_changed.connect(_refresh)
	resized.connect(_refresh)

func show_material(material: StandardMaterial3D) -> void:
	pending = material
	var settings := Displacement.settings(material)
	_preserve_edges = settings.get("preserve_edges", false)
	_edge_width = settings.get("edge_width", 0.03)
	_center_displacement = settings.get("center_displacement", false)
	_displaced_material = null
	_apply_displacement()
	material_changed.emit()

func has_displacement_map() -> bool:
	return pending != null and pending.heightmap_enabled and pending.heightmap_texture != null

func set_displacement(enabled: bool, amount: float, midlevel: float) -> void:
	displacement_enabled = enabled
	displacement_amount = clampf(amount, 0.0, 0.4)
	displacement_midlevel = clampf(midlevel, 0.0, 1.0)
	_apply_displacement()

func set_edge_protection(enabled: bool, width: float) -> void:
	_preserve_edges = enabled
	_edge_width = width
	_apply_displacement()

func set_center_displacement(enabled: bool) -> void:
	_center_displacement = enabled
	_apply_displacement()

func _apply_displacement() -> void:
	if displacement_enabled and has_displacement_map() and displacement_amount > 0.0:
		if not _dense_mesh:
			_dense_mesh = SphereMesh.new()
			_dense_mesh.radius = 0.5
			_dense_mesh.height = 1.0
			_dense_mesh.radial_segments = 256
			_dense_mesh.rings = 128
		if not _displaced_material: _displaced_material = Displacement.create(pending)
		_displaced_material.set_shader_parameter("amount", displacement_amount)
		_displaced_material.set_shader_parameter("midlevel", displacement_midlevel)
		var displayed_mesh: Mesh = _dense_mesh
		if _preserve_edges:
			if not _protected_mesh:
				var prepared := preload("res://addons/GDDraw/gddraw_displacement_edges.gd").prepare(_dense_mesh)
				if prepared.ok: _protected_mesh = prepared.mesh
			if _protected_mesh: displayed_mesh = _protected_mesh
		if sphere.mesh != displayed_mesh: sphere.mesh = displayed_mesh
		_displaced_material.set_shader_parameter("preserve_edges", _preserve_edges)
		_displaced_material.set_shader_parameter("edge_width", _edge_width)
		Displacement.set_centered(_displaced_material, pending, _center_displacement)
		sphere.material_override = _displaced_material
		sphere.extra_cull_margin = displacement_amount
		var reference := displacement_midlevel
		if _center_displacement:
			var mean := float(_displaced_material.get_shader_parameter("height_mean"))
			if pending.heightmap_flip_texture: mean = 1.0 - mean
			reference = lerpf(1.0, mean, clampf(pending.heightmap_scale / Displacement.HeightMap.SCALE, 0.0, 1.0))
		_camera.position.z = 2.1 * (1.0 + 2.0 * displacement_amount * (1.0 - reference))
	else:
		sphere.mesh = _plain_mesh
		sphere.material_override = pending
		sphere.extra_cull_margin = 0.0
		_camera.position.z = 2.1
		_displaced_material = null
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
