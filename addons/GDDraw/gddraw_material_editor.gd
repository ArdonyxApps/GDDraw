@tool
extends ConfirmationDialog
signal created(choice: Dictionary)
signal reveal_requested(path: String)
const Location := preload("res://addons/GDDraw/gddraw_asset_location.gd")
var location: Location
var reassign_button: Button
var destination: Location
var destination_picker: FileDialog
var default_folder := Library.DEFAULT_FOLDER
var source_path := ""
var save_path := ""
var _choosing_copy := false
var _copy_name_before := ""
const Library := preload("res://addons/GDDraw/gddraw_material_library.gd")
const Sphere := preload("res://addons/GDDraw/gddraw_material_sphere.gd")
const Task := preload("res://addons/GDDraw/gddraw_material_task.gd")
var task: Task
var _draft_images := {}
var _preview_job: Library.Job
var _preview_work_key := ""
var _preview_ready_key := ""
var _preview_textures := {}
var preview_status: Label
var preview_surface: PanelContainer
var info_button: Button
var info_dialog: AcceptDialog
var import_message := ""
var zoom: HBoxContainer
const PreviewView := preload("res://addons/GDDraw/gddraw_material_preview_view.gd")
var preview_view: PreviewView
var preview_mode: OptionButton
var copy_button: Button
var edit_path := ""
var _opened_name := ""
var expected_hash := ""
var import_sources := PackedStringArray()
var _import_candidates := PackedStringArray()
const Importer := preload("res://addons/GDDraw/gddraw_material_import.gd")
var title_edit: LineEdit
var color: ColorPickerButton
var emission_color: ColorPickerButton
var emission_strength: SpinBox
var emission_blend: OptionButton
var emission_operator := BaseMaterial3D.EMISSION_OP_MULTIPLY
var emission_intensity := Library.Source.Emission.REFERENCE_INTENSITY
var roughness: SpinBox
var roughness_invert: CheckBox
var _roughness_edit_record := false
var metallic: SpinBox
var normal_strength: SpinBox
var height_depth: SpinBox
var height_invert: CheckBox
var use_parallax: CheckBox
var scale_x: SpinBox
var scale_link: Button
var offset_link: Button
var scale_y: SpinBox
var offset_x: SpinBox
var offset_y: SpinBox
var repeat_button: CheckBox
var preview: Sphere
var displacement_controls: VBoxContainer
var notice: Label
var picker: FileDialog
var textures := {}
var texture_labels := {}
var _texture_paths := {}
const TextureSize := preload("res://addons/GDDraw/gddraw_material_texture_size.gd")
var texture_size: TextureSize
var selectors := {}
var picking: StringName
var timer: Timer
var import_button: Button
var import_picker: FileDialog
var import_review: ConfirmationDialog
var import_sets: OptionButton
var import_channels := {}
var import_summary: Label
var import_suggestions_button: Button
var _import_sets: Array = []
var _review_group_index := -1
var _source_set_key := ""
var _reassign_settings: StandardMaterial3D

