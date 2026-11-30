extends SceneTree
const Surface := preload("res://addons/GDDraw/gddraw_3d_surface_target.gd")
const TextureSession := preload("res://addons/GDDraw/gddraw_3d_texture_session.gd")
const Discovery := preload("res://addons/GDDraw/gddraw_3d_layer_discovery.gd")
const Coordinator := preload("res://addons/GDDraw/gddraw_3d_layer_coordinator.gd")
const Adapter := preload("res://addons/GDDraw/gddraw_material_displacement.gd")
const Library := preload("res://addons/GDDraw/gddraw_material_library.gd")
const MaterialPanel := preload("res://addons/GDDraw/gddraw_material_panel.gd")
var assertions := 0
var failures := 0

class Settings extends RefCounted:
	var folder: String
	func get_project_metadata(_section, key, fallback): return folder if key == "material_directory" else fallback
	func set_project_metadata(_section, _key, _value): pass

func _initialize(): _run.call_deferred()
func check(condition: bool, message: String):
	assertions += 1
	if not condition:
		failures += 1
		push_error(message)
func image(color: Color) -> Image:
	var result := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
	result.fill(color)
	return result
func mesh_node(mesh: Mesh, material: Material, wide: bool) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	if wide: node.material_override = material
	else: node.set_surface_override_material(0, material)
	root.add_child(node)
	return node

func _run() -> void:
	for wide in [true, false]: shared_material(wide)
	mesh_resource_material()
	multiple_surfaces()
	displacement_material()
	await csg_material()
	await empty_library()
	print("Material assignment: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)

func shared_material(wide: bool) -> void:
	var original := StandardMaterial3D.new()
	var old := ImageTexture.create_from_image(image(Color.RED))
	var replacement := ImageTexture.create_from_image(image(Color.BLUE))
	original.albedo_texture = old
	original.roughness = 0.37
	original.metallic = 0.81
	original.uv1_scale = Vector3(2, 3, 1)
	original.cull_mode = BaseMaterial3D.CULL_DISABLED
	var first := mesh_node(BoxMesh.new(), original, wide)
	var second := mesh_node(first.mesh, original, wide)
	var target := Surface.new()
	check(target.inspect(first).status == "ok" and target.select_material(0).status == "ok", "shared material target opens")
	check(target.assign_texture(null, replacement), "PNG assignment succeeds")
	var active := first.get_active_material(0) as StandardMaterial3D
	check(active != original and active.albedo_texture == replacement, "replacement is the effective visible material")
	check(second.get_active_material(0) == original and original.albedo_texture == old, "other instance and original material retain original texture")
	check(active.roughness == original.roughness and active.metallic == original.metallic and active.uv1_scale == original.uv1_scale and active.cull_mode == original.cull_mode, "replacement preserves surface settings")
	check(active.resource_local_to_scene and target.material == active, "session uses independent scene-local replacement")
	if wide: check(first.get_surface_override_material(0) == null, "mesh-wide save creates no masked surface override")
	target.release()
	first.free()
	second.free()

func mesh_resource_material() -> void:
	var original := StandardMaterial3D.new()
	original.albedo_texture = ImageTexture.create_from_image(image(Color.RED))
	var mesh := BoxMesh.new()
	mesh.material = original
	var first := mesh_node(mesh, null, false)
	var other := mesh_node(mesh, null, false)
	var target := Surface.new()
	target.inspect(first)
	target.select_material(0)
	var next := ImageTexture.create_from_image(image(Color.BLUE))
	check(target.assign_texture(null, next) and first.get_active_material(0).albedo_texture == next, "mesh resource material becomes a visible per-instance override")
	check(mesh.material == original and other.get_active_material(0) == original, "shared mesh resource and other instance stay intact")
	target.release()
	first.free()
	other.free()

func multiple_surfaces() -> void:
	var mesh := ArrayMesh.new()
	for slot in 2: mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, BoxMesh.new().surface_get_arrays(0))
	var original := StandardMaterial3D.new()
	original.albedo_texture = ImageTexture.create_from_image(image(Color.RED))
	var source := mesh_node(mesh, original, true)
	var other := mesh_node(mesh, original, true)
	var session := TextureSession.new()
	check(session.begin_from_mesh(source, null).status == "ok", "multi-surface override opens")
	var old_baseline: PackedByteArray = session.baseline_image.get_data()
	var old_path := session.texture_path
	var path := "res://assignment/run_%d/new.png" % Time.get_ticks_usec()
	var written := session.write_image_as(image(Color.BLUE), path)
	check(written.status == "ok", "PNG can be written independently of scene assignment")
	var next := ImageTexture.create_from_image(written.image)
	var rejected := session.assign_saved_image_as(written.image, path, next, null)
	check(rejected.status == "error" and rejected.file_saved and rejected.assignment_failed and rejected.message.contains("every surface"), "partial mesh-wide assignment reports a useful error without claiming success")
	check(source.material_override == original and source.get_surface_override_material(0) == null and source.get_surface_override_material(1) == null, "rejected assignment changes no surface")
	check(session.texture_path == old_path and session.baseline_image.get_data() == old_baseline, "rejected assignment preserves active session and baseline")
	var coordinator := Coordinator.new()
	check(coordinator.begin(Discovery.new().discover([source], Discovery.Scope.SELECTED_HIERARCHY), null).status == "ok", "hierarchy import includes every affected surface")
	var target = coordinator.layer_session.get_active_target()
	check(coordinator.assign_target_texture(target.target_id, written.image, path, next, null).status == "ok", "reviewed hierarchy assigns shared target safely")
	check(source.get_active_material(0).albedo_texture == next and source.get_active_material(1).albedo_texture == next and other.material_override == original, "whole-target assignment updates reviewed slots while retaining other instance")
	coordinator.clear()
	session.clear()
	source.free()
	other.free()

