@tool
extends "res://addons/GDDraw/gddraw_blend_images.gd"
## Static saved mesh data only; no Blender execution, modifier evaluation, or linked files.
const Materials := preload("res://addons/GDDraw/gddraw_blend_model_material.gd")
const MAX_OBJECTS := 256
const MAX_VERTICES := 1000000
const MAX_CORNERS := 1500000
const MAX_FACE_CORNERS := 1024
const MAX_SLOTS := 64
const IMPORT_NOTE := "Static Blender import: saved meshes, UVs and supported Principled materials. Blender collection visibility, procedural effects and scene settings are not evaluated."
const AXES := Basis(Vector3.RIGHT, Vector3(0, 0, -1), Vector3.UP)
var warnings := PackedStringArray()
var _schemas := {}
var _mesh_cache := {}
var _material_cache := {}
var _total_corners := 0
var _total_vertices := 0
var _triangle_corners := 0
var _image_cache := {}
var _image_pixels := 0
var _prepared_pixels := 0
var _prepared_images := {}
var _job

static func read_model(path: String, job = null) -> Dictionary:
	var reader := new()
	reader._job = job
	if not reader.load_file(path, job): return failure(reader.error)
	for index in reader.structures.size(): reader._schemas[reader.structures[index].name] = index
	return reader._scene(path)

func note(message: String) -> void:
	if message not in warnings and warnings.size() < 16: warnings.append(message)

func progress(message: String, value := 0.0) -> bool:
	if _job and not _job.report(message, value): return _fail("Import cancelled.")
	return true

func schema(block: Dictionary) -> String:
	return str(structures[block.schema].name) if not block.is_empty() and block.schema >= 0 and block.schema < structures.size() else ""

func field(block: Dictionary, names: Array, minimum := 1) -> int:
	for name in names:
		var offset := _field(block, name, minimum)
		if offset >= 0: return offset
	return -1

func integer(block: Dictionary, names: Array, fallback := 0, width := 4) -> int:
	var offset := field(block, names, width)
	if offset < 0: return fallback
	return data.decode_s16(offset) if width == 2 else (data[offset] if width == 1 else data.decode_s32(offset))

func number(block: Dictionary, names: Array, fallback := 0.0) -> float:
	var offset := field(block, names, 4)
	return data.decode_float(offset) if offset >= 0 else fallback

func pointer(block: Dictionary, names: Array) -> int:
	var offset := field(block, names, pointer_size)
	return _pointer(offset) if offset >= 0 else 0

func resolve_block(address: int, type := "", minimum := 0) -> Dictionary:
	if address == 0: return {}
	var block: Dictionary = addresses.get(address, {})
	if block.is_empty() or block.length < minimum or (not type.is_empty() and schema(block) != type):
		_fail("Invalid or unsupported Blender data reference (%s)." % type)
		return {}
	if schema(block) in ["Mesh", "Material", "Image", "bNodeTree"] and pointer(sub(block, ["id"], "ID"), ["lib"]) != 0:
		_fail("Linked Blender libraries are not supported. Use a self-contained GLB/glTF model.")
		return {}
	return block

func sub(block: Dictionary, names: Array, type: String) -> Dictionary:
	if not _schemas.has(type): return {}
	var definition: Dictionary = structures[_schemas[type]]
	var offset := field(block, names, definition.size)
	if offset < 0 or not definition.valid_layout: return {}
	return {"offset": offset, "length": definition.size, "schema": _schemas[type], "count": 1}

func element(block: Dictionary, index: int) -> Dictionary:
	if block.is_empty() or index < 0 or block.schema < 0 or block.schema >= structures.size(): return {}
	var definition: Dictionary = structures[block.schema]
	if not definition.valid_layout or definition.size <= 0 or (index + 1) * definition.size > block.length:
		_fail("Truncated Blender structure array.")
		return {}
	return {"offset": block.offset + index * definition.size, "length": definition.size, "schema": block.schema, "count": 1, "address": int(block.get("address", 0)) + index * int(definition.size)}

func label(block: Dictionary, fallback: String) -> String:
	var id := sub(block, ["id"], "ID")
	var value := _text(id, "name")
	return value.substr(2) if value.length() > 2 else fallback

