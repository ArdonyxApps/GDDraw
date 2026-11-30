@tool
extends RefCounted
## A small explicit Principled/image subset. Unsupported graphs retain neutral defaults with notes.
const Importer := preload("res://addons/GDDraw/gddraw_material_import.gd")
const Library := preload("res://addons/GDDraw/gddraw_material_library.gd")
var r
var _links := {}
var _visiting := {}
var _name := "Material"

static func read_material(reader, address: int) -> Dictionary:
	var parser := new()
	parser.r = reader
	return parser._read(address)

func _note(message: String) -> void: r.note(_name + ": " + message)

func _read(address: int) -> Dictionary:
	var result := {"name": "Material", "albedo": Color.WHITE, "roughness": 0.5, "metallic": 0.0, "emission": Color.BLACK, "images": {}}
	if address == 0: return result
	var material: Dictionary = r.resolve_block(address, "Material")
	if material.is_empty(): return result
	_name = r.label(material, "Material")
	result.name = _name
	result.albedo = Color(r.number(material, ["r"], 0.8), r.number(material, ["g"], 0.8), r.number(material, ["b"], 0.8)).linear_to_srgb()
	result.roughness = clampf(r.number(material, ["roughness"], 0.5), 0, 1)
	result.metallic = clampf(r.number(material, ["metallic"]), 0, 1)
	if not _valid_color(result.albedo) or not is_finite(result.roughness) or not is_finite(result.metallic):
		r._fail("Non-finite or unsupported material constants.")
		return result
	if r.integer(material, ["use_nodes"], 1, 1) == 0: return result
	var tree: Dictionary = r.resolve_block(r.pointer(material, ["nodetree"]), "bNodeTree")
	if tree.is_empty(): return result
	var nodes: Array = r.linked(tree, ["nodes"], "bNode", 256)
	for link in r.linked(tree, ["links"], "bNodeLink", 1024):
		var socket: int = r.pointer(link, ["tosock"])
		if _links.has(socket):
			_note("Multiple shader links to one input are not converted.")
			return result
		_links[socket] = link
	var outputs := nodes.filter(func(node): return r._text(node, "idname") == "ShaderNodeOutputMaterial")
	if outputs.size() != 1:
		_note("Multiple or missing material outputs are not converted.")
		return result
	var surface := _input(outputs[0], "Surface")
	var shader := _from(surface)
	if r._text(shader, "idname") != "ShaderNodeBsdfPrincipled" or _output(surface) not in ["", "BSDF"]:
		_note("Only a direct Principled BSDF surface is converted; shader groups and procedural shaders use material defaults.")
		return result
	var base := _color(_input(shader, "Base Color"), 0)
	if base.has("image"):
		result.images[&"albedo"] = base.image
		result.albedo = Color.WHITE
	elif base.has("color"): result.albedo = base.color.linear_to_srgb()
	for channel in [&"roughness", &"metallic"]:
		var socket := _input(shader, "Roughness" if channel == &"roughness" else "Metallic")
		if not _from(socket).is_empty():
			var image := _image_node(_from(socket), "scalar") if _output(socket) in ["", "Color"] else null
			if image:
				image = image.duplicate()
				image.convert(Image.FORMAT_R8)
				result.images[channel] = image
				result[channel] = 1.0
			else: _note("Unsupported %s shader input uses its saved constant." % channel)
		else: result[channel] = clampf(_float(socket, result[channel]), 0, 1)
	var normal_socket := _input(shader, "Normal")
	var normal := _from(normal_socket)
	if not normal.is_empty():
		if r._text(normal, "idname") == "ShaderNodeNormalMap" and _output(normal_socket) in ["", "Normal"]:
			var storage: Dictionary = r.resolve_block(r.pointer(normal, ["storage"]), "NodeShaderNormalMap")
			var color_socket := _input(normal, "Color")
			if _int(storage, "space", 0) == 0 and r._text(storage, "uv_map").is_empty() and _from(_input(normal, "Strength")).is_empty() and _output(color_socket) in ["", "Color"]:
				var image := _image_node(_from(color_socket), "data")
				if image and _reserve_pixels(image):
					var prepared := Library.Source.NormalMap.prepare(image, clampf(_float(_input(normal, "Strength"), 1), 0, 10), false, r._job)
					if prepared: result.images[&"normal"] = prepared
		if not result.images.has(&"normal"): _note("Unsupported normal or bump nodes were not converted.")
	if not _from(_input(outputs[0], "Displacement")).is_empty(): _note("Shader displacement is not evaluated; saved mesh geometry is retained.")
	# The importer deliberately converts a small subset, and discloses other active inputs.
	for identifier in ["Alpha", "Transmission Weight", "Transmission", "Subsurface Weight", "Subsurface", "Coat Weight", "Clearcoat"]:
		var socket := _input(shader, identifier)
		var baseline := 1.0 if identifier == "Alpha" else 0.0
		if not _from(socket).is_empty() or not is_equal_approx(_float(socket, baseline), baseline):
			_note("Transparency, subsurface and coat effects are not converted.")
	var emission_socket := _input(shader, "Emission Color")
	if emission_socket.is_empty(): emission_socket = _input(shader, "Emission")
	if not emission_socket.is_empty():
		var strength_socket := _input(shader, "Emission Strength")
		var strength := _float(strength_socket, 1.0)
		if not _from(strength_socket).is_empty() or strength < 0 or strength > Library.Source.Emission.MAX_STRENGTH:
			_note("Unsupported emission strength; emission was left off.")
		else:
			var emission := _color(emission_socket, 0, "Emission")
			if emission.has("image"):
				if _reserve_pixels(emission.image):
					var prepared := Library.Source.Emission.prepare(emission.image, Color.WHITE, strength, BaseMaterial3D.EMISSION_OP_MULTIPLY, r._job)
					if prepared: result.images[&"emission"] = prepared
			elif emission.has("color"): result.emission = emission.color * strength
			else: _note("Unsupported emission nodes; emission was left off.")
			result.emission.a = 1.0
	return result

