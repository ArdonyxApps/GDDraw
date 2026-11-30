@tool
extends HBoxContainer
signal changed(value: float)
signal pan_toggled(enabled: bool)
signal fit_requested
var minimum := 0.5
var maximum := 4.0
var pan: Button
var value := 1.0
var reset: Button
var readout: Label
var zoom_out: Button
var zoom_in: Button

func _init() -> void:
	add_theme_constant_override("separation", 2)
	zoom_out = add_icon_button(preload("res://addons/GDDraw/icons/zoom-out/zoom-out_0.svg"), "Zoom out")
	zoom_out.pressed.connect(func(): set_zoom(value / 1.25))
	readout = Label.new()
	readout.text = "100%"
	readout.custom_minimum_size = Vector2(58, 28)
	readout.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	readout.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	readout.add_theme_stylebox_override("normal", _style(Color("#292929")))
	readout.add_theme_color_override("font_color", Color("#C4C4C4"))
	add_child(readout)
	zoom_in = add_icon_button(preload("res://addons/GDDraw/icons/zoom-in/zoom-in_0.svg"), "Zoom in")
	zoom_in.pressed.connect(func(): set_zoom(value * 1.25))
	reset = add_icon_button(preload("res://addons/GDDraw/icons/refresh-ccw/refresh-ccw_0.svg"), "Reset preview zoom")
	reset.pressed.connect(func():
		if pan: fit_requested.emit()
		else: set_zoom(1.0))

func enable_navigation() -> void:
	pan = add_icon_button(preload("res://addons/GDDraw/icons/move/move_0.svg"), "Move preview (middle-drag also pans)")
	move_child(pan, 0)
	pan.toggle_mode = true
	pan.toggled.connect(func(enabled):
		pan.icon = preload("res://addons/GDDraw/icons/move/move_1.svg") if enabled else preload("res://addons/GDDraw/icons/move/move_0.svg")
		pan_toggled.emit(enabled))
	reset.tooltip_text = "Fit and center preview"

func add_icon_button(icon: Texture2D, tooltip: String) -> Button:
	var button := make_icon_button(icon, tooltip)
	add_child(button)
	return button

static func make_icon_button(icon: Texture2D, tooltip: String) -> Button:
	var button := Button.new()
	button.icon = icon
	button.tooltip_text = tooltip
	button.custom_minimum_size = Vector2(28, 28)
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.add_theme_constant_override("icon_max_width", 18)
	button.add_theme_constant_override("h_separation", 0)
	# Same assets, dimensions, and colors as the main 2D/3D zoom controls.
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var color := Color("#383838") if state == "hover" else (Color("#424242") if state in ["pressed", "hover_pressed"] else Color("#292929"))
		button.add_theme_stylebox_override(state, _style(color))
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		button.add_theme_color_override("icon_" + state + "_color", Color.WHITE)
	button.add_theme_color_override("icon_disabled_color", Color(1, 1, 1, 0.35))
	return button

static func _style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(4)
	style.set_content_margin_all(0)
	return style

func set_zoom(next: float) -> void:
	value = clampf(next, minimum, maximum)
	readout.text = "%d%%" % roundi(value * 100)
	zoom_out.disabled = is_equal_approx(value, minimum)
	zoom_in.disabled = is_equal_approx(value, maximum)
	changed.emit(value)
