extends SceneTree
const PNG := preload("res://addons/GDDraw/gddraw_height_png.gd")
const Library := preload("res://addons/GDDraw/gddraw_material_library.gd")
const Importer := preload("res://addons/GDDraw/gddraw_material_import.gd")
const Source := Library.Source
const Payload := preload("res://addons/GDDraw/gddraw_material_layer.gd")
const Session := preload("res://addons/GDDraw/gddraw_layer_session.gd")
const Document := preload("res://addons/GDDraw/gddraw_layer_document.gd")
const Preview := preload("res://addons/GDDraw/gddraw_material_preview.gd")
const Export := preload("res://addons/GDDraw/gddraw_material_export.gd")
var assertions := 0
var failures := 0
var folder := "res://height_precision/run_%d" % Time.get_ticks_usec()

func _initialize(): _run.call_deferred()
func check(ok: bool, message: String):
	assertions += 1
	if not ok:
		failures += 1
		push_error(message)

func big(value: int) -> PackedByteArray:
	return PackedByteArray([(value >> 24) & 255, (value >> 16) & 255, (value >> 8) & 255, value & 255])

func chunk(kind: String, data: PackedByteArray) -> PackedByteArray:
	var body := kind.to_ascii_buffer() + data
	var crc := 0xffffffff
	for byte in body:
		crc ^= byte
		for bit in range(8): crc = (crc >> 1) ^ (0xedb88320 if crc & 1 else 0)
	return big(data.size()) + body + big(crc ^ 0xffffffff)

func sample_value(x: int, y: int) -> int:
	return (x * 719 + y * 313) % 65536

func png16(width: int, height: int, color_type: int, interlaced: bool) -> PackedByteArray:
	var channels: int = {0:1, 2:3, 4:2, 6:4}[color_type]
	var passes := [[0,0,1,1]] if not interlaced else [[0,0,8,8],[4,0,8,8],[0,4,4,8],[2,0,4,4],[0,2,2,4],[1,0,2,2],[0,1,1,2]]
	var raw := PackedByteArray()
	for pass_info in passes:
		var previous := PackedByteArray()
		var row_index := 0
		for y in range(pass_info[1], height, pass_info[3]):
			var row := PackedByteArray()
			for x in range(pass_info[0], width, pass_info[2]):
				for c in range(channels):
					var value := sample_value(x, y) if c == 0 else 65535 - sample_value(x, y)
					row.append(value >> 8)
					row.append(value & 255)
			if row.is_empty(): continue
			var filter := row_index % 5
			raw.append(filter)
			for i in range(row.size()):
				var a := row[i - channels * 2] if i >= channels * 2 else 0
				var b := previous[i] if not previous.is_empty() else 0
				var c := previous[i - channels * 2] if not previous.is_empty() and i >= channels * 2 else 0
				var prediction := 0
				match filter:
					1: prediction = a
					2: prediction = b
					3: prediction = (a + b) >> 1
					4:
						var p := a + b - c
						prediction = a if absi(p-a) <= absi(p-b) and absi(p-a) <= absi(p-c) else (b if absi(p-b) <= absi(p-c) else c)
				raw.append((row[i] - prediction) & 255)
			previous = row
			row_index += 1
	return PackedByteArray([137,80,78,71,13,10,26,10]) + chunk("IHDR", big(width) + big(height) + PackedByteArray([16,color_type,0,0,int(interlaced)])) + chunk("IDAT", raw.compress(FileAccess.COMPRESSION_DEFLATE)) + chunk("IEND", PackedByteArray())