func _init() -> void:
	task = Task.new()
	add_child(task)
	task.operation_cancelled.connect(_clear_import_review)
	title = "New Material"
	ok_button_text = "Create"
	dialog_hide_on_ok = false
	min_size = Vector2i(740, 520)
	var column := VBoxContainer.new()
	add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	var name_label := Label.new()
	name_label.text = "Material name"
	header.add_child(name_label)
	title_edit = LineEdit.new()
	title_edit.placeholder_text = "Material name"
	title_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_edit)
	import_button = Button.new()
	import_button.text = "Import…"
	import_button.tooltip_text = "Import textures, a ZIP texture pack, packed .blend textures, or a Godot material"
	import_button.pressed.connect(func(): import_picker.popup_centered_ratio(0.75))
	header.add_child(import_button)
	location = Location.new()
	location.reveal_requested.connect(func(path): reveal_requested.emit(path))
	reassign_button = Button.new()
	reassign_button.icon = preload("res://addons/GDDraw/icons/refresh-ccw/refresh-ccw_0.svg")
	reassign_button.tooltip_text = "Reassign source textures: reopen the original folder, ZIP or .blend and choose its maps again."
	reassign_button.custom_minimum_size = Vector2(28, 28)
	reassign_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	reassign_button.add_theme_constant_override("icon_max_width", 18)
	reassign_button.add_theme_constant_override("h_separation", 0)
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		reassign_button.add_theme_stylebox_override(state, location.reveal.get_theme_stylebox(state).duplicate())
	reassign_button.pressed.connect(func():
		if not import_sources.is_empty(): _import_files(import_sources.duplicate(), true))
	location.add_child(reassign_button)
	location.move_child(reassign_button, 2)
	reassign_button.hide()
	column.add_child(location)
	destination = Location.new()
	destination.caption.text = "Save location"
	destination.browse.show()
	destination.reveal.hide()
	destination.browse_requested.connect(_browse_destination)
	column.add_child(destination)
	destination_picker = FileDialog.new()
	destination_picker.access = FileDialog.ACCESS_RESOURCES
	destination_picker.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	destination_picker.filters = PackedStringArray(["*.tres ; Godot material"])
	destination_picker.title = "Save Material Copy"
	destination_picker.file_selected.connect(func(path):
		destination_picker.hide()
		save_path = path
		_update_locations()
		if _choosing_copy: _create(true)
		_choosing_copy = false)
	destination_picker.canceled.connect(func():
		if _choosing_copy: title_edit.text = _copy_name_before
		_choosing_copy = false
		_update_locations())
	add_child(destination_picker)
	title_edit.text_changed.connect(func(_value): _update_locations())
	var fields_scroll := ScrollContainer.new()
	fields_scroll.custom_minimum_size.y = 190
	fields_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	fields_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(fields_scroll)
	var fields := VBoxContainer.new()
	fields.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fields_scroll.add_child(fields)
	var section_header := _section_header(fields, "Channels")
	info_button = Button.new()
	info_button.text = "ⓘ"
	info_button.flat = true
	info_button.custom_minimum_size = Vector2(20, 20)
	info_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	info_button.add_theme_font_size_override("font_size", 18)
	info_button.add_theme_color_override("font_disabled_color", Color("#686868"))
	info_button.add_theme_color_override("font_color", Color("#C4C4C4"))
	info_button.add_theme_color_override("font_hover_color", Color("#F0F0F0"))
	info_button.add_theme_color_override("font_focus_color", Color("#F0F0F0"))
	info_button.add_theme_color_override("font_pressed_color", Color.WHITE)
	info_button.tooltip_text = "Import details"
	info_button.pressed.connect(func():
		info_dialog.dialog_text = import_message
		info_dialog.popup_centered(Vector2i(540, 240)))
	section_header.add_child(info_button)
	info_dialog = AcceptDialog.new()
	info_dialog.title = "Import details"
	info_dialog.get_label().autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info_dialog.get_label().custom_minimum_size.x = 480
	add_child(info_dialog)
	var channels := GridContainer.new()
	# Shared columns: channel, file, clear, component/parameter, value, invert,
	# parallax. Empty cells retain alignment across rows and changing editor themes.
	channels.columns = 7
	channels.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	channels.add_theme_constant_override("h_separation", 4)
	channels.add_theme_constant_override("v_separation", 4)
	fields.add_child(channels)
	for channel in Library.Source.CHANNELS:
		var label := Label.new()
		label.text = Library.Source.channel_label(channel)
		label.custom_minimum_size.x = 96
		channels.add_child(label)
		var button := Button.new()
		button.text = "Choose file…"
		button.clip_text = true
		button.custom_minimum_size.x = 140
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(func(): _open_texture_picker(channel))
		channels.add_child(button)
		texture_labels[channel] = button
		var clear := Button.new()
		clear.text = "×"
		clear.custom_minimum_size.x = 28
		clear.tooltip_text = "Clear " + str(channel) + " texture"
		clear.pressed.connect(func():
			textures.erase(channel)
			_texture_paths.erase(channel)
			_draft_images.erase(channel)
			button.text = "Choose file…"
			button.tooltip_text = ""
			_update_texture_size()
			if channel == &"emission": emission_color.color = Color.BLACK
			if channel == &"roughness":
				roughness_invert.set_pressed_no_signal(false)
				roughness_invert.disabled = true
				_roughness_edit_record = false
			if channel == &"heightmap":
				use_parallax.set_pressed_no_signal(false)
				use_parallax.disabled = true
			_schedule())
		channels.add_child(clear)
		var component: Control
		var value: Control
		var parallax: Control
		var invert: Control
		if channel in Library.Source.SCALAR_CHANNELS and channel != &"heightmap":
			var selector := OptionButton.new()
			for caption in ["Red", "Green", "Blue", "Alpha", "Grayscale"]: selector.add_item(caption)
			selector.tooltip_text = "Source texture component"
			selector.item_selected.connect(func(_index): _schedule())
			component = selector
			selectors[channel] = selector
		elif channel in [&"normal", &"heightmap"]:
			var caption := Label.new()
			caption.text = "Strength" if channel == &"normal" else "Depth"
			component = caption
		match channel:
			&"albedo":
				color = ColorPickerButton.new()
				color.color = Color.WHITE
				color.edit_alpha = false
				color.custom_minimum_size = Vector2(72, 28)
				color.tooltip_text = "Albedo color / texture tint"
				color.color_changed.connect(func(_value): _schedule())
				component = color
			&"roughness":
				roughness = spin("Roughness value", 0, 1, 0.01, 1)
				value = roughness
				roughness_invert = CheckBox.new()
				roughness_invert.text = "Invert"
				roughness_invert.tooltip_text = "Invert the selected texture channel before multiplying by the roughness value. Enable for smoothness maps. The source image stays unchanged."
				roughness_invert.toggled.connect(func(_enabled):
					_roughness_edit_record = true
					_schedule())
				invert = roughness_invert
			&"emission":
				emission_color = ColorPickerButton.new()
				emission_color.color = Color.BLACK
				emission_color.edit_alpha = false
				emission_color.tooltip_text = "Emission color. With a texture, Tint multiplies its color and Add adds this color."
				emission_color.custom_minimum_size = Vector2(72, 28)
				emission_color.color_changed.connect(func(_value): _schedule())
				component = emission_color
				emission_strength = spin("Emission strength", 0, Library.Source.Emission.MAX_STRENGTH, 0.1, 1)
				emission_strength.tooltip_text = "Emission strength. Values above 1 retain their brightness when saved. Scene glow and indirect lighting depend on Godot's environment settings."
				value = emission_strength
				emission_blend = OptionButton.new()
				emission_blend.add_item("Tint", BaseMaterial3D.EMISSION_OP_MULTIPLY)
				emission_blend.add_item("Add", BaseMaterial3D.EMISSION_OP_ADD)
				emission_blend.tooltip_text = "How the emission color combines with the texture."
				emission_blend.disabled = true
				emission_blend.item_selected.connect(func(index):
					emission_operator = emission_blend.get_item_id(index)
					_schedule())
				invert = emission_blend
			&"metallic":
				metallic = spin("Metallic value", 0, 1, 0.01, 0)
				value = metallic
			&"normal":
				normal_strength = spin("Normal strength", 0, 1, 0.01, 1)
				value = normal_strength
			&"heightmap":
				height_depth = spin("Height depth", 0, 16, 0.1, Library.Source.HeightMap.DEFAULT_SCALE)
				value = height_depth
				height_depth.tooltip_text = "Height-map strength; displacement Amount sets geometry distance."
				use_parallax = CheckBox.new()
				use_parallax.text = "Use parallax"
				use_parallax.tooltip_text = "Simulate depth by shifting texture coordinates. Can distort painted edges. Turning this off keeps the height map and Depth for mesh displacement."
				use_parallax.toggled.connect(func(_value): _schedule())
				parallax = use_parallax
				height_invert = CheckBox.new()
				height_invert.text = "Invert"
				height_invert.toggled.connect(func(_value): _schedule())
				invert = height_invert
		component.custom_minimum_size.x = 96
		channels.add_child(component)
		channels.add_child(value if value else Control.new())
		channels.add_child(invert if invert else Control.new())
		channels.add_child(parallax if parallax else Control.new())
	var size_fields := _section(fields, "Texture size")
	texture_size = TextureSize.new()
	texture_size.changed.connect(_schedule)
	size_fields.add_child(texture_size)
	var mapping := _section(fields, "Mapping")
	var scale_pair := placement_pair(mapping, "Scale", 1)
	scale_x = scale_pair[0]
	scale_y = scale_pair[1]
	var offset_pair := placement_pair(mapping, "Offset", 0)
	offset_x = offset_pair[0]
	offset_y = offset_pair[1]
	repeat_button = CheckBox.new()
	repeat_button.text = "Repeat texture"
	repeat_button.button_pressed = true
	repeat_button.toggled.connect(func(_value): _schedule())
	mapping.add_child(repeat_button)
	preview_view = PreviewView.new()
	preview = preview_view.sphere
	preview_mode = preview_view.dropdown
	preview_view.mode_changed.connect(_refresh_material_preview)
	displacement_controls = preload("res://addons/GDDraw/gddraw_displacement_controls.gd").new()
	displacement_controls.creation_mode = true
	displacement_controls.bind_preview(preview)
	_section(fields, "Displacement").add_child(displacement_controls)
	preview_surface = PanelContainer.new()
	column.add_child(preview_surface)
	set_preview_background(Color(0.30, 0.30, 0.30))
	preview_surface.add_child(preview_view)
	preview_status = preview_view.status
	zoom = preview_view.zoom
	notice = Label.new()
	notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Hidden labels initially have a one-pixel width. An early import failure
	# must not wrap every character and permanently enlarge the dialog.
	notice.custom_minimum_size.x = min_size.x - 32
	notice.hide()
	column.add_child(notice)
	picker = FileDialog.new()
	picker.access = FileDialog.ACCESS_FILESYSTEM
	picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	picker.filters = PackedStringArray(["*.png,*.jpg,*.jpeg,*.webp,*.tres,*.res ; Textures"])
	picker.file_selected.connect(_texture_selected)
	add_child(picker)
	_build_import_dialogs()
	timer = Timer.new()
	timer.one_shot = true
	timer.wait_time = 0.15
	timer.timeout.connect(_refresh_material_preview)
	add_child(timer)
	copy_button = add_button("Save Copy…", false, "copy")
	copy_button.hide()
	custom_action.connect(func(action):
		if action == "copy":
			_copy_name_before = title_edit.text
			if title_edit.text.strip_edges() == _opened_name: title_edit.text += " copy"
			_choosing_copy = true
			_browse_destination())
	confirmed.connect(_create)
	about_to_popup.connect(_update_texture_size)
	visibility_changed.connect(func():
		if visible: _refresh_material_preview()
		else: reset_session())
	reset_session()

