@tool
extends RefCounted
## Shared bounded Blend decoding and packed-image recovery. Never executes scripts, resolves linked libraries,
## evaluates shaders, or writes into the source directory.
## Format references: Blender BLO_core_blend_header.hh, BLO_core_bhead.hh,
## DNA_image_types.h / DNA_packedFile_types.h, and the Zstandard frame spec.
const MAX_INPUT := 256 * 1024 * 1024
const MAX_OUTPUT := 512 * 1024 * 1024
const MAX_IMAGE := 64 * 1024 * 1024
const MAX_BLOCKS := 200000
const MAX_IMAGES := 512
var data := PackedByteArray()
var pointer_size := 8
var blocks: Array[Dictionary] = []
var structures: Array[Dictionary] = []
var addresses := {}
var error := ""

static func read(path: String, job = null) -> Dictionary:
	var reader := new()
	if not reader.load_file(path, job): return failure(reader.error)
	return reader._images(path, job)

func load_file(path: String, job = null) -> bool:
	var input := FileAccess.open(path, FileAccess.READ)
	if job and job.cancelled(): return _fail("Import cancelled.")
	if not input or input.get_length() > MAX_INPUT: return _fail("Blend file is unreadable or exceeds 256 MiB.")
	var bytes := input.get_buffer(input.get_length())
	input.close()
	data = _expand(bytes, job)
	if not error.is_empty(): return false
	return _index(job)

static func failure(message: String) -> Dictionary:
	return {"ok": false, "message": message}

func _fail(message: String) -> bool:
	error = message
	return false

func _expand(bytes: PackedByteArray, job) -> PackedByteArray:
	if bytes.size() >= 7 and bytes.slice(0, 7).get_string_from_ascii() == "BLENDER": return bytes
	if bytes.size() >= 2 and bytes[0] == 31 and bytes[1] == 139:
		var unpacked := bytes.decompress_dynamic(MAX_OUTPUT, FileAccess.COMPRESSION_GZIP)
		if unpacked.is_empty(): _fail("Could not decompress this gzip Blend file.")
		return unpacked
	# Blender writes concatenated Zstandard frames. Inspect frame lengths and
	# declared output sizes before calling Godot's native decompressor.
	var output := PackedByteArray()
	var cursor := 0
	var frames := 0
	while cursor < bytes.size():
		if job and not job.report("Reading Blender data", float(cursor) / maxi(1, bytes.size())):
			_fail("Import cancelled.")
			return PackedByteArray()
		frames += 1
		if frames > MAX_BLOCKS or cursor + 8 > bytes.size(): break
		var magic := bytes.decode_u32(cursor)
		if magic & 0xfffffff0 == 0x184d2a50:
			var skipped := bytes.decode_u32(cursor + 4)
			if skipped > bytes.size() - cursor - 8: break
			cursor += 8 + skipped
			continue
		if magic != 0xfd2fb528: break
		var start := cursor
		var descriptor := bytes[cursor + 4]
		if descriptor & 0x18: break
		var single := (descriptor & 0x20) != 0
		var size_flag := descriptor >> 6
		var size_bytes: int = [1 if single else 0, 2, 4, 8][size_flag]
		var dictionary_bytes: int = [0, 1, 2, 4][descriptor & 3]
		cursor += 5 + (0 if single else 1)
		if cursor + dictionary_bytes + size_bytes > bytes.size(): break
		cursor += dictionary_bytes
		var expected := 0
		for index in size_bytes: expected |= int(bytes[cursor + index]) << (index * 8)
		if size_bytes == 2: expected += 256
		cursor += size_bytes
		if size_bytes == 0 or expected <= 0 or expected > MAX_OUTPUT - output.size():
			_fail("Blend compression has an unknown or excessive expanded size (limit 512 MiB).")
			return PackedByteArray()
		var last := false
		while not last:
			if cursor + 3 > bytes.size(): break
			var header := int(bytes[cursor]) | (int(bytes[cursor + 1]) << 8) | (int(bytes[cursor + 2]) << 16)
			last = (header & 1) != 0
			var kind := (header >> 1) & 3
			var length := header >> 3
			if kind == 3 or length > 131072: break
			cursor += 3 + (1 if kind == 1 else length)
			if cursor > bytes.size(): break
		if not last or cursor > bytes.size(): break
		if descriptor & 4: cursor += 4
		if cursor > bytes.size(): break
		var decoded := bytes.slice(start, cursor).decompress(expected, FileAccess.COMPRESSION_ZSTD)
		if decoded.size() != expected: break
		output.append_array(decoded)
	if cursor != bytes.size() or output.is_empty():
		_fail("Unsupported or damaged Blend compression.")
		return PackedByteArray()
	return output

