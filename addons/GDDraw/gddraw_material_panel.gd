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
signal subdivide_requested
signal object_status_changed
signal displacement_toggle_requested
signal surface_displacement_apply_requested(enabled: bool)
signal responsive_preview_changed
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
		if status_progress and not value: set_activity_progress(false)
		loading_changed.emit()
const References := preload("res://addons/GDDraw/gddraw_library_references.gd")
var references := References.new()
var locate_picker: FileDialog
var _locate_entry := {}
var _refresh_pending := false
var _force_reference_scan := false
var library := Library.new()
var chosen: Dictionary = {}
var _material_paths := {} # Source fingerprints locate the tile for painted layers.
var _paint_preparation_message := ""
var folder := Library.DEFAULT_FOLDER
var _settings: Object
var _filesystem: Object
var _editing_layer := false
var _editable := false
var _preview_key := ""
var _sphere_key := ""
var selected_preview: Sphere
var displacement_controls: VBoxContainer
var displacement_previews := true
var _preview_timer: Timer
var grid: Grid
var scroll: ScrollContainer
var menu: MenuButton
var settings_button: Button
var new_button: Button
var search: LineEdit
var description: Label
var status_footer: Control
var status_progress: ProgressBar
var status_info: Button
var status_notice: AcceptDialog
var displacement_action: Button
var _status_background: Panel
var _status_idle: Label
var status_prepare: Button
var status_subdivide: Button
var status_notes: Label
var model_actions: VBoxContainer
var _model_tools_available := false
var _model_tools_reason := "Open an object in GDDraw's 3D editor to use these tools."
var preparation_state := ""
var _preparation_details := ""
var _preparation_available := false
var _displacement_notice := ""
var _status_failure := ""
var _status_color := Color("#929292")
var details: PanelContainer
var _details_content: VBoxContainer
var _preview_surface: PanelContainer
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
var albedo_tint: ColorPickerButton
var reset_tint: Button
var quick_parallax: CheckBox
var surface_displacement: CheckBox
var reset_adjustments: Button
var adjustment_summary: Label
var _surface_displacement_disabled := false
var _surface_displacement_available := false
var _surface_displacement_key := ""
var preview_mode: OptionButton
const PreviewView := preload("res://addons/GDDraw/gddraw_material_preview_view.gd")
var preview_view: PreviewView
var channel_preview: PreviewView.ChannelView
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
	popup.add_check_item("Responsive painting preview", 6)
	popup.set_item_tooltip(popup.get_item_index(6), "For large surfaces, show albedo while painting and refine material detail after release. Final texture resolution is unchanged.")
	popup.add_item("Prepare current object…", 5)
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
	locate_picker = FileDialog.new()
	locate_picker.access = FileDialog.ACCESS_RESOURCES
	locate_picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	locate_picker.filters = PackedStringArray(["*.tres,*.res ; Godot materials"])
	locate_picker.title = "Locate Material"
	locate_picker.file_selected.connect(_relink_material)
	add_child(locate_picker)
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
	grid.set_drag_forwarding(Callable(), _can_drop_data, _drop_data)
	scroll.set_drag_forwarding(Callable(), _can_drop_data, _drop_data)
	grid.selected.connect(_choose)
	grid.context_requested.connect(_context_requested)
	grid.adjustments_requested.connect(_open_quick_adjustments)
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
	var name_margin := MarginContainer.new()
	name_margin.add_theme_constant_override("margin_left", 8)
	name_margin.add_theme_constant_override("margin_right", 8)
	_details_content.add_child(name_margin)
	var name_row := HBoxContainer.new()
	name_margin.add_child(name_row)
	var name_label := Label.new()
	name_label.text = "Material name"
	name_row.add_child(name_label)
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
	preview_view = PreviewView.new()
	var preview_area := preview_view
	preview_area.name = "PreviewArea"
	_preview_surface = PanelContainer.new()
	_details_content.add_child(_preview_surface)
	_preview_surface.add_child(preview_area)
	selected_preview = preview_view.sphere
	selected_preview.preview_options_changed.connect(func(shape, lights): _set_preview_options(shape, lights, true))
	selected_preview.viewport.size = Vector2i(256, 256)
	channel_preview = preview_view.channel_view
	zoom = preview_view.zoom
	preview_mode = preview_view.dropdown
	preview_view.mode_changed.connect(_update_preview)
	details.visibility_changed.connect(func():
		if not details.is_visible_in_tree():
			selected_preview.show_material(null)
			preview_view.clear_image()
			_preview_key = ""
			_sphere_key = ""
		elif not chosen.is_empty(): _update_preview())
	_settings_surface = PanelContainer.new()
	_settings_surface.name = "Settings"
	_settings_surface.size_flags_vertical = SIZE_EXPAND_FILL
	_details_content.add_child(_settings_surface)
	var fields := VBoxContainer.new()
	_settings_surface.add_child(fields)
	displacement_controls = preload("res://addons/GDDraw/gddraw_displacement_controls.gd").new()
	displacement_controls.bind_preview(selected_preview)
	displacement_controls.toggle.hide()
	displacement_controls.toggle.button_pressed = displacement_previews
	displacement_controls.hide()
	fields.add_child(displacement_controls)
	var tint_row := HBoxContainer.new()
	fields.add_child(tint_row)
	var tint_label := Label.new()
	tint_label.text = "Albedo tint"
	tint_label.custom_minimum_size.x = 96
	tint_row.add_child(tint_label)
	albedo_tint = ColorPickerButton.new()
	albedo_tint.edit_alpha = false
	albedo_tint.color = Color.WHITE
	albedo_tint.custom_minimum_size = Vector2(72, 28)
	albedo_tint.tooltip_text = "Tint this brush or selected material layer. White restores the original color. Apply commits the change; library textures stay unchanged."
	albedo_tint.color_changed.connect(func(color: Color):
		albedo_tint.color = Color(clampf(color.r, 0, 1), clampf(color.g, 0, 1), clampf(color.b, 0, 1), 1.0)
		_draft_changed())
	tint_row.add_child(albedo_tint)
	reset_tint = PreviewView.Zoom.make_icon_button(preload("res://addons/GDDraw/icons/refresh-ccw/refresh-ccw_0.svg"), "Reset albedo tint to white")
	reset_tint.pressed.connect(func():
		albedo_tint.color = Color.WHITE
		_draft_changed())
	tint_row.add_child(reset_tint)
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
	var height_row := HBoxContainer.new()
	fields.add_child(height_row)
	quick_parallax = CheckBox.new()
	quick_parallax.text = "Use parallax"
	quick_parallax.toggled.connect(func(_enabled): _draft_changed())
	height_row.add_child(quick_parallax)
	var height_spacer := Control.new()
	height_spacer.size_flags_horizontal = SIZE_EXPAND_FILL
	height_row.add_child(height_spacer)
	reset_adjustments = Button.new()
	reset_adjustments.text = "Reset Material"
	reset_adjustments.tooltip_text = "Restore the saved material's tint, mapping, and parallax in the preview. Apply commits the reset. Surface displacement is controlled separately."
	reset_adjustments.pressed.connect(_reset_to_material)
	height_row.add_child(reset_adjustments)
	surface_displacement = CheckBox.new()
	surface_displacement.text = "Displacement"
	surface_displacement.disabled = true
	surface_displacement.tooltip_text = "This surface has no authored displacement to disable or restore."
	surface_displacement.toggled.connect(func(_enabled): _draft_changed())
	fields.add_child(surface_displacement)
	adjustment_summary = Label.new()
	adjustment_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	adjustment_summary.add_theme_color_override("font_color", Color("#79b9dd"))
	adjustment_summary.hide()
	fields.add_child(adjustment_summary)
	var spacer := Control.new()
	spacer.size_flags_vertical = SIZE_EXPAND_FILL
	fields.add_child(spacer)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	fields.add_child(actions)
	placement_button = Button.new()
	placement_button.text = "Apply"
	placement_button.pressed.connect(_apply_placement)
	cancel_button = Button.new()
	cancel_button.text = "Cancel"
	cancel_button.pressed.connect(_restore_placement)
	edit_button = Button.new()
	edit_button.text = "Edit Material…"
	edit_button.pressed.connect(func(): _edit_material(chosen))
	actions.add_child(edit_button)
	actions.add_child(cancel_button)
	actions.add_child(placement_button)
	for button in [edit_button, cancel_button, placement_button]: button.custom_minimum_size.x = 106
	edit_button.size_flags_horizontal = SIZE_EXPAND | SIZE_SHRINK_BEGIN
	cancel_button.size_flags_horizontal = SIZE_EXPAND | SIZE_SHRINK_CENTER
	placement_button.size_flags_horizontal = SIZE_EXPAND | SIZE_SHRINK_END
	# Reserve the same bottom row even when there is no status text. Long names
	# and errors truncate here rather than changing the grid's available space.
	status_footer = Control.new()
	status_footer.name = "MaterialStatus"
	status_footer.custom_minimum_size.y = 36
	add_child(status_footer)
	_status_background = Panel.new()
	_status_background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status_footer.add_child(_status_background)
	_status_background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var status_row := HBoxContainer.new()
	status_row.add_theme_constant_override("separation", 4)
	status_footer.add_child(status_row)
	status_row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	status_row.offset_left = 4
	status_row.offset_right = -4
	status_row.offset_top = 2
	status_row.offset_bottom = -6
	status_info = Button.new()
	status_info.flat = true
	status_info.custom_minimum_size = Vector2(24, 24)
	status_info.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	status_info.draw.connect(func(): status_info.draw_circle(status_info.size * 0.5, 5.0, _status_color, true, -1.0, true))
	status_row.add_child(status_info)
	var status_text := Control.new()
	status_text.size_flags_horizontal = SIZE_EXPAND_FILL
	status_row.add_child(status_text)
	_status_idle = Label.new()
	_status_idle.clip_text = true
	_status_idle.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	status_text.add_child(_status_idle)
	_status_idle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	status_text.add_child(description)
	description.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	description.visibility_changed.connect(_refresh_status)
	status_prepare = Button.new()
	status_prepare.text = "Prepare…"
	status_prepare.tooltip_text = "Prepare the current GDDraw object's edges, keeping its geometry."
	status_prepare.pressed.connect(func():
		status_notice.hide()
		prepare_edges_requested.emit())
	status_subdivide = Button.new()
	status_subdivide.text = "Subdivide…"
	status_subdivide.tooltip_text = "Choose extra surface divisions for displacement. Review the triangle count before applying."
	status_subdivide.pressed.connect(func():
		status_notice.hide()
		subdivide_requested.emit())
	status_progress = ProgressBar.new()
	status_progress.show_percentage = false
	status_progress.max_value = 1.0
	status_progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status_footer.add_child(status_progress)
	status_progress.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	status_progress.offset_left = 8
	status_progress.offset_right = -8
	status_progress.offset_top = -4
	status_progress.offset_bottom = -1
	status_progress.hide()
	status_notice = AcceptDialog.new()
	status_notice.title = "Model tools and status"
	status_notice.dialog_autowrap = true
	# Measure wrapped text at the intended width before the first popup; the
	# default narrow label can otherwise force the action buttons off-screen.
	status_notice.get_label().hide()
	add_child(status_notice)
	var tools_body := VBoxContainer.new()
	tools_body.add_theme_constant_override("separation", 10)
	tools_body.custom_minimum_size.x = 500
	status_notice.add_child(tools_body)
	model_actions = VBoxContainer.new()
	model_actions.add_theme_constant_override("separation", 6)
	tools_body.add_child(model_actions)
	status_prepare.text = "Prepare edges…"
	model_actions.add_child(status_prepare)
	model_actions.add_child(status_subdivide)
	displacement_action = Button.new()
	displacement_action.disabled = true
	displacement_action.text = "Disable displacement for this surface"
	displacement_action.pressed.connect(func(): status_notice.custom_action.emit(&"toggle_displacement"))
	model_actions.add_child(displacement_action)
	var notes_scroll := ScrollContainer.new()
	notes_scroll.custom_minimum_size = Vector2(500, 200)
	notes_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tools_body.add_child(notes_scroll)
	status_notes = Label.new()
	status_notes.size_flags_horizontal = SIZE_EXPAND_FILL
	status_notes.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notes_scroll.add_child(status_notes)
	status_notice.custom_action.connect(func(action):
		if action == &"toggle_displacement": displacement_toggle_requested.emit())
	status_info.pressed.connect(open_model_tools)
	status_text.gui_input.connect(func(event):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT: open_model_tools())
	status_text.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	description.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_idle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_refresh_status()
	style_details(Color(0.30, 0.30, 0.30), Color("#292929"))
	_preview_timer = Timer.new()
	_preview_timer.one_shot = true
	_preview_timer.wait_time = 0.12
	_preview_timer.timeout.connect(_update_preview)
	add_child(_preview_timer)
	editor = Editor.new()
	# Each authoring session inherits the library view, then owns its preview.
	# Local shape/light changes must not invalidate thumbnails or preferences.
	editor.about_to_popup.connect(func(): editor.preview.set_preview_options(grid.preview_shape, grid.preview_lights))
	editor.set_preview_background(_preview_surface.get_theme_stylebox("panel").bg_color)
	editor.created.connect(_create_material)
	editor.reveal_requested.connect(func(path): reveal_requested.emit(path))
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
	delete_dialog.title = "Remove from Library"
	delete_dialog.ok_button_text = "Remove"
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
	details.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	var panel := StyleBoxFlat.new()
	panel.bg_color = background
	panel.set_content_margin_all(8)
	_preview_surface.add_theme_stylebox_override("panel", panel)
	var controls := StyleBoxFlat.new()
	controls.bg_color = image_background
	controls.set_content_margin_all(6)
	_settings_surface.add_theme_stylebox_override("panel", controls)
	var activity := StyleBoxFlat.new()
	activity.bg_color = background.darkened(0.25)
	activity.set_corner_radius_all(4)
	_status_background.add_theme_stylebox_override("panel", activity)
	var track := StyleBoxFlat.new()
	track.bg_color = background.lightened(0.12)
	track.set_corner_radius_all(3)
	status_progress.add_theme_stylebox_override("background", track)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color("#79b9dd")
	fill.set_corner_radius_all(3)
	status_progress.add_theme_stylebox_override("fill", fill)
	selected_preview.set_background_color(image_background)
	if editor: editor.set_preview_background(background)

