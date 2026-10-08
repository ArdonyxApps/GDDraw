extends SceneTree
const Subdivision := preload("res://addons/GDDraw/gddraw_displacement_subdivision.gd")
const Edges := preload("res://addons/GDDraw/gddraw_displacement_edges.gd")
const SceneEdges := preload("res://addons/GDDraw/gddraw_displacement_edge_scene.gd")
const Dialog := preload("res://addons/GDDraw/gddraw_displacement_prepare_dialog.gd")
var failures := 0
var assertions := 0

class History extends RefCounted:
	var history := UndoRedo.new()
	func create_action(label): history.create_action(label)
	func add_do_property(object, property, value): history.add_do_property(object, property, value)
	func add_undo_property(object, property, value): history.add_undo_property(object, property, value)
	func commit_action(): history.commit_action()

func _initialize(): _run.call_deferred()
func check(ok: bool, message: String):
	assertions += 1
	if not ok:
		failures += 1
		push_error(message)

func _run():
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	var source := box.surface_get_arrays(0)
	var refined := refine(box, 16)
	if not refined:
		quit(1)
		return
	check(box.surface_get_arrays(0) == source, "source geometry is untouched")
	check(refined.get_aabb().is_equal_approx(box.get_aabb()), "subdivision preserves exact box shape")
	check_topology(refined, box, 16)
	var protected := Edges.prepare(refined)
	check(protected.ok, "subdivided box prepares")
	var arrays: Array = protected.mesh.surface_get_arrays(0)
	var free_by_face := {}
	for i in arrays[Mesh.ARRAY_VERTEX].size():
		if arrays[Mesh.ARRAY_CUSTOM0][i * 2] > 0.03:
			free_by_face[arrays[Mesh.ARRAY_NORMAL][i]] = true
	check(free_by_face.size() == 6, "all six box faces have movable interior vertices")
	var again := Subdivision.compute(Subdivision.snapshot(protected.mesh), 16)
	check(again.ok and again.triangles == arrays[Mesh.ARRAY_INDEX].size() / 3, "re-preparing at same density adds no geometry")
	var from_prepared := Subdivision.build(protected.mesh, again)
	check(not Edges.prepared(from_prepared) and Edges.prepare(from_prepared).ok, "old protection is recalculated after subdivision")
	var cylinder := CylinderMesh.new()
	cylinder.radial_segments = 32
	cylinder.rings = 4
	var cylinder_mesh := refine(cylinder, 32)
	check_topology(cylinder_mesh, cylinder, 32)
	var cylinder_prepared := Edges.prepare(cylinder_mesh)
	var cap_interior := [0, 0]
	arrays = cylinder_prepared.mesh.surface_get_arrays(0)
	for i in arrays[Mesh.ARRAY_VERTEX].size():
		if absf(arrays[Mesh.ARRAY_NORMAL][i].y) > 0.99 and arrays[Mesh.ARRAY_CUSTOM0][i * 2] > 0.03:
			cap_interior[0 if arrays[Mesh.ARRAY_NORMAL][i].y > 0 else 1] += 1
	check(cap_interior[0] > 100 and cap_interior[1] > 100, "both cylinder caps gain movable interior vertices")
	# Reproduce the reported box: densely split along two axes, almost none in the third.
	var strips := BoxMesh.new()
	strips.size = Vector3.ONE
	strips.subdivide_width = 128
	strips.subdivide_height = 128
	var start := Time.get_ticks_msec()
	var strip_result := Subdivision.compute(Subdivision.snapshot(strips), 32)
	check(strip_result.ok, "anisotropic box fits the budget without multiplying every triangle")
	if strip_result.ok: print("Anisotropic box: ", strip_result.triangles, " triangles, ", Time.get_ticks_msec() - start, " ms")
	var bounded := Subdivision.compute(Subdivision.snapshot(box), 32, 100)
	check(not bounded.ok, "triangle limit stops growth before building a mesh")
	check(ResourceSaver.save(protected.mesh, "res://subdivided-edges.res") == OK, "prepared subdivided mesh saves")
	var reopened: Mesh = ResourceLoader.load("res://subdivided-edges.res", "", ResourceLoader.CACHE_MODE_IGNORE)
	check(Edges.prepared(reopened) and reopened.surface_get_arrays(0)[Mesh.ARRAY_CUSTOM0] == arrays_for(protected.mesh)[Mesh.ARRAY_CUSTOM0], "saved edge data survives a fresh resource load")
	var rotated := ArrayMesh.new()
	var rotated_arrays := source.duplicate(true)
	var basis := Basis.from_euler(Vector3(0.23, 0.5, 0.17))
	for i in rotated_arrays[Mesh.ARRAY_VERTEX].size():
		rotated_arrays[Mesh.ARRAY_VERTEX][i] = basis * rotated_arrays[Mesh.ARRAY_VERTEX][i]
		rotated_arrays[Mesh.ARRAY_NORMAL][i] = basis * rotated_arrays[Mesh.ARRAY_NORMAL][i]
	rotated.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, rotated_arrays)
	check_topology(refine(rotated, 8), rotated, 8)
	attributes()
	var scene := Node3D.new()
	root.add_child(scene)
	var instance := MeshInstance3D.new()
	instance.mesh = box
	scene.add_child(instance)
	var sibling := MeshInstance3D.new()
	sibling.mesh = box
	scene.add_child(sibling)
	var captured := SceneEdges.capture([instance], scene)
	var plan := SceneEdges.finish(captured, [Subdivision.compute(Subdivision.snapshot(box), 16)])
	var history := History.new()
	SceneEdges.apply(plan, history)
	check(Edges.prepared(instance.mesh) and sibling.mesh == box, "only selected mesh receives the prepared subdivided copy")
	history.history.undo()
	check(instance.mesh == box, "undo restores original geometry")
	history.history.redo()
	check(instance.mesh == plan.changes[0].mesh, "redo restores subdivided geometry")
	var dialog := Dialog.new()
	root.add_child(dialog)
	dialog.configure(captured)
	check(not dialog.get_ok_button().disabled, "keep current is immediately available")
	dialog.density.select(2)
	dialog.density.item_selected.emit(2)
	check(dialog.get_ok_button().disabled, "prepare disabled until estimate is ready")
	dialog.density.select(1)
	dialog.density.item_selected.emit(1)
	while dialog._thread:
		await process_frame
	check(not dialog.get_ok_button().disabled and dialog._results[0].triangles == plan.changes[0].mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX].size() / 3, "rapid density changes use only the latest background result")
	dialog.density.select(0)
	dialog.density.item_selected.emit(0)
	check(dialog._results.is_empty(), "keep current discards subdivision result")
	box.size = Vector3(1.1, 1.0, 1.0)
	check(dialog.get_ok_button().disabled and captured.get("source_changed", false), "source changes invalidate pending preparation")
	dialog.queue_free()
	history.history.clear_history()
	history.history.free()
	scene.queue_free()
	await process_frame
	print("Displacement subdivision: ", assertions, " checks, ", failures, " failures")
	quit(1 if failures else 0)

