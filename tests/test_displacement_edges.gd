extends SceneTree
const Edges := preload("res://addons/GDDraw/gddraw_displacement_edges.gd")
const SceneEdges := preload("res://addons/GDDraw/gddraw_displacement_edge_scene.gd")
const Adapter := preload("res://addons/GDDraw/gddraw_material_displacement.gd")
const Controller := preload("res://addons/GDDraw/gddraw_viewport_displacement.gd")
const Editor := preload("res://addons/GDDraw/gddraw_material_editor.gd")
var assertions := 0
var failures := 0

class CountingController extends Controller:
	var attempts := 0
	func _prepare_mesh_edges() -> Dictionary:
		attempts += 1
		return super._prepare_mesh_edges()

class History extends RefCounted:
	var history := UndoRedo.new()
	func create_action(label): history.create_action(label)
	func add_do_property(object, property, value): history.add_do_property(object, property, value)
	func add_undo_property(object, property, value): history.add_undo_property(object, property, value)
	func add_do_method(object, method, a, b = null):
		history.add_do_method(Callable(object, method).bind(a, b) if b != null else Callable(object, method).bind(a))
	func add_undo_method(object, method, a, b = null):
		history.add_undo_method(Callable(object, method).bind(a, b) if b != null else Callable(object, method).bind(a))
	func add_do_reference(object): history.add_do_reference(object)
	func commit_action(): history.commit_action()

func _initialize(): _run.call_deferred()
func check(ok: bool, message: String):
	assertions += 1
	if not ok:
		failures += 1
		push_error(message)