func set_displacement_limit(value: float) -> void:
	displacement_controls.set_preferred_maximum(value)
	editor.displacement_controls.set_preferred_maximum(value)

func configure(settings: Object, previewer: Object = null, filesystem: Object = null) -> void:
	_settings = settings
	_filesystem = filesystem
	var limits := preload("res://addons/GDDraw/gddraw_tool_limits.gd").new()
	limits.load_settings(settings)
	set_displacement_limit(limits.value(limits.DISPLACEMENT))
	responsive_preview = bool(settings.get_project_metadata("GDDraw", "material_responsive_preview", true)) if settings else true
	_display_names = settings.get_project_metadata("GDDraw", "material_display_names", {}) if settings else {}
	# Preview the authored material, including displacement. Retired display
	# preferences must not silently hide geometry after their controls are gone.
	_set_displacement_previews(true)
	folder = str(settings.get_project_metadata("GDDraw", "material_directory", Library.DEFAULT_FOLDER)) if settings else Library.DEFAULT_FOLDER
	if not previewer is EditorResourcePreview and previewer: grid.previewer = previewer
	if previewer and previewer.has_signal("preview_invalidated") and not previewer.is_connected("preview_invalidated", _preview_invalidated):
		previewer.connect("preview_invalidated", _preview_invalidated)
	if filesystem:
		if filesystem.has_signal("filesystem_changed") and not filesystem.is_connected("filesystem_changed", _filesystem_changed):
			filesystem.connect("filesystem_changed", _filesystem_changed)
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
	if reload_choice:
		selection.cancel()
		selection.clear_cache()
		selection_loading = false
	references.refresh_paths()
	library.scan(folder, Library.Paths.get_search_folders(_settings, "materials"))
	for i in range(library.entries.size() - 1, -1, -1):
		var entry: Dictionary = library.entries[i]
		if not entry.has("path"): continue
		entry["uid"] = References.uid_for(entry.path)
		var linked := references.find(entry.path)
		if linked >= 0:
			if references.records[linked].get("hidden", false): library.entries.remove_at(i)
			else:
				entry["linked"] = true
				entry["uid"] = references.records[linked].get("uid", "")
				entry["missing"] = not References.available(references.records[linked])
	for record in references.records:
		if record.get("hidden", false): continue
		var current := References.resolved_path(record)
		if library.entries.any(func(entry): return entry.get("path", "") == current): continue
		var entry: Dictionary = record.duplicate()
		entry["path"] = current
		entry["linked"] = true
		entry["missing"] = not References.available(record)
		library.entries.append(entry)
	editor.default_folder = folder
	if not references.error.is_empty(): library.issues.append(references.error)
	for entry in library.entries:
		if _display_names.has(entry.get("path", "")): entry.name = _display_names[entry.path]
	grid.set_entries(library.entries, not reload_choice)
	description.tooltip_text = "\n".join(library.issues)
	if chosen.is_empty() and path.is_empty() and not library.entries.is_empty(): _choose(0, false)
	else:
		var found := false
		for i in range(library.entries.size()):
			if not path.is_empty() and library.entries[i].get("path", "") == path:
				found = true
				if reload_choice or library.entries[i].get("missing", false): _choose(i, false)
				else:
					selection.remap_index(i)
					grid.selected_index = i
				break
		if not found and chosen.is_empty() and not library.entries.is_empty(): _choose(0, false)
	_update_menu()