func arrays_for(mesh: Mesh) -> Array:
	return mesh.surface_get_arrays(0)

func refine(mesh: Mesh, density: int) -> ArrayMesh:
	var snapshot := Subdivision.snapshot(mesh)
	check(snapshot.ok, "snapshot captures " + mesh.get_class())
	if not snapshot.ok: return null
	var result := Subdivision.compute(snapshot, density)
	check(result.ok, "subdivision computes " + mesh.get_class())
	return Subdivision.build(mesh, result) if result.ok else null

func check_topology(mesh: Mesh, original: Mesh, density: int) -> void:
	var data := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = data[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	var edges := {}
	var winding := true
	var max_length := 0.0
	var area := 0.0
	for t in range(0, indices.size(), 3):
		var a := vertices[indices[t]]
		var b := vertices[indices[t + 1]]
		var c := vertices[indices[t + 2]]
		var cross := (c - a).cross(b - a)
		area += cross.length() * 0.5
		winding = winding and cross.dot(normals[indices[t]]) > 0
		for j in 3:
			var p := vertices[indices[t + j]]
			var q := vertices[indices[t + (j + 1) % 3]]
			max_length = maxf(max_length, p.distance_to(q))
			var sp := str(p.snapped(Vector3.ONE * 0.00001))
			var sq := str(q.snapped(Vector3.ONE * 0.00001))
			var key := sp + ":" + sq if sp < sq else sq + ":" + sp
			edges[key] = edges.get(key, 0) + 1
	var watertight := true
	for uses in edges.values(): watertight = watertight and uses == 2
	check(winding, "triangle winding retained")
	check(watertight, "closed surface stays watertight across hard normals and UV seams")
	check(max_length <= original.get_aabb().get_longest_axis_size() / density * sqrt(3.0) * 1.001, "all triangles fit within requested grid density")
	var original_area := 0.0
	var old := original.surface_get_arrays(0)
	for t in range(0, old[Mesh.ARRAY_INDEX].size(), 3):
		var a: Vector3 = old[Mesh.ARRAY_VERTEX][old[Mesh.ARRAY_INDEX][t]]
		var b: Vector3 = old[Mesh.ARRAY_VERTEX][old[Mesh.ARRAY_INDEX][t + 1]]
		var c: Vector3 = old[Mesh.ARRAY_VERTEX][old[Mesh.ARRAY_INDEX][t + 2]]
		original_area += (b - a).cross(c - a).length() * 0.5
	check(absf(area - original_area) < original_area * 0.0001, "surface area retained without gaps, overlap or shrinkage")

func attributes():
	var plane := PlaneMesh.new()
	var arrays := plane.surface_get_arrays(0)
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var colors := PackedColorArray()
	for value in uv: colors.append(Color(value.x, value.y, 0.5, 1.0))
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV2] = uv
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_name(0, "Ground")
	var material := StandardMaterial3D.new()
	mesh.surface_set_material(0, material)
	var refined := refine(mesh, 8)
	var out := refined.surface_get_arrays(0)
	var valid := true
	for i in out[Mesh.ARRAY_VERTEX].size():
		var p: Vector3 = out[Mesh.ARRAY_VERTEX][i]
		var expected := Vector2(p.x / 2 + 0.5, p.z / 2 + 0.5)
		valid = valid and out[Mesh.ARRAY_TEX_UV][i].is_equal_approx(expected) and out[Mesh.ARRAY_TEX_UV2][i].is_equal_approx(expected)
		# Godot's vertex color storage is UNORM8 even without position compression.
		valid = valid and absf(out[Mesh.ARRAY_COLOR][i].r - expected.x) <= 1.0 / 255 and absf(out[Mesh.ARRAY_COLOR][i].g - expected.y) <= 1.0 / 255
	check(valid, "UVs, UV2 and colors interpolate across new vertices")
	check(out[Mesh.ARRAY_TANGENT].size() == out[Mesh.ARRAY_VERTEX].size() * 4, "new vertices retain tangents")
	check(refined.surface_get_name(0) == "Ground" and refined.surface_get_material(0) == material, "surface identity and material retained")
