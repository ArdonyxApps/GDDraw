@tool
extends "res://addons/GDDraw/editor_integration/gddraw_sprite_creator.gd"
## Shared primitive construction for scene additions and standalone scene files.
enum Kind { CSG, MESH }
enum Destination { CURRENT_SCENE, NEW_SCENE }
enum Shape { BOX, SPHERE, CYLINDER, PLANE, CAPSULE, PRISM, QUAD, TORUS }
const RESOLUTIONS := [128, 256, 512, 1024, 2048]
const DETAILS := [16, 32, 64]
const LABELS := ["Box", "Sphere", "Cylinder", "Plane", "Capsule", "Prism", "Quad", "Torus"]
const CSG_SHAPES := [Shape.BOX, Shape.SPHERE, Shape.CYLINDER]
const MESH_SHAPES := [Shape.BOX, Shape.CAPSULE, Shape.CYLINDER, Shape.PLANE, Shape.PRISM, Shape.QUAD, Shape.SPHERE, Shape.TORUS]

static func shapes_for(kind: int) -> Array:
	if kind == Kind.CSG: return CSG_SHAPES
	if kind == Kind.MESH: return MESH_SHAPES
	return []

func validate_primitive(root: Node, folder: String, options: Dictionary) -> Dictionary:
	var destination := int(options.get("destination", Destination.CURRENT_SCENE))
	if destination not in [Destination.CURRENT_SCENE, Destination.NEW_SCENE]:
		return _make_result(false, "Choose a scene destination.")
	if destination == Destination.CURRENT_SCENE and (not is_instance_valid(root) or not root is Node3D):
		return _make_result(false, "Open a 3D scene, or choose Create new scene.")
	return _validate_settings(folder, options)

func _validate_settings(folder: String, options: Dictionary) -> Dictionary:
	var kind := int(options.get("kind", -1))
	var shape := int(options.get("shape", -1))
	if shape not in shapes_for(kind):
		return _make_result(false, "Choose a supported primitive shape.")
	if int(options.get("resolution", 0)) not in RESOLUTIONS or int(options.get("detail", 0)) not in DETAILS:
		return _make_result(false, "Choose a supported texture resolution and mesh detail.")
	if not StoragePaths.is_writable_project_path(StoragePaths.normalize_path(folder)):
		return _make_result(false, "Choose an image folder inside the project, outside addons/GDDraw.")
	return _make_result(true, "Ready to create and open in GDDraw.")

func create_primitive_for_context(plugin: EditorPlugin, root: Node, undo: Object, selection: Object, folder: String, options: Dictionary) -> Dictionary:
	if int(options.get("destination", Destination.CURRENT_SCENE)) != Destination.CURRENT_SCENE:
		return _make_result(false, "Use scene creation for a new scene destination.")
	var validation := validate_primitive(root, folder, options)
	if not validation.success: return validation
	if not undo: return _make_result(false, "Editor undo/redo is not available.")
	var result := _build_primitive(plugin, folder, options)
	if not result.success: return result
	var node: Node3D = result.node
	node.name = _make_unique_node_name(root, str(node.name))
	undo.create_action("Create GDDraw %s" % node.name)
	undo.add_do_method(root, "add_child", node)
	undo.add_do_method(node, "set_owner", root)
	if selection:
		undo.add_do_method(selection, "clear")
		undo.add_do_method(selection, "add_node", node)
	undo.add_do_reference(node)
	if selection: undo.add_undo_method(selection, "remove_node", node)
	undo.add_undo_method(root, "remove_child", node)
	undo.commit_action()
	return result

func validate_scene_path(path: String) -> Dictionary:
	path = StoragePaths.normalize_path(path)
	if not StoragePaths.is_writable_project_path(path) or path.get_extension().to_lower() != "tscn":
		return _make_result(false, "Choose a .tscn location inside the project, outside addons/GDDraw.")
	if FileAccess.file_exists(path):
		return _make_result(false, "That scene already exists. Choose a new filename.")
	if not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(path.get_base_dir())):
		return _make_result(false, "Choose an existing scene folder.")
	return _make_result(true, "Ready to create a new scene.")