func set_preview_background(background: Color) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.set_content_margin_all(8)
	preview_surface.add_theme_stylebox_override("panel", style)

func _section(parent: Control, caption: String) -> VBoxContainer:
	var section := VBoxContainer.new()
	parent.add_child(section)
	section.add_theme_constant_override("separation", 6)
	_section_header(section, caption)
	return section

func _section_header(parent: Control, caption: String) -> HBoxContainer:
	var panel := PanelContainer.new()
	parent.add_child(panel)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#383838")
	style.set_corner_radius_all(3)
	style.set_content_margin(SIDE_LEFT, 8)
	style.set_content_margin(SIDE_RIGHT, 8)
	style.set_content_margin(SIDE_TOP, 4)
	style.set_content_margin(SIDE_BOTTOM, 4)
	panel.add_theme_stylebox_override("panel", style)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	panel.add_child(row)
	var label := Label.new()
	label.text = caption
	label.add_theme_color_override("font_color", Color.WHITE)
	label.add_theme_font_size_override("font_size", get_theme_default_font_size() + 1)
	row.add_child(label)
	return row

func show_message(message: String, error := true) -> void:
	import_message = message
	info_button.disabled = message.strip_edges().is_empty()
	info_button.tooltip_text = "No import details yet" if info_button.disabled else message
	notice.text = message if error else ""
	notice.visible = error and not message.is_empty()

func reset_session() -> void:
	task.cancel()
	if timer: timer.stop()
	if _preview_job: _preview_job.cancel()
	_preview_textures.clear()
	_preview_ready_key = ""
	_preview_work_key = ""
	_import_sets.clear()
	import_sets.clear()
	for options in import_channels.values(): options.clear()
	import_summary.text = ""
	_review_group_index = -1
	_source_set_key = ""
	_reassign_settings = null
	import_suggestions_button.hide()
	import_review.hide()
	import_picker.hide()
	picker.hide()
	info_dialog.hide()
	textures.clear()
	_texture_paths.clear()
	preview_view.reset()
	_draft_images.clear()
	title_edit.clear()
	color.color = Color.WHITE
	emission_color.color = Color.BLACK
	emission_strength.set_value_no_signal(1)
	emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	emission_intensity = Library.Source.Emission.REFERENCE_INTENSITY
	emission_blend.select(0)
	emission_blend.disabled = true
	roughness.set_value_no_signal(1)
	roughness_invert.set_pressed_no_signal(false)
	roughness_invert.disabled = true
	_roughness_edit_record = false
	metallic.set_value_no_signal(0)
	normal_strength.set_value_no_signal(1)
	height_depth.set_value_no_signal(Library.Source.HeightMap.DEFAULT_SCALE)
	height_invert.set_pressed_no_signal(false)
	use_parallax.set_pressed_no_signal(false)
	use_parallax.disabled = true
	for button in texture_labels.values():
		button.text = "Choose file…"
		button.tooltip_text = ""
	for selector in selectors.values(): selector.select(0)
	scale_x.set_value_no_signal(1)
	scale_y.set_value_no_signal(1)
	offset_x.set_value_no_signal(0)
	offset_y.set_value_no_signal(0)
	scale_link.button_pressed = true
	offset_link.button_pressed = false
	scale_link.rebase()
	offset_link.rebase()
	repeat_button.set_pressed_no_signal(true)
	texture_size.set_original(Vector2i.ZERO)
	texture_size.link.button_pressed = true
	preview.show_material(null)
	displacement_controls.load_settings({})
	zoom.set_zoom(1)
	preview_status.text = ""
	edit_path = ""
	source_path = ""
	save_path = ""
	_choosing_copy = false
	_copy_name_before = ""
	destination_picker.hide()
	_opened_name = ""
	picking = &""
	expected_hash = ""
	import_sources = PackedStringArray()
	_import_candidates = PackedStringArray()
	title = "New Material"
	ok_button_text = "Create"
	copy_button.hide()
	show_message("", false)
	_update_locations()
	if timer: timer.stop()