func _index(job) -> bool:
	if data.size() < 12 or data.slice(0, 7).get_string_from_ascii() != "BLENDER": return _fail("Not a valid Blend file.")
	var modern := data.slice(7, 13).get_string_from_ascii() == "17-01v"
	var cursor := 17 if modern else 12
	if not modern:
		if data[7] not in [45, 95] or data[8] != 118: return _fail("Unsupported Blend header; little-endian Blender files are required.")
		pointer_size = 8 if data[7] == 45 else 4
	var header_size := 32 if modern else 16 + pointer_size
	var dna := PackedByteArray()
	var ended := false
	while cursor + header_size <= data.size() and blocks.size() < MAX_BLOCKS:
		if job and job.cancelled(): return _fail("Import cancelled.")
		var code := data.slice(cursor, cursor + 4).get_string_from_ascii()
		var length := data.decode_s64(cursor + 16) if modern else data.decode_s32(cursor + 4)
		var address := _pointer(cursor + 8)
		var schema := data.decode_s32(cursor + 4 if modern else cursor + 8 + pointer_size)
		var count := data.decode_s64(cursor + 24) if modern else data.decode_s32(cursor + 12 + pointer_size)
		cursor += header_size
		if length < 0 or length > data.size() - cursor or count < 0: return _fail("Damaged Blend data block.")
		if code == "ENDB":
			ended = true
			break
		var block := {"offset": cursor, "length": length, "schema": schema, "count": count, "address": address, "code": code}
		blocks.append(block)
		# Some Blender raw blocks can share addresses in different owners. Never
		# guess in that case; a packed image must have an unambiguous reference.
		if address != 0:
			addresses[address] = {} if addresses.has(address) else block
		if code == "DNA1":
			if length > 16 * 1024 * 1024: return _fail("Excessive Blend structure definitions.")
			dna = data.slice(cursor, cursor + length)
		cursor += length
	if not ended: return _fail("Incomplete Blend file or too many data blocks.")
	if dna.is_empty(): return _fail("Blend file has no structure definitions.")
	return _read_dna(dna, job)

func _read_dna(dna: PackedByteArray, job) -> bool:
	if dna.size() < 12 or dna.slice(0, 8).get_string_from_ascii() != "SDNANAME": return _fail("Invalid Blend structure definitions.")
	var cursor := 8
	var tables: Array = []
	for stage in 2:
		if cursor + 4 > dna.size(): return _fail("Truncated Blend structure table.")
		var count := dna.decode_u32(cursor)
		cursor += 4
		if count == 0 or count > 65536: return _fail("Excessive Blend structure table.")
		var strings := PackedStringArray()
		for index in count:
			var end := dna.find(0, cursor)
			if end < cursor or end - cursor > 4096: return _fail("Invalid Blend structure name.")
			strings.append(dna.slice(cursor, end).get_string_from_utf8())
			cursor = end + 1
		cursor = (cursor + 3) & ~3
		tables.append(strings)
		var tag := "TYPE" if stage == 0 else "TLEN"
		if dna.slice(cursor, cursor + 4).get_string_from_ascii() != tag: return _fail("Invalid Blend structure table marker.")
		cursor += 4
	var names: PackedStringArray = tables[0]
	var types: PackedStringArray = tables[1]
	if cursor + 2 * types.size() > dna.size(): return _fail("Truncated Blend type lengths.")
	var lengths: Array[int] = []
	for index in types.size(): lengths.append(dna.decode_u16(cursor + index * 2))
	cursor = (cursor + 2 * types.size() + 3) & ~3
	if cursor + 8 > dna.size() or dna.slice(cursor, cursor + 4).get_string_from_ascii() != "STRC": return _fail("Invalid Blend structures.")
	var count := dna.decode_u32(cursor + 4)
	cursor += 8
	if count > 65536: return _fail("Too many Blend structures.")
	var array_pattern := RegEx.new()
	array_pattern.compile("\\[([0-9]+)\\]")
	var total_fields := 0
	for index in count:
		if job and job.cancelled(): return _fail("Import cancelled.")
		if cursor + 4 > dna.size(): return _fail("Truncated Blend structure.")
		var type := dna.decode_u16(cursor)
		var fields := dna.decode_u16(cursor + 2)
		total_fields += fields
		if total_fields > MAX_BLOCKS: return _fail("Too many Blend structure fields.")
		cursor += 4
		if type >= types.size() or cursor + 4 * fields > dna.size(): return _fail("Invalid Blend structure fields.")
		var structure := {"name": types[type].get_slice("::", types[type].get_slice_count("::") - 1), "size": lengths[type], "fields": {}}
		var offset := 0
		for field in fields:
			var field_type := dna.decode_u16(cursor)
			var name_index := dna.decode_u16(cursor + 2)
			cursor += 4
			if field_type >= types.size() or name_index >= names.size(): return _fail("Invalid Blend field index.")
			var name := names[name_index]
			var size := pointer_size if name.contains("*") else lengths[field_type]
			for dimension in array_pattern.search_all(name):
				var amount := int(dimension.get_string(1))
				if amount > MAX_OUTPUT or size > MAX_OUTPUT / maxi(1, amount): return _fail("Excessive Blend array size.")
				size *= amount
			structure.fields[name.trim_prefix("*").get_slice("[", 0)] = {"offset": offset, "size": size, "type": types[field_type], "pointer": name.contains("*")}
			offset += size
		structure["valid_layout"] = offset == lengths[type]
		structures.append(structure)
	return true

