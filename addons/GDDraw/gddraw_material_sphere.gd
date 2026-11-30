@tool
extends TextureRect
## One on-demand viewport for the material being edited, never one per tile.
signal material_changed
signal preview_options_changed(shape: int, lights: int)
const SHAPE_NAMES := ["Sphere", "Box", "Plane", "Cylinder"]
const SHAPE_ICONS := [
	[preload("res://addons/GDDraw/icons/circle/circle_0.svg"), preload("res://addons/GDDraw/icons/circle/circle_1.svg")],
	[preload("res://addons/GDDraw/icons/box/box_0.svg"), preload("res://addons/GDDraw/icons/box/box_1.svg")],
	[preload("res://addons/GDDraw/icons/square/square_0.svg"), preload("res://addons/GDDraw/icons/square/square_1.svg")],
	[preload("res://addons/GDDraw/icons/cylinder/cylinder_0.svg"), preload("res://addons/GDDraw/icons/cylinder/cylinder_1.svg")],
]
var preview_shape := 0
var preview_lights := 1
var _lights: Array[DirectionalLight3D] = []
var _shape_buttons: Array[Button] = []
var _light_buttons: Array[Button] = []
static var _meshes := {}
const Displacement := preload("res://addons/GDDraw/gddraw_material_displacement.gd")
var displacement_enabled := false
var displacement_amount := 0.2
var displacement_midlevel := 1.0
var _plain_mesh: Mesh
var _dense_mesh: Mesh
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
var pan_offset := Vector2.ZERO

func set_pan(value: Vector2) -> void:
	pan_offset = value
	_refresh()

func _update_pan() -> void:
	# TextureRect centers a square viewport inside the available preview area.
	# Convert screen-pixel drags into camera offsets at the displayed image scale.
	var display_height := maxf(1.0, minf(size.x, size.y))
	var units_per_pixel := 2.0 * _camera.position.z * tan(deg_to_rad(_camera.fov) * 0.5) / display_height
	_camera.h_offset = -pan_offset.x * units_per_pixel
	_camera.v_offset = pan_offset.y * units_per_pixel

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
	light.rotation_degrees = Vector3(-45, -30, 0)
	light.light_energy = 1.6
	viewport.add_child(light)
	_lights.append(light)
	var fill := DirectionalLight3D.new()
	# Both lights illuminate the camera-facing surface, from opposite heights.
	fill.rotation_degrees = Vector3(45, 30, 0)
	fill.light_energy = 1.3
	fill.visible = false
	viewport.add_child(fill)
	_lights.append(fill)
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

func add_preview_controls() -> void:
	if not _shape_buttons.is_empty(): return
	for side in 2:
		var column := VBoxContainer.new()
		add_child(column)
		column.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT if side == 0 else Control.PRESET_TOP_RIGHT)
		column.position = Vector2(8, 8) if side == 0 else Vector2(-36, 8)
		for index in (4 if side == 0 else 2):
			var button := preload("res://addons/GDDraw/gddraw_material_zoom.gd").make_icon_button(SHAPE_ICONS[index][0] if side == 0 else preload("res://addons/GDDraw/icons/sun/sun_0.svg"), (SHAPE_NAMES[index] + " preview") if side == 0 else (["Top light", "Bottom light"][index]))
			column.add_child(button)
			button.toggle_mode = true
			if side == 0:
				_shape_buttons.append(button)
				button.pressed.connect(func(): set_preview_options(index, preview_lights, true))
			else:
				_light_buttons.append(button)
				button.pressed.connect(func(): set_preview_options(preview_shape, preview_lights ^ (1 << index), true))
	set_preview_options(preview_shape, preview_lights)

func set_preview_options(shape: int, lights: int, notify := false) -> void:
	shape = clampi(shape, 0, 3)
	lights = clampi(lights, 0, 3)
	var changed_shape := preview_shape != shape
	preview_shape = shape
	preview_lights = lights
	for i in _shape_buttons.size():
		_shape_buttons[i].set_pressed_no_signal(i == shape)
		_shape_buttons[i].icon = SHAPE_ICONS[i][1 if i == shape else 0]
	for i in _light_buttons.size():
		var enabled := (lights & (1 << i)) != 0
		_light_buttons[i].set_pressed_no_signal(enabled)
		_light_buttons[i].icon = preload("res://addons/GDDraw/icons/sun/sun_1.svg") if enabled else preload("res://addons/GDDraw/icons/sun/sun_0.svg")
	for i in _lights.size(): _lights[i].visible = (lights & (1 << i)) != 0
	if changed_shape:
		_plain_mesh = _preview_mesh(false)
		_dense_mesh = null
		_protected_mesh = null
		sphere.rotation_degrees = [Vector3.ZERO, Vector3(20, -30, 0), Vector3(55, 0, -15), Vector3(15, -20, 0)][shape]
		_apply_displacement()
	else: _refresh()
	if notify: preview_options_changed.emit(shape, lights)

