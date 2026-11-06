@tool
extends Control
signal selected(index: int)
signal context_requested(index: int, position: Vector2)
signal adjustments_requested(index: int)
const Library := preload("res://addons/GDDraw/gddraw_material_library.gd")
const ThumbnailRenderer := preload("res://addons/GDDraw/gddraw_material_thumbnail_renderer.gd")
const TILE_SIZES := [72, 104, 144]
const MAX_PENDING := 2
const MAX_CACHED := 64
var entries: Array[Dictionary] = []
var previewer: Object
var scroll: ScrollContainer
var mode := 1
var selected_index := -1
var cache := {}
var _thumbnails := {} # LRU shared across display variants, at most 64 x 192² RGBA.
var preview_shape := 0
var preview_lights := 1
var pending := {}
var generation := 0
var columns := 1
var tile := 104
var content_left := 0.0
var wanted: Array[int] = []
var missing := {}
var filter_text := ""
var visible_indices: Array[int] = []
var _slots := {}
var _renderer: ThumbnailRenderer
var displacement_enabled := true
var _entry_ids: Array[String] = []
var _tints := {}
var _tint_versions := {}
var _adjustments := {}
var _changed_values := {}
var _surface_overrides := {}
var _badge_style := StyleBoxFlat.new()

func get_adjustments(index: int) -> Dictionary:
	return _adjustments.get(_entry_ids[index], {}).duplicate() if index >= 0 and index < _entry_ids.size() else {}

func set_adjustments(index: int, settings: Dictionary, changed: PackedStringArray) -> void:
	if index < 0 or index >= _entry_ids.size(): return
	var identity := _entry_ids[index]
	var previous: Dictionary = _adjustments.get(identity, {})
	var labels_changed: bool = _changed_values.get(identity, PackedStringArray()) != changed
	var tint: Color = settings.get("tint", Color.WHITE)
	var visual_changed := previous != ({} if changed.is_empty() else settings) or get_albedo_tint(index) != tint
	if changed.is_empty():
		_adjustments.erase(identity)
		_changed_values.erase(identity)
	else:
		_adjustments[identity] = settings.duplicate()
		_changed_values[identity] = changed
	_tints[identity] = tint
	if visual_changed:
		_tint_versions[identity] = int(_tint_versions.get(identity, 0)) + 1
		cache.erase(index)
		missing.erase(index)
		for key: String in _thumbnails.keys():
			if int(key.get_slice(":", 3)) == index: _thumbnails.erase(key)
		_refresh()
	elif labels_changed: queue_redraw()

func is_adjusted(index: int) -> bool:
	return index >= 0 and index < _entry_ids.size() and (get_albedo_tint(index) != Color.WHITE or _changed_values.has(_entry_ids[index]) or _surface_overrides.has(_entry_ids[index]))

func set_surface_override(index: int, disabled: bool) -> void:
	if index < 0 or index >= _entry_ids.size(): return
	if _surface_overrides.has(_entry_ids[index]) == disabled: return
	if disabled: _surface_overrides[_entry_ids[index]] = true
	else: _surface_overrides.erase(_entry_ids[index])
	queue_redraw()

func clear_surface_overrides() -> void:
	_surface_overrides.clear()
	queue_redraw()

func adjustment_button_rect(index: int) -> Rect2:
	var slot: int = _slots.get(index, -1)
	return Rect2(Vector2(content_left + (slot % columns) * (tile + 8) + tile - 28, (slot / columns) * (tile + 8) + 4), Vector2(24, 24)) if slot >= 0 else Rect2()

static func entry_id(entry: Dictionary) -> String:
	return "file:" + str(entry.path) if entry.has("path") else "source:" + entry.source.get_fingerprint()

func get_albedo_tint(index: int) -> Color:
	return _tints.get(_entry_ids[index], Color.WHITE) if index >= 0 and index < _entry_ids.size() else Color.WHITE

