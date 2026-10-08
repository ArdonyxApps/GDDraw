@tool
extends ConfirmationDialog
signal created(choice: Dictionary)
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
var copy_button: Button
var edit_path := ""
var _opened_name := ""
var expected_hash := ""
var import_sources := PackedStringArray()
var _import_candidates := PackedStringArray()
const Importer := preload("res://addons/GDDraw/gddraw_material_import.gd")
var title_edit: LineEdit
var color: ColorPickerButton
var roughness: SpinBox
var metallic: SpinBox
var normal_strength: SpinBox
var height_depth: SpinBox
var height_invert: CheckBox
var scale_x: SpinBox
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
var _import_sets: Array = []

func _init() -> void:
	task = Task.new()
	add_child(task)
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
	import_button.tooltip_text = "Import textures, a ZIP texture pack, or a Godot material"
	import_button.pressed.connect(func(): import_picker.popup_centered_ratio(0.75))
	header.add_child(import_button)
	var fields_scroll := ScrollContainer.new()
	fields_scroll.custom_minimum_size.y = 190
	fields_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	fields_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(fields_scroll)
	var fields := VBoxContainer.new()
	fields.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fields_scroll.add_child(fields)
	var section_header := HBoxContainer.new()
	section_header.add_theme_constant_override("separation", 6)
	fields.add_child(section_header)
	var channel_label := Label.new()
	channel_label.text = "Channels"
	section_header.add_child(channel_label)
	info_button = Button.new()
	info_button.text = "ⓘ"
	info_button.flat = true
	info_button.custom_minimum_size = Vector2(28, 28)
	info_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	info_button.add_theme_font_size_override("font_size", 24)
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
	for channel in Library.Source.CHANNELS:
		var row := HBoxContainer.new()
		fields.add_child(row)
		var label := Label.new()
		label.text = Library.Source.channel_label(channel)
		label.custom_minimum_size.x = 96
		row.add_child(label)
		var file_row := HBoxContainer.new()
		file_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(file_row)
		var button := Button.new()
		button.text = "Choose file…"
		button.clip_text = true
		button.custom_minimum_size.x = 140
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(func():
			picking = channel
			picker.popup_centered_ratio(0.7))
		file_row.add_child(button)
		texture_labels[channel] = button
		var clear := Button.new()
		clear.text = "×"
		clear.tooltip_text = "Clear " + str(channel) + " texture"
		clear.pressed.connect(func():
			textures.erase(channel)
			_draft_images.erase(channel)
			button.text = "Choose file…"
			button.tooltip_text = ""
			_update_texture_size()
			_schedule())
		file_row.add_child(clear)
		var controls := HBoxContainer.new()
		controls.custom_minimum_size.x = 262
		row.add_child(controls)
		if channel in Library.Source.SCALAR_CHANNELS and channel != &"heightmap":
			var selector := OptionButton.new()
			for caption in ["Red", "Green", "Blue", "Alpha", "Grayscale"]: selector.add_item(caption)
			selector.tooltip_text = "Source texture component"
			selector.item_selected.connect(func(_index): _schedule())
			controls.add_child(selector)
			selectors[channel] = selector
		match channel:
			&"albedo":
				color = ColorPickerButton.new()
				color.color = Color.WHITE
				color.edit_alpha = false
				color.custom_minimum_size = Vector2(72, 28)
				color.tooltip_text = "Albedo color / texture tint"
				color.color_changed.connect(func(_value): _schedule())
				controls.add_child(color)
			&"roughness": roughness = spin(controls, "Value", 0, 1, 0.01, 1)
			&"metallic": metallic = spin(controls, "Value", 0, 1, 0.01, 0)
			&"normal": normal_strength = spin(controls, "Strength", 0, 1, 0.01, 1)
			&"heightmap":
				height_depth = spin(controls, "Depth", 0, 16, 0.1, Library.Source.HeightMap.DEFAULT_SCALE)
				height_depth.tooltip_text = "Height-map strength; displacement Amount sets geometry distance."
				height_invert = CheckBox.new()
				height_invert.text = "Invert"
				height_invert.toggled.connect(func(_value): _schedule())
				controls.add_child(height_invert)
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
	preview = Sphere.new()
	preview.custom_minimum_size = Vector2(0, 180)
	preview.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	displacement_controls = preload("res://addons/GDDraw/gddraw_displacement_controls.gd").new()
	displacement_controls.creation_mode = true
	displacement_controls.bind_preview(preview)
	_section(fields, "Displacement").add_child(displacement_controls)
	preview_surface = PanelContainer.new()
	column.add_child(preview_surface)
	set_preview_background(Color(0.30, 0.30, 0.30))
	var preview_content := VBoxContainer.new()
	preview_surface.add_child(preview_content)
	var preview_bar := HBoxContainer.new()
	preview_content.add_child(preview_bar)
	preview_status = Label.new()
	preview_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_status.clip_text = true
	preview_bar.add_child(preview_status)
	preview_content.add_child(preview)
	var zoom_row := HBoxContainer.new()
	zoom_row.alignment = BoxContainer.ALIGNMENT_END
	preview_content.add_child(zoom_row)
	zoom = preload("res://addons/GDDraw/gddraw_material_zoom.gd").new()
	zoom.changed.connect(preview.set_zoom)
	zoom_row.add_child(zoom)
	notice = Label.new()
	notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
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
			if title_edit.text.strip_edges() == _opened_name: title_edit.text += " copy"
			_create(true))
	confirmed.connect(_create)
	about_to_popup.connect(func():
		_update_texture_size()
		_refresh_material_preview())
	visibility_changed.connect(func():
		if not visible: reset_session())
	reset_session()