func _input(node: Dictionary, identifier: String) -> Dictionary:
	if node.is_empty(): return {}
	for socket in r.linked(node, ["inputs"], "bNodeSocket", 128):
		if r._text(socket, "identifier") == identifier: return socket
	return {}

func _from(socket: Dictionary) -> Dictionary:
	if socket.is_empty() or not _links.has(socket.get("address", 0)): return {}
	return r.resolve_block(r.pointer(_links[socket.address], ["fromnode"]), "bNode")

func _float(socket: Dictionary, fallback: float) -> float:
	if not _from(socket).is_empty(): return fallback
	var value: Dictionary = r.resolve_block(r.pointer(socket, ["default_value"]), "bNodeSocketValueFloat")
	var result: float = r.number(value, ["value"], fallback)
	if not is_finite(result): r._fail("Non-finite material socket value.")
	return result if is_finite(result) else fallback

func _output(socket: Dictionary) -> String:
	if socket.is_empty() or not _links.has(socket.get("address", 0)): return ""
	var output: Dictionary = r.resolve_block(r.pointer(_links[socket.address], ["fromsock"]), "bNodeSocket")
	return r._text(output, "identifier")

func _int(block: Dictionary, name: String, fallback := 0) -> int:
	if block.is_empty(): return fallback
	var definition: Dictionary = r.structures[block.schema]
	if not definition.fields.has(name): return fallback
	return r.integer(block, [name], fallback, mini(4, int(definition.fields[name].size)))

