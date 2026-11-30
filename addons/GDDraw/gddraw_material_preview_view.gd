@tool
extends VBoxContainer
## Shared Material/channel chooser and navigation for placement and authoring.
signal mode_changed
const Sphere := preload("res://addons/GDDraw/gddraw_material_sphere.gd")
const ChannelView := preload("res://addons/GDDraw/gddraw_material_channel_view.gd")
const Zoom := preload("res://addons/GDDraw/gddraw_material_zoom.gd")
const Library := preload("res://addons/GDDraw/gddraw_material_library.gd")
var sphere := Sphere.new()
var channel_view := ChannelView.new()
var dropdown := OptionButton.new()
var status := Label.new()
var zoom := Zoom.new()
var chooser_box := PanelContainer.new()
var _available: Array = []
var _image_key := ""
var _wanted_key := ""
var _work_key := ""
var _job: Library.Job
var _pending := {}
var _active_draft := {}
var _syncing := false
var _material_dragging := false

func _init() -> void:
	var header := HBoxContainer.new()
	add_child(header)
	header.add_child(chooser_box)
	var chooser_style := StyleBoxFlat.new()
	chooser_style.bg_color = Color("#292929")
	chooser_style.set_corner_radius_all(4)
	chooser_style.set_content_margin(SIDE_LEFT, 8)
	chooser_style.set_content_margin(SIDE_RIGHT, 4)
	chooser_style.set_content_margin(SIDE_TOP, 3)
	chooser_style.set_content_margin(SIDE_BOTTOM, 3)
	chooser_box.add_theme_stylebox_override("panel", chooser_style)
	var chooser := HBoxContainer.new()
	chooser_box.add_child(chooser)
	var caption := Label.new()
	caption.text = "Preview:"
	chooser.add_child(caption)
	dropdown.fit_to_longest_item = false
	dropdown.custom_minimum_size.x = 120
	dropdown.add_item("Material")
	dropdown.set_item_metadata(0, &"")
	dropdown.item_selected.connect(func(_index):
		clear_image()
		_switch_mode()
		mode_changed.emit())
	chooser.add_child(dropdown)
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	status.clip_text = true
	header.add_child(status)
	var area := Control.new()
	area.custom_minimum_size.y = 180
	area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(area)
	area.add_child(sphere)
	sphere.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sphere.custom_minimum_size = Vector2.ZERO
	sphere.add_preview_controls()
	sphere.mouse_filter = Control.MOUSE_FILTER_STOP
	sphere.gui_input.connect(_material_input)
	area.add_child(channel_view)
	channel_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	channel_view.hide()
	channel_view.view_changed.connect(func(value):
		if selected_channel() != &"": _sync_zoom(value))
	var navigation := HBoxContainer.new()
	navigation.alignment = BoxContainer.ALIGNMENT_END
	add_child(navigation)
	navigation.add_child(zoom)
	zoom.enable_navigation()
	zoom.pan_toggled.connect(func(enabled):
		channel_view.set_move(enabled)
		_material_dragging = false
		sphere.mouse_default_cursor_shape = Control.CURSOR_DRAG if enabled else Control.CURSOR_ARROW)
	zoom.fit_requested.connect(func():
		if selected_channel() == &"":
			sphere.set_pan(Vector2.ZERO)
			zoom.set_zoom(1.0)
		else: channel_view.fit_view())
	zoom.changed.connect(func(value):
		if _syncing: return
		if selected_channel() == &"": sphere.set_zoom(value)
		else: channel_view.set_zoom(value))
	_switch_mode()
	visibility_changed.connect(func():
		if not is_visible_in_tree(): _material_dragging = false)

func _material_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			zoom.set_zoom(zoom.value * (1.25 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 0.8))
			sphere.accept_event()
		elif event.button_index == MOUSE_BUTTON_MIDDLE or (zoom.pan.button_pressed and event.button_index == MOUSE_BUTTON_LEFT):
			_material_dragging = event.pressed
			sphere.accept_event()
	elif event is InputEventMouseMotion and _material_dragging:
		sphere.set_pan(sphere.pan_offset + event.relative)
		sphere.accept_event()

func selected_channel() -> StringName:
	return dropdown.get_selected_metadata() if dropdown.selected >= 0 else &""

func set_channels(channels: Array) -> void:
	var available: Array = []
	for channel in Library.Source.CHANNELS:
		if channel in channels: available.append(channel)
	if available == _available: return
	var previous := selected_channel()
	_available = available
	dropdown.clear()
	dropdown.add_item("Material")
	dropdown.set_item_metadata(0, &"")
	var selected := 0
	for channel in available:
		dropdown.add_item(Library.Source.channel_label(channel))
		dropdown.set_item_metadata(dropdown.item_count - 1, channel)
		if channel == previous: selected = dropdown.item_count - 1
	dropdown.select(selected)
	_switch_mode()
	if previous != selected_channel():
		clear_image()
		mode_changed.emit()

