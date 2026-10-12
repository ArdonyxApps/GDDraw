@tool
extends VBoxContainer
signal changed
## One size control for the material set. Zero output means retain each original.
const Library := preload("res://addons/GDDraw/gddraw_material_library.gd")
const LINKED := preload("res://addons/GDDraw/icons/link/link_1.svg")
const UNLINKED := preload("res://addons/GDDraw/icons/unlink/unlink_0.svg")
var slider: HSlider
var width: SpinBox
var height: SpinBox
var link: Button
var original := Vector2i.ZERO
var _keep_original := true
var _ratio := 1.0
var _updating := false
var _stops: Array[int] = []
var _markers: Control
var _slider_margin: MarginContainer
var _buttons: Array[Button] = []
var _row: HBoxContainer

func _init() -> void:
	add_theme_constant_override("separation", 0)
	_row = HBoxContainer.new()
	_row.add_theme_constant_override("separation", 4)
	add_child(_row)
	var label := Label.new()
	label.text = "Texture Size:"
	_row.add_child(label)
	slider = HSlider.new()
	slider.step = 0.001
	slider.ticks_on_borders = true
	slider.value_changed.connect(_slide)
	_slider_margin = MarginContainer.new()
	_slider_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slider_margin.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_slider_margin.custom_minimum_size.x = 230
	_slider_margin.resized.connect(_position_markers)
	_row.add_child(_slider_margin)
	_slider_margin.add_child(slider)
	_markers = Control.new()
	_markers.custom_minimum_size.y = 20
	_markers.resized.connect(_position_markers)
	add_child(_markers)
	width = _dimension("X")
	link = Button.new()
	preload("res://addons/GDDraw/gddraw_axis_link.gd").style_button(link)
	link.toggle_mode = true
	link.button_pressed = true
	link.icon = LINKED
	link.tooltip_text = "Keep proportions linked"
	link.toggled.connect(func(enabled):
		if enabled and width.value > 0: _ratio = height.value / width.value
		link.icon = LINKED if enabled else UNLINKED)
	height = _dimension("Y", link)
	width.value_changed.connect(func(_value): _edit(true))
	height.value_changed.connect(func(_value): _edit(false))
	set_original(Vector2i.ZERO)

func _dimension(axis: String, axis_link: Button = null) -> SpinBox:
	preload("res://addons/GDDraw/gddraw_axis_link.gd").add_axis_label(_row, axis, axis_link)
	var field := SpinBox.new()
	field.max_value = Library.Source.MAX_DIMENSION
	field.step = 1
	field.custom_minimum_size.x = 86
	field.get_line_edit().add_theme_constant_override("minimum_character_width", 4)
	_row.add_child(field)
	return field

func output_size() -> Vector2i:
	return Vector2i.ZERO if _keep_original else Vector2i(roundi(width.value), roundi(height.value))

func set_original(value: Vector2i, mixed := false) -> void:
	_updating = true
	original = value
	var available := original.x > 0 and original.y > 0
	_markers.visible = available
	if not available: _keep_original = true
	width.editable = available
	height.editable = available
	link.disabled = not available
	width.min_value = 1 if available else 0
	height.min_value = 1 if available else 0
	_stops.clear()
	for button in _buttons:
		_markers.remove_child(button)
		button.queue_free()
	_buttons.clear()
	var longest := maxi(original.x, original.y)
	for edge in [64, 128, 256, 512, 1024, 2048, 4096, 8192]:
		if edge < longest: _stops.append(edge)
	if available: _stops.append(longest)
	slider.editable = _stops.size() > 1
	slider.max_value = maxi(1, _stops.size() - 1)
	slider.tick_count = _stops.size() if _stops.size() > 1 else 0
	for index in range(_stops.size()):
		var button := Button.new()
		button.flat = true
		button.add_theme_font_size_override("font_size", 11)
		button.text = "Original" if index == _stops.size() - 1 else (str(_stops[index] / 1024) + "K" if _stops[index] >= 1024 else str(_stops[index]))
		button.tooltip_text = "Restore each map's original dimensions." if index == _stops.size() - 1 else "Set the longest edge to %d pixels." % _stops[index]
		button.pressed.connect(func(): _slide(float(index)))
		_markers.add_child(button)
		_buttons.append(button)
	if _keep_original: restore_original()
	else: _sync_slider()
	var reference := "Albedo, or the largest assigned map, supplies the original proportions."
	slider.tooltip_text = reference + (" Maps have different original sizes; Original preserves each one." if mixed else "")
	_position_markers.call_deferred()
	_updating = false

