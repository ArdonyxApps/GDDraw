@tool
extends RefCounted
## Read a desktop snapshot only on an explicit capture request. All later crops
## use owned images, so selection UI never appears in the captured pixels.
const MAX_PIXELS := 64 * 1024 * 1024
const MAX_SIDE := 16384

static func supported() -> bool:
	return DisplayServer.get_name() != "headless" and DisplayServer.has_feature(DisplayServer.FEATURE_SCREEN_CAPTURE)

static func capture_desktop() -> Dictionary:
	if not supported(): return failure("Desktop capture is unavailable on this display server. Use your system snipping tool and paste its image into GDDraw.")
	var frames: Array[Dictionary] = []
	var pixels := 0
	var image_pixels := 0
	for screen in DisplayServer.get_screen_count():
		var rect := Rect2i(DisplayServer.screen_get_position(screen), DisplayServer.screen_get_size(screen))
		if rect.size.x <= 0 or rect.size.y <= 0: continue
		pixels += rect.size.x * rect.size.y
		if pixels > MAX_PIXELS: return failure("The desktop exceeds the capture limit of 64 megapixels.")
		var image := DisplayServer.screen_get_image(screen)
		if not image or image.is_empty(): return failure("Could not read the desktop. Check screen-recording permissions and try again, or paste an image from your system snipping tool.")
		image_pixels += image.get_width() * image.get_height()
		if image_pixels > MAX_PIXELS or image.get_width() > MAX_SIDE or image.get_height() > MAX_SIDE: return failure("The desktop exceeds the capture limit of 64 megapixels or 16,384 pixels per display side.")
		frames.append({"rect": rect, "image": image, "screen": screen})
	return validate(frames)

static func validate(frames: Array) -> Dictionary:
	if frames.is_empty() or frames.size() > 16: return failure("No supported desktop displays are available for capture.")
	var bounds := Rect2i()
	var pixels := 0
	var window_pixels := 0
	for frame in frames:
		if not frame is Dictionary or not frame.get("rect") is Rect2i or not frame.get("image") is Image: return failure("Invalid desktop capture.")
		var rect: Rect2i = frame.rect
		var image: Image = frame.image
		if rect.size.x <= 0 or rect.size.y <= 0 or image.is_empty() or image.is_compressed(): return failure("An unreadable display was returned by desktop capture.")
		window_pixels += rect.size.x * rect.size.y
		if rect.size.x > MAX_SIDE or rect.size.y > MAX_SIDE or window_pixels > MAX_PIXELS: return failure("Display overlays exceed 16,384 pixels per side or 64 megapixels in total.")
		if image.get_width() > MAX_SIDE or image.get_height() > MAX_SIDE: return failure("A display exceeds the maximum capture size of 16,384 pixels per side.")
		pixels += image.get_width() * image.get_height()
		if pixels > MAX_PIXELS: return failure("The desktop exceeds the capture limit of 64 megapixels.")
		bounds = rect if bounds.size == Vector2i.ZERO else bounds.merge(rect)
	return {"ok": true, "frames": frames, "bounds": bounds}

static func region(start: Vector2, end: Vector2, bounds: Rect2i) -> Rect2i:
	if start.x == end.x or start.y == end.y: return Rect2i()
	var first := Vector2i(start.min(end).floor())
	var last := Vector2i(start.max(end).ceil())
	return Rect2i(first, last - first).intersection(bounds)

static func output_scale(frames: Array, area: Rect2i) -> float:
	var scale := 1.0
	for frame in frames:
		if not area.intersects(frame.rect): continue
		scale = maxf(scale, maxf(float(frame.image.get_width()) / frame.rect.size.x, float(frame.image.get_height()) / frame.rect.size.y))
	return scale

static func crop(frames: Array, area: Rect2i) -> Image:
	var checked := validate(frames)
	if not checked.ok: return null
	area = area.intersection(checked.bounds)
	if not area.has_area(): return null
	var scale := output_scale(frames, area)
	var output_size := Vector2i((Vector2(area.size) * scale).ceil())
	if output_size.x > MAX_SIDE or output_size.y > MAX_SIDE or output_size.x * output_size.y > MAX_PIXELS: return null
	var output: Image
	for frame in frames:
		var overlap := area.intersection(frame.rect)
		if not overlap.has_area(): continue
		if not output:
			output = Image.create_empty(output_size.x, output_size.y, false, Image.FORMAT_RGBA8)
			output.fill(Color.TRANSPARENT)
		var ratio := Vector2(frame.image.get_size()) / Vector2(frame.rect.size)
		var first := Vector2i((Vector2(overlap.position - frame.rect.position) * ratio).floor())
		var last := Vector2i((Vector2(overlap.end - frame.rect.position) * ratio).ceil())
		var source := Rect2i(first, last - first).intersection(Rect2i(Vector2i.ZERO, frame.image.get_size()))
		if not source.has_area(): continue
		var image: Image = frame.image.get_region(source)
		image.convert(Image.FORMAT_RGBA8)
		var destination := Vector2i((Vector2(overlap.position - area.position) * scale).round())
		var end := Vector2i((Vector2(overlap.end - area.position) * scale).round())
		var target_size := end - destination
		if target_size.x <= 0 or target_size.y <= 0: continue
		if image.get_size() != target_size: image.resize(target_size.x, target_size.y, Image.INTERPOLATE_BILINEAR)
		output.blit_rect(image, Rect2i(Vector2i.ZERO, image.get_size()), destination)
	return output

static func failure(message: String) -> Dictionary:
	return {"ok": false, "message": message}
