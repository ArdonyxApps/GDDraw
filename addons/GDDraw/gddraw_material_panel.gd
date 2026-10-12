@tool
extends VBoxContainer
signal material_chosen
signal material_requested
signal loading_changed
signal replace_requested
signal placement_requested
signal export_requested
signal filesystem_refresh_requested
signal material_asset_updated(path: String, previous: Material, material: Material)
signal reveal_requested(path: String)
signal prepare_edges_requested
signal responsive_preview_changed
signal painting_quality_changed

var performance_preview := false
signal material_details_resolved(ticket)
var responsive_preview := true
const Library := preload("res://addons/GDDraw/gddraw_material_library.gd")
const Source := preload("res://addons/GDDraw/gddraw_material_source.gd")
const Grid := preload("res://addons/GDDraw/gddraw_material_grid.gd")
const Editor := preload("res://addons/GDDraw/gddraw_material_editor.gd")
const Sphere := preload("res://addons/GDDraw/gddraw_material_sphere.gd")
const Selection := preload("res://addons/GDDraw/gddraw_material_selection.gd")
var selection := Selection.new()
var selection_loading := false:
	set(value):
		if selection_loading == value: return
		selection_loading = value
		if grid: grid.mouse_default_cursor_shape = Control.CURSOR_BUSY if value else Control.CURSOR_ARROW
		loading_changed.emit()
var library := Library.new()
var chosen: Dictionary = {}
var _paint_preparation_message := ""
var folder := Library.DEFAULT_FOLDER
var _settings: Object
var _editing_layer := false
var _editable := false
var _preview_key := ""
var _sphere_key := ""
var selected_preview: Sphere
var displacement_controls: VBoxContainer
var displacement_previews := true
var displacement_button: Button
var _preview_timer: Timer
var grid: Grid
var scroll: ScrollContainer
var menu: MenuButton
var settings_button: Button
var new_button: Button
var search: LineEdit
var description: Label
var status_footer: Control
var details: PanelContainer
var _details_content: VBoxContainer
var _settings_surface: PanelContainer
var placement_button: Button
var cancel_button: Button
var scale_x: SpinBox
var scale_link: Button
var offset_link: Button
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
var _save_task: Editor.Task
var _save_copy_waiting := false
var _saved_material: Material
const Asset := preload("res://addons/GDDraw/gddraw_material_asset.gd")
var material_name: LineEdit
var rename_button: Button
var edit_button: Button
var zoom: HBoxContainer
var context_menu: PopupMenu
var _context_entry := {}
var delete_dialog: ConfirmationDialog
var _delete_path := ""
var _display_names := {}

