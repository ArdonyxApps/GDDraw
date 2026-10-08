extends "res://tests/test_material_3d.gd"

const Source := preload("res://addons/GDDraw/gddraw_material_source.gd")
const Payload := preload("res://addons/GDDraw/gddraw_material_layer.gd")
const Session := preload("res://addons/GDDraw/gddraw_layer_session.gd")

class CountingPreview extends MaterialPreview:
	var scalar_regions: Array[Rect2i] = []
	func composite(target, region: Rect2i, channel: StringName, override_id := "", workspace: Image = null) -> Image:
		if channel == &"roughness": scalar_regions.append(region)
		return super.composite(target, region, channel, override_id, workspace)

class LegacyWrappedCanvas extends Canvas:
	# Reference stamping algorithm before footprint caching and unique-texel fast path.
	func _stamp_cached_wrapped_uv(center: Vector2i, triangle_uvs: PackedVector2Array, apply_mirror: bool, previous_triangle_uvs: PackedVector2Array) -> void:
		var radius := maxf(0.5, float(brush_size) * 0.5)
		var extent := ceili(radius + (0.0 if pixel_perfect else 1.0))
		var triangle := PackedVector2Array()
		for uv in triangle_uvs: triangle.append(Vector2(_document_rect.position) + uv * Vector2(_document_rect.size))
		var previous := PackedVector2Array()
		for uv in previous_triangle_uvs: previous.append(Vector2(_document_rect.position) + uv * Vector2(_document_rect.size))
		var pixels := {}
		for y in range(center.y - extent, center.y + extent + 1):
			for x in range(center.x - extent, center.x + extent + 1):
				var sample := Vector2i(x, y)
				if triangle.size() == 3 and not _pixel_touches_triangle_2d(sample, triangle[0], triangle[1], triangle[2]):
					if previous.size() != 3 or not _pixel_touches_triangle_2d(sample, previous[0], previous[1], previous[2]): continue
				var coverage := _get_brush_pixel_coverage(center, sample, radius)
				if coverage <= 0: continue
				var pixel := _document_rect.position + Vector2i(posmod(x - _document_rect.position.x, _document_rect.size.x), posmod(y - _document_rect.position.y, _document_rect.size.y))
				pixels[pixel] = maxf(coverage, pixels.get(pixel, 0.0))
		for pixel in pixels:
			if apply_mirror: _paint_mirrored_pixel(pixel.x, pixel.y, brush_color, pixels[pixel], _is_eraser_tool())
			elif _can_paint_pixel(pixel): _paint_pixel(pixel.x, pixel.y, brush_color, pixels[pixel], _is_eraser_tool())

class UploadCounter extends RefCounted:
	var calls := 0
	func update(_image): calls += 1

class TimedPreview extends MaterialPreview:
	var usec := 0
	var calls := 0
	func composite(target, region: Rect2i, channel: StringName, override_id := "", workspace: Image = null) -> Image:
		var t=Time.get_ticks_usec()
		var result=super.composite(target,region,channel,override_id,workspace)
		usec+=Time.get_ticks_usec()-t
		calls+=1
		return result