func _run():
	if "--reload" in OS.get_cmdline_user_args():
		folder = FileAccess.get_file_as_string("res://height-precision-latest.txt")
		for path in [folder + "/Precise/Precise.tres", folder + "/painted.tres"]:
			var material = Library.Displacement.standard(load(path))
			check(material != null and material.heightmap_texture is CompressedTexture2D, "fresh process imports EXR height texture")
			if material:
				var image: Image = material.heightmap_texture.get_image()
				image.convert(Image.FORMAT_RF)
				check(distinct(image) > 1000, "Godot asset import retains more than 256 height levels")
				var disk := Image.new()
				disk.load(material.heightmap_texture.resource_path)
				disk.convert(Image.FORMAT_RF)
				check(disk.get_data() == image.get_data(), "Godot asset import preserves EXR values exactly")
	else:
		codec()
		pipeline()
	print("Height precision: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)

func distinct(image: Image) -> int:
	var values := {}
	for value in image.get_data().to_float32_array(): values[value] = true
	return values.size()

func codec():
	for interlaced in [false, true]:
		for color_type in [0, 2, 4, 6]:
			var result := PNG.decode(png16(65, 19, color_type, interlaced))
			check(result.ok, "decode PNG16 color type %d interlaced %s" % [color_type, interlaced])
			if not result.ok: continue
			var error := 0.0
			for y in range(19):
				for x in range(65): error = maxf(error, absf(result.image.get_pixel(x,y).r - sample_value(x,y) / 65535.0))
			check(error < 0.0000001, "all PNG filters preserve complete 16-bit sample")
	check(not PNG.decode(PackedByteArray([1,2,3])).ok, "reject truncated PNG before allocation")

func pipeline():
	DirAccess.make_dir_recursive_absolute(folder)
	var path := folder + "/Precise_disp_1k.png"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(png16(2048, 4, 0, false))
	file.close()
	var found := Importer.discover(PackedStringArray([path]))
	var group: Dictionary = found.sets[0]
	var imported := Importer.load_set(group, {&"heightmap": group.maps.heightmap[0]})
	check(imported.ok and imported.images.heightmap.get_format() == Image.FORMAT_RF, "auto import preserves 16-bit PNG height")
	var native_png := Image.new()
	native_png.load_png_from_buffer(FileAccess.get_file_as_bytes(path))
	var recovered := Library.height_image(native_png, path)
	check(recovered.ok and recovered.image.get_data() == imported.images.heightmap.get_data(), "material-resource import recovers original PNG precision before conversion")
	var resized := Importer.resize_preview_images({&"heightmap": native_png}, Vector2i(512, 4), Library.Job.new(), path)
	check(resized.ok and resized.images.heightmap.get_format() == Image.FORMAT_RF and distinct(resized.images.heightmap) > 256, "resized creation preview uses original high-precision height")
	Library.Displacement.attach(imported.material, {"enabled": true, "amount": 0.08, "midlevel": 1.0})
	var choice := Library.resolve(imported.material)
	choice["name"] = "Precise"
	var height: Image = choice.source.get_image_copy(&"heightmap")
	var ramp := Image.create_empty(2, 1, false, Image.FORMAT_RF)
	ramp.set_pixel(0, 0, Color(0.2,0,0))
	ramp.set_pixel(1, 0, Color(0.8,0,0))
	var ramp_source = Source.create(Color.WHITE,1,0,{&"heightmap":ramp})
	var interpolated: Image = ramp_source.sample_region(&"heightmap", Vector2i.ONE, Rect2i(0,0,1,1), Vector2.ONE, Vector2.ZERO, false)
	check(absf(interpolated.get_pixel(0,0).r - 0.5) < 0.000001, "scaled height sources interpolate instead of making nearest-neighbor terraces")
	check(absf(ramp_source.sample(&"heightmap", Vector2(1,0.5), true).r - 0.5) < 0.000001 and absf(ramp_source.sample(&"heightmap", Vector2(1,0.5), false).r - 0.8) < 0.000001, "height interpolation respects repeat seams and clamp edges")
	check(distinct(height) > 2048, "baking strength retains sub-byte height steps")
	var saved := Library.save_new(choice, folder)
	check(saved.ok and saved.material.get_shader_parameter("height_map").resource_path.ends_with(".exr"), "created shader references high-precision EXR")
	var decoded := Image.new()
	check(decoded.load(folder + "/Precise/textures/heightmap.exr") == OK, "EXR height decodes")
	decoded.convert(Image.FORMAT_RF)
	check(decoded.get_data() == height.get_data(), "EXR stores canonical float heights exactly")
	var session := Session.new()
	session.initialize_2d(height.get_size())
	var target = session.get_active_target()
	var mask := Image.create_empty(2048, 4, false, Image.FORMAT_R8)
	mask.fill(Color(0.75, 0, 0))
	var group_id: String = target.add_group("Depth")
	var layer_id: String = target.add_material_layer(Payload.create(choice.source, mask), group_id)
	target.set_node_opacity(group_id, 0.37)
	var composite: Image = target.composite_channels().heightmap
	var preview := Preview.new().composite(target, Rect2i(0,0,2048,4), &"heightmap")
	preview.convert(Image.FORMAT_RF)
	check(preview.get_data() == composite.get_data() and distinct(preview) > 2048, "cached and reference height compositors retain float precision through masks/groups")
	var expected := lerpf(1.0, height.get_pixel(10,0).r, mask.get_pixel(10,0).r * 0.37)
	check(absf(composite.get_pixel(10,0).r - expected) < 0.000001, "height opacity uses continuous weights")
	var live_mask := Image.create_empty(2048, 4, false, Image.FORMAT_R8)
	live_mask.fill(Color(0.25,0,0))
	var live := Preview.new().composite(target, Rect2i(0,0,2048,4), &"heightmap", layer_id, Preview.workspace(live_mask))
	check(live.get_format() == Image.FORMAT_RGBAF and absf(live.get_pixel(10,0).r - lerpf(1.0, height.get_pixel(10,0).r, live_mask.get_pixel(10,0).r * 0.37)) < 0.000001, "live brush workspace preserves float height and coverage")
	var before: Dictionary = session.capture_state()
	target.replace_material_coverage(layer_id, Image.create_empty(2048,4,false,Image.FORMAT_R8))
	check(session.restore_state(before) and session.get_active_target().composite_channels().heightmap.get_data() == composite.get_data(), "undo retains float height source")
	check(Document.save_session(session, folder + "/paint.gddraw").ok, "save high-precision layered project")
	var reopened := Session.new()
	check(Document.load_into_session(folder + "/paint.gddraw", reopened).ok and reopened.get_active_target().composite_channels().heightmap.get_data() == composite.get_data(), "archive restores exact float height independently of external files")
	target = reopened.get_active_target()
	var pending := Export.write_textures(target, folder + "/painted.tres", [], true)
	check(pending.status == "ok" and pending.paths.heightmap.ends_with(".exr"), "painted export writes height as EXR")
	var textures := {}
	for channel in Export.CHANNELS:
		textures[channel] = ImageTexture.create_from_image(pending.images[channel])
		textures[channel].take_over_path(pending.paths[channel])
	check(Export.finish(target, [], pending, textures, null, true).status == "ok", "publish painted shader")
	decoded.load(pending.paths.heightmap)
	decoded.convert(Image.FORMAT_RF)
	check(decoded.get_data() == composite.get_data(), "painted EXR contains unquantized composite")
	var invalid: Image = height.duplicate()
	invalid.set_pixel(0,0,Color(NAN,0,0))
	check(Source.create(Color.WHITE,1,0,{&"heightmap":invalid}) == null, "reject nonfinite height data")
	FileAccess.open("res://height-precision-latest.txt", FileAccess.WRITE).store_string(folder)