func _run():
	var plane := PlaneMesh.new()
	plane.size = Vector2(2, 2)
	plane.subdivide_width = 15
	plane.subdivide_depth = 15
	var original := plane.surface_get_arrays(0)
	var result := Edges.prepare(plane)
	check(result.ok, "plane prepares")
	if not result.ok:
		push_error(result.message)
		quit(1)
		return
	var output: Mesh = result.mesh
	check(output != plane and Edges.prepared(output) and not Edges.prepared(plane), "only independent copy is marked prepared")
	check(Edges.prepare(plane).mesh == output, "repeated preparation reuses live cache")
	check(Edges.prepare(output).mesh == output, "preparation is idempotent")
	var data: PackedFloat32Array = output.surface_get_arrays(0)[Mesh.ARRAY_CUSTOM0]
	var positions: PackedVector3Array = original[Mesh.ARRAY_VERTEX]
	var boundary_correct := true
	var interior_correct := false
	for i in positions.size():
		if absf(positions[i].x) > 0.999 or absf(positions[i].z) > 0.999:
			boundary_correct = boundary_correct and data[i * 2] == 0.0 and data[i * 2 + 1] == Edges.MARKER
		if positions[i].length() < 0.01: interior_correct = data[i * 2] > 0.45
	check(boundary_correct and interior_correct, "open boundary is fixed while interior retains distance")
	check(output.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] == original[Mesh.ARRAY_VERTEX], "positions are unchanged")
	check(output.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV] == original[Mesh.ARRAY_TEX_UV], "UV1 is unchanged")
	check(output.surface_get_arrays(0)[Mesh.ARRAY_NORMAL] == original[Mesh.ARRAY_NORMAL], "normals are unchanged")
	check(plane.surface_get_arrays(0) == original, "source arrays stay untouched")
	var box := BoxMesh.new()
	box.subdivide_width = 7
	box.subdivide_height = 7
	box.subdivide_depth = 7
	check_rims(box, "box")
	var cylinder := CylinderMesh.new()
	cylinder.radial_segments = 64
	cylinder.rings = 15
	check_rims(cylinder, "cylinder")
	var sphere := SphereMesh.new()
	sphere.radial_segments = 64
	sphere.rings = 32
	var sphere_result := Edges.prepare(sphere)
	check(sphere_result.ok, "sphere prepares with welded poles and UV seam")
	var sphere_data: PackedFloat32Array = sphere_result.mesh.surface_get_arrays(0)[Mesh.ARRAY_CUSTOM0]
	var free_vertices := 0
	for i in range(0, sphere_data.size(), 2):
		if sphere_data[i] > 0.03: free_vertices += 1
	check(free_vertices > sphere_data.size() / 4, "smooth sphere retains displacement over most of its surface")
	var custom := ArrayMesh.new()
	custom.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, output.surface_get_arrays(0), [], {}, Mesh.ARRAY_CUSTOM_RG_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	check(not Edges.prepare(custom).ok, "existing custom channel is rejected without overwriting")
	var attributes := original.duplicate(true)
	var colors := PackedColorArray()
	var uv2 := PackedVector2Array()
	for i in positions.size():
		colors.append(Color(0.2, 0.5, 0.8))
		uv2.append(Vector2(i * 0.01, 0.25))
	attributes[Mesh.ARRAY_COLOR] = colors
	attributes[Mesh.ARRAY_TEX_UV2] = uv2
	var attributed := ArrayMesh.new()
	attributed.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, attributes)
	var retained := Edges.prepare(attributed)
	check(retained.ok and retained.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV2] == attributed.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV2], "lightmap UV2 retained")
	check(retained.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR] == attributed.surface_get_arrays(0)[Mesh.ARRAY_COLOR], "vertex colors retained")
	var lod_mesh := ArrayMesh.new()
	lod_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, original, [], {1.0: original[Mesh.ARRAY_INDEX].slice(0, 6)})
	check(not Edges.prepare(lod_mesh).ok, "generated LODs rejected instead of silently discarded")
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	bones.resize(positions.size() * 4)
	weights.resize(positions.size() * 4)
	for i in positions.size(): weights[i * 4] = 1.0
	var skinned_arrays := original.duplicate(true)
	skinned_arrays[Mesh.ARRAY_BONES] = bones
	skinned_arrays[Mesh.ARRAY_WEIGHTS] = weights
	var skinned := ArrayMesh.new()
	skinned.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, skinned_arrays)
	check(not Edges.prepare(skinned).ok, "skinning data rejected rather than lost")
	var blended := ArrayMesh.new()
	blended.add_blend_shape("Expression")
	check(not Edges.prepare(blended).ok, "blend shapes rejected rather than lost")
	var changing := PlaneMesh.new()
	var cached := Edges.prepare(changing)
	changing.size = Vector2(3, 3)
	check(Edges.prepare(changing).mesh != cached.mesh, "source changes invalidate cached preparation")
	var material := StandardMaterial3D.new()
	var image := Image.create_empty(8, 8, false, Image.FORMAT_RF)
	image.fill(Color(0.2, 0.2, 0.2))
	material.heightmap_enabled = true
	material.heightmap_texture = ImageTexture.create_from_image(image)
	material.heightmap_scale = 16.0
	var settings := {"enabled": true, "amount": 0.15, "midlevel": 1.0, "preserve_edges": true, "edge_width": 0.05, "center_displacement": false}
	Adapter.attach(material, settings)
	var shader := Adapter.output(material)
	check(Adapter.settings(Adapter.standard(shader)) == settings, "saved controls round trip through generated shader")
	check(not Adapter.valid_settings({"enabled": true, "amount": 0.1, "midlevel": 1.0, "preserve_edges": "yes"}), "invalid edge flag rejected")
	check(not Adapter.valid_settings({"enabled": true, "amount": 0.1, "midlevel": 1.0, "edge_width": NAN}), "invalid width rejected")
	var legacy := shader.duplicate()
	legacy.set_meta(Adapter.VERSION, 3)
	legacy.shader = Adapter._shader_variant(material, 3)
	check(Adapter.standard(legacy) != null and not Adapter.settings(Adapter.standard(legacy)).get("preserve_edges", false), "legacy v3 shader remains readable without enabling protection")
	var editor := Editor.new()
	root.add_child(editor)
	editor._populate_import({"material": material, "name": "Protected", "labels": {}, "message": ""})
	check(editor.displacement_controls.preserve_edges.button_pressed and is_equal_approx(editor.displacement_controls.edge_width.value, 5.0), "editor restores controls")
	check(Adapter.settings(editor.material()) == settings, "editor saves controls")
	editor.reset_session()
	check(not editor.displacement_controls.preserve_edges.button_pressed and is_equal_approx(editor.displacement_controls.edge_width.value, 3.0), "new dialog clears protection settings")
	editor.queue_free()
	var scene := Node3D.new()
	root.add_child(scene)
	var instance := MeshInstance3D.new()
	instance.mesh = plane
	instance.material_override = shader
	scene.add_child(instance)
	instance.owner = scene
	var shared := MeshInstance3D.new()
	shared.mesh = plane
	scene.add_child(shared)
	shared.owner = scene
	var plan := SceneEdges.plan([instance], scene)
	var history := History.new()
	SceneEdges.apply(plan, history)
	check(Edges.prepared(instance.mesh) and shared.mesh == plane and instance.material_override == shader, "scene preparation only replaces selected mesh, retaining material")
	history.history.undo()
	check(instance.mesh == plane, "undo restores original resource")
	history.history.redo()
	check(Edges.prepared(instance.mesh), "redo restores prepared copy")
	var viewport_instance := MeshInstance3D.new()
	viewport_instance.mesh = plane
	scene.add_child(viewport_instance)
	var controller := Controller.new()
	viewport_instance.add_child(controller)
	controller.configure(viewport_instance, material, PackedInt32Array([0]), true)
	check(Edges.prepared(viewport_instance.mesh) and plane.surface_get_arrays(0) == original, "viewport uses private prepared geometry")
	check(controller.preparation_status().label == "Preview prepared only", "controller reports private preparation distinctly")
	controller.set_enabled(false)
	check(viewport_instance.mesh == plane, "disabling viewport displacement restores unprepared mesh")
	viewport_instance.queue_free()
	var unsupported_instance := MeshInstance3D.new()
	unsupported_instance.mesh = custom
	scene.add_child(unsupported_instance)
	var unsupported_controller := CountingController.new()
	unsupported_instance.add_child(unsupported_controller)
	unsupported_controller.configure(unsupported_instance, material, PackedInt32Array([0]), true)
	for update in 8: unsupported_controller.refresh()
	check(unsupported_controller.attempts == 1 and unsupported_instance.mesh == custom, "unsupported mesh preparation is attempted only once across texture refreshes")
	check(unsupported_controller.preparation_status().label == "Preparation failed" and unsupported_controller.preparation_status().message.contains("CUSTOM0"), "failed preview preparation exposes the actual reason")
	check(unsupported_controller._shader.get_shader_parameter("amount") == 0.0, "failed preparation explicitly suppresses protected displacement")
	custom.emit_changed()
	unsupported_controller.refresh()
	check(unsupported_controller.attempts == 2, "geometry changes allow a fresh preparation attempt")
	unsupported_instance.queue_free()
	var rig_preview := MeshInstance3D.new()
	rig_preview.mesh = plane
	scene.add_child(rig_preview)
	var rig_controller := Controller.new()
	rig_preview.add_child(rig_controller)
	rig_controller.preparation_block_reason = "GDDraw does not currently support Preserve edges for rigged meshes."
	var rig_material := StandardMaterial3D.new()
	rig_controller.configure(rig_preview, rig_material, PackedInt32Array([0]), true)
	check(rig_controller.preparation_status().label.is_empty(), "ordinary rigged texture painting has no preparation warning")
	rig_material.heightmap_enabled = true
	rig_material.heightmap_texture = material.heightmap_texture
	Adapter.attach(rig_material, Adapter.settings(material))
	rig_controller.refresh()
	check(rig_controller.preparation_status().label == "Protected displacement unavailable", "rigged protection is a capability warning rather than a failed operation")
	check(rig_controller._shader.get_shader_parameter("amount") == 0.0, "unsupported rigged protection remains suppressed")
	rig_controller.set_enabled(false)
	check(rig_controller.preparation_status().label == "Protected displacement unavailable", "display-only toggle does not hide a saved material limitation")
	Adapter.attach(rig_material, {})
	check(rig_controller.preparation_status().label.is_empty(), "removing protected displacement clears the rig warning")
	rig_preview.queue_free()
	var csg := CSGCylinder3D.new()
	csg.name = "Cylinder"
	csg.sides = 32
	csg.material = shader
	scene.add_child(csg)
	csg.owner = scene
	await process_frame
	await physics_frame
	var csg_plan := SceneEdges.plan([csg], scene)
	check(csg_plan.ok and csg_plan.bakes == 1, "CSG root can be prepared as a static copy")
	if csg_plan.ok:
		var copies := SceneEdges.apply(csg_plan, history)
		check(not csg.visible and copies[0].owner == scene and Edges.prepared(copies[0].mesh), "CSG copy owned by scene and original retained hidden")
		history.history.undo()
		check(csg.visible and not copies[0].is_inside_tree(), "CSG undo restores original and removes copy")
		history.history.redo()
		check(not csg.visible and copies[0].is_inside_tree(), "CSG redo restores copy")
	var packed := PackedScene.new()
	check(packed.pack(scene) == OK and ResourceSaver.save(packed, "res://edge-scene.tscn") == OK, "prepared scene saved with embedded mesh data and shader")
	var reloaded: PackedScene = ResourceLoader.load("res://edge-scene.tscn", "PackedScene", ResourceLoader.CACHE_MODE_IGNORE)
	var reopened := reloaded.instantiate()
	check(Edges.prepared(reopened.get_child(0).mesh), "edge preparation metadata persists")
	check(reopened.get_child(0).mesh.surface_get_arrays(0)[Mesh.ARRAY_CUSTOM0] == instance.mesh.surface_get_arrays(0)[Mesh.ARRAY_CUSTOM0], "edge vertex data persists")
	check(reopened.get_child(0).material_override.shader.code.contains("CUSTOM0"), "shader is embedded and portable")
	reopened.free()
	if DisplayServer.get_name() != "headless":
		await render_edges(box)
		await render_edges(cylinder)
	history.history.clear_history()
	history.history.free()
	scene.queue_free()
	await process_frame
	print("Displacement edges: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)

func check_rims(mesh: Mesh, label: String):
	var result := Edges.prepare(mesh)
	check(result.ok, label + " prepares")
	if not result.ok: return
	var arrays: Array = result.mesh.surface_get_arrays(0)
	var data: PackedFloat32Array = arrays[Mesh.ARRAY_CUSTOM0]
	var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var valid := true
	var interior := false
	for i in positions.size():
		var p := positions[i]
		var boundary: bool
		if label == "box":
			var edge_axes := int(absf(p.x) > 0.499) + int(absf(p.y) > 0.499) + int(absf(p.z) > 0.499)
			boundary = edge_axes >= 2
		else:
			boundary = absf(p.y) > 0.999 and Vector2(p.x, p.z).length() > 0.499
		if boundary and data[i * 2] != 0.0: valid = false
		if not boundary and data[i * 2] > 0.03: interior = true
	check(valid, label + " all copies of rim vertices stay fixed")
	check(interior, label + " interior still displaces")

func render_edges(shape: Mesh):
	var viewport := SubViewport.new()
	viewport.size = Vector2i(256, 256)
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var mesh := MeshInstance3D.new()
	mesh.mesh = Edges.prepare(shape).mesh
	viewport.add_child(mesh)
	var camera := Camera3D.new()
	camera.position = Vector3(2, 1.5, 3)
	viewport.add_child(camera)
	camera.look_at(Vector3.ZERO)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 2.8 if shape is CylinderMesh else 1.8
	var source := StandardMaterial3D.new()
	source.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	source.heightmap_enabled = true
	source.heightmap_scale = 16
	var height := Image.create_empty(8, 8, false, Image.FORMAT_RF)
	height.fill(Color(0.2, 0, 0))
	source.heightmap_texture = ImageTexture.create_from_image(height)
	Adapter.attach(source, {"enabled": true, "amount": 0.15, "midlevel": 1.0, "preserve_edges": true, "edge_width": 0.2})
	var material := Adapter.output(source)
	mesh.material_override = material
	material.set_shader_parameter("amount", 0.0)
	var baseline := await capture(viewport)
	material.set_shader_parameter("amount", 0.15)
	var protected := await capture(viewport)
	material.set_shader_parameter("preserve_edges", false)
	var unprotected := await capture(viewport)
	var holes := PackedInt32Array([0, 0])
	for y in range(256):
		for x in range(256):
			if baseline.get_pixel(x, y).a > 0.99:
				# Smooth cylinder sides may shrink between fixed rims. Exclude the
				# outer silhouette there; it is intentional displacement, not a hole.
				var interior := true
				if shape is CylinderMesh:
					for delta in [Vector2i(20, 0), Vector2i(-20, 0), Vector2i(0, 20), Vector2i(0, -20)]:
						var p: Vector2i = Vector2i(x, y) + delta
						if p.x < 0 or p.y < 0 or p.x >= 256 or p.y >= 256 or baseline.get_pixelv(p).a < 0.99: interior = false
				if interior and protected.get_pixel(x, y).a < 0.5: holes[0] += 1
				if unprotected.get_pixel(x, y).a < 0.5: holes[1] += 1
	check(holes[1] > 100, "GPU regression reproduces unprotected gaps: " + str(holes[1]))
	check(holes[0] < 10 and holes[0] < holes[1], "GPU edge protection closes silhouette gaps: " + str(holes[0]))
	check(top_pixel(protected) == top_pixel(baseline), "GPU protected upper rim stays at its original position")
	protected.save_png("res://edge-" + shape.get_class() + "-protected.png")
	unprotected.save_png("res://edge-" + shape.get_class() + "-unprotected.png")
	viewport.queue_free()
	await process_frame

func capture(viewport: SubViewport) -> Image:
	for i in range(4): await RenderingServer.frame_post_draw
	return viewport.get_texture().get_image()

func top_pixel(image: Image) -> int:
	for y in range(image.get_height()):
		for x in range(image.get_width()):
			if image.get_pixel(x, y).a > 0.99: return y
	return -1
