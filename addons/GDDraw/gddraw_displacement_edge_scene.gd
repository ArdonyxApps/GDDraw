@tool
extends RefCounted
## Explicit, undoable scene preparation; never modifies a shared source mesh.
const Edges := preload("res://addons/GDDraw/gddraw_displacement_edges.gd")

static func plan(nodes: Array, scene: Node) -> Dictionary:
	var captured := capture(nodes, scene)
	if not captured.ok: return captured
	return finish(captured)

static func capture(nodes: Array, scene: Node) -> Dictionary:
	var changes: Array[Dictionary] = []
	var bakes := 0
	for node in nodes:
		if not node is MeshInstance3D and not node is CSGShape3D: continue
		if not scene or (node != scene and not scene.is_ancestor_of(node)):
			return {"ok": false, "message": "Select a mesh in the edited scene."}
		var mesh: Mesh
		if node is MeshInstance3D:
			if node.skin: return {"ok": false, "message": "Skinned meshes are not supported by static edge preparation."}
			mesh = node.mesh
		else:
			if node == scene or not node.is_root_shape():
				return {"ok": false, "message": "Select a complete CSG root below the scene root. Individual boolean operands cannot be prepared independently."}
			mesh = node.bake_static_mesh()
			bakes += 1
		if not mesh: return {"ok": false, "message": str(node.name) + ": No mesh is available."}
		changes.append({"node": node, "before": mesh, "mesh": mesh, "csg": node is CSGShape3D})
	if changes.is_empty(): return {"ok": false, "message": "Select a static MeshInstance3D or a CSG root in the Godot scene tree."}
	return {"ok": true, "changes": changes, "bakes": bakes, "scene": scene}

static func finish(captured: Dictionary, subdivisions: Array = []) -> Dictionary:
	var changes: Array[Dictionary] = []
	for i in captured.changes.size():
		var change: Dictionary = captured.changes[i].duplicate()
		if not is_instance_valid(change.node): return {"ok": false, "message": "The selected object no longer exists."}
		var mesh: Mesh = change.before
		if not subdivisions.is_empty():
			mesh = preload("res://addons/GDDraw/gddraw_displacement_subdivision.gd").build(mesh, subdivisions[i])
		var result := Edges.prepare(mesh)
		if not result.ok: return {"ok": false, "message": str(change.node.name) + ": " + result.message}
		change.mesh = result.mesh
		changes.append(change)
	var output := captured.duplicate()
	output.changes = changes
	return output

static func apply(plan_data: Dictionary, undo: Object, refresh := Callable()) -> Array[Node]:
	var selected: Array[Node] = []
	undo.create_action("Prepare displacement edges")
	for change in plan_data.changes:
		var source: Node3D = change.node
		if not change.csg:
			undo.add_do_property(source, "mesh", change.mesh)
			undo.add_undo_property(source, "mesh", change.before)
			selected.append(source)
			if refresh.is_valid():
				undo.add_do_method(refresh.get_object(), refresh.get_method(), source, source)
				undo.add_undo_method(refresh.get_object(), refresh.get_method(), source, source)
			continue
		var copy := MeshInstance3D.new()
		copy.name = str(source.name) + "_Edges"
		copy.mesh = change.mesh
		copy.transform = source.transform
		# Keep rendering behavior; collision remains on the retained CSG original.
		for property in ["layers", "cast_shadow", "extra_cull_margin", "gi_mode", "material_override", "material_overlay", "transparency", "visibility_range_begin", "visibility_range_end", "visibility_range_begin_margin", "visibility_range_end_margin", "visibility_range_fade_mode"]:
			copy.set(property, source.get(property))
		copy.visible = source.visible
		undo.add_do_method(source.get_parent(), "add_child", copy, true)
		undo.add_do_property(copy, "owner", plan_data.scene)
		undo.add_do_property(source, "visible", false)
		undo.add_do_reference(copy)
		undo.add_undo_method(source.get_parent(), "remove_child", copy)
		undo.add_undo_property(source, "visible", source.visible)
		selected.append(copy)
		if refresh.is_valid():
			# Live CSG painting addresses the whole generated surface. Keep that
			# material on the static copy so rebinding can retain the same artwork.
			copy.material_override = source.call("get_material")
			undo.add_do_method(refresh.get_object(), refresh.get_method(), source, copy)
			undo.add_undo_method(refresh.get_object(), refresh.get_method(), copy, source)
	undo.commit_action()
	return selected
