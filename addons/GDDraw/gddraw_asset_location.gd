@tool
extends HBoxContainer
signal reveal_requested(path: String)
signal locate_requested
signal browse_requested
var caption := Label.new()
var field := LineEdit.new()
var reveal := Button.new()
var locate := Button.new()
var browse := Button.new()
var info := Button.new()
var _path := ""

func _init() -> void:
	add_theme_constant_override("separation", 4)
	caption.text = "Location"
	add_child(caption)
	field.editable = false
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.custom_minimum_size.x = 40
	add_child(field)
	reveal.icon = preload("res://addons/GDDraw/icons/folder-open/folder-open_0.svg")
	reveal.tooltip_text = "Show source location"
	reveal.pressed.connect(func(): reveal_requested.emit(_path))
	add_child(reveal)
	var copy := Button.new()
	copy.icon = preload("res://addons/GDDraw/icons/copy/copy_0.svg")
	copy.tooltip_text = "Copy full path"
	copy.pressed.connect(func(): DisplayServer.clipboard_set(_path))
	add_child(copy)
	locate.text = "Locate…"
	locate.pressed.connect(func(): locate_requested.emit())
	locate.hide()
	add_child(locate)
	browse.text = "Browse…"
	browse.pressed.connect(func(): browse_requested.emit())
	browse.hide()
	add_child(browse)
	info.icon = preload("res://addons/GDDraw/icons/info/info_0.svg")
	var dialog := AcceptDialog.new()
	dialog.title = "File Location"
	add_child(dialog)
	info.pressed.connect(func():
		dialog.dialog_text = info.tooltip_text
		dialog.popup_centered(Vector2i(480, 160)))
	info.hide()
	add_child(info)
	# Native SVG dimensions otherwise make the entire row taller than text buttons.
	for button: Button in [reveal, copy, info]:
		button.expand_icon = false
		button.custom_minimum_size = Vector2(28, 28)
		button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		button.add_theme_constant_override("icon_max_width", 18)
		button.add_theme_constant_override("h_separation", 0)
		for state in ["normal", "hover", "pressed", "disabled", "focus"]:
			var style := button.get_theme_stylebox(state).duplicate()
			style.set_content_margin_all(4)
			button.add_theme_stylebox_override(state, style)

func show_path(value: String, message := "", missing := false) -> void:
	_path = value
	field.text = value if not value.is_empty() else "Not saved yet"
	field.tooltip_text = value
	reveal.disabled = value.is_empty() or missing
	locate.visible = missing
	info.visible = not message.is_empty()
	info.tooltip_text = message

func _ready() -> void:
	theme_changed.connect(_sync_field_theme)
	_sync_field_theme()

func _sync_field_theme() -> void:
	var style := field.get_theme_stylebox("normal", "LineEdit").duplicate()
	if style is StyleBoxFlat:
		# Keep the theme's fill and padding without its inset bottom border/shadow.
		for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
			style.set_content_margin(side, style.get_margin(side))
		style.set_border_width_all(0)
		style.shadow_size = 0
	field.add_theme_stylebox_override("read_only", style)
	field.add_theme_color_override("font_uneditable_color", field.get_theme_color("font_color", "LineEdit"))
