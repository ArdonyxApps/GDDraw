@tool
extends VBoxContainer
## Shared controls for session previews and saved material authoring.
var toggle: CheckBox
var amount: SpinBox
var midlevel: SpinBox
var center_displacement: CheckBox
var preserve_edges: CheckBox
var edge_width: SpinBox
var _edge_row: HBoxContainer
var _edge_hint: Label
var _preview: Control
var _values: HBoxContainer
var creation_mode := false
var _defaults_pending := true
var _center_row: HBoxContainer
var _preserve_row: HBoxContainer
var toggle_info: Button
var center_info: Button
var edges_info: Button

func _init() -> void:
	toggle = CheckBox.new()
	toggle.text = "Displacement preview"
	toggle.tooltip_text = "Deform this preview sphere using its height map. Preview only: created/exported materials keep their existing parallax settings."
	var toggle_row := HBoxContainer.new()
	add_child(toggle_row)
	toggle_row.add_child(toggle)
	toggle_info = _info(toggle_row, toggle.tooltip_text)
	_values = HBoxContainer.new()
	add_child(_values)
	amount = _number("Amount", preload("res://addons/GDDraw/gddraw_material_displacement.gd").DEFAULT_AMOUNT, 0.4)
	amount.tooltip_text = "Geometry depth in preview units (sphere diameter is 1). Existing height strength is also respected."
	midlevel = _number("Midlevel", 1.0, 1.0)
	midlevel.tooltip_text = "Manual neutral height after height strength/inversion. White (1) is zero depth. Center displacement overrides this value while enabled."
	center_displacement = CheckBox.new()
	center_displacement.text = "Center displacement"
	center_displacement.tooltip_text = "Use the height map's estimated average as the neutral surface, accounting for height strength and inversion. Keeps detail height differences while reducing overall sinking or swelling. Overrides Midlevel while enabled."
	_center_row = HBoxContainer.new()
	add_child(_center_row)
	_center_row.add_child(center_displacement)
	center_info = _info(_center_row, center_displacement.tooltip_text)
	center_displacement.toggled.connect(func(_on): _changed())
	preserve_edges = CheckBox.new()
	preserve_edges.text = "Preserve edges"
	preserve_edges.tooltip_text = "Fade displacement to zero near open boundaries and hard edges, keeping their original positions and reducing gaps or overhangs between faces. Interior detail remains displaced; Edge width controls the transition. Use Materials → Prepare selected mesh edges on the object and save the scene. Unprepared meshes remain flat when this is enabled. Smooth, closed surfaces such as spheres generally need no edge protection."
	_preserve_row = HBoxContainer.new()
	add_child(_preserve_row)
	_preserve_row.add_child(preserve_edges)
	edges_info = _info(_preserve_row, preserve_edges.tooltip_text)
	_edge_row = HBoxContainer.new()
	add_child(_edge_row)
	var label := Label.new()
	label.text = "Edge width"
	_edge_row.add_child(label)
	edge_width = SpinBox.new()
	edge_width.min_value = 0.1
	edge_width.max_value = 50.0
	edge_width.step = 0.1
	edge_width.value = 3.0
	edge_width.suffix = "%"
	edge_width.tooltip_text = "Transition width as a percentage of the mesh's longest dimension. Boundary vertices stay in their original positions."
	_edge_row.add_child(edge_width)
	_edge_hint = Label.new()
	_edge_hint.text = "Use Materials → Prepare selected mesh edges before applying. Save the scene to retain the prepared mesh. Unprepared meshes remain flat."
	_edge_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_edge_hint.custom_minimum_size.x = 240
	add_child(_edge_hint)
	preserve_edges.toggled.connect(func(_on): _changed())
	edge_width.value_changed.connect(func(_value): _changed())
	toggle.toggled.connect(_displacement_toggled)
	amount.value_changed.connect(func(_value): _changed())
	midlevel.value_changed.connect(func(_value): _changed())
	_values.hide()