func _choose(index: int, request_mode := true) -> void:
	if index < 0 or index >= library.entries.size(): return
	if library.entries[index].get("missing", false):
		selection.cancel()
		selection_loading = false
		chosen = {}
		grid.selected_index = index
		grid.queue_redraw()
		_context_entry = library.entries[index].duplicate()
		_update_labels()
		_status("Missing material: " + str(_context_entry.name) + ". Right-click its tile and choose Locate File… to reconnect it.")
		material_chosen.emit()
		return
	# Switch tools at click time, not asynchronously after the user may have
	# returned to Color. This also finishes any active stroke before clearing choice.
	if request_mode: material_requested.emit()
	var entry := library.entries[index].duplicate()
	# A remembered shade must be present on the very first stroke, including
	# after its source was evicted. Do not publish an untinted partial ticket.
	if grid.is_adjusted(index): entry["require_full_detail"] = true
	selection.request(entry, index)

func _selection_loading(index: int) -> void:
	_status_failure = ""
	selection_loading = true
	chosen = {}
	_editing_layer = false
	grid.selected_index = index
	grid.queue_redraw()
	selected_preview.show_material(null)
	preview_view.clear_image()
	_sphere_key = ""
	_preview_key = ""
	_update_labels()
	_draft_changed()
	description.text = "Loading material brush: %s…" % str(library.entries[index].name)
	description.tooltip_text = description.text
	description.show()
	set_activity_progress(true)