func set_albedo_tint(index: int, tint: Color) -> void:
	if index < 0 or index >= _entry_ids.size() or get_albedo_tint(index) == tint: return
	var identity := _entry_ids[index]
	_tints[identity] = tint
	_tint_versions[identity] = int(_tint_versions.get(identity, 0)) + 1
	cache.erase(index)
	missing.erase(index)
	for key: String in _thumbnails.keys():
		if int(key.get_slice(":", 3)) == index: _thumbnails.erase(key)
	_refresh()

func _ready() -> void:
	if not previewer or previewer is EditorResourcePreview:
		_renderer = ThumbnailRenderer.new()
		_renderer.displacement_enabled = displacement_enabled
		add_child(_renderer)
		previewer = _renderer
	_refresh()

func _init() -> void:
	_badge_style.bg_color = Color("#292929")
	_badge_style.set_corner_radius_all(4)
	size_flags_horizontal = SIZE_EXPAND_FILL
	mouse_filter = MOUSE_FILTER_STOP
	focus_mode = FOCUS_ALL
	resized.connect(_layout)
	visibility_changed.connect(_refresh)

func set_entries(values: Array[Dictionary], preserve_cache := false) -> void:
	var old_ids := _entry_ids.duplicate()
	var selected_id: String = old_ids[selected_index] if selected_index >= 0 and selected_index < old_ids.size() else ""
	entries = values.duplicate()
	_entry_ids.clear()
	for entry in entries: _entry_ids.append(entry_id(entry))
	if preserve_cache:
		var retained := {}
		var retained_missing := {}
		for key: String in _thumbnails:
			var old_index := int(key.get_slice(":", 3))
			var index := _entry_ids.find(old_ids[old_index]) if old_index < old_ids.size() else -1
			if index >= 0 and not entries[index].get("missing", false):
				retained[key.substr(0, key.rfind(":") + 1) + str(index)] = _thumbnails[key]
		for old_index in missing:
			var index := _entry_ids.find(old_ids[old_index]) if old_index < old_ids.size() else -1
			if index >= 0 and entries[index].get("missing", false): retained_missing[index] = true
		_thumbnails = retained
		missing = retained_missing
		_restore_view_cache()
	else:
		generation += 1
		cache.clear()
		_thumbnails.clear()
		missing.clear()
	for identity in _tints.keys():
		if identity not in _entry_ids:
			_tints.erase(identity)
			_tint_versions.erase(identity)
			_adjustments.erase(identity)
			_changed_values.erase(identity)
			_surface_overrides.erase(identity)
	selected_index = _entry_ids.find(selected_id)
	_filter_entries()
	_layout()

func set_filter(value: String) -> void:
	var normalized := value.strip_edges().to_lower()
	if normalized == filter_text: return
	filter_text = normalized
	_filter_entries()
	if scroll: scroll.scroll_vertical = 0
	_layout()

func _filter_entries() -> void:
	visible_indices.clear()
	_slots.clear()
	for i in range(entries.size()):
		if filter_text.is_empty() or str(entries[i].name).to_lower().contains(filter_text):
			_slots[i] = visible_indices.size()
			visible_indices.append(i)

func set_mode(value: int) -> void:
	mode = clampi(value, 0, 2)
	_layout()

func set_displacement_enabled(value: bool) -> void:
	if displacement_enabled == value: return
	displacement_enabled = value
	if _renderer: _renderer.displacement_enabled = value
	# Old in-flight callbacks still release their slots, but cannot repopulate
	# the cache with a thumbnail from the previous display mode.
	generation += 1
	_restore_view_cache()
	missing.clear()
	_refresh()

func set_preview_options(shape: int, lights: int) -> void:
	if preview_shape == shape and preview_lights == lights: return
	preview_shape = clampi(shape, 0, 3)
	preview_lights = clampi(lights, 0, 3)
	generation += 1
	_restore_view_cache()
	missing.clear()
	_refresh()

func _view_key() -> String:
	return "%d:%d:%s:" % [preview_shape, preview_lights, displacement_enabled]

func preview_indices() -> Array[int]:
	# Dependency invalidation only needs retained or requested thumbnails, even
	# when the list is hidden. Avoid scanning an entire large library on import.
	var indices: Array[int] = wanted.duplicate()
	for key: String in _thumbnails:
		var index := int(key.get_slice(":", 3))
		if index not in indices: indices.append(index)
	for data in pending.values():
		var index := _entry_ids.find(data.identity)
		if index >= 0 and index < entries.size() and index not in indices: indices.append(index)
	return indices

