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


static func create(source: Source, coverage: Image):
	if not source or not source.is_valid() or not valid_coverage(coverage):
		return null
	var result = load("res://addons/GDDraw/gddraw_material_layer.gd").new()
	result._source = source
	result._coverage = coverage.duplicate()
	result._coverage_fingerprint = Source.digest(coverage.get_data())
	return result


static func valid_coverage(coverage: Image) -> bool:
	return coverage != null and not coverage.is_empty() and not coverage.is_compressed() \
		and coverage.get_format() == Image.FORMAT_R8 and not coverage.has_mipmaps() \
		and coverage.get_width() <= Source.MAX_DIMENSION and coverage.get_height() <= Source.MAX_DIMENSION


func get_source() -> Source:
	return _source


func is_valid() -> bool:
	return _source != null and _source.is_valid() and valid_coverage(_coverage)


func get_coverage_copy() -> Image:
	return _coverage.duplicate()


## Internal edits retain ownership while reusing the hash of unchanged pixels.
func copy():
	var result = get_script().new()
	result._source = _source
	result._coverage = _coverage.duplicate()
	result._coverage_fingerprint = _coverage_fingerprint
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
	result._coverage_fingerprint = Source.digest(result._coverage.get_data())
	return result


func get_bounds() -> Rect2i:
	return Rect2i(origin, _coverage.get_size())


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
	_coverage_fingerprint = Source.digest(coverage.get_data())
	return true


func get_fingerprint() -> String:
	return "|".join([_source.get_fingerprint(), str(_coverage.get_size()), _coverage_fingerprint,
		str(origin), JSON.stringify([uv_scale.x, uv_scale.y, uv_offset.x, uv_offset.y]), str(repeat_texture)])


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