func linked(block: Dictionary, names: Array, type: String, limit := 512) -> Array[Dictionary]:
	var list := sub(block, names, "ListBase")
	var address := pointer(list, ["first"])
	var result: Array[Dictionary] = []
	var seen := {}
	while address != 0:
		if seen.has(address) or result.size() >= limit:
			_fail("Cyclic or excessive Blender linked list.")
			return []
		seen[address] = true
		var item := resolve_block(address, type)
		if item.is_empty(): return []
		result.append(item)
		address = pointer(item, ["next"])
	return result

func _scene(path: String) -> Dictionary:
	var objects: Array[Dictionary] = []
	var object_count := 0
	for block in blocks:
		if schema(block) != "Object": continue
		object_count += int(block.count)
		if object_count > MAX_OBJECTS: return failure("This Blend file exceeds the 256-object import limit. Use a smaller selection exported as a separate model.")
		for index in block.count:
			var object := element(block, index)
			if object.is_empty(): return failure(error)
			var id := sub(object, ["id"], "ID")
			if pointer(id, ["lib"]) != 0: return failure("Linked Blender libraries are not supported. Use a self-contained GLB/glTF model.")
			var modifiers := sub(object, ["modifiers"], "ListBase")
			var constraints := sub(object, ["constraints"], "ListBase")
			if modifiers.is_empty() or constraints.is_empty(): return failure("Unsupported Blender object structure layout.")
			if pointer(modifiers, ["first"]) != 0:
				var modifier: Dictionary = addresses.get(pointer(modifiers, ["first"]), {})
				var base := sub(modifier, ["modifier"], "ModifierData")
				if schema(modifier) == "ModifierData": base = modifier
				var modifier_name := _text(base, "name")
				var detail := 'the Blender modifier "%s"' % modifier_name if not modifier_name.is_empty() else "an unsupported Blender modifier"
				return failure('"%s" uses %s.\n\nGDDraw reads saved meshes but cannot apply Blender modifiers. Use a GLB/glTF export with modifiers applied.' % [label(object, "Object"), detail])
			if pointer(constraints, ["first"]) != 0:
				return failure('"%s" uses Blender constraints. GDDraw cannot evaluate constraints; use a GLB/glTF export with the final transforms baked.' % label(object, "Object"))
			# Check each independent optional pointer, rather than treating aliases as alternatives.
			for name in ["adt", "pose", "dup_group"]:
				if pointer(object, [name]) != 0:
					var feature: String = {"adt": "animation data", "pose": "a rig", "dup_group": "a collection instance"}[name]
					return failure('"%s" contains %s, which static Blend import cannot evaluate. Use a static GLB/glTF export with the final geometry and transforms baked.' % [label(object, "Object"), feature])
			var type := integer(object, ["type"], -1, 2)
			if type not in [0, 1]:
				note("Non-mesh Blender objects (cameras, lights, curves, or rigs) are not imported.")
				continue
			var transform := _transform(object)
			if not error.is_empty(): return failure(error)
			var record := {"address": object.address, "parent": pointer(object, ["parent"]), "name": label(object, "Object"), "transform": transform, "surfaces": [], "visible": (integer(object, ["restrictflag"], 0, 1) & 1) == 0}
			if type == 1:
				var mesh := resolve_block(pointer(object, ["data"]), "Mesh")
				if mesh.is_empty(): return failure("Mesh object has no readable mesh data. " + error)
				if pointer(mesh, ["key"]) != 0: return failure('"%s" uses shape keys, which static Blend import cannot evaluate. Use a static GLB/glTF export with the final shape baked.' % label(object, "Object"))
				var key := str(mesh.offset)
				if not _mesh_cache.has(key):
					var decoded := _mesh(mesh)
					if not decoded.ok: return decoded
					_mesh_cache[key] = decoded.surfaces
				record.surfaces = _mesh_cache[key]
				record["mesh_key"] = key
				record["materials"] = _slots(object, mesh)
				for surface in record.surfaces:
					if not record.materials.is_empty() and surface.slot >= record.materials.size(): return failure("A face references a missing Blender material slot.")
				if not error.is_empty(): return failure(error)
			objects.append(record)
	if _mesh_cache.is_empty(): return failure("No supported static meshes found in this Blend file.")
	var by_address := {}
	for object in objects: by_address[object.address] = object
	for object in objects:
		var seen := {object.address: true}
		var ancestor: int = object.parent
		while ancestor != 0:
			if not by_address.has(ancestor) or seen.has(ancestor): return failure("Unsupported or cyclic Blender object parenting.")
			seen[ancestor] = true
			ancestor = by_address[ancestor].parent
	if not progress("Blender model ready", 1.0): return failure(error)
	return {"ok": true, "objects": objects, "materials": _material_cache, "warnings": warnings, "path": path}