func _init() -> void:
	name = "Materials"
	add_child(selection)
	selection.loading.connect(_selection_loading)
	selection.resolved.connect(_selection_resolved)
	selection.failed.connect(_selection_failed)
	selection.details_resolved.connect(_details_resolved)
	selection.details_failed.connect(_details_failed)
	add_theme_constant_override("separation", 6)
	var toolbar := HBoxContainer.new()
	add_child(toolbar)
	new_button = Button.new()
	new_button.text = "+"
	new_button.custom_minimum_size = Vector2(28, 28)
	new_button.tooltip_text = "New Material"
	new_button.pressed.connect(func(): editor.open_new())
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
	popup.add_check_item("Displacement previews", 4)
	popup.add_check_item("Responsive painting preview", 6)
	popup.set_item_tooltip(popup.get_item_index(6), "For large surfaces, show albedo while painting and refine material detail after release. Final texture resolution is unchanged.")
	popup.add_item("Prepare selected mesh edges…", 5)
	popup.add_separator("Painting Preview")
	popup.add_radio_check_item("Performance — Albedo", 7)
	popup.add_radio_check_item("Quality — All Channels", 8)
	popup.set_item_tooltip(popup.get_item_index(7), "Paint with albedo and basic lighting. Detail previews stay unloaded; saving still builds every channel at full resolution.")
	popup.set_item_tooltip(popup.get_item_index(8), "Preview all material channels. Uses more memory; details rebuild in the background when switching from Performance.")
	popup.set_item_checked(popup.get_item_index(4), true)
	popup.add_separator("View")
	for i in range(3): popup.add_radio_check_item(["Small Tiles", "Medium Tiles", "Large Tiles"][i], 10 + i)
	popup.add_separator("Preview Object")
	for i in Sphere.SHAPE_NAMES.size(): popup.add_radio_check_item(Sphere.SHAPE_NAMES[i], 20 + i)
	popup.add_separator("Preview Lighting")
	popup.add_check_item("Top Light", 30)
	popup.add_check_item("Bottom Light", 31)
	popup.id_pressed.connect(_menu_action)
	popup.about_to_popup.connect(_update_menu)
	toolbar.add_child(menu)
	description = Label.new()
	description.clip_text = true
	description.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	description.hide()
	scroll = ScrollContainer.new()
	scroll.custom_minimum_size.y = 100
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
	add_child(scroll)
	grid = Grid.new()
	grid.scroll = scroll
	grid.selected.connect(_choose)
	grid.context_requested.connect(_context_requested)
	var grid_margin := MarginContainer.new()
	grid_margin.size_flags_horizontal = SIZE_EXPAND_FILL
	grid_margin.add_theme_constant_override("margin_left", 8)
	grid_margin.add_theme_constant_override("margin_right", 8)
	scroll.add_child(grid_margin)
	grid_margin.add_child(grid)
	scroll.get_v_scroll_bar().value_changed.connect(func(_value): grid._refresh())
	scroll.resized.connect(grid._refresh)
	details = PanelContainer.new()
	details.size_flags_vertical = SIZE_EXPAND_FILL
	details.hide()
	add_child(details)
	_details_content = VBoxContainer.new()
	_details_content.add_theme_constant_override("separation", 6)
	details.add_child(_details_content)
	var name_row := HBoxContainer.new()
	material_name = LineEdit.new()
	material_name.placeholder_text = "Material name"
	material_name.size_flags_horizontal = SIZE_EXPAND_FILL
	material_name.text_submitted.connect(func(_value): _rename_material())
	name_row.add_child(material_name)
	rename_button = Button.new()
	rename_button.text = "Rename"
	rename_button.pressed.connect(_rename_material)
	name_row.add_child(rename_button)
	material_name.text_changed.connect(func(value): rename_button.disabled = not material_name.editable or value.strip_edges().is_empty() or value == chosen.get("name", ""))
	var preview_area := VBoxContainer.new()
	preview_area.name = "PreviewArea"
	_details_content.add_child(preview_area)
	selected_preview = Sphere.new()
	selected_preview.add_preview_controls()
	selected_preview.preview_options_changed.connect(func(shape, lights): _set_preview_options(shape, lights, true))
	selected_preview.custom_minimum_size = Vector2(0, 144)
	selected_preview.size_flags_vertical = SIZE_SHRINK_CENTER
	selected_preview.viewport.size = Vector2i(256, 256)
	preview_area.add_child(selected_preview)
	channel_preview = TextureRect.new()
	channel_preview.custom_minimum_size = Vector2(0, 144)
	channel_preview.size_flags_vertical = SIZE_SHRINK_CENTER
	channel_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	channel_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	channel_preview.hide()
	preview_area.add_child(channel_preview)
	var zoom_margin := MarginContainer.new()
	zoom_margin.add_theme_constant_override("margin_right", 8)
	zoom_margin.add_theme_constant_override("margin_left", 8)
	zoom_margin.add_theme_constant_override("margin_bottom", 8)
	preview_area.add_child(zoom_margin)
	var zoom_row := HBoxContainer.new()
	zoom_row.alignment = BoxContainer.ALIGNMENT_END
	zoom_margin.add_child(zoom_row)
	zoom = preload("res://addons/GDDraw/gddraw_material_zoom.gd").new()
	zoom.changed.connect(_set_preview_zoom)
	zoom_row.add_child(zoom)
	displacement_button = zoom.add_icon_button(preload("res://addons/GDDraw/icons/mountain/mountain_0.svg"), "Displacement previews")
	displacement_button.toggle_mode = true
	displacement_button.toggled.connect(func(enabled): _set_displacement_previews(enabled, true))
	zoom.move_child(displacement_button, 0)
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
	fields.add_child(name_row)
	var preview_row := HBoxContainer.new()
	fields.add_child(preview_row)
	var preview_label := Label.new()
	preview_label.text = "Preview:"
	preview_row.add_child(preview_label)
	preview_mode = OptionButton.new()
	preview_mode.fit_to_longest_item = false
	preview_mode.size_flags_horizontal = SIZE_EXPAND_FILL
	preview_mode.add_item("Material")
	for channel_name in Source.CHANNELS:
		preview_mode.add_item(Source.channel_label(channel_name))
		preview_mode.set_item_metadata(preview_mode.item_count - 1, channel_name)
	preview_mode.item_selected.connect(func(_index): _update_preview())
	preview_row.add_child(preview_mode)
	displacement_controls = preload("res://addons/GDDraw/gddraw_displacement_controls.gd").new()
	displacement_controls.bind_preview(selected_preview)
	displacement_controls.toggle.hide()
	displacement_controls.toggle.button_pressed = displacement_previews
	displacement_controls.hide()
	fields.add_child(displacement_controls)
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
	edit_button = Button.new()
	edit_button.text = "Edit Material…"
	edit_button.pressed.connect(func(): _edit_material(chosen))
	fields.add_child(edit_button)
	# Reserve the same bottom row even when there is no status text. Long names
	# and errors truncate here rather than changing the grid's available space.
	status_footer = Control.new()
	status_footer.name = "MaterialStatus"
	status_footer.custom_minimum_size.y = 24
	add_child(status_footer)
	status_footer.add_child(description)
	description.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	description.mouse_filter = Control.MOUSE_FILTER_PASS
	style_details(Color(0.30, 0.30, 0.30), Color("#292929"))
	_preview_timer = Timer.new()
	_preview_timer.one_shot = true
	_preview_timer.wait_time = 0.12
	_preview_timer.timeout.connect(_update_preview)
	add_child(_preview_timer)
	editor = Editor.new()
	editor.preview.preview_options_changed.connect(func(shape, lights): _set_preview_options(shape, lights, true))
	editor.set_preview_background(details.get_theme_stylebox("panel").bg_color)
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
	_save_task = Editor.Task.new()
	save_dialog.add_child(_save_task)
	save_dialog.visibility_changed.connect(func():
		if not save_dialog.visible: _save_task.cancel())
	context_menu = PopupMenu.new()
	add_child(context_menu)
	context_menu.id_pressed.connect(_context_action)
	delete_dialog = ConfirmationDialog.new()
	delete_dialog.title = "Delete Material"
	delete_dialog.ok_button_text = "Move to Trash"
	delete_dialog.confirmed.connect(_delete_material)
	add_child(delete_dialog)

