@tool
extends RefCounted
## Conforming grid cuts: retain the original polygon surface, never smooth it.
## Snapshot/compute are separate so expensive array work can run off the UI thread.
const Edges := preload("res://addons/GDDraw/gddraw_displacement_edges.gd")
const TRIANGLE_LIMIT := 250000
const VERTEX_LIMIT := 500000

static func snapshot(mesh: Mesh) -> Dictionary:
	if not mesh: return _error("No mesh is available.")
	if mesh is ArrayMesh and mesh.get_blend_shape_count() > 0:
		return _error("Subdivision supports static meshes without blend shapes.")
	var surfaces: Array[Array] = []
	var triangles := 0
	var vertices := 0
	for s in mesh.get_surface_count():
		if mesh is ArrayMesh and mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
			return _error("Subdivision requires triangle surfaces.")
		if not RenderingServer.mesh_get_surface(mesh.get_rid(), s).get("lods", []).is_empty():
			return _error("Subdivision does not replace generated LODs. Use a static mesh without LODs.")
		var arrays := mesh.surface_get_arrays(s).duplicate(true)
		if arrays.size() != Mesh.ARRAY_MAX: return _error("The mesh has no readable vertex data.")
		if _has(arrays, Mesh.ARRAY_BONES) or _has(arrays, Mesh.ARRAY_WEIGHTS):
			return _error("Subdivision supports static meshes without skinning.")
		for channel in range(Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM3 + 1):
			if _has(arrays, channel):
				if channel == Mesh.ARRAY_CUSTOM0 and Edges.prepared(mesh):
					arrays[channel] = null # Recalculate protection after adding vertices.
				else:
					return _error("Subdivision cannot interpolate custom vertex channels. Choose Keep current to retain existing data.")
		var count: int = arrays[Mesh.ARRAY_VERTEX].size()
		for channel in [Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV]:
			if not _has(arrays, channel) or arrays[channel].size() != count:
				return _error("Subdivision requires normals and UV1 on every surface.")
		for channel in [Mesh.ARRAY_COLOR, Mesh.ARRAY_TEX_UV2, Mesh.ARRAY_TANGENT]:
			if _has(arrays, channel) and arrays[channel].size() != count * (4 if channel == Mesh.ARRAY_TANGENT else 1):
				return _error("The mesh has incomplete vertex attributes.")
		if not _has(arrays, Mesh.ARRAY_INDEX):
			var indices := PackedInt32Array()
			indices.resize(count)
			for i in count: indices[i] = i
			arrays[Mesh.ARRAY_INDEX] = indices
		if arrays[Mesh.ARRAY_INDEX].size() % 3 != 0: return _error("The mesh contains an incomplete triangle.")
		for index in arrays[Mesh.ARRAY_INDEX]:
			if index < 0 or index >= count: return _error("The mesh has an invalid triangle index.")
		for p: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
			if not p.is_finite(): return _error("The mesh has an invalid vertex position.")
		vertices += count
		triangles += arrays[Mesh.ARRAY_INDEX].size() / 3
		surfaces.append(arrays)
	if surfaces.is_empty(): return _error("The mesh has no surfaces.")
	return {"ok": true, "surfaces": surfaces, "triangles": triangles, "vertices": vertices,
		"origin": mesh.get_aabb().position, "extent": maxf(mesh.get_aabb().get_longest_axis_size(), 0.000001)}

static func compute(source: Dictionary, density: int, limit: int = TRIANGLE_LIMIT) -> Dictionary:
	if not source.ok: return source
	if density <= 0: return source
	if density > 128: return _error("Choose a density of 128 or lower.")
	if source.triangles > limit or source.vertices > VERTEX_LIMIT: return _limit_error()
	var surfaces: Array[Array] = source.surfaces.duplicate(true)
	var total_triangles: int = source.triangles
	var total_vertices: int = source.vertices
	var spacing: float = source.extent / density
	var epsilon: float = source.extent * 0.0000001
	# Cut against a shared local-space grid. Unlike recursive midpoint splits,
	# this does not exponentially multiply extremely long, thin triangles.
	# Every surface uses the same planes, including UV/hard-normal duplicates.
	for axis in 3:
		for arrays in surfaces:
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			var output := PackedInt32Array()
			var intersections := {}
			var old_vertices: int = arrays[Mesh.ARRAY_VERTEX].size()
			var other_triangles := total_triangles - indices.size() / 3
			for t in range(0, indices.size(), 3):
				var polygon := PackedInt32Array([indices[t], indices[t + 1], indices[t + 2]])
				var lo := INF
				var hi := -INF
				for id in polygon:
					var coordinate: float = arrays[Mesh.ARRAY_VERTEX][id][axis]
					lo = minf(lo, coordinate)
					hi = maxf(hi, coordinate)
				var first := maxi(1, int(floor((lo - source.origin[axis] + epsilon) / spacing)) + 1)
				var last := mini(density - 1, int(ceil((hi - source.origin[axis] - epsilon) / spacing)) - 1)
				for plane in range(first, last + 1):
					var coordinate: float = source.origin[axis] + plane * spacing
					var parts := _cut(arrays, polygon, axis, coordinate, plane, epsilon, intersections)
					output.append_array(_polygon_indices(arrays, parts[0], epsilon))
					polygon = parts[1]
					if other_triangles + output.size() / 3 > limit or total_vertices + arrays[Mesh.ARRAY_VERTEX].size() - old_vertices > VERTEX_LIMIT:
						return _limit_error()
				output.append_array(_polygon_indices(arrays, polygon, epsilon))
				if other_triangles + output.size() / 3 > limit: return _limit_error()
			total_triangles = other_triangles + output.size() / 3
			total_vertices += arrays[Mesh.ARRAY_VERTEX].size() - old_vertices
			arrays[Mesh.ARRAY_INDEX] = output
	return {"ok": true, "surfaces": surfaces, "triangles": total_triangles, "vertices": total_vertices}