func _selection_failed(message: String, _index: int) -> void:
	_status_failure = message
	selection_loading = false
	set_activity_progress(false)
	description.text = message
	description.tooltip_text = message
	description.show()
	_refresh_status()

func _selection_resolved(choice: Dictionary, index: int) -> void:
	_status_failure = ""
	selection_loading = false
	set_activity_progress(false)
	chosen = choice
	_remember_material_source()
	var adjustments := grid.get_adjustments(index)
	for key in ["scale", "offset", "repeat"]:
		if adjustments.has(key): chosen[key] = adjustments[key]
	if not chosen.source.is_loading() and chosen.source.has_image(&"heightmap"):
		chosen.source = chosen.source.with_parallax(adjustments.get("parallax", chosen.source.get_parallax()))
	if not chosen.source.is_loading() and chosen.source.has_image(&"albedo"):
		chosen.source = chosen.source.with_albedo_tint(grid.get_albedo_tint(index))
	selected_preview.set_pan(Vector2.ZERO)
	zoom.set_zoom(1)
	_remember_name(choice.get("path", ""), choice.get("name", ""))
	_editing_layer = false
	grid.selected_index = index
	grid.queue_redraw()
	_restore_placement()
	_sync_tile_tint()
	_update_labels()
	material_chosen.emit()

func placement() -> Dictionary:
	return {"scale": chosen.get("scale", Vector2.ONE), "offset": chosen.get("offset", Vector2.ZERO), "repeat": chosen.get("repeat", true)}

func _details_resolved(ticket, choice: Dictionary) -> void:
	# Refresh artwork first, before selection observers request another warmup.
	material_details_resolved.emit(ticket)
	if chosen.get("source") == ticket:
		chosen.source = choice.source
		_remember_material_source()
		var adjustments := grid.get_adjustments(grid.selected_index)
		if chosen.source.has_image(&"heightmap"): chosen.source = chosen.source.with_parallax(adjustments.get("parallax", chosen.source.get_parallax()))
		if chosen.source.has_image(&"albedo"): chosen.source = chosen.source.with_albedo_tint(grid.get_albedo_tint(grid.selected_index))
		albedo_tint.color = chosen.source.get_albedo_tint()
		quick_parallax.set_pressed_no_signal(chosen.source.get_parallax())
		chosen["displacement"] = choice.source.get_displacement()
		_sync_tile_tint()
		edit_button.disabled = false
		_update_preview()
		_draft_changed()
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
	albedo_tint.color = chosen.source.get_albedo_tint() if not chosen.is_empty() else Color.WHITE
	quick_parallax.set_pressed_no_signal(not chosen.is_empty() and chosen.source.get_parallax())
	surface_displacement.set_pressed_no_signal(_surface_displacement_available and not _surface_displacement_disabled)
	_load_placement(value.scale, value.offset, value.repeat)
	_update_preview()

func _draft_changed() -> void:
	if not cancel_button or not repeat_button: return
	var available: bool = not chosen.is_empty() and not chosen.source.is_loading() and chosen.source.loading_error().is_empty()
	var has_albedo: bool = available and chosen.source.has_image(&"albedo")
	var has_height: bool = available and chosen.source.has_image(&"heightmap")
	var surface_changed := displacement_draft_changed()
	var material_changed: bool = draft_placement() != placement() or (has_albedo and albedo_tint.color != chosen.source.get_albedo_tint()) or (has_height and quick_parallax.button_pressed != chosen.source.get_parallax())
	quick_parallax.disabled = not has_height or (_editing_layer and not _editable)
	quick_parallax.tooltip_text = "Simulate depth from Height without moving geometry. Saved material value: " + ("on" if _original_parallax() else "off") if has_height else "Assign a Height map to use parallax."
	albedo_tint.disabled = not has_albedo or (_editing_layer and not _editable)
	albedo_tint.tooltip_text = "Tint this brush or selected material layer. White restores the original color. Apply commits the change; library textures stay unchanged." if has_albedo else "No Albedo texture is assigned; tint is unavailable."
	reset_tint.disabled = albedo_tint.disabled or albedo_tint.color == Color.WHITE
	placement_button.disabled = not (surface_changed or (material_changed and available and not (_editing_layer and not _editable)))
	cancel_button.disabled = not (surface_changed or material_changed)
	var changes := _changed_settings(true)
	adjustment_summary.text = "Adjusted: " + ", ".join(changes)
	adjustment_summary.visible = not changes.is_empty()
	if surface_changed or _surface_displacement_disabled:
		var notice := "Displacement disabled on this surface. Enable Displacement and Apply to restore its height effects."
		if surface_changed: notice = "Displacement will be %s for this surface. Apply to confirm." % ("enabled" if surface_displacement.button_pressed else "disabled")
		adjustment_summary.text = notice if changes.is_empty() else adjustment_summary.text + "\n" + notice
		adjustment_summary.show()
	var defaults := _saved_defaults()
	adjustment_summary.tooltip_text = "Saved material values:\nAlbedo tint: white\nScale: %s\nOffset: %s\nRepeat: %s\nParallax: %s" % [defaults.scale, defaults.offset, defaults.repeat, _original_parallax()]
	reset_adjustments.disabled = not available or (_editing_layer and not _editable) or changes.is_empty()
	if _preview_timer and details.is_visible_in_tree(): _preview_timer.start()

