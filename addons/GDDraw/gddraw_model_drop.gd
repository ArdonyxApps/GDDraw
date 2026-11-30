@tool
extends RefCounted
## Resolve model resources without moving source files or editing shared meshes.
const EXTENSIONS := ["fbx", "glb", "gltf", "obj", "dae", "blend", "tscn", "scn", "mesh", "res", "tres"]
const GENERATE_TANGENTS := 8 # Import flag shared by FBX/glTF, unnamed in Godot 4.4.
const BlendModel := preload("res://addons/GDDraw/gddraw_blend_model.gd")

static func blend_source(data: Variant) -> String:
	var asset = extract(data)
	if asset is String and DirAccess.dir_exists_absolute(asset):
		var resolved := folder_model(asset)
		if not resolved.ok: return ""
		asset = resolved.path
	if asset is String and asset.get_extension().to_lower() == "blend":
		var path := ProjectSettings.localize_path(asset)
		if not path.begins_with("res://") or not ResourceLoader.exists(path, "PackedScene"): return path
	return ""

static func folder_model(path: String) -> Dictionary:
	var candidates := PackedStringArray()
	for file in DirAccess.get_files_at(path):
		if file.get_extension().to_lower() in ["fbx", "glb", "gltf", "obj", "dae", "blend", "tscn", "scn", "mesh"]:
			candidates.append(path.path_join(file))
			if candidates.size() > 1: return failure("This folder contains several model files. Drop the specific model file to import.")
	if candidates.is_empty(): return failure("This folder contains no supported model files.")
	return {"ok": true, "path": candidates[0]}

static func extract(data: Variant) -> Variant:
	if data is Mesh or data is PackedScene: return data
	if data is String:
		var path: String = data.strip_edges().replace("\\", "/")
		if DirAccess.dir_exists_absolute(path): return path
		return path if path.get_extension().to_lower() in EXTENSIONS else null
	if data is Array or data is PackedStringArray:
		for item in data:
			var found = extract(item)
			if found != null: return found
	if data is Dictionary:
		for key in ["resource", "mesh", "resource_path", "files", "paths", "path"]:
			if data.has(key):
				var found = extract(data[key])
				if found != null: return found
	return null

static func load_model(data: Variant) -> Dictionary:
	var blend := blend_source(data)
	if not blend.is_empty(): return BlendModel.materialize(BlendModel.read_model(blend))
	var asset = extract(data)
	var node: Node
	var path := ""
	if asset is String:
		if DirAccess.dir_exists_absolute(asset):
			var resolved := folder_model(asset)
			if not resolved.ok: return resolved
			asset = resolved.path
		path = ProjectSettings.localize_path(asset)
		if path.begins_with("res://") and ResourceLoader.exists(path):
			asset = ResourceLoader.load(path)
		elif path.get_extension().to_lower() in ["fbx", "glb", "gltf"]:
			var fbx := path.get_extension().to_lower() == "fbx"
			if not ClassDB.class_exists("FBXDocument" if fbx else "GLTFDocument"): return failure("This Godot build cannot import that model format.")
			var document = ClassDB.instantiate("FBXDocument" if fbx else "GLTFDocument")
			var state = ClassDB.instantiate("FBXState" if fbx else "GLTFState")
			if not document or not state: return failure("This Godot build cannot import that model format.")
			var error: int = document.append_from_file(ProjectSettings.globalize_path(path), state, GENERATE_TANGENTS)
			if error != OK: return failure("Could not read %s (error %d). Keep referenced textures and buffers alongside the model." % [path.get_file(), error])
			node = document.generate_scene(state)
			if node: node = convert_importer_meshes(node)
		else:
			return failure("Add this model to the Godot project's FileSystem first, then drag it into GDDraw. External file drops support FBX, GLB, and glTF directly.")
	if asset is PackedScene: node = asset.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)
	elif asset is Mesh:
		node = MeshInstance3D.new()
		node.mesh = asset
		node.name = asset.resource_name if not asset.resource_name.is_empty() else "Model"
	if not node is Node3D:
		if node: node.free()
		return failure("The dropped resource is not a 3D model or scene.")
	if not path.is_empty():
		node.name = path.get_file().get_basename().validate_node_name()
		node.set_meta("gddraw_model_source", path)
	return {"ok": true, "node": node, "path": path}

static func attach(node: Node3D, scene: Node, undo: Object = null) -> void:
	if undo:
		undo.create_action("Add model for GDDraw painting")
		undo.add_do_method(scene, "add_child", node, true)
		for owned in owner_targets(node): undo.add_do_property(owned, "owner", scene)
		undo.add_do_reference(node)
		undo.add_undo_method(scene, "remove_child", node)
		undo.commit_action()
	else:
		scene.add_child(node, true)
		set_owners(node, scene)

static func convert_importer_meshes(node: Node) -> Node:
	# Godot 4.4's FBX reader returns editor-only ImporterMeshInstance3D nodes.
	# Follow Godot's GLTFDocumentExtensionConvertImporterMesh conversion while
	# retaining child paths, transforms, materials, skins, and skeleton bindings.
	for child in node.get_children(): convert_importer_meshes(child)
	if not node.is_class("ImporterMeshInstance3D"): return node
	var replacement := MeshInstance3D.new()
	replacement.name = node.name
	replacement.transform = node.transform
	replacement.visible = node.visible
	replacement.skin = node.get_skin()
	replacement.skeleton = node.get_skeleton_path()
	var imported = node.get_mesh()
	if imported: replacement.mesh = imported.get_mesh()
	for key in node.get_meta_list(): replacement.set_meta(key, node.get_meta(key))
	if node.get_parent(): node.replace_by(replacement)
	else:
		for child in node.get_children():
			node.remove_child(child)
			replacement.add_child(child)
	node.free()
	return replacement

static func set_owners(node: Node, scene: Node) -> void:
	for owned in owner_targets(node): owned.owner = scene

static func owner_targets(node: Node) -> Array[Node]:
	var result: Array[Node] = [node]
	# Imported PackedScenes retain their instance boundary and source reference.
	# Runtime FBX/glTF hierarchies have no scene resource: serialize their nodes.
	if node.scene_file_path.is_empty():
		for child in node.get_children(): result.append_array(owner_targets(child))
	return result

static func failure(message: String) -> Dictionary:
	return {"ok": false, "message": message}