func _preview_mesh(dense: bool) -> Mesh:
	var key := "%d:%s" % [preview_shape, dense]
	if _meshes.has(key): return _meshes[key]
	var mesh: PrimitiveMesh
	match preview_shape:
		0:
			var value := SphereMesh.new()
			value.radius = 0.5
			value.height = 1.0
			value.radial_segments = 256 if dense else 64
			value.rings = 128 if dense else 32
			mesh = value
		1:
			var value := BoxMesh.new()
			value.size = Vector3.ONE * 0.78
			value.subdivide_width = 64 if dense else 0
			value.subdivide_height = value.subdivide_width
			value.subdivide_depth = value.subdivide_width
			mesh = value
		2:
			var value := PlaneMesh.new()
			value.size = Vector2.ONE * 1.1
			value.subdivide_width = 128 if dense else 0
			value.subdivide_depth = value.subdivide_width
			mesh = value
		3:
			var value := CylinderMesh.new()
			value.top_radius = 0.4
			value.bottom_radius = 0.4
			value.height = 0.9
			value.radial_segments = 128 if dense else 64
			value.rings = 128 if dense else 8
			mesh = value
	var result: Mesh = _refine_cylinder_caps(mesh) if dense and preview_shape == 3 else mesh
	_meshes[key] = result
	return result

static func _refine_cylinder_caps(mesh: Mesh) -> Mesh:
	# CylinderMesh rings subdivide only the wall. Split each cap's radial fan
	# into 32 bands, retaining native UVs, tangents and winding for both caps.
	var arrays := mesh.surface_get_arrays(0)
	var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
	var input: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var output := PackedInt32Array()
	for triangle in range(0, input.size(), 3):
		var ids := [input[triangle], input[triangle + 1], input[triangle + 2]]
		if absf(normals[ids[0]].y) < 0.99:
			output.append_array(PackedInt32Array(ids))
			continue
		var center := 0
		for i in 3:
			if Vector2(positions[ids[i]].x, positions[ids[i]].z).length_squared() < 0.000001: center = i
		var c: int = ids[center]
		var a: int = ids[(center + 1) % 3]
		var b: int = ids[(center + 2) % 3]
		var previous_a := c
		var previous_b := c
		for band in range(1, 33):
			var next_a := positions.size()
			var next_b := next_a + 1
			for rim in [a, b]:
				positions.append(positions[c].lerp(positions[rim], band / 32.0))
				normals.append(normals[c])
				uvs.append(uvs[c].lerp(uvs[rim], band / 32.0))
				for component in 4: tangents.append(tangents[c * 4 + component])
			output.append_array(PackedInt32Array([previous_a, next_a, next_b]))
			if band > 1: output.append_array(PackedInt32Array([previous_a, next_b, previous_b]))
			previous_a = next_a
			previous_b = next_b
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TANGENT] = tangents
	arrays[Mesh.ARRAY_INDEX] = output
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return result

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
	return Displacement.HeightMap.has_height(pending)

func set_displacement_visible(visible_in_preview: bool) -> void:
	# Library display preferences reveal authored displacement, never invent it.
	# The material editor uses set_displacement directly for its unsaved draft.
	var settings := Displacement.settings(pending)
	var available: bool = not settings.is_empty() and pending != null and not pending.get_meta(Displacement.DISABLED, false)
	set_displacement(visible_in_preview and available, settings.get("amount", 0.0), settings.get("midlevel", 1.0))

func set_displacement(enabled: bool, amount: float, midlevel: float) -> void:
	displacement_enabled = enabled
	displacement_amount = clampf(amount, 0.0, Displacement.ToolLimits.MAX_DISPLACEMENT)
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
			_dense_mesh = _preview_mesh(true)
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
	_update_pan()
	# Disabling the viewport retains its last frame. Detach it when clearing a
	# material so a reopened dialog cannot display the previous session's pixels.
	texture = viewport.get_texture() if pending else null
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE if is_visible_in_tree() and pending else SubViewport.UPDATE_DISABLED