func _apply_placement() -> void:
	var surface_changed := displacement_draft_changed()
	var surface_enabled := surface_displacement.button_pressed
	if chosen.is_empty() or chosen.source.is_loading() or (_editing_layer and not _editable):
		if surface_changed: surface_displacement_apply_requested.emit(surface_enabled)
		_draft_changed()
		return
	var draft := draft_placement()
	var tinted = _draft_source()
	if not tinted: return
	var material_changed: bool = draft != placement() or tinted.get_fingerprint() != chosen.source.get_fingerprint()
	chosen.source = tinted
	chosen.merge(draft, true)
	_sync_tile_tint()
	if _editing_layer: placement_requested.emit()
	else:
		# A surface-only change must not switch a Color brush to Material mode.
		if material_changed or not surface_changed:
			material_requested.emit()
			material_chosen.emit()
		if surface_changed: surface_displacement_apply_requested.emit(surface_enabled)
	_draft_changed()
	_update_preview()

func refresh_history_layer(node, editable: bool, same_layer: bool) -> void:
	if same_layer and node != null and node.is_material_layer():
		select_layer(node, editable)
		return
	# A history selection change must not cancel a library load, replace the
	# current brush, or discard its draft settings and preview navigation.
	_editing_layer = false
	_editable = node != null and node.is_material_layer() and editable
	_update_labels()
	_draft_changed()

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
		# Older documents have no library provenance. Keep their current mapping
		# as the baseline rather than inventing unit-scale saved defaults.
		_remember_material_source()
		_sync_tile_tint()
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
	_refresh_status()

func set_paint_preparation_message(message: String, busy := true, progress := -1.0) -> void:
	if message.is_empty() and selection.details_busy():
		message = "Ready to paint · loading material detail…"
		busy = true
	var previous := _paint_preparation_message
	_paint_preparation_message = message
	if selection_loading: return
	set_activity_progress(busy and not message.is_empty(), progress)
	if not message.is_empty():
		description.text = message
		description.tooltip_text = message
		description.show()
	elif description.text == previous:
		description.hide()
	_refresh_status()

func set_activity_progress(busy: bool, progress := -1.0) -> void:
	if busy: _status_failure = ""
	status_progress.visible = busy
	status_progress.indeterminate = busy and progress < 0.0
	status_progress.value = clampf(progress, 0.0, 1.0)
	_refresh_status()

func set_displacement_notice(message: String) -> void:
	if _displacement_notice == message: return
	_displacement_notice = message
	_refresh_status()

func set_preparation_status(state: String, message: String, available: bool) -> void:
	if preparation_state == state and _preparation_details == message and _preparation_available == available: return
	preparation_state = state
	_preparation_details = message
	_preparation_available = available
	_refresh_status()

func set_displacement_action(available: bool, disabled: bool, surface_key := "") -> void:
	# The dock polls status while idle. Only a state/target change needs to
	# update quick controls and tile badges; selection updates them separately.
	if _surface_displacement_available == available and _surface_displacement_disabled == (disabled and available) and _surface_displacement_key == surface_key: return
	if _surface_displacement_key != surface_key or _surface_displacement_disabled != disabled:
		grid.clear_surface_overrides()
	_surface_displacement_key = surface_key
	_surface_displacement_available = available
	_surface_displacement_disabled = disabled and available
	surface_displacement.disabled = not available
	surface_displacement.set_pressed_no_signal(available and not disabled)
	surface_displacement.tooltip_text = "Enable displacement for the current surface, or suspend it while retaining its height maps and saved settings. Apply commits the change; Cancel restores it. Library materials stay unchanged. Re-enabling on an unsupported mesh restores its compatibility warning." if available else "This surface has no authored displacement to disable or restore."
	displacement_action.disabled = not available
	displacement_action.text = "Re-enable displacement for this surface" if disabled else "Disable displacement for this surface"
	displacement_action.tooltip_text = "Changes this painted surface's preview and saved material. Height maps and library materials are retained."
	_sync_tile_tint()
	_draft_changed()

func displacement_draft_changed() -> bool:
	return _surface_displacement_available and surface_displacement.button_pressed == _surface_displacement_disabled

func set_model_tools(available: bool, reason := "") -> void:
	if available == _model_tools_available and reason == _model_tools_reason: return
	_model_tools_available = available
	_model_tools_reason = reason
	_refresh_status()

func has_object_warning() -> bool:
	return not _displacement_notice.is_empty() or not _status_failure.is_empty() or preparation_state in ["Preparation required", "Preparation failed", "Protected displacement unavailable", "Unprotected displacement"]

func open_model_tools() -> void:
	status_notice.popup_centered(Vector2i(540, 380))

func _refresh_status() -> void:
	if not status_notice: return
	var busy := status_progress.visible
	var failed := not _status_failure.is_empty() or preparation_state == "Preparation failed"
	var warning := not _displacement_notice.is_empty() or preparation_state in ["Preparation required", "Protected displacement unavailable", "Unprotected displacement"]
	var summary := {"Prepared": "Edges prepared", "Preview prepared only": "Preview only", "Preparation required": "Prepare edges", "Preparation failed": "Preparation failed", "Protected displacement unavailable": "Protected displacement unavailable"}
	_status_idle.text = str(summary.get(preparation_state, "Ready"))
	if not _displacement_notice.is_empty(): _status_idle.text = "Review displacement"
	if preparation_state == "Preparation required": _status_idle.text = "Prepare edges"
	if preparation_state == "Preparation failed": _status_idle.text = "Preparation failed"
	if preparation_state == "Protected displacement unavailable": _status_idle.text = "Protected displacement unavailable"
	if preparation_state == "Unprotected displacement": _status_idle.text = "Unprotected displacement"
	if preparation_state == "Displacement disabled": _status_idle.text = "Displacement disabled"
	_status_idle.visible = not description.visible
	var messages: PackedStringArray = []
	if description.visible and not description.text.is_empty(): messages.append(description.text)
	if not _preparation_details.is_empty(): messages.append(_preparation_details)
	if not _displacement_notice.is_empty(): messages.append(_displacement_notice)
	if not _status_failure.is_empty() and not messages.has(_status_failure): messages.append(_status_failure)
	var details_text := "\n\n".join(messages) if not messages.is_empty() else "Ready. No material or object warnings."
	status_info.tooltip_text = details_text
	_status_idle.tooltip_text = details_text
	status_notes.text = details_text
	if not _model_tools_reason.is_empty() and not details_text.contains(_model_tools_reason): status_notes.text += "\n\n" + _model_tools_reason
	_status_color = Color("#929292")
	if warning: _status_color = Color("#efbd69")
	if busy: _status_color = Color("#79b9dd")
	# Loading detail must not hide a known incompatibility before painting.
	if preparation_state in ["Protected displacement unavailable", "Unprotected displacement"]: _status_color = Color("#efbd69")
	if failed: _status_color = Color("#ed6767")
	status_info.queue_redraw()
	status_prepare.disabled = not _model_tools_available or busy
	status_subdivide.disabled = not _model_tools_available or busy
	status_prepare.tooltip_text = _model_tools_reason if not _model_tools_available else "Prepare this object's edges for displacement without adding triangles."
	status_subdivide.tooltip_text = _model_tools_reason if not _model_tools_available else "Choose subdivisions and review the triangle count before applying to this object."
	if displacement_action.disabled: displacement_action.tooltip_text = "This surface has no authored displacement to disable or restore."
	object_status_changed.emit()

