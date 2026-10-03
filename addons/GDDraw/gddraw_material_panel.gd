@tool
extends VBoxContainer
signal material_chosen
signal replace_requested
signal placement_requested
signal export_requested
signal filesystem_refresh_requested
const Library := preload("res://addons/GDDraw/gddraw_material_library.gd")
const Source := preload("res://addons/GDDraw/gddraw_material_source.gd")
const Grid := preload("res://addons/GDDraw/gddraw_material_grid.gd")
const Editor := preload("res://addons/GDDraw/gddraw_material_editor.gd")
const Sphere := preload("res://addons/GDDraw/gddraw_material_sphere.gd")
var library := Library.new()
var chosen: Dictionary = {}
var folder := Library.DEFAULT_FOLDER
var _settings: Object
var _editing_layer := false
var _editable := false
var _preview_key := ""
var _sphere_key := ""
var selected_preview: Sphere
var _preview_timer: Timer
var grid: Grid
var scroll: ScrollContainer
var menu: MenuButton
var settings_button: Button
var new_button: Button
var search: LineEdit
var description: Label
var details: PanelContainer
var _details_content: VBoxContainer
var _settings_surface: PanelContainer
var placement_button: Button
var cancel_button: Button
var scale_x: SpinBox
var scale_y: SpinBox
var offset_x: SpinBox
var offset_y: SpinBox
var repeat_button: CheckBox
var preview_mode: OptionButton
var channel_preview: TextureRect
var editor: Editor
var save_dialog: ConfirmationDialog
var save_name: LineEdit
var save_notice: Label
var _saved_material: StandardMaterial3D

