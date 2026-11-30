extends RefCounted
## Synthetic SDNA files; no downloaded model is included with the test suite.
var pointer_size := 8
var modern := false
var records: Array[Dictionary] = []
var definitions := {
	"ID": [["char", "name[66]"], ["char", "_pad[6]"], ["void", "*lib"]],
	"ListBase": [["void", "*first"], ["void", "*last"]],
	"ModifierData": [["void", "*next"], ["void", "*prev"], ["char", "name[64]"], ["int", "mode"], ["int", "_pad"]],
	"SubsurfModifierData": [["ModifierData", "modifier"]],
	"CustomDataLayer": [["int", "type"], ["int", "active_rnd"], ["char", "name[68]"], ["char", "_pad[4]"], ["void", "*data"]],
	"CustomData": [["CustomDataLayer", "*layers"], ["int", "totlayer"], ["int", "_pad"], ["void", "*external"]],
	"MVert": [["float", "co[3]"]],
	"MLoop": [["int", "v"]],
	"MPoly": [["int", "loopstart"], ["int", "totloop"], ["short", "mat_nr"], ["char", "flag"], ["char", "_pad"]],
	"MLoopUV": [["float", "uv[2]"], ["int", "flag"]],
	"Mesh": [["ID", "id"], ["void", "*key"], ["Material", "**mat"], ["short", "totcol"], ["short", "_pad"], ["int", "totvert"], ["int", "totpoly"], ["int", "totloop"], ["int", "*poly_offset_indices"], ["CustomData", "vdata"], ["CustomData", "ldata"], ["CustomData", "pdata"], ["MVert", "*mvert"], ["MLoop", "*mloop"], ["MPoly", "*mpoly"]],
	"Object": [["ID", "id"], ["short", "type"], ["short", "totcol"], ["int", "_pad"], ["Object", "*parent"], ["Mesh", "*data"], ["void", "*adt"], ["void", "*pose"], ["void", "*dup_group"], ["Material", "**mat"], ["char", "*matbits"], ["ListBase", "modifiers"], ["ListBase", "constraints"], ["float", "loc[3]"], ["float", "dloc[3]"], ["float", "size[3]"], ["float", "dscale[3]"], ["float", "rot[3]"], ["float", "drot[3]"], ["float", "quat[4]"], ["float", "dquat[4]"], ["float", "parentinv[16]"], ["short", "rotmode"], ["char", "restrictflag"], ["char", "_pad2"]],
	"Material": [["ID", "id"], ["float", "r"], ["float", "g"], ["float", "b"], ["float", "roughness"], ["float", "metallic"], ["char", "use_nodes"], ["char", "_pad[3]"], ["bNodeTree", "*nodetree"]],
	"bNodeTree": [["ListBase", "nodes"], ["ListBase", "links"]],
	"bNode": [["bNode", "*next"], ["bNode", "*prev"], ["ListBase", "inputs"], ["char", "idname[64]"], ["short", "custom1"], ["short", "_pad"], ["Image", "*id"], ["void", "*storage"]],
	"bNodeSocket": [["bNodeSocket", "*next"], ["bNodeSocket", "*prev"], ["char", "identifier[64]"], ["void", "*default_value"]],
	"bNodeLink": [["bNodeLink", "*next"], ["bNodeLink", "*prev"], ["bNode", "*fromnode"], ["bNode", "*tonode"], ["bNodeSocket", "*fromsock"], ["bNodeSocket", "*tosock"]],
	"bNodeSocketValueRGBA": [["float", "value[4]"]],
	"bNodeSocketValueFloat": [["float", "value"]],
	"NodeShaderNormalMap": [["int", "space"], ["char", "uv_map[64]"]],
	"ColorManagedColorspaceSettings": [["char", "name[64]"]],
	"Image": [["short", "source"], ["short", "_pad"], ["char", "name[128]"], ["PackedFile", "*packedfile"], ["ColorManagedColorspaceSettings", "colorspace_settings"]],
	"PackedFile": [["int", "size"], ["int", "seek"], ["void", "*data"]],
	"Raw": [["char", "byte"]],
}
var sizes := {"char": 1, "short": 2, "int": 4, "float": 4, "void": 0}

func _init(pointer := 8, new_header := false) -> void:
	pointer_size = pointer
	modern = new_header
	for type in definitions: _size(type)

func _size(type: String) -> int:
	if sizes.has(type): return sizes[type]
	var size := 0
	for field in definitions[type]: size += pointer_size if str(field[1]).contains("*") else _size(field[0]) * _count(field[1])
	sizes[type] = size
	return size