func _info(parent: Control, message: String) -> Button:
	var button := Button.new()
	button.icon = preload("res://addons/GDDraw/icons/circle-question-mark/circle-question-mark_0.svg")
	button.flat = true
	button.custom_minimum_size = Vector2(20, 20)
	button.expand_icon = true
	button.add_theme_constant_override("icon_max_width", 16)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.tooltip_text = message
	var style := StyleBoxEmpty.new()
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]: button.add_theme_stylebox_override(state, style)
	button.add_theme_color_override("icon_normal_color", Color("#B0B0B0"))
	button.add_theme_color_override("icon_hover_color", Color.WHITE)
	button.add_theme_color_override("icon_focus_color", Color.WHITE)
	parent.add_child(button)
	return button

func load_settings(settings: Dictionary) -> void:
	# New imports get helpful defaults on their first enable. Authored settings,
	# including explicit opt-outs and legacy manual midlevels, are preserved.
	_defaults_pending = settings.is_empty()
	toggle.set_pressed_no_signal(not settings.is_empty())
	amount.set_value_no_signal(settings.get("amount", preload("res://addons/GDDraw/gddraw_material_displacement.gd").DEFAULT_AMOUNT))
	midlevel.set_value_no_signal(settings.get("midlevel", 1.0))
	preserve_edges.set_pressed_no_signal(settings.get("preserve_edges", false))
	center_displacement.set_pressed_no_signal(settings.get("center_displacement", false))
	edge_width.set_value_no_signal(settings.get("edge_width", 0.03) * 100.0)
	_changed()

func _displacement_toggled(enabled: bool) -> void:
	if enabled and creation_mode and _defaults_pending:
		_defaults_pending = false
		center_displacement.set_pressed_no_signal(true)
		preserve_edges.set_pressed_no_signal(true)
	_changed()

func _number(label_text: String, initial: float, maximum: float) -> SpinBox:
	var label := Label.new()
	label.text = label_text
	_values.add_child(label)
	var value := SpinBox.new()
	value.max_value = maximum
	value.step = 0.01
	value.value = initial
	value.size_flags_horizontal = SIZE_EXPAND_FILL
	_values.add_child(value)
	return value

func bind_preview(preview: Control) -> void:
	_preview = preview
	_preview.material_changed.connect(_sync)
	_sync()

func _sync() -> void:
	if creation_mode: toggle.text = "Use displacement"
	toggle.disabled = not _preview.has_displacement_map()
	_values.visible = toggle.button_pressed and not toggle.disabled
	center_displacement.visible = creation_mode and _values.visible
	_center_row.visible = center_displacement.visible
	midlevel.editable = not (creation_mode and center_displacement.button_pressed)
	preserve_edges.visible = creation_mode and _values.visible
	_preserve_row.visible = preserve_edges.visible
	_edge_row.visible = preserve_edges.visible and preserve_edges.button_pressed
	_edge_hint.visible = _edge_row.visible
	if toggle.disabled:
		toggle.tooltip_text = "A height map is required for displacement preview."
	else:
		toggle.tooltip_text = "Use the height texture to move mesh vertices. Creates a ShaderMaterial with an embedded displacement shader. Amount controls geometry depth; Center displacement chooses its neutral height. The object needs enough subdivisions for detail. This changes the surface shape, unlike parallax alone." if creation_mode else "Deform this preview object using its height map. This display preference does not change the saved material."
	toggle_info.tooltip_text = toggle.tooltip_text
	if creation_mode: amount.tooltip_text = "Saved depth in mesh-local units, not a percentage. The preview sphere has a diameter of 1. Start small; strong depth needs denser geometry in both directions."

func _changed() -> void:
	if not _preview: return
	_preview.set_displacement(toggle.button_pressed, amount.value, midlevel.value)
	if creation_mode and _preview.has_method("set_edge_protection"):
		_preview.set_edge_protection(preserve_edges.button_pressed, edge_width.value / 100.0)
		_preview.set_center_displacement(center_displacement.button_pressed)
	_sync()
