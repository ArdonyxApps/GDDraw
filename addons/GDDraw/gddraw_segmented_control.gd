@tool
extends PanelContainer
## Compact, exclusive toolbar choices. select() synchronizes without an edit.
signal selection_changed(index: int)

var selected := -1
var _buttons: Array[Button] = []
var _group := ButtonGroup.new()
var _row := HBoxContainer.new()
var _styled_accent := Color.TRANSPARENT
var _styled_button_count := -1

func _init() -> void:
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	custom_minimum_size.y = 28
	_group.allow_unpress = false
	_row.add_theme_constant_override("separation", 1)
	add_child(_row)
	_group.pressed.connect(_on_button_pressed)
	_apply_styles()

func add_option(label: String, hint: String) -> void:
	var button := Button.new()
	button.text = label
	button.tooltip_text = hint
	button.toggle_mode = true
	button.button_group = _group
	button.custom_minimum_size.y = 24
	button.focus_mode = Control.FOCUS_ALL
	_buttons.append(button)
	_row.add_child(button)
	if selected < 0: select(0)
	_apply_styles()

func select(index: int) -> void:
	if index < 0 or index >= _buttons.size(): return
	selected = index
	for i in _buttons.size():
		_buttons[i].set_pressed_no_signal(i == selected)

func _on_button_pressed(button: BaseButton) -> void:
	var index := _buttons.find(button)
	if index < 0 or index == selected: return
	select(index)
	selection_changed.emit(index)

func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED and is_inside_tree(): _apply_styles()

func _apply_styles() -> void:
	var accent := get_theme_color("accent_color", "Editor") if has_theme_color("accent_color", "Editor") else Color("#5E9CFF")
	# Theme overrides notify this control too; only rebuild when inputs change.
	if accent == _styled_accent and _styled_button_count == _buttons.size(): return
	_styled_accent = accent
	_styled_button_count = _buttons.size()
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color("#202020")
	panel.set_corner_radius_all(8)
	panel.set_content_margin_all(4)
	add_theme_stylebox_override("panel", panel)
	var normal := _button_style(Color.TRANSPARENT)
	var hover := _button_style(Color("#383838"))
	var pressed := _button_style(Color("#424242"))
	var focus := StyleBoxFlat.new()
	focus.draw_center = false
	focus.border_color = accent
	focus.set_border_width_all(1)
	focus.set_corner_radius_all(5)
	for button in _buttons:
		button.add_theme_stylebox_override("normal", normal)
		button.add_theme_stylebox_override("hover", hover)
		button.add_theme_stylebox_override("pressed", pressed)
		button.add_theme_stylebox_override("hover_pressed", pressed)
		button.add_theme_stylebox_override("focus", focus)
		button.add_theme_color_override("font_color", Color("#CFCFCF"))
		button.add_theme_color_override("font_hover_color", Color.WHITE)
		button.add_theme_color_override("font_pressed_color", Color("#CFCFCF"))
		button.add_theme_color_override("font_hover_pressed_color", Color.WHITE)

func _button_style(background: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.set_corner_radius_all(5)
	style.set_content_margin(SIDE_LEFT, 8)
	style.set_content_margin(SIDE_RIGHT, 8)
	style.set_content_margin(SIDE_TOP, 1)
	style.set_content_margin(SIDE_BOTTOM, 1)
	return style