func open_new() -> void:
	reset_session()
	popup_centered(Vector2i(800, 650))

func open_material(choice: Dictionary, writable := true) -> void:
	reset_session()
	var path: String = choice.get("path", "")
	var result: Dictionary
	if not path.is_empty():
		result = Importer.import_material(path)
	else:
		result = {"ok": true, "material": Library.material_from_choice(choice), "labels": {}}
	popup_centered(Vector2i(800, 650))
	if not result.ok:
		show_message(result.message)
		return
	_populate_import(result)
	source_path = path
	_opened_name = title_edit.text
	if not path.is_empty() and writable:
		var resource := ResourceLoader.load(path, "Material", ResourceLoader.CACHE_MODE_IGNORE)
		var validation := Library.validate_settings(resource)
		if not validation.ok:
			title = "Material Copy"
			ok_button_text = "Save Copy"
			title_edit.text += " copy"
			show_message("This material uses unsupported settings. Save a supported copy instead. " + validation.message, false)
			_update_locations()
			return
		edit_path = path
		expected_hash = FileAccess.get_sha256(path)
		import_sources = resource.get_meta("gddraw_import_sources", PackedStringArray()) if resource else PackedStringArray()
		title = "Edit Material"
		ok_button_text = "Save Changes"
		copy_button.show()
		show_message("Saving updates the source material and scenes using it. Existing painted layers retain their material snapshots.", false)
	else:
		title = "Material Copy"
		ok_button_text = "Save Copy"
		title_edit.text += " copy"

	_update_locations()

func proposed_path() -> String:
	if not save_path.is_empty(): return save_path
	var stem := title_edit.text.strip_edges().validate_filename().trim_suffix(".")
	if stem.is_empty(): stem = "Material"
	if source_path.begins_with("res://") and not source_path.begins_with("res://addons/GDDraw/"):
		return source_path.get_base_dir().path_join(stem + ".tres")
	return default_folder.path_join(stem).path_join(stem + ".tres")

func _update_locations() -> void:
	if not location: return
	var origin := source_path if not source_path.is_empty() else (import_sources[0] if not import_sources.is_empty() else "")
	location.caption.text = "Location" if not source_path.is_empty() else "Source"
	location.show_path(origin, "Saving changes updates the source material and scenes using it. Painted layers retain their snapshots." if not edit_path.is_empty() else "")
	if source_path.is_empty() and import_sources.size() > 1:
		location.field.text = origin + " (+%d files)" % (import_sources.size() - 1)
		location.field.tooltip_text = "\n".join(import_sources)
	location.visible = not origin.is_empty()
	reassign_button.visible = not import_sources.is_empty() and not (import_sources.size() == 1 and import_sources[0].get_extension().to_lower() in ["tres", "res"] and not DirAccess.dir_exists_absolute(import_sources[0]))
	destination.visible = edit_path.is_empty()
	destination.show_path(proposed_path())

func _browse_destination() -> void:
	destination_picker.current_path = proposed_path()
	destination_picker.popup_centered_ratio(0.75)

func _preview_key() -> String:
	var key := str(texture_size.output_size()) + ":invert=" + str(roughness_invert.button_pressed)
	for channel in textures:
		key += str(channel) + str(textures[channel].get_instance_id())
	return key

func _refresh_material_preview() -> void:
	if not visible: return
	preview_view.set_channels(textures.keys())
	_update_channel_preview()
	if preview_view.selected_channel() != &"": return
	if task.busy():
		timer.start()
		return
	var key := _preview_key()
	if key == _preview_ready_key or textures.is_empty():
		_show_resolved_preview()
		return
	preview_status.text = "Updating preview…"
	if _preview_job:
		if key != _preview_work_key: _preview_job.cancel()
		return
	var draft := Library.capture(material(), _draft_images)
	if not draft.ok:
		preview_status.text = draft.message
		return
	var images: Dictionary = draft.images
	var requested := texture_size.output_size()
	_preview_job = Library.Job.new()
	_preview_work_key = key
	var invert := roughness_invert.button_pressed
	if _preview_job.start(func(job): return Importer.resize_preview_images(images, requested, job, draft.get("height_path", ""), invert)) != OK:
		_preview_job = null
		preview_status.text = "Could not prepare the preview."

func _show_resolved_preview() -> void:
	preview_view.set_channels(textures.keys())
	var value := material()
	for channel in textures:
		if _preview_textures.has(channel) and _preview_ready_key == _preview_key(): value.set(str(channel) + "_texture", _preview_textures[channel])
		elif channel == &"roughness" and roughness_invert.button_pressed:
			var pixels := Library.RoughnessMap.inverted(Importer.preview_image(textures[channel].get_image()))
			if pixels: value.roughness_texture = ImageTexture.create_from_image(pixels)
	preview.show_material(value)
	if preview_view.selected_channel() != &"":
		_update_channel_preview()
		return
	preview_status.text = ""

func _update_channel_preview() -> void:
	var channel := preview_view.selected_channel()
	if channel == &"" or not textures.has(channel): return
	# Resolve only the inspected map, with the same selectors, factors, inversion,
	# normal/height conversion, and output size used when saving the material.
	var value := material()
	Library.Displacement.attach(value, {})
	for other in Library.Source.CHANNELS:
		if other != channel: value.set(str(other) + "_texture", null)
	value.normal_enabled = channel == &"normal"
	value.ao_enabled = channel == &"ao"
	value.emission_enabled = channel == &"emission"
	var key := _preview_key() + str(channel) + var_to_str([color.color, roughness.value, metallic.value, normal_strength.value, height_depth.value, height_invert.button_pressed, emission_color.color, emission_strength.value, emission_operator])
	for selector in selectors.values(): key += str(selector.selected)
	var placement := {"scale": Vector2(scale_x.value, scale_y.value), "offset": Vector2(offset_x.value, offset_y.value), "repeat": repeat_button.button_pressed}
	preview_view.channel_view.set_placement(placement.scale, placement.offset, placement.repeat, channel in Library.Source.SCALAR_CHANNELS)
	if key == preview_view._wanted_key: return
	var draft := Library.capture(value, _draft_images)
	if not draft.ok:
		preview_status.text = draft.message
		return
	draft["texture_size"] = texture_size.output_size()
	preview_view.show_draft(draft, key)