func set_preview_background(background: Color) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.set_content_margin_all(8)
	preview_surface.add_theme_stylebox_override("panel", style)

func _section(parent: Control, caption: String) -> VBoxContainer:
	var section := VBoxContainer.new()
	parent.add_child(HSeparator.new())
	parent.add_child(section)
	var label := Label.new()
	label.text = caption
	section.add_child(label)
	return section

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
	import_review.hide()
	import_picker.hide()
	picker.hide()
	info_dialog.hide()
	textures.clear()
	_draft_images.clear()
	title_edit.clear()
	color.color = Color.WHITE
	roughness.set_value_no_signal(1)
	metallic.set_value_no_signal(0)
	normal_strength.set_value_no_signal(1)
	height_depth.set_value_no_signal(Library.Source.HeightMap.DEFAULT_SCALE)
	height_invert.set_pressed_no_signal(false)
	for button in texture_labels.values():
		button.text = "Choose file…"
		button.tooltip_text = ""
	for selector in selectors.values(): selector.select(0)
	scale_x.set_value_no_signal(1)
	scale_y.set_value_no_signal(1)
	offset_x.set_value_no_signal(0)
	offset_y.set_value_no_signal(0)
	repeat_button.set_pressed_no_signal(true)
	texture_size.set_original(Vector2i.ZERO)
	texture_size.link.button_pressed = true
	displacement_controls.toggle.set_pressed_no_signal(false)
	displacement_controls.amount.set_value_no_signal(Library.Displacement.DEFAULT_AMOUNT)
	displacement_controls.midlevel.set_value_no_signal(1)
	displacement_controls.preserve_edges.set_pressed_no_signal(false)
	displacement_controls.center_displacement.set_pressed_no_signal(false)
	displacement_controls.edge_width.set_value_no_signal(3.0)
	preview.show_material(null)
	displacement_controls._changed()
	zoom.set_zoom(1)
	preview_status.text = "Preview"
	edit_path = ""
	_opened_name = ""
	picking = &""
	expected_hash = ""
	import_sources = PackedStringArray()
	_import_candidates = PackedStringArray()
	title = "New Material"
	ok_button_text = "Create"
	copy_button.hide()
	show_message("", false)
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
	_opened_name = title_edit.text
	if not path.is_empty() and writable:
		var resource := ResourceLoader.load(path, "Material", ResourceLoader.CACHE_MODE_IGNORE)
		var validation := Library.validate_settings(resource)
		if not validation.ok:
			title = "Material Copy"
			title_edit.text += " copy"
			show_message("This material uses unsupported settings. Save a supported copy instead. " + validation.message, false)
			return
		edit_path = path
		expected_hash = FileAccess.get_sha256(path)
		import_sources = resource.get_meta("gddraw_import_sources", PackedStringArray()) if resource else PackedStringArray()
		title = "Edit Material"
		ok_button_text = "Save Changes"
		copy_button.show()
		show_message("Saving updates this library material. Existing painted layers retain their material snapshots.", false)
	else:
		title = "Material Copy"
		title_edit.text += " copy"

