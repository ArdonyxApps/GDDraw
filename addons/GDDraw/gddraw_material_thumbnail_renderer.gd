@tool
extends Node
## One shared, consistently lit sphere. The grid owns the bounded thumbnail cache.
const Sphere := preload("res://addons/GDDraw/gddraw_material_sphere.gd")
var requests: Array[Dictionary] = []
var _current := {}
var _sphere: Sphere
var _frames := 0
var displacement_enabled := true

func _enter_tree() -> void:
	# PanelHost temporarily removes/reparents the panel during layout changes.
	# _ready only runs once, but this connection is needed after every re-entry.
	RenderingServer.frame_post_draw.connect(_frame_drawn)
	if _frames > 0: _frames = 3

func _ready() -> void:
	_sphere = Sphere.new()
	_sphere.hide()
	_sphere.viewport.size = Vector2i(192, 192)
	_sphere.viewport.transparent_bg = true
	add_child(_sphere)

func queue_resource_preview(path: String, receiver: Object, method: StringName, data: Variant) -> void:
	requests.append({"path": path, "receiver": weakref(receiver), "method": method, "data": data})

func queue_edited_resource_preview(material: Resource, receiver: Object, method: StringName, data: Variant) -> void:
	requests.append({"path": "", "material": material, "receiver": weakref(receiver), "method": method, "data": data})

func _process(_delta: float) -> void:
	if not _sphere: return
	if _frames > 0:
		# Visibility changes while parking the panel can disable the viewport.
		_sphere.viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		return
	if _current.is_empty():
		if requests.is_empty(): return
		_current = requests.pop_front()
		if not _current.receiver.get_ref():
			_current = {}
			return
		if _current.has("material"):
			_render_material(_current.material)
			return
		var error := ResourceLoader.load_threaded_request(_current.path, "Material", false, ResourceLoader.CACHE_MODE_IGNORE)
		if error != OK and ResourceLoader.load_threaded_get_status(_current.path) == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			_complete(null)
			return
	if _current.is_empty() or _frames > 0: return
	var status := ResourceLoader.load_threaded_get_status(_current.path)
	if status == ResourceLoader.THREAD_LOAD_LOADED:
		_render_material(ResourceLoader.load_threaded_get(_current.path))
	elif status != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		_complete(null)

func _render_material(material: Resource) -> void:
	material = Sphere.Displacement.standard(material)
	if not material is StandardMaterial3D or DisplayServer.get_name() == "headless":
		_complete(null)
		return
	var tint: Color = _current.data.get("albedo_tint", Color.WHITE)
	var adjustments: Dictionary = _current.data.get("adjustments", {})
	if tint != Color.WHITE or not adjustments.is_empty():
		material = material.duplicate()
		material.albedo_color = preload("res://addons/GDDraw/gddraw_albedo_tint.gd").color(material.albedo_color, tint, false)
		if adjustments.has("parallax"): Sphere.Displacement.HeightMap.set_parallax(material, adjustments.parallax)
		if adjustments.has("scale"): material.uv1_scale = Vector3(adjustments.scale.x, adjustments.scale.y, 1)
		if adjustments.has("offset"): material.uv1_offset = Vector3(adjustments.offset.x, adjustments.offset.y, 0)
		if adjustments.has("repeat"): material.texture_repeat = adjustments.repeat
	_sphere.set_preview_options(_current.data.get("shape", 0), _current.data.get("lights", 1))
	_sphere.show_material(material)
	_sphere.set_displacement_visible(_current.data.get("displacement", displacement_enabled))
	# Allow sky lighting and the new material to settle before taking an owned image.
	_frames = 3
	_sphere.viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS

func _frame_drawn() -> void:
	if _frames <= 0: return
	_frames -= 1
	if _frames != 0: return
	var pixels := _sphere.viewport.get_texture().get_image()
	_complete(ImageTexture.create_from_image(pixels) if pixels and not pixels.is_empty() else null)

func _complete(texture: Texture2D) -> void:
	var request := _current
	_current = {}
	_frames = 0
	_sphere.show_material(null)
	_sphere.viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var receiver: Object = request.receiver.get_ref()
	if receiver: receiver.call_deferred(request.method, request.path, texture, null, request.data)

func _exit_tree() -> void:
	if RenderingServer.frame_post_draw.is_connected(_frame_drawn):
		RenderingServer.frame_post_draw.disconnect(_frame_drawn)
	# Keep queued and in-flight requests across reparenting. Dropping them would
	# leave the grid waiting forever for callbacks, exhausting its pending slots.