func _vector(block: Dictionary, name: String, fallback: Vector3) -> Vector3:
	var offset := field(block, [name], 12)
	if offset < 0: return fallback
	return Vector3(data.decode_float(offset), data.decode_float(offset + 4), data.decode_float(offset + 8))

func _transform(object: Dictionary) -> Transform3D:
	var location := _vector(object, "loc", Vector3.ZERO) + _vector(object, "dloc", Vector3.ZERO)
	var scale := _vector(object, "size", Vector3.ONE) * _vector(object, "dscale", Vector3.ONE)
	var rotation := _rotation(object, false)
	rotation = _rotation(object, true) * rotation
	var value := Transform3D(AXES * rotation * Basis.from_scale(scale) * AXES.inverse(), AXES * location)
	var parent_inverse := Transform3D.IDENTITY
	var offset := field(object, ["parentinv"], 64)
	if pointer(object, ["parent"]) != 0 and offset >= 0:
		var basis := Basis(Vector3(data.decode_float(offset), data.decode_float(offset + 4), data.decode_float(offset + 8)), Vector3(data.decode_float(offset + 16), data.decode_float(offset + 20), data.decode_float(offset + 24)), Vector3(data.decode_float(offset + 32), data.decode_float(offset + 36), data.decode_float(offset + 40)))
		parent_inverse = Transform3D(AXES * basis * AXES.inverse(), AXES * Vector3(data.decode_float(offset + 48), data.decode_float(offset + 52), data.decode_float(offset + 56)))
	value = parent_inverse * value
	if not value.is_finite() or absf(value.basis.determinant()) < 0.00000001: _fail("Object has a non-finite or zero-scale transform.")
	return value

func _rotation(object: Dictionary, delta: bool) -> Basis:
	var mode := integer(object, ["rotmode"], 1, 2)
	if mode == 0:
		var offset := field(object, ["dquat" if delta else "quat"], 16)
		if offset < 0: return Basis.IDENTITY
		var quat := Quaternion(data.decode_float(offset + 4), data.decode_float(offset + 8), data.decode_float(offset + 12), data.decode_float(offset))
		if not quat.is_finite() or quat.length_squared() < 0.000001:
			_fail("Invalid Blender object quaternion.")
			return Basis.IDENTITY
		return Basis(quat.normalized())
	if mode == -1:
		if delta: return Basis.IDENTITY
		var axis := _vector(object, "rotAxis", Vector3.UP)
		var angle := number(object, ["rotAngle"])
		if not axis.is_finite() or not is_finite(angle) or axis.length_squared() < 0.000001:
			_fail("Invalid Blender axis-angle rotation.")
			return Basis.IDENTITY
		return Basis(axis.normalized(), angle)
	if mode < 1 or mode > 6:
		_fail("Unsupported Blender rotation mode.")
		return Basis.IDENTITY
	var angles := _vector(object, "drot" if delta else "rot", Vector3.ZERO)
	if not angles.is_finite():
		_fail("Non-finite Blender object rotation.")
		return Basis.IDENTITY
	var axes := [Vector3.RIGHT, Vector3.UP, Vector3.BACK]
	var result := Basis.IDENTITY
	for index in [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]][mode - 1]:
		result = Basis(axes[index], angles[index]) * result
	return result

func _layers(mesh: Dictionary, names: Array) -> Array[Dictionary]:
	var custom := sub(mesh, names, "CustomData")
	if custom.is_empty(): return []
	if pointer(custom, ["external"]) != 0:
		_fail("External Blender mesh attributes are not supported.")
		return []
	var count := integer(custom, ["totlayer"])
	if count < 0 or count > 256:
		_fail("Excessive Blender mesh attributes.")
		return []
	if count == 0: return []
	var array := resolve_block(pointer(custom, ["layers"]), "CustomDataLayer")
	if array.is_empty(): return []
	var result: Array[Dictionary] = []
	for index in count:
		var item := element(array, index)
		if item.is_empty(): return []
		result.append({"name": _text(item, "name"), "type": integer(item, ["type"]), "address": pointer(item, ["data"]), "active_render": integer(item, ["active_rnd"])})
	return result