func _process(_delta: float) -> void:
	if not _preview_job or _preview_job.running(): return
	var cancelled := _preview_job.cancelled()
	var result := _preview_job.finish()
	_preview_job = null
	if not visible: return
	if cancelled or _preview_work_key != _preview_key():
		if timer.is_stopped(): _refresh_material_preview()
		return
	if not result.ok:
		preview_status.text = result.message
		return
	_preview_textures.clear()
	for channel in result.images:
		_preview_textures[channel] = ImageTexture.create_from_image(result.images[channel])
		if channel == &"heightmap": Library.Displacement.Center.remember(_preview_textures[channel], result.images[channel])
	_preview_ready_key = _preview_work_key
	_show_resolved_preview()

func _exit_tree() -> void:
	if _preview_job:
		_preview_job.cancel()
		_preview_job.finish()
		_preview_job = null

func placement_pair(parent: Control, title_text: String, initial: float) -> Array[SpinBox]:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	parent.add_child(row)
	var label := Label.new()
	label.text = title_text
	label.custom_minimum_size.x = 52
	row.add_child(label)
	var values: Array[SpinBox] = []
	var link := preload("res://addons/GDDraw/gddraw_axis_link.gd").new()
	for axis in ["X", "Y"]:
		preload("res://addons/GDDraw/gddraw_axis_link.gd").add_axis_label(row, axis, link if axis == "Y" else null)
		var field := SpinBox.new()
		field.min_value = -1000
		field.max_value = 1000
		field.step = 0.01
		field.value = initial
		field.value_changed.connect(func(_value): _schedule())
		row.add_child(field)
		field.custom_minimum_size.x = 82
		field.get_line_edit().add_theme_constant_override("minimum_character_width", 3)
		values.append(field)
	link.bind_axes(values[0], values[1], title_text == "Scale")
	if title_text == "Scale": scale_link = link
	else: offset_link = link
	return values

func spin(description: String, minimum: float, maximum: float, step_value: float, initial: float) -> SpinBox:
	var field := SpinBox.new()
	field.tooltip_text = description
	field.custom_minimum_size.x = 82
	field.get_line_edit().add_theme_constant_override("minimum_character_width", 3)
	field.min_value = minimum
	field.max_value = maximum
	field.step = step_value
	field.value = initial
	field.value_changed.connect(func(_value): _schedule())
	return field

func _schedule() -> void:
	if preview_view: preview_view.set_channels(textures.keys())
	if timer and is_inside_tree() and visible: timer.start()

func _open_texture_picker(channel: StringName) -> void:
	picking = channel
	var candidates: Array = [_texture_paths.get(channel, "")]
	var texture: Texture2D = textures.get(channel)
	if texture: candidates.append(texture.resource_path)
	candidates.append_array(_texture_paths.values())
	candidates.append_array(Array(import_sources))
	candidates.append_array([source_path, edit_path, default_folder, "res://"])
	for candidate in candidates:
		var path := str(candidate).replace("\\", "/").get_slice("::", 0)
		if path.is_empty() or (not path.is_absolute_path() and not path.begins_with("res://") and not path.begins_with("user://")): continue
		path = ProjectSettings.globalize_path(path)
		var folder := path if DirAccess.dir_exists_absolute(path) else path.get_base_dir()
		if not DirAccess.dir_exists_absolute(folder): continue
		picker.current_file = ""
		picker.current_dir = folder
		break
	picker.popup_centered_ratio(0.7)

func _texture_selected(path: String) -> void:
	picker.hide()
	if task.busy(): return
	var resource: Resource
	if path.get_extension().to_lower() in Importer.IMAGE_EXTENSIONS:
		var channel := picking
		var group := {"name": "", "ignored": [], "unassigned": []}
		var assignments := {channel: {"path": path, "label": path.get_file(), "normal_convention": Importer.identify(path).normal_convention}}
		task.run(func(job): return Importer.decode_set(group, assignments, job), func(result):
			if not result.ok:
				show_message(result.message)
				return
			_draft_images[channel] = result.images[channel]
			_set_texture(channel, ImageTexture.create_from_image(result.previews[channel]), path)
			if channel == &"normal" and assignments[channel].normal_convention == "dx":
				show_message("DirectX normal converted to OpenGL (green channel flipped).", false)
		, "Loading Texture")
		return
	else:
		resource = ResourceLoader.load(ProjectSettings.localize_path(path))
	if not resource is Texture2D:
		show_message("Choose a supported Texture2D resource.")
		return
	if picking == &"normal":
		var image: Image = resource.get_image()
		if not image or image.is_empty():
			show_message("Could not read the normal texture.")
			return
		if image.is_compressed() and image.decompress() != OK:
			show_message("Could not decode the normal texture.")
			return
		var directx: bool = Importer.identify(path).normal_convention == "dx"
		if directx: resource = ImageTexture.create_from_image(Library.Source.NormalMap.convert_input(image, true))
		if directx: show_message("DirectX normal converted to OpenGL (green channel flipped).", false)
	_draft_images.erase(picking)
	_set_texture(picking, resource, path)

func _set_texture(channel: StringName, resource: Texture2D, path: String) -> void:
	textures[channel] = resource
	_texture_paths[channel] = path
	texture_labels[channel].text = path.get_file()
	texture_labels[channel].tooltip_text = path
	if channel == &"roughness":
		roughness.value = 1.0
		roughness_invert.disabled = false
		roughness_invert.set_pressed_no_signal(Importer.identify(path).roughness_invert)
		_roughness_edit_record = roughness_invert.button_pressed
		if roughness_invert.button_pressed: show_message("Smoothness map detected; Invert enabled for Roughness.", false)
	if channel == &"metallic": metallic.value = 1.0
	if channel == &"emission" and emission_color.color == Color.BLACK:
		emission_color.color = Color.WHITE
		emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
		emission_blend.select(0)
	if channel == &"heightmap": use_parallax.disabled = false
	_update_texture_size()
	_schedule()

func _update_texture_size() -> void:
	emission_blend.disabled = not textures.has(&"emission")
	var reference := Vector2i.ZERO
	var sizes: Array[Vector2i] = []
	for channel in textures:
		var dimensions: Vector2i = _draft_images[channel].get_size() if _draft_images.has(channel) else Vector2i(textures[channel].get_size())
		sizes.append(dimensions)
		if channel == &"albedo" or not textures.has(&"albedo") and dimensions.x * dimensions.y > reference.x * reference.y:
			reference = dimensions
	texture_size.set_original(reference, sizes.any(func(value): return value != reference))