func _preview_key() -> String:
	var key := str(texture_size.output_size())
	for channel in textures:
		key += str(channel) + str(textures[channel].get_instance_id())
	return key

func _refresh_material_preview() -> void:
	if not visible: return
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
	if _preview_job.start(func(job): return Importer.resize_preview_images(images, requested, job, draft.get("height_path", ""))) != OK:
		_preview_job = null
		preview_status.text = "Could not prepare the preview."

func _show_resolved_preview() -> void:
	var value := material()
	for channel in textures:
		if _preview_textures.has(channel): value.set(str(channel) + "_texture", _preview_textures[channel])
	preview.show_material(value)
	var requested := texture_size.output_size()
	preview_status.text = "Preview: Original" if requested == Vector2i.ZERO else "Preview: %d × %d" % [requested.x, requested.y]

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
	parent.add_child(row)
	var label := Label.new()
	label.text = title_text
	label.custom_minimum_size.x = 52
	row.add_child(label)
	var values: Array[SpinBox] = []
	for axis in ["X", "Y"]:
		var field := spin(row, axis, -1000, 1000, 0.01, initial)
		field.custom_minimum_size.x = 82
		field.get_line_edit().add_theme_constant_override("minimum_character_width", 3)
		values.append(field)
	return values

func spin(parent: Control, label: String, minimum: float, maximum: float, step_value: float, initial: float) -> SpinBox:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var text := Label.new()
	text.text = label
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(text)
	var field := SpinBox.new()
	field.min_value = minimum
	field.max_value = maximum
	field.step = step_value
	field.value = initial
	field.value_changed.connect(func(_value): _schedule())
	row.add_child(field)
	return field

func _schedule() -> void:
	if timer and is_inside_tree() and visible: timer.start()

func _texture_selected(path: String) -> void:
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
	texture_labels[channel].text = path.get_file()
	texture_labels[channel].tooltip_text = path
	if channel == &"roughness": roughness.value = 1.0
	if channel == &"metallic": metallic.value = 1.0
	_update_texture_size()
	_schedule()

func _update_texture_size() -> void:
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
	import_picker.filters = PackedStringArray(["*.png,*.jpg,*.jpeg,*.webp,*.zip,*.tres,*.res ; Material sources", "*.png,*.jpg,*.jpeg,*.webp ; Texture files", "*.zip ; Texture packs", "*.tres,*.res ; Godot materials"])
	import_picker.files_selected.connect(_import_files)
	add_child(import_picker)
	import_review = ConfirmationDialog.new()
	import_review.title = "Choose Material Textures"
	import_review.ok_button_text = "Use These Maps"
	import_review.dialog_hide_on_ok = false
	import_review.confirmed.connect(_accept_import_set)
	import_review.canceled.connect(func(): _import_sets.clear())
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
	import_summary = Label.new()
	import_summary.custom_minimum_size.x = 520
	import_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	fields.add_child(import_summary)

func _import_files(paths: PackedStringArray) -> void:
	if task.busy(): return
	_import_candidates = paths.duplicate()
	# Godot resources involve the renderer; raw file discovery is CPU-only.
	if paths.size() == 1 and paths[0].get_extension().to_lower() in ["tres", "res"]:
		_discovered(Importer.discover(paths))
	else:
		task.run(func(_job): return Importer.discover(paths), _discovered, "Finding Material Textures")

func _discovered(result: Dictionary) -> void:
	if not result.ok:
		show_message(result.message)
		return
	if result.has("material"):
		_populate_import(result)
		return
	_import_sets = result.sets
	import_sets.clear()
	for group in _import_sets: import_sets.add_item(group.label)
	_select_import_set(0)
	var ambiguous: bool = not _import_sets[0].unassigned.is_empty()
	for maps in _import_sets[0].maps.values(): ambiguous = ambiguous or maps.size() > 1
	if _import_sets.size() == 1 and not ambiguous:
		_accept_import_set()
	else:
		import_review.popup_centered(Vector2i(580, 300))

