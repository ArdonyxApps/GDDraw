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

func _init() -> void:
	toggle = CheckBox.new()
	toggle.text = "Displacement preview"
	toggle.tooltip_text = "Deform this preview sphere using its height map. Preview only: created/exported materials keep their existing parallax settings."
	add_child(toggle)
	_values = HBoxContainer.new()
	add_child(_values)
	amount = _number("Amount", preload("res://addons/GDDraw/gddraw_material_displacement.gd").DEFAULT_AMOUNT, 0.4)
	amount.tooltip_text = "Geometry depth in preview units (sphere diameter is 1). Existing height strength is also respected."
	midlevel = _number("Midlevel", 1.0, 1.0)
	midlevel.tooltip_text = "Manual neutral height after height strength/inversion. White (1) is zero depth. Center displacement overrides this value while enabled."
	center_displacement = CheckBox.new()
	center_displacement.text = "Center displacement"
	center_displacement.tooltip_text = "Use the height map's estimated average as the neutral surface, accounting for height strength and inversion. Keeps detail height differences while reducing overall sinking or swelling. Overrides Midlevel while enabled."
	add_child(center_displacement)
	center_displacement.toggled.connect(func(_on): _changed())
	preserve_edges = CheckBox.new()
	preserve_edges.text = "Preserve edges"
	add_child(preserve_edges)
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
	toggle.toggled.connect(func(_on): _changed())
	amount.value_changed.connect(func(_value): _changed())
	midlevel.value_changed.connect(func(_value): _changed())
	_values.hide()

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
	midlevel.editable = not (creation_mode and center_displacement.button_pressed)
	preserve_edges.visible = creation_mode and _values.visible
	_edge_row.visible = preserve_edges.visible and preserve_edges.button_pressed
	_edge_hint.visible = _edge_row.visible
	if toggle.disabled:
		toggle.tooltip_text = "A height map is required for displacement preview."
	else:
		toggle.tooltip_text = "Create a ShaderMaterial with displacement, Amount and Midlevel saved. The shader is embedded in the material." if creation_mode else "Deform this preview sphere using its height map. This display preference does not change the saved material."
	if creation_mode: amount.tooltip_text = "Saved depth in mesh-local units, not a percentage. The preview sphere has a diameter of 1. Start small; strong depth needs denser geometry in both directions."

func _changed() -> void:
	if not _preview: return
	_preview.set_displacement(toggle.button_pressed, amount.value, midlevel.value)
	if creation_mode and _preview.has_method("set_edge_protection"):
		_preview.set_edge_protection(preserve_edges.button_pressed, edge_width.value / 100.0)
		_preview.set_center_displacement(center_displacement.button_pressed)
	_sync()