func _build_import_dialogs() -> void:
	import_picker = FileDialog.new()
	import_picker.title = "Import Material"
	import_picker.access = FileDialog.ACCESS_FILESYSTEM
	import_picker.file_mode = FileDialog.FILE_MODE_OPEN_FILES
	import_picker.filters = PackedStringArray(["*.png,*.jpg,*.jpeg,*.webp,*.zip,*.blend,*.tres,*.res ; Material sources", "*.png,*.jpg,*.jpeg,*.webp ; Texture files", "*.zip ; Texture packs", "*.blend ; Packed Blender textures", "*.tres,*.res ; Godot materials"])
	import_picker.files_selected.connect(_import_files)
	add_child(import_picker)
	import_review = ConfirmationDialog.new()
	import_review.title = "Choose Material Textures"
	import_review.ok_button_text = "Use These Maps"
	import_review.dialog_hide_on_ok = false
	import_review.confirmed.connect(_accept_import_set)
	import_review.canceled.connect(_clear_import_review)
	add_child(import_review)
	var fields := VBoxContainer.new()
	fields.custom_minimum_size.x = 520
	import_review.add_child(fields)
	var label := Label.new()
	label.text = "Material / resolution"
	fields.add_child(label)
	import_sets = OptionButton.new()
	import_sets.fit_to_longest_item = false
	import_sets.item_selected.connect(_select_import_set)
	fields.add_child(import_sets)
	for channel in Library.Source.CHANNELS:
		var row := HBoxContainer.new()
		fields.add_child(row)
		var title_label := Label.new()
		title_label.text = Library.Source.channel_label(channel)
		title_label.custom_minimum_size.x = 90
		row.add_child(title_label)
		var options := OptionButton.new()
		options.fit_to_longest_item = false
		options.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(options)
		import_channels[channel] = options
		options.item_selected.connect(func(_index): _sync_import_suggestions())
	import_suggestions_button = Button.new()
	import_suggestions_button.text = "Use Suggested Maps"
	import_suggestions_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	import_suggestions_button.pressed.connect(_use_suggested_maps)
	import_suggestions_button.hide()
	fields.add_child(import_suggestions_button)
	import_summary = Label.new()
	import_summary.custom_minimum_size.x = 520
	import_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	fields.add_child(import_summary)

func _import_files(paths: PackedStringArray, reassign := false) -> void:
	# FileDialog emits selection before closing. Release its exclusive window
	# before opening import progress or the assignment review.
	import_picker.hide()
	if task.busy(): return
	_reassign_settings = material() if reassign else null
	_import_candidates = paths.duplicate()
	# Godot resources involve the renderer; raw file discovery is CPU-only.
	if paths.size() == 1 and paths[0].get_extension().to_lower() in ["tres", "res"]:
		_discovered(Importer.discover(paths))
	else:
		task.run(func(job): return Importer.discover(paths, job), func(result): _discovered(result, reassign), "Finding Material Textures")

func _discovered(result: Dictionary, reassign := false) -> void:
	if not result.ok:
		_clear_import_review()
		show_message(result.message)
		return
	if result.has("material"):
		_populate_import(result)
		return
	_import_sets = result.sets
	import_sets.clear()
	for group in _import_sets: import_sets.add_item(group.label)
	var selected := 0
	if reassign:
		for index in _import_sets.size():
			if _import_sets[index].identity.key == _source_set_key: selected = index
	import_sets.select(selected)
	_select_import_set(selected)
	var ambiguous: bool = _import_sets[selected].get("requires_review", false) or not _import_sets[selected].unassigned.is_empty()
	for maps in _import_sets[selected].maps.values(): ambiguous = ambiguous or maps.size() > 1
	if _import_sets.size() == 1 and not ambiguous and not reassign:
		_accept_import_set()
	else:
		import_review.popup_centered(Vector2i(580, 300))

func _select_import_set(index: int) -> void:
	if index < 0 or index >= _import_sets.size(): return
	_review_group_index = index
	var group: Dictionary = _import_sets[index]
	for channel in Library.Source.CHANNELS:
		var options: OptionButton = import_channels[channel]
		options.clear()
		options.add_item("No texture — use constant")
		var suggestions: Array = group.get("suggestions", {}).get(channel, [])
		var suggested_files: Array = suggestions.map(func(suggestion): return suggestion.file)
		var candidates: Array = []
		for file in group.maps[channel] + suggested_files + group.unassigned + group.get("candidates", []):
			if not candidates.has(file): candidates.append(file)
		for file in candidates:
			options.add_item(str(file.label) + (" (suggested)" if file in suggested_files else ""))
			options.set_item_metadata(options.item_count - 1, file)
			var tooltip := str(file.get("entry", file.path))
			for suggestion in suggestions:
				if suggestion.file == file: tooltip += "\nFrom " + str(suggestion.group) + "\n" + str(suggestion.reason)
			options.set_item_tooltip(options.item_count - 1, tooltip)
		options.select(1 if group.maps[channel].size() == 1 else 0)
		if _reassign_settings and group.identity.key == _source_set_key:
			if not textures.has(channel): options.select(0)
			else:
				for choice in range(1, options.item_count):
					if _same_import_texture(channel, options.get_item_metadata(choice)):
						options.select(choice)
						break
	import_summary.text = "Review assignments before importing. Duplicate or unclassified files require a choice. Unsupported maps: %d." % group.ignored.size()
	if group.has("import_note"): import_summary.text += "\n" + str(group.import_note)
	if group.has("grouping_note"): import_summary.text += "\n" + str(group.grouping_note)
	var suggested_channels := PackedStringArray()
	for channel in group.get("suggestions", {}): suggested_channels.append(Library.Source.channel_label(channel))
	if not suggested_channels.is_empty():
		import_summary.text += "\nAdditional matching maps found: " + ", ".join(suggested_channels) + ". Suggestions are not assigned automatically. Review the suggested dropdown entries before importing."
	if not group.ignored.is_empty(): import_summary.text += "\nSkipped: " + ", ".join(group.ignored)
	_sync_import_suggestions()