func _init() -> void:
	name = "Materials"
	add_theme_constant_override("separation", 6)
	var toolbar := HBoxContainer.new()
	add_child(toolbar)
	new_button = Button.new()
	new_button.text = "+"
	new_button.custom_minimum_size = Vector2(28, 28)
	new_button.tooltip_text = "New Material"
	new_button.pressed.connect(func(): editor.popup_centered(Vector2i(760, 540)))
	toolbar.add_child(new_button)
	settings_button = Button.new()
	settings_button.icon = preload("res://addons/GDDraw/icons/settings/settings_0.svg")
	settings_button.custom_minimum_size = Vector2(28, 28)
	settings_button.tooltip_text = "Selected material settings and channel previews"
	settings_button.toggle_mode = true
	settings_button.toggled.connect(func(open):
		details.visible = open
		scroll.visible = not open
		if open: _update_preview())
	toolbar.add_child(settings_button)
	search = LineEdit.new()
	search.placeholder_text = "Search materials"
	search.tooltip_text = "Filter materials by name"
	search.clear_button_enabled = true
	search.size_flags_horizontal = SIZE_EXPAND_FILL
	search.add_theme_constant_override("minimum_character_width", 3)
	search.text_changed.connect(func(value: String): grid.set_filter(value))
	toolbar.add_child(search)
	menu = MenuButton.new()
	menu.text = "⋮"
	menu.custom_minimum_size = Vector2(28, 28)
	menu.tooltip_text = "Material actions"
	var popup := menu.get_popup()
	popup.add_item("Refresh Materials", 0)
	popup.add_item("Save as New Material…", 1)
	popup.add_item("Export Painted Material…", 2)
	popup.add_item("Replace Selected Layer Material", 3)
	popup.add_separator("View")
	for i in range(3): popup.add_radio_check_item(["Small Tiles", "Medium Tiles", "Large Tiles"][i], 10 + i)
	popup.id_pressed.connect(_menu_action)
	popup.about_to_popup.connect(_update_menu)
	toolbar.add_child(menu)
	description = Label.new()
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.hide()
	add_child(description)
	scroll = ScrollContainer.new()
	scroll.custom_minimum_size.y = 100
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
	add_child(scroll)
	grid = Grid.new()
	grid.scroll = scroll
	grid.selected.connect(_choose)
	scroll.add_child(grid)
	scroll.get_v_scroll_bar().value_changed.connect(func(_value): grid._refresh())
	scroll.resized.connect(grid._refresh)
	details = PanelContainer.new()
	details.size_flags_vertical = SIZE_EXPAND_FILL
	details.hide()
	add_child(details)
	_details_content = VBoxContainer.new()
	_details_content.add_theme_constant_override("separation", 6)
	details.add_child(_details_content)
	selected_preview = Sphere.new()
	selected_preview.custom_minimum_size = Vector2(0, 144)
	selected_preview.size_flags_vertical = SIZE_SHRINK_CENTER
	selected_preview.viewport.size = Vector2i(256, 256)
	_details_content.add_child(selected_preview)
	channel_preview = TextureRect.new()
	channel_preview.custom_minimum_size = Vector2(0, 144)
	channel_preview.size_flags_vertical = SIZE_SHRINK_CENTER
	channel_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	channel_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	channel_preview.hide()
	_details_content.add_child(channel_preview)
	details.visibility_changed.connect(func():
		if not details.is_visible_in_tree():
			selected_preview.show_material(null)
			_sphere_key = ""
		elif not chosen.is_empty(): _update_preview())
	_settings_surface = PanelContainer.new()
	_settings_surface.name = "Settings"
	_settings_surface.size_flags_vertical = SIZE_EXPAND_FILL
	_details_content.add_child(_settings_surface)
	var fields := VBoxContainer.new()
	_settings_surface.add_child(fields)
	var preview_row := HBoxContainer.new()
	fields.add_child(preview_row)
	var preview_label := Label.new()
	preview_label.text = "Preview:"
	preview_row.add_child(preview_label)
	preview_mode = OptionButton.new()
	preview_mode.add_item("Material Sphere")
	for channel_name in Source.CHANNELS:
		preview_mode.add_item(Source.channel_label(channel_name))
		preview_mode.set_item_metadata(preview_mode.item_count - 1, channel_name)
	preview_mode.item_selected.connect(func(_index): _update_preview())
	preview_row.add_child(preview_mode)
	var scale_fields := _placement_pair("Scale", 1.0, fields)
	scale_x = scale_fields[0]
	scale_y = scale_fields[1]
	var offset_fields := _placement_pair("Offset", 0.0, fields)
	offset_x = offset_fields[0]
	offset_y = offset_fields[1]
	repeat_button = CheckBox.new()
	repeat_button.text = "Repeat texture"
	repeat_button.button_pressed = true
	repeat_button.toggled.connect(func(_value): _draft_changed())
	fields.add_child(repeat_button)
	var actions := HBoxContainer.new()
	fields.add_child(actions)
	placement_button = Button.new()
	placement_button.text = "Apply"
	placement_button.pressed.connect(_apply_placement)
	actions.add_child(placement_button)
	cancel_button = Button.new()
	cancel_button.text = "Cancel"
	cancel_button.pressed.connect(_restore_placement)
	actions.add_child(cancel_button)
	style_details(Color(0.30, 0.30, 0.30), Color("#292929"))
	_preview_timer = Timer.new()
	_preview_timer.one_shot = true
	_preview_timer.wait_time = 0.12
	_preview_timer.timeout.connect(_update_preview)
	add_child(_preview_timer)
	editor = Editor.new()
	editor.created.connect(_create_material)
	add_child(editor)
	save_dialog = ConfirmationDialog.new()
	save_dialog.title = "Save as New Material"
	save_dialog.ok_button_text = "Save"
	save_dialog.dialog_hide_on_ok = false
	var save_fields := VBoxContainer.new()
	save_dialog.add_child(save_fields)
	save_name = LineEdit.new()
	save_name.placeholder_text = "Material name"
	save_fields.add_child(save_name)
	save_notice = Label.new()
	save_notice.custom_minimum_size.x = 380
	save_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	save_fields.add_child(save_notice)
	save_dialog.confirmed.connect(_save_copy)
	add_child(save_dialog)

func _placement_pair(title: String, initial: float, parent: Control) -> Array[SpinBox]:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	parent.add_child(row)
	var label := Label.new()
	label.text = title
	label.custom_minimum_size.x = 44
	row.add_child(label)
	var result: Array[SpinBox] = []
	for axis in ["X", "Y"]:
		var axis_label := Label.new()
		axis_label.text = axis
		row.add_child(axis_label)
		var spin := SpinBox.new()
		spin.min_value = -1000
		spin.max_value = 1000
		spin.step = 0.01
		spin.value = initial
		spin.custom_minimum_size.x = 68
		spin.get_line_edit().expand_to_text_length = false
		spin.get_line_edit().add_theme_constant_override("minimum_character_width", 3)
		spin.size_flags_horizontal = SIZE_EXPAND_FILL
		spin.tooltip_text = title + " " + axis
		spin.value_changed.connect(func(_value): _draft_changed())
		row.add_child(spin)
		result.append(spin)
	return result