func _restore_view_cache() -> void:
	cache.clear()
	for key: String in _thumbnails:
		if key.begins_with(_view_key()): cache[int(key.get_slice(":", 3))] = _thumbnails[key]

func _touch(key: String) -> void:
	if not _thumbnails.has(key): return
	var texture: Texture2D = _thumbnails[key]
	_thumbnails.erase(key)
	_thumbnails[key] = texture

func _trim_cache() -> void:
	while _thumbnails.size() > MAX_CACHED:
		var victim: String = _thumbnails.keys()[0]
		for key: String in _thumbnails:
			if not key.begins_with(_view_key()) or int(key.get_slice(":", 3)) not in wanted:
				victim = key
				break
		_thumbnails.erase(victim)
	for i in cache.keys():
		if not _thumbnails.has(_view_key() + str(i)): cache.erase(i)

func invalidate_preview(path: String) -> void:
	for i in range(entries.size()):
		if entries[i].get("path", "") == path:
			# Advance the generation so a queued result for the old file cannot
			# be accepted after invalidation. Existing thumbnails stay usable.
			generation += 1
			cache.erase(i)
			for key: String in _thumbnails.keys():
				if int(key.get_slice(":", 3)) == i: _thumbnails.erase(key)
			missing.erase(i)
	_refresh()

func _layout() -> void:
	tile = TILE_SIZES[mode]
	columns = maxi(1, int(size.x + 8) / (tile + 8))
	var occupied_columns := mini(columns, visible_indices.size())
	content_left = maxf(0.0, (size.x - (occupied_columns * (tile + 8) - 8)) * 0.5)
	custom_minimum_size.y = maxf(28, ceilf(float(visible_indices.size()) / columns) * (tile + 8))
	_refresh()

func _refresh() -> void:
	wanted.clear()
	if is_visible_in_tree() and scroll:
		var first := maxi(0, int(scroll.scroll_vertical) / (tile + 8) - 1) * columns
		var last := mini(visible_indices.size(), (int(scroll.scroll_vertical + scroll.size.y) / (tile + 8) + 2) * columns)
		for slot in range(first, mini(last, first + MAX_CACHED)): wanted.append(visible_indices[slot])
	for i in wanted: _touch(_view_key() + str(i))
	queue_redraw()
	_pump()

func _pump() -> void:
	if not is_instance_valid(previewer): return
	for i in wanted:
		if pending.size() >= MAX_PENDING: break
		var token := "%d:%d" % [generation, i]
		var identity := _entry_ids[i]
		var version: int = _tint_versions.get(identity, 0)
		var queued := pending.values().any(func(data): return data.identity == identity and data.generation == generation and data.get("tint_version", 0) == version)
		if cache.has(i) or queued or pending.has(token) or missing.has(i): continue
		if entries[i].get("missing", false):
			missing[i] = true
			continue
		var data := {"generation": generation, "index": i, "token": token, "shape": preview_shape, "lights": preview_lights, "displacement": displacement_enabled, "key": _view_key() + str(i)}
		data["identity"] = identity
		data["tint_version"] = version
		data["albedo_tint"] = get_albedo_tint(i)
		data["adjustments"] = get_adjustments(i)
		pending[token] = data
		if entries[i].has("path"):
			previewer.queue_resource_preview(entries[i].path, self, &"_preview_ready", data)
		else:
			previewer.queue_edited_resource_preview(Library.material_from_choice(entries[i]), self, &"_preview_ready", data)

func _preview_ready(_path: String, texture: Texture2D, _small: Texture2D, data: Variant) -> void:
	pending.erase(data.token)
	var index := _entry_ids.find(data.identity)
	if data.generation == generation and index >= 0 and data.get("tint_version", 0) == _tint_versions.get(data.identity, 0):
		if texture:
			var key: String = data.key.substr(0, data.key.rfind(":") + 1) + str(index)
			_thumbnails[key] = texture
			cache[index] = texture
			_trim_cache()
		elif not texture: missing[index] = true
	queue_redraw()
	_pump()

