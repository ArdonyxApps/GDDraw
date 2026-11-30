@tool
extends Control
## Inspection navigation only; placement is applied independently in the shader.
signal view_changed(value: float)
const MIN_ZOOM := 0.005
const MAX_ZOOM := 64.0
var texture: Texture2D:
	set(value):
		var changed_size := texture == null or value == null or texture.get_size() != value.get_size()
		texture = value
		if changed_size: fit_view()
		queue_redraw()
var zoom_factor := 1.0
var pan_offset := Vector2.ZERO
var move_enabled := false
var _dragging := false
var _fitted := true

func _init() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	tooltip_text = "Scroll to zoom at the cursor. Middle-drag to pan, or enable Move and left-drag."
	var shader := Shader.new()
	shader.code = """shader_type canvas_item;
uniform vec2 uv_scale = vec2(1.0);
uniform vec2 uv_offset = vec2(0.0);
uniform bool repeat_texture = true;
uniform bool grayscale = false;
void fragment() {
	vec2 uv = UV * uv_scale + uv_offset;
	uv = repeat_texture ? fract(uv) : clamp(uv, vec2(0.0), vec2(1.0));
	vec4 sampled = texture(TEXTURE, uv);
	COLOR = grayscale ? vec4(vec3(sampled.r), 1.0) : sampled;
}
"""
	material = ShaderMaterial.new()
	material.shader = shader
	resized.connect(func():
		if _fitted: fit_view()
		else: queue_redraw())
	visibility_changed.connect(func():
		if not is_visible_in_tree(): _dragging = false)

func set_placement(scale: Vector2, offset: Vector2, repeat_texture: bool, scalar: bool) -> void:
	material.set_shader_parameter("uv_scale", scale)
	material.set_shader_parameter("uv_offset", offset)
	material.set_shader_parameter("repeat_texture", repeat_texture)
	material.set_shader_parameter("grayscale", scalar)

func image_rect() -> Rect2:
	if not texture: return Rect2()
	var dimensions := texture.get_size() * zoom_factor
	return Rect2((size - dimensions) * 0.5 + pan_offset, dimensions)

func _draw() -> void:
	if texture: draw_texture_rect(texture, image_rect(), false)

func fit_view() -> void:
	_fitted = true
	pan_offset = Vector2.ZERO
	if texture and size.x > 16 and size.y > 16:
		var available := (size - Vector2(16, 16)) / texture.get_size()
		zoom_factor = clampf(minf(available.x, available.y), MIN_ZOOM, MAX_ZOOM)
	queue_redraw()
	view_changed.emit(zoom_factor)

func actual_size() -> void:
	pan_offset = Vector2.ZERO
	set_zoom(1.0)

func set_zoom(value: float, anchor := Vector2(-1, -1)) -> void:
	if anchor.x < 0: anchor = size * 0.5
	var next := clampf(value, MIN_ZOOM, MAX_ZOOM)
	pan_offset = (pan_offset + size * 0.5 - anchor) * next / zoom_factor + anchor - size * 0.5
	zoom_factor = next
	_fitted = false
	queue_redraw()
	view_changed.emit(zoom_factor)

func set_move(enabled: bool) -> void:
	move_enabled = enabled
	_dragging = false
	mouse_default_cursor_shape = Control.CURSOR_DRAG if enabled else Control.CURSOR_ARROW

func _gui_input(event: InputEvent) -> void:
	if not texture: return
	if event is InputEventMouseButton:
		if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			set_zoom(zoom_factor * (1.25 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 0.8), event.position)
			accept_event()
		elif event.button_index == MOUSE_BUTTON_MIDDLE or (move_enabled and event.button_index == MOUSE_BUTTON_LEFT):
			_dragging = event.pressed
			accept_event()
	elif event is InputEventMouseMotion and _dragging:
		pan_offset += event.relative
		_fitted = false
		queue_redraw()
		accept_event()