func _run() -> void:
	sampling_parity()
	brush_parity()
	patch_ownership()
	await incremental_preview()
	if "--paint-benchmark" in OS.get_cmdline_user_args():
		for side in [512, 4096]: await profile(side)
	if "--benchmark" in OS.get_cmdline_user_args():
		for side in [2048, 4096]: benchmark(side)
	print("Material performance: %d assertions, %d failures" % [assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)

func sampling_parity() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 530
	for map_size in [Vector2i(19, 13), Vector2i(2, 3), Vector2i(17, 11)]:
		var map := Image.create_empty(map_size.x, map_size.y, false, Image.FORMAT_RGBA8)
		for y in range(map_size.y):
			for x in range(map_size.x): map.set_pixel(x, y, Color(rng.randf(), rng.randf(), rng.randf(), 1))
		var scalar: Image = map.duplicate()
		scalar.convert(Image.FORMAT_R8)
		var source = Source.create(Color.WHITE, 0.3, 0.7, {&"albedo": map, &"roughness": scalar, &"normal": Source.NormalMap.prepare(map), &"ao": scalar})
		var size := Vector2i(19, 13)
		for scale in [Vector2.ONE, Vector2(2.5, -3), Vector2.ZERO, Vector2(10000, -0.25)]:
			for offset in [Vector2.ZERO, Vector2(-1.25, 0.5), Vector2(0.1, -0.3)]:
				for repeat_texture in [false, true]:
					for channel in Source.CHANNELS:
						var area := Rect2i(2, 1, 16, 11)
						var actual: Image = source.sample_region(channel, size, area, scale, offset, repeat_texture)
						var expected := Image.create_empty(area.size.x, area.size.y, false, Image.FORMAT_RGBAF if channel == &"heightmap" else Image.FORMAT_RGBA8)
						for y in range(area.size.y):
							for x in range(area.size.x):
								var uv := (Vector2(area.position + Vector2i(x, y)) + Vector2(0.5, 0.5)) / Vector2(size)
								var color: Color = source.sample(channel, uv * scale + offset, repeat_texture)
								expected.set_pixel(x, y, color)
						check(actual.get_data() == expected.get_data(), "optimized sampler equals reference: %s %s %s %s %s" % [map_size, scale, offset, repeat_texture, channel])
		var owned: Image = source.sample_region(&"albedo", map_size, Rect2i(Vector2i.ZERO, map_size), Vector2.ONE, Vector2.ZERO, false)
		owned.fill(Color.WHITE)
		check(source.get_image_copy(&"albedo").get_data() == map.get_data(), "native identity copy cannot mutate source")

func brush_parity() -> void:
	var optimized := Canvas.new()
	var reference := LegacyWrappedCanvas.new()
	for head in [Canvas.BrushHead.SQUARE, Canvas.BrushHead.CIRCLE]:
		for pixel_mode in [true, false]:
			for size in [5, 9, 40]:
				for erasing in [false, true]:
					for canvas in [optimized, reference]:
						var image := Image.create_empty(32, 32, false, Image.FORMAT_RGBA8)
						image.fill(Color(1, 1, 1, 0.25))
						canvas.set_image(image)
						canvas.material_coverage_mode = true
						canvas.material_strength = 0.42
						canvas.brush_size = size
						canvas.brush_head = head
						canvas.pixel_perfect = pixel_mode
						canvas.brush_hardness = 0.37
						canvas.eraser_enabled = erasing
						canvas._has_selection = true
						canvas._selection_rect = Rect2i(0, 0, 25, 29)
						for center in [Vector2i(15, 15), Vector2i(-1, 31), Vector2i(64, -33)]:
							canvas._stamp_wrapped_uv(center, PackedVector2Array())
						canvas._stamp_wrapped_uv(Vector2i(1, 1), PackedVector2Array([Vector2.ZERO, Vector2.RIGHT, Vector2.DOWN]))
					check(optimized._image.get_data() == reference._image.get_data(), "cached wrapped brush matches original pixels, including softness, erase, selection and oversized wrapping")
	optimized.free()
	reference.free()

func patch_ownership() -> void:
	var mask := Image.create_empty(8, 8, false, Image.FORMAT_R8)
	var original = Payload.create(Source.create(), mask)
	var before: String = original.get_fingerprint()
	var patch := Image.create_empty(2, 2, false, Image.FORMAT_R8)
	patch.fill(Color.WHITE)
	var edited = original.with_coverage_patch(patch, Vector2i(3, 4))
	check(edited != null and edited.get_fingerprint() != before, "patch updates fingerprint")
	check(original.get_fingerprint() == before and original.get_coverage_copy().get_data() == mask.get_data(), "patch retains old payload for history")
	patch.fill(Color.BLACK)
	check(edited.get_coverage_copy().get_pixel(3, 4).r == 1, "patch pixels are independently owned")
	check(original.with_coverage_patch(patch, Vector2i.ZERO) == null, "no-op patch produces no revision")
	check(original.with_coverage_patch(patch, Vector2i(7, 7)) == null, "out-of-bounds patch rejected")
	for value in [0.0, 1.0, 0.4]:
		mask.fill(Color(value, 0, 0, 1))
		var workspace := MaterialPreview.workspace(mask)
		check(MaterialPreview.coverage(workspace).get_data() == mask.get_data(), "workspace fast paths preserve coverage")
		check(workspace.get_pixel(0, 0).r == 1, "workspace has white RGB even at zero coverage")
	mask = Image.create_empty(273, 259, false, Image.FORMAT_R8)
	mask.fill_rect(Rect2i(129, 0, 129, 256), Color.WHITE)
	mask.set_pixel(272, 258, Color(0.4, 0, 0, 1))
	var tiled_workspace := MaterialPreview.workspace(mask)
	check(MaterialPreview.coverage(tiled_workspace).get_data() == mask.get_data(), "tiled workspace preserves opaque, partial and empty edge tiles")
	check(tiled_workspace.get_pixel(0, 0) == Color.TRANSPARENT, "skipped workspace tiles preserve transparent white")

func incremental_preview() -> void:
	var source := MeshInstance3D.new()
	source.mesh = mesh(texture(128))
	root.add_child(source)
	var dock = InputDock.new()
	root.add_child(dock)
	await process_frame
	var counter := CountingPreview.new()
	dock._material_preview = counter
	dock._begin_3d_layer_session(Discovery.new().discover([source], Discovery.Scope.SELECTED_HIERARCHY), false, false)
	dock._on_view_mode_selected(1)
	await process_frame
	var binding: Dictionary = dock._texture_3d_layer_coordinator.get_preview_entries()[0]
	var detail := Image.create_empty(7, 5, false, Image.FORMAT_RGBA8)
	detail.fill(Color(0.75, 0.3, 1))
	var occlusion: Image = detail.duplicate()
	occlusion.convert(Image.FORMAT_R8)
	dock._material_panel.library.entries[1].source = Source.create(Color.WHITE, 0.18, 1, {&"normal": Source.NormalMap.prepare(detail), &"ao": occlusion, &"heightmap": occlusion})
	dock._material_panel._choose(1)
	dock._set_material_mode(true)
	dock._canvas.brush_size = 1
	dock._canvas.brush_touch_pixels = true
	dock._canvas.pixel_perfect = true
	check(dock._on_3d_paint_uv_started(hit(dock, binding, Vector2(0.1, 0.1))), "preview test begins stroke")
	dock._sync_3d_paint_texture()
	counter.scalar_regions.clear()
	dock._on_3d_paint_uv_dragged(hit(dock, binding, Vector2(0.4, 0.1)))
	dock._sync_3d_paint_texture()
	counter.scalar_regions.clear()
	dock._on_3d_paint_uv_dragged(hit(dock, binding, Vector2(0.42, 0.1)))
	dock._sync_3d_paint_texture()
	check(not counter.scalar_regions.is_empty(), "movement updates scalar preview")
	for area in counter.scalar_regions:
		check(area.size.x < 12 and area.size.y < 12, "next update excludes earlier stroke area")
	counter.scalar_regions.clear()
	dock._sync_3d_paint_texture()
	check(counter.scalar_regions.is_empty(), "idle sync does not rerender or upload channels")
	var texture_before: Texture2D = dock._paint_3d_material.roughness_texture
	var mesh_before: MeshInstance3D = dock._paint_3d_mesh
	var geometry_before = dock._paint_3d_mesh_cache
	dock._on_3d_paint_uv_finished()
	check(counter.scalar_regions.is_empty(), "release retains completed channel composite")
	check(dock._paint_3d_material.roughness_texture == texture_before, "release retains texture allocation")
	check(dock._paint_3d_mesh == mesh_before and dock._paint_3d_mesh_cache == geometry_before, "material release retains preview geometry and picking structures")
	var target = dock._layer_session.get_active_target()
	var expected: Dictionary = target.composite_channels()
	var channels: Dictionary = dock._material_surface_channels(target)
	for name in Source.CHANNELS:
		check(channels[name].image.get_data() == expected[name].get_data(), "promoted preview equals reference: " + str(name))
	var normal_texture = channels.normal.texture
	var uploads := UploadCounter.new()
	channels.normal.texture = uploads
	var workspace := MaterialPreview.workspace(target.get_selected_layer().material_payload.get_coverage_copy())
	dock._material_gesture_node = target.selected_layer_id
	dock._material_surface_channels(target, workspace, Rect2i(12, 12, 1, 1))
	check(uploads.calls == 0, "identical channel patch skips texture upload")
	workspace.set_pixel(12, 12, Color.TRANSPARENT)
	dock._material_surface_channels(target, workspace, Rect2i(12, 12, 1, 1))
	check(uploads.calls == 1, "changed channel patch still uploads")
	channels.normal.texture = normal_texture
	dock._material_gesture_node = ""
	dock._material_surface_channels(target)
	dock._on_3d_paint_uv_started(hit(dock, binding, Vector2(0.1, 0.4)))
	dock._sync_3d_paint_texture()
	dock._resolve_3d_brush_gesture(true)
	target = dock._layer_session.get_active_target()
	channels = dock._material_surface_channels(target)
	for name in Source.CHANNELS:
		check(channels[name].image.get_data() == expected[name].get_data(), "cancel removes uncommitted cached pixels: " + str(name))
	dock._undo()
	dock._redo()
	target = dock._layer_session.get_active_target()
	channels = dock._material_surface_channels(target)
	for name in Source.CHANNELS:
		check(channels[name].image.get_data() == expected[name].get_data(), "undo/redo preview equals committed pixels: " + str(name))
	target.channel_defaults[&"roughness"] = 0.25
	check(dock._material_surface_key(target) != channels.key, "channel defaults invalidate preview")
	dock.queue_free()
	source.queue_free()
	await process_frame

func benchmark(side: int) -> void:
	var session := Session.new()
	session.initialize_2d(Vector2i(side, side))
	var target = session.get_active_target()
	var map := Image.create_empty(2, 2, false, Image.FORMAT_RGBA8)
	map.fill(Color.RED)
	map.set_pixel(1, 1, Color.BLUE)
	var mask := Image.create_empty(side, side, false, Image.FORMAT_R8)
	mask.fill(Color.WHITE)
	var payload = Payload.create(Source.create(Color.WHITE, 0.3, 0.7, {&"albedo": map}), mask)
	MaterialPreview._tiles.clear()
	MaterialPreview._bytes = 0
	var start := Time.get_ticks_usec()
	var id: String = target.add_material_layer(payload)
	var preparation_ms := (Time.get_ticks_usec() - start) / 1000.0
	start = Time.get_ticks_usec()
	var workspace := MaterialPreview.workspace(mask)
	var workspace_ms := (Time.get_ticks_usec() - start) / 1000.0
	workspace.set_pixel(520, 520, Color.TRANSPARENT)
	start = Time.get_ticks_usec()
	target.paint_material_coverage(id, workspace, Rect2i(520, 520, 1, 1))
	print("%d material setup %.2f ms; workspace %.2f ms; commit %.2f ms; tile cache %.1f MiB" % [side, preparation_ms, workspace_ms, (Time.get_ticks_usec() - start) / 1000.0, MaterialPreview._bytes / 1048576.0])
	mask.fill(Color.BLACK)
	mask.set_pixel(520, 520, Color.WHITE)
	start = Time.get_ticks_usec()
	MaterialPreview.workspace(mask)
	print("%d sparse workspace %.2f ms" % [side, (Time.get_ticks_usec() - start) / 1000.0])
	check(MaterialPreview._bytes <= MaterialPreview.MAX_CACHE_BYTES, "source cache stays bounded")


# Optional native-renderer diagnostic: -- --paint-benchmark.
func stats(values):
	values.sort()
	var total=0.0
	for v in values: total+=v
	return {"avg_ms":total/maxi(1,values.size()),"p95_ms":values[mini(values.size()-1,int(values.size()*0.95))],"max_ms":values[-1]}
func profile(side):
	var source=MeshInstance3D.new()
	source.mesh=mesh(texture(side))
	root.add_child(source)
	var dock=InputDock.new()
	root.add_child(dock)
	await process_frame
	var timer=TimedPreview.new()
	dock._material_preview=timer
	dock._begin_3d_layer_session(Discovery.new().discover([source],Discovery.Scope.SELECTED_HIERARCHY),false,false)
	dock._on_view_mode_selected(1)
	await process_frame
	var binding=dock._texture_3d_layer_coordinator.get_preview_entries()[0]
	var images={}
	for ch in Source.CHANNELS:
		var fmt=Image.FORMAT_RF if ch==&"heightmap" else (Image.FORMAT_R8 if ch in Source.SCALAR_CHANNELS else Image.FORMAT_RGBA8)
		var im=Image.create_empty(64,64,false,fmt)
		im.fill(Color(0.5,0.5,1,1) if ch==&"normal" else Color(0.6,0.6,0.6,1))
		images[ch]=im
	dock._material_panel.library.entries[1].source=Source.create(Color.WHITE,0.3,0.5,images)
	dock._material_panel._choose(1)
	dock._set_material_mode(true)
	dock._canvas.brush_size=96
	dock._canvas.brush_touch_pixels=true
	dock._canvas.pixel_perfect=true
	var t=Time.get_ticks_usec()
	print("START accepted=",dock._on_3d_paint_uv_started(hit(dock,binding,Vector2(0.15,0.15))))
	print(side," start_ms=",(Time.get_ticks_usec()-t)/1000.0)
	dock._sync_3d_paint_texture()
	var drags=[]
	var uploads=[]
	var comps=[]
	var frames=[]
	for i in 24:
		var frame_start=Time.get_ticks_usec()
		timer.usec=0
		t=Time.get_ticks_usec()
		dock._on_3d_paint_uv_dragged(hit(dock,binding,Vector2(0.15+float(i+1)*8/side,0.15)))
		drags.append((Time.get_ticks_usec()-t)/1000.0)
		t=Time.get_ticks_usec()
		dock._sync_3d_paint_texture()
		uploads.append((Time.get_ticks_usec()-t)/1000.0)
		comps.append(timer.usec/1000.0)
		await process_frame
		frames.append((Time.get_ticks_usec()-frame_start)/1000.0)
	t=Time.get_ticks_usec()
	dock._on_3d_paint_uv_finished()
	print(side," finish_ms=",(Time.get_ticks_usec()-t)/1000.0)
	print(side," DRAG ",stats(drags)," SYNC ",stats(uploads)," COMPOSITE ",stats(comps)," FRAME ",stats(frames))
	dock.queue_free()
	source.queue_free()
	await process_frame