func create_scene_file(plugin: EditorPlugin, path: String, folder: String, options: Dictionary) -> Dictionary:
	path = StoragePaths.normalize_path(path)
	var validation := validate_scene_path(path)
	if not validation.success: return validation
	validation = _validate_settings(folder, options)
	if not validation.success: return validation
	var result := _build_primitive(plugin, folder, options)
	if not result.success: return result
	var scene := Node3D.new()
	scene.name = path.get_file().get_basename().to_pascal_case().validate_node_name()
	if str(scene.name).is_empty(): scene.name = "GDDrawObject"
	var node: Node3D = result.node
	scene.add_child(node)
	node.owner = scene
	var packed := PackedScene.new()
	var error := packed.pack(scene)
	if error == OK: error = ResourceSaver.save(packed, path)
	var node_path := scene.get_path_to(node)
	scene.free()
	if error != OK:
		# Both paths were unused before this operation; only remove our own output.
		if FileAccess.file_exists(path): DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		DirAccess.remove_absolute(ProjectSettings.globalize_path(result.texture_path))
		return _make_result(false, "Could not save the new scene. Error: " + str(error))
	return {SUCCESS: true, MESSAGE: "Created a new painting scene.", "scene_path": path, "node_path": node_path, TEXTURE_PATH: result.texture_path, TEXTURE: result.texture}

func _build_primitive(plugin: EditorPlugin, folder: String, options: Dictionary) -> Dictionary:
	var resolution := int(options.resolution)
	var image := Image.create_empty(resolution, resolution, false, Image.FORMAT_RGBA8)
	image.fill(Color.WHITE)
	var shape := int(options.shape)
	var detail := int(options.detail)
	var is_csg := int(options.kind) == Kind.CSG
	var destination := StoragePaths.normalize_path(folder)
	var error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(destination))
	if error != OK: return _make_result(false, "Could not create the image folder. Error: " + str(error))
	var path := _make_unique_texture_path(destination, ("csg_" if is_csg else "mesh_") + str(LABELS[shape]).to_lower())
	error = image.save_png(path)
	if error != OK:
		if FileAccess.file_exists(path): DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		return _make_result(false, "Could not save the primitive's texture. Error: " + str(error))
	var texture := _make_path_backed_texture(plugin, image, path)
	var material := StandardMaterial3D.new()
	material.resource_name = "GDDraw %s Material" % LABELS[shape]
	material.resource_local_to_scene = true
	material.albedo_texture = texture
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	if shape in [Shape.PLANE, Shape.QUAD]: material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var node: Node3D
	if is_csg:
		var csg := _make_csg_node(shape)
		var config: Dictionary = _SHAPE_CONFIGS[shape]
		csg.name = config.node_name
		material.uv1_scale = config.uv_scale
		material.uv1_offset = config.uv_offset
		csg.set_material(material)
		if csg is CSGSphere3D:
			csg.radial_segments = detail * 2
			csg.rings = detail
		elif csg is CSGCylinder3D: csg.sides = detail * 2
		node = csg
	else:
		var instance := MeshInstance3D.new()
		instance.name = "GDDrawMesh" + str(LABELS[shape])
		instance.mesh = make_mesh(shape, detail)
		instance.material_override = material
		node = instance
	return {SUCCESS: true, MESSAGE: "Created %s." % node.name, NODE: node, MATERIAL: material, TEXTURE: texture, TEXTURE_PATH: path}

static func make_mesh(shape: int, detail: int) -> PrimitiveMesh:
	if detail not in DETAILS: return null
	var mesh: PrimitiveMesh
	match shape:
		Shape.BOX:
			var box := BoxMesh.new()
			box.subdivide_width = detail - 1
			box.subdivide_height = detail - 1
			box.subdivide_depth = detail - 1
			mesh = box
		Shape.SPHERE:
			var sphere := SphereMesh.new()
			sphere.radial_segments = detail * 2
			sphere.rings = detail
			mesh = sphere
		Shape.CYLINDER:
			var cylinder := CylinderMesh.new()
			cylinder.radial_segments = detail * 2
			cylinder.rings = detail - 1
			mesh = cylinder
		Shape.PLANE:
			var plane := PlaneMesh.new()
			plane.subdivide_width = detail - 1
			plane.subdivide_depth = detail - 1
			mesh = plane
		Shape.CAPSULE:
			var capsule := CapsuleMesh.new()
			capsule.radial_segments = detail * 2
			capsule.rings = detail
			mesh = capsule
		Shape.PRISM:
			var prism := PrismMesh.new()
			prism.subdivide_width = detail - 1
			prism.subdivide_height = detail - 1
			prism.subdivide_depth = detail - 1
			mesh = prism
		Shape.QUAD:
			var quad := QuadMesh.new()
			quad.subdivide_width = detail - 1
			quad.subdivide_depth = detail - 1
			mesh = quad
		Shape.TORUS:
			var torus := TorusMesh.new()
			torus.rings = detail * 2
			torus.ring_segments = detail
			mesh = torus
	if mesh: mesh.resource_local_to_scene = true
	return mesh
