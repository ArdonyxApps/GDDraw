@tool
extends ConfirmationDialog
signal created(choice: Dictionary)
const Library := preload("res://addons/GDDraw/gddraw_material_library.gd")
const Sphere := preload("res://addons/GDDraw/gddraw_material_sphere.gd")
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
var notice: Label
var picker: FileDialog
var textures := {}
var texture_labels := {}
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
	title = "New Material"
	ok_button_text = "Create"
	dialog_hide_on_ok = false
	min_size = Vector2i(680, 500)
	var column := VBoxContainer.new()
	add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	title_edit = LineEdit.new()
	title_edit.placeholder_text = "Material name"
	title_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_edit)
	import_button = Button.new()
	import_button.text = "Import…"
	import_button.tooltip_text = "Import textures, a ZIP texture pack, or a Godot material"
	import_button.pressed.connect(func(): import_picker.popup_centered_ratio(0.75))
	header.add_child(import_button)
	var layout := HBoxContainer.new()
	layout.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(layout)
	var fields := VBoxContainer.new()
	fields.custom_minimum_size.x = 320
	var fields_scroll := ScrollContainer.new()
	fields_scroll.custom_minimum_size.x = 360
	fields_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	layout.add_child(fields_scroll)
	fields.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fields_scroll.add_child(fields)
	var color_row := HBoxContainer.new()
	fields.add_child(color_row)
	var color_label := Label.new()
	color_label.text = "Albedo color"
	color_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	color_row.add_child(color_label)
	color = ColorPickerButton.new()
	color.color = Color.WHITE
	color.edit_alpha = false
	color.custom_minimum_size = Vector2(90, 28)
	color_row.add_child(color)
	color.tooltip_text = "Albedo color / texture tint"
	color.color_changed.connect(func(_value): _schedule())
	roughness = spin(fields, "Roughness", 0, 1, 0.01, 1)
	metallic = spin(fields, "Metallic", 0, 1, 0.01, 0)
	normal_strength = spin(fields, "Normal strength", 0, 1, 0.01, 1)
	height_depth = spin(fields, "Height depth", 0, 16, 0.1, Library.Source.HeightMap.DEFAULT_SCALE)
	height_depth.tooltip_text = "Parallax depth; 0 is flat. Height does not change mesh geometry."
	height_invert = CheckBox.new()
	height_invert.text = "Invert height"
	height_invert.tooltip_text = "Enable for depth maps where white marks recesses."
	height_invert.toggled.connect(func(_value): _schedule())
	fields.add_child(height_invert)
	for channel in Library.Source.CHANNELS:
		var row := HBoxContainer.new()
		fields.add_child(row)
		var button := Button.new()
		button.text = Library.Source.channel_label(channel) + " texture…"
		button.clip_text = true
		button.custom_minimum_size.x = 180
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(func():
			picking = channel
			picker.popup_centered_ratio(0.7))
		row.add_child(button)
		texture_labels[channel] = button
		var clear := Button.new()
		clear.text = "×"
		clear.tooltip_text = "Clear " + str(channel) + " texture"
		clear.pressed.connect(func():
			textures.erase(channel)
			button.text = Library.Source.channel_label(channel) + " texture…"
			button.tooltip_text = ""
			_schedule())
		row.add_child(clear)
		if channel in Library.Source.SCALAR_CHANNELS and channel != &"heightmap":
			var selector := OptionButton.new()
			for label in ["Red", "Green", "Blue", "Alpha", "Grayscale"]: selector.add_item(label)
			selector.tooltip_text = "Texture channel"
			selector.item_selected.connect(func(_index): _schedule())
			row.add_child(selector)
			selectors[channel] = selector
	var scale_pair := placement_pair(fields, "Scale", 1)
	scale_x = scale_pair[0]
	scale_y = scale_pair[1]
	var offset_pair := placement_pair(fields, "Offset", 0)
	offset_x = offset_pair[0]
	offset_y = offset_pair[1]
	repeat_button = CheckBox.new()
	repeat_button.text = "Repeat texture"
	repeat_button.button_pressed = true
	repeat_button.toggled.connect(func(_value): _schedule())
	fields.add_child(repeat_button)
	notice = Label.new()
	# Give wrapping a stable width before Window computes its initial minimum.
	# Otherwise the first layout can expand the dialog to one line per word.
	notice.custom_minimum_size.x = 320
	notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fields.add_child(notice)
	preview = Sphere.new()
	layout.add_child(preview)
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
	timer.timeout.connect(func(): preview.show_material(material()))
	add_child(timer)
	confirmed.connect(_create)
	about_to_popup.connect(func():
		notice.text = "Import a texture set or Godot material, or choose maps manually. Create saves a new material folder containing the .tres and its textures."
		preview.show_material(material()))
	visibility_changed.connect(func():
		if not visible:
			timer.stop()
			_import_sets.clear()
			import_review.hide()
			preview.show_material(null))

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
	var resource: Resource
	if path.get_extension().to_lower() in Importer.IMAGE_EXTENSIONS:
		var result := Importer.load_texture({"path": path, "label": path.get_file()})
		if not result.ok:
			notice.text = result.message
			return
		resource = result.texture
	else:
		resource = ResourceLoader.load(ProjectSettings.localize_path(path))
	if not resource is Texture2D:
		notice.text = "Choose a supported Texture2D resource."
		return
	if picking == &"normal":
		var image: Image = resource.get_image()
		if not image or image.is_empty():
			notice.text = "Could not read the normal texture."
			return
		if image.is_compressed() and image.decompress() != OK:
			notice.text = "Could not decode the normal texture."
			return
		var directx: bool = Importer.identify(path).normal_convention == "dx"
		if directx: resource = ImageTexture.create_from_image(Library.Source.NormalMap.convert_input(image, true))
		if directx: notice.text = "DirectX normal converted to OpenGL (green channel flipped)."
	textures[picking] = resource
	texture_labels[picking].text = Library.Source.channel_label(picking) + ": " + path.get_file()
	texture_labels[picking].tooltip_text = path
	if picking == &"roughness": roughness.value = 1.0
	if picking == &"metallic": metallic.value = 1.0
	_schedule()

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
	var result := Importer.discover(paths)
	if not result.ok:
		notice.text = result.message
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
		for file in group.maps[channel] + group.unassigned:
			options.add_item(file.label)
			options.set_item_metadata(options.item_count - 1, file)
			options.set_item_tooltip(options.item_count - 1, str(file.get("entry", file.path)))
		options.select(1 if group.maps[channel].size() == 1 else 0)
	import_summary.text = "Review assignments before importing. Duplicate or unclassified files require a choice. Unsupported maps: %d." % group.ignored.size()

