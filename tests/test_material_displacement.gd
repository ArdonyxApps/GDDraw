extends SceneTree
const Sphere := preload("res://addons/GDDraw/gddraw_material_sphere.gd")
const Controls := preload("res://addons/GDDraw/gddraw_displacement_controls.gd")
const Height := preload("res://addons/GDDraw/gddraw_height_map.gd")
var assertions := 0
var failures := 0

func _initialize(): _run.call_deferred()
func check(value: bool, message: String):
	assertions += 1
	if not value:
		failures += 1
		push_error(message)

func capture(preview) -> Image:
	# Exercise the actual on-demand path, including first-time shader compilation.
	preview._refresh()
	for i in range(4): await RenderingServer.frame_post_draw
	var result: Image = preview.viewport.get_texture().get_image()
	preview.viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	return result

func _run():
	var preview := Sphere.new()
	root.add_child(preview)
	preview.viewport.transparent_bg = true
	var controls := Controls.new()
	controls.creation_mode = true
	root.add_child(controls)
	controls.bind_preview(preview)
	controls.load_settings({"enabled": true, "amount": 0.2, "midlevel": 1.0, "preserve_edges": false})
	check(controls.toggle.disabled, "empty preview disables displacement")
	var source := StandardMaterial3D.new()
	source.albedo_color = Color(0.6, 0.3, 0.12)
	preview.show_material(source)
	check(preview._dense_mesh == null, "ordinary previews allocate no dense mesh")
	preview.set_displacement(true, 0.2, 1.0)
	check(preview.sphere.material_override == source, "no height map preserves the original material")
	var heights := Image.create_empty(128, 64, false, Image.FORMAT_R8)
	for y in range(64):
		for x in range(128):
			var h := 0.5 + 0.45 * sin(TAU * x / 16.0) * sin(PI * y / 63.0)
			heights.set_pixel(x, y, Color(h, h, h))
	source.heightmap_texture = ImageTexture.create_from_image(heights)
	source.heightmap_enabled = true
	source.heightmap_scale = 8.0
	source.heightmap_flip_texture = true
	source.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	preview.show_material(source)
	var shader: ShaderMaterial = preview.sphere.material_override
	check(shader != null and shader is ShaderMaterial, "height map enables the geometry shader")
	check(shader.get_shader_parameter("height_strength") == 0.5, "raw map strength normalized to the canonical range")
	check(shader.get_shader_parameter("invert_height"), "height inversion retained")
	check(shader.get_shader_parameter("roughness_channel") == Vector4(0,1,0,0), "packed channel selection retained")
	check(not controls.toggle.disabled, "height map enables controls")
	for channel in ["albedo", "roughness", "metallic", "normal", "ao"]:
		source.set(channel + "_texture", source.heightmap_texture)
	source.normal_enabled = true
	source.normal_scale = 0.6
	source.ao_enabled = true
	source.uv1_scale = Vector3(2, 3, 1)
	source.uv1_offset = Vector3(0.2, 0.3, 0)
	source.texture_repeat = false
	preview.show_material(source)
	shader = preview.sphere.material_override
	for channel in ["albedo", "roughness", "metallic", "normal", "ao"]:
		check(shader.get_shader_parameter(channel + "_map") == source.heightmap_texture, channel + " texture retained")
	check(shader.get_shader_parameter("use_normal") and shader.get_shader_parameter("use_ao"), "normal and AO features retained")
	check(shader.get_shader_parameter("uv_scale") == Vector2(2,3) and shader.get_shader_parameter("uv_offset") == Vector2(0.2,0.3) and not shader.get_shader_parameter("repeat_texture"), "UV placement and clamping retained")
	controls.toggle.button_pressed = true
	controls.amount.value = 0.24
	check(is_equal_approx(preview.displacement_amount, 0.24), "controls update the live preview")
	var mesh := preview.sphere.mesh
	preview.set_displacement(true, 0.3, 1.0)
	check(preview.sphere.mesh == mesh and preview.sphere.material_override == shader, "amount edits reuse the mesh and shader")
	preview.set_displacement(false, 0.3, 1.0)
	check(preview.sphere.material_override == source and preview.sphere.mesh == preview._plain_mesh, "disable restores exact source material and cheap mesh")
	preview.set_displacement(true, 0.0, 1.0)
	check(preview.sphere.material_override == source, "zero amount uses the original rendering")
	check(source.heightmap_scale == 8.0 and source.heightmap_flip_texture, "preview leaves material settings unchanged")
	check(source.heightmap_texture.get_image().get_data() == heights.get_data(), "preview leaves source pixels unchanged")
	if DisplayServer.get_name() != "headless":
		for channel in ["albedo", "roughness", "metallic", "normal", "ao"]: source.set(channel + "_texture", null)
		source.normal_enabled = false
		source.ao_enabled = false
		source.uv1_scale = Vector3.ONE
		source.uv1_offset = Vector3.ZERO
		source.texture_repeat = true
		# Compare geometry masks with parallax off: only actual displacement can
		# alter alpha at the silhouette, irrespective of surface shading.
		source.heightmap_scale = 16.0
		source.heightmap_flip_texture = false
		preview.show_material(source)
		var flat := await capture(preview)
		preview.set_displacement(true, 0.2, 1.0)
		var displaced := await capture(preview)
		var mask_changes := 0
		for y in range(flat.get_height()):
			for x in range(flat.get_width()):
				if (flat.get_pixel(x,y).a > 0.5) != (displaced.get_pixel(x,y).a > 0.5): mask_changes += 1
		check(mask_changes > 500, "native shader changes the actual silhouette")
		flat.save_png("res://displacement-flat.png")
		displaced.save_png("res://displacement-on.png")
		preview.set_displacement(false, 0.2, 1.0)
		var restored := await capture(preview)
		check(restored.get_data() == flat.get_data(), "turning off restores the rendered original")
		# Canonical imported maps must match raw maps with equivalent settings.
		source.heightmap_scale = 8.0
		source.heightmap_flip_texture = true
		preview.show_material(source)
		preview.set_displacement(true, 0.2, 1.0)
		var raw := await capture(preview)
		var canonical: StandardMaterial3D = source.duplicate()
		Height.configure(canonical, ImageTexture.create_from_image(Height.prepare(heights, 8.0, true)))
		preview.show_material(canonical)
		var encoded := await capture(preview)
		var error := 0.0
		for y in range(raw.get_height()):
			for x in range(raw.get_width()): error += absf(raw.get_pixel(x,y).r - encoded.get_pixel(x,y).r)
		check(error / (raw.get_width() * raw.get_height()) < 0.02, "raw and strength-baked height previews agree within R8 rounding")
		var real_path := "res://gddraw/materials/broken_wall/broken_wall.tres"
		if ResourceLoader.exists(real_path):
			var real: StandardMaterial3D = load(real_path)
			preview.show_material(real)
			var wall := await capture(preview)
			wall.save_png("res://displacement-broken-wall.png")
	preview.show_material(null)
	check(preview.sphere.material_override == null and preview._displaced_material == null, "closing releases texture references")
	check(preview.viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED, "empty viewport stops rendering")
	controls.queue_free()
	preview.queue_free()
	await process_frame
	print("Material displacement: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)
