@tool
extends Window
signal captured(image: Image)
signal cancelled
const Capture := preload("res://addons/GDDraw/gddraw_screen_capture.gd")
var surface: SnipSurface
var overlays: Array[Window] = []
var surfaces: Array[SnipSurface] = []
var _frames: Array = []
var _bounds := Rect2i()
var _finished := false
var _armed := false
var _opening := false
var _focus_check_pending := false
var _selection := SelectionState.new()

class SelectionState extends RefCounted:
	var first := Vector2.ZERO
	var last := Vector2.ZERO
	var dragging := false
	var message := "Drag to capture  |  Esc or right-click to cancel"
	var bounds := Rect2i()
	var frames: Array = []

	func region() -> Rect2i:
		return Capture.region(first, last, bounds) if dragging else Rect2i()

class SnipSurface extends Control:
	signal chosen(area: Rect2i)
	signal selection_changed
	var frames: Array = []
	var textures: Array[Texture2D] = []
	var bounds := Rect2i()
	var state: SelectionState
	var last: Vector2:
		get: return state.last
		set(value): state.last = value

	func configure(frame: Dictionary, shared: SelectionState) -> void:
		state = shared
		frames = [frame]
		bounds = frame.rect
		textures.append(ImageTexture.create_from_image(frame.image))
		mouse_default_cursor_shape = Control.CURSOR_CROSS
		focus_mode = Control.FOCUS_ALL
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		queue_redraw()

	func desktop_position(point: Vector2) -> Vector2:
		return Vector2(bounds.position) + point * Vector2(bounds.size) / size.max(Vector2.ONE)

	func selected_region() -> Rect2i:
		return state.region()

	func display_rect(rect: Rect2i) -> Rect2:
		return Rect2(Vector2(rect.position - bounds.position) * size / Vector2(bounds.size), Vector2(rect.size) * size / Vector2(bounds.size))

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				state.first = desktop_position(event.position)
				state.last = state.first
				state.dragging = true
			elif state.dragging:
				state.last = desktop_position(event.position)
				var area := selected_region()
				if area.has_area(): chosen.emit(area)
				else: state.dragging = false
			accept_event()
			selection_changed.emit()
		elif event is InputEventMouseMotion:
			if state.dragging:
				state.last = desktop_position(event.position)
				selection_changed.emit()

	func _draw() -> void:
		if bounds.size == Vector2i.ZERO or textures.is_empty(): return
		# Each window only draws its own monitor, at its native desktop bounds.
		draw_texture_rect(textures[0], Rect2(Vector2.ZERO, size), false)
		var area := selected_region()
		var overlap := area.intersection(bounds)
		var dim := Color(0, 0, 0, 0.48)
		if overlap.has_area():
			var selected := display_rect(overlap)
			draw_rect(Rect2(0, 0, size.x, selected.position.y), dim)
			draw_rect(Rect2(0, selected.end.y, size.x, maxf(0, size.y - selected.end.y)), dim)
			draw_rect(Rect2(0, selected.position.y, selected.position.x, selected.size.y), dim)
			draw_rect(Rect2(selected.end.x, selected.position.y, maxf(0, size.x - selected.end.x), selected.size.y), dim)
			# Clip the shared outline, avoiding a false border at monitor seams.
			draw_rect(display_rect(area), Color("#57A0FF"), false, 2)
		else: draw_rect(Rect2(Vector2.ZERO, size), dim)
		var text := state.message
		if area.has_area():
			var dimensions := Vector2i((Vector2(area.size) * Capture.output_scale(state.frames, area)).ceil())
			text = "%d × %d px  |  Release to copy to GDDraw  |  Esc to cancel" % [dimensions.x, dimensions.y]
		var font := get_theme_default_font()
		var font_size := get_theme_default_font_size()
		var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		var box := Rect2(Vector2(size.x / 2 - text_size.x / 2 - 14, 24), text_size + Vector2(28, 20))
		draw_style_box(_hint_style(), box)
		draw_string(font, box.position + Vector2(14, 10 + font.get_ascent(font_size)), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color.WHITE)

	func _hint_style() -> StyleBoxFlat:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("#25282E")
		style.border_color = Color("#57A0FF")
		style.set_border_width_all(1)
		style.set_corner_radius_all(5)
		return style