func _placement_pair(title: String, initial: float, parent: Control) -> Array[SpinBox]:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	parent.add_child(row)
	var label := Label.new()
	label.text = title
	label.custom_minimum_size.x = 44
	row.add_child(label)
	var result: Array[SpinBox] = []
	var link := preload("res://addons/GDDraw/gddraw_axis_link.gd").new()
	for axis in ["X", "Y"]:
		preload("res://addons/GDDraw/gddraw_axis_link.gd").add_axis_label(row, axis, link if axis == "Y" else null)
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
		row.add_child(spin)
		result.append(spin)
	link.bind_axes(result[0], result[1], title == "Scale")
	for field in result: field.value_changed.connect(func(_value): _draft_changed())
	if title == "Scale": scale_link = link
	else: offset_link = link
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
	if editor: editor.set_preview_background(background)

func configure(settings: Object, previewer: Object = null, filesystem: Object = null) -> void:
	_settings = settings
	responsive_preview = bool(settings.get_project_metadata("GDDraw", "material_responsive_preview", true)) if settings else true
	performance_preview = bool(settings.get_project_metadata("GDDraw", "material_performance_preview", false)) if settings else false
	_display_names = settings.get_project_metadata("GDDraw", "material_display_names", {}) if settings else {}
	_set_displacement_previews(bool(settings.get_project_metadata("GDDraw", "material_displacement_previews", true)) if settings else true)
	folder = str(settings.get_project_metadata("GDDraw", "material_directory", Library.DEFAULT_FOLDER)) if settings else Library.DEFAULT_FOLDER
	if not previewer is EditorResourcePreview and previewer: grid.previewer = previewer
	if previewer and previewer.has_signal("preview_invalidated") and not previewer.is_connected("preview_invalidated", _preview_invalidated):
		previewer.connect("preview_invalidated", _preview_invalidated)
	if filesystem:
		for event in ["resources_reimported", "resources_reload"]:
			if filesystem.has_signal(event) and not filesystem.is_connected(event, _material_files_changed):
				filesystem.connect(event, _material_files_changed)
	grid.set_mode(int(settings.get_project_metadata("GDDraw", "material_tile_size", 1)) if settings else 1)
	_set_preview_options(int(settings.get_project_metadata("GDDraw", "material_preview_shape", 0)) if settings else 0, int(settings.get_project_metadata("GDDraw", "material_preview_lights", 1)) if settings else 1)
	rescan()