func _switch_mode() -> void:
	_material_dragging = false
	var flat := selected_channel() != &""
	sphere.visible = not flat
	channel_view.visible = flat
	zoom.minimum = ChannelView.MIN_ZOOM if flat else 0.5
	zoom.maximum = ChannelView.MAX_ZOOM if flat else 4.0
	_sync_zoom(channel_view.zoom_factor if flat else sphere.zoom)

func _sync_zoom(value: float) -> void:
	_syncing = true
	zoom.set_zoom(value)
	_syncing = false

func show_source(source, key: String, placement: Dictionary) -> void:
	var channel := selected_channel()
	if channel == &"" or not source.has_image(channel): return
	channel_view.set_placement(placement.scale, placement.offset, placement.repeat, channel in Library.Source.SCALAR_CHANNELS)
	# Resolve a tinted full-size albedo on the worker, keeping picker drags and
	# navigation responsive even with large input maps.
	if channel == &"albedo" and source.get_albedo_tint() != Color.WHITE:
		if key == _wanted_key: return
		_wanted_key = key
		_pending = {"source": source, "channel": channel}
		if _job: _job.cancel()
		else: _start_job()
		return
	_wanted_key = key
	_pending.clear()
	if _job: _job.cancel()
	if _image_key != key or not channel_view.texture:
		channel_view.texture = ImageTexture.create_from_image(source.get_image_copy(channel))
		_image_key = key
	channel_view.set_placement(placement.scale, placement.offset, placement.repeat, channel in Library.Source.SCALAR_CHANNELS)

func show_draft(draft: Dictionary, key: String) -> void:
	if selected_channel() == &"": return
	channel_view.set_placement(draft.scale, draft.offset, draft.repeat, selected_channel() in Library.Source.SCALAR_CHANNELS)
	if key == _wanted_key: return
	_wanted_key = key
	_pending = draft
	if _job: _job.cancel()
	else: _start_job()

func _start_job() -> void:
	if _pending.is_empty(): return
	var draft := _pending
	_active_draft = draft
	_pending = {}
	_work_key = _wanted_key
	_job = Library.Job.new()
	var channel := selected_channel()
	var dimensions: Vector2i = draft.get("texture_size", Vector2i.ZERO)
	if dimensions == Vector2i.ZERO:
		dimensions = draft.source._images[channel].get_size() if draft.has("source") else draft.images[channel].get_size()
	status.text = "Updating preview…"
	if _job.start(func(job):
		if draft.has("source"):
			var image: Image = draft.source.get_image_copy(channel, job)
			return {"ok": true, "image": image} if image else Library.Job.cancellation()
		var result := Library.resolve_draft(draft, job)
		if not result.ok: return result
		return {"ok": true, "image": result.source.get_image_copy(channel)}, Library.Job.Priority.NORMAL, dimensions.x * dimensions.y * 16) != OK:
		_job = null
		_wanted_key = ""
		status.text = "Could not prepare the preview."

func _process(_delta: float) -> void:
	if not _job:
		_start_job()
		return
	if _job.running(): return
	var cancelled := _job.cancelled()
	var result := _job.finish()
	_job = null
	_active_draft = {}
	if not cancelled and _work_key == _wanted_key and selected_channel() != &"":
		if result.ok:
			channel_view.texture = ImageTexture.create_from_image(result.image)
			_image_key = _work_key
			status.text = "%d × %d" % [result.image.get_width(), result.image.get_height()]
		else:
			status.text = result.message
			_wanted_key = ""
	_start_job()

func clear_image() -> void:
	if _job: _job.cancel()
	_pending.clear()
	_wanted_key = ""
	_image_key = ""
	channel_view.texture = null

func reset() -> void:
	clear_image()
	dropdown.select(0)
	set_channels([])
	sphere.show_material(null)
	sphere.set_zoom(1.0)
	sphere.set_pan(Vector2.ZERO)
	channel_view.pan_offset = Vector2.ZERO
	channel_view.zoom_factor = 1.0
	zoom.pan.button_pressed = false
	channel_view.set_move(false)
	_switch_mode()
	status.text = ""

func _exit_tree() -> void:
	if _job:
		_job.cancel()
		_job.finish()
		_job = null
		# Floating/docking a panel temporarily removes it from the scene tree.
		if _pending.is_empty() and _work_key == _wanted_key: _pending = _active_draft
		_active_draft = {}