func _attribute(layers: Array[Dictionary], name: String, type: int, minimum: int) -> Dictionary:
	for layer in layers:
		if layer.name == name and layer.type == type: return resolve_block(layer.address, "", minimum)
	return {}

func _mesh(mesh: Dictionary) -> Dictionary:
	var vertices := integer(mesh, ["verts_num", "totvert"], -1)
	var faces := integer(mesh, ["faces_num", "totpoly"], -1)
	var corners := integer(mesh, ["corners_num", "totloop"], -1)
	if vertices < 3 or vertices > MAX_VERTICES - _total_vertices or faces < 1 or faces > MAX_CORNERS / 3 or corners < 3 or corners > MAX_CORNERS - _total_corners:
		return failure("Invalid or excessive Blend geometry (limits: 1 million vertices and 1.5 million face corners per import).")
	_total_vertices += vertices
	_total_corners += corners
	var vertex_layers := _layers(mesh, ["vert_data", "vdata"])
	var corner_layers := _layers(mesh, ["corner_data", "ldata"])
	var face_layers := _layers(mesh, ["face_data", "pdata"])
	for layer in corner_layers:
		if layer.type == 41: note("Saved custom split normals are regenerated from face smoothing.")
	if not error.is_empty(): return failure(error)
	var positions := _attribute(vertex_layers, "position", 48, vertices * 12)
	var legacy_vertices := {}
	if positions.is_empty(): legacy_vertices = resolve_block(pointer(mesh, ["mvert"]), "MVert")
	var corner_indices := _attribute(corner_layers, ".corner_vert", 11, corners * 4)
	var legacy_loops := {}
	if corner_indices.is_empty(): legacy_loops = resolve_block(pointer(mesh, ["mloop"]), "MLoop")
	var offsets := resolve_block(pointer(mesh, ["face_offset_indices", "poly_offset_indices"]), "", (faces + 1) * 4)
	var legacy_faces := {}
	if offsets.is_empty(): legacy_faces = resolve_block(pointer(mesh, ["mpoly"]), "MPoly")
	var uv_candidates: Array[Dictionary] = []
	for layer in corner_layers:
		if layer.type in [49, 16]: uv_candidates.append(layer)
	if uv_candidates.is_empty(): return failure("%s has no saved UV map. Add UVs or use a UV-mapped GLB/glTF export." % label(mesh, "Mesh"))
	var uv_index: int = uv_candidates[0].active_render
	if uv_index < 0 or uv_index >= uv_candidates.size(): return failure("Invalid active Blender UV map.")
	var uv_layer: Dictionary = uv_candidates[uv_index]
	var uv_stride := 8
	var uv_data := resolve_block(uv_layer.address, "", corners * 8)
	if uv_layer.type == 16:
		uv_stride = int(structures[_schemas.get("MLoopUV", -1)].size) if _schemas.has("MLoopUV") else 0
		if uv_stride < 8: return failure("Unsupported legacy Blender UV data.")
		uv_data = resolve_block(uv_layer.address, "MLoopUV", corners * uv_stride)
	if (positions.is_empty() and legacy_vertices.is_empty()) or (corner_indices.is_empty() and legacy_loops.is_empty()) or (offsets.is_empty() and legacy_faces.is_empty()) or uv_data.is_empty():
		return failure("Mesh geometry or UV data is missing or unsupported. " + error)
	var points := PackedVector3Array()
	points.resize(vertices)
	for index in vertices:
		if index % 4096 == 0 and not progress("Reading mesh vertices", 0.1): return failure(error)
		var offset: int = positions.offset + index * 12 if not positions.is_empty() else field(element(legacy_vertices, index), ["co"], 12)
		if offset < 0: return failure("Truncated Blender vertex array.")
		points[index] = AXES * Vector3(data.decode_float(offset), data.decode_float(offset + 4), data.decode_float(offset + 8))
		if not points[index].is_finite() or points[index].length_squared() > 1000000000000.0: return failure("Non-finite or excessive Blender vertex positions.")
	var corner_vertices := PackedInt32Array()
	var uvs := PackedVector2Array()
	corner_vertices.resize(corners)
	uvs.resize(corners)
	for index in corners:
		var offset: int = corner_indices.offset + index * 4 if not corner_indices.is_empty() else field(element(legacy_loops, index), ["v"], 4)
		if offset < 0: return failure("Truncated Blender corner array.")
		corner_vertices[index] = data.decode_s32(offset)
		var uv_offset: int = uv_data.offset + index * uv_stride
		uvs[index] = Vector2(data.decode_float(uv_offset), 1.0 - data.decode_float(uv_offset + 4))
		if corner_vertices[index] < 0 or corner_vertices[index] >= vertices or not uvs[index].is_finite() or maxf(absf(uvs[index].x), absf(uvs[index].y)) > 1000000:
			return failure("Invalid Blender corner indices or UV coordinates.")
	var materials := _attribute(face_layers, "material_index", 11, faces * 4)
	var sharp := _attribute(face_layers, "sharp_face", 50, faces)
	var tools := {}
	var emitted := 0
	var skipped := 0
	var expected_corner := 0
	for face_index in faces:
		if face_index % 512 == 0 and not progress("Triangulating Blender mesh", 0.2 + 0.6 * float(face_index) / faces): return failure(error)
		var polygon := element(legacy_faces, face_index) if offsets.is_empty() else {}
		var start: int = data.decode_s32(offsets.offset + face_index * 4) if not offsets.is_empty() else integer(polygon, ["loopstart"], -1)
		var end: int = data.decode_s32(offsets.offset + (face_index + 1) * 4) if not offsets.is_empty() else start + integer(polygon, ["totloop"], -1)
		if start != expected_corner or end > corners or end - start < 3 or end - start > MAX_FACE_CORNERS: return failure("Invalid or excessive Blender polygon boundaries.")
		expected_corner = end
		var slot: int = data.decode_s32(materials.offset + face_index * 4) if not materials.is_empty() else integer(polygon, ["mat_nr"], 0, 2)
		if slot < 0 or slot >= MAX_SLOTS: return failure("Invalid Blender material slot.")
		var flat: bool = data[sharp.offset + face_index] != 0 if not sharp.is_empty() else (not polygon.is_empty() and (integer(polygon, ["flag"], 1, 1) & 1) == 0)
		var indices := triangulate(points, corner_vertices.slice(start, end))
		if indices.is_empty():
			if end - start == 3:
				skipped += 1
				continue
			return failure("Could not triangulate Blender polygon %d (%d corners)." % [face_index, end - start])
		if not tools.has(slot):
			var tool := SurfaceTool.new()
			tool.begin(Mesh.PRIMITIVE_TRIANGLES)
			tools[slot] = tool
		var tool: SurfaceTool = tools[slot]
		tool.set_smooth_group(-1 if flat else 0)
		emitted += indices.size()
		_triangle_corners += indices.size()
		if _triangle_corners > MAX_CORNERS: return failure("Triangulated model exceeds 1.5 million triangle corners.")
		for index in indices:
			tool.set_uv(uvs[start + index])
			tool.add_vertex(points[corner_vertices[start + index]])
	if expected_corner != corners: return failure("Blender polygons do not cover the saved face corners.")
	if emitted == 0: return failure("Blender mesh contains no non-degenerate triangles.")
	if skipped > 0: note("Skipped %d zero-area triangles in %s." % [skipped, label(mesh, "Mesh")])
	var surfaces: Array[Dictionary] = []
	for slot in tools:
		if not progress("Generating model normals and tangents", 0.85): return failure(error)
		var tool: SurfaceTool = tools[slot]
		tool.generate_normals()
		tool.generate_tangents()
		tool.index()
		surfaces.append({"slot": slot, "arrays": tool.commit_to_arrays()})
	return {"ok": true, "surfaces": surfaces}