func _preview_invalidated(path: String) -> void:
	grid.invalidate_preview(path)
	selection.invalidate(PackedStringArray([path]))

func _material_files_changed(paths: PackedStringArray) -> void:
	selection.invalidate(paths)
	# A changed texture can affect multiple material thumbnails.
	for index in grid.preview_indices():
		var entry: Dictionary = library.entries[index]
		if entry.has("path") and Selection._intersects(Selection._dependencies(entry.path), paths):
			grid.invalidate_preview(entry.path)

func rescan(reload_choice := true) -> void:
	var path: String = selection.requested.get("entry", {}).get("path", chosen.get("path", ""))
	selection.cancel()
	selection.clear_cache()
	selection_loading = false
	library.scan(folder)
	for entry in library.entries:
		if _display_names.has(entry.get("path", "")): entry.name = _display_names[entry.path]
	grid.set_entries(library.entries)
	description.tooltip_text = "\n".join(library.issues)
	if chosen.is_empty() and path.is_empty() and not library.entries.is_empty(): _choose(0, false)
	else:
		var found := false
		for i in range(library.entries.size()):
			if not path.is_empty() and library.entries[i].get("path", "") == path:
				found = true
				if reload_choice: _choose(i, false)
				else: grid.selected_index = i
				break
		if not found and chosen.is_empty() and not library.entries.is_empty(): _choose(0, false)
	_update_menu()

func _choose(index: int, request_mode := true) -> void:
	if index < 0 or index >= library.entries.size(): return
	# Switch tools at click time, not asynchronously after the user may have
	# returned to Color. This also finishes any active stroke before clearing choice.
	if request_mode: material_requested.emit()
	selection.request(library.entries[index], index)

func _selection_loading(index: int) -> void:
	selection_loading = true
	chosen = {}
	_editing_layer = false
	grid.selected_index = index
	grid.queue_redraw()
	selected_preview.show_material(null)
	channel_preview.texture = null
	_sphere_key = ""
	_preview_key = ""
	_update_labels()
	_draft_changed()
	description.text = "Loading %s…" % str(library.entries[index].name)
	description.tooltip_text = description.text
	description.show()

func _selection_failed(message: String, _index: int) -> void:
	selection_loading = false
	description.text = message
	description.tooltip_text = message
	description.show()

func _selection_resolved(choice: Dictionary, index: int) -> void:
	selection_loading = false
	chosen = choice
	zoom.set_zoom(1)
	_remember_name(choice.get("path", ""), choice.get("name", ""))
	_editing_layer = false
	grid.selected_index = index
	grid.queue_redraw()
	_restore_placement()
	_update_labels()
	material_chosen.emit()

func placement() -> Dictionary:
	return {"scale": chosen.get("scale", Vector2.ONE), "offset": chosen.get("offset", Vector2.ZERO), "repeat": chosen.get("repeat", true)}

func _details_resolved(ticket, choice: Dictionary) -> void:
	# Refresh artwork first, before selection observers request another warmup.
	material_details_resolved.emit(ticket)
	if chosen.get("source") == ticket:
		chosen.source = choice.source
		chosen["displacement"] = choice.source.get_displacement()
		edit_button.disabled = false
		_update_preview()
	loading_changed.emit()

func _details_failed(ticket, message: String) -> void:
	if chosen.get("source") == ticket:
		chosen = {}
		_update_labels()
		selection_loading = false
	# An older material failing must not unlock a newer foreground selection.
	_status(message + " Choose or reimport the material again to retry.")
	loading_changed.emit()

func draft_placement() -> Dictionary:
	return {"scale": Vector2(scale_x.value, scale_y.value), "offset": Vector2(offset_x.value, offset_y.value), "repeat": repeat_button.button_pressed}

func _load_placement(scale: Vector2, offset: Vector2, repeat_texture: bool) -> void:
	scale_x.set_value_no_signal(scale.x)
	scale_y.set_value_no_signal(scale.y)
	offset_x.set_value_no_signal(offset.x)
	offset_y.set_value_no_signal(offset.y)
	scale_link.rebase()
	offset_link.rebase()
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
	if chosen.is_empty() or (_editing_layer and not _editable): return
	var draft := draft_placement()
	chosen.merge(draft, true)
	if _editing_layer: placement_requested.emit()
	else:
		material_requested.emit()
		material_chosen.emit()
	_draft_changed()
	_update_preview()