func _color(socket: Dictionary, depth: int, purpose := "Base Color") -> Dictionary:
	if depth > 16 or socket.is_empty(): return {}
	var node := _from(socket)
	if node.is_empty():
		var value: Dictionary = r.resolve_block(r.pointer(socket, ["default_value"]), "bNodeSocketValueRGBA")
		var offset: int = r.field(value, ["value"], 16)
		if offset < 0: return {}
		var color := Color(r.data.decode_float(offset), r.data.decode_float(offset + 4), r.data.decode_float(offset + 8), 1)
		return {"color": color} if _valid_color(color) else {}
	if _visiting.has(node.address):
		_note("Cyclic shader graph is not converted.")
		return {}
	_visiting[node.address] = true
	var result := {}
	var type: String = r._text(node, "idname")
	if type == "ShaderNodeTexImage":
		var image := _image_node(node) if _output(socket) in ["", "Color"] else null
		if image: result = {"image": image}
		else: _note("Unsupported image output was not assigned to %s." % purpose)
	elif type in ["ShaderNodeMix", "ShaderNodeMixRGB"]:
		if _output(socket) not in ["", "Color", "Result_Color"]:
			_visiting.erase(node.address)
			_note("Unsupported Mix output was not assigned to %s." % purpose)
			return {}
		var blend := _int(node, "custom1")
		var factor_socket := "Fac"
		var a_socket := "Color1"
		var b_socket := "Color2"
		if type == "ShaderNodeMix":
			var storage: Dictionary = r.resolve_block(r.pointer(node, ["storage"]), "NodeShaderMix")
			blend = _int(storage, "blend_type", -1)
			if _int(storage, "data_type", -1) != 2: blend = -1
			factor_socket = "Factor_Float"
			a_socket = "A_Color"
			b_socket = "B_Color"
		var factor := _input(node, factor_socket)
		if blend in [0, 2] and _from(factor).is_empty():
			result = _mix(_color(_input(node, a_socket), depth + 1, purpose), _color(_input(node, b_socket), depth + 1, purpose), clampf(_float(factor, 0.5), 0, 1), blend)
	else: _note("Unsupported %s node '%s' was not converted." % [purpose, type])
	_visiting.erase(node.address)
	if result.is_empty() and type in ["ShaderNodeMix", "ShaderNodeMixRGB"]: _note("Only constant-factor Color Mix and Multiply nodes are converted.")
	return result

func _reserve_pixels(image: Image) -> bool:
	var count := image.get_width() * image.get_height()
	if count > Importer.MAX_PIXELS * 2 - r._prepared_pixels:
		return r._fail("Prepared model textures exceed 128 megapixels in total.")
	r._prepared_pixels += count
	return true

func _image_node(node: Dictionary, mode := "color") -> Image:
	var image := _packed_image(node)
	if not image: return null
	var address: int = r.pointer(node, ["id"])
	var block: Dictionary = r.resolve_block(address, "Image")
	var settings: Dictionary = r.sub(block, ["colorspace_settings"], "ColorManagedColorspaceSettings")
	var colorspace: String = r._text(settings, "name") if not settings.is_empty() else "sRGB"
	var linear := colorspace in ["Non-Color", "Raw", "Linear", "Linear Rec.709"]
	if not linear and colorspace != "sRGB":
		_note("Unsupported image color space '%s'; texture was left unassigned." % colorspace)
		return null
	if mode == "color" and not linear: return image
	if mode == "data" and linear: return image
	var key := "%d:%s" % [address, mode]
	if r._prepared_images.has(key): return r._prepared_images[key]
	if not _reserve_pixels(image): return null
	var pixels := image.get_data()
	for index in range(0, pixels.size(), 4):
		if index % 65536 == 0 and not r.progress("Preparing material channels", 0.9): return null
		var color := Color(pixels[index] / 255.0, pixels[index + 1] / 255.0, pixels[index + 2] / 255.0)
		if not linear: color = color.srgb_to_linear()
		if mode == "color": color = color.linear_to_srgb()
		elif mode == "scalar":
			var value := color.r * 0.2126 + color.g * 0.7152 + color.b * 0.0722
			color = Color(value, value, value)
		for channel in 3: pixels[index + channel] = clampi(roundi(color[channel] * 255), 0, 255)
	var output := Image.create_from_data(image.get_width(), image.get_height(), false, Image.FORMAT_RGBA8, pixels)
	r._prepared_images[key] = output
	return output

