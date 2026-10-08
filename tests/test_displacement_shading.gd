extends SceneTree
## GPU regression: lighting follows the height field, not triangle density.
const Adapter := preload("res://addons/GDDraw/gddraw_material_displacement.gd")
var failures := 0
var assertions := 0
var viewport: SubViewport
var mesh: MeshInstance3D
var camera: Camera3D

func _initialize(): _run.call_deferred()
func check(ok: bool, message: String):
	assertions += 1
	if not ok:
		failures += 1
		push_error(message)

func capture(material: Material) -> Image:
	mesh.material_override = material
	for i in range(4): await RenderingServer.frame_post_draw
	return viewport.get_texture().get_image()

func difference(a: Image, b: Image) -> float:
	var total := 0.0
	# Stay inside the silhouette to compare lighting independently of geometry.
	for y in range(48, 208):
		for x in range(48, 208):
			total += absf(a.get_pixel(x, y).r - b.get_pixel(x, y).r)
	return total / (160 * 160)

func _run():
	if DisplayServer.get_name() == "headless":
		print("Displacement shading: requires GPU renderer")
		quit(1)
		return
	viewport = SubViewport.new()
	viewport.size = Vector2i(256, 256)
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	mesh = MeshInstance3D.new()
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	viewport.add_child(mesh)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-45, -25, 0)
	viewport.add_child(light)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 2.2
	camera.position = Vector3(0, 3, 0)
	camera.rotation_degrees.x = -90
	viewport.add_child(camera)
	var heights := Image.create_empty(256, 256, false, Image.FORMAT_RF)
	for y in range(256):
		for x in range(256):
			var h := 0.5 + 0.35 * sin(TAU * (x + 0.5) / 256 * 3) * sin(TAU * (y + 0.5) / 256 * 3)
			heights.set_pixel(x, y, Color(h, 0, 0))
	var source := StandardMaterial3D.new()
	source.heightmap_texture = ImageTexture.create_from_image(heights)
	source.heightmap_enabled = true
	source.heightmap_scale = 16
	source.roughness = 1
	Adapter.attach(source, {"enabled": true, "amount": 0.2, "midlevel": 1.0})
	var material := Adapter.output(source)
	var plane := PlaneMesh.new()
	plane.subdivide_width = 8
	plane.subdivide_depth = 8
	mesh.mesh = plane
	var coarse := await capture(material)
	coarse.save_png("res://shading-plane-coarse.png")
	plane.subdivide_width = 128
	plane.subdivide_depth = 128
	var dense := await capture(material)
	dense.save_png("res://shading-plane-dense.png")
	var smooth_error := difference(coarse, dense)
	check(smooth_error < 0.005, "height lighting is independent of plane triangle density: " + str(smooth_error))
	source.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	var pixel_color := await capture(Adapter.output(source))
	check(difference(pixel_color, dense) < 0.001, "pixel color filtering leaves height smoothly filtered")
	source.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var legacy: ShaderMaterial = material.duplicate()
	legacy.shader = Adapter._shader_variant(source, 1)
	var old_dense := await capture(legacy)
	plane.subdivide_width = 8
	plane.subdivide_depth = 8
	var old_coarse := await capture(legacy)
	old_coarse.save_png("res://shading-plane-legacy.png")
	var old_error := difference(old_coarse, old_dense)
	check(old_error > 0.01 and smooth_error < old_error * 0.2, "regression detects legacy triangular shading: " + str(old_error))
	# Authored normals should match StandardMaterial lighting, not double slopes.
	var normals := Image.create_empty(256, 256, false, Image.FORMAT_RGBA8)
	for y in range(256):
		for x in range(256):
			var n := Vector3(0.4 * sin(x * TAU / 256), 0.3 * cos(y * TAU / 256), 1).normalized()
			normals.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5))
	source.normal_texture = ImageTexture.create_from_image(normals)
	source.normal_enabled = true
	var mapped := await capture(Adapter.output(source))
	var standard: StandardMaterial3D = source.duplicate()
	standard.heightmap_enabled = false
	var reference := await capture(standard)
	check(difference(mapped, reference) < 0.01, "authored normal map is not added to displacement slopes twice")
	# Exercise inversion, UV placement, clamping, and nonuniform instance scale.
	source.normal_enabled = false
	source.heightmap_flip_texture = true
	source.uv1_scale = Vector3(-1.3, 0.7, 1)
	source.uv1_offset = Vector3(0.7, 0.2, 0)
	source.texture_repeat = false
	mesh.scale = Vector3(1.2, 0.4, 1)
	material = Adapter.output(source)
	coarse = await capture(material)
	plane.subdivide_width = 128
	plane.subdivide_depth = 128
	dense = await capture(material)
	check(difference(coarse, dense) < 0.005, "UV transforms, inversion and nonuniform scale retain smooth lighting")
	# Sphere with and without normal map, then neutral height preserves smooth base.
	mesh.scale = Vector3.ONE
	var sphere := SphereMesh.new()
	sphere.radius = 0.9
	sphere.height = 1.8
	sphere.radial_segments = 64
	sphere.rings = 32
	mesh.mesh = sphere
	camera.position = Vector3(0, 0, 3)
	camera.rotation = Vector3.ZERO
	source.uv1_scale = Vector3.ONE
	source.uv1_offset = Vector3.ZERO
	source.texture_repeat = true
	source.heightmap_flip_texture = false
	var sphere_height := await capture(Adapter.output(source))
	sphere_height.save_png("res://shading-sphere-height.png")
	source.normal_enabled = true
	var sphere_normal := await capture(Adapter.output(source))
	sphere_normal.save_png("res://shading-sphere-normal.png")
	check(difference(sphere_height, sphere_normal) > 0.01, "sphere renders both height and authored normal lighting paths")
	source.normal_enabled = false
	heights.fill(Color.WHITE)
	source.heightmap_texture = ImageTexture.create_from_image(heights)
	var neutral := await capture(Adapter.output(source))
	standard = source.duplicate()
	standard.heightmap_enabled = false
	reference = await capture(standard)
	check(difference(neutral, reference) < 0.01, "neutral height preserves a smoothly shaded sphere")
	var real_path := "res://gddraw/materials/Ganges River Pebbles 2/Ganges River Pebbles 2.tres"
	if ResourceLoader.exists(real_path):
		var real: ShaderMaterial = load(real_path)
		var decoded := Adapter.standard(real)
		check(decoded != null, "actual legacy pebble material remains editable")
		if decoded:
			var upgraded := Adapter.output(decoded)
			for shape in ["sphere", "plane"]:
				if shape == "plane":
					plane.subdivide_width = 64
					plane.subdivide_depth = 64
					mesh.mesh = plane
					camera.position = Vector3(0, 2.2, 2.2)
					camera.look_at(Vector3.ZERO)
				var before := await capture(real)
				var after := await capture(upgraded)
				before.save_png("res://pebbles-" + shape + "-before.png")
				after.save_png("res://pebbles-" + shape + "-after.png")
				check(difference(before, after) > 0.001, "real pebble " + shape + " uses corrected shading with unchanged geometry/settings")
	print("Displacement shading: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)
