@tool
extends RefCounted
## Linear tangent-space directions, stored as opaque RGBA8 OpenGL normal maps.
const FLAT := Color(128.0 / 255.0, 128.0 / 255.0, 1.0, 1.0)

static func prepare(input: Image, strength := 1.0, directx := false, job = null) -> Image:
	var image: Image = input.duplicate()
	image.convert(Image.FORMAT_RGBA8)
	# Native packing lets the inner loop replace one RGBA pixel at a time.
	var pixels := image.get_data().to_int32_array()
	# RG has only 65,536 possible pairs. Compute each direction once rather than
	# repeating vector reconstruction/normalization for millions of pixels.
	var lookup := PackedInt32Array()
	lookup.resize(65536)
	for start in range(0, pixels.size(), 65536):
		# Cancel between small batches when a newer library selection replaces us.
		if job and job.cancelled(): return null
		for i in range(start, mini(start + 65536, pixels.size())):
			var key := pixels[i] & 65535
			var encoded := lookup[key]
			if encoded == 0:
				var x := (key & 255) / 127.5 - 1.0
				var y := (key >> 8) / 127.5 - 1.0
				if directx: y = -y
				var normal := Vector3(x, y, sqrt(maxf(0, 1.0 - x * x - y * y))).normalized()
				normal = Vector3(0, 0, 1).lerp(normal, strength).normalized()
				encoded = roundi((normal.x * 0.5 + 0.5) * 255) | (roundi((normal.y * 0.5 + 0.5) * 255) << 8) | (roundi((normal.z * 0.5 + 0.5) * 255) << 16) | (255 << 24)
				lookup[key] = encoded
			pixels[i] = encoded
	image.set_data(image.get_width(), image.get_height(), false, Image.FORMAT_RGBA8, pixels.to_byte_array())
	return image

static func convert_input(input: Image, directx: bool) -> Image:
	# Godot reconstructs Z itself for the draft preview. Canonicalize only when
	# creating the immutable painting source, after the user chooses strength.
	if not directx: return input
	var image: Image = input.duplicate()
	image.convert(Image.FORMAT_RGBA8)
	var bytes := image.get_data()
	for i in range(1, bytes.size(), 4): bytes[i] = 255 - bytes[i]
	image.set_data(image.get_width(), image.get_height(), false, Image.FORMAT_RGBA8, bytes)
	return image

static func normalize_composite(image: Image) -> void:
	# Encoded RGB blending is affine-equivalent to weighted direction blending.
	# Normalize once after groups and the neutral background have contributed.
	var bytes := image.get_data()
	# Untouched preview tiles are already opaque flat normals. Check exact pixel
	# equality natively instead of visiting every pixel in GDScript. Inspect the
	# first pixel before allocating packed data so detailed tiles usually bypass
	# this check. Mixed/transparent tiles retain the existing normalization path.
	if not image.has_mipmaps() and bytes.size() >= 4 and bytes[0] == 128 and bytes[1] == 128 and bytes[2] == 255 and bytes[3] == 255:
		var pixels := bytes.to_int32_array()
		if pixels.count(pixels[0]) == pixels.size(): return
	for i in range(0, bytes.size(), 4):
		if bytes[i + 3] == 0 or (bytes[i] == 128 and bytes[i + 1] == 128 and bytes[i + 2] == 255): continue
		var normal := Vector3(bytes[i] / 127.5 - 1, bytes[i + 1] / 127.5 - 1, bytes[i + 2] / 127.5 - 1)
		if normal.length_squared() < 0.0001: normal = Vector3(0, 0, 1)
		else: normal = normal.normalized()
		bytes[i] = roundi((normal.x * 0.5 + 0.5) * 255)
		bytes[i + 1] = roundi((normal.y * 0.5 + 0.5) * 255)
		bytes[i + 2] = roundi((normal.z * 0.5 + 0.5) * 255)
	image.set_data(image.get_width(), image.get_height(), false, Image.FORMAT_RGBA8, bytes)

static func has_maps(nodes: Array) -> bool:
	for node in nodes:
		if not node.visible or node.opacity <= 0: continue
		if node.has_method("is_group") and node.is_group():
			if has_maps(node.children): return true
		elif node.has_method("get_source"):
			if node.get_source().has_image(&"normal"): return true
		elif node.is_material_layer() and node.material_payload.get_source().has_image(&"normal"): return true
	return false
