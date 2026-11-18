extends SceneTree
const Capture := preload("res://addons/GDDraw/gddraw_screen_capture.gd")
const Snip := preload("res://addons/GDDraw/gddraw_screen_snip.gd")
const Dock := preload("res://addons/GDDraw/gddraw_dock.gd")
const Canvas := preload("res://addons/GDDraw/gddraw_canvas.gd")
var assertions := 0
var failures := 0
var result: Image
var cancellations := 0

class TestDock extends Dock:
	var snapshot: Dictionary = {}
	var capture_requests := 0
	func _capture_desktop_snapshot() -> Dictionary:
		capture_requests += 1
		return snapshot
	func _system_clipboard_available() -> bool: return false

func _initialize() -> void: run.call_deferred()

func check(value: bool, message: String) -> void:
	assertions += 1
	if not value:
		failures += 1
		push_error(message)

func frame(rect: Rect2i, color: Color, scale := 1) -> Dictionary:
	var image := Image.create_empty(rect.size.x * scale, rect.size.y * scale, false, Image.FORMAT_RGBA8)
	image.fill(color)
	return {"rect": rect, "image": image}

func mouse(surface: Control, point: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = point
	event.pressed = pressed
	surface._gui_input(event)

func run() -> void:
	var red := frame(Rect2i(-4, -2, 4, 4), Color.RED)
	var blue := frame(Rect2i(0, -2, 4, 4), Color.BLUE)
	var screens := [red, blue]
	var desktop := Capture.validate(screens)
	check(desktop.ok and desktop.bounds == Rect2i(-4, -2, 8, 4), "desktop bounds retain negative display origins")
	check(Capture.region(Vector2(3, 1), Vector2(-3, -1), desktop.bounds) == Rect2i(-3, -1, 6, 2), "reverse drag selects the same normalized area")
	check(Capture.region(Vector2(-100, -100), Vector2(100, 100), desktop.bounds) == desktop.bounds, "drag is clipped to desktop bounds")
	check(not Capture.region(Vector2(1, 1), Vector2(1, 1), desktop.bounds).has_area(), "click without drag has no capture region")
	check(not Capture.region(Vector2(1.25, 0.5), Vector2(1.25, 0.5), desktop.bounds).has_area(), "fractional display coordinates do not turn a click into a capture")
	var image := Capture.crop(screens, Rect2i(-2, -1, 4, 2))
	check(image != null and image.get_size() == Vector2i(4, 2), "cross-monitor crop has exact dimensions")
	check(image.get_pixel(0, 0) == Color.RED and image.get_pixel(3, 1) == Color.BLUE, "cross-monitor crop uses original pixels from both screens")
	check(red.image.get_size() == Vector2i(4, 4) and red.image.get_pixel(0, 0) == Color.RED, "cropping leaves source screenshots unchanged")
	var retina := frame(Rect2i(-4, -2, 4, 4), Color.GREEN, 2)
	image = Capture.crop([retina, blue], Rect2i(-2, -1, 4, 2))
	check(image.get_size() == Vector2i(8, 4) and image.get_pixel(3, 0) == Color.GREEN and image.get_pixel(4, 0) == Color.BLUE, "mixed display scaling retains high-DPI pixels and aligns the seam")
	var gap := frame(Rect2i(4, -2, 4, 4), Color.BLUE)
	image = Capture.crop([red, gap], Rect2i(-4, -2, 12, 4))
	check(image.get_pixel(0, 0) == Color.RED and image.get_pixel(5, 0) == Color.TRANSPARENT and image.get_pixel(11, 0) == Color.BLUE, "gaps between displays are transparent")
	check(Capture.crop([red, gap], Rect2i(0, -2, 4, 4)) == null, "an area entirely between monitors is not copied")
	check(not Capture.validate([]).ok and not Capture.validate([{}]).ok, "empty and malformed captures are rejected")
	check(Capture.crop(screens, Rect2i(100, 100, 3, 3)) == null, "out-of-bounds capture is rejected")
	var distant := Capture.validate([red, frame(Rect2i(40000, 0, 1, 1), Color.WHITE)])
	check(distant.ok and Capture.crop(distant.frames, distant.bounds) == null, "separate overlays allow distant monitors while crop output stays bounded")
	check(not Capture.validate([{"rect": Rect2i(0, 0, 10000, 10000), "image": red.image}]).ok, "each monitor's overlay framebuffer stays bounded")
	var hdr := Image.create_empty(2, 2, false, Image.FORMAT_RGBF)
	hdr.fill(Color(0.5, 0.25, 0))
	image = Capture.crop([{"rect": Rect2i(0, 0, 2, 2), "image": hdr}], Rect2i(0, 0, 2, 2))
	check(image.get_format() == Image.FORMAT_RGBA8, "captured output uses the existing RGBA clipboard format")
	if DisplayServer.get_name() == "headless":
		check(not Capture.supported() and not Capture.capture_desktop().ok, "headless capture returns a readable unavailable result")
	else:
		await native_snip()
	check(assertions >= 14, "capture scenarios ran to completion")
	print("Screen capture: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)

func native_snip() -> void:
	root.size = Vector2i(1400, 840)
	root.gui_embed_subwindows = true
	var source := frame(Rect2i(-10000, -10000, 720, 480), Color(0.25, 0.5, 0.75))
	var snapshot := Capture.validate([source])
	var snip := Snip.new()
	root.add_child(snip)
	snip.captured.connect(func(image): result = image)
	snip.cancelled.connect(func(): cancellations += 1)
	check(snip.open_snapshot(snapshot), "desktop snapshot opens for region selection")
	for tick in 4: await process_frame
	check(snip.force_native and snip.borderless and snip.always_on_top and not snip.popup_window, "desktop snip uses native monitor bounds instead of a constrained popup")
	mouse(snip.surface, Vector2(100, 90), true)
	snip.surface.last = snip.surface.desktop_position(Vector2(300, 210))
	snip.surface.queue_redraw()
	for tick in 3: await process_frame
	DirAccess.make_dir_recursive_absolute("res://screen_capture_fixture")
	snip.get_texture().get_image().save_png("res://screen_capture_fixture/selection.png")
	mouse(snip.surface, Vector2(300, 210), false)
	check(result != null and result.get_size() == Vector2i(200, 120), "releasing the drag copies the selected pixel dimensions")
	check(result.get_data() == source.image.get_region(Rect2i(100, 90, 200, 120)).get_data(), "capture excludes overlay dimming, border and help text")
	check(cancellations == 0 and snapshot.frames.size() == 1, "completion fires once without modifying the source snapshot")
	await process_frame
	for reason in ["escape", "right-click", "focus-loss", "close"]:
		snip = Snip.new()
		root.add_child(snip)
		snip.cancelled.connect(func(): cancellations += 1)
		check(snip.open_snapshot(snapshot), "snapshot reopens before cancellation via " + reason)
		if reason == "escape":
			var escape := InputEventKey.new()
			escape.pressed = true
			escape.keycode = KEY_ESCAPE
			snip._window_input(escape)
		elif reason == "right-click":
			var right := InputEventMouseButton.new()
			right.pressed = true
			right.button_index = MOUSE_BUTTON_RIGHT
			snip._window_input(right)
		elif reason == "focus-loss":
			snip._armed = true
			for overlay in snip.overlays: overlay.hide()
			snip._check_capture_focus()
		else: snip.close_requested.emit()
		check(snip._finished and not snip.visible and snip.surface.textures.is_empty(), "cancellation releases capture images via " + reason)
		await process_frame
	check(cancellations == 4, "each cancelled session emits one cancellation")
	await multi_monitor_snip()
	var dock := TestDock.new()
	root.add_child(dock)
	dock.snapshot = snapshot
	var before: PackedByteArray = dock._canvas.get_image_copy().get_data()
	var previous := Image.create_empty(2, 2, false, Image.FORMAT_RGBA8)
	previous.fill(Color.YELLOW)
	dock._canvas.set_clipboard_image(previous)
	dock._screen_capture_button.pressed.emit()
	check(dock._screen_capture_pending and dock.capture_requests == 0, "camera closes menus before taking a snapshot")
	dock._screen_capture_button.pressed.emit()
	for tick in 4: await process_frame
	check(dock.capture_requests == 1 and is_instance_valid(dock._screen_snip), "repeated camera clicks start only one capture")
	check(dock._screen_capture_owns_input() and not dock._shortcut_is_scoped_to_gddraw(), "capture blocks parent editor shortcuts")
	dock._screen_snip.cancel()
	check(dock._canvas.get_clipboard_image_copy().get_data() == previous.get_data(), "cancel preserves the previous GDDraw clipboard")
	await process_frame
	dock._on_menu_command(dock.MenuCommand.EDIT_CAPTURE_SCREEN)
	for tick in 4: await process_frame
	check(is_instance_valid(dock._screen_snip), "Edit menu launches the same desktop capture flow")
	dock._screen_snip._capture_area(Rect2i(-9900, -9910, 200, 120))
	for tick in 3: await process_frame
	check(dock._canvas.get_clipboard_image_copy().get_data() == result.get_data(), "successful desktop snip updates the GDDraw image clipboard")
	check(root.has_focus() and root.gui_get_focus_owner() == dock._canvas, "completed snip returns keyboard focus to GDDraw for paste")
	check(dock._screen_capture_notice.visible and dock._screen_capture_notice_title.text == "Image copied to GDDraw clipboard", "completed snip identifies the GDDraw clipboard as its destination")
	check(dock._screen_capture_notice.modulate.a == 1.0 and dock._screen_capture_notice.size.y < 140.0, "first-use confirmation waits for wrapping and appears at a compact height")
	check(dock._screen_capture_notice.mouse_filter == Control.MOUSE_FILTER_IGNORE and dock._screen_capture_notice_details.mouse_filter == Control.MOUSE_FILTER_IGNORE, "confirmation passes pointer input through to the editor")
	dock._show_screen_capture_notice(result.get_size())
	for tick in 3: await process_frame
	check(dock._screen_capture_notice.size.y < 110.0 and dock._screen_capture_notice.size.x <= 420.0, "reused confirmation fits its new text instead of retaining the previous height")
	check(dock._screen_capture_notice_title.text == "Image copied to GDDraw clipboard" and dock._screen_capture_notice_details.text.contains("200 × 120") and dock._screen_capture_notice_details.text.contains("Ctrl+V"), "GDDraw clipboard confirmation shows image size and paste shortcut")
	check(root.gui_get_focus_owner() == dock._canvas and not dock._screen_capture_owns_input(), "confirmation keeps canvas keyboard focus and does not claim capture input")
	dock._screen_capture_notice_tween.pause()
	dock._screen_capture_notice_tween.custom_step(2.35)
	check(dock._screen_capture_notice.visible and dock._screen_capture_notice.modulate.a > 0.0 and dock._screen_capture_notice.modulate.a < 1.0, "clipboard confirmation fades after its brief hold")
	dock._screen_capture_notice_tween.custom_step(1.0)
	check(not dock._screen_capture_notice.visible, "clipboard confirmation dismisses itself without a click")
	dock._show_screen_capture_notice(result.get_size())
	dock._hide_screen_capture_notice()
	for tick in 3: await process_frame
	check(not dock._screen_capture_notice.visible and dock._screen_capture_notice_tween == null, "dismissing during initial layout cannot reopen an old confirmation")
	check(dock._canvas.get_image_copy().get_data() == before and not dock._canvas.has_floating_selection(), "capture alone does not paint or replace the document")
	dock._paste_selection()
	check(dock._canvas.has_floating_selection(), "captured image uses the existing paste-selection workflow")
	dock._on_custom_fill_paste_pressed()
	check(dock._custom_fill_staged_image != null and dock._custom_fill_staged_image.get_data() == result.get_data(), "captured image can be staged as a custom fill source")
	check(dock._screen_capture_button != null and dock._edit_menu.get_item_index(dock.MenuCommand.EDIT_CAPTURE_SCREEN) >= 0, "camera button and Edit menu expose capture")
	dock._begin_screen_capture()
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	dock._input(escape)
	var requests := dock.capture_requests
	for tick in 4: await process_frame
	check(not dock._screen_capture_pending and dock._screen_snip == null and dock.capture_requests == requests, "Escape can cancel before the desktop is read")
	dock._begin_screen_capture()
	dock.hide()
	for tick in 4: await process_frame
	check(not dock._screen_capture_pending and dock.capture_requests == requests, "hiding the dock cancels a pending capture")
	dock.show()
	dock.snapshot = Capture.failure("Synthetic failure: screen recording permission unavailable.")
	dock._begin_screen_capture()
	for tick in 4: await process_frame
	check(dock._screen_capture_error.visible and dock._screen_capture_error.dialog_text.contains("permission"), "capture failure has a visible readable message")
	dock._screen_capture_error.hide()
	check(dock._screen_capture_button.icon != null and dock._screen_capture_button.custom_minimum_size == dock._selection_copy_button.custom_minimum_size, "camera icon is imported and matches the clipboard button size")
	dock.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dock._select_tool(Canvas.ToolMode.SELECT)
	dock._show_screen_capture_notice(Vector2i(512, 512))
	for tick in 3: await process_frame
	dock._screen_capture_notice_tween.pause()
	for tick in 4: await process_frame
	if "--capture-fixtures" in OS.get_cmdline_user_args():
		root.get_texture().get_image().save_png("res://screen_capture_fixture/camera-toolbar.png")
	dock.free()
	await process_frame

func multi_monitor_snip() -> void:
	var left := frame(Rect2i(-11000, -10000, 640, 360), Color.RED)
	var right := frame(Rect2i(-10360, -10000, 800, 450), Color.BLUE, 2)
	left["screen"] = 0
	right["screen"] = mini(1, DisplayServer.get_screen_count() - 1)
	var snip := Snip.new()
	root.add_child(snip)
	var captured: Array[Image] = []
	snip.captured.connect(func(image): captured.append(image))
	check(snip.open_snapshot(Capture.validate([left, right])), "two-monitor snapshot opens")
	for tick in 4: await process_frame
	check(snip.overlays.size() == 2 and snip.surfaces.size() == 2, "each monitor owns a separate native overlay")
	for index in 2:
		var source: Dictionary = [left, right][index]
		check(snip.overlays[index].position == source.rect.position and snip.overlays[index].size == source.rect.size, "native overlay retains monitor position and resolution " + str(index))
		check(snip.surfaces[index].frames.size() == 1 and snip.surfaces[index].frames[0].image == source.image and snip.surfaces[index].textures.size() == 1, "overlay only displays its own monitor image " + str(index))
		check(snip.surfaces[index].size == Vector2(source.rect.size), "monitor image fills its own viewport without combined-desktop scaling " + str(index))
	snip.overlays[1].grab_focus()
	for tick in 3: await process_frame
	check(not snip._finished, "focus can move to the second capture monitor")
	snip.overlays[0].grab_focus()
	for tick in 3: await process_frame
	check(not snip._finished, "focus can return to the first capture monitor")
	mouse(snip.surfaces[0], Vector2(540, 90), true)
	snip.surfaces[1].last = snip.surfaces[1].desktop_position(Vector2(100, 180))
	snip._redraw_surfaces()
	for tick in 3: await process_frame
	check(snip.surfaces[0].selected_region() == Rect2i(-10460, -9910, 200, 90) and snip.surfaces[0].selected_region() == snip.surfaces[1].selected_region(), "all overlays share a desktop-coordinate selection across the monitor boundary")
	if "--capture-fixtures" in OS.get_cmdline_user_args():
		for index in 2: snip.overlays[index].get_texture().get_image().save_png("res://screen_capture_fixture/monitor-%d.png" % index)
	mouse(snip.surfaces[1], Vector2(100, 180), false)
	check(captured.size() == 1 and captured[0].get_size() == Vector2i(400, 180), "cross-monitor drag emits one crop at the highest display density")
	check(captured[0].get_pixel(100, 20) == Color.RED and captured[0].get_pixel(300, 20) == Color.BLUE, "cross-monitor crop preserves the selected images on both displays")
	check(snip._finished and not snip.overlays[0].visible and not snip.overlays[1].visible, "completion closes all monitor overlays together")
	await process_frame
	for reason in ["escape", "right-click"]:
		snip = Snip.new()
		root.add_child(snip)
		check(snip.open_snapshot(Capture.validate([left, right])), "multi-monitor session reopens for " + reason)
		var event: InputEvent
		if reason == "escape":
			var key := InputEventKey.new()
			key.keycode = KEY_ESCAPE
			key.pressed = true
			event = key
		else:
			var click := InputEventMouseButton.new()
			click.button_index = MOUSE_BUTTON_RIGHT
			click.pressed = true
			event = click
		snip._window_input(event, snip.overlays[1])
		check(snip._finished and not snip.overlays[0].visible and not snip.overlays[1].visible and snip.surfaces[0].textures.is_empty() and snip.surfaces[1].textures.is_empty(), "cancel from the second monitor releases every overlay via " + reason)
		await process_frame