func restore_original() -> void:
	_keep_original = true
	width.set_value_no_signal(original.x)
	height.set_value_no_signal(original.y)
	_ratio = float(original.y) / original.x if original.x > 0 else 1.0
	slider.set_value_no_signal(maxi(0, _stops.size() - 1))
	_update_markers()
	changed.emit()

func _slide(value: float) -> void:
	if _stops.is_empty(): return
	# Common points snap; the spaces between them allow continuous sizing.
	var nearest := roundf(value)
	if absf(value - nearest) < 0.12: value = nearest
	slider.set_value_no_signal(value)
	if value >= _stops.size() - 1:
		restore_original()
		return
	var index := clampi(floori(value), 0, _stops.size() - 2)
	var edge := roundi(exp(lerpf(log(_stops[index]), log(_stops[index + 1]), value - index)))
	var size := Library.fitted_size(original, edge)
	_keep_original = false
	width.set_value_no_signal(size.x)
	height.set_value_no_signal(size.y)
	_ratio = float(original.y) / original.x
	_update_markers()
	changed.emit()

func _edit(changed_width: bool) -> void:
	if _updating or original == Vector2i.ZERO: return
	_keep_original = false
	if link.button_pressed:
		if changed_width:
			var paired := roundf(width.value * _ratio)
			height.set_value_no_signal(clampf(paired, 1, Library.Source.MAX_DIMENSION))
			if paired > Library.Source.MAX_DIMENSION: width.set_value_no_signal(roundf(height.value / _ratio))
		else:
			var paired := roundf(height.value / _ratio)
			width.set_value_no_signal(clampf(paired, 1, Library.Source.MAX_DIMENSION))
			if paired > Library.Source.MAX_DIMENSION: height.set_value_no_signal(roundf(width.value * _ratio))
	_sync_slider()
	changed.emit()

func _sync_slider() -> void:
	var edge := maxi(int(width.value), int(height.value))
	var position := float(maxi(0, _stops.size() - 1))
	for index in range(_stops.size() - 1):
		if edge <= _stops[index + 1]:
			position = index + clampf(log(float(maxi(1, edge)) / _stops[index]) / log(float(_stops[index + 1]) / _stops[index]), 0, 1)
			break
	slider.set_value_no_signal(position)
	_update_markers()

func _update_markers() -> void:
	for index in range(_buttons.size()):
		var selected := _keep_original if index == _buttons.size() - 1 else not _keep_original and output_size() == Library.fitted_size(original, _stops[index])
		_buttons[index].modulate.a = 1.0 if selected else 0.65

func _position_markers() -> void:
	if _buttons.is_empty():
		_slider_margin.add_theme_constant_override("margin_left", 0)
		_slider_margin.add_theme_constant_override("margin_right", 0)
		return
	var left := _buttons[0].get_combined_minimum_size().x * 0.5
	var right := _buttons[-1].get_combined_minimum_size().x * 0.5
	_slider_margin.add_theme_constant_override("margin_left", roundi(left))
	_slider_margin.add_theme_constant_override("margin_right", roundi(right))
	for index in range(_buttons.size()):
		var button := _buttons[index]
		var minimum := button.get_combined_minimum_size()
		button.size = minimum
		var x := _slider_margin.position.x + left + maxf(0, _slider_margin.size.x - left - right) * index / maxi(1, _buttons.size() - 1)
		button.position = Vector2(clampf(x - minimum.x * 0.5, 0, maxf(0, _markers.size.x - minimum.x)), 0)