func _draw() -> void:
	var font := get_theme_default_font()
	if entries.is_empty():
		draw_string(font, Vector2(4, 20), "Use + to create or import a material.", HORIZONTAL_ALIGNMENT_CENTER, size.x - 8, 12, get_theme_color("font_color", "Label"))
	if visible_indices.is_empty() and not filter_text.is_empty():
		draw_string(font, Vector2(4, 20), "No matching materials", HORIZONTAL_ALIGNMENT_LEFT, size.x - 8, 12, get_theme_color("font_color", "Label"))
	for i in wanted:
		var slot: int = _slots[i]
		var origin := Vector2(content_left + (slot % columns) * (tile + 8), (slot / columns) * (tile + 8))
		var rect := Rect2(origin, Vector2(tile, tile))
		# Match the dropdown surface so tiles stand out from the surrounding panel.
		draw_style_box(get_theme_stylebox("normal", "OptionButton"), rect)
		if cache.has(i): draw_texture_rect(cache[i], rect.grow(-4), false)
		else:
			var icon: Texture2D = preload("res://addons/GDDraw/icons/godot/StandardMaterial3D.svg")
			draw_texture_rect(icon, Rect2(origin + Vector2.ONE * tile * 0.25, Vector2.ONE * tile * 0.5), false, Color(1, 1, 1, 0.4))
		if i == selected_index: draw_rect(rect, get_theme_color("accent_color", "Editor") if has_theme_color("accent_color", "Editor") else Color("68a7ff"), false, 2)
		if is_adjusted(i):
			var badge := adjustment_button_rect(i)
			draw_style_box(_badge_style, badge)
			draw_texture_rect(preload("res://addons/GDDraw/icons/settings/settings_1.svg"), badge.grow(-3), false)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		if event.position.x < content_left: return
		var col := int(event.position.x - content_left) / (tile + 8)
		var slot := int(event.position.y) / (tile + 8) * columns + col
		if col < columns and slot >= 0 and slot < visible_indices.size():
			grab_focus()
			if event.button_index == MOUSE_BUTTON_RIGHT:
				context_requested.emit(visible_indices[slot], get_screen_transform() * event.position)
			elif event.double_click or (is_adjusted(visible_indices[slot]) and adjustment_button_rect(visible_indices[slot]).has_point(event.position)): adjustments_requested.emit(visible_indices[slot])
			else: selected.emit(visible_indices[slot])
			accept_event()
	elif event is InputEventKey and event.pressed:
		var delta := 0
		match event.keycode:
			KEY_LEFT: delta = -1
			KEY_RIGHT: delta = 1
			KEY_UP: delta = -columns
			KEY_DOWN: delta = columns
		if delta != 0 and not visible_indices.is_empty():
			var current: int = _slots.get(selected_index, -1)
			var slot := clampi(current + delta, 0, visible_indices.size() - 1) if current >= 0 else 0
			selected.emit(visible_indices[slot])
			if scroll: scroll.scroll_vertical = (slot / columns) * (tile + 8)
			accept_event()

func _get_tooltip(at_position: Vector2) -> String:
	if at_position.x < content_left: return ""
	var col := int(at_position.x - content_left) / (tile + 8)
	var slot := int(at_position.y) / (tile + 8) * columns + col
	if col >= columns or slot < 0 or slot >= visible_indices.size(): return ""
	var index := visible_indices[slot]
	var text := str(entries[index].name) + "\n" + str(entries[index].get("path", "Built-in material"))
	if is_adjusted(index):
		var changed: PackedStringArray = _changed_values.get(_entry_ids[index], PackedStringArray()).duplicate()
		if get_albedo_tint(index) != Color.WHITE and "Albedo tint" not in changed: changed.append("Albedo tint")
		if _surface_overrides.has(_entry_ids[index]): changed.append("Displacement disabled on current surface")
		text += "\nAdjusted: " + ", ".join(changed) + ". Click the gear for quick adjustments."
	return text
