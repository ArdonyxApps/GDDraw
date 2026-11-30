@tool
extends RefCounted
## Static mesh copies. CUSTOM0 stores normalized distance and a format marker;
## positions, UVs, normals, colors, materials and all other attributes are retained.
const META := "gddraw_displacement_edges"
const MARKER := 17.0
const VERSION := 1
static var _cache := {}

static func prepared(mesh: Mesh) -> bool:
	return mesh != null and mesh.get_meta(META, 0) == VERSION

static func prepare(mesh: Mesh) -> Dictionary:
	if not mesh: return _error("No mesh is available.")
	if prepared(mesh): return {"ok": true, "mesh": mesh}
	var cached: Dictionary = _cache.get(mesh.get_instance_id(), {})
	if cached.get("source") and cached.source.get_ref() == mesh and cached.result.get_ref():
		return {"ok": true, "mesh": cached.result.get_ref()}
	if mesh is ArrayMesh and mesh.get_blend_shape_count() > 0:
		return _error("Edge preparation currently supports static meshes without blend shapes.")
	var surfaces: Array[Array] = []
	var surface_ids: Array[PackedInt32Array] = []
	var points := PackedVector3Array()
	var buckets := {}
	var edges := {}
	var graph: Array[Dictionary] = []
	var scale := maxf(mesh.get_aabb().get_longest_axis_size(), 0.000001)
	var origin := mesh.get_aabb().position
	var epsilon := scale * 0.000001
	var total := 0
	for s in range(mesh.get_surface_count()):
		if mesh is ArrayMesh and mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
			return _error("Edge preparation requires triangle surfaces.")
		var arrays := mesh.surface_get_arrays(s).duplicate(true)
		if arrays.size() != Mesh.ARRAY_MAX: return _error("The mesh has no readable vertex data.")
		if arrays[Mesh.ARRAY_BONES] != null and arrays[Mesh.ARRAY_BONES].size() > 0:
			return _error("Edge preparation currently supports static meshes without skinning.")
		if arrays[Mesh.ARRAY_CUSTOM0] != null and arrays[Mesh.ARRAY_CUSTOM0].size() > 0:
			return _error("This mesh already uses CUSTOM0. Its existing data has been preserved; preparation was cancelled.")
		# Generated LODs can skip protected vertices. Refuse instead of silently
		# discarding LODs or letting a distant version develop new cracks.
		var server_surface := RenderingServer.mesh_get_surface(mesh.get_rid(), s)
		if not server_surface.get("lods", []).is_empty():
			return _error("Prepare a static mesh without generated LODs. Existing LOD data has been preserved.")
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
		if normals.size() != vertices.size() or uvs.size() != vertices.size():
			return _error("Edge preparation requires normals and UV1 on every surface.")
		total += vertices.size()
		if total > 500000: return _error("This mesh exceeds the initial edge-preparation limit of 500,000 vertices.")
		var ids := PackedInt32Array()
		for point in vertices:
			var cell := Vector3i(((point - origin) / epsilon).floor())
			var id := -1
			# Search neighboring cells so quantization boundaries cannot split a rim.
			for x in range(-1, 2):
				for y in range(-1, 2):
					for z in range(-1, 2):
						for candidate in buckets.get(cell + Vector3i(x, y, z), []):
							if points[candidate].distance_squared_to(point) <= epsilon * epsilon:
								id = candidate
								break
			if id < 0:
				id = points.size()
				points.append(point)
				graph.append({})
				if not buckets.has(cell): buckets[cell] = []
				buckets[cell].append(id)
			ids.append(id)
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		if indices.is_empty():
			for i in vertices.size(): indices.append(i)
		if indices.size() % 3 != 0: return _error("The mesh contains an incomplete triangle.")
		for index in indices:
			if index < 0 or index >= ids.size(): return _error("The mesh has an invalid triangle index.")
		for t in range(0, indices.size(), 3):
			if ids[indices[t]] == ids[indices[t + 1]] or ids[indices[t + 1]] == ids[indices[t + 2]] or ids[indices[t + 2]] == ids[indices[t]]: continue
			for j in range(3):
				var a := indices[t + j]
				var b := indices[t + (j + 1) % 3]
				if a < 0 or b < 0 or a >= ids.size() or b >= ids.size(): return _error("The mesh has an invalid triangle index.")
				var ia := ids[a]
				var ib := ids[b]
				if ia == ib: continue
				if ia > ib:
					var swap := a
					a = b
					b = swap
					ia = ids[a]
					ib = ids[b]
				var key := Vector2i(ia, ib)
				if not edges.has(key): edges[key] = []
				edges[key].append([s, normals[a], normals[b], uvs[a], uvs[b]])
				var length := points[ia].distance_to(points[ib]) / scale
				graph[ia][ib] = length
				graph[ib][ia] = length
		surfaces.append(arrays)
		surface_ids.append(ids)
	var distances := PackedFloat32Array()
	distances.resize(points.size())
	distances.fill(1.0)
	var heap: Array[Vector2] = []
	var protected_edges := 0
	for key: Vector2i in edges:
		var uses: Array = edges[key]
		var protect := uses.size() != 2
		if not protect:
			var a: Array = uses[0]
			var b: Array = uses[1]
			protect = a[0] != b[0] or a[1].dot(b[1]) < 0.999 or a[2].dot(b[2]) < 0.999 or not a[3].is_equal_approx(b[3]) or not a[4].is_equal_approx(b[4])
		if protect:
			protected_edges += 1
			for id in [key.x, key.y]:
				if distances[id] > 0.0:
					distances[id] = 0.0
					_push(heap, Vector2(0, id))
	# Multi-source shortest paths across the surface, not through nearby geometry.
	while not heap.is_empty():
		var entry := _pop(heap)
		var id := int(entry.y)
		if entry.x > distances[id] + 0.0000001: continue
		for neighbor: int in graph[id]:
			var distance: float = entry.x + graph[id][neighbor]
			if distance < distances[neighbor]:
				distances[neighbor] = distance
				_push(heap, Vector2(distance, neighbor))
	var result := ArrayMesh.new()
	result.resource_name = mesh.resource_name + " (preserved edges)"
	for key in mesh.get_meta_list(): result.set_meta(key, mesh.get_meta(key))
	if mesh is ArrayMesh: result.custom_aabb = mesh.custom_aabb
	for s in range(surfaces.size()):
		var data := PackedFloat32Array()
		for id in surface_ids[s]:
			data.append(distances[id])
			data.append(MARKER)
		surfaces[s][Mesh.ARRAY_CUSTOM0] = data
		var flags: int = mesh.surface_get_format(s) if mesh is ArrayMesh else 0
		flags = flags & ~(Mesh.ARRAY_FORMAT_CUSTOM_MASK << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
		flags |= Mesh.ARRAY_CUSTOM_RG_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
		# Avoid lossy recompression of the original positions/UVs.
		flags &= ~Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surfaces[s], [], {}, flags)
		if result.get_surface_count() != s + 1: return _error("Godot could not create the prepared mesh surface.")
		result.surface_set_material(s, mesh.surface_get_material(s))
		if mesh is ArrayMesh: result.surface_set_name(s, mesh.surface_get_name(s))
	result.set_meta(META, VERSION)
	result.set_meta("gddraw_protected_edge_count", protected_edges)
	if _cache.size() >= 32: _cache.clear()
	_cache[mesh.get_instance_id()] = {"source": weakref(mesh), "result": weakref(result)}
	var source_id := mesh.get_instance_id()
	var invalidate := _invalidate.bind(source_id)
	if not mesh.changed.is_connected(invalidate): mesh.changed.connect(invalidate, CONNECT_ONE_SHOT)
	return {"ok": true, "mesh": result}

static func _invalidate(source_id: int) -> void:
	_cache.erase(source_id)

static func _push(heap: Array[Vector2], value: Vector2) -> void:
	var i := heap.size()
	heap.append(value)
	while i > 0:
		var parent := (i - 1) / 2
		if heap[parent].x <= value.x: break
		heap[i] = heap[parent]
		i = parent
		heap[i] = value

static func _pop(heap: Array[Vector2]) -> Vector2:
	var first := heap[0]
	var last: Vector2 = heap.pop_back()
	if heap.is_empty(): return first
	heap[0] = last
	var i := 0
	while i * 2 + 1 < heap.size():
		var child := i * 2 + 1
		if child + 1 < heap.size() and heap[child + 1].x < heap[child].x: child += 1
		if last.x <= heap[child].x: break
		heap[i] = heap[child]
		i = child
		heap[i] = last
	return first

static func _error(message: String) -> Dictionary:
	return {"ok": false, "message": message}