static func _cut(arrays: Array, polygon: PackedInt32Array, axis: int, coordinate: float, plane: int, epsilon: float, intersections: Dictionary) -> Array[PackedInt32Array]:
	var below := PackedInt32Array()
	var above := PackedInt32Array()
	for i in polygon.size():
		var a := polygon[i]
		var b := polygon[(i + 1) % polygon.size()]
		var da: float = arrays[Mesh.ARRAY_VERTEX][a][axis] - coordinate
		var db: float = arrays[Mesh.ARRAY_VERTEX][b][axis] - coordinate
		if da <= epsilon: below.append(a)
		if da >= -epsilon: above.append(a)
		if (da < -epsilon and db > epsilon) or (da > epsilon and db < -epsilon):
			var key := Vector3i(mini(a, b), maxi(a, b), plane)
			if not intersections.has(key):
				intersections[key] = _interpolate(arrays, a, b, da / (da - db))
			var id: int = intersections[key]
			below.append(id)
			above.append(id)
	return [below, above]

static func _polygon_indices(arrays: Array, polygon: PackedInt32Array, epsilon: float) -> PackedInt32Array:
	var output := PackedInt32Array()
	for i in range(1, polygon.size() - 1):
		var a: Vector3 = arrays[Mesh.ARRAY_VERTEX][polygon[0]]
		var b: Vector3 = arrays[Mesh.ARRAY_VERTEX][polygon[i]]
		var c: Vector3 = arrays[Mesh.ARRAY_VERTEX][polygon[i + 1]]
		if (b - a).cross(c - a).length_squared() > pow(epsilon, 4):
			output.append_array(PackedInt32Array([polygon[0], polygon[i], polygon[i + 1]]))
	return output

static func build(mesh: Mesh, data: Dictionary) -> ArrayMesh:
	var result := ArrayMesh.new()
	result.resource_name = mesh.resource_name
	for key in mesh.get_meta_list():
		if key != Edges.META and key != "gddraw_protected_edge_count": result.set_meta(key, mesh.get_meta(key))
	if mesh is ArrayMesh: result.custom_aabb = mesh.custom_aabb
	for s in data.surfaces.size():
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data.surfaces[s])
		result.surface_set_material(s, mesh.surface_get_material(s))
		if mesh is ArrayMesh: result.surface_set_name(s, mesh.surface_get_name(s))
	return result

static func _interpolate(arrays: Array, a: int, b: int, weight: float) -> int:
	var id: int = arrays[Mesh.ARRAY_VERTEX].size()
	for channel in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_COLOR, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2]:
		if not _has(arrays, channel): continue
		var value = arrays[channel][a].lerp(arrays[channel][b], weight)
		if channel == Mesh.ARRAY_NORMAL: value = value.normalized()
		arrays[channel].append(value)
	if _has(arrays, Mesh.ARRAY_TANGENT):
		var tangent := _tangent(arrays, a).lerp(_tangent(arrays, b), weight)
		var normal: Vector3 = arrays[Mesh.ARRAY_NORMAL][id]
		tangent = (tangent - normal * tangent.dot(normal)).normalized()
		var handedness: float = arrays[Mesh.ARRAY_TANGENT][a * 4 + 3]
		arrays[Mesh.ARRAY_TANGENT].append_array(PackedFloat32Array([tangent.x, tangent.y, tangent.z, handedness]))
	return id

static func _tangent(arrays: Array, index: int) -> Vector3:
	return Vector3(arrays[Mesh.ARRAY_TANGENT][index * 4], arrays[Mesh.ARRAY_TANGENT][index * 4 + 1], arrays[Mesh.ARRAY_TANGENT][index * 4 + 2])

static func _has(arrays: Array, channel: int) -> bool:
	return arrays[channel] != null and arrays[channel].size() > 0

static func _limit_error() -> Dictionary:
	return _error("Requested density exceeds 250,000 triangles across the selection or 500,000 vertices on a mesh. Choose a lower density or prepare fewer objects.")

static func _error(message: String) -> Dictionary:
	return {"ok": false, "message": message}