func _init() -> void:
	_configure_window(self)

func _configure_window(overlay: Window) -> void:
	overlay.title = "Capture desktop region"
	overlay.visible = false
	overlay.force_native = true
	overlay.borderless = true
	overlay.unresizable = true
	overlay.always_on_top = true
	# Popups are constrained to one display and can dismiss one another.
	# Each monitor gets a normal borderless window with shared selection.
	overlay.popup_window = false
	overlay.keep_title_visible = false
	overlay.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	overlay.close_requested.connect(cancel)
	overlay.focus_entered.connect(func(): _armed = true)
	overlay.focus_exited.connect(_queue_focus_check)
	overlay.window_input.connect(_window_input.bind(overlay))

func open_snapshot(snapshot: Dictionary) -> bool:
	if not snapshot.get("ok", false) or _finished or not overlays.is_empty(): return false
	var checked := Capture.validate(snapshot.get("frames", []))
	if not checked.ok: return false
	_frames = checked.frames.duplicate()
	_bounds = checked.bounds
	_selection.bounds = _bounds
	_selection.frames = _frames
	_opening = true
	for index in _frames.size():
		var frame: Dictionary = _frames[index]
		var overlay: Window = self if index == 0 else Window.new()
		if overlay != self:
			_configure_window(overlay)
			add_child(overlay)
		if frame.has("screen"): overlay.current_screen = int(frame.screen)
		overlay.position = frame.rect.position
		overlay.size = frame.rect.size
		var view := SnipSurface.new()
		overlay.add_child(view)
		view.configure(frame, _selection)
		view.chosen.connect(_capture_area)
		view.selection_changed.connect(_redraw_surfaces)
		overlays.append(overlay)
		surfaces.append(view)
		if index == 0: surface = view
		overlay.show()
		# Apply absolute bounds after native creation too, independent of the
		# initial-position policy of the editor's own monitor/window.
		overlay.position = frame.rect.position
		overlay.size = frame.rect.size
	_opening = false
	var active := 0
	var mouse := DisplayServer.mouse_get_position()
	for index in _frames.size():
		if _frames[index].rect.has_point(mouse): active = index; break
	overlays[active].grab_focus()
	surfaces[active].grab_focus()
	return true

func _redraw_surfaces() -> void:
	if _finished: return
	for view in surfaces: view.queue_redraw()

func _queue_focus_check() -> void:
	if _finished or _opening or not _armed or _focus_check_pending: return
	_focus_check_pending = true
	# Focus-out can precede focus-in on another owned monitor window.
	call_deferred("_check_capture_focus")

func _check_capture_focus() -> void:
	_focus_check_pending = false
	if _finished: return
	for overlay in overlays:
		if is_instance_valid(overlay) and overlay.visible and overlay.has_focus(): return
	cancel()

func _window_input(event: InputEvent, overlay: Window = null) -> void:
	var owner_window := overlay if overlay else self
	if event is InputEventKey:
		owner_window.set_input_as_handled()
		if event.pressed and event.keycode == KEY_ESCAPE: cancel()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		owner_window.set_input_as_handled()
		cancel()

func _capture_area(area: Rect2i) -> void:
	if _finished: return
	var image := Capture.crop(_frames, area)
	if not image:
		_selection.message = "Select an area on a display, up to 16,384 px per side / 64 megapixels"
		_selection.dragging = false
		_redraw_surfaces()
		return
	_finish()
	captured.emit(image)
	queue_free()

func cancel() -> void:
	if _finished: return
	_finish()
	cancelled.emit()
	queue_free()

func _finish() -> void:
	_finished = true
	for overlay in overlays: overlay.hide()
	_frames.clear()
	for view in surfaces:
		view.textures.clear()
		view.frames.clear()