func style_details(background: Color, image_background: Color) -> void:
	var panel := StyleBoxFlat.new()
	panel.bg_color = background
	panel.content_margin_top = 10
	details.add_theme_stylebox_override("panel", panel)
	var controls := StyleBoxFlat.new()
	controls.bg_color = image_background
	controls.set_content_margin_all(6)
	_settings_surface.add_theme_stylebox_override("panel", controls)
	selected_preview.set_background_color(image_background)

func configure(settings: Object, previewer: Object = null) -> void:
	_settings = settings
	folder = str(settings.get_project_metadata("GDDraw", "material_directory", Library.DEFAULT_FOLDER)) if settings else Library.DEFAULT_FOLDER
	grid.previewer = previewer
	if previewer and previewer.has_signal("preview_invalidated") and not previewer.is_connected("preview_invalidated", grid.invalidate_preview):
		previewer.connect("preview_invalidated", grid.invalidate_preview)
	grid.set_mode(int(settings.get_project_metadata("GDDraw", "material_tile_size", 1)) if settings else 1)
	rescan()

func rescan() -> void:
	library.scan(folder)
	grid.set_entries(library.entries)
	description.tooltip_text = "\n".join(library.issues)
	if chosen.is_empty() and not library.entries.is_empty(): _choose(0)
	else:
		for i in range(library.entries.size()):
			if chosen.has("path") and library.entries[i].get("path", "") == chosen.path: grid.selected_index = i
	_update_menu()

func _choose(index: int) -> void:
	var resolved := library.resolve_entry(index)
	if not resolved.get("ok", true):
		description.text = str(resolved.message)
		description.show()
		return
	chosen = resolved
	_editing_layer = false
	grid.selected_index = index
	grid.queue_redraw()
	_restore_placement()
	_update_labels()
	material_chosen.emit()

func placement() -> Dictionary:
	return {"scale": chosen.get("scale", Vector2.ONE), "offset": chosen.get("offset", Vector2.ZERO), "repeat": chosen.get("repeat", true)}

func draft_placement() -> Dictionary:
	return {"scale": Vector2(scale_x.value, scale_y.value), "offset": Vector2(offset_x.value, offset_y.value), "repeat": repeat_button.button_pressed}

func _load_placement(scale: Vector2, offset: Vector2, repeat_texture: bool) -> void:
	scale_x.set_value_no_signal(scale.x)
	scale_y.set_value_no_signal(scale.y)
	offset_x.set_value_no_signal(offset.x)
	offset_y.set_value_no_signal(offset.y)
	repeat_button.set_pressed_no_signal(repeat_texture)
	_draft_changed()

func _restore_placement() -> void:
	var value := placement()
	_load_placement(value.scale, value.offset, value.repeat)
	_update_preview()

func _draft_changed() -> void:
	if not cancel_button or not repeat_button: return
	var changed := draft_placement() != placement()
	placement_button.disabled = not changed or chosen.is_empty() or (_editing_layer and not _editable)
	cancel_button.disabled = not changed
	if _preview_timer and details.is_visible_in_tree(): _preview_timer.start()

func _apply_placement() -> void:
	if _editing_layer and not _editable: return
	var draft := draft_placement()
	chosen.merge(draft, true)
	if _editing_layer: placement_requested.emit()
	else: material_chosen.emit()
	_draft_changed()
	_update_preview()

func select_layer(node, editable: bool, restore_source := true) -> void:
	var is_material: bool = node != null and node.is_material_layer()
	_editable = is_material and editable
	if not is_material: _editing_layer = false
	if is_material and restore_source:
		var payload = node.material_payload
		chosen = {"name": node.name, "source": payload.get_source(), "scale": payload.uv_scale, "offset": payload.uv_offset, "repeat": payload.repeat_texture}
		_editing_layer = true
		grid.selected_index = -1
		grid.queue_redraw()
		_restore_placement()
	elif is_material and not chosen.is_empty():
		# Commit refreshes preserve the chosen source, but the newly painted layer
		# is now the settings target when its source and placement match.
		var payload = node.material_payload
		if chosen.source.get_fingerprint() == payload.get_source().get_fingerprint() and placement() == {"scale": payload.uv_scale, "offset": payload.uv_offset, "repeat": payload.repeat_texture}:
			_editing_layer = true
			chosen["name"] = node.name
	_update_labels()
	_draft_changed()

func _update_labels() -> void:
	description.hide()
	settings_button.tooltip_text = ("Layer: " if _editing_layer else "Material: ") + str(chosen.get("name", "No material"))
	if _editing_layer and not _editable: settings_button.tooltip_text += " (locked)"
	selected_preview.tooltip_text = settings_button.tooltip_text
	channel_preview.tooltip_text = settings_button.tooltip_text
	_update_menu()
	_update_preview()

