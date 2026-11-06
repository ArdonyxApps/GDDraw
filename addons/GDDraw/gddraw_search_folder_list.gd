@tool
extends VBoxContainer
## Extra discovery roots; changing this list never moves or writes asset files.
signal folders_changed(folders: PackedStringArray)
const Paths := preload("res://addons/GDDraw/gddraw_storage_paths.gd")
var folders := PackedStringArray()
var project_only := false
var rows: VBoxContainer
var add_button: Button
var picker: FileDialog
var message: Label
var _picked_field: LineEdit
var _style_field := Callable()
var _style_button := Callable()
var _updating := false

func _init() -> void:
	rows = VBoxContainer.new()
	add_child(rows)
	add_button = Button.new()
	add_button.text = "Add folder…"
	add_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	add_button.pressed.connect(func():
		var field := _add_row("")
		field.grab_focus())
	add_child(add_button)
	message = Label.new()
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message.hide()
	add_child(message)
	picker = FileDialog.new()
	picker.title = "Additional Search Folder"
	picker.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	picker.dir_selected.connect(func(path: String):
		if is_instance_valid(_picked_field) and _picked_field.is_inside_tree():
			_picked_field.text = path
			_commit(_picked_field))
	add_child(picker)

func configure(values: PackedStringArray, only_project: bool, field_style := Callable(), button_style := Callable()) -> void:
	project_only = only_project
	_style_field = field_style
	_style_button = button_style
	picker.access = FileDialog.ACCESS_RESOURCES if project_only else FileDialog.ACCESS_FILESYSTEM
	if _style_button.is_valid(): _style_button.call(add_button)
	_updating = true
	for row in rows.get_children():
		rows.remove_child(row)
		row.queue_free()
	folders = Paths.unique_search_folders(values, project_only)
	for folder in folders: _add_row(folder)
	_updating = false
	message.hide()
	_update_add_button()

func _add_row(path: String) -> LineEdit:
	var row := HBoxContainer.new()
	rows.add_child(row)
	var field := LineEdit.new()
	field.text = path
	field.placeholder_text = "res://assets/materials" if project_only else "Project or filesystem folder"
	field.tooltip_text = path
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.set_meta("committed_path", path)
	if _style_field.is_valid(): _style_field.call(field)
	row.add_child(field)
	field.text_submitted.connect(func(_text): _commit(field))
	field.focus_exited.connect(func():
		if not field.text.strip_edges().is_empty(): _commit(field))
	var browse := Button.new()
	browse.icon = preload("res://addons/GDDraw/icons/folder-open/folder-open_0.svg")
	browse.tooltip_text = "Choose a search folder"
	browse.pressed.connect(func():
		_picked_field = field
		var folder := Paths.search_path(field.text)
		if not folder.is_empty() and DirAccess.dir_exists_absolute(folder):
			picker.current_dir = folder if project_only else ProjectSettings.globalize_path(folder)
		picker.popup_centered_ratio(0.7))
	row.add_child(browse)
	var remove := Button.new()
	remove.icon = preload("res://addons/GDDraw/icons/trash-2/trash-2_0.svg")
	remove.tooltip_text = "Remove this search folder. Asset files are kept."
	remove.pressed.connect(func():
		_updating = true
		rows.remove_child(row)
		row.queue_free()
		_updating = false
		message.hide()
		_publish())
	row.add_child(remove)
	for button in [browse, remove]:
		button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		button.expand_icon = false
		button.add_theme_constant_override("icon_max_width", 18)
		button.add_theme_constant_override("h_separation", 0)
		button.custom_minimum_size = Vector2(28, 28)
		if _style_button.is_valid(): _style_button.call(button)
		for state in ["normal", "hover", "pressed", "focus"]:
			var style := button.get_theme_stylebox(state).duplicate() as StyleBox
			style.set_content_margin_all(4)
			button.add_theme_stylebox_override(state, style)
	_update_add_button()
	return field

func _commit(field: LineEdit) -> void:
	if _updating or not is_instance_valid(field) or field.get_parent().get_parent() != rows: return
	var folder := Paths.search_path(field.text)
	var error := Paths.search_folder_error(field.text, project_only)
	if error.is_empty():
		for row in rows.get_children():
			var other: LineEdit = row.get_child(0)
			var other_path := str(other.get_meta("committed_path"))
			if other != field and not other_path.is_empty() and Paths.path_key(other_path) == Paths.path_key(folder):
				error = "This folder is already in the list."
				break
	if not error.is_empty():
		message.text = error + " The change was not applied."
		message.show()
		return
	field.text = folder
	field.tooltip_text = folder
	field.set_meta("committed_path", folder)
	message.text = "Folder not found. It will be scanned when available: " + folder
	message.visible = not DirAccess.dir_exists_absolute(folder)
	_publish()

func _publish() -> void:
	var values := PackedStringArray()
	for row in rows.get_children(): values.append(str(row.get_child(0).get_meta("committed_path", "")))
	values = Paths.unique_search_folders(values, project_only)
	_update_add_button()
	if values == folders: return
	folders = values
	folders_changed.emit(folders)

func _update_add_button() -> void:
	add_button.disabled = rows.get_child_count() >= Paths.MAX_SEARCH_FOLDERS