func select_layer(node, editable: bool, restore_source := true) -> void:
	var is_material: bool = node != null and node.is_material_layer()
	_editable = is_material and editable
	if not is_material: _editing_layer = false
	if is_material and restore_source:
		selection.cancel()
		selection_loading = false
		var payload = node.material_payload
		chosen = {"name": node.name, "source": payload._source, "scale": payload.uv_scale, "offset": payload.uv_offset, "repeat": payload.repeat_texture}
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
	if not selection_loading:
		if _paint_preparation_message.is_empty(): description.hide()
		else:
			description.text = _paint_preparation_message
			description.tooltip_text = description.text
			description.show()
	material_name.text = str(chosen.get("name", ""))
	material_name.editable = not _editing_layer and Asset.writable(chosen.get("path", ""))
	material_name.tooltip_text = "Material display name; file paths stay unchanged." if material_name.editable else "Save a library copy to rename this material. Layer names can be edited in Layers."
	rename_button.disabled = true
	edit_button.disabled = chosen.is_empty() or chosen.source.is_loading() or not chosen.source.loading_error().is_empty()
	edit_button.text = "Edit Material…" if not _editing_layer and Asset.writable(chosen.get("path", "")) else "Edit a Copy…"
	settings_button.tooltip_text = ("Layer: " if _editing_layer else "Material: ") + str(chosen.get("name", "No material"))
	if _editing_layer and not _editable: settings_button.tooltip_text += " (locked)"
	selected_preview.tooltip_text = settings_button.tooltip_text
	channel_preview.tooltip_text = settings_button.tooltip_text
	_update_menu()
	_update_preview()

func set_paint_preparation_message(message: String) -> void:
	if message.is_empty() and selection.details_busy(): message = "Ready to paint · loading material detail…"
	var previous := _paint_preparation_message
	_paint_preparation_message = message
	if selection_loading: return
	if not message.is_empty():
		description.text = message
		description.tooltip_text = message
		description.show()
	elif description.text == previous:
		description.hide()

func _update_preview() -> void:
	if not preview_mode: return
	_sync_displacement_button()
	var show_sphere := preview_mode.selected == 0
	displacement_controls.hide()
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
	var displacement: Dictionary = source.get_displacement()
	if not displacement.is_empty():
		displacement_controls.amount.set_value_no_signal(displacement.amount)
		displacement_controls.midlevel.set_value_no_signal(displacement.midlevel)
		displacement_controls._changed()
	selected_preview.show_material(material)
	_sphere_key = key

func _update_menu() -> void:
	if not menu: return
	_sync_displacement_button()
	var popup := menu.get_popup()
	popup.set_item_checked(popup.get_item_index(4), displacement_previews)
	popup.set_item_checked(popup.get_item_index(6), responsive_preview)
	popup.set_item_disabled(popup.get_item_index(6), performance_preview)
	popup.set_item_checked(popup.get_item_index(7), performance_preview)
	popup.set_item_checked(popup.get_item_index(8), not performance_preview)
	popup.set_item_disabled(popup.get_item_index(1), chosen.is_empty())
	popup.set_item_disabled(popup.get_item_index(3), not _editable or chosen.is_empty())
	for i in range(3): popup.set_item_checked(popup.get_item_index(10 + i), grid.mode == i)
	for i in Sphere.SHAPE_NAMES.size(): popup.set_item_checked(popup.get_item_index(20 + i), grid.preview_shape == i)
	for i in 2: popup.set_item_checked(popup.get_item_index(30 + i), (grid.preview_lights & (1 << i)) != 0)

func _set_preview_options(shape: int, lights: int, persist := false) -> void:
	grid.set_preview_options(shape, lights)
	selected_preview.set_preview_options(grid.preview_shape, grid.preview_lights)
	if editor: editor.preview.set_preview_options(grid.preview_shape, grid.preview_lights)
	_update_menu()
	if persist and _settings:
		_settings.set_project_metadata("GDDraw", "material_preview_shape", grid.preview_shape)
		_settings.set_project_metadata("GDDraw", "material_preview_lights", grid.preview_lights)

