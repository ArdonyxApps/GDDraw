@tool
extends Control
signal selected(index: int)
const Library := preload("res://addons/GDDraw/gddraw_material_library.gd")
const TILE_SIZES := [72, 104, 144]
const MAX_PENDING := 2
const MAX_CACHED := 64
var entries: Array[Dictionary] = []
var previewer: Object
var scroll: ScrollContainer
var mode := 1
var selected_index := -1
var cache := {}
var pending := {}
var generation := 0
var columns := 1
var tile := 104
var wanted: Array[int] = []
var missing := {}
var filter_text := ""
var visible_indices: Array[int] = []
var _slots := {}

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

func invalidate_preview(path: String) -> void:
	for i in range(entries.size()):
		if entries[i].get("path", "") == path:
			# Advance the generation so a queued result for the old file cannot
			# be accepted after invalidation. Existing thumbnails stay usable.
			generation += 1
			cache.erase(i)
			missing.erase(i)
	_refresh()

func _layout() -> void:
	tile = TILE_SIZES[mode]
	columns = maxi(1, int(size.x) / (tile + 8))
	custom_minimum_size.y = maxf(28, ceilf(float(visible_indices.size()) / columns) * (tile + 28))
	_refresh()

func _refresh() -> void:
	wanted.clear()
	if is_visible_in_tree() and scroll:
		var first := maxi(0, int(scroll.scroll_vertical) / (tile + 28) - 1) * columns
		var last := mini(visible_indices.size(), (int(scroll.scroll_vertical + scroll.size.y) / (tile + 28) + 2) * columns)
		for slot in range(first, last): wanted.append(visible_indices[slot])
	for i in cache.keys():
		if i not in wanted: cache.erase(i)
	queue_redraw()
	_pump()

func _pump() -> void:
	if not is_instance_valid(previewer): return
	for i in wanted:
		if pending.size() >= MAX_PENDING or cache.size() >= MAX_CACHED: break
		var token := "%d:%d" % [generation, i]
		if cache.has(i) or pending.has(token) or missing.has(i): continue
		pending[token] = true
		var data := {"generation": generation, "index": i, "token": token}
		if entries[i].has("path"):
			previewer.queue_resource_preview(entries[i].path, self, &"_preview_ready", data)
		else:
			previewer.queue_edited_resource_preview(Library.material_from_choice(entries[i]), self, &"_preview_ready", data)

func _preview_ready(_path: String, texture: Texture2D, _small: Texture2D, data: Variant) -> void:
	pending.erase(data.token)
	if data.generation == generation:
		if texture and data.index in wanted and cache.size() < MAX_CACHED: cache[data.index] = texture
		elif not texture: missing[data.index] = true
	queue_redraw()
	_pump()

func _draw() -> void:
	var font := get_theme_default_font()
	if visible_indices.is_empty() and not filter_text.is_empty():
		draw_string(font, Vector2(4, 20), "No matching materials", HORIZONTAL_ALIGNMENT_LEFT, size.x - 8, 12, get_theme_color("font_color", "Label"))
	for i in wanted:
		var slot: int = _slots[i]
		var origin := Vector2((slot % columns) * (tile + 8), (slot / columns) * (tile + 28))
		var rect := Rect2(origin, Vector2(tile, tile))
		draw_style_box(get_theme_stylebox("panel", "Panel"), rect)
		if cache.has(i): draw_texture_rect(cache[i], rect.grow(-4), false)
		else:
			var icon: Texture2D = preload("res://addons/GDDraw/icons/godot/StandardMaterial3D.svg")
			draw_texture_rect(icon, Rect2(origin + Vector2.ONE * tile * 0.25, Vector2.ONE * tile * 0.5), false, Color(1, 1, 1, 0.4))
		if i == selected_index: draw_rect(rect, get_theme_color("accent_color", "Editor") if has_theme_color("accent_color", "Editor") else Color("68a7ff"), false, 2)
		draw_string(font, origin + Vector2(2, tile + 17), str(entries[i].name), HORIZONTAL_ALIGNMENT_LEFT, tile - 4, 12, get_theme_color("font_color", "Label"))

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var col := int(event.position.x) / (tile + 8)
		var slot := int(event.position.y) / (tile + 28) * columns + col
		if col < columns and slot >= 0 and slot < visible_indices.size():
			grab_focus()
			selected.emit(visible_indices[slot])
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
			if scroll: scroll.scroll_vertical = (slot / columns) * (tile + 28)
			accept_event()

func _get_tooltip(at_position: Vector2) -> String:
	var col := int(at_position.x) / (tile + 8)
	var slot := int(at_position.y) / (tile + 28) * columns + col
	if col >= columns or slot < 0 or slot >= visible_indices.size(): return ""
	var index := visible_indices[slot]
	return str(entries[index].name) + "\n" + str(entries[index].get("path", "Built-in material"))
