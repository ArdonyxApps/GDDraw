@tool
extends RefCounted
## Godot's PNG loader strips 16-bit samples. Preserve red/luminance for height.
## Native decoding validates the PNG first; inflate is bounded by its dimensions.
static func decode(bytes: PackedByteArray, job = null) -> Dictionary:
	if bytes.size() < 33 or bytes.slice(0, 8) != PackedByteArray([137,80,78,71,13,10,26,10]) or bytes[24] != 16:
		return failure("Expected a 16-bit height PNG.")
	var width := big32(bytes, 16)
	var height := big32(bytes, 20)
	var channels: int = {0: 1, 2: 3, 4: 2, 6: 4}.get(int(bytes[25]), 0)
	if width < 1 or height < 1 or width > 16384 or height > 16384 or width * height > 64 * 1024 * 1024 or channels == 0:
		return failure("Invalid height PNG dimensions or color format.")
	var pixel_bytes := channels * 2
	var passes := [[0,0,1,1]] if bytes[28] == 0 else [[0,0,8,8],[4,0,8,8],[0,4,4,8],[2,0,4,4],[0,2,2,4],[1,0,2,2],[0,1,1,2]]
	var expanded := 0
	for pass_info in passes:
		var w := maxi(0, ceili(float(width - pass_info[0]) / pass_info[2]))
		var h := maxi(0, ceili(float(height - pass_info[1]) / pass_info[3]))
		if w > 0: expanded += (w * pixel_bytes + 1) * h
	if expanded > 256 * 1024 * 1024: return failure("The decoded height PNG exceeds 256 MiB.")
	var validator := Image.new()
	if validator.load_png_from_buffer(bytes) != OK: return failure("Could not decode height PNG.")
	validator = null
	var compressed := PackedByteArray()
	var offset := 8
	while offset + 12 <= bytes.size():
		var length := big32(bytes, offset)
		if length > bytes.size() - offset - 12: return failure("Truncated height PNG chunk.")
		if bytes.slice(offset + 4, offset + 8).get_string_from_ascii() == "IDAT":
			compressed.append_array(bytes.slice(offset + 8, offset + 8 + length))
		offset += length + 12
	var raw := compressed.decompress(expanded, FileAccess.COMPRESSION_DEFLATE)
	if raw.size() != expanded: return failure("Invalid height PNG raster size.")
	var values := PackedFloat32Array()
	values.resize(width * height)
	offset = 0
	for pass_info in passes:
		var w := maxi(0, ceili(float(width - pass_info[0]) / pass_info[2]))
		var h := maxi(0, ceili(float(height - pass_info[1]) / pass_info[3]))
		if w == 0: continue
		var stride := w * pixel_bytes + 1
		for y in range(h):
			if y % 32 == 0 and job and job.cancelled(): return failure("Operation cancelled.")
			var filter := raw[offset]
			if filter > 4: return failure("Invalid height PNG row filter.")
			for x in range(0 if filter == 0 else w * pixel_bytes):
				var i := offset + 1 + x
				var left := raw[i - pixel_bytes] if x >= pixel_bytes else 0
				var up := raw[i - stride] if y > 0 else 0
				var corner := raw[i - stride - pixel_bytes] if y > 0 and x >= pixel_bytes else 0
				match filter:
					1: raw[i] = (raw[i] + left) & 255
					2: raw[i] = (raw[i] + up) & 255
					3: raw[i] = (raw[i] + ((left + up) >> 1)) & 255
					4:
						var p := left + up - corner
						var a := absi(p - left)
						var b := absi(p - up)
						var c := absi(p - corner)
						raw[i] = (raw[i] + (left if a <= b and a <= c else (up if b <= c else corner))) & 255
			for x in range(w):
				var i := offset + 1 + x * pixel_bytes
				values[(pass_info[1] + y * pass_info[3]) * width + pass_info[0] + x * pass_info[2]] = ((raw[i] << 8) | raw[i + 1]) / 65535.0
			offset += stride
	return {"ok": true, "image": Image.create_from_data(width, height, false, Image.FORMAT_RF, values.to_byte_array())}

static func big32(bytes: PackedByteArray, offset: int) -> int:
	return (int(bytes[offset]) << 24) | (int(bytes[offset+1]) << 16) | (int(bytes[offset+2]) << 8) | bytes[offset+3]

static func failure(message: String) -> Dictionary:
	return {"ok": false, "message": message}