static func triangulate(points: PackedVector3Array, corners: PackedInt32Array) -> PackedInt32Array:
	var normal := Vector3.ZERO
	for index in corners.size():
		var a := points[corners[index]]
		var b := points[corners[(index + 1) % corners.size()]]
		normal += Vector3((a.y - b.y) * (a.z + b.z), (a.z - b.z) * (a.x + b.x), (a.x - b.x) * (a.y + b.y))
	if normal.length_squared() < 1.0e-30: return PackedInt32Array()
	var indices := PackedInt32Array([0, 1, 2])
	if corners.size() > 3:
		var axis := normal.abs().max_axis_index()
		var polygon := PackedVector2Array()
		for corner in corners:
			var point := points[corner]
			polygon.append(Vector2(point.y, point.z) if axis == 0 else (Vector2(point.x, point.z) if axis == 1 else Vector2(point.x, point.y)))
		indices = Geometry2D.triangulate_polygon(polygon)
	for index in range(0, indices.size(), 3):
		var a := points[corners[indices[index]]]
		var b := points[corners[indices[index + 1]]]
		var c := points[corners[indices[index + 2]]]
		if (b - a).cross(c - a).dot(normal) > 0:
			var swap := indices[index + 1]
			indices[index + 1] = indices[index + 2]
			indices[index + 2] = swap
	return indices

