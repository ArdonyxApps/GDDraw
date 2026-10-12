@tool
extends Control
signal selected(index: int)
signal context_requested(index: int, position: Vector2)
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
var wanted: Array[int] = []
var missing := {}
var filter_text := ""
var visible_indices: Array[int] = []
var _slots := {}
var _renderer: ThumbnailRenderer
var displacement_enabled := true

func _ready() -> void:
	if not previewer or previewer is EditorResourcePreview:
		_renderer = ThumbnailRenderer.new()
		_renderer.displacement_enabled = displacement_enabled
		add_child(_renderer)
		previewer = _renderer
	_refresh()

func _init() -> void:
	size_flags_horizontal = SIZE_EXPAND_FILL
	mouse_filter = MOUSE_FILTER_STOP
	focus_mode = FOCUS_ALL
	resized.connect(_layout)
	visibility_changed.connect(_refresh)

func set_entries(values: Array[Dictionary]) -> void:
	entries = values
	generation += 1
	cache.clear()
	_thumbnails.clear()
	missing.clear()
	selected_index = -1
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
	for token: String in pending:
		var index := int(token.get_slice(":", 1))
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
	columns = maxi(1, int(size.x) / (tile + 8))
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
		if cache.has(i) or pending.has(token) or missing.has(i): continue
		pending[token] = true
		var data := {"generation": generation, "index": i, "token": token, "shape": preview_shape, "lights": preview_lights, "displacement": displacement_enabled, "key": _view_key() + str(i)}
		if entries[i].has("path"):
			previewer.queue_resource_preview(entries[i].path, self, &"_preview_ready", data)
		else:
			previewer.queue_edited_resource_preview(Library.material_from_choice(entries[i]), self, &"_preview_ready", data)

func _preview_ready(_path: String, texture: Texture2D, _small: Texture2D, data: Variant) -> void:
	pending.erase(data.token)
	if data.generation == generation:
		if texture:
			_thumbnails[data.key] = texture
			cache[data.index] = texture
			_trim_cache()
		elif not texture: missing[data.index] = true
	queue_redraw()
	_pump()

func _draw() -> void:
	var font := get_theme_default_font()
	if visible_indices.is_empty() and not filter_text.is_empty():
		draw_string(font, Vector2(4, 20), "No matching materials", HORIZONTAL_ALIGNMENT_LEFT, size.x - 8, 12, get_theme_color("font_color", "Label"))
	for i in wanted:
		var slot: int = _slots[i]
		var origin := Vector2((slot % columns) * (tile + 8), (slot / columns) * (tile + 8))
		var rect := Rect2(origin, Vector2(tile, tile))
		draw_style_box(get_theme_stylebox("panel", "Panel"), rect)
		if cache.has(i): draw_texture_rect(cache[i], rect.grow(-4), false)
		else:
			var icon: Texture2D = preload("res://addons/GDDraw/icons/godot/StandardMaterial3D.svg")
			draw_texture_rect(icon, Rect2(origin + Vector2.ONE * tile * 0.25, Vector2.ONE * tile * 0.5), false, Color(1, 1, 1, 0.4))
		if i == selected_index: draw_rect(rect, get_theme_color("accent_color", "Editor") if has_theme_color("accent_color", "Editor") else Color("68a7ff"), false, 2)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		var col := int(event.position.x) / (tile + 8)
		var slot := int(event.position.y) / (tile + 8) * columns + col
		if col < columns and slot >= 0 and slot < visible_indices.size():
			grab_focus()
			if event.button_index == MOUSE_BUTTON_RIGHT:
				context_requested.emit(visible_indices[slot], get_screen_transform() * event.position)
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
	var col := int(at_position.x) / (tile + 8)
	var slot := int(at_position.y) / (tile + 8) * columns + col
	if col >= columns or slot < 0 or slot >= visible_indices.size(): return ""
	var index := visible_indices[slot]
	return str(entries[index].name) + "\n" + str(entries[index].get("path", "Built-in material"))