func _update_preview() -> void:
	if not preview_mode: return
	var show_sphere := preview_mode.selected == 0
	selected_preview.visible = show_sphere
	channel_preview.visible = not show_sphere
	if show_sphere:
		_update_sphere_preview()
		return
	# Channel inspection needs no live 3D material or viewport rendering.
	selected_preview.show_material(null)
	_sphere_key = ""
	if not details or not details.is_visible_in_tree() or not channel_preview or not channel_preview.is_visible_in_tree() or chosen.is_empty(): return
	var source = chosen.source
	var draft := draft_placement()
	var channel_name: StringName = preview_mode.get_selected_metadata()
	var key: String = source.get_fingerprint() + var_to_str(draft) + str(channel_name)
	if key == _preview_key: return
	var pixels: Image = source.sample_region(channel_name, Vector2i(256, 256), Rect2i(0, 0, 256, 256), draft.scale, draft.offset, draft.repeat)
	channel_preview.texture = ImageTexture.create_from_image(pixels)
	_preview_key = key

func _update_sphere_preview() -> void:
	if not details or not details.is_visible_in_tree() or chosen.is_empty(): return
	var source = chosen.source
	var draft := draft_placement()
	var key: String = source.get_fingerprint() + var_to_str(draft)
	if key == _sphere_key: return
	# Downsample only the selected source. Never copy its full-resolution maps
	# for a small panel preview, or re-render it for unchanged coverage edits.
	var material := StandardMaterial3D.new()
	for name in Source.CHANNELS:
		if source.has_image(name):
			var pixels: Image = source.sample_region(name, Vector2i(256, 256), Rect2i(0, 0, 256, 256), draft.scale, draft.offset, draft.repeat)
			material.set(str(name) + "_texture", ImageTexture.create_from_image(pixels))
			if name in [&"roughness", &"metallic"]: material.set(name, 1.0)
		elif name == &"albedo": material.albedo_color = source.get_value(name)
		elif name in [&"roughness", &"metallic"]: material.set(name, source.get_value(name))
		elif name == &"ao" and source.get_value(name) != 1.0:
			material.ao_texture = ImageTexture.create_from_image(source.sample_region(name, Vector2i.ONE, Rect2i(0, 0, 1, 1), Vector2.ONE, Vector2.ZERO, false))
	material.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	material.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	material.normal_enabled = material.normal_texture != null
	material.ao_enabled = material.ao_texture != null
	Source.HeightMap.configure(material, material.heightmap_texture)
	material.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	selected_preview.show_material(material)
	_sphere_key = key

func _update_menu() -> void:
	if not menu: return
	var popup := menu.get_popup()
	popup.set_item_disabled(popup.get_item_index(1), chosen.is_empty())
	popup.set_item_disabled(popup.get_item_index(3), not _editable or chosen.is_empty())
	for i in range(3): popup.set_item_checked(popup.get_item_index(10 + i), grid.mode == i)

func _menu_action(id: int) -> void:
	match id:
		0: rescan()
		1:
			save_name.text = str(chosen.get("name", "Material")) + " copy"
			save_notice.text = "Save an independent library material in " + folder
			save_dialog.popup_centered(Vector2i(420, 150))
		2: export_requested.emit()
		3:
			if _editable: replace_requested.emit()
		10, 11, 12:
			grid.set_mode(id - 10)
			if _settings: _settings.set_project_metadata("GDDraw", "material_tile_size", grid.mode)
			_update_menu()

func _create_material(choice: Dictionary) -> void:
	var result := Library.save_new(choice, folder)
	if not result.ok:
		editor.notice.text = result.message
		return
	editor.hide()
	_saved_material = result.material
	_select_saved(choice, result.path)

func _save_copy() -> void:
	var copy := chosen.duplicate()
	copy["name"] = save_name.text.strip_edges()
	var result := Library.save_new(copy, folder)
	if not result.ok:
		save_notice.text = result.message
		return
	save_dialog.hide()
	_saved_material = result.material
	_select_saved(copy, result.path)

func _select_saved(choice: Dictionary, path: String) -> void:
	chosen = choice.duplicate()
	chosen["path"] = path
	_editing_layer = false
	rescan()
	_restore_placement()
	_update_labels()
	filesystem_refresh_requested.emit()
	material_chosen.emit()

func owns_input_focus() -> bool:
	var focus := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	return (focus != null and (focus == self or is_ancestor_of(focus))) or editor.visible or save_dialog.visible