func displacement_material() -> void:
	var standard := StandardMaterial3D.new()
	standard.albedo_texture = ImageTexture.create_from_image(image(Color.RED))
	Adapter.HeightMap.configure(standard, ImageTexture.create_from_image(image(Color(0.7, 0.7, 0.7))))
	var settings := {"enabled": true, "amount": 0.12, "midlevel": 1.0, "preserve_edges": true}
	Adapter.attach(standard, settings)
	var original := Adapter.output(standard)
	var first := mesh_node(BoxMesh.new(), original, true)
	var other := mesh_node(first.mesh, original, true)
	var target := Surface.new()
	target.inspect(first)
	target.select_material(0)
	var next := ImageTexture.create_from_image(image(Color.BLUE))
	check(target.assign_texture(null, next) and first.get_active_material(0) is ShaderMaterial, "PNG save preserves generated displacement material")
	var assigned := Adapter.standard(first.get_active_material(0))
	check(assigned.albedo_texture == next and Adapter.settings(assigned) == settings and assigned.heightmap_texture == standard.heightmap_texture, "displacement parameters and height texture survive replacement")
	check(other.material_override == original and Adapter.standard(original).albedo_texture == standard.albedo_texture, "shared displacement resource remains unchanged")
	target.release()
	first.free()
	other.free()

func csg_material() -> void:
	var first := CSGBox3D.new()
	var second := CSGBox3D.new()
	var original := StandardMaterial3D.new()
	original.albedo_texture = ImageTexture.create_from_image(image(Color.RED))
	first.material = original
	second.material = original
	root.add_child(first)
	root.add_child(second)
	await physics_frame
	await process_frame
	var target := Surface.new()
	check(target.inspect(first).status == "ok" and target.select_material(0).status == "ok", "CSG target opens")
	var next := ImageTexture.create_from_image(image(Color.BLUE))
	check(target.assign_texture(null, next) and first.material.albedo_texture == next and second.material == original, "CSG replacement retains independent material assignment")
	target.release()
	first.free()
	second.free()

func empty_library() -> void:
	var folder := "res://empty_catalog/run_%d" % Time.get_ticks_usec()
	var library := Library.new()
	library.scan(folder)
	check(library.entries.is_empty(), "missing project library adds no packaged materials or generated presets")
	var panel := MaterialPanel.new()
	panel.references = panel.References.new(folder.path_join("references.json"))
	var settings := Settings.new()
	settings.folder = folder
	root.add_child(panel)
	panel.configure(settings)
	check(panel.library.entries.is_empty() and panel.chosen.is_empty() and panel.grid.entries.is_empty(), "fresh project material panel starts empty")
	panel.editor.open_new()
	check(panel.editor.visible and panel.editor.textures.is_empty(), "empty library still opens material creation")
	panel.editor.hide()
	var choice := {"name": "User material", "source": Library.Source.create(Color.RED)}
	var saved := Library.save_new(choice, folder)
	check(saved.ok, "first user material saves")
	panel._select_saved(choice, saved.path)
	check(panel.library.entries.size() == 1 and panel.grid.selected_index == 0 and panel.chosen.path == saved.path, "first saved material becomes the only library entry")
	panel.queue_free()
	await process_frame
