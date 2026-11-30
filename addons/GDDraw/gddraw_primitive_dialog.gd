@tool
extends ConfirmationDialog
const Creator := preload("res://addons/GDDraw/editor_integration/gddraw_primitive_creator.gd")
signal creation_requested(options: Dictionary)
var destination := OptionButton.new()
var shape := OptionButton.new()
var resolution := OptionButton.new()
var detail := OptionButton.new()
var message := Label.new()
var detail_note := Label.new()
var _detail_row: HBoxContainer
var _kind := Creator.Kind.CSG
var _scene: Node
var _folder := ""
var _creator := Creator.new()

func _init() -> void:
	name = "Create Painting Primitive"
	ok_button_text = "Create"
	dialog_hide_on_ok = false
	var fields := VBoxContainer.new()
	fields.add_theme_constant_override("separation", 10)
	fields.custom_minimum_size.x = 420
	add_child(fields)
	destination.add_item("Add to current scene", Creator.Destination.CURRENT_SCENE)
	destination.add_item("Create new scene", Creator.Destination.NEW_SCENE)
	destination.tooltip_text = "Add the object to the edited 3D scene, or save a new scene and open it in a separate tab."
	_row(fields, "Scene", destination)
	_row(fields, "Shape", shape)
	_row(fields, "Texture resolution", resolution)
	for value in Creator.RESOLUTIONS: resolution.add_item("%d × %d px" % [value, value], value)
	resolution.select(Creator.RESOLUTIONS.find(512))
	resolution.tooltip_text = "Pixel dimensions of the new albedo texture. This controls painting resolution, independently of mesh geometry."
	_detail_row = _row(fields, "Mesh detail", detail)
	for index in Creator.DETAILS.size(): detail.add_item(["Low", "Medium", "High"][index], Creator.DETAILS[index])
	detail.select(1)
	detail.tooltip_text = "Adds vertices and segments for geometry detail. It does not add texture pixels, repack UVs, or prepare displacement edges. Cylinder caps can need finer subdivision through model tools."
	detail_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail_note.custom_minimum_size.x = 420
	fields.add_child(detail_note)
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message.custom_minimum_size.x = 420
	message.tooltip_text = "The object has its own material and opaque albedo PNG. New scenes are saved at the location you choose; additions to the current scene use editor undo/redo."
	fields.add_child(message)
	shape.item_selected.connect(func(_index): _validate())
	resolution.item_selected.connect(func(_index): _validate())
	detail.item_selected.connect(func(_index): _validate())
	destination.item_selected.connect(func(_index): _validate())
	confirmed.connect(func():
		if _validate(): creation_requested.emit(options()))

func _row(parent: Control, caption: String, input: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = caption
	label.custom_minimum_size.x = 145
	row.add_child(label)
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(input)
	parent.add_child(row)
	return row

func open(kind: int, scene: Node, folder: String) -> void:
	_kind = kind
	_scene = scene
	var has_scene := is_instance_valid(scene) and scene is Node3D
	destination.set_item_disabled(0, not has_scene)
	destination.select(0 if has_scene else 1)
	_folder = folder
	resolution.tooltip_text = "Pixel dimensions of the new albedo texture, saved in " + folder + ". This controls painting resolution, independently of mesh geometry."
	title = "Create CSG" if kind == Creator.Kind.CSG else "Create MeshInstance3D"
	shape.clear()
	for shape_id in Creator.shapes_for(kind): shape.add_item(Creator.LABELS[shape_id], shape_id)
	_validate()
	reset_size()
	popup_centered(Vector2i(460, 270))

func options() -> Dictionary:
	return {"kind": _kind, "shape": shape.get_selected_id(), "resolution": resolution.get_selected_id(), "detail": detail.get_selected_id(), "destination": destination.get_selected_id()}

func _validate() -> bool:
	var box_csg := _kind == Creator.Kind.CSG and shape.get_selected_id() == Creator.Shape.BOX
	_detail_row.visible = not box_csg
	detail_note.text = "CSG stays editable. Model tools can subdivide a static copy later." if box_csg else "CSG stays editable. Mesh detail increases radial segments."
	if _kind == Creator.Kind.MESH: detail_note.text = "Texture resolution sets paint detail; mesh detail adds vertices."
	var result := _creator.validate_primitive(_scene if is_instance_valid(_scene) else null, _folder, options())
	message.text = result.message
	if result.success and destination.get_selected_id() == Creator.Destination.NEW_SCENE:
		message.text = "Choose where to save the new scene after clicking Create."
	get_ok_button().disabled = not result.success
	return result.success
