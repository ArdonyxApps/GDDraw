@tool
extends RefCounted
## Material payload and standalone raster model. GDDrawLayerNode owns hierarchy
## metadata; its material payload owns source values, coverage and UV placement.

const Source := preload("res://addons/GDDraw/gddraw_material_source.gd")

var id := ""
var name := "Material"
var visible := true
var locked := false
var opacity := 1.0
var origin := Vector2i.ZERO
var uv_scale := Vector2.ONE
var uv_offset := Vector2.ZERO
var repeat_texture := true
var _source: Source
var _coverage: Image
var _coverage_fingerprint := ""
const COVERAGE_TILE := 256
var _coverage_tiles := PackedStringArray()
var _coverage_tile_kinds := PackedByteArray() # 0 empty, 1 full, 2 mixed.
var _coverage_uniform := -1


static func create(source: Source, coverage: Image):
	if not source or not source.is_valid() or not valid_coverage(coverage):
		return null
	var result = load("res://addons/GDDraw/gddraw_material_layer.gd").new()
	result._source = source
	result._coverage = coverage.duplicate()
	result._update_coverage_fingerprint(Rect2i(Vector2i.ZERO, coverage.get_size()))
	return result


static func valid_coverage(coverage: Image) -> bool:
	return coverage != null and not coverage.is_empty() and not coverage.is_compressed() \
		and coverage.get_format() == Image.FORMAT_R8 and not coverage.has_mipmaps() \
		and coverage.get_width() <= Source.MAX_DIMENSION and coverage.get_height() <= Source.MAX_DIMENSION


static func create_uniform(source: Source, size: Vector2i, value: int):
	if not source or not source.is_valid() or size.x <= 0 or size.y <= 0 or size.x > Source.MAX_DIMENSION or size.y > Source.MAX_DIMENSION or value not in [0, 255]: return null
	var result = load("res://addons/GDDraw/gddraw_material_layer.gd").new()
	result._source = source
	result._coverage = Image.create_empty(size.x, size.y, false, Image.FORMAT_R8)
	if value == 255: result._coverage.fill(Color.WHITE)
	result._update_coverage_fingerprint(Rect2i(Vector2i.ZERO, size), value)
	return result


func validated_copy():
	if not is_valid() or not Source.valid_unit(opacity): return null
	for value in [uv_scale, uv_offset]:
		if not value.is_finite() or absf(value.x) > 1000000 or absf(value.y) > 1000000: return null
	return copy()


func get_source() -> Source:
	return _source.resolved_source()

func loading_message() -> String:
	if not _source.loading_error().is_empty(): return "Material detail failed: " + _source.loading_error()
	return "Waiting for material detail to finish loading." if _source.is_loading() else ""


func is_valid() -> bool:
	return _source != null and _source.is_valid() and valid_coverage(_coverage)


func get_coverage_copy() -> Image:
	return _coverage.duplicate()


## Internal edits retain ownership while reusing the hash of unchanged pixels.
func copy(read_only_coverage := false):
	_ensure_coverage_tiles()
	var result = get_script().new()
	result._source = _source
	# Published masks are replaced, never edited in place. Read-only detail
	# snapshots may retain their image; editable/adopted copies still own pixels.
	result._coverage = _coverage if read_only_coverage else _coverage.duplicate()
	result._coverage_fingerprint = _coverage_fingerprint
	# Packed arrays share storage on assignment. Preview resizing and coverage
	# edits update this index, so even snapshots sharing read-only mask pixels
	# must own their metadata or they can erase tiles from another workspace.
	result._coverage_tiles = _coverage_tiles.duplicate()
	result._coverage_tile_kinds = _coverage_tile_kinds.duplicate()
	result._coverage_uniform = _coverage_uniform
	result.id = id
	result.name = name
	result.visible = visible
	result.locked = locked
	result.opacity = opacity
	result.origin = origin
	result.uv_scale = uv_scale
	result.uv_offset = uv_offset
	result.repeat_texture = repeat_texture
	return result


func with_coverage_patch(patch: Image, position: Vector2i):
	if locked or not valid_coverage(patch): return null
	var area := Rect2i(position, patch.get_size())
	if not Rect2i(Vector2i.ZERO, _coverage.get_size()).encloses(area): return null
	if _coverage.get_region(area).get_data() == patch.get_data(): return null
	var result = copy()
	result._coverage.blit_rect(patch, Rect2i(Vector2i.ZERO, patch.get_size()), position)
	result._update_coverage_fingerprint(area)
	return result


func get_bounds() -> Rect2i:
	return Rect2i(origin, _coverage.get_size())


func with_workspace_regions(workspace: Image, regions: Array[Rect2i]) -> Dictionary:
	if locked: return {}
	var result
	var changed: Array[Rect2i] = []
	for area in regions:
		var patch := preload("res://addons/GDDraw/gddraw_material_preview.gd").coverage(workspace.get_region(area))
		if _coverage.get_region(area).get_data() == patch.get_data(): continue
		if not result: result = copy()
		result._coverage.blit_rect(patch, Rect2i(Vector2i.ZERO, area.size), area.position)
		result._update_coverage_fingerprint(area)
		changed.append(area)
	return {"payload": result, "regions": changed} if result else {}


func get_coverage_region(document_region: Rect2i) -> Image:
	var intersection := document_region.intersection(get_bounds())
	return _coverage.get_region(Rect2i(intersection.position - origin, intersection.size)) if intersection.has_area() else null


func replace_source(source: Source) -> bool:
	if locked or not source or not source.is_valid() or source == _source:
		return false
	_source = source
	return true


