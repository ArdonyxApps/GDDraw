@tool
class_name GDDrawUVOverlayBuilder
extends RefCounted


static func texture_overlay(edges: Array, vertices: PackedVector2Array, scale: Vector2, offset: Vector2, repeat_texture: bool) -> Dictionary:
	var result := {"edges": [], "vertices": PackedVector2Array()}
	for uv in vertices:
		var mapped := uv * scale + offset
		result.vertices.append(Vector2(fposmod(mapped.x, 1.0), fposmod(mapped.y, 1.0)) if repeat_texture else mapped)
	for edge in edges:
		var a: Vector2 = edge[0] * scale + offset
		var b: Vector2 = edge[1] * scale + offset
		if not a.is_finite() or not b.is_finite(): continue
		if not repeat_texture:
			result.edges.append(PackedVector2Array([a, b]))
			continue
		if (b - a).abs().x > 4096 or (b - a).abs().y > 4096: continue
		var cuts: Array[float] = [0.0, 1.0]
		for axis in range(2):
			if is_equal_approx(a[axis], b[axis]): continue
			var first := floori(minf(a[axis], b[axis])) + 1
			var last := ceili(maxf(a[axis], b[axis]))
			if last - first > 4096: continue
			for boundary in range(first, last): cuts.append((boundary - a[axis]) / (b[axis] - a[axis]))
		cuts.sort()
		for i in range(cuts.size() - 1):
			if is_equal_approx(cuts[i], cuts[i + 1]): continue
			var tile := a.lerp(b, (cuts[i] + cuts[i + 1]) * 0.5).floor()
			result.edges.append(PackedVector2Array([a.lerp(b, cuts[i]) - tile, a.lerp(b, cuts[i + 1]) - tile]))
		if result.edges.size() > 100000: break
	return result


static func tiled_triangle(triangle: PackedVector2Array) -> Array:
	if triangle.size() != 3: return []
	var minimum := triangle[0].min(triangle[1]).min(triangle[2]).floor()
	var maximum := triangle[0].max(triangle[1]).max(triangle[2]).floor()
	if not minimum.is_finite() or not maximum.is_finite() or (maximum.x - minimum.x + 1) * (maximum.y - minimum.y + 1) > 4096: return []
	var result := []
	var square := PackedVector2Array([Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN])
	for y in range(int(minimum.y), int(maximum.y) + 1):
		for x in range(int(minimum.x), int(maximum.x) + 1):
			var shifted := PackedVector2Array()
			for point in triangle: shifted.append(point - Vector2(x, y))
			result.append_array(Geometry2D.intersect_polygons(shifted, square))
	return result


func extract_from_mesh_instance(mesh_instance: MeshInstance3D) -> Dictionary:
	if not mesh_instance or not mesh_instance.mesh:
		return {"edges": [], "vertices": PackedVector2Array()}
	return extract_from_mesh(mesh_instance.mesh)


func extract_from_mesh(mesh: Mesh, surface_slots := PackedInt32Array()) -> Dictionary:
	var edges: Array = []
	var vertices := PackedVector2Array()
	var edge_keys := {}
	var vertex_keys := {}
	if not mesh:
		return {"edges": edges, "vertices": vertices}

	var slots := surface_slots
	if slots.is_empty():
		slots = PackedInt32Array()
		for surface_index in range(mesh.get_surface_count()):
			slots.push_back(surface_index)
	for surface_index in slots:
		if surface_index < 0 or surface_index >= mesh.get_surface_count():
			continue
		if not mesh is PrimitiveMesh and (not mesh is ArrayMesh or mesh.surface_get_primitive_type(surface_index) != Mesh.PRIMITIVE_TRIANGLES):
			continue
		var arrays := mesh.surface_get_arrays(surface_index)
		if arrays.size() <= Mesh.ARRAY_TEX_UV:
			continue
		if not (arrays[Mesh.ARRAY_TEX_UV] is PackedVector2Array):
			continue
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		if uvs.is_empty():
			continue
		for uv in uvs:
			var vertex_key := _uv_key(uv)
			if not vertex_keys.has(vertex_key):
				vertex_keys[vertex_key] = true
				vertices.push_back(uv)

		var indices := PackedInt32Array()
		if arrays.size() > Mesh.ARRAY_INDEX and arrays[Mesh.ARRAY_INDEX] is PackedInt32Array:
			indices = arrays[Mesh.ARRAY_INDEX]
		if indices.size() >= 3:
			for index in range(0, indices.size() - 2, 3):
				_add_triangle_edges(edges, edge_keys, uvs, indices[index], indices[index + 1], indices[index + 2])
		else:
			for index in range(0, uvs.size() - 2, 3):
				_add_triangle_edges(edges, edge_keys, uvs, index, index + 1, index + 2)

	return {"edges": edges, "vertices": vertices}


func _add_triangle_edges(edges: Array, edge_keys: Dictionary, uvs: PackedVector2Array, a: int, b: int, c: int) -> void:
	_add_edge(edges, edge_keys, uvs, a, b)
	_add_edge(edges, edge_keys, uvs, b, c)
	_add_edge(edges, edge_keys, uvs, c, a)


func _add_edge(edges: Array, edge_keys: Dictionary, uvs: PackedVector2Array, from_index: int, to_index: int) -> void:
	if from_index < 0 or to_index < 0 or from_index >= uvs.size() or to_index >= uvs.size():
		return
	var from_uv := uvs[from_index]
	var to_uv := uvs[to_index]
	var from_key := _uv_key(from_uv)
	var to_key := _uv_key(to_uv)
	var edge_key := Vector4i(from_key.x, from_key.y, to_key.x, to_key.y)
	if from_key.x > to_key.x or (from_key.x == to_key.x and from_key.y > to_key.y):
		edge_key = Vector4i(to_key.x, to_key.y, from_key.x, from_key.y)
	if edge_keys.has(edge_key):
		return
	edge_keys[edge_key] = true
	edges.push_back(PackedVector2Array([from_uv, to_uv]))


func _uv_key(uv: Vector2) -> Vector2i:
	return Vector2i(roundi(uv.x * 100000.0), roundi(uv.y * 100000.0))