func _accept_import_set() -> void:
	if _import_sets.is_empty(): return
	var assignments := {}
	for channel in Library.Source.CHANNELS:
		var options: OptionButton = import_channels[channel]
		if options.selected > 0: assignments[channel] = options.get_selected_metadata()
	var result := Importer.load_set(_import_sets[import_sets.selected], assignments)
	if not result.ok:
		notice.text = result.message
		import_summary.text = result.message
		return
	_populate_import(result)
	import_review.hide()
	_import_sets.clear()

func _populate_import(result: Dictionary) -> void:
	var incoming: StandardMaterial3D = result.material
	title_edit.text = incoming.resource_name
	color.color = incoming.albedo_color
	roughness.set_value_no_signal(incoming.roughness)
	metallic.set_value_no_signal(incoming.metallic)
	normal_strength.set_value_no_signal(incoming.normal_scale)
	height_depth.set_value_no_signal(incoming.heightmap_scale)
	height_invert.set_pressed_no_signal(incoming.heightmap_flip_texture)
	textures.clear()
	for channel in Library.Source.CHANNELS:
		var texture: Texture2D = incoming.get(str(channel) + "_texture")
		if channel in [&"normal", &"ao", &"heightmap"] and not incoming.get(str(channel) + "_enabled"): texture = null
		var button: Button = texture_labels[channel]
		if texture:
			textures[channel] = texture
			button.text = Library.Source.channel_label(channel) + ": " + str(result.labels.get(channel, "Imported texture"))
			button.tooltip_text = str(result.labels.get(channel, "Imported texture"))
		else:
			button.text = Library.Source.channel_label(channel) + " texture…"
			button.tooltip_text = ""
		if channel in Library.Source.SCALAR_CHANNELS and channel != &"heightmap": selectors[channel].select(incoming.get(str(channel) + "_texture_channel"))
	scale_x.set_value_no_signal(incoming.uv1_scale.x)
	scale_y.set_value_no_signal(incoming.uv1_scale.y)
	offset_x.set_value_no_signal(incoming.uv1_offset.x)
	offset_y.set_value_no_signal(incoming.uv1_offset.y)
	repeat_button.set_pressed_no_signal(incoming.texture_repeat)
	notice.text = str(result.get("message", "")) + "\nReview the preview and assignments, then Create to save a new material folder."
	preview.show_material(material())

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
	return result

func _create() -> void:
	if title_edit.text.strip_edges().is_empty():
		notice.text = "Enter a material name."
		return
	var result := Library.resolve(material())
	if not result.ok:
		notice.text = result.message
		return
	result["name"] = title_edit.text.strip_edges()
	created.emit(result)
