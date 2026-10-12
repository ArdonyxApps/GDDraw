@tool
extends Button
## Couples mapping axes without emitting a second edit or changing values on link.
const LINKED := preload("res://addons/GDDraw/icons/link/link_1.svg")
const UNLINKED := preload("res://addons/GDDraw/icons/unlink/unlink_0.svg")
var _x: SpinBox
var _y: SpinBox
var _proportional := true
var _previous := Vector2.ZERO

func _init() -> void:
	style_button(self)
	toggle_mode = true
	icon = UNLINKED
	toggled.connect(func(enabled):
		icon = LINKED if enabled else UNLINKED
		rebase())

static func add_axis_label(row: HBoxContainer, axis: String, link: Button = null) -> void:
	var parent: HBoxContainer = row
	if link:
		parent = HBoxContainer.new()
		parent.add_theme_constant_override("separation", 0)
		row.add_child(parent)
		parent.add_child(link)
	var label := Label.new()
	label.text = axis
	parent.add_child(label)

static func style_button(button: Button) -> void:
	button.flat = true
	button.expand_icon = true
	button.custom_minimum_size = Vector2(20, 20)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.add_theme_constant_override("icon_max_width", 16)
	var style := StyleBoxEmpty.new()
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		button.add_theme_stylebox_override(state, style)
	button.add_theme_color_override("icon_normal_color", Color("#C4C4C4"))
	button.add_theme_color_override("icon_hover_color", Color.WHITE)
	button.add_theme_color_override("icon_focus_color", Color.WHITE)
	button.add_theme_color_override("icon_disabled_color", Color(1, 1, 1, 0.35))

func bind_axes(x: SpinBox, y: SpinBox, proportional: bool) -> void:
	_x = x
	_y = y
	_proportional = proportional
	button_pressed = proportional
	tooltip_text = "Link/unlink scale X and Y. Linked edits keep their current proportions; a zero axis uses the same change on both axes." if proportional else "Link/unlink offset X and Y. Linked edits move both axes by the same amount."
	rebase()
	x.value_changed.connect(func(_value): _edit(true))
	y.value_changed.connect(func(_value): _edit(false))

func rebase() -> void:
	if _x and _y: _previous = Vector2(_x.value, _y.value)

func _edit(changed_x: bool) -> void:
	if button_pressed:
		var edited := _x if changed_x else _y
		var paired := _y if changed_x else _x
		var before := _previous.x if changed_x else _previous.y
		var other := _previous.y if changed_x else _previous.x
		var value := other * edited.value / before if _proportional and not is_zero_approx(before) else other + edited.value - before
		paired.set_value_no_signal(value)
	rebase()
