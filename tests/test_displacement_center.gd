extends SceneTree
const Adapter := preload("res://addons/GDDraw/gddraw_material_displacement.gd")
const Center := Adapter.Center
const Edges := preload("res://addons/GDDraw/gddraw_displacement_edges.gd")
const Editor := preload("res://addons/GDDraw/gddraw_material_editor.gd")
var assertions := 0
var failures := 0

func _initialize(): _run.call_deferred()
func check(ok: bool, message: String):
	assertions += 1
	if not ok:
		failures += 1
		push_error(message)

func _run():
	root.size = Vector2i(1000, 800)
	root.gui_embed_subwindows = true
	var image := Image.create_empty(32, 16, false, Image.FORMAT_RF)
	for y in range(16):
		for x in range(32): image.set_pixel(x, y, Color(0.2 + 0.2 * x / 31.0, 0, 0))
	check(absf(Center.estimate(image) - 0.3) < 0.000001, "non-square float map mean is correct")
	var large := Image.create_empty(4096, 4096, false, Image.FORMAT_RF)
	large.fill(Color(0.72, 0, 0))
	check(absf(Center.estimate(large) - 0.72) < 0.000001, "bounded sampling handles 4K float maps without quantization")
	var source := StandardMaterial3D.new()
	source.heightmap_enabled = true
	source.heightmap_scale = 8.0
	source.heightmap_texture = ImageTexture.create_from_image(image)
	Center.remember(source.heightmap_texture, image)
	check(absf(Center.mean_height(source.heightmap_texture) - 0.3) < 0.000001, "CPU upload seeds the cache")
	var settings := {"enabled": true, "amount": 0.2, "midlevel": 0.91, "preserve_edges": true, "edge_width": 0.03, "center_displacement": true}
	Adapter.attach(source, settings)
	var shader := Adapter.output(source)
	check(shader.get_shader_parameter("center_displacement") and absf(shader.get_shader_parameter("height_mean") - 0.3) < 0.000001, "portable shader stores mean and centering switch")
	check(Adapter.settings(Adapter.standard(shader)) == settings, "centered settings round trip")
	var legacy := shader.duplicate()
	legacy.shader = Adapter._shader_variant(source, 4)
	legacy.set_meta(Adapter.VERSION, 4)
	check(Adapter.standard(legacy) != null and not Adapter.settings(Adapter.standard(legacy)).get("center_displacement", false), "v4 keeps its manual midlevel")
	check(not Adapter.valid_settings({"enabled": true, "amount": 0.1, "midlevel": 1.0, "center_displacement": "yes"}), "reject malformed saved option")
	var editor := Editor.new()
	root.add_child(editor)
	editor._populate_import({"material": source, "labels": {}})
	editor.preview.show_material(source)
	check(editor.displacement_controls.center_displacement.visible and editor.preview._displaced_material.get_shader_parameter("center_displacement"), "ready preview exposes option and renders centered shader")
	check(editor.displacement_controls.center_displacement.button_pressed and not editor.displacement_controls.midlevel.editable, "editor restores centering and disables manual midlevel")
	check(Adapter.settings(editor.material()).center_displacement, "editor saves centered choice")
	editor.displacement_controls.center_displacement.button_pressed = false
	check(editor.displacement_controls.midlevel.editable and is_equal_approx(editor.displacement_controls.midlevel.value, 0.91), "turning off restores original manual midlevel")
	editor.reset_session()
	check(not editor.displacement_controls.center_displacement.button_pressed, "closing clears centered option")
	var fresh := StandardMaterial3D.new()
	fresh.heightmap_enabled = true
	fresh.heightmap_texture = source.heightmap_texture
	editor._populate_import({"material": fresh, "labels": {}})
	editor.preview.show_material(fresh)
	var controls = editor.displacement_controls
	check(not controls.toggle.button_pressed, "fresh import leaves displacement opt-in")
	controls.toggle.button_pressed = true
	check(controls.center_displacement.button_pressed and controls.preserve_edges.button_pressed, "first enable defaults to centered height and preserved edges")
	check(controls.advanced_toggle.visible and not controls.advanced_fields.visible and not controls.edge_warning.visible, "edge protection starts tucked into Advanced without a warning")
	controls.advanced_toggle.button_pressed = true
	check(controls.advanced_fields.visible and controls.advanced_fields.is_ancestor_of(controls.preserve_edges) and controls.advanced_fields.is_ancestor_of(controls.edge_width), "Advanced reveals both edge controls")
	check(not controls.midlevel.editable, "default centering disables manual midlevel")
	var authored := Adapter.settings(editor.material())
	check(authored.center_displacement and authored.preserve_edges and editor.material().heightmap_enabled, "new defaults persist with the enabled height map")
	check(editor.preview._displaced_material.get_shader_parameter("center_displacement") and editor.preview._displaced_material.get_shader_parameter("preserve_edges"), "import preview matches authored defaults")
	controls.center_displacement.button_pressed = false
	controls.preserve_edges.button_pressed = false
	controls.advanced_toggle.button_pressed = false
	check(controls.edge_warning.visible and not controls.advanced_fields.visible, "unprotected displacement warns even with Advanced collapsed")
	check(controls.edge_warning.tooltip_text.contains("gaps or spikes"), "warning describes the visible deformation risk")
	controls.edge_warning.pressed.emit()
	check(controls.edge_notice.visible and controls.edge_notice.dialog_text == controls.edge_warning.tooltip_text, "warning icon opens its explanation")
	controls.toggle.button_pressed = false
	check(not controls.edge_warning.visible and not controls.edge_notice.visible, "disabling displacement clears its warning and open notice")
	controls.toggle.button_pressed = true
	check(not controls.center_displacement.button_pressed and not controls.preserve_edges.button_pressed, "toggling again respects explicit opt-outs")
	controls.load_settings({"enabled": true, "amount": 0.12, "midlevel": 0.6})
	controls.toggle.button_pressed = false
	controls.toggle.button_pressed = true
	check(not controls.center_displacement.button_pressed and not controls.preserve_edges.button_pressed and is_equal_approx(controls.midlevel.value, 0.6), "legacy authored settings retain manual displacement")
	for button: Button in [controls.toggle_info, controls.center_info, controls.edges_info]:
		check(button.custom_minimum_size == Vector2(20, 20) and not button.tooltip_text.is_empty(), "compact info control explains displacement setting")
	check(controls.edges_info.tooltip_text.contains("Prepare current object"), "edge help explains required mesh preparation")
	check(editor.info_button.custom_minimum_size == Vector2(20, 20), "import info control is compact")
	editor.reset_session()
	editor._populate_import({"material": fresh, "labels": {}})
	editor.preview.show_material(fresh)
	controls.toggle.button_pressed = true
	check(controls.center_displacement.button_pressed and controls.preserve_edges.button_pressed, "new session restores helpful defaults")
	check(not controls.advanced_toggle.button_pressed and not controls.edge_warning.visible, "new session resets Advanced and its warning")
	editor.queue_free()
	# In-place live painting uploads must update the cached mean from CPU pixels.
	image.fill(Color(0.8, 0, 0))
	source.heightmap_texture.update(image)
	Center.remember(source.heightmap_texture, image)
	Adapter.update(shader, source)
	check(absf(shader.get_shader_parameter("height_mean") - 0.8) < 0.000001, "live height changes update centering")
	ResourceSaver.save(shader, "res://centered-material.tres")
	var reloaded: ShaderMaterial = ResourceLoader.load("res://centered-material.tres", "ShaderMaterial", ResourceLoader.CACHE_MODE_IGNORE)
	check(reloaded.get_shader_parameter("center_displacement") and absf(reloaded.get_shader_parameter("height_mean") - 0.8) < 0.000001, "saved material retains neutral height without recomputing")
	if DisplayServer.get_name() != "headless": await gpu_checks()
	await process_frame
	print("Centered displacement: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)

func gpu_checks():
	var viewport := SubViewport.new()
	viewport.size = Vector2i(256, 256)
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var mesh := MeshInstance3D.new()
	viewport.add_child(mesh)
	var camera := Camera3D.new()
	viewport.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 2.7
	camera.position = Vector3(2, 1.5, 3)
	camera.look_at(Vector3.ZERO)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-35, -25, 0)
	viewport.add_child(light)
	var source := StandardMaterial3D.new()
	source.heightmap_enabled = true
	source.heightmap_scale = 5.0
	source.roughness = 1.0
	var heights := Image.create_empty(32, 32, false, Image.FORMAT_RF)
	heights.fill(Color(0.25, 0, 0))
	source.heightmap_texture = ImageTexture.create_from_image(heights)
	Adapter.attach(source, {"enabled": true, "amount": 0.4, "midlevel": 1.0, "preserve_edges": true, "edge_width": 0.12, "center_displacement": true})
	var material := Adapter.output(source)
	mesh.material_override = material
	var box := BoxMesh.new()
	box.subdivide_width = 31
	box.subdivide_height = 31
	box.subdivide_depth = 31
	var cylinder := CylinderMesh.new()
	cylinder.radial_segments = 64
	cylinder.rings = 31
	for shape: Mesh in [box, cylinder]:
		mesh.mesh = Edges.prepare(shape).mesh
		material.set_shader_parameter("amount", 0.0)
		var baseline := await capture(viewport)
		material.set_shader_parameter("amount", 0.4)
		material.set_shader_parameter("center_displacement", true)
		var centered := await capture(viewport)
		material.set_shader_parameter("center_displacement", false)
		var inward := await capture(viewport)
		check(difference(baseline, centered) < 0.0001, shape.get_class() + " constant-height centering removes recessed frame / pinching")
		check(difference(baseline, inward) > 0.003, shape.get_class() + " test detects old inward bias")
		centered.save_png("res://centered-" + shape.get_class() + ".png")
		inward.save_png("res://inward-" + shape.get_class() + ".png")
	# Read actual vertex displacement as color using the production vertex code.
	# The UV mapping stays identical in this orthographic view, so the color range
	# measures retained geometry detail independently of lighting.
	var plane := PlaneMesh.new()
	plane.subdivide_width = 127
	plane.subdivide_depth = 127
	mesh.mesh = Edges.prepare(plane).mesh
	camera.position = Vector3(0, 3, 0)
	camera.rotation_degrees = Vector3(-90, 0, 0)
	camera.size = 2.2
	for y in range(32):
		for x in range(32): heights.set_pixel(x, y, Color(0.6 + 0.2 * sin(TAU * x / 32.0), 0, 0))
	source.heightmap_texture.update(heights)
	Center.remember(source.heightmap_texture, heights)
	Adapter.update(material, source)
	material.set_shader_parameter("amount", 0.4)
	var diagnostic := Shader.new()
	var code: String = material.shader.code.replace("render_mode diffuse_burley, specular_schlick_ggx;", "render_mode unshaded;")
	code = code.replace("varying float edge_weight;", "varying float edge_weight;\nvarying float measured_height;")
	code = code.replace("VERTEX += NORMAL * ((height - neutral_height()) * amount * edge_weight);", "VERTEX += NORMAL * ((height - neutral_height()) * amount * edge_weight);\nmeasured_height = VERTEX.y;")
	code = code.left(code.find("void fragment()")) + "void fragment() { ALBEDO = vec3(0.5 + measured_height); }"
	diagnostic.code = code
	material.shader = diagnostic
	for inverted in [false, true]:
		material.set_shader_parameter("invert_height", inverted)
		material.set_shader_parameter("center_displacement", true)
		var centered := stats(await capture(viewport))
		material.set_shader_parameter("center_displacement", false)
		var inward := stats(await capture(viewport))
		# Decode the diagnostic's output according to the active renderer.
		check(absf(centered.y - 0.5) < 0.005, "neutral height accounts for strength and inversion " + str(inverted) + ": " + str(centered))
		# Four extrema contribute quantization error after sRGB8 readback.
		check(absf(centered.x - inward.x) < 0.007 and absf(centered.x - 0.05) < 0.007 and absf(inward.x - 0.05) < 0.007, "centering retains interior peak-to-trough detail " + str(inverted) + ": " + str(centered) + " vs " + str(inward))
	viewport.queue_free()
	await process_frame

func capture(viewport: SubViewport) -> Image:
	for i in range(4): await RenderingServer.frame_post_draw
	return viewport.get_texture().get_image()

func difference(a: Image, b: Image) -> float:
	var sum := 0.0
	for y in range(256):
		for x in range(256):
			var ca := a.get_pixel(x, y)
			var cb := b.get_pixel(x, y)
			sum += absf(ca.r - cb.r) + absf(ca.a - cb.a)
	return sum / 65536.0

func stats(image: Image) -> Vector2:
	var low := 1.0
	var high := 0.0
	var total := 0.0
	var compatibility := RenderingServer.get_current_rendering_method() == &"gl_compatibility"
	for y in range(64, 192):
		for x in range(64, 192):
			var pixel := image.get_pixel(x, y)
			var value := pixel.r if compatibility else pixel.srgb_to_linear().r
			low = minf(low, value)
			high = maxf(high, value)
			total += value
	return Vector2(high - low, total / (128 * 128))