func _slots(object: Dictionary, mesh: Dictionary) -> Array:
	var mesh_count := integer(mesh, ["totcol"], 0, 2)
	var object_count := integer(object, ["totcol"], 0, 2)
	var count := maxi(mesh_count, object_count)
	if mini(mesh_count, object_count) < 0 or count > MAX_SLOTS:
		_fail("Excessive Blender material slots.")
		return []
	var mesh_slots := resolve_block(pointer(mesh, ["mat", "*mat"]), "", mesh_count * pointer_size)
	var object_slots := resolve_block(pointer(object, ["mat", "*mat"]), "", object_count * pointer_size)
	var bits := resolve_block(pointer(object, ["matbits"]), "", object_count)
	var result := []
	for index in count:
		var overridden := index < object_count and not bits.is_empty() and data[bits.offset + index] != 0
		var slots: Dictionary = object_slots if overridden else mesh_slots
		if index >= (object_count if overridden else mesh_count):
			_fail("Missing Blender material slot data.")
			return []
		if slots.is_empty() or (index + 1) * pointer_size > slots.length:
			_fail("Missing Blender material slot data.")
			return []
		var address := _pointer(slots.offset + index * pointer_size)
		var key := str(address)
		if not _material_cache.has(key):
			if _material_cache.size() >= 256:
				_fail("Blend model exceeds 256 unique materials.")
				return []
			_material_cache[key] = Materials.read_material(self, address)
		result.append(key)
	return result

static func materialize(decoded: Dictionary) -> Dictionary:
	if not decoded.get("ok", false): return decoded
	var root := Node3D.new()
	root.name = str(decoded.path).get_file().get_basename().validate_node_name()
	root.set_meta("gddraw_model_source", decoded.path)
	var notes := PackedStringArray([IMPORT_NOTE])
	notes.append_array(decoded.warnings)
	root.set_meta("gddraw_import_notes", notes)
	var material_cache := {}
	for key in decoded.materials: material_cache[key] = Materials.materialize(decoded.materials[key])
	var nodes := {}
	var meshes := {}
	for object in decoded.objects:
		var node: Node3D
		if not object.surfaces.is_empty():
			var key := str(object.mesh_key) + var_to_str(object.materials)
			if not meshes.has(key):
				var mesh := ArrayMesh.new()
				mesh.resource_local_to_scene = true
				for surface in object.surfaces:
					mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surface.arrays)
					var material: StandardMaterial3D = material_cache[object.materials[surface.slot]] if surface.slot < object.materials.size() else StandardMaterial3D.new()
					mesh.surface_set_material(mesh.get_surface_count() - 1, material)
				meshes[key] = mesh
			node = MeshInstance3D.new()
			node.mesh = meshes[key]
		else: node = Node3D.new()
		node.name = str(object.name).validate_node_name()
		node.transform = object.transform
		node.visible = object.visible
		nodes[object.address] = node
	for object in decoded.objects:
		var node: Node3D = nodes[object.address]
		var parent: Node3D = root if object.parent == 0 else nodes[object.parent]
		parent.add_child(node, true)
	return {"ok": true, "node": root, "path": decoded.path, "warnings": decoded.warnings}
