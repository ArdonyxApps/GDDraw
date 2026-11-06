@tool
extends VBoxContainer
const ToolLimits := preload("res://addons/GDDraw/gddraw_tool_limits.gd")
const Warning := preload("res://addons/GDDraw/gddraw_displacement_warning.gd")
var preferred_maximum: float = ToolLimits.DEFAULTS[ToolLimits.DISPLACEMENT]
## Shared controls for session previews and saved material authoring.
var toggle: CheckBox
var amount: SpinBox
var midlevel: SpinBox
var center_displacement: CheckBox
var preserve_edges: CheckBox
var edge_width: SpinBox
var _edge_row: HBoxContainer
var advanced_toggle: Button
var advanced_fields: VBoxContainer
var edge_warning: Button
var edge_notice: AcceptDialog
var _advanced_row: HBoxContainer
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
	toggle.text = "Show displacement (preview only)"
	toggle.tooltip_text = "Show the material's saved displacement in this preview. This display preference does not change the saved material."
	var toggle_row := HBoxContainer.new()
	add_child(toggle_row)
	toggle_row.add_child(toggle)
	toggle_info = _info(toggle_row, toggle.tooltip_text)
	_values = HBoxContainer.new()
	add_child(_values)
	amount = _number("Amount", preload("res://addons/GDDraw/gddraw_material_displacement.gd").DEFAULT_AMOUNT, preferred_maximum)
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
	_advanced_row = HBoxContainer.new()
	add_child(_advanced_row)
	advanced_toggle = Button.new()
	advanced_toggle.text = "▸ Advanced displacement"
	advanced_toggle.flat = true
	advanced_toggle.toggle_mode = true
	advanced_toggle.tooltip_text = "Show edge protection and transition width. Preserve edges is recommended for hard edges and UV seams."
	_advanced_row.add_child(advanced_toggle)
	edge_warning = _info(_advanced_row, Warning.UNPROTECTED_MESSAGE)
	edge_warning.icon = preload("res://addons/GDDraw/icons/info/info_0.svg")
	edge_warning.add_theme_color_override("icon_normal_color", Color("#E8B86D"))
	edge_warning.hide()
	edge_notice = AcceptDialog.new()
	edge_notice.title = "Displacement edge protection"
	edge_notice.dialog_text = Warning.UNPROTECTED_MESSAGE
	edge_notice.dialog_autowrap = true
	add_child(edge_notice)
	edge_warning.pressed.connect(func(): edge_notice.popup_centered(Vector2i(460, 180)))
	advanced_fields = VBoxContainer.new()
	add_child(advanced_fields)
	advanced_fields.hide()
	advanced_toggle.toggled.connect(func(_on): _sync())
	preserve_edges = CheckBox.new()
	preserve_edges.text = "Preserve edges"
	preserve_edges.tooltip_text = "Fade displacement to zero near open boundaries, hard edges and UV seams to reduce gaps between faces. Disabling this can separate faces or create spikes; leave it on unless boundary movement is intentional. Interior detail remains displaced; Edge width controls the transition. GDDraw prepares supported static meshes for painting previews and painted-material saves. For standalone materials, use Materials > Prepare current object and save the scene. Unprepared meshes remain flat when protection is enabled."
	_preserve_row = HBoxContainer.new()
	advanced_fields.add_child(_preserve_row)
	_preserve_row.add_child(preserve_edges)
	edges_info = _info(_preserve_row, preserve_edges.tooltip_text)
	edges_info.icon = preload("res://addons/GDDraw/icons/info/info_0.svg")
	_edge_row = HBoxContainer.new()
	advanced_fields.add_child(_edge_row)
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
	preserve_edges.toggled.connect(func(_on): _changed())
	edge_width.value_changed.connect(func(_value): _changed())
	toggle.toggled.connect(_displacement_toggled)
	amount.value_changed.connect(func(_value):
		set_amount(amount.value)
		_changed())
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
	advanced_toggle.set_pressed_no_signal(false)
	edge_notice.hide()
	toggle.set_pressed_no_signal(not settings.is_empty())
	set_amount(settings.get("amount", preload("res://addons/GDDraw/gddraw_material_displacement.gd").DEFAULT_AMOUNT))
	midlevel.set_value_no_signal(settings.get("midlevel", 1.0))
	preserve_edges.set_pressed_no_signal(settings.get("preserve_edges", false))
	center_displacement.set_pressed_no_signal(settings.get("center_displacement", false))
	edge_width.set_value_no_signal(settings.get("edge_width", 0.03) * 100.0)
	_changed()

func set_preferred_maximum(value: float) -> void:
	preferred_maximum = ToolLimits.sanitize(ToolLimits.DISPLACEMENT, value)
	set_amount(amount.value)

func set_amount(value: float) -> void:
	ToolLimits.apply_field(amount, preferred_maximum, ToolLimits.MAX_DISPLACEMENT, value)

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
	_advanced_row.visible = creation_mode and _values.visible
	advanced_fields.visible = _advanced_row.visible and advanced_toggle.button_pressed
	advanced_toggle.text = "▾ Advanced displacement" if advanced_toggle.button_pressed else "▸ Advanced displacement"
	edge_warning.visible = _advanced_row.visible and not preserve_edges.button_pressed
	if not edge_warning.visible: edge_notice.hide()
	if toggle.disabled:
		toggle.tooltip_text = "A height map is required. Use displacement is saved with the material." if creation_mode else "The material must have Use displacement enabled to show geometry displacement."
	else:
		toggle.tooltip_text = "Saved with the material: use the height texture to move mesh vertices. Creates a ShaderMaterial with an embedded displacement shader. Amount controls geometry depth; Center displacement chooses its neutral height. The object needs enough subdivisions for detail. With this off, the height map uses parallax." if creation_mode else "Show the material's saved displacement in this preview. This display preference does not change the saved material."
	toggle_info.tooltip_text = toggle.tooltip_text
	if creation_mode: amount.tooltip_text = "Saved depth in mesh-local units, not a percentage. The preview sphere has a diameter of 1. Start small; strong depth needs denser geometry in both directions."

func _changed() -> void:
	if not _preview: return
	if creation_mode: _preview.set_displacement(toggle.button_pressed, amount.value, midlevel.value)
	else: _preview.set_displacement_visible(toggle.button_pressed)
	if creation_mode and _preview.has_method("set_edge_protection"):
		_preview.set_edge_protection(preserve_edges.button_pressed, edge_width.value / 100.0)
		_preview.set_center_displacement(center_displacement.button_pressed)
	_sync()