func _sync_import_suggestions() -> void:
	if _review_group_index < 0 or _review_group_index >= _import_sets.size():
		import_suggestions_button.hide()
		return
	var suggestions: Dictionary = _import_sets[_review_group_index].get("suggestions", {})
	import_suggestions_button.visible = not suggestions.is_empty()
	var can_apply := false
	for channel in suggestions:
		if suggestions[channel].size() == 1 and import_channels[channel].selected == 0: can_apply = true
	import_suggestions_button.disabled = not can_apply
	import_suggestions_button.tooltip_text = "Fill unassigned channels that have one suggested map. Existing choices stay unchanged; multiple candidates require a dropdown choice."

func _use_suggested_maps() -> void:
	if _review_group_index < 0 or _review_group_index >= _import_sets.size(): return
	var suggestions: Dictionary = _import_sets[_review_group_index].get("suggestions", {})
	for channel in suggestions:
		var options: OptionButton = import_channels[channel]
		if options.selected != 0 or suggestions[channel].size() != 1: continue
		for index in range(1, options.item_count):
			if options.get_item_metadata(index) == suggestions[channel][0].file:
				options.select(index)
				break
	_sync_import_suggestions()

func _accept_import_set() -> void:
	if task.busy() or _import_sets.is_empty(): return
	var assignments := {}
	for channel in Library.Source.CHANNELS:
		var options: OptionButton = import_channels[channel]
		if options.selected > 0: assignments[channel] = options.get_selected_metadata()
	var group: Dictionary = _import_sets[import_sets.selected]
	import_review.hide()
	task.run(func(job): return Importer.decode_set(group, assignments, job), func(result):
		if not result.ok:
			show_message(result.message)
			return
		var imported := Importer.materialize_set(result, true)
		if _reassign_settings: _retain_reassign_settings(imported, assignments)
		_populate_import(imported)
		_clear_import_review()
	, "Loading Material Textures")

func _same_import_texture(channel: StringName, file: Dictionary) -> bool:
	if not _texture_paths.has(channel) or Importer.Paths.path_key(_texture_paths[channel]) != Importer.Paths.path_key(file.path): return false
	return str(file.label) == texture_labels[channel].text if file.has("entry") or file.has("blend_image") else true

func _retain_reassign_settings(imported: Dictionary, assignments: Dictionary) -> void:
	# Reassignment changes maps; retain the user's name, placement, colors and
	# strengths. A newly added scalar/emission map still gets useful defaults.
	var incoming: StandardMaterial3D = imported.material
	var previous := _reassign_settings
	for property in ["resource_name", "albedo_color", "normal_scale", "heightmap_scale", "heightmap_flip_texture", "heightmap_deep_parallax", "heightmap_min_layers", "heightmap_max_layers", "uv1_scale", "uv1_offset", "texture_repeat"]:
		incoming.set(property, previous.get(property))
	for channel in [&"roughness", &"metallic"]:
		if previous.get(str(channel) + "_texture") or not assignments.has(channel): incoming.set(str(channel), previous.get(str(channel)))
	for channel in selectors:
		if assignments.has(channel) and _same_import_texture(channel, assignments[channel]):
			incoming.set(str(channel) + "_texture_channel", previous.get(str(channel) + "_texture_channel"))
	if assignments.has(&"roughness") and _same_import_texture(&"roughness", assignments[&"roughness"]):
		incoming.set_meta(Library.RoughnessMap.DRAFT_INVERT, roughness_invert.button_pressed)
	if previous.emission_enabled:
		incoming.emission_enabled = true
		for property in ["emission", "emission_energy_multiplier", "emission_operator"]: incoming.set(property, previous.get(property))
		if ProjectSettings.get_setting(Library.Source.Emission.PHYSICAL_UNITS, false): incoming.emission_intensity = previous.emission_intensity
	Library.Source.HeightMap.set_parallax(incoming, incoming.heightmap_texture != null and Library.Source.HeightMap.parallax_enabled(previous))
	Library.Displacement.attach(incoming, Library.Displacement.settings(previous))

func _clear_import_review() -> void:
	# Packed .blend candidates own encoded image bytes; release them after the
	# review instead of retaining a second copy alongside decoded draft images.
	_import_sets.clear()
	import_sets.clear()
	for options in import_channels.values(): options.clear()
	import_summary.text = ""
	_review_group_index = -1
	_reassign_settings = null
	import_suggestions_button.hide()