func _update_preview() -> void:
	if not preview_mode: return
	var available: Array = []
	if not chosen.is_empty():
		for channel in Source.CHANNELS:
			if chosen.source.has_image(channel): available.append(channel)
	preview_view.set_channels(available)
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
	var source = _draft_source()
	var draft := draft_placement()
	var channel_name: StringName = preview_mode.get_selected_metadata()
	var key: String = source.get_fingerprint() + var_to_str(draft) + str(channel_name)
	if key == _preview_key and channel_preview.texture != null: return
	preview_view.show_source(source, source.get_fingerprint() + str(channel_name), draft)
	if channel_preview.texture and not preview_view._job:
		var dimensions := channel_preview.texture.get_size()
		preview_view.status.text = "%d × %d" % [dimensions.x, dimensions.y]
	_preview_key = key

func _update_sphere_preview() -> void:
	if not details or not details.is_visible_in_tree() or chosen.is_empty(): return
	preview_view.status.text = ""
	var source = _draft_source()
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
	Source.Emission.configure(material, material.emission_texture, source.get_value(&"emission"))
	Source.HeightMap.configure(material, material.heightmap_texture, source.get_parallax())
	material.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	Library.Displacement.attach(material, source.get_displacement())
	selected_preview.show_material(material)
	selected_preview.set_displacement_visible(displacement_previews)
	_sphere_key = key

func _draft_source():
	if chosen.source.is_loading(): return chosen.source
	var source = chosen.source.with_parallax(quick_parallax.button_pressed) if chosen.source.has_image(&"heightmap") else chosen.source
	var tinted = source.with_albedo_tint(albedo_tint.color) if source.has_image(&"albedo") else source
	return tinted if tinted else chosen.source

func _saved_defaults() -> Dictionary:
	if not chosen.is_empty() and not chosen.source.is_loading():
		var defaults: Dictionary = chosen.source.get_original_source().get_meta(Source.DEFAULTS_META, {})
		if not defaults.is_empty(): return defaults
	return {"scale": Vector2.ONE, "offset": Vector2.ZERO, "repeat": true, "path": "", "uid": ""}

func _original_parallax() -> bool:
	return not chosen.is_empty() and chosen.source.get_original_source().get_parallax()

func _changed_settings(draft := false) -> PackedStringArray:
	var changes := PackedStringArray()
	if chosen.is_empty(): return changes
	var defaults := _saved_defaults()
	var values := draft_placement() if draft else placement()
	var tint: Color = albedo_tint.color if draft else chosen.source.get_albedo_tint()
	var parallax: bool = quick_parallax.button_pressed if draft else chosen.source.get_parallax()
	if chosen.source.has_image(&"albedo") and tint != Color.WHITE: changes.append("Albedo tint")
	if values.scale != defaults.scale: changes.append("Scale")
	if values.offset != defaults.offset: changes.append("Offset")
	if values.repeat != defaults.repeat: changes.append("Repeat")
	if chosen.source.has_image(&"heightmap") and parallax != _original_parallax(): changes.append("Parallax")
	return changes

func _reset_to_material() -> void:
	if chosen.is_empty(): return
	var defaults := _saved_defaults()
	albedo_tint.color = Color.WHITE
	quick_parallax.set_pressed_no_signal(_original_parallax())
	_load_placement(defaults.scale, defaults.offset, defaults.repeat)
	_update_preview()

func _remember_material_source() -> void:
	if chosen.is_empty() or chosen.source.is_loading(): return
	var original = chosen.source.get_original_source()
	if not original.has_meta(Source.DEFAULTS_META):
		original.set_meta(Source.DEFAULTS_META, {"path": chosen.get("path", ""), "uid": References.uid_for(chosen.path) if chosen.has("path") else "", "scale": chosen.get("scale", Vector2.ONE), "offset": chosen.get("offset", Vector2.ZERO), "repeat": chosen.get("repeat", true)})
	if chosen.get("path", "").is_empty(): return
	var fingerprint: String = original.get_fingerprint()
	# Identical assets can live at different paths. Layer snapshots contain only
	# source content, so do not guess which tile they came from in that case.
	_material_paths[fingerprint] = chosen.path if not _material_paths.has(fingerprint) or _material_paths[fingerprint] == chosen.path else ""

func _sync_tile_tint() -> void:
	if chosen.is_empty() or chosen.source.is_loading(): return
	var defaults := _saved_defaults()
	var path: String = chosen.get("path", References.resolved_path(defaults) if not defaults.get("path", "").is_empty() else _material_paths.get(chosen.source.get_original_source().get_fingerprint(), ""))
	for i in library.entries.size():
		if (not path.is_empty() and library.entries[i].get("path", "") == path) or (path.is_empty() and library.entries[i].has("source") and library.entries[i].source.get_fingerprint() == chosen.source.get_original_source().get_fingerprint()):
			var values := placement()
			values["tint"] = chosen.source.get_albedo_tint()
			values["parallax"] = chosen.source.get_parallax()
			grid.set_adjustments(i, values, _changed_settings())
			grid.set_surface_override(i, _surface_displacement_disabled and chosen.source.has_image(&"heightmap"))
			return

func _open_quick_adjustments(index: int) -> void:
	_choose(index)
	settings_button.button_pressed = true