func _sync_displacement_button() -> void:
	if not displacement_button or not preview_mode: return
	var source = chosen.get("source")
	displacement_button.disabled = selection_loading or preview_mode.selected != 0 or not source or not source.has_image(&"heightmap")
	displacement_button.set_pressed_no_signal(displacement_previews)
	displacement_button.icon = preload("res://addons/GDDraw/icons/mountain/mountain_1.svg") if displacement_previews else preload("res://addons/GDDraw/icons/mountain/mountain_0.svg")
	var hint := "Toggle displacement for material previews and thumbnails. Preview only; does not change saved materials or the 3D viewport."
	if preview_mode.selected != 0: hint = "Select Material to toggle displacement previews. " + hint
	elif not source or not source.has_image(&"heightmap"): hint = "A selected material with a height map is required. " + hint
	displacement_button.tooltip_text = hint

func _set_displacement_previews(enabled: bool, save_preference := false) -> void:
	displacement_previews = enabled
	grid.set_displacement_enabled(enabled)
	displacement_controls.toggle.set_pressed_no_signal(enabled)
	displacement_controls._changed()
	_update_menu()
	if save_preference and _settings:
		_settings.set_project_metadata("GDDraw", "material_displacement_previews", enabled)

func _menu_action(id: int) -> void:
	if id >= 20 and id <= 23:
		_set_preview_options(id - 20, grid.preview_lights, true)
		return
	if id in [30, 31]:
		_set_preview_options(grid.preview_shape, grid.preview_lights ^ (1 << (id - 30)), true)
		return
	match id:
		7, 8: set_performance_preview(id == 7)
		6:
			responsive_preview = not responsive_preview
			if _settings: _settings.set_project_metadata("GDDraw", "material_responsive_preview", responsive_preview)
			responsive_preview_changed.emit()
			_update_menu()
		5: prepare_edges_requested.emit()
		4: _set_displacement_previews(not displacement_previews, true)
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

func set_performance_preview(enabled: bool) -> void:
	if performance_preview == enabled: return
	performance_preview = enabled
	if _settings: _settings.set_project_metadata("GDDraw", "material_performance_preview", enabled)
	painting_quality_changed.emit()
	_update_menu()

func _create_material(choice: Dictionary) -> void:
	var target_folder := folder
	var update_path: String = choice.get("edit_path", "")
	editor.task.run(func(job): return Library.prepare_save(choice, target_folder, job) if update_path.is_empty() else Asset.prepare_update(choice, update_path, choice.expected_hash, job), func(pending):
		var result: Dictionary = pending
		if pending.ok: result = Library.finish_save(pending) if update_path.is_empty() else Asset.finish_update(pending)
		if not result.ok:
			editor.show_message(result.message)
			return
		editor.hide()
		if not update_path.is_empty(): material_asset_updated.emit(result.path, result.get("previous"), result.material)
		_saved_material = result.material
		_select_saved(choice, result.path)
	, "Saving Material")

func _save_copy() -> void:
	if _save_task.busy() or _save_copy_waiting or chosen.is_empty(): return
	var copy := chosen.duplicate()
	copy["name"] = save_name.text.strip_edges()
	var target_folder := folder
	if copy.source.is_loading():
		_save_copy_waiting = true
		save_notice.text = "Finishing material detail before saving…"
		while is_inside_tree() and save_dialog.visible and copy.source.is_loading(): await get_tree().process_frame
		_save_copy_waiting = false
		if not is_inside_tree() or not save_dialog.visible: return
	if not copy.source.loading_error().is_empty():
		save_notice.text = copy.source.loading_error()
		return
	if copy.source != copy.source.resolved_source(): copy["displacement"] = copy.source.get_displacement()
	copy.source = copy.source.resolved_source()
	_save_task.run(func(job): return Library.prepare_save(copy, target_folder, job), func(pending):
		var result: Dictionary = Library.finish_save(pending) if pending.ok else pending
		if not result.ok:
			save_notice.text = result.message
			return
		save_dialog.hide()
		_saved_material = result.material
		_select_saved(copy, result.path)
	, "Saving Material")

func _select_saved(choice: Dictionary, path: String) -> void:
	material_requested.emit()
	selection.cancel()
	selection_loading = false
	chosen = choice.duplicate()
	chosen["path"] = path
	_remember_name(path, str(choice.get("name", "Material")))
	_editing_layer = false
	rescan(false)
	_restore_placement()
	_update_labels()
	filesystem_refresh_requested.emit()
	material_chosen.emit()