func _packed_image(node: Dictionary) -> Image:
	if node.is_empty() or r._text(node, "idname") != "ShaderNodeTexImage": return null
	if not _from(_input(node, "Vector")).is_empty():
		_note("Texture coordinate/mapping nodes are not converted; this texture was left unassigned.")
		return null
	var image_address: int = r.pointer(node, ["id"])
	if r._image_cache.has(image_address): return r._image_cache[image_address]
	var image: Dictionary = r.resolve_block(image_address, "Image")
	if image.is_empty(): return null
	if r.integer(image, ["source"], 1, 2) != 1:
		_note("Only single packed image textures are supported.")
		return null
	var recovered: Dictionary = r.packed_image_file(image, "")
	if not recovered.ok:
		_note(recovered.message)
		return null
	var file: Dictionary = recovered.file
	# Packed images can have extensionless names. Use their signatures, never a guessed channel.
	var bytes: PackedByteArray = file.bytes
	var extension := ""
	if bytes.size() >= 8 and bytes.slice(0, 8) == PackedByteArray([137, 80, 78, 71, 13, 10, 26, 10]): extension = "png"
	elif bytes.size() >= 2 and bytes[0] == 255 and bytes[1] == 216: extension = "jpg"
	elif bytes.size() >= 12 and bytes.slice(8, 12).get_string_from_ascii() == "WEBP": extension = "webp"
	if extension.is_empty():
		_note("Packed image format is unsupported; use PNG, JPEG, or WebP.")
		return null
	file.blend_image = "Packed image." + extension
	var dimensions := Importer.image_dimensions(bytes, extension)
	if dimensions.x * dimensions.y > Importer.MAX_PIXELS - r._image_pixels:
		r._fail("Packed model textures exceed 64 megapixels in total.")
		return null
	var loaded := Importer.load_image(file, {}, false, r._job)
	if not loaded.ok:
		_note(loaded.message)
		return null
	# Supported color/scalar/normal inputs use RGB; their image alpha is not linked.
	loaded.image.convert(Image.FORMAT_RGB8)
	loaded.image.convert(Image.FORMAT_RGBA8)
	r._image_pixels += dimensions.x * dimensions.y
	r._image_cache[image_address] = loaded.image
	return loaded.image

func _mix(a: Dictionary, b: Dictionary, factor: float, mode: int) -> Dictionary:
	if a.is_empty() or b.is_empty(): return {}
	if factor == 0: return a
	if factor == 1 and mode == 0: return b
	if a.has("color") and b.has("color"): return {"color": a.color.lerp(b.color if mode == 0 else a.color * b.color, factor)}
	var image: Image = a.get("image", b.get("image"))
	if a.has("image") and b.has("image"):
		_note("Mixing two texture images is not supported in this pass.")
		return {}
	if not _reserve_pixels(image): return {}
	var output := image.duplicate() as Image
	var lookup := PackedByteArray()
	lookup.resize(768)
	for index in 256:
		var linear := Color(index / 255.0, index / 255.0, index / 255.0).srgb_to_linear()
		var left: Color = linear if a.has("image") else a.color
		var right: Color = linear if b.has("image") else b.color
		var mixed := left.lerp(right if mode == 0 else left * right, factor).linear_to_srgb()
		for channel in 3: lookup[channel * 256 + index] = clampi(roundi(mixed[channel] * 255), 0, 255)
	var pixels := output.get_data()
	for index in range(0, pixels.size(), 4):
		if index % 65536 == 0 and not r.progress("Preparing material color", 0.9): return {}
		for channel in 3: pixels[index + channel] = lookup[channel * 256 + pixels[index + channel]]
		pixels[index + 3] = 255
	output.set_data(image.get_width(), image.get_height(), false, Image.FORMAT_RGBA8, pixels)
	return {"image": output}

static func _valid_color(color: Color) -> bool:
	for channel in 4:
		if not is_finite(color[channel]) or color[channel] < 0 or color[channel] > 1: return false
	return true

static func materialize(decoded: Dictionary) -> StandardMaterial3D:
	var source = Library.Source.create(decoded.albedo, decoded.roughness, decoded.metallic, decoded.images, 1.0, {}, true, decoded.get("emission", Color.BLACK))
	var material := Library.material_from_choice({"name": decoded.name, "source": source})
	material.resource_local_to_scene = true
	return material