func _count(name: String) -> int:
	var start := name.find("[")
	return int(name.substr(start + 1).trim_suffix("]")) if start >= 0 else 1

func add(type: String, values: Variant, count := 1) -> int:
	var address := 65536 * (records.size() + 1)
	records.append({"type": type, "values": values, "count": count, "address": address})
	return address

func values(address: int) -> Dictionary:
	return records[address / 65536 - 1].values

func raw_floats(values: Array) -> int:
	var bytes := PackedByteArray()
	bytes.resize(values.size() * 4)
	for index in values.size(): bytes.encode_float(index * 4, values[index])
	return add("Raw", bytes)

func raw_ints(values: Array) -> int:
	var bytes := PackedByteArray()
	bytes.resize(values.size() * 4)
	for index in values.size(): bytes.encode_s32(index * 4, values[index])
	return add("Raw", bytes)

func pointers(values: Array) -> int:
	var bytes := PackedByteArray()
	for value in values: _number(bytes, value, pointer_size)
	return add("Raw", bytes)

func _number(bytes: PackedByteArray, value: int, length: int) -> void:
	for index in length: bytes.append((value >> (index * 8)) & 255)

func _encode(type: String, values: Dictionary) -> PackedByteArray:
	var bytes := PackedByteArray()
	for field in definitions[type]:
		var declaration: String = field[1]
		var name := declaration.replace("*", "").get_slice("[", 0)
		var count := _count(declaration)
		var value: Variant = values.get(name)
		if declaration.contains("*"):
			_number(bytes, int(value) if value != null else 0, pointer_size)
		elif field[0] == "char":
			var text := str(value).to_utf8_buffer() if value is String else PackedByteArray()
			if value is int: text.append(value)
			text.resize(count)
			bytes.append_array(text)
		elif field[0] in ["int", "short", "float"]:
			var array: Array = value if value is Array else [value]
			for index in count:
				var entry: Variant = array[index] if index < array.size() and array[index] != null else 0
				if field[0] == "float":
					var number := PackedByteArray()
					number.resize(4)
					number.encode_float(0, entry)
					bytes.append_array(number)
				else: _number(bytes, entry, sizes[field[0]])
		else: bytes.append_array(_encode(field[0], value if value is Dictionary else {}))
	return bytes

func _block(code: String, payload: PackedByteArray, address: int, schema: int, count: int) -> PackedByteArray:
	var bytes := code.to_ascii_buffer()
	if modern:
		_number(bytes, schema, 4)
		_number(bytes, address, 8)
		_number(bytes, payload.size(), 8)
		_number(bytes, count, 8)
	else:
		_number(bytes, payload.size(), 4)
		_number(bytes, address, pointer_size)
		_number(bytes, schema, 4)
		_number(bytes, count, 4)
	bytes.append_array(payload)
	return bytes

func _pad(bytes: PackedByteArray) -> void:
	while bytes.size() % 4: bytes.append(0)

func build() -> PackedByteArray:
	var names: Array[String] = []
	var types: Array = sizes.keys()
	for type in definitions:
		for field in definitions[type]:
			if field[1] not in names: names.append(field[1])
	var dna := "SDNANAME".to_ascii_buffer()
	_number(dna, names.size(), 4)
	for name in names: dna.append_array(name.to_ascii_buffer()); dna.append(0)
	_pad(dna)
	dna.append_array("TYPE".to_ascii_buffer())
	_number(dna, types.size(), 4)
	for type in types: dna.append_array(str(type).to_ascii_buffer()); dna.append(0)
	_pad(dna)
	dna.append_array("TLEN".to_ascii_buffer())
	for type in types: _number(dna, sizes[type], 2)
	_pad(dna)
	dna.append_array("STRC".to_ascii_buffer())
	_number(dna, definitions.size(), 4)
	for type in definitions:
		_number(dna, types.find(type), 2)
		_number(dna, definitions[type].size(), 2)
		for field in definitions[type]:
			_number(dna, types.find(field[0]), 2)
			_number(dna, names.find(field[1]), 2)
	var output := ("BLENDER17-01v0502" if modern else ("BLENDER-v402" if pointer_size == 8 else "BLENDER_v302")).to_ascii_buffer()
	for record in records:
		var payload := PackedByteArray()
		if record.values is PackedByteArray: payload = record.values
		elif record.values is Array:
			for value in record.values: payload.append_array(_encode(record.type, value))
		else: payload = _encode(record.type, record.values)
		output.append_array(_block("DATA", payload, record.address, definitions.keys().find(record.type), record.count))
	output.append_array(_block("DNA1", dna, 0, 0, 1))
	output.append_array(_block("ENDB", PackedByteArray(), 0, 0, 0))
	return output