func owns_input_focus() -> bool:
	var focus := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	return (focus != null and (focus == self or is_ancestor_of(focus))) or editor.visible or save_dialog.visible or context_menu.visible or delete_dialog.visible

func _remember_name(path: String, title: String) -> void:
	if path.is_empty() or title.is_empty(): return
	_display_names[path] = title
	if _settings: _settings.set_project_metadata("GDDraw", "material_display_names", _display_names)
	for entry in library.entries:
		if entry.get("path", "") == path: entry.name = title
	grid._filter_entries()
	grid._layout()

func _rename_material() -> void:
	if not material_name.editable: return
	var result := Asset.rename_material(chosen.get("path", ""), material_name.text)
	if not result.ok:
		_status(result.message)
		return
	chosen.name = material_name.text.strip_edges()
	_remember_name(result.path, chosen.name)
	selection.clear_cache()
	_update_labels()
	filesystem_refresh_requested.emit()
	material_asset_updated.emit(result.path, result.get("previous"), result.material)
	material_chosen.emit()

func _status(message: String) -> void:
	description.text = message
	description.tooltip_text = message
	description.show()

func _edit_material(choice: Dictionary) -> void:
	if choice.is_empty(): return
	if choice.get("source") and choice.source.is_loading():
		_status("Wait for material detail to finish loading before editing.")
		return
	editor.open_material(choice, not _editing_layer and Asset.writable(choice.get("path", "")))

func _context_requested(index: int, position: Vector2) -> void:
	if index < 0 or index >= library.entries.size(): return
	# Context actions target the clicked resource without changing paint selection.
	_context_entry = library.entries[index].duplicate()
	var path: String = _context_entry.get("path", "")
	var writable := Asset.writable(path)
	context_menu.clear()
	context_menu.add_item("Edit Material…" if writable else "Edit a Copy…", 0)
	context_menu.add_item("Save Copy…", 1)
	context_menu.add_item("Re-import…", 2)
	context_menu.set_item_disabled(2, not writable)
	context_menu.add_item("Show in FileSystem", 3)
	context_menu.set_item_disabled(3, path.is_empty())
	context_menu.add_separator()
	context_menu.add_item("Delete…", 4)
	context_menu.set_item_disabled(5, not writable)
	context_menu.position = Vector2i(position)
	context_menu.popup()

func _context_action(action: int) -> void:
	var path: String = _context_entry.get("path", "")
	match action:
		0: editor.open_material(_context_entry, Asset.writable(path))
		1:
			editor.open_material(_context_entry, false)
		2:
			editor.open_material(_context_entry, Asset.writable(path))
			if editor.edit_path.is_empty(): return
			var sources: PackedStringArray = editor.import_sources
			if not sources.is_empty() and Array(sources).all(func(value): return FileAccess.file_exists(value)):
				editor._import_files(sources)
			else:
				editor.show_message("Choose the original texture files, ZIP, or material to re-import. Review the result before Save Changes.", false)
				editor.import_picker.popup_centered_ratio(0.75)
		3: reveal_requested.emit(path)
		4:
			_delete_path = path
			delete_dialog.dialog_text = "Move this material to the system trash?\n\n" + path + "\n\nTexture files will be kept. Scenes referencing this material will need a replacement."
			delete_dialog.popup_centered(Vector2i(480, 220))

func _delete_material() -> void:
	if not Asset.writable(_delete_path): return
	var path := _delete_path
	_delete_path = ""
	if OS.move_to_trash(ProjectSettings.globalize_path(path)) != OK:
		_status("Could not move the material to the system trash.")
		return
	_display_names.erase(path)
	if _settings: _settings.set_project_metadata("GDDraw", "material_display_names", _display_names)
	if chosen.get("path", "") == path: chosen = {}
	selection.cancel()
	rescan()
	filesystem_refresh_requested.emit()

func _set_preview_zoom(value: float) -> void:
	selected_preview.set_zoom(value)
	if not channel_preview.material:
		var shader := Shader.new()
		shader.code = """shader_type canvas_item;
uniform float zoom = 1.0;
void fragment() {
	vec2 uv = (UV - vec2(0.5)) / zoom + vec2(0.5);
	if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
		COLOR = vec4(0.0);
	} else { COLOR = texture(TEXTURE, uv); }
}
"""
		channel_preview.material = ShaderMaterial.new()
		channel_preview.material.shader = shader
	channel_preview.material.set_shader_parameter("zoom", value)