func _select_import_set(index: int) -> void:
	if index < 0 or index >= _import_sets.size(): return
	var group: Dictionary = _import_sets[index]
	for channel in Library.Source.CHANNELS:
		var options: OptionButton = import_channels[channel]
		options.clear()
		options.add_item("No texture — use constant")
		var candidates: Array = []
		for file in group.maps[channel] + group.unassigned + group.get("candidates", []):
			if not candidates.has(file): candidates.append(file)
		for file in candidates:
			options.add_item(file.label)
			options.set_item_metadata(options.item_count - 1, file)
			options.set_item_tooltip(options.item_count - 1, str(file.get("entry", file.path)))
		options.select(1 if group.maps[channel].size() == 1 else 0)
	import_summary.text = "Review assignments before importing. Duplicate or unclassified files require a choice. Unsupported maps: %d." % group.ignored.size()
	if not group.ignored.is_empty(): import_summary.text += "\nSkipped: " + ", ".join(group.ignored)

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
		_populate_import(Importer.materialize_set(result, true))
		_import_sets.clear()
	, "Loading Material Textures")

func _populate_import(result: Dictionary) -> void:
	if not _import_candidates.is_empty(): import_sources = _import_candidates.duplicate()
	texture_size.restore_original()
	var incoming: StandardMaterial3D = result.material
	var displacement := Library.Displacement.settings(incoming)
	displacement_controls.toggle.set_pressed_no_signal(not displacement.is_empty())
	displacement_controls.amount.set_value_no_signal(displacement.get("amount", Library.Displacement.DEFAULT_AMOUNT))
	displacement_controls.midlevel.set_value_no_signal(displacement.get("midlevel", 1.0))
	displacement_controls.preserve_edges.set_pressed_no_signal(displacement.get("preserve_edges", false))
	displacement_controls.center_displacement.set_pressed_no_signal(displacement.get("center_displacement", false))
	displacement_controls.edge_width.set_value_no_signal(displacement.get("edge_width", 0.03) * 100.0)
	displacement_controls._changed()
	if edit_path.is_empty(): title_edit.text = incoming.resource_name
	color.color = incoming.albedo_color
	roughness.set_value_no_signal(incoming.roughness)
	metallic.set_value_no_signal(incoming.metallic)
	normal_strength.set_value_no_signal(incoming.normal_scale)
	height_depth.set_value_no_signal(incoming.heightmap_scale)
	height_invert.set_pressed_no_signal(incoming.heightmap_flip_texture)
	textures.clear()
	_draft_images = result.get("images", {})
	for channel in Library.Source.CHANNELS:
		var texture: Texture2D = incoming.get(str(channel) + "_texture")
		if channel in [&"normal", &"ao", &"heightmap"] and not incoming.get(str(channel) + "_enabled"): texture = null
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
	repeat_button.set_pressed_no_signal(incoming.texture_repeat)
	show_message(str(result.get("message", "Imported material settings.")), false)
	_update_texture_size()
	_refresh_material_preview()

func material() -> StandardMaterial3D:
	var result := StandardMaterial3D.new()
	result.resource_name = title_edit.text.strip_edges()
	result.albedo_color = color.color
	result.roughness = roughness.value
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
	for channel in selectors: result.set(str(channel) + "_texture_channel", selectors[channel].selected)
	result.uv1_scale = Vector3(scale_x.value, scale_y.value, 1)
	result.uv1_offset = Vector3(offset_x.value, offset_y.value, 0)
	result.texture_repeat = repeat_button.button_pressed
	if displacement_controls.toggle.button_pressed and result.heightmap_enabled:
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
	timer.stop()
	task.run(func(job): return Library.resolve_draft(draft, job), func(result):
		if not result.ok:
			show_message(result.message)
			return
		result["name"] = material_name
		result["edit_path"] = "" if as_copy else edit_path
		result["expected_hash"] = expected_hash
		result["import_sources"] = import_sources.duplicate()
		created.emit(result)
	, "Preparing Material")