func _update_menu() -> void:
	if not menu: return
	var popup := menu.get_popup()
	popup.set_item_checked(popup.get_item_index(6), responsive_preview)
	popup.set_item_disabled(popup.get_item_index(1), chosen.is_empty())
	popup.set_item_disabled(popup.get_item_index(3), not _editable or chosen.is_empty())
	for i in range(3): popup.set_item_checked(popup.get_item_index(10 + i), grid.mode == i)
	for i in Sphere.SHAPE_NAMES.size(): popup.set_item_checked(popup.get_item_index(20 + i), grid.preview_shape == i)
	for i in 2: popup.set_item_checked(popup.get_item_index(30 + i), (grid.preview_lights & (1 << i)) != 0)

func _set_preview_options(shape: int, lights: int, persist := false) -> void:
	grid.set_preview_options(shape, lights)
	selected_preview.set_preview_options(grid.preview_shape, grid.preview_lights)
	_update_menu()
	if persist and _settings:
		_settings.set_project_metadata("GDDraw", "material_preview_shape", grid.preview_shape)
		_settings.set_project_metadata("GDDraw", "material_preview_lights", grid.preview_lights)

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
		6:
			responsive_preview = not responsive_preview
			if _settings: _settings.set_project_metadata("GDDraw", "material_responsive_preview", responsive_preview)
			responsive_preview_changed.emit()
			_update_menu()
		5: prepare_edges_requested.emit()
		4: _set_displacement_previews(not displacement_previews, true)
		0:
			references = References.new(references.path)
			rescan()
		1:
			editor.open_material(chosen, false)
		2: export_requested.emit()
		3:
			if _editable: replace_requested.emit()
		10, 11, 12:
			grid.set_mode(id - 10)
			if _settings: _settings.set_project_metadata("GDDraw", "material_tile_size", grid.mode)
			_update_menu()