func _populate_import(result: Dictionary) -> void:
	# A replacement import owns a new preview, even in the same editor session.
	# Drain cancelled work normally, but never reuse its uploaded textures/key.
	if _preview_job: _preview_job.cancel()
	preview_view.clear_image()
	_preview_textures.clear()
	_preview_ready_key = ""
	_preview_work_key = ""
	if not _import_candidates.is_empty():
		import_sources = _import_candidates.duplicate()
		if edit_path.is_empty():
			source_path = ProjectSettings.localize_path(import_sources[0]) if import_sources.size() == 1 and import_sources[0].get_extension().to_lower() in ["res", "tres"] else ""
	texture_size.restore_original()
	var incoming: StandardMaterial3D = result.material
	var displacement := Library.Displacement.settings(incoming)
	displacement_controls.load_settings(displacement)
	if edit_path.is_empty(): title_edit.text = incoming.resource_name
	color.color = incoming.albedo_color
	emission_color.color = incoming.emission if incoming.emission_enabled else Color.BLACK
	emission_strength.set_value_no_signal(incoming.emission_energy_multiplier if incoming.emission_enabled else 1.0)
	emission_operator = incoming.emission_operator
	emission_intensity = incoming.emission_intensity
	emission_blend.select(emission_blend.get_item_index(emission_operator))
	roughness.set_value_no_signal(incoming.roughness)
	roughness_invert.set_pressed_no_signal(incoming.get_meta(Library.RoughnessMap.DRAFT_INVERT, false))
	_roughness_edit_record = roughness_invert.button_pressed
	metallic.set_value_no_signal(incoming.metallic)
	normal_strength.set_value_no_signal(incoming.normal_scale)
	height_depth.set_value_no_signal(incoming.heightmap_scale)
	height_invert.set_pressed_no_signal(incoming.heightmap_flip_texture)
	use_parallax.set_pressed_no_signal(Library.Source.HeightMap.parallax_enabled(incoming))
	textures.clear()
	_texture_paths = result.get("texture_paths", {}).duplicate()
	_source_set_key = str(result.get("set_key", ""))
	_draft_images = result.get("images", {})
	for channel in Library.Source.CHANNELS:
		var texture: Texture2D = incoming.get(str(channel) + "_texture")
		if channel in [&"normal", &"ao", &"emission"] and not incoming.get(str(channel) + "_enabled"): texture = null
		if channel == &"heightmap" and not Library.Source.HeightMap.has_height(incoming): texture = null
		var button: Button = texture_labels[channel]
		if texture:
			textures[channel] = texture
			button.text = str(result.labels.get(channel, "Imported texture"))
			button.tooltip_text = str(result.labels.get(channel, "Imported texture"))
		else:
			button.text = "Choose file…"
			button.tooltip_text = ""
		if channel in Library.Source.SCALAR_CHANNELS and channel != &"heightmap": selectors[channel].select(incoming.get(str(channel) + "_texture_channel"))
	scale_x.set_value_no_signal(incoming.uv1_scale.x)
	scale_y.set_value_no_signal(incoming.uv1_scale.y)
	offset_x.set_value_no_signal(incoming.uv1_offset.x)
	offset_y.set_value_no_signal(incoming.uv1_offset.y)
	scale_link.rebase()
	offset_link.rebase()
	repeat_button.set_pressed_no_signal(incoming.texture_repeat)
	_update_locations()
	show_message(str(result.get("message", "Imported material settings.")), false)
	_update_texture_size()
	# Display the new bounded import textures immediately. Full-size preparation
	# can finish later without leaving a blank or previous-material preview.
	var roughness_recipe: Dictionary = result.get("roughness_edit", {})
	if not roughness_recipe.is_empty():
		textures[&"roughness"] = roughness_recipe.texture
		_draft_images[&"roughness"] = roughness_recipe.texture.get_image()
		roughness_invert.set_pressed_no_signal(roughness_recipe.get("invert", false))
		roughness.set_value_no_signal(roughness_recipe.value)
		selectors[&"roughness"].select(roughness_recipe.channel)
		texture_labels[&"roughness"].text = str(roughness_recipe.get("label", "Roughness input"))
		texture_labels[&"roughness"].tooltip_text = texture_labels[&"roughness"].text
		_roughness_edit_record = true
	roughness_invert.disabled = not textures.has(&"roughness")
	var height_recipe: Dictionary = result.get("height_edit", {})
	if not height_recipe.is_empty():
		textures[&"heightmap"] = height_recipe.texture
		_draft_images[&"heightmap"] = height_recipe.texture.get_image()
		height_depth.set_value_no_signal(height_recipe.depth)
		height_invert.set_pressed_no_signal(height_recipe.get("invert", false))
		texture_labels[&"heightmap"].text = str(height_recipe.get("label", "Height input"))
		texture_labels[&"heightmap"].tooltip_text = texture_labels[&"heightmap"].text
	use_parallax.disabled = not textures.has(&"heightmap")
	_update_texture_size()
	_show_resolved_preview()
	_refresh_material_preview()

func material() -> StandardMaterial3D:
	var result := StandardMaterial3D.new()
	result.resource_name = title_edit.text.strip_edges()
	result.albedo_color = color.color
	result.emission_enabled = textures.has(&"emission") or emission_color.color != Color.BLACK
	result.emission = emission_color.color
	result.emission_energy_multiplier = emission_strength.value
	result.emission_operator = emission_operator if textures.has(&"emission") else BaseMaterial3D.EMISSION_OP_ADD
	if ProjectSettings.get_setting(Library.Source.Emission.PHYSICAL_UNITS, false): result.emission_intensity = emission_intensity
	result.roughness = roughness.value
	result.set_meta(Library.RoughnessMap.DRAFT_INVERT, roughness_invert.button_pressed)
	result.metallic = metallic.value
	result.normal_scale = normal_strength.value
	result.normal_enabled = textures.has(&"normal")
	result.ao_enabled = textures.has(&"ao")
	result.heightmap_enabled = textures.has(&"heightmap")
	result.heightmap_scale = height_depth.value
	result.heightmap_flip_texture = height_invert.button_pressed
	result.heightmap_deep_parallax = true
	result.heightmap_min_layers = 16
	result.heightmap_max_layers = 32
	for channel in textures: result.set(str(channel) + "_texture", textures[channel])
	Library.Source.HeightMap.set_parallax(result, use_parallax.button_pressed)
	for channel in selectors: result.set(str(channel) + "_texture_channel", selectors[channel].selected)
	result.uv1_scale = Vector3(scale_x.value, scale_y.value, 1)
	result.uv1_offset = Vector3(offset_x.value, offset_y.value, 0)
	result.texture_repeat = repeat_button.button_pressed
	if displacement_controls.toggle.button_pressed and Library.Source.HeightMap.has_height(result):
		Library.Displacement.attach(result, {"enabled": true, "amount": float(displacement_controls.amount.value), "midlevel": float(displacement_controls.midlevel.value), "preserve_edges": displacement_controls.preserve_edges.button_pressed, "edge_width": float(displacement_controls.edge_width.value) / 100.0, "center_displacement": displacement_controls.center_displacement.button_pressed})
	return result

func _create(as_copy := false) -> void:
	if task.busy(): return
	if _preview_job: _preview_job.cancel()
	var material_name := title_edit.text.strip_edges()
	if material_name.is_empty():
		show_message("Enter a material name.")
		return
	var draft := Library.capture(material(), _draft_images)
	if not draft.ok:
		show_message(draft.message)
		return
	draft["texture_size"] = texture_size.output_size()
	draft["roughness_record"] = _roughness_edit_record
	draft["roughness_label"] = texture_labels[&"roughness"].text
	draft["height_record"] = textures.has(&"heightmap")
	draft["height_label"] = texture_labels[&"heightmap"].text
	timer.stop()
	task.run(func(job): return Library.resolve_draft(draft, job), func(result):
		if not result.ok:
			show_message(result.message)
			return
		result["name"] = material_name
		result["edit_path"] = "" if as_copy else edit_path
		result["save_path"] = proposed_path() if (as_copy or edit_path.is_empty()) and (not source_path.is_empty() or not save_path.is_empty()) else ""
		result["expected_hash"] = expected_hash
		result["import_sources"] = import_sources.duplicate()
		created.emit(result)
	, "Preparing Material")