func basic(with_image := true) -> Dictionary:
	var material := add("Material", {"id": {"name": "MATest Material"}, "r": 0.5, "g": 0.25, "b": 0.1, "roughness": 0.6, "metallic": 0.2, "use_nodes": 1})
	var positions := raw_floats([0, 0, 0, 1, 0, 0, 1, 1, 0, 0, 1, 0])
	var corners := raw_ints([0, 1, 2, 0, 2, 3])
	var uvs := raw_floats([0, 0, 1, 0, 1, 1, 0.5, 0, 1, 1, 0, 1])
	var offsets := raw_ints([0, 3, 6])
	var vertex_layers := add("CustomDataLayer", {"name": "position", "type": 48, "data": positions})
	var corner_layers := add("CustomDataLayer", [{"name": ".corner_vert", "type": 11, "data": corners}, {"name": "UVMap", "type": 49, "data": uvs}], 2)
	var slots := pointers([material])
	var mesh := add("Mesh", {"id": {"name": "MEMesh"}, "totvert": 4, "totpoly": 2, "totloop": 6, "totcol": 1, "mat": slots, "poly_offset_indices": offsets, "vdata": {"layers": vertex_layers, "totlayer": 1}, "ldata": {"layers": corner_layers, "totlayer": 2}})
	var object := add("Object", object_values("OBModel", mesh))
	var info := {"object": object, "mesh": mesh, "material": material, "corners": corners, "uvs": uvs, "offsets": offsets, "corner_layers": corner_layers, "slots": slots}
	if with_image: info.merge(shader(material))
	return info

func object_values(name: String, mesh: int) -> Dictionary:
	return {"id": {"name": name}, "type": 1 if mesh != 0 else 0, "data": mesh, "size": [1, 1, 1], "dscale": [1, 1, 1], "quat": [1, 0, 0, 0], "dquat": [1, 0, 0, 0], "parentinv": [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]}

func socket(identifier: String, type: String, value: Variant) -> int:
	return add("bNodeSocket", {"identifier": identifier, "default_value": add(type, {"value": value})})

func shader(material: int) -> Dictionary:
	var image := Image.create_empty(2, 2, false, Image.FORMAT_RGBA8)
	image.fill(Color.RED)
	image.set_pixel(0, 1, Color.BLUE)
	var png := image.save_png_to_buffer()
	var packed := add("PackedFile", {"size": png.size(), "data": add("Raw", png)})
	var image_id := add("Image", {"source": 1, "name": "texture.png", "packedfile": packed, "colorspace_settings": {"name": "sRGB"}})
	var base := socket("Base Color", "bNodeSocketValueRGBA", [1, 1, 1, 1])
	var rough := socket("Roughness", "bNodeSocketValueFloat", 0.4)
	var metal := socket("Metallic", "bNodeSocketValueFloat", 0.3)
	values(base).next = rough
	values(rough).next = metal
	var principled := add("bNode", {"idname": "ShaderNodeBsdfPrincipled", "inputs": {"first": base, "last": metal}})
	var surface := add("bNodeSocket", {"identifier": "Surface"})
	var output := add("bNode", {"idname": "ShaderNodeOutputMaterial", "inputs": {"first": surface, "last": surface}})
	var texture := add("bNode", {"idname": "ShaderNodeTexImage", "id": image_id})
	values(principled).next = output
	values(output).next = texture
	var color_output := add("bNodeSocket", {"identifier": "Color"})
	var color_link := add("bNodeLink", {"fromnode": texture, "fromsock": color_output, "tosock": base})
	var shader_link := add("bNodeLink", {"fromnode": principled, "fromsock": add("bNodeSocket", {"identifier": "BSDF"}), "tosock": surface})
	values(color_link).next = shader_link
	var tree := add("bNodeTree", {"nodes": {"first": principled, "last": texture}, "links": {"first": color_link, "last": shader_link}})
	values(material).nodetree = tree
	return {"base_socket": base, "rough_socket": rough, "principled": principled, "texture": texture, "image": image_id, "color_link": color_link, "color_output": color_output, "shader_link": shader_link, "tree": tree}