func _create_material(choice: Dictionary) -> void:
	var target_folder := folder
	var update_path: String = choice.get("edit_path", "")
	editor.task.run(func(job): return Library.prepare_save(choice, target_folder, job, choice.get("save_path", "")) if update_path.is_empty() else Asset.prepare_update(choice, update_path, choice.expected_hash, job), func(pending):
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
	var linked := references.remember(path, str(choice.get("name", "Material")))
	if not linked.ok: _status("Material saved, but could not add its library reference: " + linked.message)
	material_requested.emit()
	selection.cancel()
	selection_loading = false
	chosen = choice.duplicate()
	chosen.source = chosen.source.baked_albedo_tint()
	chosen["path"] = path
	_remember_name(path, str(choice.get("name", "Material")))
	_editing_layer = false
	_remember_material_source()
	selection.invalidate(PackedStringArray([path]))
	grid.invalidate_preview(path)
	rescan(false)
	_sync_tile_tint()
	_restore_placement()
	_update_labels()
	filesystem_refresh_requested.emit()
	material_chosen.emit()

func owns_input_focus() -> bool:
	var focus := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	return (focus != null and (focus == self or is_ancestor_of(focus))) or editor.visible or save_dialog.visible or context_menu.visible or delete_dialog.visible or locate_picker.visible

func _remember_name(path: String, title: String) -> void:
	if path.is_empty() or title.is_empty(): return
	var reference_index := references.find(path)
	if reference_index >= 0 and references.records[reference_index].name != title:
		var result := references.remember(path, title, references.records[reference_index].get("hidden", false))
		if not result.ok: _status(result.message)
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
	var linked := references.remember(result.path, chosen.name)
	if not linked.ok: _status(linked.message)
	_remember_name(result.path, chosen.name)
	selection.clear_cache()
	_update_labels()
	filesystem_refresh_requested.emit()
	material_asset_updated.emit(result.path, result.get("previous"), result.material)
	material_chosen.emit()

func _status(message: String) -> void:
	_status_failure = ""
	set_activity_progress(false)
	description.text = message
	description.tooltip_text = message
	description.show()
	_refresh_status()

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
	context_menu.add_item("Quick adjustments…", 8)
	context_menu.add_item("Edit Material…" if writable else "Edit a Copy…", 0)
	context_menu.add_item("Save Copy…", 1)
	context_menu.add_item("Re-import…", 2)
	context_menu.set_item_disabled(context_menu.get_item_index(2), not writable)
	context_menu.add_item("Show in FileSystem", 3)
	context_menu.set_item_disabled(context_menu.get_item_index(3), path.is_empty())
	context_menu.add_separator()
	context_menu.add_item("Remove from Library…", 4)
	context_menu.set_item_disabled(context_menu.get_item_index(4), path.is_empty())
	if _context_entry.get("missing", false):
		for action in [0, 1, 2, 3, 8]: context_menu.set_item_disabled(context_menu.get_item_index(action), true)
		context_menu.add_item("Locate File…", 7)
	context_menu.position = Vector2i(position)
	context_menu.popup()

func _context_action(action: int) -> void:
	var path: String = _context_entry.get("path", "")
	match action:
		8:
			for i in library.entries.size():
				if Grid.entry_id(library.entries[i]) == Grid.entry_id(_context_entry):
					_open_quick_adjustments(i)
					break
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
		7:
			_locate_entry = _context_entry.duplicate()
			locate_picker.popup_centered_ratio(0.7)
		4:
			_delete_path = path
			delete_dialog.dialog_text = "Remove this material from the library?\n\n" + path + "\n\nThe original material and its textures will be kept."
			delete_dialog.popup_centered(Vector2i(480, 220))

func _delete_material() -> void:
	if _delete_path.is_empty(): return
	var path := _delete_path
	_delete_path = ""
	var result := references.remember(path, str(_context_entry.get("name", "")), true)
	if not result.ok:
		_status(result.message)
		return
	_display_names.erase(path)
	if _settings: _settings.set_project_metadata("GDDraw", "material_display_names", _display_names)
	var removed_choice: bool = chosen.get("path", "") == path or selection.requested.get("entry", {}).get("path", "") == path
	if removed_choice:
		selection.cancel()
		selection_loading = false
		chosen = {}
		_editing_layer = false
		selected_preview.show_material(null)
		preview_view.clear_image()
		_sphere_key = ""
		_preview_key = ""
	# Hiding one reference does not change any surviving resource. Reuse its
	# thumbnails, display variants, adjustments and pending source/preview jobs.
	rescan(false)
	if removed_choice and chosen.is_empty() and not selection_loading:
		_restore_placement()
		_update_labels()
		material_chosen.emit()
	filesystem_refresh_requested.emit()

func _drop_paths(data: Variant) -> PackedStringArray:
	if not data is Dictionary: return PackedStringArray()
	if data.get("type") in ["files", "files_and_dirs"]: return PackedStringArray(data.get("files", []))
	if data.get("type") == "resource" and data.get("resource") is Material:
		return PackedStringArray([data.resource.resource_path])
	return PackedStringArray()

func _can_drop_data(_position: Vector2, data: Variant) -> bool:
	var paths := _drop_paths(data)
	return can_drop_sources(paths)

func can_drop_sources(paths: PackedStringArray) -> bool:
	if paths.is_empty() or editor.visible: return false
	if paths.size() == 1 and DirAccess.dir_exists_absolute(paths[0]): return true
	if Array(paths).all(_is_material_file): return true
	if paths.size() == 1 and paths[0].get_extension().to_lower() in ["zip", "blend"]: return FileAccess.file_exists(paths[0])
	return paths.size() <= Editor.Importer.MAX_FILES and Array(paths).all(func(path): return path.get_extension().to_lower() in Editor.Importer.IMAGE_EXTENSIONS and FileAccess.file_exists(path))

func _is_material_file(path: String) -> bool:
	if not path.begins_with("res://") or path.get_extension().to_lower() not in ["tres", "res"] or not FileAccess.file_exists(path): return false
	if is_instance_valid(_filesystem) and _filesystem.has_method("get_file_type"):
		var type: String = _filesystem.get_file_type(path)
		if not type.is_empty(): return type in ["StandardMaterial3D", "ShaderMaterial"]
	# Newly saved resources may not be indexed yet. Selection validates their
	# contents asynchronously before enabling painting.
	return true

func _drop_data(_position: Vector2, data: Variant) -> void:
	drop_sources(_drop_paths(data))

func drop_sources(paths: PackedStringArray) -> void:
	var normalized := PackedStringArray()
	for path in paths: normalized.append(Library.Paths.search_path(path))
	if not can_drop_sources(normalized): return
	if Array(normalized).all(_is_material_file):
		for path in normalized: add_reference(path)
	else:
		editor.open_new()
		editor._import_files(normalized)

func add_reference(path: String) -> Dictionary:
	if not path.begins_with("res://") or not FileAccess.file_exists(path):
		return {"ok": false, "message": "Choose an existing project material."}
	if not _is_material_file(path):
		var message := "Choose StandardMaterial3D or a GDDraw displacement material."
		_status(message)
		return {"ok": false, "message": message}
	# Inspect only file metadata here. Selection loads and validates maps
	# asynchronously with the panel's existing loading feedback.
	var existing := references.find(path)
	var result := {"ok": true}
	if existing < 0 or references.records[existing].get("hidden", false):
		result = references.remember(path, references.records[existing].name if existing >= 0 else "")
	if not result.ok:
		_status(result.message)
		return result
	rescan(false)
	for i in library.entries.size():
		if library.entries[i].get("path", "") == path:
			_choose(i)
			break
	return result

func _relink_material(path: String) -> void:
	var material := ResourceLoader.load(path, "Material", ResourceLoader.CACHE_MODE_IGNORE)
	var valid := Library.validate_settings(material)
	if not valid.ok:
		_status(valid.message)
		return
	var index := references.find(_locate_entry.get("path", ""))
	var other := references.find(path)
	if other >= 0 and other != index:
		_status("This material already has a library entry.")
		return
	var result := references.remember(path, material.resource_name, false, index)
	if not result.ok: _status(result.message)
	else:
		rescan(false)
		for i in library.entries.size():
			if library.entries[i].get("path", "") == path: _choose(i)

func source_moved(from: String, to: String) -> void:
	var prefix := from.trim_suffix("/")
	if not (library.entries + references.records).any(func(entry): return entry.get("path", "") == prefix or str(entry.get("path", "")).begins_with(prefix + "/")): return
	var result := references.moved(from, to)
	if not result.ok: _status(result.message)
	from = from.trim_suffix("/")
	to = to.trim_suffix("/")
	# Keep formerly auto-discovered materials when users move them outside the scan folder.
	for entry in library.entries:
		var old_path: String = entry.get("path", "")
		if old_path != from and not old_path.begins_with(from + "/"): continue
		var moved_path := to + old_path.substr(from.length())
		if references.find(moved_path) < 0 and FileAccess.file_exists(moved_path):
			var linked := references.remember(moved_path, entry.name)
			if not linked.ok: _status(linked.message)
	for entry in [chosen, selection.requested.get("entry", {})]:
		var path: String = entry.get("path", "")
		if path == from or path.begins_with(from + "/"): entry.path = to + path.substr(from.length())
	_force_reference_scan = true
	_filesystem_changed()

func _filesystem_changed() -> void:
	if _refresh_pending: return
	_refresh_pending = true
	_refresh_references.call_deferred()

func _refresh_references() -> void:
	_refresh_pending = false
	if _force_reference_scan:
		_force_reference_scan = false
		rescan(false)
		if not chosen.is_empty(): _update_labels()
		return
	# Only rebuild when identity/location changes; texture imports invalidate previews separately.
	for entry in library.entries:
		if not entry.has("path"): continue
		var current := References.resolved_path(entry)
		if current != entry.path or entry.get("missing", false) == References.available(entry) or (entry.get("uid", "").is_empty() and not References.uid_for(current).is_empty()):
			if chosen.get("path", "") == entry.path: chosen.path = current
			if selection.requested.get("entry", {}).get("path", "") == entry.path:
				selection.requested.entry.path = current
			rescan(false)
			if not chosen.is_empty(): _update_labels()
			return
	# Downloads into an additional library can add resources without changing any
	# known entry. Discover paths only; preserve previews unless membership changes.
	var extras := Library.Paths.get_search_folders(_settings, "materials")
	if extras.is_empty(): return
	var discovered := Library.new()
	discovered.scan(folder, extras)
	var known := {}
	for entry in library.entries:
		if entry.has("path"): known[Library.Paths.path_key(entry.path)] = true
	for entry in discovered.entries:
		if not entry.has("path") or known.has(Library.Paths.path_key(entry.path)): continue
		var linked := references.find(entry.path)
		if linked >= 0 and references.records[linked].get("hidden", false): continue
		rescan(false)
		return