func replace_coverage(coverage: Image) -> bool:
	if locked or not valid_coverage(coverage):
		return false
	if coverage.get_size() == _coverage.get_size() and coverage.get_data() == _coverage.get_data():
		return false
	_coverage = coverage.duplicate()
	_update_coverage_fingerprint(Rect2i(Vector2i.ZERO, coverage.get_size()))
	return true


## Content-addressed tiles keep equal masks equal across save/load and undo.
## Small coverage edits hash only touched tiles instead of the complete 4K mask.
func _update_coverage_fingerprint(area: Rect2i, uniform_value := -1) -> void:
	var size := _coverage.get_size()
	var columns := ceili(float(size.x) / COVERAGE_TILE)
	var rows := ceili(float(size.y) / COVERAGE_TILE)
	if _coverage_tiles.size() != columns * rows:
		_coverage_tiles.resize(columns * rows)
		_coverage_tile_kinds.resize(columns * rows)
		area = Rect2i(Vector2i.ZERO, size)
	var first := area.position / COVERAGE_TILE
	var last := (area.end - Vector2i.ONE) / COVERAGE_TILE
	var uniform_hashes := {}
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var rect := Rect2i(Vector2i(x, y) * COVERAGE_TILE, Vector2i.ONE * COVERAGE_TILE).intersection(Rect2i(Vector2i.ZERO, size))
			var bytes := _coverage.get_region(rect).get_data() if uniform_value < 0 else PackedByteArray()
			var kind := (0 if uniform_value == 0 else 1) if uniform_value >= 0 else (0 if bytes.count(0) == bytes.size() else (1 if bytes.count(255) == bytes.size() else 2))
			var index := y * columns + x
			_coverage_tile_kinds[index] = kind
			if kind == 2:
				_coverage_tiles[index] = Source.digest(bytes)
			else:
				var key := str(rect.size) + ":" + str(kind)
				if not uniform_hashes.has(key): uniform_hashes[key] = Source.digest(bytes if uniform_value < 0 else _coverage.get_region(rect).get_data())
				_coverage_tiles[index] = uniform_hashes[key]
	_coverage_uniform = 0 if _coverage_tile_kinds.count(0) == _coverage_tile_kinds.size() else (255 if _coverage_tile_kinds.count(1) == _coverage_tile_kinds.size() else -1)
	_coverage_fingerprint = "tiles1:" + Source.digest("|".join(_coverage_tiles).to_utf8_buffer())


func create_workspace() -> Image:
	_ensure_coverage_tiles()
	var size := _coverage.get_size()
	var result := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	if _coverage_uniform >= 0:
		result.fill(Color(1, 1, 1, _coverage_uniform / 255.0))
		return result
	result.fill(Color.TRANSPARENT)
	var columns := ceili(float(size.x) / COVERAGE_TILE)
	for index in _coverage_tiles.size():
		if _coverage_tile_kinds[index] == 0: continue
		var position := Vector2i(index % columns, index / columns) * COVERAGE_TILE
		var rect := Rect2i(position, Vector2i.ONE * COVERAGE_TILE).intersection(Rect2i(Vector2i.ZERO, size))
		var pixels := preload("res://addons/GDDraw/gddraw_material_preview.gd").workspace(_coverage.get_region(rect))
		result.blit_rect(pixels, Rect2i(Vector2i.ZERO, rect.size), position)
	return result


func get_fingerprint() -> String:
	_ensure_coverage_tiles()
	return "|".join([get_source().get_fingerprint(), str(_coverage.get_size()), _coverage_fingerprint,
		str(origin), JSON.stringify([uv_scale.x, uv_scale.y, uv_offset.x, uv_offset.y]), str(repeat_texture)])


func _ensure_coverage_tiles() -> void:
	# Tool-script reloads may leave pre-existing payloads without the new index.
	if _coverage_tiles.is_empty() and valid_coverage(_coverage):
		_update_coverage_fingerprint(Rect2i(Vector2i.ZERO, _coverage.get_size()))


func capture_state() -> Dictionary:
	# Sources are immutable; sharing them avoids copying all channel maps on
	# every mask edit. Coverage is mutable artwork and must be independently owned.
	return {
		"id": id, "name": name, "visible": visible, "locked": locked,
		"opacity": opacity, "origin": origin, "uv_scale": uv_scale,
		"uv_offset": uv_offset, "repeat_texture": repeat_texture,
		"source": _source, "coverage": _coverage.duplicate(),
	}


static func from_state(state: Dictionary):
	if not state.get("source") is Source or not state.get("coverage") is Image:
		return null
	if not Source.valid_unit(state.get("opacity", 1.0)):
		return null
	if not state.get("origin", Vector2i.ZERO) is Vector2i:
		return null
	for key in ["uv_scale", "uv_offset"]:
		var value: Variant = state.get(key, Vector2.ONE if key == "uv_scale" else Vector2.ZERO)
		if not value is Vector2 or not value.is_finite() or absf(value.x) > 1000000 or absf(value.y) > 1000000:
			return null
	var result = create(state.source, state.coverage)
	if not result:
		return null
	result.id = str(state.get("id", ""))
	result.name = str(state.get("name", "Material"))
	result.visible = bool(state.get("visible", true))
	result.locked = bool(state.get("locked", false))
	result.opacity = state.get("opacity", 1.0)
	result.origin = state.get("origin", Vector2i.ZERO)
	result.uv_scale = state.get("uv_scale", Vector2.ONE)
	result.uv_offset = state.get("uv_offset", Vector2.ZERO)
	result.repeat_texture = bool(state.get("repeat_texture", true))
	return result