func _pointer(offset: int) -> int:
	return data.decode_u64(offset) if pointer_size == 8 else data.decode_u32(offset)

func _field(block: Dictionary, name: String, minimum: int) -> int:
	if block.is_empty() or block.schema < 0 or block.schema >= structures.size(): return -1
	var structure: Dictionary = structures[block.schema]
	if not structure.valid_layout or not structure.fields.has(name): return -1
	var field: Dictionary = structure.fields[name]
	if field.size < minimum or field.offset + field.size > block.length: return -1
	return block.offset + field.offset

func _text(block: Dictionary, name: String) -> String:
	var offset := _field(block, name, 1)
	if offset < 0: return ""
	var size: int = structures[block.schema].fields[name].size
	var end := data.find(0, offset)
	if end < offset or end >= offset + size: return ""
	return data.slice(offset, end).get_string_from_utf8().replace("\\", "/")

func packed_image_file(block: Dictionary, path: String, index := 0, depth := 0) -> Dictionary:
	if depth > 1: return failure("Invalid packed-image list in Blend file.")
	var packed_offset := _field(block, "packedfile", pointer_size)
	if packed_offset < 0: return failure("Image has no packed-file field.")
	var packed_address := _pointer(packed_offset)
	if packed_address == 0:
		# Modern Images own an ImagePackedFile list; each record points to a PackedFile.
		var list_offset := _field(block, "packedfiles", pointer_size * 2)
		var first: Dictionary = addresses.get(_pointer(list_offset), {}) if list_offset >= 0 else {}
		if not first.is_empty():
			if first.schema < 0 or first.schema >= structures.size() or structures[first.schema].name != "ImagePackedFile": return failure("Invalid packed-image list in Blend file.")
			var next_offset := _field(first, "next", pointer_size)
			if next_offset >= 0 and _pointer(next_offset) != 0: return failure("Image sequences and tiled packed images are not supported.")
			return packed_image_file(first, path, index, depth + 1)
		return failure("Image is not packed; external textures are not read automatically.")
	var packed: Dictionary = addresses.get(packed_address, {})
	if packed.is_empty() or packed.schema < 0 or packed.schema >= structures.size() or structures[packed.schema].name != "PackedFile": return failure("Invalid packed-image reference in Blend file.")
	var size_offset := _field(packed, "size", 4)
	var data_offset := _field(packed, "data", pointer_size)
	if size_offset < 0 or data_offset < 0: return failure("Could not resolve a packed image in this Blend file.")
	var size := data.decode_s32(size_offset)
	var payload: Dictionary = addresses.get(_pointer(data_offset), {})
	if size <= 0 or size > MAX_IMAGE or payload.is_empty() or size > payload.length: return failure("Packed Blend image is damaged or exceeds 64 MiB.")
	var label := _text(block, "filepath")
	if label.is_empty(): label = _text(block, "name")
	if label.is_empty(): label = "Image_%d" % index
	return {"ok": true, "file": {"path": path, "label": label.get_file(), "blend_image": label, "bytes": data.slice(payload.offset, payload.offset + size)}, "packed_address": packed_address}

func _images(path: String, job) -> Dictionary:
	var files: Array[Dictionary] = []
	var seen := {}
	var total_bytes := 0
	for block in blocks:
		if job and job.cancelled(): return failure("Import cancelled.")
		if block.schema < 0 or block.schema >= structures.size(): continue
		if structures[block.schema].name not in ["ImagePackedFile", "Image"]: continue
		var packed_offset := _field(block, "packedfile", pointer_size)
		if packed_offset < 0: continue
		var packed_address := _pointer(packed_offset)
		if packed_address == 0 or seen.has(packed_address): continue
		var recovered := packed_image_file(block, path, files.size())
		if not recovered.ok: return recovered
		total_bytes += recovered.file.bytes.size()
		if total_bytes > MAX_OUTPUT: return failure("Packed Blend images exceed 512 MiB in total.")
		files.append(recovered.file)
		seen[packed_address] = true
		if files.size() > MAX_IMAGES: return failure("Blend file contains more than 512 packed images.")
	if files.is_empty(): return failure("No packed image textures found. This material may be procedural or reference external images. Export or bake its texture maps before importing.")
	return {"ok": true, "files": files}
