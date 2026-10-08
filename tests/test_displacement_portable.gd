extends SceneTree
## Run in a fixture containing exported assets and no addons directory.
func _initialize(): _run.call_deferred()
func _run():
	if DirAccess.dir_exists_absolute("res://addons/GDDraw"):
		push_error("Portability test requires a project without GDDraw.")
		quit(1)
		return
	var path := FileAccess.get_file_as_string("res://material-path.txt").strip_edges()
	var material = load(path)
	if not material is ShaderMaterial or not material.get_shader_parameter("height_map") is CompressedTexture2D:
		push_error("Portable displacement material failed to load.")
		quit(1)
		return
	var world := Node3D.new()
	root.add_child(world)
	var sphere := MeshInstance3D.new()
	sphere.mesh = SphereMesh.new()
	sphere.mesh.radius = 0.5
	sphere.mesh.height = 1.0
	sphere.mesh.radial_segments = 256
	sphere.mesh.rings = 128
	sphere.material_override = material
	world.add_child(sphere)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-30, -30, 0)
	world.add_child(light)
	var camera := Camera3D.new()
	camera.position.z = 2.1
	camera.fov = 35
	world.add_child(camera)
	if DisplayServer.get_name() != "headless":
		for i in range(5): await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		if image.get_pixel(image.get_width() / 2, image.get_height() / 2).get_luminance() < 0.02:
			push_error("Portable displacement material did not render.")
			quit(1)
			return
		image.save_png("res://portable-displacement.png")
	print("Portable displacement: loaded and rendered without GDDraw")
	quit()
