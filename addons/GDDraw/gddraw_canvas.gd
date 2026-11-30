@tool
class_name GDDrawCanvasControl
extends Control

const StrokeCoverage := preload("res://addons/GDDraw/gddraw_stroke_coverage.gd")
const ToolLimits := preload("res://addons/GDDraw/gddraw_tool_limits.gd")
const PointerInput := preload("res://addons/GDDraw/gddraw_pointer_input.gd")

signal stroke_committed(previous_image: Image)
signal drawing_gesture_finished()
var prepare_drawing_layer: Callable
var material_fill_requested: Callable
var material_coverage_mode := false
var material_paint_mode := false
var material_source_loading := false
var material_strength := 1.0
var material_fill_reference: Image
var material_dirty_rect := Rect2i()
var material_preview_dirty_rect := Rect2i()
var material_dirty_tiles := {}
var material_preview_dirty_tiles := {}
var material_external_history := false
var _stroke_uses_tiles := false
var _stroke_start_tiles := {}
var _wrapped_brush_key := ""
var _wrapped_brush_samples := PackedVector2Array()
var _wrapped_brush_coverage := PackedFloat64Array()
var material_texture_repeat := false
var _uv_stroke_repeat := false
signal canvas_size_changed(size: Vector2i)
signal view_changed(zoom_percent: int)
signal color_picked(color: Color, pixel: Vector2i)
signal selection_committed(selection_rect: Rect2i)
signal selection_cleared()
signal floating_selection_committed()
signal floating_selection_canceled()
signal image_drop_requested(data: Variant)
signal image_changed(image: Image)
signal hover_uv_changed(uv: Vector2, has_hover: bool)
signal text_draft_started()
signal text_layer_commit_requested(payload: Dictionary)
signal text_draft_finished(committed: bool)
signal gradient_draft_changed
signal gradient_gesture_started
signal gradient_stops_changed
signal gradient_layer_commit_requested(payload: Dictionary)
signal gradient_gesture_finished
signal gradient_interaction_started
signal text_draft_copied(as_image: bool)

enum ToolMode {
	BRUSH,
	ERASER,
	FILL,
	LINE,
	RECTANGLE,
	ELLIPSE,
	EYEDROPPER,
	SELECT,
	LASSO_SELECT,
	PAN,
	TEXT,
	GRADIENT,
}

const GradientRaster := preload("res://addons/GDDraw/gddraw_gradient.gd")
var gradient_radial := false:
	set(value):
		gradient_radial = value
		_refresh_gradient_settings()
var gradient_transparent := false:
	set(value):
		gradient_transparent = value
		_refresh_gradient_settings()
var gradient_reverse := false:
	set(value):
		gradient_reverse = value
		_refresh_gradient_settings()
var gradient_opacity := 1.0:
	set(value):
		gradient_opacity = clampf(value, 0.0, 1.0)
		_refresh_gradient_settings()
var _gradient_drag_handle := -1
var gradient_stops: Array = []
var gradient_selected_stop := 0
var _gradient_drag_stop := -1
var gradient_layer_mode := false
var _gradient_creating_layer := false
var gradient_editing_enabled := false
var gradient_layer_preview_compositor: Callable
var _gradient_raw_pointer := Vector2.ZERO
var _gradient_base: Image
var _gradient_preview: Image
var _gradient_texture: ImageTexture
var _gradient_start := Vector2.ZERO
var _gradient_end := Vector2.ZERO
var _gradient_raw_end := Vector2.ZERO
var _gradient_settings := {}
var _gradient_area := Rect2i()
var _gradient_mask: Image
var _gradient_mask_origin := Vector2i.ZERO
var _gradient_pending := false
var _gradient_worker: Thread
var _gradient_revision := 0
var _gradient_worker_revision := 0

const DEFAULT_IMAGE_SIZE := Vector2i(128, 128)
const CHECKER_SIZE := 16
const MIN_IMAGE_SIZE := 1
const MAX_IMAGE_SIZE := 4096
const MAX_WORKSPACE_SIZE := 16384
const MIN_ZOOM := 0.01
const MAX_PIXEL_VIEWPORT_FRACTION := 0.5
const MAX_ZOOM_SAFETY_CEILING := 10000.0
const ZOOM_STEP := 1.25
const SELECTION_HANDLE_SIZE := 8.0
const SELECTION_ROTATE_OFFSET := 22.0
const TEXT_HANDLE_SIZE := 8.0
const TEXT_MIN_BOX_SIZE := Vector2i(8, 8)
const TEXT_DEFAULT_BOX_SIZE := Vector2i(200, 80)
const TEXT_MEANINGFUL_DRAG := 3
const TEXT_CARET_BLINK_INTERVAL := 0.53
const LIVE_COMPOSITE_TILE_SIZE := 128
const NAVIGATOR_MAX_PREVIEW_SIZE := Vector2(160.0, 110.0)
const NAVIGATOR_MIN_PREVIEW_SIZE := Vector2(72.0, 48.0)
const NAVIGATOR_HEADER_HEIGHT := 18.0
const NAVIGATOR_PADDING := 4.0
const NAVIGATOR_MARGIN := 12.0
const NAVIGATOR_VIEWPORT_FILL_COLOR := Color(0.77, 0.77, 0.77, 0.20)
const NAVIGATOR_VIEWPORT_OUTLINE_COLOR := Color(0.125, 0.125, 0.125, 1.0)
const CANVAS_SCROLLBAR_THICKNESS := 12.0
const CANVAS_SCROLLBAR_MARGIN := 4.0
const CANVAS_SCROLLBAR_HOVER_ZONE := 22.0
const EYEDROPPER_LOUPE_SAMPLE_DIMENSION := 7
const EYEDROPPER_LOUPE_CELL_SIZE := 8.0
const EYEDROPPER_LOUPE_PADDING := 4.0
const EYEDROPPER_LOUPE_GAP := 4.0
const EYEDROPPER_LOUPE_SWATCH_HEIGHT := 18.0
const EYEDROPPER_LOUPE_POINTER_GAP := 18.0
# TextServer's grapheme-space flag covers spaces, tabs, and mandatory breaks;
# they advance layout but never contribute glyph coverage.
const TEXT_GLYPH_FLAG_SPACE := 1 << 3
const CANVAS_AREA_BACKGROUND_COLOR := Color(0.30, 0.30, 0.30, 1.0)

enum SelectionTransformMode {
	NONE,
	MOVE,
	SCALE,
	ROTATE,
}

enum BrushHead {
	SQUARE,
	CIRCLE,
}

enum ShapeOriginMode {
	CORNER_TO_CORNER,
	FROM_START_POINT,
	FROM_CANVAS_CENTER,
}

enum ShapeFillMode {
	NONE,
	BACKGROUND,
	FOREGROUND,
}

enum FillMode {
	CONTIGUOUS,
	GLOBAL,
	REPLACE_COLOR,
}

enum FillStyle {
	SOLID,
	DITHER,
	PATTERN,
	CUSTOM,
}

enum FillTargetMode {
	CLICKED_COLOR,
	PREVIOUS_FILL_COLORS,
}

enum DitherPreset {
	BAYER_2X2_25,
	BAYER_2X2_50,
	BAYER_2X2_75,
	BAYER_4X4_25,
	BAYER_4X4_50,
	BAYER_4X4_75,
}

enum PatternPreset {
	CHECKER_2X2,
	HORIZONTAL_STRIPES,
	VERTICAL_STRIPES,
	DIAGONAL_STRIPES,
	DOTS_4X4,
}

enum PatternKind {
	CHECKER,
	STRIPES,
	DOTS,
}

enum CustomFillColorMode {
	ORIGINAL_RGBA,
	ALPHA_MASK,
	TWO_COLOR_MASK,
}

enum CustomFillFiltering {
	NEAREST,
	BILINEAR,
}

enum MirrorMode {
	OFF,
	HORIZONTAL,
	VERTICAL,
	BOTH,
}

enum ScaleInterpolation {
	NEAREST,
	BILINEAR,
}

enum TextAlignment {
	LEFT,
	CENTER,
	RIGHT,
}

enum TextWrapping {
	WORD_WRAP,
	NO_WRAP,
}

enum TextFillMode {
	NONE,
	BACKGROUND,
}

enum TextDragMode {
	NONE,
	CREATE,
	MOVE,
	RESIZE,
	ROTATE,
}


# Public tool/view state configured by the dock.
# brush_color remains the foreground color for rasterization and integrations.
var editing_enabled := true:
	set(value):
		if editing_enabled == value:
			return
		editing_enabled = value
		if editing_enabled:
			return
		_cancel_stroke()
		cancel_gradient()
		cancel_surface_shape_preview()
		cancel_text_draft()
		_selection_nudge_previous_image = null
		_set_canvas_mouse_hidden(false)

var brush_color := Color.BLACK:
	set(value):
		brush_color = value
		_refresh_gradient_settings()
		_refresh_shape_preview_image()
		_refresh_text_raster()
		queue_redraw()
var background_color := Color.WHITE:
	set(value):
		background_color = value
		_refresh_gradient_settings()
		if shape_fill_mode == ShapeFillMode.BACKGROUND:
			_refresh_shape_preview_image()
		_update_text_layer_preview()
		queue_redraw()
var brush_size := 12:
	set(value):
		brush_size = clampi(value, 1, ToolLimits.MAX_BRUSH_SIZE)
var alpha_lock := false:
	set(value):
		alpha_lock = value
		_refresh_gradient_settings()
		_refresh_shape_preview_image()
		queue_redraw()
var fill_tolerance := 0:
	set(value):
		fill_tolerance = clampi(value, 0, 255)
var fill_mode := FillMode.CONTIGUOUS
var fill_style := FillStyle.SOLID:
	set(value):
		fill_style = clampi(value, FillStyle.SOLID, FillStyle.CUSTOM)
var fill_target_mode := FillTargetMode.CLICKED_COLOR:
	set(value):
		fill_target_mode = clampi(value, FillTargetMode.CLICKED_COLOR, FillTargetMode.PREVIOUS_FILL_COLORS)
var dither_matrix_size := 2
var dither_density := 50.0
var dither_scale := 1
var dither_preset := DitherPreset.BAYER_2X2_50:
	set(value):
		dither_preset = clampi(value, DitherPreset.BAYER_2X2_25, DitherPreset.BAYER_4X4_75)
		_apply_dither_preset(dither_preset)
var pattern_kind := PatternKind.CHECKER
var pattern_angle := 0.0
var pattern_thickness := 1
var pattern_gap := 1
var pattern_cell_width := 1
var pattern_cell_height := 1
var pattern_dot_size := 1
var pattern_preset := PatternPreset.CHECKER_2X2:
	set(value):
		pattern_preset = clampi(value, PatternPreset.CHECKER_2X2, PatternPreset.DOTS_4X4)
		_apply_pattern_preset(pattern_preset)
var custom_fill_image: Image
var custom_fill_source_name := ""
var custom_fill_color_mode := CustomFillColorMode.ORIGINAL_RGBA:
	set(value):
		custom_fill_color_mode = clampi(value, CustomFillColorMode.ORIGINAL_RGBA, CustomFillColorMode.TWO_COLOR_MASK)
var custom_fill_repeat_x := true
var custom_fill_repeat_y := true
var custom_fill_scale := Vector2.ONE:
	set(value):
		custom_fill_scale = Vector2(clampf(value.x, 0.125, 16.0), clampf(value.y, 0.125, 16.0))
var custom_fill_lock_aspect := true
var custom_fill_spacing := Vector2.ZERO:
	set(value):
		custom_fill_spacing = Vector2(clampf(value.x, 0.0, 256.0), clampf(value.y, 0.0, 256.0))
var custom_fill_rotation := 0.0:
	set(value):
		custom_fill_rotation = clampf(value, 0.0, 359.0)
var custom_fill_offset := Vector2.ZERO:
	set(value):
		custom_fill_offset = Vector2(clampf(value.x, -4096.0, 4096.0), clampf(value.y, -4096.0, 4096.0))
var custom_fill_filtering := CustomFillFiltering.NEAREST:
	set(value):
		custom_fill_filtering = clampi(value, CustomFillFiltering.NEAREST, CustomFillFiltering.BILINEAR)
var custom_fill_mask_threshold := 50.0:
	set(value):
		custom_fill_mask_threshold = clampf(value, 0.0, 100.0)
var _has_previous_fill_palette := false
var _previous_fill_foreground := Color.BLACK
var _previous_fill_background := Color.WHITE
var _previous_custom_fill_colors: Dictionary = {}
var _current_custom_fill_colors: Dictionary = {}
var mirror_mode := MirrorMode.OFF:
	set(value):
		mirror_mode = clampi(value, MirrorMode.OFF, MirrorMode.BOTH)
		_refresh_shape_preview_image()
		queue_redraw()
var stroke_overlap_enabled := true
var brush_head := BrushHead.SQUARE:
	set(value):
		brush_head = value
		queue_redraw()
var brush_touch_pixels := true:
	set(value):
		brush_touch_pixels = value
		queue_redraw()
var brush_hardness := 0.75:
	set(value):
		brush_hardness = clampf(value, 0.0, 1.0)
		queue_redraw()
var shape_fill_mode := ShapeFillMode.NONE:
	set(value):
		shape_fill_mode = clampi(value, ShapeFillMode.NONE, ShapeFillMode.FOREGROUND)
		_refresh_shape_preview_image()
		queue_redraw()
var shape_origin_mode := ShapeOriginMode.CORNER_TO_CORNER:
	set(value):
		shape_origin_mode = clampi(
			value,
			ShapeOriginMode.CORNER_TO_CORNER,
			ShapeOriginMode.FROM_CANVAS_CENTER
		)
		_refresh_shape_preview_image()
		queue_redraw()
var text_font_size := 16:
	set(value):
		text_font_size = clampi(value, 1, ToolLimits.MAX_TEXT_SIZE)
		_refresh_text_layout()
var text_font: Font:
	set(value):
		text_font = value if value else ThemeDB.fallback_font
		if _text_editor:
			_text_editor.add_theme_font_override("font", text_font)
		_refresh_text_layout()
var text_alignment := TextAlignment.LEFT:
	set(value):
		text_alignment = clampi(value, TextAlignment.LEFT, TextAlignment.RIGHT)
		_refresh_text_layout()
var text_wrapping := TextWrapping.WORD_WRAP:
	set(value):
		text_wrapping = clampi(value, TextWrapping.WORD_WRAP, TextWrapping.NO_WRAP)
		_refresh_text_layout()
var text_fill_mode := TextFillMode.NONE:
	set(value):
		text_fill_mode = clampi(value, TextFillMode.NONE, TextFillMode.BACKGROUND)
		_update_text_layer_preview()
		queue_redraw()
var active_tool := ToolMode.BRUSH:
	set(value):
		drawing_gesture_finished.emit()
		var tool_changed := active_tool != value
		if tool_changed: cancel_gradient()
		if tool_changed and _surface_shape_previewing:
			cancel_surface_shape_preview()
		if active_tool == ToolMode.TEXT and value != ToolMode.TEXT and _has_text_draft:
			finish_text_draft(true)
		active_tool = value
		if active_tool != ToolMode.BRUSH and active_tool != ToolMode.ERASER:
			_is_drawing = false
			_stroke_start_image = null
			_stroke_coverage = StrokeCoverage.new()
		if not _is_shape_tool():
			_is_shape_previewing = false
			_use_lightweight_shape_preview = false
			_clear_shape_preview_image()
			_set_canvas_mouse_hidden(false)
		if active_tool == ToolMode.TEXT:
			_is_selecting = false
			_is_lasso_selecting = false
			if _has_floating_selection:
				_commit_floating_selection(true)
		elif active_tool == ToolMode.GRADIENT:
			_is_selecting = false
			_is_lasso_selecting = false
			if _has_floating_selection: _commit_floating_selection(false)
		elif active_tool != ToolMode.SELECT and active_tool != ToolMode.LASSO_SELECT:
			_is_selecting = false
			_is_lasso_selecting = false
			if _has_floating_selection:
				_commit_floating_selection(false)
			if not material_paint_mode or active_tool not in [ToolMode.BRUSH, ToolMode.ERASER, ToolMode.FILL]:
				_clear_selection()
				selection_cleared.emit()
		if active_tool != ToolMode.PAN:
			_is_panning = false
		_has_preview = false
		_set_canvas_mouse_hidden(false)
		mouse_default_cursor_shape = _get_base_cursor_shape()
		queue_redraw()
var eraser_enabled := false:
	set(value):
		eraser_enabled = value
		if value:
			active_tool = ToolMode.ERASER
		elif active_tool == ToolMode.ERASER:
			active_tool = ToolMode.BRUSH
var pan_tool_enabled := false:
	set(value):
		pan_tool_enabled = value
		if value:
			active_tool = ToolMode.PAN
		elif active_tool == ToolMode.PAN:
			active_tool = ToolMode.BRUSH
var pixel_perfect := true:
	set(value):
		pixel_perfect = value
		queue_redraw()
var show_grid := false:
	set(value):
		show_grid = value
		queue_redraw()
var snap_to_grid := false:
	set(value):
		snap_to_grid = value
		_refresh_shape_preview_image()
		queue_redraw()
var grid_size := 1:
	set(value):
		grid_size = maxi(1, value)
		_refresh_shape_preview_image()
		queue_redraw()
var grid_min_cell_size := 6:
	set(value):
		grid_min_cell_size = maxi(1, value)
		queue_redraw()
var grid_color := Color(0.1, 0.45, 0.9, 0.55):
	set(value):
		grid_color = value
		queue_redraw()
var checker_color_light := Color(0.68, 0.68, 0.68, 1.0):
	set(value):
		checker_color_light = Color(value.r, value.g, value.b, 1.0)
		queue_redraw()
var checker_color_dark := Color(0.48, 0.48, 0.48, 1.0):
	set(value):
		checker_color_dark = Color(value.r, value.g, value.b, 1.0)
		queue_redraw()
var tile_preview_enabled := false:
	set(value):
		tile_preview_enabled = value
		queue_redraw()
var navigator_enabled := true:
	set(value):
		navigator_enabled = value
		if not value:
			_navigator_drag_mode = 0
		queue_redraw()
var uv_overlay_visible := false:
	set(value):
		uv_overlay_visible = value
		queue_redraw()
var zoom_multiplier := 1.0:
	set(value):
		if not is_finite(value):
			value = zoom_multiplier
		zoom_multiplier = clampf(value, MIN_ZOOM, get_max_zoom())
		_clamp_pan_offset()
		_update_text_editor_rect()
		queue_redraw()
		view_changed.emit(get_zoom_percent())


# Internal canvas, stroke, selection, preview, and overlay state.
var _image := Image.create_empty(DEFAULT_IMAGE_SIZE.x, DEFAULT_IMAGE_SIZE.y, false, Image.FORMAT_RGBA8)
var _texture := ImageTexture.create_from_image(_image)
## The editable backing image may be larger than the export canvas. The fixed
## document/UV frame is stored in backing-image coordinates.
var _document_rect := Rect2i(Vector2i.ZERO, DEFAULT_IMAGE_SIZE)
var _workspace_origin := Vector2i.ZERO
var _workspace_origin_before_expansion := Vector2i.ZERO
var _display_compositor := Callable()
var _display_region_compositor := Callable()
var _display_image_cache: Image
var _live_composite_dirty_tiles: Dictionary = {}
var _live_composite_refresh_pending := false
var _stroke_has_changes := false
var _image_rect := Rect2()
var _is_drawing := false
var _is_panning := false
var _last_pixel := Vector2i.ZERO
var _last_pan_position := Vector2.ZERO
var _pan_offset := Vector2.ZERO
var _stroke_start_image: Image
var _stroke_coverage := StrokeCoverage.new()
var _has_preview := false
var _preview_position := Vector2.ZERO
var _is_shape_previewing := false
var _shape_start_pixel := Vector2i.ZERO
var _shape_pointer_pixel := Vector2i.ZERO
var _shape_preview_image: Image
var _shape_preview_texture: ImageTexture
var _shape_preview_rect := Rect2i()
var _is_shape_preview_rasterizing := false
var _shape_preview_original_pixels := {}
var _use_lightweight_shape_preview := false
var _surface_shape_previewing := false
var _surface_shape_endpoint_valid := false
var _surface_shape_scaled_preview_only := false
var _surface_shape_settings: Dictionary = {}
var _surface_shape_base_preview_image: Image
var _surface_shape_base_preview_max_dimension := 0
var _suspend_shape_preview_refresh := false
var _is_shape_outline_rasterizing := false
var _is_shape_fill_rasterizing := false
var _shape_outline_pixels := {}
var _is_selecting := false
var _selection_start_pixel := Vector2i.ZERO
var _selection_end_pixel := Vector2i.ZERO
var _has_selection := false
var _selection_rect := Rect2i()
var _selection_mask: Image
var _crop_preview_rect := Rect2i()
var _has_crop_preview := false
var _is_lasso_selecting := false
var _lasso_points: Array[Vector2i] = []
var _clipboard_image: Image
var _is_transforming_selection := false
var _selection_transform_mode := SelectionTransformMode.NONE
var _selection_scale_handle := -1
var _selection_transform_start_pixel := Vector2i.ZERO
var _selection_transform_start_rect := Rect2i()
var _selection_transform_previous_image: Image
var _selection_preview_image: Image
var _selection_preview_texture: ImageTexture
var _selection_preview_rect := Rect2i()
var _selection_preview_angle := 0.0
var _selection_transform_start_angle := 0.0
var _selection_transform_start_mouse_angle := 0.0
var _selection_transform_flip_h := false
var _selection_transform_flip_v := false
var _selection_transform_started_floating := false
var _has_floating_selection := false
var _floating_image: Image
var _floating_texture: ImageTexture
var _floating_rect := Rect2i()
var _floating_angle := 0.0
var _floating_mask: Image
var _floating_cancel_image: Image
var _floating_history_recorded := false
var _shift_constrain := false
var _mouse_hidden_by_canvas := false
var _previous_mouse_mode := Input.MOUSE_MODE_VISIBLE
var _pointer_input_suspended := false
var _eraser_restore_image: Image
var _external_hover_visible := false
var _external_hover_uv := Vector2.ZERO
var _external_hover_triangle := PackedVector2Array()
var _external_hover_triangles: Array[PackedVector2Array] = []
var _uv_overlay_edges: Array = []
var _uv_overlay_vertices := PackedVector2Array()
var _uv_overlay_cached_canvas_rect := Rect2()
var _uv_overlay_cached_visible_rect := Rect2()
var _uv_overlay_cached_line_points := PackedVector2Array()
var _uv_overlay_cached_vertex_points := PackedVector2Array()
var _uv_overlay_cached_detail_level := -1
var _uv_overlay_geometry_dirty := true
var _mirror_raster_scope_depth := 0
var _mirror_generated_pixels := {}
var _selection_nudge_previous_image: Image
var _last_viewport_size := Vector2.ZERO
var _has_text_draft := false
var text_layer_mode := false
var text_editing_enabled := false
var text_layer_preview_compositor: Callable
var text_layer_edit_at: Callable
var _text_layer_editing := false
var _loading_text_layer := false
var _text_layer_texture: ImageTexture
var _text_layer_mask: Image
var _text_box := Rect2i()
var _text_creation_start := Vector2i.ZERO
var _text_drag_mode := TextDragMode.NONE
var _text_resize_handle := -1
var _text_drag_start_pixel := Vector2i.ZERO
var _text_drag_start_box := Rect2i()
var _text_editor: TextEdit
var _text_paragraph: TextParagraph
var _text_coverage_image: Image
var _text_coverage_texture: ImageTexture
var _text_pointer_selecting := false
var _text_pointer_selection_origin := 0
var _text_layout_source := ""
var _text_rotation := 0.0
var _text_rotation_start := 0.0
var _text_rotation_start_mouse_angle := 0.0
var _text_preview_image: Image
var _text_preview_texture: ImageTexture
var _text_preview_rect := Rect2i()
var _text_background_preview_image: Image
var _text_background_preview_texture: ImageTexture
var _text_caret_blink_elapsed := 0.0
var _text_caret_visible := true
var _navigator_position := Vector2(-1.0, -1.0)
var _navigator_drag_mode := 0
var _navigator_drag_offset := Vector2.ZERO
var _navigator_hovered := false
var _horizontal_scrollbar: HScrollBar
var _vertical_scrollbar: VScrollBar
var _syncing_canvas_scrollbars := false
var _horizontal_scrollbar_pointer_near := false
var _vertical_scrollbar_pointer_near := false
var _horizontal_scrollbar_hovered := false
var _vertical_scrollbar_hovered := false
var _canvas_scrollbar_dragging := false


# Lifecycle and public image/session API.
func _init() -> void:
	focus_mode = Control.FOCUS_ALL
	custom_minimum_size = Vector2(360, 220)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	mouse_default_cursor_shape = Control.CURSOR_CROSS
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	text_font = ThemeDB.fallback_font
	clip_contents = true
	mouse_entered.connect(_emit_hover_at_mouse)
	mouse_exited.connect(_clear_preview)
	mouse_exited.connect(_on_canvas_mouse_exited_for_scrollbars)
	_clear_image(Color(0, 0, 0, 0))
	_build_text_editor()
	_build_canvas_scrollbars()


func _enter_tree() -> void:
	var canvas_host := get_parent() as Control
	if canvas_host and not canvas_host.resized.is_connected(_on_drawable_viewport_resized):
		canvas_host.resized.connect(_on_drawable_viewport_resized)
	call_deferred("_on_drawable_viewport_resized")


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_on_drawable_viewport_resized()
		_update_text_editor_rect()
	elif what == NOTIFICATION_EXIT_TREE:
		cancel_gradient()
		if _gradient_worker and _gradient_worker.is_started(): _gradient_worker.wait_to_finish()
		_gradient_worker = null
		_set_canvas_mouse_hidden(false)
	elif what in [NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_FOCUS_OUT]:
		release_pointer_input()
	elif what == NOTIFICATION_VISIBILITY_CHANGED and is_inside_tree() and not is_visible_in_tree():
		release_pointer_input()


func _process(delta: float) -> void:
	if not _pointer_input_suspended and PointerInput.is_blocked(self):
		release_pointer_input()
	_advance_gradient_preview()
	_flush_live_composite_refresh()
	if not _has_text_draft or not _text_editor:
		return
	var display_text := _get_text_editor_display_text()
	if display_text != _text_layout_source:
		_refresh_text_layout()
	if _text_editor.has_focus():
		_text_caret_blink_elapsed += delta
		if _text_caret_blink_elapsed >= TEXT_CARET_BLINK_INTERVAL:
			_text_caret_blink_elapsed = fmod(_text_caret_blink_elapsed, TEXT_CARET_BLINK_INTERVAL)
			_text_caret_visible = not _text_caret_visible
			queue_redraw()


func get_image_copy() -> Image:
	var copied_image := _image.duplicate()
	if _has_floating_selection:
		_blit_image_alpha_to_image(copied_image, _get_rotated_floating_image(), _floating_rect.position)
	return copied_image


func get_display_image_copy() -> Image:
	if not _has_floating_selection and _display_image_cache and not _display_image_cache.is_empty():
		_flush_live_composite_refresh()
		return _display_image_cache.duplicate()
	return _make_display_image(get_image_copy())


func get_display_image_reference() -> Image:
	if _has_floating_selection:
		return null
	_flush_live_composite_refresh()
	return _display_image_cache


func get_eyedropper_sample_at_uv(uv: Vector2) -> Dictionary:
	_flush_live_composite_refresh()
	var sample_image: Image = (
		_display_image_cache
		if _display_image_cache and not _display_image_cache.is_empty()
		else _image
	)
	if not sample_image or sample_image.is_empty():
		return {}
	return {
		"image": sample_image,
		"pixel": _uv_to_image_pixel(uv),
	}


func get_display_texture_reference() -> ImageTexture:
	return _texture


func get_document_display_image_copy() -> Image:
	var display := get_display_image_copy()
	return _get_document_region(display)


func _get_document_region(source: Image) -> Image:
	var display := source
	if not display or display.is_empty():
		return null
	if _document_rect == Rect2i(Vector2i.ZERO, display.get_size()):
		return display
	var clipped := _document_rect.intersection(Rect2i(Vector2i.ZERO, display.get_size()))
	if clipped.size != _document_rect.size:
		var output := Image.create_empty(_document_rect.size.x, _document_rect.size.y, false, Image.FORMAT_RGBA8)
		output.fill(Color.TRANSPARENT)
		if clipped.has_area():
			output.blit_rect(display, clipped, clipped.position - _document_rect.position)
		return output
	return display.get_region(_document_rect)


func set_display_compositor(compositor: Callable, region_compositor := Callable(), refresh := true) -> void:
	_display_compositor = compositor if compositor.is_valid() else Callable()
	_display_region_compositor = region_compositor if region_compositor.is_valid() else Callable()
	if refresh: _refresh_display_texture()
	queue_redraw()


func clear_display_compositor() -> void:
	_display_compositor = Callable()
	_display_region_compositor = Callable()
	_refresh_display_texture()
	queue_redraw()


func get_canvas_size() -> Vector2i:
	return _document_rect.size


func get_workspace_origin() -> Vector2i:
	return _workspace_origin


func get_history_origin(previous_image: Image) -> Vector2i:
	if previous_image and previous_image.get_size() != _image.get_size():
		return _workspace_origin_before_expansion
	return _workspace_origin


func set_layer_workspace(layer_image: Image, layer_origin: Vector2i, document_size: Vector2i) -> void:
	_set_layer_workspace_internal(layer_image, layer_origin, document_size, false, false)


func set_layer_workspace_shared(
	layer_image: Image,
	layer_origin: Vector2i,
	document_size: Vector2i,
	preserve_display := false,
	prepared_display: Image = null,
	prepared_texture: ImageTexture = null
) -> void:
	_set_layer_workspace_internal(
		layer_image,
		layer_origin,
		document_size,
		true,
		preserve_display,
		prepared_display,
		prepared_texture
	)


func _set_layer_workspace_internal(
	layer_image: Image,
	layer_origin: Vector2i,
	document_size: Vector2i,
	share_exact_workspace: bool,
	preserve_display: bool,
	prepared_display: Image = null,
	prepared_texture: ImageTexture = null
) -> void:
	if not layer_image or layer_image.is_empty() or document_size.x <= 0 or document_size.y <= 0:
		return
	var layer_bounds := Rect2i(layer_origin, layer_image.get_size())
	var workspace_bounds := layer_bounds.merge(Rect2i(Vector2i.ZERO, document_size))
	if workspace_bounds.size.x > MAX_WORKSPACE_SIZE or workspace_bounds.size.y > MAX_WORKSPACE_SIZE:
		return
	var exact_workspace: bool = layer_bounds == workspace_bounds
	var workspace: Image
	if exact_workspace and share_exact_workspace and not layer_image.has_mipmaps() and layer_image.get_format() == Image.FORMAT_RGBA8:
		workspace = layer_image
	else:
		workspace = Image.create_empty(workspace_bounds.size.x, workspace_bounds.size.y, false, Image.FORMAT_RGBA8)
		workspace.fill(Color.TRANSPARENT)
		var normalized := layer_image.duplicate()
		if normalized.has_mipmaps():
			normalized.clear_mipmaps()
		if normalized.get_format() != Image.FORMAT_RGBA8:
			normalized.convert(Image.FORMAT_RGBA8)
		workspace.blit_rect(normalized, Rect2i(Vector2i.ZERO, normalized.get_size()), layer_origin - workspace_bounds.position)
	_set_workspace_image(
		workspace,
		workspace_bounds.position,
		document_size,
		true,
		preserve_display,
		prepared_display,
		prepared_texture
	)


func capture_workspace_state() -> Dictionary:
	return {
		"image": _image.duplicate(),
		"workspace_origin": _workspace_origin,
		"document_size": _document_rect.size,
		"zoom": zoom_multiplier,
		"pan": _pan_offset,
		"navigator_enabled": navigator_enabled,
		"navigator_position": _navigator_position,
		"active_tool": active_tool,
		"eraser_enabled": eraser_enabled,
		"pan_tool_enabled": pan_tool_enabled,
		"mirror_mode": mirror_mode,
		"show_grid": show_grid,
		"tile_preview_enabled": tile_preview_enabled,
		"has_selection": _has_selection,
		"selection_rect": _selection_rect,
		"selection_mask": _selection_mask.duplicate() if _selection_mask else null,
		"has_floating_selection": _has_floating_selection,
		"floating_image": _floating_image.duplicate() if _floating_image else null,
		"floating_rect": _floating_rect,
		"floating_angle": _floating_angle,
		"floating_mask": _floating_mask.duplicate() if _floating_mask else null,
		"floating_cancel_image": _floating_cancel_image.duplicate() if _floating_cancel_image else null,
		"floating_history_recorded": _floating_history_recorded,
	}


func restore_workspace_state(state: Dictionary) -> void:
	var image: Image = state.get("image", null)
	if not image or image.is_empty():
		image = Image.create_empty(DEFAULT_IMAGE_SIZE.x, DEFAULT_IMAGE_SIZE.y, false, Image.FORMAT_RGBA8)
		image.fill(Color.TRANSPARENT)
	var workspace_origin: Vector2i = state.get("workspace_origin", Vector2i.ZERO)
	var document_size: Vector2i = state.get("document_size", image.get_size())
	_set_workspace_image(image, workspace_origin, document_size)
	zoom_multiplier = float(state.get("zoom", 1.0))
	_pan_offset = state.get("pan", Vector2.ZERO)
	navigator_enabled = bool(state.get("navigator_enabled", true))
	_navigator_position = state.get("navigator_position", Vector2(-1.0, -1.0))
	mirror_mode = int(state.get("mirror_mode", MirrorMode.OFF))
	show_grid = bool(state.get("show_grid", false))
	tile_preview_enabled = bool(state.get("tile_preview_enabled", false))
	active_tool = int(state.get("active_tool", ToolMode.BRUSH))
	eraser_enabled = bool(state.get("eraser_enabled", false))
	pan_tool_enabled = bool(state.get("pan_tool_enabled", false))
	_has_selection = bool(state.get("has_selection", false))
	_selection_rect = state.get("selection_rect", Rect2i())
	var selection_mask: Image = state.get("selection_mask", null)
	_selection_mask = selection_mask.duplicate() if selection_mask else null
	_has_floating_selection = bool(state.get("has_floating_selection", false))
	var floating_image: Image = state.get("floating_image", null)
	_floating_image = floating_image.duplicate() if floating_image else null
	_floating_texture = ImageTexture.create_from_image(_floating_image) if _floating_image else null
	_floating_rect = state.get("floating_rect", Rect2i())
	_floating_angle = float(state.get("floating_angle", 0.0))
	var floating_mask: Image = state.get("floating_mask", null)
	_floating_mask = floating_mask.duplicate() if floating_mask else null
	var floating_cancel_image: Image = state.get("floating_cancel_image", null)
	_floating_cancel_image = floating_cancel_image.duplicate() if floating_cancel_image else null
	_floating_history_recorded = bool(state.get("floating_history_recorded", false))
	_clamp_pan_offset()
	canvas_size_changed.emit(get_canvas_size())
	image_changed.emit(get_image_copy())
	if has_active_selection():
		selection_committed.emit(_floating_rect if _has_floating_selection else _selection_rect)
	else:
		selection_cleared.emit()
	queue_redraw()


func has_visible_pixels() -> bool:
	var image: Image = _display_image_cache
	if not image or image.is_empty():
		image = _make_display_image(_image)
	# Only visibility is needed, not the bounds of every nontransparent pixel.
	# Stop at the first visible texel instead of scanning the whole 4K document.
	return not image.is_invisible()


func set_image(image: Image) -> void:
	_set_workspace_image(image, Vector2i.ZERO, image.get_size())


func _set_workspace_image(
	image: Image,
	workspace_origin: Vector2i,
	document_size: Vector2i,
	adopt_image := false,
	preserve_display := false,
	prepared_display: Image = null,
	prepared_texture: ImageTexture = null
) -> void:
	cancel_text_draft()
	cancel_gradient()
	var next_document_rect := Rect2i(-workspace_origin, document_size)
	var keep_current_display := (
		preserve_display
		and _display_image_cache
		and _display_image_cache.get_size() == image.get_size()
		and _workspace_origin == workspace_origin
		and _document_rect == next_document_rect
	)
	_image = image if adopt_image else image.duplicate()
	if _image.has_mipmaps():
		_image.clear_mipmaps()
	if _image.get_format() != Image.FORMAT_RGBA8:
		_image.convert(Image.FORMAT_RGBA8)
	_workspace_origin = workspace_origin
	_workspace_origin_before_expansion = workspace_origin
	_document_rect = next_document_rect
	_live_composite_dirty_tiles.clear()
	_live_composite_refresh_pending = false
	var can_use_prepared_display := (
		prepared_display
		and not prepared_display.is_empty()
		and prepared_display.get_size() == _image.get_size()
		and not prepared_display.has_mipmaps()
		and prepared_display.get_format() == Image.FORMAT_RGBA8
	)
	if can_use_prepared_display:
		_display_image_cache = prepared_display
		if (
			prepared_texture
			and prepared_texture.get_width() == prepared_display.get_width()
			and prepared_texture.get_height() == prepared_display.get_height()
		):
			# Coordinated 3D targets already own an up-to-date GPU texture. Reuse it
			# when switching targets instead of synchronously uploading the same
			# high-resolution composite into the 2D canvas texture again.
			_texture = prepared_texture
		elif (
			_texture
			and _texture.get_width() == prepared_display.get_width()
			and _texture.get_height() == prepared_display.get_height()
		):
			_texture.update(prepared_display)
		else:
			_texture = ImageTexture.create_from_image(prepared_display)
	elif not keep_current_display:
		# A target handoff can supply its texture without a cached CPU composite.
		# Never refresh the new target into the previous object's shared texture.
		if prepared_texture: _texture = prepared_texture
		_refresh_display_texture()
	_has_crop_preview = false
	_crop_preview_rect = Rect2i()
	_clear_selection()
	_clear_floating_selection()
	_clamp_pan_offset()
	canvas_size_changed.emit(get_canvas_size())
	image_changed.emit(_image)
	queue_redraw()


func set_eraser_restore_image(image: Image) -> void:
	if image and not image.is_empty():
		_eraser_restore_image = image.duplicate()
		if _eraser_restore_image.get_format() != Image.FORMAT_RGBA8:
			_eraser_restore_image.convert(Image.FORMAT_RGBA8)
	else:
		_eraser_restore_image = null


func set_eraser_restore_image_reference(image: Image) -> void:
	if image and not image.is_empty() and image.get_format() == Image.FORMAT_RGBA8 and not image.has_mipmaps():
		_eraser_restore_image = image
	else:
		set_eraser_restore_image(image)


func clear_eraser_restore_image() -> void:
	_eraser_restore_image = null


func set_external_hover_uv(uv: Vector2, visible := true) -> void:
	_external_hover_uv = uv
	_external_hover_visible = visible
	queue_redraw()


func clear_external_hover_uv() -> void:
	if not _external_hover_visible:
		return
	_external_hover_visible = false
	queue_redraw()


func set_external_hover_triangle(triangle_uvs: PackedVector2Array) -> void:
	_external_hover_triangle = triangle_uvs.duplicate()
	_external_hover_triangles = [triangle_uvs.duplicate()]
	queue_redraw()


func set_external_hover_triangles(triangles: Array) -> void:
	_external_hover_triangles.clear()
	for triangle in triangles:
		if triangle is PackedVector2Array and triangle.size() >= 3:
			_external_hover_triangles.push_back(triangle.duplicate())
	_external_hover_triangle = _external_hover_triangles[0].duplicate() if not _external_hover_triangles.is_empty() else PackedVector2Array()
	queue_redraw()


func clear_external_hover_triangle() -> void:
	if _external_hover_triangle.is_empty():
		return
	_external_hover_triangle = PackedVector2Array()
	_external_hover_triangles.clear()
	queue_redraw()


func set_uv_overlay_data(edges: Array, vertices: PackedVector2Array) -> void:
	_uv_overlay_edges = edges.duplicate()
	_uv_overlay_vertices = vertices.duplicate()
	_uv_overlay_geometry_dirty = true
	queue_redraw()


func clear_uv_overlay_data() -> void:
	_uv_overlay_edges.clear()
	_uv_overlay_vertices = PackedVector2Array()
	_uv_overlay_cached_line_points = PackedVector2Array()
	_uv_overlay_cached_vertex_points = PackedVector2Array()
	_uv_overlay_geometry_dirty = true
	queue_redraw()


func begin_uv_stroke(uv: Vector2) -> void:
	if active_tool != ToolMode.EYEDROPPER and not _prepare_drawing_destination(): return
	if not editing_enabled and active_tool != ToolMode.EYEDROPPER:
		return
	var pixel := _uv_to_image_pixel(uv)
	if active_tool == ToolMode.FILL:
		var previous_image := get_image_copy()
		if _flood_fill(pixel, brush_color, false, false):
			_refresh_texture()
			stroke_committed.emit(previous_image)
		return
	if active_tool == ToolMode.EYEDROPPER:
		color_picked.emit(_make_display_image(_image).get_pixel(pixel.x, pixel.y), pixel)
		return
	if not _is_stroke_tool():
		return
	_begin_live_stroke_state()
	_stroke_start_image = get_image_copy()
	_begin_stroke_coverage()
	_last_pixel = pixel
	_stamp_unmirrored(_last_pixel)
	_refresh_texture()


func continue_uv_stroke(uv: Vector2) -> void:
	if not editing_enabled:
		return
	if not _is_drawing:
		return
	var pixel := _uv_to_image_pixel(uv)
	_draw_line_unmirrored(_last_pixel, pixel)
	_last_pixel = pixel
	_refresh_texture()


func end_uv_stroke() -> void:
	_end_stroke()


func begin_uv_triangle_stroke(uv: Vector2, triangle_uvs: PackedVector2Array, original_image: Image = null, repeat_texture := false) -> void:
	if active_tool != ToolMode.EYEDROPPER and not _prepare_drawing_destination(): return
	if not editing_enabled and active_tool != ToolMode.EYEDROPPER:
		return
	_uv_stroke_repeat = repeat_texture
	var pixel := _uv_to_image_pixel(Vector2(fposmod(uv.x, 1.0), fposmod(uv.y, 1.0)) if repeat_texture else uv)
	if active_tool == ToolMode.FILL:
		var previous_image := get_image_copy()
		if _flood_fill(pixel, brush_color, false, false, repeat_texture):
			_refresh_texture()
			stroke_committed.emit(previous_image)
		_uv_stroke_repeat = false
		return
	if active_tool == ToolMode.EYEDROPPER:
		color_picked.emit(_make_display_image(_image).get_pixel(pixel.x, pixel.y), pixel)
		_uv_stroke_repeat = false
		return
	if not _is_stroke_tool():
		_uv_stroke_repeat = false
		return
	if repeat_texture: pixel = _unwrapped_uv_pixel(uv)
	_begin_live_stroke_state()
	# Native layer bounds can be smaller than the editable document workspace.
	# In that case raster coverage needs a workspace-sized baseline of its own.
	_stroke_uses_tiles = material_coverage_mode and material_external_history
	_stroke_start_image = null if _stroke_uses_tiles else (original_image if original_image and original_image.get_size() == _image.get_size() else get_image_copy())
	_begin_stroke_coverage()
	_last_pixel = pixel
	_stamp_uv_3d(_last_pixel, triangle_uvs)
	_refresh_texture()


func continue_uv_triangle_stroke(uv: Vector2, triangle_uvs: PackedVector2Array, connect_from_previous := true, repeat_texture := false, previous_uv_shift := Vector2.ZERO, previous_triangle_uvs := PackedVector2Array()) -> void:
	if not editing_enabled:
		return
	if not _is_drawing:
		return
	_uv_stroke_repeat = repeat_texture
	var pixel := _unwrapped_uv_pixel(uv) if repeat_texture else _uv_to_image_pixel(uv)
	if connect_from_previous:
		var shifted_previous := _last_pixel + Vector2i((previous_uv_shift * Vector2(_document_rect.size)).round())
		_draw_uv_3d_line(shifted_previous, pixel, triangle_uvs, previous_triangle_uvs)
	else:
		_stamp_uv_3d(pixel, triangle_uvs)
	_last_pixel = pixel
	_refresh_texture()


func end_uv_triangle_stroke() -> void:
	_end_stroke()
	_uv_stroke_repeat = false


func is_uv_stroke_active() -> bool:
	return _is_drawing


# Transfer segment raster state without emitting a history event. The caller
# owns the encompassing gesture and must eventually commit or restore it.
func suspend_uv_triangle_stroke() -> Dictionary:
	if not _is_drawing:
		return {}
	_flush_live_composite_refresh()
	var state := {
		"start_image": _stroke_start_image,
		"start_tiles": _stroke_start_tiles,
		"uses_tiles": _stroke_uses_tiles,
		"coverage": _stroke_coverage,
		"changed": _stroke_has_changes,
	}
	_is_drawing = false
	_stroke_start_image = null
	_stroke_start_tiles = {}
	_stroke_uses_tiles = false
	_stroke_coverage = StrokeCoverage.new()
	_stroke_has_changes = false
	_uv_stroke_repeat = false
	return state


func resume_uv_triangle_stroke(state: Dictionary, uv: Vector2, triangle_uvs: PackedVector2Array, previous_image: Image = null, repeat_texture := false) -> void:
	if state.is_empty():
		begin_uv_triangle_stroke(uv, triangle_uvs, previous_image, repeat_texture)
		return
	_begin_live_stroke_state()
	_stroke_start_image = state["start_image"]
	_stroke_start_tiles = state.get("start_tiles", {})
	_stroke_uses_tiles = state.get("uses_tiles", false)
	_stroke_coverage = state["coverage"]
	_stroke_has_changes = bool(state["changed"])
	# Transfer exclusive ownership of the sparse accumulator back to the canvas.
	state.clear()
	continue_uv_triangle_stroke(uv, triangle_uvs, false, repeat_texture)


# Pixel-endpoint shape entry points shared by private 3D surface tools. They use
# the normal 2D shape preview/raster path so surface shapes cannot drift from
# the 2D tools' compositing, selection, alpha-lock, or history behavior.
func image_pixel_from_uv(uv: Vector2) -> Vector2i:
	return _uv_to_image_pixel(uv)


func begin_surface_shape_preview(
	from_pixel: Vector2i,
	to_pixel := Vector2i(-1, -1),
	scaled_preview_only := false
) -> bool:
	if not editing_enabled or not _is_shape_tool() or _image.is_empty():
		return false
	if _is_shape_previewing:
		cancel_surface_shape_preview()
	_surface_shape_previewing = true
	_surface_shape_endpoint_valid = true
	_surface_shape_scaled_preview_only = scaled_preview_only
	_use_lightweight_shape_preview = false
	_surface_shape_settings = _capture_shape_raster_settings()
	_clear_surface_shape_base_preview()
	_is_shape_previewing = true
	_shape_start_pixel = _clip_image_pixel(from_pixel)
	_shape_pointer_pixel = _shape_start_pixel if to_pixel.x < 0 or to_pixel.y < 0 else _clip_image_pixel(to_pixel)
	_has_preview = false
	if not _surface_shape_scaled_preview_only:
		_refresh_shape_preview_image()
	else:
		_clear_shape_preview_image()
	queue_redraw()
	return true


func update_surface_shape_preview(to_pixel: Vector2i, endpoint_valid := true) -> bool:
	if not editing_enabled or not _surface_shape_previewing or not _is_shape_previewing:
		return false
	_surface_shape_endpoint_valid = endpoint_valid
	if not endpoint_valid:
		_clear_shape_preview_image()
		queue_redraw()
		return true
	_shape_pointer_pixel = _clip_image_pixel(to_pixel)
	if not _surface_shape_scaled_preview_only:
		_refresh_shape_preview_image()
	else:
		_clear_shape_preview_image()
	queue_redraw()
	return true


func get_surface_shape_preview_image(maximum_dimension := 0) -> Image:
	if maximum_dimension > 0:
		if _surface_shape_scaled_preview_only:
			return _get_lightweight_surface_shape_preview_image(maximum_dimension)
		return _get_scaled_surface_shape_preview_image(maximum_dimension)
	# Preserve the exact full-resolution API for tests, exports, and callers that
	# explicitly request it. Interactive 3D hover uses the capped path above and
	# therefore never pays for this lazy rasterization during pointer motion.
	if (
		_surface_shape_scaled_preview_only
		and _surface_shape_previewing
		and _surface_shape_endpoint_valid
		and not _shape_preview_image
	):
		_surface_shape_scaled_preview_only = false
		_refresh_shape_preview_image()
		_surface_shape_scaled_preview_only = true
	var composed := get_display_image_copy()
	if (
		_surface_shape_previewing
		and _surface_shape_endpoint_valid
		and _shape_preview_image
		and not _shape_preview_image.is_empty()
	):
		composed.blit_rect(
			_shape_preview_image,
			Rect2i(Vector2i.ZERO, _shape_preview_image.get_size()),
			_shape_preview_rect.position
		)
	return _get_document_region(composed)


func _get_scaled_surface_shape_preview_image(maximum_dimension: int) -> Image:
	var base_preview: Image = _get_surface_shape_base_preview(maximum_dimension)
	if not base_preview or base_preview.is_empty():
		return null
	var composed: Image = base_preview.duplicate()
	if (
		not _surface_shape_previewing
		or not _surface_shape_endpoint_valid
		or not _shape_preview_image
		or _shape_preview_image.is_empty()
		or not _shape_preview_rect.has_area()
	):
		return composed
	var preview_bounds := _shape_preview_rect.intersection(_document_rect)
	if not preview_bounds.has_area() or not _document_rect.has_area():
		return composed
	var source_rect := Rect2i(preview_bounds.position - _shape_preview_rect.position, preview_bounds.size)
	var preview_region: Image = _shape_preview_image.get_region(source_rect)
	var output_size: Vector2i = composed.get_size()
	var document_size: Vector2i = _document_rect.size
	var relative_start := Vector2(preview_bounds.position - _document_rect.position) / Vector2(document_size)
	var relative_end := Vector2(preview_bounds.end - _document_rect.position) / Vector2(document_size)
	var destination_start := Vector2i(floori(relative_start.x * output_size.x), floori(relative_start.y * output_size.y))
	var destination_end := Vector2i(ceili(relative_end.x * output_size.x), ceili(relative_end.y * output_size.y))
	var destination_rect := Rect2i(
		destination_start,
		(destination_end - destination_start).max(Vector2i.ONE)
	).intersection(Rect2i(Vector2i.ZERO, output_size))
	if not destination_rect.has_area():
		return composed
	preview_region.resize(destination_rect.size.x, destination_rect.size.y, Image.INTERPOLATE_BILINEAR)
	composed.blit_rect(
		preview_region,
		Rect2i(Vector2i.ZERO, preview_region.get_size()),
		destination_rect.position
	)
	return composed


func _get_surface_shape_base_preview(maximum_dimension: int) -> Image:
	var resolved_maximum := maxi(1, maximum_dimension)
	if (
		_surface_shape_base_preview_image
		and not _surface_shape_base_preview_image.is_empty()
		and _surface_shape_base_preview_max_dimension == resolved_maximum
	):
		return _surface_shape_base_preview_image
	var base_preview: Image = get_document_display_image_copy()
	if not base_preview or base_preview.is_empty():
		return null
	var largest_dimension := maxi(base_preview.get_width(), base_preview.get_height())
	if largest_dimension > resolved_maximum:
		var scale := float(resolved_maximum) / float(largest_dimension)
		base_preview.resize(
			maxi(1, roundi(float(base_preview.get_width()) * scale)),
			maxi(1, roundi(float(base_preview.get_height()) * scale)),
			Image.INTERPOLATE_BILINEAR
		)
	_surface_shape_base_preview_image = base_preview
	_surface_shape_base_preview_max_dimension = resolved_maximum
	return _surface_shape_base_preview_image


func _clear_surface_shape_base_preview() -> void:
	_surface_shape_base_preview_image = null
	_surface_shape_base_preview_max_dimension = 0


func _get_lightweight_surface_shape_preview_image(maximum_dimension: int) -> Image:
	var base_preview: Image = _get_surface_shape_base_preview(maximum_dimension)
	if not base_preview or base_preview.is_empty():
		return null
	var composed: Image = base_preview.duplicate()
	if not _surface_shape_endpoint_valid or not _document_rect.has_area():
		return composed
	var endpoints := _get_active_shape_endpoints()
	var output_size: Vector2i = composed.get_size()
	var scale := Vector2(output_size) / Vector2(_document_rect.size)
	var from_pixel := Vector2i(
		roundi(float(endpoints[0].x - _document_rect.position.x) * scale.x),
		roundi(float(endpoints[0].y - _document_rect.position.y) * scale.y)
	)
	var to_pixel := Vector2i(
		roundi(float(endpoints[1].x - _document_rect.position.x) * scale.x),
		roundi(float(endpoints[1].y - _document_rect.position.y) * scale.y)
	)
	var settings: Dictionary = _surface_shape_settings
	var preview_brush_size := maxi(1, roundi(float(settings.get("brush_size", brush_size)) * minf(scale.x, scale.y)))
	var preview_fill_mode := int(settings.get("shape_fill_mode", shape_fill_mode))
	var preview_outline: Color = settings.get("brush_color", brush_color)
	var preview_fill: Color = (
		settings.get("background_color", background_color)
		if preview_fill_mode == ShapeFillMode.BACKGROUND
		else preview_outline
	)
	_native_draw_shape_on_image(
		composed,
		active_tool,
		from_pixel,
		to_pixel,
		preview_brush_size,
		preview_outline,
		preview_fill_mode,
		preview_fill
	)
	return composed


func commit_surface_shape_preview() -> bool:
	if not editing_enabled or not _surface_shape_previewing or not _surface_shape_endpoint_valid:
		cancel_surface_shape_preview()
		return false
	return _commit_current_shape()


func cancel_surface_shape_preview() -> bool:
	if not _surface_shape_previewing and not _is_shape_previewing:
		return false
	_surface_shape_previewing = false
	_surface_shape_endpoint_valid = false
	_surface_shape_scaled_preview_only = false
	_use_lightweight_shape_preview = false
	_surface_shape_settings.clear()
	_clear_surface_shape_base_preview()
	_is_shape_previewing = false
	_clear_shape_preview_image()
	_set_canvas_mouse_hidden(false)
	queue_redraw()
	return true


func is_surface_shape_previewing() -> bool:
	return _surface_shape_previewing


func _clip_image_pixel(pixel: Vector2i) -> Vector2i:
	return Vector2i(
		clampi(pixel.x, 0, maxi(0, _image.get_width() - 1)),
		clampi(pixel.y, 0, maxi(0, _image.get_height() - 1))
	)


func _capture_shape_raster_settings() -> Dictionary:
	return {
		"brush_color": brush_color,
		"background_color": background_color,
		"brush_size": brush_size,
		"alpha_lock": alpha_lock,
		"mirror_mode": mirror_mode,
		"stroke_overlap_enabled": stroke_overlap_enabled,
		"brush_head": brush_head,
		"brush_touch_pixels": brush_touch_pixels,
		"brush_hardness": brush_hardness,
		"pixel_perfect": pixel_perfect,
		"shape_fill_mode": shape_fill_mode,
	}


func _apply_shape_raster_settings(settings: Dictionary) -> void:
	brush_color = settings.get("brush_color", brush_color)
	background_color = settings.get("background_color", background_color)
	brush_size = int(settings.get("brush_size", brush_size))
	alpha_lock = bool(settings.get("alpha_lock", alpha_lock))
	mirror_mode = int(settings.get("mirror_mode", mirror_mode))
	stroke_overlap_enabled = bool(settings.get("stroke_overlap_enabled", stroke_overlap_enabled))
	brush_head = int(settings.get("brush_head", brush_head))
	brush_touch_pixels = bool(settings.get("brush_touch_pixels", brush_touch_pixels))
	brush_hardness = float(settings.get("brush_hardness", brush_hardness))
	pixel_perfect = bool(settings.get("pixel_perfect", pixel_perfect))
	shape_fill_mode = int(settings.get("shape_fill_mode", shape_fill_mode))


func resize_canvas(new_size: Vector2i, keep_pixels: bool) -> Image:
	if not editing_enabled:
		return get_image_copy()
	finish_text_draft(true)
	new_size = Vector2i(
		clampi(new_size.x, MIN_IMAGE_SIZE, MAX_IMAGE_SIZE),
		clampi(new_size.y, MIN_IMAGE_SIZE, MAX_IMAGE_SIZE)
	)
	var previous_image := get_image_copy()
	var resized_image := Image.create_empty(new_size.x, new_size.y, false, Image.FORMAT_RGBA8)
	resized_image.fill(Color(0, 0, 0, 0))
	if keep_pixels:
		var copy_size := Vector2i(
			mini(previous_image.get_width(), new_size.x),
			mini(previous_image.get_height(), new_size.y)
		)
		resized_image.blit_rect(previous_image, Rect2i(Vector2i.ZERO, copy_size), Vector2i.ZERO)
	_image = resized_image
	_workspace_origin = Vector2i.ZERO
	_document_rect = Rect2i(Vector2i.ZERO, new_size)
	_refresh_display_texture()
	_has_crop_preview = false
	_crop_preview_rect = Rect2i()
	_clear_selection()
	_clear_floating_selection(false)
	_clamp_pan_offset()
	canvas_size_changed.emit(get_canvas_size())
	queue_redraw()
	return previous_image


func scale_image(new_size: Vector2i, interpolation := ScaleInterpolation.NEAREST) -> bool:
	if (
		not editing_enabled
		or new_size.x < MIN_IMAGE_SIZE
		or new_size.y < MIN_IMAGE_SIZE
		or new_size.x > MAX_IMAGE_SIZE
		or new_size.y > MAX_IMAGE_SIZE
		or new_size == get_canvas_size()
		or interpolation < ScaleInterpolation.NEAREST
		or interpolation > ScaleInterpolation.BILINEAR
	):
		return false
	finish_text_draft(true)
	var previous_image := get_image_copy()
	var scaled_image := _resample_image(previous_image, new_size, interpolation)
	if not scaled_image or scaled_image.is_empty():
		return false
	if scaled_image.get_format() != Image.FORMAT_RGBA8:
		scaled_image.convert(Image.FORMAT_RGBA8)
	_image = scaled_image
	_workspace_origin = Vector2i.ZERO
	_document_rect = Rect2i(Vector2i.ZERO, new_size)
	_refresh_display_texture()
	_has_crop_preview = false
	_crop_preview_rect = Rect2i()
	_clear_selection()
	_clear_floating_selection(false)
	_clamp_pan_offset()
	canvas_size_changed.emit(get_canvas_size())
	image_changed.emit(get_image_copy())
	selection_cleared.emit()
	stroke_committed.emit(previous_image)
	queue_redraw()
	return true


func _resample_image(source: Image, new_size: Vector2i, interpolation: int) -> Image:
	var result := Image.create_empty(new_size.x, new_size.y, false, Image.FORMAT_RGBA8)
	var source_size := Vector2i(source.get_width(), source.get_height())
	for target_y in range(new_size.y):
		var source_y := (float(target_y) + 0.5) * float(source_size.y) / float(new_size.y) - 0.5
		for target_x in range(new_size.x):
			var source_x := (float(target_x) + 0.5) * float(source_size.x) / float(new_size.x) - 0.5
			var color: Color
			if interpolation == ScaleInterpolation.NEAREST:
				color = source.get_pixel(
					clampi(roundi(source_x), 0, source_size.x - 1),
					clampi(roundi(source_y), 0, source_size.y - 1)
				)
			else:
				color = _sample_bilinear_premultiplied(source, source_x, source_y)
			result.set_pixel(target_x, target_y, color)
	return result


func _sample_bilinear_premultiplied(source: Image, source_x: float, source_y: float) -> Color:
	var left := floori(source_x)
	var top := floori(source_y)
	var right := left + 1
	var bottom := top + 1
	var weight_x := source_x - float(left)
	var weight_y := source_y - float(top)
	left = clampi(left, 0, source.get_width() - 1)
	right = clampi(right, 0, source.get_width() - 1)
	top = clampi(top, 0, source.get_height() - 1)
	bottom = clampi(bottom, 0, source.get_height() - 1)
	var top_color := _lerp_premultiplied(
		_premultiply_color(source.get_pixel(left, top)),
		_premultiply_color(source.get_pixel(right, top)),
		weight_x
	)
	var bottom_color := _lerp_premultiplied(
		_premultiply_color(source.get_pixel(left, bottom)),
		_premultiply_color(source.get_pixel(right, bottom)),
		weight_x
	)
	var premultiplied := _lerp_premultiplied(top_color, bottom_color, weight_y)
	if premultiplied.a <= 0.0:
		return Color(0, 0, 0, 0)
	return Color(
		premultiplied.r / premultiplied.a,
		premultiplied.g / premultiplied.a,
		premultiplied.b / premultiplied.a,
		premultiplied.a
	)


func _premultiply_color(color: Color) -> Color:
	return Color(color.r * color.a, color.g * color.a, color.b * color.a, color.a)


func _lerp_premultiplied(from: Color, to: Color, weight: float) -> Color:
	return Color(
		lerpf(from.r, to.r, weight),
		lerpf(from.g, to.g, weight),
		lerpf(from.b, to.b, weight),
		lerpf(from.a, to.a, weight)
	)


func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
	return _drop_data_might_contain_image(data) or _drop_data_might_contain_3d_mesh(data)


func _drop_data(_at_position: Vector2, data: Variant) -> void:
	image_drop_requested.emit(data)


func _drop_data_might_contain_image(data: Variant) -> bool:
	if data is String:
		return _is_supported_drop_image_path(data)
	if data is Texture2D:
		return true
	if data is Resource:
		return _is_supported_drop_image_path(data.resource_path)
	if data is Dictionary:
		if data.has("files") or data.has("paths") or data.has("path") or data.has("resource") or data.has("nodes"):
			return true
	if data is Array:
		for item in data:
			if _drop_data_might_contain_image(item):
				return true
	return false


func _drop_data_might_contain_3d_mesh(data: Variant) -> bool:
	if data is Mesh or data is MeshInstance3D:
		return true
	if data is String:
		return data.strip_edges().begins_with("res://")
	if data is Dictionary:
		for key in ["nodes", "resource", "resource_path", "mesh"]:
			if data.has(key):
				return true
	if data is Array:
		for item in data:
			if _drop_data_might_contain_3d_mesh(item):
				return true
	return false


func _is_supported_drop_image_path(path: String) -> bool:
	var normalized_path := path.strip_edges()
	if normalized_path.is_empty():
		return false
	if normalized_path.begins_with("res://"):
		return normalized_path.get_extension().to_lower() in ["png", "jpg", "jpeg", "webp", "bmp", "tga", "svg"]
	normalized_path = normalized_path.replace("\\", "/")
	if normalized_path.begins_with("file:///"):
		normalized_path = normalized_path.substr(8)
		if OS.get_name() == "Windows" and normalized_path.length() > 2 and normalized_path[0] == "/" and normalized_path[2] == ":":
			normalized_path = normalized_path.substr(1)
	if not FileAccess.file_exists(normalized_path):
		return false
	return normalized_path.get_extension().to_lower() in ["png", "jpg", "jpeg", "webp", "bmp", "tga", "svg"]


# Public document, crop, selection, and view commands used by the dock.
func clear_canvas() -> Image:
	if not editing_enabled:
		return get_image_copy()
	finish_text_draft(true)
	var previous_image := get_image_copy()
	_clear_selection()
	_clear_floating_selection(false)
	_clear_image(Color(0, 0, 0, 0))
	return previous_image


func has_active_selection() -> bool:
	return _has_selection or _has_floating_selection


func has_floating_selection() -> bool:
	return _has_floating_selection or _is_transforming_selection


func begin_imported_floating_selection(image: Image) -> bool:
	if not editing_enabled or not image or image.is_empty() or has_floating_selection():
		return false
	var floating_image := image.duplicate()
	if floating_image.has_mipmaps():
		floating_image.clear_mipmaps()
	if floating_image.get_format() != Image.FORMAT_RGBA8:
		floating_image.convert(Image.FORMAT_RGBA8)
	var floating_size: Vector2i = floating_image.get_size()
	var floating_position := _get_centered_paste_position(floating_size)
	_clear_selection()
	_set_floating_selection(
		floating_image,
		Rect2i(floating_position, floating_size),
		null,
		get_image_copy()
	)
	# The dock owns the single layer-level history entry for an imported image.
	# Suppress the canvas-level pixel entry when the floating pixels are committed.
	_floating_history_recorded = true
	selection_committed.emit(_selection_rect)
	queue_redraw()
	return true


func cancel_imported_floating_selection() -> bool:
	if _is_transforming_selection:
		_cancel_selection_transform()
	if not _has_floating_selection:
		return false
	var restore_image := _floating_cancel_image
	_clear_floating_selection(false)
	if restore_image:
		_image = restore_image.duplicate()
		_refresh_display_texture()
	_clear_selection()
	selection_cleared.emit()
	image_changed.emit(get_image_copy())
	floating_selection_canceled.emit()
	queue_redraw()
	return true


func frame_floating_selection() -> void:
	if not _has_floating_selection:
		return
	var viewport_size := _get_drawable_viewport_size()
	var available := viewport_size - Vector2(32.0, 32.0)
	var image_size := Vector2(_image.get_size())
	var floating_size := Vector2(_floating_rect.size)
	if available.x <= 0.0 or available.y <= 0.0 or image_size.x <= 0.0 or image_size.y <= 0.0:
		return
	if floating_size.x <= 0.0 or floating_size.y <= 0.0:
		return
	var fit_scale := _get_fit_scale_for_viewport(viewport_size)
	if fit_scale <= 0.0:
		return
	var floating_fit_scale := minf(available.x / floating_size.x, available.y / floating_size.y)
	zoom_multiplier = floating_fit_scale / fit_scale
	_pan_offset = Vector2.ZERO
	_clamp_pan_offset()
	queue_redraw()


func get_selection_crop_rect() -> Rect2i:
	var workspace_rect := Rect2i()
	if _has_floating_selection:
		workspace_rect = _clip_pixel_rect(_floating_rect)
	elif not _has_selection:
		return Rect2i()
	else:
		workspace_rect = _clip_pixel_rect(_selection_rect)
		if workspace_rect.has_area() and _selection_mask:
			var occupied := _get_mask_occupied_rect(_selection_mask)
			if not occupied.has_area():
				return Rect2i()
			workspace_rect = _clip_pixel_rect(Rect2i(_selection_rect.position + occupied.position, occupied.size))
	workspace_rect = workspace_rect.intersection(_document_rect)
	return Rect2i(workspace_rect.position - _document_rect.position, workspace_rect.size) if workspace_rect.has_area() else Rect2i()


func get_transparent_bounds() -> Rect2i:
	var image := get_image_copy()
	var left := image.get_width()
	var top := image.get_height()
	var right := -1
	var bottom := -1
	for y in range(image.get_height()):
		for x in range(image.get_width()):
			if image.get_pixel(x, y).a8 > 0:
				left = mini(left, x)
				top = mini(top, y)
				right = maxi(right, x)
				bottom = maxi(bottom, y)
	if right < left or bottom < top:
		return Rect2i()
	return Rect2i(Vector2i(left, top), Vector2i(right - left + 1, bottom - top + 1))


func begin_crop_preview(pixel_rect: Rect2i) -> Rect2i:
	return update_crop_preview(pixel_rect)


func update_crop_preview(pixel_rect: Rect2i) -> Rect2i:
	var document_rect := pixel_rect.intersection(Rect2i(Vector2i.ZERO, _document_rect.size))
	_crop_preview_rect = Rect2i(_document_rect.position + document_rect.position, document_rect.size)
	_has_crop_preview = _crop_preview_rect.size.x > 0 and _crop_preview_rect.size.y > 0
	queue_redraw()
	return document_rect


func cancel_crop_preview() -> bool:
	if not _has_crop_preview:
		return false
	_has_crop_preview = false
	_crop_preview_rect = Rect2i()
	queue_redraw()
	return true


func has_crop_preview() -> bool:
	return _has_crop_preview


func get_crop_preview_rect() -> Rect2i:
	return Rect2i(_crop_preview_rect.position - _document_rect.position, _crop_preview_rect.size) if _has_crop_preview else Rect2i()


func get_crop_preview_image() -> Image:
	if not _has_crop_preview:
		return Image.create_empty(1, 1, false, Image.FORMAT_RGBA8)
	return get_image_copy().get_region(_crop_preview_rect)


func crop_to_selection() -> bool:
	return editing_enabled and crop_to_rect(get_selection_crop_rect())


func trim_transparent_bounds() -> bool:
	if not editing_enabled:
		return false
	finish_text_draft(true)
	return crop_to_rect(get_transparent_bounds())


func apply_crop_preview() -> bool:
	if not editing_enabled or not _has_crop_preview:
		return false
	return crop_to_rect(_crop_preview_rect)


func crop_to_rect(pixel_rect: Rect2i) -> bool:
	if not editing_enabled:
		return false
	var crop_rect := _clip_pixel_rect(pixel_rect)
	var full_rect := Rect2i(Vector2i.ZERO, _image.get_size())
	if crop_rect.size.x <= 0 or crop_rect.size.y <= 0 or crop_rect == full_rect:
		return false
	finish_text_draft(true)
	var previous_image := get_image_copy()
	var cropped_image := previous_image.get_region(crop_rect)
	if cropped_image.is_empty():
		return false
	if cropped_image.get_format() != Image.FORMAT_RGBA8:
		cropped_image.convert(Image.FORMAT_RGBA8)
	_image = cropped_image
	_refresh_display_texture()
	_has_crop_preview = false
	_crop_preview_rect = Rect2i()
	_clear_selection()
	_clear_floating_selection(false)
	_clamp_pan_offset()
	canvas_size_changed.emit(get_canvas_size())
	image_changed.emit(get_image_copy())
	selection_cleared.emit()
	stroke_committed.emit(previous_image)
	queue_redraw()
	return true


func has_clipboard_image() -> bool:
	return _clipboard_image != null and not _clipboard_image.is_empty()


func get_clipboard_image_copy() -> Image:
	return _clipboard_image.duplicate() if has_clipboard_image() else null


func set_clipboard_image(image: Image) -> bool:
	if not image or image.is_empty():
		return false
	_clipboard_image = image.duplicate()
	if _clipboard_image.get_format() != Image.FORMAT_RGBA8:
		_clipboard_image.convert(Image.FORMAT_RGBA8)
	return true


func select_all() -> bool:
	if _has_floating_selection:
		_commit_floating_selection()
	_selection_rect = Rect2i(Vector2i.ZERO, _image.get_size())
	_selection_mask = null
	_has_selection = true
	selection_committed.emit(_selection_rect)
	queue_redraw()
	return true


func copy_selection() -> bool:
	if _has_floating_selection:
		_clipboard_image = _get_rotated_floating_image()
		return true
	if not _has_selection:
		return false

	var clipped_rect := _clip_pixel_rect(_selection_rect)
	if clipped_rect.size.x <= 0 or clipped_rect.size.y <= 0:
		return false

	_clipboard_image = _copy_selected_image()
	return true


func cut_selection() -> bool:
	if not editing_enabled:
		return false
	if _has_floating_selection:
		var previous_image := get_image_copy()
		_clipboard_image = _get_rotated_floating_image()
		_clear_floating_selection()
		_clear_selection()
		stroke_committed.emit(previous_image)
		floating_selection_canceled.emit()
		queue_redraw()
		return true
	if not _has_selection:
		return false
	if not copy_selection():
		return false

	var previous_image := get_image_copy()
	_clear_selected_pixels()
	_refresh_texture()
	stroke_committed.emit(previous_image)
	return true


func paste_selection() -> bool:
	if not editing_enabled or not has_clipboard_image():
		return false

	var previous_image := get_image_copy()
	var paste_size := Vector2i(_clipboard_image.get_width(), _clipboard_image.get_height())
	var paste_position := _selection_rect.position if _has_selection else _get_centered_paste_position(paste_size)
	paste_position = _clamp_rect_position(paste_position, paste_size)
	_set_floating_selection(_clipboard_image.duplicate(), Rect2i(paste_position, paste_size))
	_selection_rect = Rect2i(paste_position, paste_size)
	_has_selection = true
	selection_committed.emit(_selection_rect)
	stroke_committed.emit(previous_image)
	_floating_history_recorded = true
	queue_redraw()
	return true


func duplicate_selection() -> bool:
	if not editing_enabled or not has_active_selection():
		return false
	if _has_floating_selection:
		_commit_floating_selection()
	var selected_image := _copy_selected_image()
	var selected_mask := _selection_mask.duplicate() if _selection_mask else null
	if not selected_image or selected_image.is_empty():
		return false
	var previous_image := get_image_copy()
	_set_floating_selection(selected_image, _clip_pixel_rect(_selection_rect), selected_mask, previous_image)
	stroke_committed.emit(previous_image)
	_floating_history_recorded = true
	selection_committed.emit(_selection_rect)
	queue_redraw()
	return true


func rotate_selection_clockwise() -> bool:
	return editing_enabled and _rotate_selection_quarter_turn(true)


func rotate_selection_counterclockwise() -> bool:
	return editing_enabled and _rotate_selection_quarter_turn(false)


func rotate_selection_degrees(degrees: float) -> bool:
	if not editing_enabled or not has_active_selection():
		return false
	var normalized := fposmod(degrees, 360.0)
	if is_zero_approx(normalized) or is_equal_approx(normalized, 360.0):
		return false
	if is_equal_approx(normalized, 90.0):
		return _rotate_selection_quarter_turn(true)
	if is_equal_approx(normalized, 270.0):
		return _rotate_selection_quarter_turn(false)
	var previous_image := get_image_copy()
	var source_rect := _floating_rect if _has_floating_selection else _clip_pixel_rect(_selection_rect)
	var source_image := _get_rotated_floating_image() if _has_floating_selection else _copy_selected_image()
	var source_mask := _floating_mask.duplicate() if _floating_mask != null else (_selection_mask.duplicate() if _selection_mask != null else null)
	if _has_floating_selection and source_mask != null and not is_zero_approx(_floating_angle):
		source_mask = _rotate_image_nearest(source_mask, _floating_angle)
	if source_image == null or source_image.is_empty() or source_rect.size.x <= 0 or source_rect.size.y <= 0:
		return false
	if not _has_floating_selection:
		_clear_selected_pixels()
	var rotated_image := _rotate_image_nearest(source_image, deg_to_rad(normalized))
	var rotated_mask := _rotate_image_nearest(source_mask, deg_to_rad(normalized)) if source_mask != null else null
	var center_twice := source_rect.position * 2 + source_rect.size
	var rotated_size := Vector2i(rotated_image.get_width(), rotated_image.get_height())
	var rotated_position := Vector2i(
		floori(float(center_twice.x - rotated_size.x) * 0.5),
		floori(float(center_twice.y - rotated_size.y) * 0.5)
	)
	rotated_position = _clamp_rect_position_partial(rotated_position, rotated_size)
	_set_floating_selection(rotated_image, Rect2i(rotated_position, rotated_size), rotated_mask, previous_image)
	stroke_committed.emit(previous_image)
	_floating_history_recorded = true
	selection_committed.emit(_selection_rect)
	_refresh_texture()
	return true


func nudge_selection(delta: Vector2i, begin_sequence := true, end_sequence := true) -> bool:
	if not editing_enabled or not has_active_selection() or delta == Vector2i.ZERO:
		return false
	if begin_sequence or not _selection_nudge_previous_image:
		_selection_nudge_previous_image = get_image_copy()
	if not _has_floating_selection:
		var selected_image := _copy_selected_image()
		var selected_mask := _selection_mask.duplicate() if _selection_mask else null
		_clear_selected_pixels()
		_set_floating_selection(selected_image, _clip_pixel_rect(_selection_rect), selected_mask, _selection_nudge_previous_image)
	var next_position := _floating_rect.position + delta
	if _can_snap_to_grid():
		next_position = _snap_image_pixel(next_position)
	next_position = _clamp_rect_position_partial(next_position, _floating_rect.size)
	if next_position == _floating_rect.position:
		if end_sequence:
			_selection_nudge_previous_image = null
		return false
	_floating_rect.position = next_position
	_selection_rect = _floating_rect
	selection_committed.emit(_selection_rect)
	queue_redraw()
	if end_sequence:
		stroke_committed.emit(_selection_nudge_previous_image)
		_floating_history_recorded = true
		_selection_nudge_previous_image = null
	return true


func finish_selection_nudge_sequence() -> void:
	if _selection_nudge_previous_image:
		stroke_committed.emit(_selection_nudge_previous_image)
		_floating_history_recorded = true
		_selection_nudge_previous_image = null


func commit_active_selection_transform() -> bool:
	if not editing_enabled:
		return false
	if _is_transforming_selection:
		_commit_selection_transform()
		return true
	if _has_floating_selection:
		_commit_floating_selection()
		return true
	return false


func get_tile_preview_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	var center := _get_image_rect()
	for tile_y in range(-1, 2):
		for tile_x in range(-1, 2):
			rects.push_back(Rect2(
				center.position + Vector2(tile_x * center.size.x, tile_y * center.size.y),
				center.size
			))
	return rects


func flip_selection_horizontal() -> bool:
	return editing_enabled and _flip_selection(true)


func flip_selection_vertical() -> bool:
	return editing_enabled and _flip_selection(false)


func delete_active_selection() -> bool:
	if not editing_enabled:
		return false
	if _has_floating_selection:
		var restore_image := _floating_cancel_image
		_clear_floating_selection()
		if restore_image:
			_image = restore_image.duplicate()
			_refresh_display_texture()
			_clear_selection()
			selection_cleared.emit()
			image_changed.emit(get_image_copy())
			queue_redraw()
		floating_selection_canceled.emit()
		return true
	if not _has_selection:
		return false

	var previous_image := get_image_copy()
	_clear_selected_pixels()
	_refresh_texture()
	stroke_committed.emit(previous_image)
	return true


func cancel_active_selection_or_preview() -> bool:
	if cancel_gradient():
		gradient_gesture_finished.emit()
		return true
	if _is_shape_previewing:
		if _surface_shape_previewing:
			cancel_surface_shape_preview()
		else:
			_is_shape_previewing = false
			_use_lightweight_shape_preview = false
			_clear_shape_preview_image()
			_set_canvas_mouse_hidden(false)
			queue_redraw()
		return true
	if _is_selecting or _is_lasso_selecting:
		_clear_selection()
		selection_cleared.emit()
		queue_redraw()
		return true
	if _is_transforming_selection:
		_cancel_selection_transform()
		return true
	if _is_drawing:
		_cancel_stroke()
		return true
	if _has_floating_selection:
		var restore_image := _floating_cancel_image
		_clear_floating_selection()
		if restore_image:
			_image = restore_image.duplicate()
			_refresh_display_texture()
			_clear_selection()
			selection_cleared.emit()
			image_changed.emit(get_image_copy())
			queue_redraw()
		floating_selection_canceled.emit()
		return true
	if _has_selection:
		_clear_selection()
		selection_cleared.emit()
		queue_redraw()
		return true
	if _has_preview:
		_has_preview = false
		queue_redraw()
		return true
	return false


func zoom_in() -> void:
	set_zoom(zoom_multiplier * ZOOM_STEP)


func zoom_out() -> void:
	set_zoom(zoom_multiplier / ZOOM_STEP)


func reset_view() -> void:
	zoom_multiplier = 1.0
	_pan_offset = Vector2.ZERO
	queue_redraw()


func set_zoom(value: float) -> void:
	_zoom_at_position(value, _get_drawable_viewport_size() * 0.5)


func get_zoom_percent() -> int:
	var fit_scale := _get_fit_scale_for_viewport(_get_drawable_viewport_size())
	if fit_scale <= 0.0:
		return roundi(zoom_multiplier * 100.0)
	return roundi(fit_scale * zoom_multiplier * 100.0)


func get_max_zoom() -> float:
	var viewport_size := _get_drawable_viewport_size()
	var fit_scale := _get_fit_scale_for_viewport(viewport_size)
	if fit_scale <= 0.0:
		return MAX_ZOOM_SAFETY_CEILING
	return clampf(
		_get_max_pixel_scale(viewport_size) / fit_scale,
		MIN_ZOOM,
		MAX_ZOOM_SAFETY_CEILING
	)


func get_max_zoom_percent() -> int:
	var viewport_size := _get_drawable_viewport_size()
	var fit_scale := _get_fit_scale_for_viewport(viewport_size)
	if fit_scale <= 0.0:
		return roundi(MAX_ZOOM_SAFETY_CEILING * 100.0)
	return roundi(fit_scale * get_max_zoom() * 100.0)


func can_zoom_in() -> bool:
	var maximum_zoom := get_max_zoom()
	return zoom_multiplier < maximum_zoom and not is_equal_approx(zoom_multiplier, maximum_zoom)


func can_zoom_out() -> bool:
	return zoom_multiplier > MIN_ZOOM and not is_equal_approx(zoom_multiplier, MIN_ZOOM)


# Text draft API and shared layout/raster model.
func has_text_draft() -> bool:
	return _has_text_draft


func get_selected_text_draft_value() -> String:
	if not _has_text_draft or not _text_editor or not _text_editor.has_selection():
		return ""
	var from_index := _text_line_column_to_global_index(
		_text_editor.get_selection_from_line(),
		_text_editor.get_selection_from_column()
	)
	var to_index := _text_line_column_to_global_index(
		_text_editor.get_selection_to_line(),
		_text_editor.get_selection_to_column()
	)
	if from_index > to_index:
		var swap := from_index
		from_index = to_index
		to_index = swap
	return _text_editor.text.substr(from_index, to_index - from_index)


func get_text_draft_image_copy(refresh_raster := true) -> Image:
	if not _has_text_draft:
		return null
	if refresh_raster: _refresh_text_raster()
	if not _text_preview_image or _text_preview_image.is_empty():
		return null
	var copied_image := Image.create_empty(
		_text_preview_image.get_width(),
		_text_preview_image.get_height(),
		false,
		Image.FORMAT_RGBA8
	)
	copied_image.fill(Color.TRANSPARENT)
	var has_visible_pixel := false
	for y in range(copied_image.get_height()):
		for x in range(copied_image.get_width()):
			var composed := Color.TRANSPARENT
			if text_fill_mode == TextFillMode.BACKGROUND and _text_background_preview_image:
				var background_source := background_color
				background_source.a *= _text_background_preview_image.get_pixel(x, y).a
				if background_source.a > 0.0:
					composed = _alpha_blend(background_source, composed)
			var glyph_source := brush_color
			glyph_source.a *= _text_preview_image.get_pixel(x, y).a
			if glyph_source.a > 0.0:
				composed = _alpha_blend(glyph_source, composed)
			if composed.a > 0.0:
				has_visible_pixel = true
				copied_image.set_pixel(x, y, composed)
	return copied_image if has_visible_pixel else null


func copy_text_draft_contextual() -> bool:
	if not _has_text_draft or not _text_editor:
		return false
	if _text_editor.has_selection():
		var selected_text := get_selected_text_draft_value()
		if selected_text.is_empty():
			return false
		DisplayServer.clipboard_set(selected_text)
		text_draft_copied.emit(false)
		return true
	var copied_image := get_text_draft_image_copy()
	if not set_clipboard_image(copied_image):
		return false
	text_draft_copied.emit(true)
	return true


func rotate_text_draft_degrees(degrees: float) -> bool:
	if not (editing_enabled or text_editing_enabled) or not _has_text_draft or not is_finite(degrees) or is_zero_approx(degrees):
		return false
	_text_rotation = wrapf(_text_rotation + deg_to_rad(degrees), -PI, PI)
	_refresh_text_rotated_preview()
	_reset_text_caret_blink()
	queue_redraw()
	return true


func focus_text_editor() -> void:
	if _has_text_draft and _text_editor:
		_text_editor.grab_focus()
		_reset_text_caret_blink()


func create_text_draft(pixel_rect: Rect2i, initial_text := "") -> void:
	if not _prepare_drawing_destination(): return
	if not (editing_enabled or text_editing_enabled):
		return
	if _has_text_draft:
		finish_text_draft(true)
	_text_box = Rect2i(
		pixel_rect.position,
		Vector2i(maxi(TEXT_MIN_BOX_SIZE.x, pixel_rect.size.x), maxi(TEXT_MIN_BOX_SIZE.y, pixel_rect.size.y))
	)
	_has_text_draft = true
	if text_layer_mode and _has_selection:
		_text_layer_mask = Image.create_empty(_image.get_width(), _image.get_height(), false, Image.FORMAT_RGBA8)
		if _selection_mask:
			_text_layer_mask.blit_rect(_selection_mask, Rect2i(Vector2i.ZERO, _selection_mask.get_size()), _selection_rect.position)
		else:
			_text_layer_mask.fill_rect(_selection_rect, Color.WHITE)
	_text_rotation = 0.0
	_text_drag_mode = TextDragMode.NONE
	_text_editor.text = initial_text
	_text_editor.visible = true
	_reset_text_caret_blink()
	_refresh_text_layout()
	text_draft_started.emit()
	call_deferred("focus_text_editor")


func commit_text_draft() -> bool:
	if not (editing_enabled or text_editing_enabled) or not _has_text_draft:
		return false
	if not _text_editor or _text_editor.text.strip_edges().is_empty():
		_clear_text_draft(false)
		text_draft_finished.emit(false)
		return false
	_refresh_text_raster()
	if text_layer_mode:
		var payload := _get_text_layer_payload()
		_clear_text_draft(false)
		text_layer_commit_requested.emit(payload)
		text_draft_finished.emit(true)
		queue_redraw()
		return true
	var coverage_image: Image = _text_preview_image.duplicate() if _text_preview_image else _get_text_coverage_image()
	if not _text_coverage_has_visible_glyphs(coverage_image):
		_clear_text_draft(false)
		text_draft_finished.emit(false)
		return false

	var previous_image := get_image_copy()
	var changed := false
	var coverage_position: Vector2i = _text_preview_rect.position if _text_preview_image else _text_box.position
	var background_coverage: Image = _text_background_preview_image if text_fill_mode == TextFillMode.BACKGROUND else null
	if background_coverage and not background_coverage.is_empty() and background_color.a > 0.0:
		for source_y in range(background_coverage.get_height()):
			var target_y := coverage_position.y + source_y
			for source_x in range(background_coverage.get_width()):
				var target := Vector2i(coverage_position.x + source_x, target_y)
				if not _can_paint_pixel(target):
					continue
				var background_coverage_alpha := background_coverage.get_pixel(source_x, source_y).a
				if background_coverage_alpha <= 0.0:
					continue
				changed = _paint_pixel(target.x, target.y, background_color, background_coverage_alpha) or changed
	for source_y in range(coverage_image.get_height()):
		var target_y := coverage_position.y + source_y
		for source_x in range(coverage_image.get_width()):
			var target := Vector2i(coverage_position.x + source_x, target_y)
			if not _can_paint_pixel(target):
				continue
			var coverage: float = coverage_image.get_pixel(source_x, source_y).a
			if coverage <= 0.0:
				continue
			changed = _paint_pixel(target.x, target.y, brush_color, coverage) or changed

	_clear_text_draft(false)
	if changed:
		_refresh_texture()
		stroke_committed.emit(previous_image)
	else:
		queue_redraw()
	text_draft_finished.emit(changed)
	return changed


func cancel_text_draft() -> bool:
	if not _has_text_draft:
		return false
	_clear_text_draft(false)
	queue_redraw()
	text_draft_finished.emit(false)
	return true


func finish_text_draft(commit_nonempty := true) -> bool:
	if not _has_text_draft:
		return false
	if commit_nonempty and _text_draft_has_visible_glyphs():
		return commit_text_draft()
	cancel_text_draft()
	return false


func _get_text_layer_payload() -> Dictionary:
	var pixels := Image.create_empty(_image.get_width(), _image.get_height(), false, Image.FORMAT_RGBA8)
	var text_pixels := get_text_draft_image_copy(false)
	if text_pixels: pixels.blit_rect(text_pixels, Rect2i(Vector2i.ZERO, text_pixels.get_size()), _text_preview_rect.position)
	if _text_layer_mask:
		var clipped := Image.create_empty(pixels.get_width(), pixels.get_height(), false, Image.FORMAT_RGBA8)
		clipped.blit_rect_mask(pixels, _text_layer_mask, Rect2i(Vector2i.ZERO, pixels.get_size()), Vector2i.ZERO)
		pixels = clipped
	var font_data := ""
	if text_font is FontFile: font_data = Marshalls.raw_to_base64(text_font.data)
	var recipe := {
		"text": _text_editor.text, "font_data": font_data,
		"font_name": text_font.get_font_name() if text_font else "Theme Default",
		"font_size": text_font_size, "box": [_text_box.position.x, _text_box.position.y, _text_box.size.x, _text_box.size.y],
		"rotation": _text_rotation, "alignment": text_alignment, "wrapping": text_wrapping, "fill": text_fill_mode,
		"color": [brush_color.r, brush_color.g, brush_color.b, brush_color.a],
		"background": [background_color.r, background_color.g, background_color.b, background_color.a],
	}
	return {"recipe": recipe, "image": pixels, "mask": _text_layer_mask, "origin": _workspace_origin, "create_layer": not _text_layer_editing}

func load_text_layer(recipe: Dictionary, origin: Vector2i, mask: Image = null) -> void:
	if not preload("res://addons/GDDraw/gddraw_text_recipe.gd").valid_recipe(recipe): return
	if _has_text_draft: cancel_text_draft()
	text_font = ThemeDB.fallback_font
	if not str(recipe.get("font_data", "")).is_empty():
		var font := FontFile.new()
		font.data = Marshalls.base64_to_raw(recipe.font_data)
		text_font = font
	text_font_size = int(recipe.font_size)
	text_alignment = int(recipe.alignment)
	text_wrapping = int(recipe.wrapping)
	text_fill_mode = int(recipe.fill)
	brush_color = Color(recipe.color[0], recipe.color[1], recipe.color[2], recipe.color[3])
	background_color = Color(recipe.background[0], recipe.background[1], recipe.background[2], recipe.background[3])
	var box: Array = recipe.box
	_loading_text_layer = true
	create_text_draft(Rect2i(Vector2i(box[0], box[1]) + origin - _workspace_origin, Vector2i(box[2], box[3])), recipe.text)
	_loading_text_layer = false
	# Saved scaled boxes can be smaller than the minimum for newly drawn boxes.
	_text_box.size = Vector2i(box[2], box[3])
	_text_layer_editing = true
	_text_layer_mask = null
	if mask:
		_text_layer_mask = Image.create_empty(_image.get_width(), _image.get_height(), false, Image.FORMAT_RGBA8)
		_text_layer_mask.blit_rect(mask, Rect2i(Vector2i.ZERO, mask.get_size()), origin - _workspace_origin)
	_text_rotation = float(recipe.rotation)
	_refresh_text_layout()

func _update_text_layer_preview() -> void:
	if not text_layer_mode or not _has_text_draft or not text_layer_preview_compositor.is_valid(): return
	var payload := _get_text_layer_payload()
	var preview: Image = text_layer_preview_compositor.call(payload.image, payload.origin, payload.create_layer)
	if preview: _text_layer_texture = ImageTexture.create_from_image(preview)
	queue_redraw()

func _build_text_editor() -> void:
	_text_editor = TextEdit.new()
	_text_editor.name = "Text Draft Editor"
	_text_editor.visible = false
	_text_editor.mouse_filter = Control.MOUSE_FILTER_PASS
	_text_editor.focus_mode = Control.FOCUS_ALL
	_text_editor.context_menu_enabled = true
	_text_editor.middle_mouse_paste_enabled = true
	_text_editor.scroll_past_end_of_file = false
	_text_editor.scroll_fit_content_height = false
	_text_editor.scroll_fit_content_width = false
	_text_editor.add_theme_font_override("font", text_font if text_font else ThemeDB.fallback_font)
	for style_name in ["normal", "focus", "read_only"]:
		_text_editor.add_theme_stylebox_override(style_name, StyleBoxEmpty.new())
	for color_name in ["font_color", "font_selected_color", "caret_color", "selection_color", "current_line_color", "background_color"]:
		_text_editor.add_theme_color_override(color_name, Color.TRANSPARENT)
	_text_editor.text_changed.connect(_on_text_editor_text_changed)
	_text_editor.caret_changed.connect(_reset_text_caret_blink)
	_text_editor.focus_entered.connect(_reset_text_caret_blink)
	_text_editor.focus_exited.connect(queue_redraw)
	_text_editor.gui_input.connect(_on_text_editor_gui_input)
	add_child(_text_editor)
	for scroll_bar: ScrollBar in [_text_editor.get_h_scroll_bar(), _text_editor.get_v_scroll_bar()]:
		scroll_bar.modulate = Color.TRANSPARENT
		scroll_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _refresh_text_layout() -> void:
	if not _has_text_draft or not _text_editor:
		return
	_text_paragraph = TextParagraph.new()
	_text_paragraph.alignment = _get_text_horizontal_alignment()
	_text_paragraph.break_flags = TextServer.BREAK_MANDATORY if text_wrapping == TextWrapping.NO_WRAP else (
		TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_GRAPHEME_BOUND
	)
	_text_layout_source = _get_text_editor_display_text()
	_text_paragraph.add_string(_text_layout_source, text_font if text_font else ThemeDB.fallback_font, text_font_size)
	_text_paragraph.width = float(maxi(1, _text_box.size.x))
	_text_editor.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY if text_wrapping == TextWrapping.WORD_WRAP else TextEdit.LINE_WRAPPING_NONE
	_text_editor.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text_editor.add_theme_font_size_override("font_size", maxi(1, roundi(float(text_font_size) * _get_display_scale())))
	_update_text_editor_rect()
	_refresh_text_raster()
	queue_redraw()


func _refresh_text_raster() -> void:
	if not _has_text_draft or not _text_paragraph:
		return
	_text_coverage_image = _rasterize_text_coverage()
	if (
		_text_coverage_texture
		and _text_coverage_texture.get_width() == _text_coverage_image.get_width()
		and _text_coverage_texture.get_height() == _text_coverage_image.get_height()
	):
		_text_coverage_texture.update(_text_coverage_image)
	else:
		_text_coverage_texture = ImageTexture.create_from_image(_text_coverage_image)
	_refresh_text_rotated_preview()
	queue_redraw()


func _refresh_text_rotated_preview() -> void:
	if not _text_coverage_image or _text_coverage_image.is_empty():
		_text_preview_image = null
		_text_preview_texture = null
		_text_preview_rect = Rect2i()
		_text_background_preview_image = null
		_text_background_preview_texture = null
		return
	_text_preview_image = _rotate_image_nearest(_text_coverage_image, _text_rotation)
	var background_source := Image.create_empty(
		_text_coverage_image.get_width(),
		_text_coverage_image.get_height(),
		false,
		Image.FORMAT_RGBA8
	)
	background_source.fill(Color.WHITE)
	_text_background_preview_image = _rotate_image_nearest(background_source, _text_rotation)
	var preview_size := Vector2i(_text_preview_image.get_width(), _text_preview_image.get_height())
	var center_twice := _text_box.position * 2 + _text_box.size
	var preview_position := Vector2i(
		floori(float(center_twice.x - preview_size.x) * 0.5),
		floori(float(center_twice.y - preview_size.y) * 0.5)
	)
	_text_preview_rect = Rect2i(preview_position, preview_size)
	if (
		_text_preview_texture
		and _text_preview_texture.get_width() == preview_size.x
		and _text_preview_texture.get_height() == preview_size.y
	):
		_text_preview_texture.update(_text_preview_image)
	else:
		_text_preview_texture = ImageTexture.create_from_image(_text_preview_image)
	if (
		_text_background_preview_texture
		and _text_background_preview_texture.get_width() == preview_size.x
		and _text_background_preview_texture.get_height() == preview_size.y
	):
		_text_background_preview_texture.update(_text_background_preview_image)
	else:
		_text_background_preview_texture = ImageTexture.create_from_image(_text_background_preview_image)
	_update_text_layer_preview()


func _rasterize_text_coverage() -> Image:
	var raster_size := Vector2i(maxi(1, _text_box.size.x), maxi(1, _text_box.size.y))
	var coverage := Image.create_empty(raster_size.x, raster_size.y, false, Image.FORMAT_RGBA8)
	coverage.fill(Color.TRANSPARENT)
	if not _text_paragraph:
		return coverage
	var text_server := TextServerManager.get_primary_interface()
	var line_top := 0.0
	for line in range(_text_paragraph.get_line_count()):
		var baseline := line_top + _text_paragraph.get_line_ascent(line)
		var pen_x := _text_line_x_offset(line)
		var glyphs = text_server.shaped_text_get_glyphs(_text_paragraph.get_line_rid(line))
		for glyph in glyphs:
			var repeat := maxi(1, int(glyph.get("repeat", 1)))
			var advance := float(glyph.get("advance", 0.0))
			for _repeat_index in range(repeat):
				_rasterize_text_glyph(coverage, glyph, Vector2(pen_x, baseline), text_server)
				pen_x += advance
		line_top += _text_paragraph.get_line_size(line).y
		if line_top >= float(raster_size.y):
			break
	return coverage


func _rasterize_text_glyph(coverage: Image, glyph: Dictionary, pen: Vector2, text_server: TextServer) -> void:
	if (int(glyph.get("flags", 0)) & TEXT_GLYPH_FLAG_SPACE) != 0:
		return
	var font_rid: RID = glyph.get("font_rid", RID())
	if not font_rid.is_valid():
		return
	var glyph_index := int(glyph.get("index", 0))
	var font_pixel_size := int(glyph.get("font_size", text_font_size))
	var font_size := Vector2i(font_pixel_size, 0)
	var glyph_size := Vector2i(text_server.font_get_glyph_size(font_rid, font_size, glyph_index))
	if glyph_size.x <= 0 or glyph_size.y <= 0:
		return
	var texture_index := text_server.font_get_glyph_texture_idx(font_rid, font_size, glyph_index)
	var atlas: Image = text_server.font_get_texture_image(font_rid, font_size, texture_index)
	if not atlas or atlas.is_empty():
		return
	var source_rect: Rect2i = text_server.font_get_glyph_uv_rect(font_rid, font_size, glyph_index)
	var glyph_offset: Vector2 = text_server.font_get_glyph_offset(font_rid, font_size, glyph_index)
	glyph_offset += glyph.get("offset", Vector2.ZERO)
	var destination_origin := Vector2i(roundi(pen.x + glyph_offset.x), roundi(pen.y + glyph_offset.y))
	for source_y in range(glyph_size.y):
		var target_y := destination_origin.y + source_y
		if target_y < 0 or target_y >= coverage.get_height():
			continue
		for source_x in range(glyph_size.x):
			var target_x := destination_origin.x + source_x
			if target_x < 0 or target_x >= coverage.get_width():
				continue
			var atlas_x := source_rect.position.x + source_x
			var atlas_y := source_rect.position.y + source_y
			if atlas_x < 0 or atlas_y < 0 or atlas_x >= atlas.get_width() or atlas_y >= atlas.get_height():
				continue
			var atlas_color := atlas.get_pixel(atlas_x, atlas_y)
			var glyph_coverage := atlas_color.r if atlas.get_format() in [Image.FORMAT_L8, Image.FORMAT_R8] else atlas_color.a
			if glyph_coverage <= 0.0:
				continue
			var existing_alpha := coverage.get_pixel(target_x, target_y).a
			var combined_alpha := glyph_coverage + existing_alpha * (1.0 - glyph_coverage)
			coverage.set_pixel(target_x, target_y, Color(1.0, 1.0, 1.0, combined_alpha))


func _get_text_horizontal_alignment() -> int:
	match text_alignment:
		TextAlignment.CENTER:
			return HORIZONTAL_ALIGNMENT_CENTER
		TextAlignment.RIGHT:
			return HORIZONTAL_ALIGNMENT_RIGHT
	return HORIZONTAL_ALIGNMENT_LEFT


func _update_text_editor_rect() -> void:
	if not _text_editor or not _has_text_draft:
		return
	var current_image_rect := _get_image_rect()
	var current_display_scale := current_image_rect.size.x / float(maxi(1, _image.get_width()))
	var local_rect := Rect2(
		current_image_rect.position + Vector2(_text_box.position) * current_display_scale,
		Vector2(_text_box.size) * current_display_scale
	)
	_text_editor.position = local_rect.position
	_text_editor.size = local_rect.size
	_text_editor.add_theme_font_size_override("font_size", maxi(1, roundi(float(text_font_size) * current_display_scale)))


func _on_text_editor_text_changed() -> void:
	_reset_text_caret_blink()
	_refresh_text_layout()


func _reset_text_caret_blink() -> void:
	_text_caret_blink_elapsed = 0.0
	_text_caret_visible = true
	queue_redraw()


func _get_text_editor_display_text() -> String:
	if not _text_editor:
		return ""
	var lines := PackedStringArray()
	for line in range(_text_editor.get_line_count()):
		lines.push_back(_text_editor.get_line_with_ime(line))
	return "\n".join(lines)


func _on_text_editor_gui_input(event: InputEvent) -> void:
	if not _has_text_draft:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if (
			event.keycode == KEY_C
			and (event.ctrl_pressed or event.meta_pressed)
			and not event.alt_pressed
			and not event.shift_pressed
			and not _text_editor.has_selection()
		):
			_text_editor.accept_event()
			copy_text_draft_contextual()
			return
		if event.keycode == KEY_ESCAPE:
			_text_editor.accept_event()
			call_deferred("cancel_text_draft")
			return
		if event.keycode in [KEY_ENTER, KEY_KP_ENTER] and (event.ctrl_pressed or event.meta_pressed):
			_text_editor.accept_event()
			call_deferred("commit_text_draft")
			return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			var hit_index := _text_hit_test(event.position)
			_text_pointer_selecting = true
			_text_pointer_selection_origin = _get_text_caret_global_index() if event.shift_pressed else hit_index
			_set_text_editor_caret_from_global_index(hit_index)
			if not event.shift_pressed:
				_text_editor.deselect()
			else:
				_select_text_editor_global_range(_text_pointer_selection_origin, hit_index)
		else:
			_text_pointer_selecting = false
	elif event is InputEventMouseMotion and _text_pointer_selecting and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		var hit_index := _text_hit_test(event.position)
		_select_text_editor_global_range(_text_pointer_selection_origin, hit_index)
	queue_redraw()


func _clear_text_draft(redraw := true) -> void:
	_has_text_draft = false
	_text_layer_editing = false
	_text_layer_texture = null
	_text_layer_mask = null
	_text_drag_mode = TextDragMode.NONE
	_text_resize_handle = -1
	_text_pointer_selecting = false
	_text_box = Rect2i()
	_text_paragraph = null
	_text_layout_source = ""
	_text_coverage_image = null
	_text_coverage_texture = null
	_text_preview_image = null
	_text_preview_texture = null
	_text_preview_rect = Rect2i()
	_text_background_preview_image = null
	_text_background_preview_texture = null
	_text_rotation = 0.0
	_text_caret_blink_elapsed = 0.0
	_text_caret_visible = true
	if _text_editor:
		_text_editor.visible = false
		_text_editor.release_focus()
		_text_editor.text = ""
	if redraw:
		queue_redraw()


func _get_text_coverage_image() -> Image:
	if not _text_coverage_image or _text_coverage_image.is_empty():
		return Image.create_empty(1, 1, false, Image.FORMAT_RGBA8)
	return _text_coverage_image.duplicate()


func _text_coverage_has_visible_glyphs(coverage: Image) -> bool:
	if not coverage or coverage.is_empty():
		return false
	for y in range(coverage.get_height()):
		for x in range(coverage.get_width()):
			if coverage.get_pixel(x, y).a > 0.0:
				return true
	return false


func _text_draft_has_visible_glyphs() -> bool:
	if not _has_text_draft or not _text_editor or _text_editor.text.strip_edges().is_empty():
		return false
	_refresh_text_raster()
	return _text_coverage_has_visible_glyphs(_get_text_coverage_image())


func _text_line_x_offset(line: int) -> float:
	if not _text_paragraph or line < 0 or line >= _text_paragraph.get_line_count():
		return 0.0
	var remaining := float(_text_box.size.x) - _text_paragraph.get_line_width(line)
	if text_alignment == TextAlignment.CENTER:
		return remaining * 0.5
	if text_alignment == TextAlignment.RIGHT:
		return remaining
	return 0.0


func _text_line_top(line: int) -> float:
	var top := 0.0
	if not _text_paragraph:
		return top
	for index in range(mini(line, _text_paragraph.get_line_count())):
		top += _text_paragraph.get_line_size(index).y
	return top


func _text_hit_test(editor_position: Vector2) -> int:
	if not _text_paragraph or _text_paragraph.get_line_count() == 0:
		return 0
	var display_scale := maxf(0.0001, _get_display_scale())
	var image_position := editor_position / display_scale
	var line := _text_paragraph.get_line_count() - 1
	var line_top := 0.0
	for index in range(_text_paragraph.get_line_count()):
		var line_height := _text_paragraph.get_line_size(index).y
		if image_position.y < line_top + line_height:
			line = index
			break
		line_top += line_height
	var shaped_line := _text_paragraph.get_line_rid(line)
	var x := image_position.x - _text_line_x_offset(line)
	return TextServerManager.get_primary_interface().shaped_text_hit_test_position(shaped_line, x)


func _get_text_caret_global_index() -> int:
	if not _text_editor:
		return 0
	return _text_line_column_to_global_index(_text_editor.get_caret_line(), _text_editor.get_caret_column())


func _text_line_column_to_global_index(line: int, column: int) -> int:
	if not _text_editor:
		return 0
	var index := 0
	for current_line in range(clampi(line, 0, maxi(0, _text_editor.get_line_count() - 1))):
		index += _text_editor.get_line(current_line).length() + 1
	return index + clampi(column, 0, _text_editor.get_line(clampi(line, 0, maxi(0, _text_editor.get_line_count() - 1))).length())


func _text_global_index_to_line_column(index: int) -> Vector2i:
	if not _text_editor:
		return Vector2i.ZERO
	var remaining := clampi(index, 0, _text_editor.text.length())
	for line in range(_text_editor.get_line_count()):
		var line_length := _text_editor.get_line(line).length()
		if remaining <= line_length:
			return Vector2i(line, remaining)
		remaining -= line_length + 1
	var last_line := maxi(0, _text_editor.get_line_count() - 1)
	return Vector2i(last_line, _text_editor.get_line(last_line).length())


func _set_text_editor_caret_from_global_index(index: int) -> void:
	var line_column := _text_global_index_to_line_column(index)
	_text_editor.set_caret_line(line_column.x, false)
	_text_editor.set_caret_column(line_column.y, false)


func _select_text_editor_global_range(from_index: int, to_index: int) -> void:
	var from_line_column := _text_global_index_to_line_column(from_index)
	var to_line_column := _text_global_index_to_line_column(to_index)
	_text_editor.select(from_line_column.x, from_line_column.y, to_line_column.x, to_line_column.y)
	_set_text_editor_caret_from_global_index(to_index)


# Rendering entry points and canvas overlays.
func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), CANVAS_AREA_BACKGROUND_COLOR, true)
	_image_rect = _get_image_rect()
	var document_local_rect := _image_pixels_to_local_rect(_document_rect)
	_draw_tile_preview()
	_draw_checkerboard(document_local_rect)
	if _text_layer_texture and _has_text_draft:
		_draw_texture_in_pixel_rect(_text_layer_texture, Rect2i(Vector2i.ZERO, _image.get_size()), 0)
	else:
		_draw_image_texture(_image_rect)
	_draw_gradient_preview()
	if _use_lightweight_shape_preview and _is_shape_previewing and not _surface_shape_previewing:
		_draw_shape_preview()
	else:
		_draw_shape_preview_image()
	if show_grid:
		_draw_pixel_grid(document_local_rect)
	if uv_overlay_visible:
		_draw_uv_overlay(document_local_rect)
	_draw_canvas_outline(document_local_rect)
	_draw_floating_selection()
	_draw_selection_transform_preview()
	_draw_selection()
	_draw_text_creation_preview()
	_draw_text_draft()
	_draw_crop_preview()
	_draw_stroke_preview()
	_draw_external_hover_preview()
	_draw_navigator()


func _draw_navigator() -> void:
	if not is_navigator_visible():
		return
	var window_rect := _get_navigator_window_rect()
	var preview_rect := _get_navigator_preview_rect(window_rect)
	draw_rect(window_rect, Color(0.055, 0.06, 0.07, 0.96), true)
	draw_rect(window_rect, Color(0.42, 0.45, 0.50, 0.95), false, 1.0)
	draw_rect(Rect2(window_rect.position, Vector2(window_rect.size.x, NAVIGATOR_HEADER_HEIGHT)), Color(0.10, 0.11, 0.13, 1.0), true)
	draw_string(
		ThemeDB.fallback_font,
		window_rect.position + Vector2(6.0, 13.0),
		"Navigator",
		HORIZONTAL_ALIGNMENT_LEFT,
		-1.0,
		10,
		Color(0.78, 0.80, 0.84, 1.0)
	)
	draw_rect(preview_rect, Color(0.20, 0.20, 0.20, 1.0), true)
	if _texture:
		draw_texture_rect(_texture, preview_rect, false)
	var document_preview := _image_pixels_to_navigator_rect(_document_rect, preview_rect)
	if document_preview.has_area():
		draw_rect(document_preview, Color(0.86, 0.86, 0.86, 0.8), false, 1.0)
	var viewport_preview := _get_navigator_viewport_rect(preview_rect)
	if viewport_preview.has_area():
		draw_rect(viewport_preview, NAVIGATOR_VIEWPORT_FILL_COLOR, true)
		draw_rect(viewport_preview, NAVIGATOR_VIEWPORT_OUTLINE_COLOR, false, 2.0)


func is_navigator_visible() -> bool:
	if not navigator_enabled or not _image or _image.is_empty():
		return false
	var work_rect := _get_work_rect()
	var image_rect := _get_image_rect()
	if not work_rect.has_area() or not image_rect.has_area():
		return false
	return not work_rect.encloses(image_rect)


func _get_navigator_window_rect() -> Rect2:
	var work_rect := _get_work_rect()
	var image_size := Vector2(_image.get_size())
	var preview_scale := minf(
		NAVIGATOR_MAX_PREVIEW_SIZE.x / maxf(1.0, image_size.x),
		NAVIGATOR_MAX_PREVIEW_SIZE.y / maxf(1.0, image_size.y)
	)
	var preview_size := image_size * preview_scale
	if preview_size.x < NAVIGATOR_MIN_PREVIEW_SIZE.x:
		preview_size *= NAVIGATOR_MIN_PREVIEW_SIZE.x / maxf(1.0, preview_size.x)
	if preview_size.y < NAVIGATOR_MIN_PREVIEW_SIZE.y:
		preview_size *= NAVIGATOR_MIN_PREVIEW_SIZE.y / maxf(1.0, preview_size.y)
	preview_size = preview_size.min(NAVIGATOR_MAX_PREVIEW_SIZE)
	var window_size := preview_size + Vector2(NAVIGATOR_PADDING * 2.0, NAVIGATOR_HEADER_HEIGHT + NAVIGATOR_PADDING)
	var bottom_margin := NAVIGATOR_MARGIN + CANVAS_SCROLLBAR_THICKNESS + CANVAS_SCROLLBAR_MARGIN
	if _navigator_position.x < 0.0 or _navigator_position.y < 0.0:
		_navigator_position = Vector2(
			work_rect.position.x + NAVIGATOR_MARGIN,
			work_rect.end.y - window_size.y - bottom_margin
		)
	var maximum_position := Vector2(
		work_rect.end.x - window_size.x - NAVIGATOR_MARGIN,
		work_rect.end.y - window_size.y - bottom_margin
	).max(work_rect.position)
	var minimum_position := (work_rect.position + Vector2(NAVIGATOR_MARGIN, NAVIGATOR_MARGIN)).min(maximum_position)
	_navigator_position = _navigator_position.clamp(minimum_position, maximum_position)
	return Rect2(_navigator_position, window_size)


func _get_navigator_preview_rect(window_rect: Rect2) -> Rect2:
	return Rect2(
		window_rect.position + Vector2(NAVIGATOR_PADDING, NAVIGATOR_HEADER_HEIGHT),
		window_rect.size - Vector2(NAVIGATOR_PADDING * 2.0, NAVIGATOR_HEADER_HEIGHT + NAVIGATOR_PADDING)
	)


func _image_pixels_to_navigator_rect(pixel_rect: Rect2i, preview_rect: Rect2) -> Rect2:
	var image_size := Vector2(_image.get_size())
	if image_size.x <= 0.0 or image_size.y <= 0.0:
		return Rect2()
	return Rect2(
		preview_rect.position + Vector2(pixel_rect.position) / image_size * preview_rect.size,
		Vector2(pixel_rect.size) / image_size * preview_rect.size
	).intersection(preview_rect)


func _get_navigator_viewport_rect(preview_rect: Rect2) -> Rect2:
	var image_rect := _get_image_rect()
	var visible_local := image_rect.intersection(_get_work_rect())
	if not image_rect.has_area() or not visible_local.has_area():
		return Rect2()
	var normalized := Rect2(
		(visible_local.position - image_rect.position) / image_rect.size,
		visible_local.size / image_rect.size
	)
	var result := Rect2(
		preview_rect.position + normalized.position * preview_rect.size,
		normalized.size * preview_rect.size
	).intersection(preview_rect)
	result.size = result.size.max(Vector2(2.0, 2.0))
	return result.intersection(preview_rect)


func _build_canvas_scrollbars() -> void:
	_horizontal_scrollbar = HScrollBar.new()
	_horizontal_scrollbar.name = "Canvas Horizontal Scrollbar"
	_horizontal_scrollbar.anchor_left = 0.0
	_horizontal_scrollbar.anchor_top = 1.0
	_horizontal_scrollbar.anchor_right = 1.0
	_horizontal_scrollbar.anchor_bottom = 1.0
	_horizontal_scrollbar.offset_left = CANVAS_SCROLLBAR_MARGIN
	_horizontal_scrollbar.offset_top = -(CANVAS_SCROLLBAR_THICKNESS + CANVAS_SCROLLBAR_MARGIN)
	_horizontal_scrollbar.offset_right = -(CANVAS_SCROLLBAR_THICKNESS + CANVAS_SCROLLBAR_MARGIN * 2.0)
	_horizontal_scrollbar.offset_bottom = -CANVAS_SCROLLBAR_MARGIN
	_horizontal_scrollbar.focus_mode = Control.FOCUS_NONE
	_horizontal_scrollbar.mouse_filter = Control.MOUSE_FILTER_STOP
	_horizontal_scrollbar.visible = false
	_horizontal_scrollbar.value_changed.connect(_on_canvas_horizontal_scrollbar_changed)
	_horizontal_scrollbar.mouse_entered.connect(_on_canvas_scrollbar_mouse_entered.bind(true))
	_horizontal_scrollbar.mouse_exited.connect(_on_canvas_scrollbar_mouse_exited.bind(true))
	_horizontal_scrollbar.gui_input.connect(_on_canvas_scrollbar_gui_input)
	add_child(_horizontal_scrollbar)

	_vertical_scrollbar = VScrollBar.new()
	_vertical_scrollbar.name = "Canvas Vertical Scrollbar"
	_vertical_scrollbar.anchor_left = 1.0
	_vertical_scrollbar.anchor_top = 0.0
	_vertical_scrollbar.anchor_right = 1.0
	_vertical_scrollbar.anchor_bottom = 1.0
	_vertical_scrollbar.offset_left = -(CANVAS_SCROLLBAR_THICKNESS + CANVAS_SCROLLBAR_MARGIN)
	_vertical_scrollbar.offset_top = CANVAS_SCROLLBAR_MARGIN
	_vertical_scrollbar.offset_right = -CANVAS_SCROLLBAR_MARGIN
	_vertical_scrollbar.offset_bottom = -(CANVAS_SCROLLBAR_THICKNESS + CANVAS_SCROLLBAR_MARGIN * 2.0)
	_vertical_scrollbar.focus_mode = Control.FOCUS_NONE
	_vertical_scrollbar.mouse_filter = Control.MOUSE_FILTER_STOP
	_vertical_scrollbar.visible = false
	_vertical_scrollbar.value_changed.connect(_on_canvas_vertical_scrollbar_changed)
	_vertical_scrollbar.mouse_entered.connect(_on_canvas_scrollbar_mouse_entered.bind(false))
	_vertical_scrollbar.mouse_exited.connect(_on_canvas_scrollbar_mouse_exited.bind(false))
	_vertical_scrollbar.gui_input.connect(_on_canvas_scrollbar_gui_input)
	add_child(_vertical_scrollbar)


func _update_canvas_scrollbars() -> void:
	if _syncing_canvas_scrollbars or not _horizontal_scrollbar or not _vertical_scrollbar:
		return
	var limits := _get_canvas_pan_limits()
	if limits.is_empty():
		_horizontal_scrollbar.visible = false
		_vertical_scrollbar.visible = false
		return
	var available: Vector2 = limits["available"]
	var display_size: Vector2 = limits["display_size"]
	var minimum_pan: Vector2 = limits["minimum"]
	var maximum_pan: Vector2 = limits["maximum"]
	var horizontal_needed := display_size.x > available.x + 0.5
	var vertical_needed := display_size.y > available.y + 0.5
	_syncing_canvas_scrollbars = true
	_horizontal_scrollbar.min_value = 0.0
	_horizontal_scrollbar.max_value = maxf(display_size.x, available.x)
	_horizontal_scrollbar.page = available.x
	_horizontal_scrollbar.step = 1.0
	_horizontal_scrollbar.set_value_no_signal(clampf(maximum_pan.x - _pan_offset.x, 0.0, maximum_pan.x - minimum_pan.x))
	_vertical_scrollbar.min_value = 0.0
	_vertical_scrollbar.max_value = maxf(display_size.y, available.y)
	_vertical_scrollbar.page = available.y
	_vertical_scrollbar.step = 1.0
	_vertical_scrollbar.set_value_no_signal(clampf(maximum_pan.y - _pan_offset.y, 0.0, maximum_pan.y - minimum_pan.y))
	_syncing_canvas_scrollbars = false
	_horizontal_scrollbar.visible = horizontal_needed and (
		_horizontal_scrollbar_pointer_near or _horizontal_scrollbar_hovered or _canvas_scrollbar_dragging
	)
	_vertical_scrollbar.visible = vertical_needed and (
		_vertical_scrollbar_pointer_near or _vertical_scrollbar_hovered or _canvas_scrollbar_dragging
	)


func _update_canvas_scrollbar_proximity(local_position: Vector2) -> void:
	var viewport_size := _get_drawable_viewport_size()
	_horizontal_scrollbar_pointer_near = local_position.y >= viewport_size.y - CANVAS_SCROLLBAR_HOVER_ZONE
	_vertical_scrollbar_pointer_near = local_position.x >= viewport_size.x - CANVAS_SCROLLBAR_HOVER_ZONE
	_update_canvas_scrollbars()


func _on_canvas_scrollbar_mouse_entered(horizontal: bool) -> void:
	if horizontal:
		_horizontal_scrollbar_hovered = true
	else:
		_vertical_scrollbar_hovered = true
	_update_canvas_scrollbars()


func _on_canvas_scrollbar_mouse_exited(horizontal: bool) -> void:
	if horizontal:
		_horizontal_scrollbar_hovered = false
	else:
		_vertical_scrollbar_hovered = false
	call_deferred("_refresh_canvas_scrollbar_visibility_from_mouse")


func _on_canvas_mouse_exited_for_scrollbars() -> void:
	_horizontal_scrollbar_pointer_near = false
	_vertical_scrollbar_pointer_near = false
	call_deferred("_refresh_canvas_scrollbar_visibility_from_mouse")


func _refresh_canvas_scrollbar_visibility_from_mouse() -> void:
	if not is_inside_tree():
		return
	var local_mouse := get_local_mouse_position()
	var viewport_size := _get_drawable_viewport_size()
	if Rect2(Vector2.ZERO, viewport_size).has_point(local_mouse):
		_horizontal_scrollbar_pointer_near = local_mouse.y >= viewport_size.y - CANVAS_SCROLLBAR_HOVER_ZONE
		_vertical_scrollbar_pointer_near = local_mouse.x >= viewport_size.x - CANVAS_SCROLLBAR_HOVER_ZONE
	else:
		_horizontal_scrollbar_pointer_near = false
		_vertical_scrollbar_pointer_near = false
	_update_canvas_scrollbars()


func _on_canvas_scrollbar_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_canvas_scrollbar_dragging = event.pressed
		if not event.pressed:
			call_deferred("_refresh_canvas_scrollbar_visibility_from_mouse")
		else:
			_update_canvas_scrollbars()


func _on_canvas_horizontal_scrollbar_changed(value: float) -> void:
	if _syncing_canvas_scrollbars:
		return
	var limits := _get_canvas_pan_limits()
	if limits.is_empty():
		return
	var maximum_pan: Vector2 = limits["maximum"]
	_pan_offset.x = maximum_pan.x - value
	_clamp_pan_offset()
	queue_redraw()


func _on_canvas_vertical_scrollbar_changed(value: float) -> void:
	if _syncing_canvas_scrollbars:
		return
	var limits := _get_canvas_pan_limits()
	if limits.is_empty():
		return
	var maximum_pan: Vector2 = limits["maximum"]
	_pan_offset.y = maximum_pan.y - value
	_clamp_pan_offset()
	queue_redraw()


func _draw_text_draft() -> void:
	if not _has_text_draft:
		return
	var local_box := _image_pixels_to_local_rect(_text_box)
	if _text_paragraph and not _text_layer_texture:
		if text_fill_mode == TextFillMode.BACKGROUND:
			_draw_text_preview_layer(_text_background_preview_texture, background_color)
		_draw_text_preview_layer(_text_preview_texture, brush_color)
	if is_zero_approx(_text_rotation):
		_draw_text_editor_selection(local_box)
		_draw_text_editor_caret(local_box)
	else:
		var center := local_box.get_center()
		draw_set_transform(center, _text_rotation, Vector2.ONE)
		var centered_box := Rect2(-local_box.size * 0.5, local_box.size)
		_draw_text_editor_selection(centered_box, false)
		_draw_text_editor_caret(centered_box, false)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_draw_text_box_chrome(local_box)


func _draw_text_preview_layer(texture: Texture2D, color: Color) -> void:
	if not texture or color.a <= 0.0:
		return
	var local_preview_rect := _image_pixels_to_local_rect(_text_preview_rect)
	var visible_rect := local_preview_rect.intersection(_image_rect).intersection(_get_work_rect())
	if not visible_rect.has_area():
		return
	var display_scale := maxf(0.0001, _get_display_scale())
	var source_rect := Rect2(
		(visible_rect.position - local_preview_rect.position) / display_scale,
		visible_rect.size / display_scale
	)
	draw_texture_rect_region(texture, visible_rect, source_rect, color)


func _draw_text_creation_preview() -> void:
	if active_tool != ToolMode.TEXT or _text_drag_mode != TextDragMode.CREATE or _text_box.size.x <= 0 or _text_box.size.y <= 0:
		return
	_draw_selection_rect(_text_box, true)


func _draw_text_editor_selection(local_box: Rect2, clip_to_work := true) -> void:
	if not _text_editor or not _text_editor.has_selection() or not _text_paragraph:
		return
	var from_index := _text_line_column_to_global_index(
		_text_editor.get_selection_from_line(),
		_text_editor.get_selection_from_column()
	)
	var to_index := _text_line_column_to_global_index(
		_text_editor.get_selection_to_line(),
		_text_editor.get_selection_to_column()
	)
	if from_index > to_index:
		var swap := from_index
		from_index = to_index
		to_index = swap
	var display_scale := maxf(0.0001, _get_display_scale())
	var selection_color := Color(0.20, 0.52, 0.95, 0.42)
	var text_server := TextServerManager.get_primary_interface()
	for line in range(_text_paragraph.get_line_count()):
		var line_range: Vector2i = _text_paragraph.get_line_range(line)
		var selection_start := maxi(from_index, line_range.x)
		var selection_end := mini(to_index, line_range.y)
		if selection_end <= selection_start:
			continue
		var spans = text_server.shaped_text_get_selection(
			_text_paragraph.get_line_rid(line), selection_start, selection_end
		)
		for span: Vector2 in spans:
			var image_rect := Rect2(
				Vector2(_text_line_x_offset(line) + span.x, _text_line_top(line)),
				Vector2(maxf(1.0, span.y - span.x), _text_paragraph.get_line_size(line).y)
			)
			var local_rect := Rect2(
				local_box.position + image_rect.position * display_scale,
				image_rect.size * display_scale
			).intersection(local_box)
			if clip_to_work:
				local_rect = local_rect.intersection(_get_work_rect())
			if local_rect.has_area():
				draw_rect(local_rect, selection_color, true)


func _draw_text_editor_caret(local_box: Rect2, clip_to_work := true) -> void:
	if not _text_editor or not _text_editor.has_focus() or not _text_paragraph or not _text_caret_visible:
		return
	if _text_editor.text.is_empty():
		_draw_empty_text_editor_caret(local_box, clip_to_work)
		return
	var image_caret := _get_text_editor_caret_image_rect()
	if not image_caret.has_area():
		return
	var display_scale := maxf(0.0001, _get_display_scale())
	var local_caret := Rect2(
		local_box.position + image_caret.position * display_scale,
		image_caret.size * display_scale
	).intersection(local_box)
	if clip_to_work:
		local_caret = local_caret.intersection(_get_work_rect())
	if local_caret.has_area():
		draw_rect(local_caret, Color(0.95, 0.95, 0.95, 1.0), true)


func _get_text_editor_caret_image_rect() -> Rect2:
	if not _text_editor or not _text_paragraph:
		return Rect2()
	if _text_editor.text.is_empty():
		return _get_empty_text_editor_caret_image_rect()
	var caret_index := _get_text_caret_global_index()
	var caret_line := -1
	for line in range(_text_paragraph.get_line_count()):
		var line_range: Vector2i = _text_paragraph.get_line_range(line)
		if caret_index >= line_range.x and caret_index <= line_range.y:
			caret_line = line
			break
	if caret_line < 0:
		return _get_empty_text_editor_caret_image_rect()
	var carets: Dictionary = TextServerManager.get_primary_interface().shaped_text_get_carets(
		_text_paragraph.get_line_rid(caret_line), caret_index
	)
	var caret_rect: Rect2 = carets.get("trailing_rect", Rect2())
	if not caret_rect.has_area():
		caret_rect = carets.get("leading_rect", Rect2())
	var line_top := _text_line_top(caret_line)
	var baseline := line_top + _text_paragraph.get_line_ascent(caret_line)
	var caret_x := _text_line_x_offset(caret_line) + caret_rect.position.x
	# TextServer caret rectangles can cover the shaped line's full typographic
	# bounds, which is much taller than the displayed face for some fonts. Keep
	# its precise horizontal position but use the selected font's own metrics for
	# a conventional insertion caret aligned to the glyph baseline.
	var font := text_font if text_font else ThemeDB.fallback_font
	var caret_height := maxf(1.0, font.get_height(text_font_size))
	var caret_top := baseline - font.get_ascent(text_font_size)
	return Rect2(Vector2(caret_x, caret_top), Vector2(1.0, caret_height))


func _draw_empty_text_editor_caret(local_box: Rect2, clip_to_work := true) -> void:
	var image_caret := _get_empty_text_editor_caret_image_rect()
	if not image_caret.has_area():
		return
	var display_scale := maxf(0.0001, _get_display_scale())
	var local_caret := Rect2(
		local_box.position + image_caret.position * display_scale,
		image_caret.size * display_scale
	).intersection(local_box)
	if clip_to_work:
		local_caret = local_caret.intersection(_get_work_rect())
	if local_caret.has_area():
		draw_rect(local_caret, Color(0.95, 0.95, 0.95, 1.0), true)


func _get_empty_text_editor_caret_image_rect() -> Rect2:
	var font := text_font if text_font else ThemeDB.fallback_font
	var caret_height := maxf(1.0, font.get_height(text_font_size))
	var caret_x := 0.0
	if text_alignment == TextAlignment.CENTER:
		caret_x = float(_text_box.size.x) * 0.5
	elif text_alignment == TextAlignment.RIGHT:
		caret_x = maxf(0.0, float(_text_box.size.x) - 1.0)
	var caret_line := _text_editor.get_caret_line() if _text_editor else 0
	var caret_top := float(caret_line) * caret_height
	return Rect2(Vector2(caret_x, caret_top), Vector2(1.0, caret_height))


func _draw_text_box_chrome(local_box: Rect2) -> void:
	var fill_color := Color(0.2, 0.55, 1.0, 0.07)
	var border_color := Color(0.95, 0.98, 1.0, 0.95)
	draw_rect(local_box, fill_color, true)
	_draw_dashed_rect(local_box, border_color, 2.0, 8.0)
	_draw_selection_controls(local_box)


func _draw_checkerboard(canvas_rect: Rect2, clip_rect := Rect2()) -> void:
	var visible_rect := canvas_rect.intersection(Rect2(Vector2.ZERO, size))
	if clip_rect.has_area():
		visible_rect = visible_rect.intersection(clip_rect)
	if visible_rect.size.x <= 0.0 or visible_rect.size.y <= 0.0:
		return

	var start_x := floori((visible_rect.position.x - canvas_rect.position.x) / float(CHECKER_SIZE))
	var start_y := floori((visible_rect.position.y - canvas_rect.position.y) / float(CHECKER_SIZE))
	var end_x := ceili((visible_rect.end.x - canvas_rect.position.x) / float(CHECKER_SIZE))
	var end_y := ceili((visible_rect.end.y - canvas_rect.position.y) / float(CHECKER_SIZE))
	for y in range(start_y, end_y):
		for x in range(start_x, end_x):
			var color := checker_color_light if (x + y) % 2 == 0 else checker_color_dark
			var tile_rect := Rect2(
				canvas_rect.position + Vector2(x * CHECKER_SIZE, y * CHECKER_SIZE),
				Vector2(CHECKER_SIZE, CHECKER_SIZE)
			)
			draw_rect(tile_rect.intersection(visible_rect), color, true)


func _draw_tile_preview() -> void:
	var document_local_rect := _image_pixels_to_local_rect(_document_rect)
	if not tile_preview_enabled or document_local_rect.size.x <= 0.0 or document_local_rect.size.y <= 0.0:
		return
	for tile_y in range(-1, 2):
		for tile_x in range(-1, 2):
			if tile_x == 0 and tile_y == 0:
				continue
			var tile_rect := Rect2(
				document_local_rect.position + Vector2(tile_x * document_local_rect.size.x, tile_y * document_local_rect.size.y),
				document_local_rect.size
			)
			var clipped := tile_rect.intersection(_get_work_rect())
			if not clipped.has_area():
				continue
			_draw_checkerboard(tile_rect, _get_work_rect())
			var source_position := Vector2(
				float(_document_rect.position.x) + (clipped.position.x - tile_rect.position.x) / tile_rect.size.x * float(_document_rect.size.x),
				float(_document_rect.position.y) + (clipped.position.y - tile_rect.position.y) / tile_rect.size.y * float(_document_rect.size.y)
			)
			var source_size := Vector2(
				clipped.size.x / tile_rect.size.x * float(_document_rect.size.x),
				clipped.size.y / tile_rect.size.y * float(_document_rect.size.y)
			)
			draw_texture_rect_region(_texture, clipped, Rect2(source_position, source_size), Color(1, 1, 1, 0.72))
			draw_rect(tile_rect, Color(0.08, 0.08, 0.08, 0.8), false, 1.0)


func _draw_image_texture(canvas_rect: Rect2) -> void:
	var visible_rect := canvas_rect.intersection(_get_work_rect())
	if visible_rect.size.x <= 0.0 or visible_rect.size.y <= 0.0:
		return

	var src_position := Vector2(
		(visible_rect.position.x - canvas_rect.position.x) / canvas_rect.size.x * float(_image.get_width()),
		(visible_rect.position.y - canvas_rect.position.y) / canvas_rect.size.y * float(_image.get_height())
	)
	var src_size := Vector2(
		visible_rect.size.x / canvas_rect.size.x * float(_image.get_width()),
		visible_rect.size.y / canvas_rect.size.y * float(_image.get_height())
	)
	draw_texture_rect_region(_texture, visible_rect, Rect2(src_position, src_size))


func _draw_uv_overlay(canvas_rect: Rect2) -> void:
	var visible_rect := canvas_rect.intersection(_get_work_rect())
	if visible_rect.size.x <= 0.0 or visible_rect.size.y <= 0.0:
		return
	var detail_level := 0
	if _uv_overlay_edges.size() > 5000:
		detail_level = 1
	if _uv_overlay_edges.size() > 25000:
		detail_level = 2
	if (
		_uv_overlay_geometry_dirty
		or canvas_rect != _uv_overlay_cached_canvas_rect
		or visible_rect != _uv_overlay_cached_visible_rect
		or detail_level != _uv_overlay_cached_detail_level
	):
		_rebuild_uv_overlay_draw_cache(canvas_rect, visible_rect, detail_level)
	var edge_color := Color(1.0, 0.95, 0.15, 0.92)
	var edge_shadow := Color(0.0, 0.0, 0.0, 0.75)
	if not _uv_overlay_cached_line_points.is_empty():
		if detail_level < 2:
			draw_multiline(_uv_overlay_cached_line_points, edge_shadow, 3.0, false)
		draw_multiline(_uv_overlay_cached_line_points, edge_color, 1.25 if detail_level == 0 else 1.0, false)
	if not _uv_overlay_cached_vertex_points.is_empty():
		draw_multiline(_uv_overlay_cached_vertex_points, Color(0.0, 0.0, 0.0, 0.75), 4.0, false)
		draw_multiline(_uv_overlay_cached_vertex_points, Color(0.25, 0.85, 1.0, 0.96), 2.0, false)


func _rebuild_uv_overlay_draw_cache(canvas_rect: Rect2, visible_rect: Rect2, detail_level: int) -> void:
	_uv_overlay_cached_canvas_rect = canvas_rect
	_uv_overlay_cached_visible_rect = visible_rect
	_uv_overlay_cached_detail_level = detail_level
	_uv_overlay_geometry_dirty = false
	_uv_overlay_cached_line_points = PackedVector2Array()
	_uv_overlay_cached_vertex_points = PackedVector2Array()
	if canvas_rect.size.x <= 0.0 or canvas_rect.size.y <= 0.0:
		return
	var visible_uv := Rect2(
		Vector2(
			(visible_rect.position.x - canvas_rect.position.x) / canvas_rect.size.x,
			(visible_rect.position.y - canvas_rect.position.y) / canvas_rect.size.y
		),
		Vector2(
			visible_rect.size.x / canvas_rect.size.x,
			visible_rect.size.y / canvas_rect.size.y
		)
	).grow(2.0 / maxf(1.0, minf(canvas_rect.size.x, canvas_rect.size.y)))
	for edge in _uv_overlay_edges:
		if not (edge is PackedVector2Array) or edge.size() < 2:
			continue
		var from_uv: Vector2 = edge[0]
		var to_uv: Vector2 = edge[1]
		var edge_bounds := Rect2(from_uv.min(to_uv), (to_uv - from_uv).abs())
		if not edge_bounds.grow(0.000001).intersects(visible_uv, true):
			continue
		_uv_overlay_cached_line_points.push_back(_uv_to_local(from_uv, canvas_rect))
		_uv_overlay_cached_line_points.push_back(_uv_to_local(to_uv, canvas_rect))
	if detail_level > 0:
		return
	for uv in _uv_overlay_vertices:
		if not visible_uv.has_point(uv):
			continue
		var point := _uv_to_local(uv, canvas_rect)
		_uv_overlay_cached_vertex_points.push_back(point - Vector2(2.0, 0.0))
		_uv_overlay_cached_vertex_points.push_back(point + Vector2(2.0, 0.0))
		_uv_overlay_cached_vertex_points.push_back(point - Vector2(0.0, 2.0))
		_uv_overlay_cached_vertex_points.push_back(point + Vector2(0.0, 2.0))


func _uv_to_local(uv: Vector2, canvas_rect: Rect2) -> Vector2:
	return canvas_rect.position + Vector2(uv.x * canvas_rect.size.x, uv.y * canvas_rect.size.y)


func _uv_to_image_pixel(uv: Vector2) -> Vector2i:
	return Vector2i(
		_document_rect.position.x + clampi(floori(clampf(uv.x, 0.0, 1.0) * float(_document_rect.size.x)), 0, _document_rect.size.x - 1),
		_document_rect.position.y + clampi(floori(clampf(uv.y, 0.0, 1.0) * float(_document_rect.size.y)), 0, _document_rect.size.y - 1)
	)


func _unwrapped_uv_pixel(uv: Vector2) -> Vector2i:
	return _document_rect.position + Vector2i(floori(uv.x * _document_rect.size.x), floori(uv.y * _document_rect.size.y))


func _draw_stroke_preview() -> void:
	if is_material_loading(): return
	if not _has_preview or _is_drawing or _is_shape_previewing:
		return

	var display_scale := _get_display_scale()
	if display_scale <= 0.0:
		return

	var preview_pixel := _local_to_snapped_brush_pixel(_preview_position) if _is_stroke_tool() else _local_to_snapped_image_pixel(_preview_position)
	var preview_color := Color.WHITE if _is_eraser_tool() else brush_color
	if _is_eraser_tool():
		preview_color.a = brush_color.a
	if active_tool == ToolMode.FILL:
		var fill_color := preview_color
		fill_color.a *= 0.28
		var fill_preview_pixels: Array = []
		if fill_mode == FillMode.REPLACE_COLOR:
			fill_preview_pixels.push_back(preview_pixel)
		else:
			fill_preview_pixels = _get_mirrored_pixels(preview_pixel)
		for mirror_pixel: Vector2i in fill_preview_pixels:
			var fill_rect := _image_pixels_to_local_rect(Rect2i(mirror_pixel, Vector2i.ONE))
			draw_rect(fill_rect, fill_color, true)
			draw_rect(fill_rect, Color.WHITE, false, 1.5)
		return

	if active_tool == ToolMode.EYEDROPPER:
		var sample_rect := _image_pixels_to_local_rect(Rect2i(preview_pixel, Vector2i.ONE))
		var sample_image := _display_image_cache if _display_image_cache and not _display_image_cache.is_empty() else _image
		var sample_color := sample_image.get_pixel(preview_pixel.x, preview_pixel.y)
		sample_color.a = maxf(0.35, sample_color.a)
		draw_rect(sample_rect, sample_color, true)
		draw_rect(sample_rect, Color.WHITE, false, 1.5)
		_draw_eyedropper_loupe(_preview_position, sample_image, preview_pixel)
		return

	if not _uses_brush_hover_preview():
		return

	var fill_color := preview_color
	fill_color.a *= 0.22
	for mirror_pixel in _get_mirrored_pixels(preview_pixel):
		_draw_brush_coverage_preview(mirror_pixel, fill_color)


func _draw_external_hover_preview() -> void:
	if is_material_loading(): return
	if not _external_hover_visible or _is_drawing or _is_shape_previewing:
		return
	var display_scale := _get_display_scale()
	if display_scale <= 0.0:
		return
	var preview_pixel := _uv_to_image_pixel(_external_hover_uv)
	var preview_color := Color.WHITE if _is_eraser_tool() else brush_color
	if _is_eraser_tool():
		preview_color.a = brush_color.a
	preview_color.a *= 0.18
	_draw_brush_coverage_preview(preview_pixel, preview_color)


func _draw_eyedropper_loupe(pointer_position: Vector2, sample_image: Image, center_pixel: Vector2i) -> void:
	if not sample_image or sample_image.is_empty():
		return
	var panel_rect := _get_eyedropper_loupe_rect(pointer_position)
	var grid_size := Vector2.ONE * float(EYEDROPPER_LOUPE_SAMPLE_DIMENSION) * EYEDROPPER_LOUPE_CELL_SIZE
	var grid_rect := Rect2(panel_rect.position + Vector2.ONE * EYEDROPPER_LOUPE_PADDING, grid_size)
	var swatch_rect := Rect2(
		Vector2(grid_rect.position.x, grid_rect.end.y + EYEDROPPER_LOUPE_GAP),
		Vector2(grid_rect.size.x, EYEDROPPER_LOUPE_SWATCH_HEIGHT)
	)
	draw_rect(panel_rect, Color(0.045, 0.05, 0.06, 0.97), true)
	draw_rect(panel_rect, Color(0.55, 0.58, 0.64, 1.0), false, 1.0)
	var sample_radius := floori(float(EYEDROPPER_LOUPE_SAMPLE_DIMENSION) * 0.5)
	for sample_y in range(EYEDROPPER_LOUPE_SAMPLE_DIMENSION):
		for sample_x in range(EYEDROPPER_LOUPE_SAMPLE_DIMENSION):
			var cell_rect := Rect2(
				grid_rect.position + Vector2(sample_x, sample_y) * EYEDROPPER_LOUPE_CELL_SIZE,
				Vector2.ONE * EYEDROPPER_LOUPE_CELL_SIZE
			)
			var checker := Color(0.62, 0.62, 0.62, 1.0) if (sample_x + sample_y) % 2 == 0 else Color(0.42, 0.42, 0.42, 1.0)
			draw_rect(cell_rect, checker, true)
			var image_pixel := center_pixel + Vector2i(sample_x - sample_radius, sample_y - sample_radius)
			if Rect2i(Vector2i.ZERO, sample_image.get_size()).has_point(image_pixel):
				draw_rect(cell_rect, sample_image.get_pixelv(image_pixel), true)
			draw_rect(cell_rect, Color(0.08, 0.08, 0.08, 0.24), false, 1.0)
	var center_cell := Rect2(
		grid_rect.position + Vector2.ONE * float(sample_radius) * EYEDROPPER_LOUPE_CELL_SIZE,
		Vector2.ONE * EYEDROPPER_LOUPE_CELL_SIZE
	)
	draw_rect(center_cell.grow(1.0), Color(0.02, 0.02, 0.02, 0.95), false, 3.0)
	draw_rect(center_cell, Color.WHITE, false, 1.5)
	_draw_eyedropper_swatch_checker(swatch_rect)
	draw_rect(swatch_rect, sample_image.get_pixelv(center_pixel), true)
	draw_rect(swatch_rect, Color(0.86, 0.88, 0.92, 1.0), false, 1.0)


func _get_eyedropper_loupe_rect(pointer_position: Vector2) -> Rect2:
	var grid_extent := float(EYEDROPPER_LOUPE_SAMPLE_DIMENSION) * EYEDROPPER_LOUPE_CELL_SIZE
	var panel_size := Vector2(
		grid_extent + EYEDROPPER_LOUPE_PADDING * 2.0,
		EYEDROPPER_LOUPE_PADDING * 2.0 + grid_extent + EYEDROPPER_LOUPE_GAP + EYEDROPPER_LOUPE_SWATCH_HEIGHT
	)
	var work_rect := _get_work_rect()
	var position := pointer_position + Vector2(
		EYEDROPPER_LOUPE_POINTER_GAP,
		-panel_size.y - EYEDROPPER_LOUPE_POINTER_GAP
	)
	if position.x + panel_size.x > work_rect.end.x:
		position.x = pointer_position.x - panel_size.x - EYEDROPPER_LOUPE_POINTER_GAP
	if position.y < work_rect.position.y:
		position.y = pointer_position.y + EYEDROPPER_LOUPE_POINTER_GAP
	var maximum_position := (work_rect.end - panel_size).max(work_rect.position)
	position = position.clamp(work_rect.position, maximum_position)
	return Rect2(position, panel_size)


func _draw_eyedropper_swatch_checker(swatch_rect: Rect2) -> void:
	var checker_size := 6.0
	var columns := ceili(swatch_rect.size.x / checker_size)
	var rows := ceili(swatch_rect.size.y / checker_size)
	for y in range(rows):
		for x in range(columns):
			var cell := Rect2(
				swatch_rect.position + Vector2(x, y) * checker_size,
				Vector2(
					minf(checker_size, swatch_rect.end.x - (swatch_rect.position.x + x * checker_size)),
					minf(checker_size, swatch_rect.end.y - (swatch_rect.position.y + y * checker_size))
				)
			)
			var color := Color(0.68, 0.68, 0.68, 1.0) if (x + y) % 2 == 0 else Color(0.46, 0.46, 0.46, 1.0)
			draw_rect(cell, color, true)


func _draw_brush_coverage_preview(center: Vector2i, color: Color) -> void:
	var radius := maxf(0.5, float(brush_size) * 0.5)
	var pixel_radius := int(ceil(radius + 1.0))
	for y in range(center.y - pixel_radius, center.y + pixel_radius + 1):
		for x in range(center.x - pixel_radius, center.x + pixel_radius + 1):
			var pixel := Vector2i(x, y)
			if not _can_paint_pixel(pixel):
				continue
			var coverage := _get_brush_pixel_coverage(center, pixel, radius)
			if coverage <= 0.0:
				continue
			var pixel_color := color
			pixel_color.a *= coverage
			draw_rect(_image_pixels_to_local_rect(Rect2i(pixel, Vector2i.ONE)), pixel_color, true)
	var outline := _image_pixels_to_local_rect(_get_brush_rect(center)).intersection(_image_rect)
	if not outline.has_area():
		return
	var outline_color := Color(1, 1, 1, 0.9)
	if brush_head == BrushHead.CIRCLE:
		var local_center := _image_pixel_center_to_local(center)
		var local_radius := maxf(1.0, float(brush_size) * _get_display_scale() * 0.5)
		draw_arc(local_center, local_radius, 0.0, TAU, 48, outline_color, 1.25, true)
	else:
		draw_rect(outline, outline_color, false, 1.25)


# Input routing and high-level tool dispatch.
func _gui_input(event: InputEvent) -> void:
	if PointerInput.is_blocked(self):
		release_pointer_input()
		return
	if event is InputEventMouseMotion or event is InputEventMouseButton:
		_pointer_input_suspended = false
	if _gradient_base and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		cancel_gradient()
		gradient_gesture_finished.emit()
		accept_event()
		return
	if event is InputEventMouseMotion or event is InputEventMouseButton:
		_update_canvas_scrollbar_proximity(event.position)
	if active_tool == ToolMode.TEXT and _has_text_draft and event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			cancel_text_draft()
			accept_event()
			return
		if event.keycode in [KEY_ENTER, KEY_KP_ENTER] and (event.ctrl_pressed or event.meta_pressed):
			commit_text_draft()
			accept_event()
			return
	if _handle_navigator_input(event):
		accept_event()
		return
	var previous_shift_constrain := _shift_constrain
	if event is InputEventKey and event.keycode == KEY_SHIFT:
		_shift_constrain = event.pressed
	elif event is InputEventWithModifiers:
		_shift_constrain = event.shift_pressed
	if previous_shift_constrain != _shift_constrain and _is_shape_previewing:
		_refresh_shape_preview_image()
		queue_redraw()
	if previous_shift_constrain != _shift_constrain and _gradient_drag_handle != -1:
		_drag_gradient_handle(_gradient_raw_pointer, _shift_constrain)
	if event is InputEventKey and event.keycode in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
		if _gradient_base:
			accept_event()
			return
		if has_active_selection():
			if event.pressed:
				var direction := Vector2i.ZERO
				match event.keycode:
					KEY_LEFT:
						direction = Vector2i.LEFT
					KEY_RIGHT:
						direction = Vector2i.RIGHT
					KEY_UP:
						direction = Vector2i.UP
					KEY_DOWN:
						direction = Vector2i.DOWN
				var nudge_step := grid_size if _can_snap_to_grid() else 1
				nudge_selection(direction * nudge_step * (10 if event.shift_pressed else 1), not event.echo, false)
			else:
				finish_selection_nudge_sequence()
			accept_event()
			return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_zoom_at_position(zoom_multiplier * ZOOM_STEP, event.position)
			accept_event()
			return
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_zoom_at_position(zoom_multiplier / ZOOM_STEP, event.position)
			accept_event()
			return
		if event.button_index == MOUSE_BUTTON_MIDDLE:
			_is_panning = event.pressed
			_last_pan_position = event.position
			_has_preview = false
			mouse_default_cursor_shape = Control.CURSOR_DRAG if _is_panning or active_tool == ToolMode.PAN else _get_base_cursor_shape()
			accept_event()
			return
		if event.button_index != MOUSE_BUTTON_LEFT:
			return
		if event.pressed and active_tool == ToolMode.GRADIENT:
			gradient_interaction_started.emit()
		if not event.pressed:
			if _gradient_base:
				var was_dragging := _gradient_drag_handle != -1 or _gradient_drag_stop != -1
				_drag_gradient_handle(Vector2(_local_to_unclamped_image_pixel(event.position)), _shift_constrain)
				_gradient_drag_handle = -1
				_gradient_drag_stop = -1
				if was_dragging:
					if not commit_gradient(): cancel_gradient()
					gradient_gesture_finished.emit()
				accept_event()
				return
			if active_tool == ToolMode.TEXT and _text_drag_mode != TextDragMode.NONE:
				_end_text_pointer_drag(event.position)
				accept_event()
				return
			if _is_panning:
				_is_panning = false
				accept_event()
				return
			if _is_shape_previewing:
				_commit_shape_preview(event.position)
				accept_event()
				return
			if _is_selecting:
				_commit_selection_preview(event.position)
				accept_event()
				return
			if _is_lasso_selecting:
				_commit_lasso_selection(event.position)
				accept_event()
				return
			if _is_transforming_selection:
				_commit_selection_transform()
				accept_event()
				return
			_end_stroke()
			accept_event()
			return
		if active_tool == ToolMode.PAN:
			_is_panning = true
			_last_pan_position = event.position
			_has_preview = false
			accept_event()
			return
		if active_tool == ToolMode.TEXT:
			if _handle_text_pointer_press(event.position):
				accept_event()
			return
		if _is_selection_tool() and _has_selection:
			if _rotate_handle_has_point(event.position):
				_begin_selection_transform(event.position, SelectionTransformMode.ROTATE)
				accept_event()
				return
			var scale_handle := _get_scale_handle_at_position(event.position)
			if scale_handle != -1:
				_begin_selection_transform(event.position, SelectionTransformMode.SCALE, scale_handle)
				accept_event()
				return
			var selection_hit_rect := _selection_rect if _has_floating_selection else _clip_pixel_rect(_selection_rect)
			if _image_pixels_to_local_rect(selection_hit_rect).has_point(event.position):
				_begin_selection_transform(event.position, SelectionTransformMode.MOVE)
				accept_event()
				return
		if active_tool == ToolMode.GRADIENT and _gradient_base:
			var stops := get_gradient_stops()
			for i in range(1, stops.size() - 1):
				var offset: float = 1.0 - stops[i].position if gradient_reverse else stops[i].position
				var point := _gradient_start.lerp(_gradient_end, offset)
				if event.position.distance_to(_image_pixel_center_to_local(Vector2i(point))) <= 12.0:
					_gradient_drag_stop = i
					select_gradient_stop(i)
					grab_focus()
					accept_event()
					return
			var start_distance: float = event.position.distance_to(_image_pixel_center_to_local(Vector2i(_gradient_start)))
			var end_distance: float = event.position.distance_to(_image_pixel_center_to_local(Vector2i(_gradient_end)))
			if minf(start_distance, end_distance) <= 15.0:
				_gradient_drag_handle = 0 if start_distance < end_distance else 1
				var index := 0 if _gradient_drag_handle == 0 else stops.size() - 1
				select_gradient_stop(stops.size() - 1 - index if gradient_reverse else index)
				_gradient_raw_pointer = _gradient_start if _gradient_drag_handle == 0 else _gradient_end
				grab_focus()
				accept_event()
				return
		if _image_rect.has_point(event.position):
			if active_tool == ToolMode.GRADIENT:
				grab_focus()
				begin_gradient(Vector2(_local_to_unclamped_image_pixel(event.position)))
				_gradient_drag_handle = 1 if _gradient_base else -1
				_gradient_raw_pointer = _gradient_start
			elif active_tool == ToolMode.FILL:
				_fill_at_position(event.position)
			elif active_tool == ToolMode.EYEDROPPER:
				_pick_color_at_position(event.position)
			elif active_tool == ToolMode.SELECT:
				_begin_selection_preview(event.position)
			elif active_tool == ToolMode.LASSO_SELECT:
				_begin_lasso_selection(event.position)
			elif _is_shape_tool():
				_begin_shape_preview(event.position)
			elif _is_stroke_tool():
				_begin_stroke(event.position)
			accept_event()
	elif event is InputEventMagnifyGesture:
		_zoom_at_position(zoom_multiplier * event.factor, event.position)
		accept_event()
	elif event is InputEventMouseMotion:
		if _is_panning:
			_pan_offset += event.position - _last_pan_position
			_last_pan_position = event.position
			_clamp_pan_offset()
			queue_redraw()
			accept_event()
			return
		if active_tool == ToolMode.TEXT and _text_drag_mode != TextDragMode.NONE:
			_update_text_pointer_drag(event.position)
			accept_event()
			return
		_update_preview(event.position)
		if _gradient_base: _drag_gradient_handle(Vector2(_local_to_unclamped_image_pixel(event.position)), _shift_constrain)
		_emit_hover_uv(event.position)
		if _is_shape_previewing:
			_update_shape_preview(event.position)
		if _is_selecting:
			_update_selection_preview(event.position)
		if _is_lasso_selecting:
			_update_lasso_selection(event.position)
		if _is_transforming_selection:
			_update_selection_transform(event.position)
		if _is_drawing:
			_continue_stroke(event.position)
		accept_event()


func _handle_navigator_input(event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and not event.pressed and _navigator_drag_mode != 0:
			_navigator_drag_mode = 0
			_set_navigator_hovered(_is_point_over_navigator(event.position))
			return true
		var over_navigator := _is_point_over_navigator(event.position)
		_set_navigator_hovered(over_navigator)
		if not over_navigator:
			return false
		# Treat the navigator as a UI surface so paint, selection, and canvas-pan
		# gestures cannot begin underneath it.
		if event.button_index != MOUSE_BUTTON_LEFT or not event.pressed:
			return true
		var window_rect := _get_navigator_window_rect()
		var header_rect := Rect2(window_rect.position, Vector2(window_rect.size.x, NAVIGATOR_HEADER_HEIGHT))
		if header_rect.has_point(event.position):
			_navigator_drag_mode = 1
			_navigator_drag_offset = event.position - window_rect.position
		else:
			_navigator_drag_mode = 2
			_pan_from_navigator(event.position, _get_navigator_preview_rect(window_rect))
		return true
	if event is InputEventMouseMotion:
		if _navigator_drag_mode != 0:
			_set_navigator_hovered(true)
			if _navigator_drag_mode == 1:
				_navigator_position = event.position - _navigator_drag_offset
				_get_navigator_window_rect()
				queue_redraw()
			else:
				_pan_from_navigator(event.position, _get_navigator_preview_rect(_get_navigator_window_rect()))
			return true
		var over_navigator := _is_point_over_navigator(event.position)
		_set_navigator_hovered(over_navigator)
		if over_navigator:
			return true
	return false


func _is_point_over_navigator(local_position: Vector2) -> bool:
	return is_navigator_visible() and _get_navigator_window_rect().has_point(local_position)


func _set_navigator_hovered(hovered: bool) -> void:
	if _navigator_hovered == hovered:
		if hovered:
			_set_canvas_mouse_hidden(false)
			mouse_default_cursor_shape = Control.CURSOR_ARROW
		return
	_navigator_hovered = hovered
	if hovered:
		_has_preview = false
		hover_uv_changed.emit(Vector2.ZERO, false)
		_set_canvas_mouse_hidden(false)
		mouse_default_cursor_shape = Control.CURSOR_ARROW
	else:
		mouse_default_cursor_shape = _get_base_cursor_shape()
		_update_canvas_mouse_visibility()
	queue_redraw()


func _pan_from_navigator(local_position: Vector2, preview_rect: Rect2) -> void:
	if not preview_rect.has_area():
		return
	var normalized := ((local_position - preview_rect.position) / preview_rect.size).clamp(Vector2.ZERO, Vector2.ONE)
	var image_point := normalized * Vector2(_image.get_size())
	var viewport_size := _get_drawable_viewport_size()
	var unpanned_rect := _get_image_rect_for_viewport(viewport_size, zoom_multiplier, Vector2.ZERO)
	var display_scale := unpanned_rect.size.x / float(_image.get_width()) if _image.get_width() > 0 else 0.0
	if display_scale <= 0.0:
		return
	_pan_offset = viewport_size * 0.5 - unpanned_rect.position - image_point * display_scale
	_clamp_pan_offset()
	queue_redraw()


func _try_reopen_text_layer(local_position: Vector2) -> bool:
	if _has_text_draft or not text_editing_enabled or not text_layer_edit_at.is_valid(): return false
	if not _image_rect.has_point(local_position): return false
	return bool(text_layer_edit_at.call(_local_to_unclamped_image_pixel(local_position) + _workspace_origin))

func _handle_text_pointer_press(local_position: Vector2) -> bool:
	if not (editing_enabled or text_editing_enabled):
		return false
	if not _has_text_draft:
		if not _image_rect.has_point(local_position):
			return false
		if _try_reopen_text_layer(local_position): return true
		_text_creation_start = _local_to_unclamped_image_pixel(local_position)
		_text_drag_start_pixel = _text_creation_start
		_text_drag_mode = TextDragMode.CREATE
		_has_preview = false
		return true

	var local_box := _image_pixels_to_local_rect(_text_box)
	if local_position.distance_to(_get_rotate_handle_center(local_box)) <= SELECTION_HANDLE_SIZE:
		_text_drag_mode = TextDragMode.ROTATE
		_text_rotation_start = _text_rotation
		_text_rotation_start_mouse_angle = (local_position - local_box.get_center()).angle()
		_text_editor.release_focus()
		return true
	var handle := _get_text_handle_at_position(local_position)
	if handle >= 0:
		_text_drag_mode = TextDragMode.RESIZE
		_text_resize_handle = handle
		_text_drag_start_pixel = _local_to_unclamped_image_pixel(local_position)
		_text_drag_start_box = _text_box
		_text_editor.release_focus()
		return true
	if _text_box_border_has_point(local_position, local_box):
		_begin_text_move(local_position)
		return true
	if local_box.has_point(local_position):
		return false

	finish_text_draft(true)
	return true


func _begin_text_move(local_position: Vector2) -> void:
	_text_drag_mode = TextDragMode.MOVE
	_text_drag_start_pixel = _local_to_unclamped_image_pixel(local_position)
	_text_drag_start_box = _text_box
	_text_editor.release_focus()


func _update_text_pointer_drag(local_position: Vector2) -> void:
	var pixel := _local_to_unclamped_image_pixel(local_position)
	if _text_drag_mode == TextDragMode.CREATE:
		_text_box = _get_pixel_rect(_text_creation_start, pixel)
		queue_redraw()
		return
	if _text_drag_mode == TextDragMode.MOVE:
		var previous_position := _text_box.position
		_text_box.position = _text_drag_start_box.position + pixel - _text_drag_start_pixel
		var movement := _text_box.position - previous_position
		# The raster does not change while moving, so shift its cached destination
		# instead of waiting for the release-time layout refresh.
		_text_preview_rect.position += movement
		_update_text_layer_preview()
		_update_text_editor_rect()
		queue_redraw()
		return
	if _text_drag_mode == TextDragMode.RESIZE:
		_text_box = _get_resized_text_box(pixel)
		_refresh_text_layout()
		return
	if _text_drag_mode == TextDragMode.ROTATE:
		var local_box := _image_pixels_to_local_rect(_text_box)
		var mouse_angle := (local_position - local_box.get_center()).angle()
		_text_rotation = _text_rotation_start + mouse_angle - _text_rotation_start_mouse_angle
		_refresh_text_rotated_preview()
		queue_redraw()


func _end_text_pointer_drag(local_position: Vector2) -> void:
	_update_text_pointer_drag(local_position)
	var completed_mode := _text_drag_mode
	_text_drag_mode = TextDragMode.NONE
	_text_resize_handle = -1
	if completed_mode == TextDragMode.CREATE:
		var delta := _local_to_unclamped_image_pixel(local_position) - _text_creation_start
		if absi(delta.x) < TEXT_MEANINGFUL_DRAG and absi(delta.y) < TEXT_MEANINGFUL_DRAG:
			_text_box = _get_default_text_box(_text_creation_start)
		else:
			_text_box.size = Vector2i(
				maxi(TEXT_MIN_BOX_SIZE.x, _text_box.size.x),
				maxi(TEXT_MIN_BOX_SIZE.y, _text_box.size.y)
			)
		_has_text_draft = true
		_text_rotation = 0.0
		_text_editor.text = ""
		_text_editor.visible = true
		_reset_text_caret_blink()
		_refresh_text_layout()
		text_draft_started.emit()
	else:
		_refresh_text_layout()
	call_deferred("focus_text_editor")
	queue_redraw()


func _get_default_text_box(start: Vector2i) -> Rect2i:
	var default_size := Vector2i(
		mini(TEXT_DEFAULT_BOX_SIZE.x, _image.get_width()),
		mini(maxi(TEXT_DEFAULT_BOX_SIZE.y, text_font_size * 4), _image.get_height())
	)
	var position := Vector2i(
		clampi(start.x, 0, maxi(0, _image.get_width() - default_size.x)),
		clampi(start.y, 0, maxi(0, _image.get_height() - default_size.y))
	)
	return Rect2i(position, Vector2i(maxi(TEXT_MIN_BOX_SIZE.x, default_size.x), maxi(TEXT_MIN_BOX_SIZE.y, default_size.y)))


func _get_resized_text_box(pixel: Vector2i) -> Rect2i:
	var left := _text_drag_start_box.position.x
	var top := _text_drag_start_box.position.y
	var right := _text_drag_start_box.end.x
	var bottom := _text_drag_start_box.end.y
	if _text_resize_handle in [0, 6, 7]:
		left = mini(pixel.x, right - TEXT_MIN_BOX_SIZE.x)
	if _text_resize_handle in [2, 3, 4]:
		right = maxi(pixel.x, left + TEXT_MIN_BOX_SIZE.x)
	if _text_resize_handle in [0, 1, 2]:
		top = mini(pixel.y, bottom - TEXT_MIN_BOX_SIZE.y)
	if _text_resize_handle in [4, 5, 6]:
		bottom = maxi(pixel.y, top + TEXT_MIN_BOX_SIZE.y)
	var result := Rect2i(Vector2i(left, top), Vector2i(right - left, bottom - top))
	result.size.x = mini(result.size.x, MAX_IMAGE_SIZE)
	result.size.y = mini(result.size.y, MAX_IMAGE_SIZE)
	return result


func _local_to_unclamped_image_pixel(local_position: Vector2) -> Vector2i:
	var display_scale := maxf(0.0001, _get_display_scale())
	return Vector2i(floori((local_position.x - _image_rect.position.x) / display_scale), floori((local_position.y - _image_rect.position.y) / display_scale))


func _get_text_handle_rects(local_box: Rect2) -> Array[Rect2]:
	return _get_scale_handle_rects(local_box)


func _get_text_handle_at_position(local_position: Vector2) -> int:
	if not _has_text_draft:
		return -1
	var rects := _get_text_handle_rects(_image_pixels_to_local_rect(_text_box))
	for index in range(rects.size()):
		if rects[index].has_point(local_position):
			return index
	return -1


func _text_box_border_has_point(local_position: Vector2, local_box: Rect2) -> bool:
	if not local_box.grow(TEXT_HANDLE_SIZE).has_point(local_position):
		return false
	var inner := local_box.grow(-TEXT_HANDLE_SIZE * 0.65)
	return not inner.has_area() or not inner.has_point(local_position)


func _emit_hover_uv(local_position: Vector2) -> void:
	var document_local_rect := _image_pixels_to_local_rect(_document_rect)
	if document_local_rect.has_point(local_position):
		var normalized := Vector2(
			clampf((local_position.x - document_local_rect.position.x) / document_local_rect.size.x, 0.0, 1.0),
			clampf((local_position.y - document_local_rect.position.y) / document_local_rect.size.y, 0.0, 1.0)
		)
		hover_uv_changed.emit(normalized, true)
	else:
		hover_uv_changed.emit(Vector2.ZERO, false)


func _emit_hover_at_mouse() -> void:
	_emit_hover_uv(get_local_mouse_position())


func _begin_live_stroke_state() -> void:
	_is_drawing = true
	_stroke_start_tiles = {}
	_stroke_uses_tiles = false
	_stroke_has_changes = false
	_live_composite_dirty_tiles.clear()
	_live_composite_refresh_pending = false


func _prepare_drawing_destination() -> bool:
	if _loading_text_layer: return true
	return not prepare_drawing_layer.is_valid() or bool(prepare_drawing_layer.call(active_tool))

func _begin_stroke(local_position: Vector2) -> void:
	if not _image_rect.has_point(local_position) or not _prepare_drawing_destination(): return
	if not editing_enabled:
		return
	_begin_live_stroke_state()
	_stroke_start_image = get_image_copy()
	_begin_stroke_coverage()
	_last_pixel = _local_to_snapped_brush_pixel(local_position)
	_stamp(_last_pixel)
	_refresh_texture()


func _continue_stroke(local_position: Vector2) -> void:
	if not editing_enabled:
		return
	if not _image_rect.has_point(local_position):
		_end_stroke()
		return
	var pixel := _local_to_snapped_brush_pixel(local_position)
	_draw_line(_last_pixel, pixel)
	_last_pixel = pixel
	_refresh_texture()


func _end_stroke() -> void:
	if not _is_drawing:
		return
	_is_drawing = false
	_uv_stroke_repeat = false
	if _stroke_start_image:
		if _stroke_has_changes:
			_flush_live_composite_refresh()
			stroke_committed.emit(_stroke_start_image)
		_stroke_start_image = null
	_stroke_has_changes = false
	_stroke_coverage = StrokeCoverage.new()
	_stroke_start_tiles = {}
	_stroke_uses_tiles = false
	drawing_gesture_finished.emit()
	queue_redraw()


func _cancel_stroke() -> void:
	if not _is_drawing:
		return
	_is_drawing = false
	_uv_stroke_repeat = false
	if _stroke_uses_tiles:
		for tile in _stroke_start_tiles:
			var patch: Image = _stroke_start_tiles[tile]
			_image.blit_rect(patch, Rect2i(Vector2i.ZERO, patch.get_size()), tile * 128)
		_refresh_display_texture()
		image_changed.emit(_image)
	_stroke_start_tiles = {}
	_stroke_uses_tiles = false
	if _stroke_start_image:
		_image = _stroke_start_image.duplicate()
		_refresh_display_texture()
		_stroke_start_image = null
		image_changed.emit(_image)
	_stroke_coverage = StrokeCoverage.new()
	_stroke_has_changes = false
	_live_composite_dirty_tiles.clear()
	_live_composite_refresh_pending = false
	drawing_gesture_finished.emit()
	queue_redraw()


func get_gradient_stops() -> Array:
	if not gradient_stops.is_empty(): return gradient_stops.duplicate(true)
	var last := Color(brush_color.r, brush_color.g, brush_color.b, 0) if gradient_transparent else background_color
	return [{"position": 0.0, "color": brush_color}, {"position": 1.0, "color": last}]

func get_gradient_settings() -> Dictionary:
	return {"fg": brush_color, "bg": background_color, "radial": gradient_radial, "transparent": gradient_transparent, "reverse": gradient_reverse, "opacity": gradient_opacity, "alpha_lock": alpha_lock and not gradient_layer_mode, "stops": get_gradient_stops()}

func select_gradient_stop(index: int) -> void:
	gradient_selected_stop = clampi(index, 0, get_gradient_stops().size() - 1)
	gradient_stops_changed.emit()
	queue_redraw()

func edit_gradient_stop(index: int, color: Color, position: float) -> void:
	var stops := get_gradient_stops()
	if index < 0 or index >= stops.size(): return
	stops[index].color = color
	if index > 0 and index < stops.size() - 1:
		# Keep identity/order stable while dragging; stops cannot cross neighbors.
		stops[index].position = clampf(position, stops[index - 1].position + 0.0001, stops[index + 1].position - 0.0001)
	gradient_stops = stops
	_refresh_gradient_settings()

func add_gradient_stop(duplicate_selected := false) -> void:
	var stops := get_gradient_stops()
	var index := mini(gradient_selected_stop, stops.size() - 2)
	var position: float = (stops[index].position + stops[index + 1].position) * 0.5
	if stops[index + 1].position - stops[index].position < 0.0004: return
	var settings := get_gradient_settings()
	settings.reverse = false
	settings.opacity = 1.0
	var color: Color = stops[gradient_selected_stop].color if duplicate_selected else GradientRaster.make_ramp(settings).sample(position)
	stops.insert(index + 1, {"position": position, "color": color})
	gradient_stops = stops
	gradient_selected_stop = index + 1
	_refresh_gradient_settings()

func delete_gradient_stop() -> void:
	var stops := get_gradient_stops()
	if gradient_selected_stop <= 0 or gradient_selected_stop >= stops.size() - 1: return
	stops.remove_at(gradient_selected_stop)
	gradient_stops = stops
	gradient_selected_stop = mini(gradient_selected_stop, stops.size() - 1)
	_gradient_drag_stop = -1
	_refresh_gradient_settings()

func reset_gradient_stops() -> void:
	gradient_stops.clear()
	gradient_selected_stop = 0
	_refresh_gradient_settings()

func _refresh_gradient_settings() -> void:
	if _gradient_base:
		_gradient_settings = get_gradient_settings()
		_gradient_pending = true
	gradient_stops_changed.emit()
	queue_redraw()

func _drag_gradient_handle(point: Vector2, constrain: bool) -> void:
	if _gradient_base and _gradient_drag_stop != -1:
		var delta := _gradient_end - _gradient_start
		if delta.length_squared() > 0.000001:
			var offset := (point - _gradient_start).dot(delta) / delta.length_squared()
			edit_gradient_stop(_gradient_drag_stop, get_gradient_stops()[_gradient_drag_stop].color, 1.0 - offset if gradient_reverse else offset)
		return
	if not _gradient_base or _gradient_drag_handle == -1: return
	_gradient_raw_pointer = point
	if _gradient_drag_handle == 1:
		update_gradient(point, constrain)
	else:
		if constrain:
			var delta := point - _gradient_end
			point = _gradient_end + Vector2.from_angle(snappedf(delta.angle(), PI / 4.0)) * delta.length()
		_gradient_start = point
		_gradient_pending = true
		queue_redraw()

func load_gradient_layer(recipe: Dictionary, mask: Image, origin: Vector2i) -> void:
	cancel_gradient()
	_gradient_creating_layer = false
	var settings := GradientRaster.recipe_settings(recipe)
	gradient_stops = settings.stops
	gradient_selected_stop = 0
	gradient_radial = settings.radial
	gradient_reverse = settings.reverse
	gradient_opacity = settings.opacity
	var offset := origin - _workspace_origin
	_gradient_base = Image.create_empty(_image.get_width(), _image.get_height(), false, Image.FORMAT_RGBA8)
	_gradient_start = Vector2(recipe.start[0], recipe.start[1]) + Vector2(offset)
	_gradient_end = Vector2(recipe.end[0], recipe.end[1]) + Vector2(offset)
	_gradient_raw_end = _gradient_end
	_gradient_area = Rect2i(Vector2i.ZERO, _image.get_size())
	_gradient_mask = Image.create_empty(_image.get_width(), _image.get_height(), false, Image.FORMAT_RGBA8)
	_gradient_mask.blit_rect(mask, Rect2i(Vector2i.ZERO, mask.get_size()), offset)
	_gradient_mask_origin = Vector2i.ZERO
	_gradient_settings = get_gradient_settings()
	_gradient_settings.alpha_lock = false
	_gradient_pending = true
	gradient_stops_changed.emit()
	gradient_draft_changed.emit()
	queue_redraw()

func gradient_layer_payload() -> Dictionary:
	if not _gradient_base or _gradient_start.is_equal_approx(_gradient_end): return {}
	var mask := Image.create_empty(_image.get_width(), _image.get_height(), false, Image.FORMAT_RGBA8)
	if _gradient_mask:
		mask.blit_rect(_gradient_mask, Rect2i(_gradient_area.position - _gradient_mask_origin, _gradient_area.size), _gradient_area.position)
	else:
		mask.fill_rect(_gradient_area, Color.WHITE)
	var recipe := GradientRaster.recipe(_gradient_start, _gradient_end, _gradient_settings)
	return {"recipe": recipe, "mask": mask, "origin": _workspace_origin, "create_layer": _gradient_creating_layer, "image": GradientRaster.render_recipe(recipe, _image.get_size(), mask)}

func begin_gradient(start: Vector2) -> bool:
	if not _document_rect.has_point(Vector2i(start)) or not _prepare_drawing_destination(): return false
	if not (editing_enabled or gradient_editing_enabled) or not _image or not _document_rect.has_point(Vector2i(start)): return false
	cancel_gradient()
	_gradient_creating_layer = gradient_layer_mode
	_gradient_area = _document_rect.intersection(Rect2i(Vector2i.ZERO, _image.get_size()))
	if _has_selection: _gradient_area = _gradient_area.intersection(_selection_rect)
	if not _gradient_area.has_area(): return false
	_gradient_base = get_image_copy()
	if gradient_layer_mode:
		_gradient_base.fill(Color.TRANSPARENT)
	_gradient_start = start
	_gradient_end = start
	_gradient_raw_end = start
	_gradient_settings = get_gradient_settings()
	_gradient_mask = _selection_mask.duplicate() if _has_selection and _selection_mask else null
	_gradient_mask_origin = _selection_rect.position
	_has_preview = false
	gradient_gesture_started.emit()
	gradient_draft_changed.emit()
	queue_redraw()
	return true

func update_gradient(end: Vector2, constrain := false) -> void:
	if not _gradient_base: return
	_gradient_raw_end = end
	if constrain:
		var delta := end - _gradient_start
		end = _gradient_start + Vector2.from_angle(snappedf(delta.angle(), PI / 4.0)) * delta.length()
	if _gradient_end == end: return
	_gradient_end = end
	_gradient_pending = true
	queue_redraw()

func _refresh_gradient_preview() -> void:
	_gradient_pending = false
	if not _gradient_base: return
	_gradient_preview = GradientRaster.render(_gradient_base, _gradient_area, _gradient_start, _gradient_end, _gradient_settings, _gradient_mask, _gradient_mask_origin, 512)
	_show_gradient_preview()

func _show_gradient_preview() -> void:
	if not _gradient_preview:
		_gradient_texture = null
		queue_redraw()
		return
	var display: Image
	if gradient_layer_mode and gradient_layer_preview_compositor.is_valid():
		display = gradient_layer_preview_compositor.call(_gradient_preview)
	else:
		display = _make_display_image(_gradient_preview)
	if _gradient_texture: _gradient_texture.update(display)
	else: _gradient_texture = ImageTexture.create_from_image(display)
	queue_redraw()

func _advance_gradient_preview() -> void:
	if _gradient_worker and _gradient_worker.is_started():
		if _gradient_worker.is_alive(): return
		var result: Image = _gradient_worker.wait_to_finish()
		_gradient_worker = null
		if _gradient_base and _gradient_worker_revision == _gradient_revision:
			_gradient_preview = result
			_show_gradient_preview()
	if not _gradient_pending or not _gradient_base: return
	if maxi(_gradient_area.size.x, _gradient_area.size.y) <= 512:
		_refresh_gradient_preview()
		return
	var colors := GradientRaster.make_colors(_gradient_area, _gradient_start, _gradient_end, _gradient_settings, 512)
	_gradient_pending = false
	_gradient_worker_revision = _gradient_revision
	_gradient_worker = Thread.new()
	var error := _gradient_worker.start(GradientRaster.blend.bind(_gradient_base, _gradient_area, colors, _gradient_settings.duplicate(), _gradient_mask, _gradient_mask_origin))
	if error != OK:
		_gradient_worker = null
		_refresh_gradient_preview()

func commit_gradient() -> bool:
	if not _gradient_base: return false
	if _gradient_start.is_equal_approx(_gradient_end):
		cancel_gradient()
		return false
	if not (editing_enabled or gradient_editing_enabled):
		cancel_gradient()
		return false
	if gradient_layer_mode and gradient_layer_commit_requested.has_connections():
		var payload := gradient_layer_payload()
		if payload.is_empty(): return false
		gradient_layer_commit_requested.emit(payload)
		return true
	if maxi(_gradient_area.size.x, _gradient_area.size.y) > 512:
		_gradient_preview = GradientRaster.render(_gradient_base, _gradient_area, _gradient_start, _gradient_end, _gradient_settings, _gradient_mask, _gradient_mask_origin)
	elif _gradient_pending: _refresh_gradient_preview()
	var previous := _gradient_base
	var next := _gradient_preview
	var changed := next != null and next.get_data() != previous.get_data()
	cancel_gradient()
	if not changed: return false
	_image = next
	_refresh_texture()
	stroke_committed.emit(previous)
	return true

func cancel_gradient() -> bool:
	drawing_gesture_finished.emit()
	var was_active := _gradient_base != null
	_gradient_revision += 1
	_gradient_base = null
	_gradient_creating_layer = false
	_gradient_preview = null
	_gradient_texture = null
	_gradient_mask = null
	_gradient_settings.clear()
	_gradient_pending = false
	_gradient_drag_handle = -1
	_gradient_drag_stop = -1
	if was_active:
		queue_redraw()
		gradient_draft_changed.emit()
	return was_active

func _draw_gradient_preview() -> void:
	if not _gradient_base: return
	if _gradient_texture:
		_draw_checkerboard(_image_pixels_to_local_rect(_document_rect))
		_draw_texture_in_pixel_rect(_gradient_texture, Rect2i(Vector2i.ZERO, _image.get_size()), 0)
	var start := _image_pixel_center_to_local(Vector2i(_gradient_start))
	var end := _image_pixel_center_to_local(Vector2i(_gradient_end))
	var accent := get_theme_color("accent_color", "Editor") if has_theme_color("accent_color", "Editor") else Color("57a0ff")
	draw_line(start, end, Color.BLACK, 5)
	draw_line(start, end, accent, 2)
	var stops := get_gradient_stops()
	for i in range(stops.size()):
		var offset: float = 1.0 - stops[i].position if gradient_reverse else stops[i].position
		var point := start.lerp(end, offset)
		if i == gradient_selected_stop: draw_circle(point, 10, accent, false, 2)
		draw_circle(point, 8, Color.BLACK)
		draw_circle(point, 6, accent)
		draw_circle(point, 4, stops[i].color)

func _begin_shape_preview(local_position: Vector2) -> void:
	if not _image_rect.has_point(local_position) or not _prepare_drawing_destination(): return
	if not editing_enabled:
		return
	_is_shape_previewing = true
	_use_lightweight_shape_preview = true
	_shape_start_pixel = _local_to_snapped_image_pixel(local_position)
	_shape_pointer_pixel = _shape_start_pixel
	_has_preview = false
	_set_canvas_mouse_hidden(true)
	queue_redraw()


func _update_shape_preview(local_position: Vector2) -> void:
	if not editing_enabled:
		return
	_shape_pointer_pixel = _local_to_snapped_image_pixel(local_position)
	queue_redraw()


func _commit_shape_preview(local_position: Vector2) -> void:
	if not editing_enabled or not _is_shape_previewing:
		return

	_shape_pointer_pixel = _local_to_snapped_image_pixel(local_position)
	_commit_current_shape()


func _commit_current_shape() -> bool:
	if not editing_enabled:
		cancel_surface_shape_preview()
		return false
	_is_shape_previewing = false
	_use_lightweight_shape_preview = false
	_clear_shape_preview_image()
	_set_canvas_mouse_hidden(false)
	var previous_image: Image = get_image_copy()
	_begin_live_stroke_state()
	_stroke_start_image = previous_image
	_begin_stroke_coverage()
	if not _raster_active_shape():
		_is_drawing = false
		_stroke_start_image = null
		_stroke_coverage = StrokeCoverage.new()
		_surface_shape_previewing = false
		_surface_shape_endpoint_valid = false
		_surface_shape_scaled_preview_only = false
		_surface_shape_settings.clear()
		_clear_surface_shape_base_preview()
		queue_redraw()
		return false

	var shape_changed := _stroke_has_changes
	if shape_changed:
		# Keep the live-stroke state active while refreshing so layered canvases
		# composite only the dirty tiles instead of rebuilding the complete image.
		_refresh_texture()
		_flush_live_composite_refresh()
	_is_drawing = false
	_stroke_start_image = null
	_stroke_coverage = StrokeCoverage.new()
	_surface_shape_previewing = false
	_surface_shape_endpoint_valid = false
	_surface_shape_scaled_preview_only = false
	_surface_shape_settings.clear()
	_clear_surface_shape_base_preview()
	if shape_changed:
		stroke_committed.emit(previous_image)
		return true
	_live_composite_dirty_tiles.clear()
	_live_composite_refresh_pending = false
	queue_redraw()
	return false


func _raster_active_shape() -> bool:
	var restore_settings: Dictionary = {}
	if _surface_shape_previewing and not _surface_shape_settings.is_empty():
		restore_settings = _capture_shape_raster_settings()
		_suspend_shape_preview_refresh = true
		_apply_shape_raster_settings(_surface_shape_settings)
	var result := _raster_active_shape_with_current_settings()
	if not restore_settings.is_empty():
		_apply_shape_raster_settings(restore_settings)
		_suspend_shape_preview_refresh = false
	return result


func _raster_active_shape_with_current_settings() -> bool:
	var endpoints := _get_active_shape_endpoints()
	var from_pixel: Vector2i = endpoints[0]
	var to_pixel: Vector2i = endpoints[1]
	if _can_use_native_shape_raster() and not _is_shape_preview_rasterizing:
		return _raster_active_shape_native(from_pixel, to_pixel)
	_shape_outline_pixels.clear()
	_begin_mirror_raster_scope()
	if active_tool == ToolMode.LINE:
		_draw_line(from_pixel, to_pixel)
		_end_mirror_raster_scope()
		return true
	if active_tool == ToolMode.RECTANGLE:
		_is_shape_outline_rasterizing = true
		_draw_rectangle_outline(from_pixel, to_pixel)
		_is_shape_outline_rasterizing = false
		if shape_fill_mode != ShapeFillMode.NONE:
			_mirror_generated_pixels.clear()
			_is_shape_fill_rasterizing = true
			_draw_filled_rectangle(from_pixel, to_pixel, _get_shape_fill_color())
			_is_shape_fill_rasterizing = false
		_end_mirror_raster_scope()
		_shape_outline_pixels.clear()
		return true
	if active_tool == ToolMode.ELLIPSE:
		_is_shape_outline_rasterizing = true
		_draw_ellipse_outline(from_pixel, to_pixel)
		_is_shape_outline_rasterizing = false
		if shape_fill_mode != ShapeFillMode.NONE:
			_mirror_generated_pixels.clear()
			_is_shape_fill_rasterizing = true
			_draw_filled_ellipse(from_pixel, to_pixel, _get_shape_fill_color())
			_is_shape_fill_rasterizing = false
		_end_mirror_raster_scope()
		_shape_outline_pixels.clear()
		return true
	_end_mirror_raster_scope()
	_shape_outline_pixels.clear()
	return false


func _can_use_native_shape_raster() -> bool:
	var fill_color := _get_shape_fill_color()
	return (
		pixel_perfect
		and brush_head == BrushHead.SQUARE
		and brush_color.a >= 0.999999
		and (shape_fill_mode == ShapeFillMode.NONE or fill_color.a >= 0.999999)
		and not alpha_lock
		and not _has_selection
		and mirror_mode == MirrorMode.OFF
	)


func _raster_active_shape_native(from_pixel: Vector2i, to_pixel: Vector2i) -> bool:
	if active_tool not in [ToolMode.LINE, ToolMode.RECTANGLE, ToolMode.ELLIPSE]:
		return false
	var image_bounds := Rect2i(Vector2i.ZERO, _image.get_size())
	var affected_rect := _get_pixel_rect(from_pixel, to_pixel).grow(maxi(1, ceili(float(brush_size) * 0.5) + 1)).intersection(image_bounds)
	if not affected_rect.has_area():
		return true
	var before: Image = _image.get_region(affected_rect)
	_native_draw_shape_on_image(
		_image,
		active_tool,
		from_pixel,
		to_pixel,
		brush_size,
		brush_color,
		shape_fill_mode,
		_get_shape_fill_color()
	)
	var after: Image = _image.get_region(affected_rect)
	if before.get_data() != after.get_data():
		_stroke_has_changes = true
	return true


func _native_draw_shape_on_image(
	target: Image,
	tool: int,
	from_pixel: Vector2i,
	to_pixel: Vector2i,
	outline_size: int,
	outline_color: Color,
	fill_mode_value: int,
	fill_color: Color
) -> void:
	if not target or target.is_empty():
		return
	var shape_rect := _get_pixel_rect(from_pixel, to_pixel)
	if fill_mode_value != ShapeFillMode.NONE:
		if tool == ToolMode.RECTANGLE:
			_native_blend_solid_rect(target, shape_rect, fill_color)
		elif tool == ToolMode.ELLIPSE:
			_native_blend_filled_ellipse(target, shape_rect, fill_color)
	match tool:
		ToolMode.LINE:
			_native_stamp_square_line(target, from_pixel, to_pixel, outline_size, outline_color)
		ToolMode.RECTANGLE:
			var left := shape_rect.position.x
			var top := shape_rect.position.y
			var right := shape_rect.end.x - 1
			var bottom := shape_rect.end.y - 1
			_native_stamp_square_line(target, Vector2i(left, top), Vector2i(right, top), outline_size, outline_color)
			_native_stamp_square_line(target, Vector2i(right, top), Vector2i(right, bottom), outline_size, outline_color)
			_native_stamp_square_line(target, Vector2i(right, bottom), Vector2i(left, bottom), outline_size, outline_color)
			_native_stamp_square_line(target, Vector2i(left, bottom), Vector2i(left, top), outline_size, outline_color)
		ToolMode.ELLIPSE:
			if shape_rect.size.x <= 1 or shape_rect.size.y <= 1:
				_native_stamp_square_line(target, from_pixel, to_pixel, outline_size, outline_color)
				return
			var center := Vector2(shape_rect.position) + (Vector2(shape_rect.size) - Vector2.ONE) * 0.5
			var radius := (Vector2(shape_rect.size) - Vector2.ONE) * 0.5
			var steps := max(16, int(ceil(TAU * maxf(radius.x, radius.y) * 1.5)))
			for index in range(steps):
				var angle := TAU * float(index) / float(steps)
				var pixel := center + Vector2(cos(angle) * radius.x, sin(angle) * radius.y)
				_native_stamp_square(target, Vector2i(roundi(pixel.x), roundi(pixel.y)), outline_size, outline_color)


func _native_stamp_square_line(
	target: Image,
	from_pixel: Vector2i,
	to_pixel: Vector2i,
	stamp_size: int,
	color: Color
) -> void:
	var distance := from_pixel.distance_to(to_pixel)
	var steps := max(1, int(ceil(distance / max(1.0, float(stamp_size) * 0.16))))
	for index in range(steps + 1):
		var weight := float(index) / float(steps)
		var pixel := Vector2(from_pixel).lerp(Vector2(to_pixel), weight)
		_native_stamp_square(target, Vector2i(roundi(pixel.x), roundi(pixel.y)), stamp_size, color)


func _native_stamp_square(target: Image, center: Vector2i, stamp_size: int, color: Color) -> void:
	var resolved_size := maxi(1, stamp_size)
	var offset := floori(float(resolved_size) * 0.5)
	_native_blend_solid_rect(
		target,
		Rect2i(center - Vector2i.ONE * offset, Vector2i.ONE * resolved_size),
		color
	)


func _native_blend_solid_rect(target: Image, requested_rect: Rect2i, color: Color) -> void:
	var clipped := requested_rect.intersection(Rect2i(Vector2i.ZERO, target.get_size()))
	if not clipped.has_area() or color.a <= 0.0:
		return
	if target == _image:
		_mark_live_composite_rect_dirty(clipped)
	if color.a >= 0.999999:
		target.fill_rect(clipped, _round_color_for_rgba8_storage(color))
		return
	var source := Image.create_empty(clipped.size.x, clipped.size.y, false, Image.FORMAT_RGBA8)
	source.fill(color)
	target.blend_rect(source, Rect2i(Vector2i.ZERO, clipped.size), clipped.position)


func _native_blend_filled_ellipse(target: Image, requested_rect: Rect2i, color: Color) -> void:
	var clipped := requested_rect.intersection(Rect2i(Vector2i.ZERO, target.get_size()))
	if not clipped.has_area() or color.a <= 0.0:
		return
	if target == _image:
		_mark_live_composite_rect_dirty(clipped)
	var center := Vector2(requested_rect.position) + (Vector2(requested_rect.size) - Vector2.ONE) * 0.5
	var radius := Vector2(requested_rect.size) * 0.5
	if radius.x <= 0.0 or radius.y <= 0.0:
		return
	var overlay: Image
	if color.a < 0.999999:
		overlay = Image.create_empty(clipped.size.x, clipped.size.y, false, Image.FORMAT_RGBA8)
		overlay.fill(Color.TRANSPARENT)
	for y in range(clipped.position.y, clipped.end.y):
		var normalized_y := (float(y) - center.y) / radius.y
		var horizontal_weight := 1.0 - normalized_y * normalized_y
		if horizontal_weight < 0.0:
			continue
		var horizontal_radius := radius.x * sqrt(horizontal_weight)
		var span_left := maxi(clipped.position.x, ceili(center.x - horizontal_radius))
		var span_right := mini(clipped.end.x - 1, floori(center.x + horizontal_radius))
		if span_right < span_left:
			continue
		var span := Rect2i(Vector2i(span_left, y), Vector2i(span_right - span_left + 1, 1))
		if overlay:
			overlay.fill_rect(Rect2i(span.position - clipped.position, span.size), color)
		else:
			target.fill_rect(span, _round_color_for_rgba8_storage(color))
	if overlay:
		target.blend_rect(overlay, Rect2i(Vector2i.ZERO, overlay.get_size()), clipped.position)


func _get_shape_fill_color() -> Color:
	return background_color if shape_fill_mode == ShapeFillMode.BACKGROUND else brush_color


func _refresh_shape_preview_image() -> void:
	if not _is_shape_previewing or _is_shape_preview_rasterizing or _suspend_shape_preview_refresh:
		return
	if _use_lightweight_shape_preview or _surface_shape_scaled_preview_only:
		_clear_shape_preview_image()
		queue_redraw()
		return

	_clear_shape_preview_image()
	var previous_is_drawing := _is_drawing
	var previous_stroke_start_image := _stroke_start_image
	var previous_stroke_coverage := _stroke_coverage
	var previous_stroke_has_changes := _stroke_has_changes
	var previous_dirty_tiles := _live_composite_dirty_tiles.duplicate()
	var previous_refresh_pending := _live_composite_refresh_pending
	_is_shape_preview_rasterizing = true
	_shape_preview_original_pixels.clear()
	_is_drawing = true
	_stroke_start_image = null
	_begin_stroke_coverage()
	var valid_shape := _raster_active_shape()
	_is_drawing = previous_is_drawing
	_stroke_start_image = previous_stroke_start_image
	_stroke_coverage = previous_stroke_coverage
	_stroke_has_changes = previous_stroke_has_changes
	_live_composite_dirty_tiles = previous_dirty_tiles
	_live_composite_refresh_pending = previous_refresh_pending
	_is_shape_preview_rasterizing = false

	if valid_shape and not _shape_preview_original_pixels.is_empty():
		var width := _image.get_width()
		var left := width
		var top := _image.get_height()
		var right := -1
		var bottom := -1
		for key in _shape_preview_original_pixels:
			var index := int(key)
			var x := index % width
			var y := index / width
			left = mini(left, x)
			top = mini(top, y)
			right = maxi(right, x)
			bottom = maxi(bottom, y)
		_shape_preview_rect = Rect2i(Vector2i(left, top), Vector2i(right - left + 1, bottom - top + 1))
		var preview_composite: Variant
		if _display_region_compositor.is_valid():
			preview_composite = _display_region_compositor.call(_shape_preview_rect, _image)
		if (
			preview_composite is Image
			and not preview_composite.is_empty()
			and preview_composite.get_size() == _shape_preview_rect.size
		):
			_shape_preview_image = preview_composite
		elif _display_compositor.is_valid():
			# Compatibility fallback for compositor clients that have not supplied
			# the optional region callback.
			_shape_preview_image = _make_display_image(_image).get_region(_shape_preview_rect)
		else:
			_shape_preview_image = _image.get_region(_shape_preview_rect)

	for key in _shape_preview_original_pixels:
		var index := int(key)
		_image.set_pixel(index % _image.get_width(), index / _image.get_width(), _shape_preview_original_pixels[key])
	_shape_preview_original_pixels.clear()

	if _shape_preview_image and not _shape_preview_image.is_empty():
		_shape_preview_texture = ImageTexture.create_from_image(_shape_preview_image)


func _clear_shape_preview_image() -> void:
	drawing_gesture_finished.emit()
	_shape_preview_image = null
	_shape_preview_texture = null
	_shape_preview_rect = Rect2i()


func _draw_shape_preview_image() -> void:
	if not _is_shape_previewing or not _shape_preview_texture or not _shape_preview_rect.has_area():
		return
	var local_rect := _image_pixels_to_local_rect(_shape_preview_rect)
	var visible_rect := local_rect.intersection(_get_work_rect())
	if not visible_rect.has_area():
		return
	_draw_checkerboard(_image_rect, visible_rect)
	var source_position := Vector2(
		(visible_rect.position.x - local_rect.position.x) / local_rect.size.x * float(_shape_preview_rect.size.x),
		(visible_rect.position.y - local_rect.position.y) / local_rect.size.y * float(_shape_preview_rect.size.y)
	)
	var source_size := Vector2(
		visible_rect.size.x / local_rect.size.x * float(_shape_preview_rect.size.x),
		visible_rect.size.y / local_rect.size.y * float(_shape_preview_rect.size.y)
	)
	draw_texture_rect_region(_shape_preview_texture, visible_rect, Rect2(source_position, source_size))


func _fill_at_position(local_position: Vector2) -> void:
	if not _image_rect.has_point(local_position) or not _prepare_drawing_destination(): return
	if not editing_enabled or not _image_rect.has_point(local_position):
		return

	var fill_pixel := _local_to_image_pixel(local_position)
	var previous_image := get_image_copy()
	if _flood_fill(fill_pixel, brush_color):
		_refresh_texture()
		stroke_committed.emit(previous_image)


func _pick_color_at_position(local_position: Vector2) -> void:
	if not _image_rect.has_point(local_position):
		return

	var sample_pixel := _local_to_image_pixel(local_position)
	var display_image := _make_display_image(_image)
	color_picked.emit(display_image.get_pixel(sample_pixel.x, sample_pixel.y), sample_pixel)


# Selection creation, transforms, floating selections, and clipboard image edits.
func _begin_selection_preview(local_position: Vector2) -> void:
	if _has_floating_selection:
		_commit_floating_selection()
	_is_selecting = true
	_selection_start_pixel = _local_to_snapped_image_pixel(local_position)
	_selection_end_pixel = _selection_start_pixel
	_has_selection = false
	_selection_mask = null
	_has_preview = false
	queue_redraw()


func _update_selection_preview(local_position: Vector2) -> void:
	_selection_end_pixel = _get_constrained_selection_end_pixel(_local_to_snapped_image_pixel(local_position))
	queue_redraw()


func _commit_selection_preview(_local_position: Vector2) -> void:
	if not _is_selecting:
		return

	_selection_rect = _get_pixel_rect(_selection_start_pixel, _selection_end_pixel)
	_has_selection = true
	_selection_mask = null
	_is_selecting = false
	selection_committed.emit(_selection_rect)
	queue_redraw()


func _begin_lasso_selection(local_position: Vector2) -> void:
	if _has_floating_selection:
		_commit_floating_selection()
	_is_lasso_selecting = true
	_lasso_points.clear()
	var start_pixel := _local_to_snapped_image_pixel(local_position)
	_lasso_points.push_back(start_pixel)
	_has_selection = false
	_selection_mask = null
	_has_preview = false
	queue_redraw()


func _update_lasso_selection(local_position: Vector2) -> void:
	var pixel := _local_to_snapped_image_pixel(local_position)
	if _lasso_points.is_empty() or _lasso_points.back() != pixel:
		_lasso_points.push_back(pixel)
	queue_redraw()


func _commit_lasso_selection(local_position: Vector2) -> void:
	if not _is_lasso_selecting:
		return

	_update_lasso_selection(local_position)
	_is_lasso_selecting = false
	if _lasso_points.size() < 3:
		_clear_selection()
		selection_cleared.emit()
		queue_redraw()
		return

	_selection_rect = _get_lasso_bounds(_lasso_points)
	_selection_mask = _create_lasso_mask(_lasso_points, _selection_rect)
	_has_selection = _selection_mask != null and not _selection_mask.is_empty()
	if _has_selection:
		selection_committed.emit(_selection_rect)
	else:
		selection_cleared.emit()
	queue_redraw()


func _begin_selection_transform(local_position: Vector2, mode: int, scale_handle := -1) -> void:
	if not editing_enabled:
		return
	if not _has_selection:
		return

	var clipped_rect := _floating_rect if _has_floating_selection else _clip_pixel_rect(_selection_rect)
	if clipped_rect.size.x <= 0 or clipped_rect.size.y <= 0:
		return

	_is_transforming_selection = true
	_selection_transform_mode = mode
	_selection_scale_handle = scale_handle
	_selection_transform_start_pixel = _local_to_image_pixel(local_position)
	_selection_transform_start_rect = _selection_rect
	_selection_transform_previous_image = get_image_copy()
	_selection_preview_image = _get_rotated_floating_image() if _has_floating_selection else _copy_selected_image()
	_selection_preview_texture = ImageTexture.create_from_image(_selection_preview_image)
	_selection_preview_rect = clipped_rect
	_selection_preview_angle = 0.0
	_selection_transform_start_angle = _floating_angle if _has_floating_selection else 0.0
	_selection_transform_start_mouse_angle = _get_angle_from_selection_center(local_position)
	_selection_transform_flip_h = false
	_selection_transform_flip_v = false
	_selection_transform_started_floating = _has_floating_selection
	if not _selection_transform_started_floating:
		_clear_selected_pixels()
	else:
		_clear_floating_selection(false)
	_has_selection = false
	_selection_mask = null
	_has_preview = false
	_refresh_texture()


func _update_selection_transform(local_position: Vector2) -> void:
	if not _is_transforming_selection:
		return

	var pixel := _local_to_image_pixel(local_position)
	if _selection_transform_mode == SelectionTransformMode.MOVE:
		var delta := pixel - _selection_transform_start_pixel
		var next_position := _selection_transform_start_rect.position + delta
		if _can_snap_to_grid():
			next_position = _snap_image_pixel(next_position)
		_selection_preview_rect.position = _clamp_rect_position_partial(
			next_position,
			_selection_preview_rect.size
		)
	elif _selection_transform_mode == SelectionTransformMode.SCALE:
		if _can_snap_to_grid():
			pixel = _snap_image_pixel(pixel)
		_selection_preview_rect = _get_scaled_selection_rect(pixel, _shift_constrain)
		_selection_preview_texture = ImageTexture.create_from_image(_get_transformed_preview_image())
	elif _selection_transform_mode == SelectionTransformMode.ROTATE:
		_selection_preview_angle = _selection_transform_start_angle + _get_angle_from_selection_center(local_position) - _selection_transform_start_mouse_angle
	queue_redraw()


func _commit_selection_transform() -> void:
	if not editing_enabled or not _is_transforming_selection:
		return

	if _selection_preview_image and _selection_preview_rect.size.x > 0 and _selection_preview_rect.size.y > 0:
		var transformed_image := _get_transformed_preview_image()
		if _selection_transform_mode == SelectionTransformMode.ROTATE:
			var rotated_size := Vector2i(transformed_image.get_width(), transformed_image.get_height())
			var original_center := Vector2(_selection_preview_rect.position) + Vector2(_selection_preview_rect.size) * 0.5
			var rotated_position := Vector2i(roundi(original_center.x - float(rotated_size.x) * 0.5), roundi(original_center.y - float(rotated_size.y) * 0.5))
			_selection_preview_rect = Rect2i(_clamp_rect_position(rotated_position, rotated_size), rotated_size)
		if _selection_transform_started_floating:
			_set_floating_selection(transformed_image, _selection_preview_rect, _floating_mask, _selection_transform_previous_image)
			_selection_rect = _floating_rect
			_has_selection = true
		else:
			_set_floating_selection(transformed_image, _selection_preview_rect, _selection_mask, _selection_transform_previous_image)
			_selection_rect = _floating_rect
			_has_selection = true

	_is_transforming_selection = false
	_selection_transform_mode = SelectionTransformMode.NONE
	_selection_scale_handle = -1
	_selection_preview_image = null
	_selection_preview_texture = null
	_selection_transform_started_floating = false
	_refresh_texture()
	if _selection_transform_previous_image:
		stroke_committed.emit(_selection_transform_previous_image)
		_selection_transform_previous_image = null
	if _has_selection:
		selection_committed.emit(_selection_rect)


func _cancel_selection_transform() -> void:
	if not _is_transforming_selection:
		return

	if _selection_transform_started_floating and _selection_preview_image:
		_set_floating_selection(_selection_preview_image, _selection_transform_start_rect)
		_selection_rect = _floating_rect
		_has_selection = true
	else:
		if _selection_transform_previous_image:
			_image = _selection_transform_previous_image.duplicate()
			_refresh_display_texture()
			_selection_rect = _selection_transform_start_rect
			_has_selection = true
			image_changed.emit(get_image_copy())

	_is_transforming_selection = false
	_selection_transform_mode = SelectionTransformMode.NONE
	_selection_scale_handle = -1
	_selection_preview_image = null
	_selection_preview_texture = null
	_selection_preview_rect = Rect2i()
	_selection_preview_angle = 0.0
	_selection_transform_previous_image = null
	_selection_transform_started_floating = false
	selection_committed.emit(_selection_rect)
	queue_redraw()


func _rotate_selection_clockwise() -> void:
	_rotate_selection_quarter_turn(true)


func _rotate_selection_quarter_turn(clockwise: bool) -> bool:
	if not has_active_selection():
		return false
	var previous_image := get_image_copy()
	var source_rect := _floating_rect if _has_floating_selection else _clip_pixel_rect(_selection_rect)
	var source_image := _floating_image.duplicate() if _has_floating_selection else _copy_selected_image()
	var source_mask := _floating_mask.duplicate() if _floating_mask else (_selection_mask.duplicate() if _selection_mask else null)
	if not source_image or source_image.is_empty() or source_rect.size.x <= 0 or source_rect.size.y <= 0:
		return false
	if not _has_floating_selection:
		_clear_selected_pixels()
	var rotated_image := _rotate_image_quarter_turn(source_image, clockwise)
	var rotated_mask := _rotate_image_quarter_turn(source_mask, clockwise) if source_mask else null
	var center_twice := source_rect.position * 2 + source_rect.size
	var rotated_size := Vector2i(rotated_image.get_width(), rotated_image.get_height())
	var rotated_position := Vector2i(
		floori(float(center_twice.x - rotated_size.x) * 0.5),
		floori(float(center_twice.y - rotated_size.y) * 0.5)
	)
	rotated_position = _clamp_rect_position_partial(rotated_position, rotated_size)
	_set_floating_selection(rotated_image, Rect2i(rotated_position, rotated_size), rotated_mask, previous_image)
	stroke_committed.emit(previous_image)
	_floating_history_recorded = true
	selection_committed.emit(_selection_rect)
	_refresh_texture()
	return true


func _rotate_image_quarter_turn(source_image: Image, clockwise: bool) -> Image:
	var result := Image.create_empty(source_image.get_height(), source_image.get_width(), false, Image.FORMAT_RGBA8)
	result.fill(Color.TRANSPARENT)
	for y in range(source_image.get_height()):
		for x in range(source_image.get_width()):
			if clockwise:
				result.set_pixel(source_image.get_height() - 1 - y, x, source_image.get_pixel(x, y))
			else:
				result.set_pixel(y, source_image.get_width() - 1 - x, source_image.get_pixel(x, y))
	return result


# Fill, line, shape, and preview rasterization.
func _apply_dither_preset(preset: int) -> void:
	dither_matrix_size = 2 if preset <= DitherPreset.BAYER_2X2_75 else 4
	dither_density = [25.0, 50.0, 75.0][preset % 3]


func _apply_pattern_preset(preset: int) -> void:
	match preset:
		PatternPreset.HORIZONTAL_STRIPES:
			pattern_kind = PatternKind.STRIPES
			pattern_angle = 0.0
			pattern_thickness = 1
			pattern_gap = 1
		PatternPreset.VERTICAL_STRIPES:
			pattern_kind = PatternKind.STRIPES
			pattern_angle = 90.0
			pattern_thickness = 1
			pattern_gap = 1
		PatternPreset.DIAGONAL_STRIPES:
			pattern_kind = PatternKind.STRIPES
			pattern_angle = 45.0
			pattern_thickness = 1
			pattern_gap = 3
		PatternPreset.DOTS_4X4:
			pattern_kind = PatternKind.DOTS
			pattern_angle = 0.0
			pattern_cell_width = 4
			pattern_cell_height = 4
			pattern_dot_size = 1
		_:
			pattern_kind = PatternKind.CHECKER
			pattern_angle = 0.0
			pattern_cell_width = 1
			pattern_cell_height = 1


func _flood_fill(start: Vector2i, color: Color, apply_mirror := true, apply_fill_style := true, wrap_edges := false) -> bool:
	wrap_edges = wrap_edges or (material_coverage_mode and material_texture_repeat)
	if material_coverage_mode and material_fill_requested.is_valid() and _image.get_width() * _image.get_height() >= 1024 * 1024:
		material_fill_requested.call(start, apply_mirror, wrap_edges)
		return false
	if material_coverage_mode:
		apply_fill_style = false
		color = Color.WHITE
	var width: int = _image.get_width()
	var height: int = _image.get_height()
	if start.x < 0 or start.y < 0 or start.x >= width or start.y >= height:
		return false

	# Region discovery always reads this immutable snapshot. Pattern colors written
	# earlier in an operation therefore cannot alter later eligibility.
	var source_image := _image.duplicate()
	if material_coverage_mode and material_fill_reference: source_image = material_fill_reference
	var target_color: Color = source_image.get_pixel(start.x, start.y)
	var pair_foreground: Color = _previous_fill_foreground if _has_previous_fill_palette else brush_color
	var pair_background: Color = _previous_fill_background if _has_previous_fill_palette else background_color
	var use_custom_palette := (
		apply_fill_style
		and fill_target_mode == FillTargetMode.PREVIOUS_FILL_COLORS
		and not _previous_custom_fill_colors.is_empty()
		and _color_matches_previous_custom_fill(target_color)
	)
	var use_color_pair := (
		apply_fill_style
		and not use_custom_palette
		and fill_style != FillStyle.SOLID
		and fill_target_mode == FillTargetMode.PREVIOUS_FILL_COLORS
		and (
			_colors_match_with_tolerance(target_color, pair_foreground)
			or _colors_match_with_tolerance(target_color, pair_background)
		)
	)
	var stage_custom_render := apply_fill_style and fill_style == FillStyle.CUSTOM
	if fill_mode == FillMode.GLOBAL or fill_mode == FillMode.REPLACE_COLOR:
		var global_changed := false
		if stage_custom_render:
			var global_region := _discover_global_fill_pixels(
				source_image,
				target_color,
				use_color_pair,
				pair_foreground,
				pair_background,
				use_custom_palette
			)
			global_changed = _render_bucket_pixels(global_region, color, apply_fill_style)
		else:
			global_changed = _global_fill(
				source_image,
				target_color,
				color,
				apply_fill_style,
				use_color_pair,
					pair_foreground,
					pair_background,
					use_custom_palette
			)
		_record_fill_palette(global_changed, apply_fill_style)
		return global_changed

	var seeds: Array[Vector2i] = _get_mirrored_pixels(start)
	if not apply_mirror:
		seeds = []
		seeds.push_back(start)
	var changed := false
	var custom_region: Array[Vector2i] = []
	var visited := PackedByteArray()
	visited.resize(width * height)
	for seed in seeds:
		if _fill_pixel_visited(visited, width, seed.x, seed.y):
			continue
		var seed_target: Color = source_image.get_pixel(seed.x, seed.y)
		var stack: Array[Vector2i] = [seed]
		while not stack.is_empty():
			var pixel: Vector2i = stack.pop_back()
			if pixel.x < 0 or pixel.y < 0 or pixel.x >= width or pixel.y >= height:
				continue
			if _fill_pixel_visited(visited, width, pixel.x, pixel.y):
				continue
			if not _source_matches_fill(source_image.get_pixel(pixel.x, pixel.y), seed_target, use_color_pair, pair_foreground, pair_background, use_custom_palette):
				continue

			var left: int = pixel.x
			while (
				left >= 0
				and not _fill_pixel_visited(visited, width, left, pixel.y)
				and _source_matches_fill(source_image.get_pixel(left, pixel.y), seed_target, use_color_pair, pair_foreground, pair_background, use_custom_palette)
			):
				left -= 1
			left += 1

			var right: int = pixel.x
			while (
				right < width
				and not _fill_pixel_visited(visited, width, right, pixel.y)
				and _source_matches_fill(source_image.get_pixel(right, pixel.y), seed_target, use_color_pair, pair_foreground, pair_background, use_custom_palette)
			):
				right += 1
			right -= 1

			var above_open: bool = false
			var below_open: bool = false
			if wrap_edges:
				if left == 0: stack.push_back(Vector2i(width - 1, pixel.y))
				if right == width - 1: stack.push_back(Vector2i(0, pixel.y))
			for x in range(left, right + 1):
				_mark_fill_pixel_visited(visited, width, x, pixel.y)
				if wrap_edges:
					if pixel.y == 0: stack.push_back(Vector2i(x, height - 1))
					if pixel.y == height - 1: stack.push_back(Vector2i(x, 0))
				if _can_paint_pixel(Vector2i(x, pixel.y)):
					if stage_custom_render:
						custom_region.push_back(Vector2i(x, pixel.y))
					else:
						changed = _paint_bucket_pixel(x, pixel.y, color, apply_fill_style) or changed
				if pixel.y > 0:
					var above_matches: bool = (
						not _fill_pixel_visited(visited, width, x, pixel.y - 1)
						and _source_matches_fill(source_image.get_pixel(x, pixel.y - 1), seed_target, use_color_pair, pair_foreground, pair_background, use_custom_palette)
					)
					if above_matches and not above_open:
						stack.push_back(Vector2i(x, pixel.y - 1))
						above_open = true
					elif not above_matches:
						above_open = false
				if pixel.y < height - 1:
					var below_matches: bool = (
						not _fill_pixel_visited(visited, width, x, pixel.y + 1)
						and _source_matches_fill(source_image.get_pixel(x, pixel.y + 1), seed_target, use_color_pair, pair_foreground, pair_background, use_custom_palette)
					)
					if below_matches and not below_open:
						stack.push_back(Vector2i(x, pixel.y + 1))
						below_open = true
					elif not below_matches:
						below_open = false

	if stage_custom_render:
		changed = _render_bucket_pixels(custom_region, color, apply_fill_style)
	_record_fill_palette(changed, apply_fill_style)
	return changed


func _discover_global_fill_pixels(
	source_image: Image,
	target_color: Color,
	use_color_pair: bool,
	pair_foreground: Color,
	pair_background: Color,
	use_custom_palette: bool
) -> Array[Vector2i]:
	var region: Array[Vector2i] = []
	for y in range(source_image.get_height()):
		for x in range(source_image.get_width()):
			if _source_matches_fill(source_image.get_pixel(x, y), target_color, use_color_pair, pair_foreground, pair_background, use_custom_palette) and _can_paint_pixel(Vector2i(x, y)):
				region.push_back(Vector2i(x, y))
	return region


func _render_bucket_pixels(region: Array[Vector2i], color: Color, apply_fill_style: bool) -> bool:
	var changed := false
	if apply_fill_style and fill_style == FillStyle.CUSTOM:
		_current_custom_fill_colors.clear()
	for pixel in region:
		var pixel_changed := _paint_bucket_pixel(pixel.x, pixel.y, color, apply_fill_style)
		if pixel_changed and apply_fill_style and fill_style == FillStyle.CUSTOM:
			var result_color := _image.get_pixel(pixel.x, pixel.y)
			_current_custom_fill_colors[result_color.to_rgba32()] = result_color
		changed = pixel_changed or changed
	return changed


func _global_fill(
	source_image: Image,
	target_color: Color,
	color: Color,
	apply_fill_style: bool,
	use_color_pair: bool,
	pair_foreground: Color,
	pair_background: Color,
	use_custom_palette: bool = false
) -> bool:
	var changed := false
	for y in range(source_image.get_height()):
		for x in range(source_image.get_width()):
			if _source_matches_fill(source_image.get_pixel(x, y), target_color, use_color_pair, pair_foreground, pair_background, use_custom_palette) and _can_paint_pixel(Vector2i(x, y)):
				changed = _paint_bucket_pixel(x, y, color, apply_fill_style) or changed
	return changed


func _source_matches_fill(
	source_color: Color,
	target_color: Color,
	use_color_pair: bool,
	pair_foreground: Color,
	pair_background: Color,
	use_custom_palette: bool = false
) -> bool:
	if use_custom_palette:
		return _color_matches_previous_custom_fill(source_color)
	if use_color_pair:
		return (
			_colors_match_with_tolerance(source_color, pair_foreground)
			or _colors_match_with_tolerance(source_color, pair_background)
		)
	return _colors_match_with_tolerance(source_color, target_color)


func _record_fill_palette(changed: bool, apply_fill_style: bool) -> void:
	if not changed or not apply_fill_style or fill_style == FillStyle.SOLID:
		return
	_has_previous_fill_palette = true
	_previous_fill_foreground = brush_color
	_previous_fill_background = background_color
	if fill_style == FillStyle.CUSTOM:
		_previous_custom_fill_colors = _current_custom_fill_colors.duplicate()
	else:
		_previous_custom_fill_colors.clear()


func _color_matches_previous_custom_fill(color: Color) -> bool:
	for previous_color in _previous_custom_fill_colors.values():
		if _colors_match_with_tolerance(color, previous_color):
			return true
	return false


func _paint_bucket_pixel(x: int, y: int, solid_color: Color, apply_fill_style: bool) -> bool:
	var color: Color = get_fill_color_at(Vector2i(x, y), solid_color) if apply_fill_style else solid_color
	if color.a <= 0.0:
		return false
	return _paint_pixel(x, y, color, 1.0)


func get_fill_color_at(pixel: Vector2i, solid_color := brush_color) -> Color:
	match fill_style:
		FillStyle.DITHER:
			return brush_color if is_dither_foreground_config(pixel, dither_matrix_size, dither_density, dither_scale) else background_color
		FillStyle.PATTERN:
			return brush_color if is_pattern_foreground_config(
				pixel,
				pattern_kind,
				pattern_angle,
				pattern_thickness,
				pattern_gap,
				pattern_cell_width,
				pattern_cell_height,
				pattern_dot_size
			) else background_color
		FillStyle.CUSTOM:
			return sample_custom_fill_color(
				pixel,
				custom_fill_image,
				custom_fill_color_mode,
				brush_color,
				background_color,
				custom_fill_repeat_x,
				custom_fill_repeat_y,
				custom_fill_scale,
				custom_fill_spacing,
				custom_fill_rotation,
				custom_fill_offset,
				custom_fill_filtering,
				custom_fill_mask_threshold
			)
		_:
			return solid_color


static func sample_custom_fill_color(
	pixel: Vector2i,
	source: Image,
	color_mode: int,
	foreground: Color,
	background: Color,
	repeat_x: bool,
	repeat_y: bool,
	scale: Vector2,
	spacing: Vector2,
	rotation_degrees: float,
	offset: Vector2,
	filtering: int,
	mask_threshold: float
) -> Color:
	if not source or source.is_empty() or source.get_width() <= 0 or source.get_height() <= 0:
		return Color.TRANSPARENT
	var safe_scale := Vector2(maxf(0.125, scale.x), maxf(0.125, scale.y))
	var canvas_position := Vector2(pixel) - offset
	var normalized_rotation := fposmod(rotation_degrees, 360.0)
	var rotated: Vector2
	if is_zero_approx(normalized_rotation):
		rotated = canvas_position
	elif is_equal_approx(normalized_rotation, 90.0):
		rotated = Vector2(canvas_position.y, -canvas_position.x)
	elif is_equal_approx(normalized_rotation, 180.0):
		rotated = -canvas_position
	elif is_equal_approx(normalized_rotation, 270.0):
		rotated = Vector2(-canvas_position.y, canvas_position.x)
	else:
		var radians := deg_to_rad(-normalized_rotation)
		var cosine := cos(radians)
		var sine := sin(radians)
		rotated = Vector2(
			canvas_position.x * cosine - canvas_position.y * sine,
			canvas_position.x * sine + canvas_position.y * cosine
		)
	var local := Vector2(rotated.x / safe_scale.x, rotated.y / safe_scale.y)
	var local_spacing := Vector2(spacing.x / safe_scale.x, spacing.y / safe_scale.y)
	var sample_position := Vector2(
		_resolve_custom_fill_axis(local.x, float(source.get_width()), local_spacing.x, repeat_x),
		_resolve_custom_fill_axis(local.y, float(source.get_height()), local_spacing.y, repeat_y)
	)
	if is_nan(sample_position.x) or is_nan(sample_position.y):
		return Color.TRANSPARENT
	var sampled := _sample_custom_fill_source(source, sample_position, filtering)
	if sampled.a <= 0.0:
		return Color.TRANSPARENT
	match color_mode:
		CustomFillColorMode.ALPHA_MASK:
			return Color(foreground.r, foreground.g, foreground.b, foreground.a * sampled.a)
		CustomFillColorMode.TWO_COLOR_MASK:
			var luminance := sampled.r * 0.2126 + sampled.g * 0.7152 + sampled.b * 0.0722
			var chosen := foreground if luminance >= clampf(mask_threshold, 0.0, 100.0) / 100.0 else background
			return Color(chosen.r, chosen.g, chosen.b, chosen.a * sampled.a)
		_:
			return sampled


static func _resolve_custom_fill_axis(coordinate: float, source_size: float, spacing: float, repeat: bool) -> float:
	if not repeat:
		return coordinate if coordinate >= 0.0 and coordinate < source_size else NAN
	var period := source_size + maxf(0.0, spacing)
	if period <= 0.0:
		return NAN
	var wrapped := fposmod(coordinate, period)
	return wrapped if wrapped < source_size else NAN


static func _sample_custom_fill_source(source: Image, position: Vector2, filtering: int) -> Color:
	if filtering == CustomFillFiltering.NEAREST:
		return source.get_pixel(
			clampi(floori(position.x), 0, source.get_width() - 1),
			clampi(floori(position.y), 0, source.get_height() - 1)
		)
	var left := floori(position.x)
	var top := floori(position.y)
	var right := mini(left + 1, source.get_width() - 1)
	var bottom := mini(top + 1, source.get_height() - 1)
	left = clampi(left, 0, source.get_width() - 1)
	top = clampi(top, 0, source.get_height() - 1)
	var weight_x := position.x - floorf(position.x)
	var weight_y := position.y - floorf(position.y)
	var top_color := _lerp_custom_fill_premultiplied(
		_premultiply_custom_fill_color(source.get_pixel(left, top)),
		_premultiply_custom_fill_color(source.get_pixel(right, top)),
		weight_x
	)
	var bottom_color := _lerp_custom_fill_premultiplied(
		_premultiply_custom_fill_color(source.get_pixel(left, bottom)),
		_premultiply_custom_fill_color(source.get_pixel(right, bottom)),
		weight_x
	)
	var premultiplied := _lerp_custom_fill_premultiplied(top_color, bottom_color, weight_y)
	if premultiplied.a <= 0.0:
		return Color.TRANSPARENT
	return Color(
		premultiplied.r / premultiplied.a,
		premultiplied.g / premultiplied.a,
		premultiplied.b / premultiplied.a,
		premultiplied.a
	)


static func _premultiply_custom_fill_color(color: Color) -> Color:
	return Color(color.r * color.a, color.g * color.a, color.b * color.a, color.a)


static func _lerp_custom_fill_premultiplied(from: Color, to: Color, weight: float) -> Color:
	return Color(
		lerpf(from.r, to.r, weight),
		lerpf(from.g, to.g, weight),
		lerpf(from.b, to.b, weight),
		lerpf(from.a, to.a, weight)
	)


static func is_dither_foreground_config(pixel: Vector2i, matrix_size: int, density: float, scale: int) -> bool:
	var valid_size := 2
	if matrix_size >= 8:
		valid_size = 8
	elif matrix_size >= 4:
		valid_size = 4
	var valid_scale := maxi(1, scale)
	var matrix_pixel := Vector2i(pixel.x / valid_scale, pixel.y / valid_scale)
	var threshold_count := clampi(roundi(clampf(density, 0.0, 100.0) * float(valid_size * valid_size) / 100.0), 0, valid_size * valid_size)
	return _bayer_value(matrix_pixel, valid_size) < threshold_count


static func _bayer_value(pixel: Vector2i, matrix_size: int) -> int:
	const BAYER_2X2 := [[0, 2], [3, 1]]
	const BAYER_4X4 := [
		[0, 8, 2, 10],
		[12, 4, 14, 6],
		[3, 11, 1, 9],
		[15, 7, 13, 5],
	]
	const BAYER_8X8 := [
		[0, 32, 8, 40, 2, 34, 10, 42],
		[48, 16, 56, 24, 50, 18, 58, 26],
		[12, 44, 4, 36, 14, 46, 6, 38],
		[60, 28, 52, 20, 62, 30, 54, 22],
		[3, 35, 11, 43, 1, 33, 9, 41],
		[51, 19, 59, 27, 49, 17, 57, 25],
		[15, 47, 7, 39, 13, 45, 5, 37],
		[63, 31, 55, 23, 61, 29, 53, 21],
	]
	if matrix_size == 8:
		return BAYER_8X8[posmod(pixel.y, 8)][posmod(pixel.x, 8)]
	if matrix_size == 4:
		return BAYER_4X4[posmod(pixel.y, 4)][posmod(pixel.x, 4)]
	return BAYER_2X2[posmod(pixel.y, 2)][posmod(pixel.x, 2)]


static func is_dither_foreground(pixel: Vector2i, preset: int) -> bool:
	var matrix_size := 2 if preset <= DitherPreset.BAYER_2X2_75 else 4
	var density: float = [25.0, 50.0, 75.0][preset % 3]
	return is_dither_foreground_config(pixel, matrix_size, density, 1)


static func is_pattern_foreground_config(
	pixel: Vector2i,
	kind: int,
	angle_degrees: float,
	thickness: int,
	gap: int,
	cell_width: int,
	cell_height: int,
	dot_size: int
) -> bool:
	var rotated := _rotate_pattern_pixel(pixel, angle_degrees)
	match kind:
		PatternKind.STRIPES:
			var period := maxi(1, thickness) + maxi(0, gap)
			return fposmod(rotated.y, float(period)) < float(maxi(1, thickness))
		PatternKind.DOTS:
			var width := maxi(1, cell_width)
			var height := maxi(1, cell_height)
			var size := clampi(dot_size, 1, mini(width, height))
			return fposmod(rotated.x, float(width)) < float(size) and fposmod(rotated.y, float(height)) < float(size)
		_:
			var width := maxi(1, cell_width)
			var height := maxi(1, cell_height)
			return posmod(floori(rotated.x / float(width)) + floori(rotated.y / float(height)), 2) == 0


static func _rotate_pattern_pixel(pixel: Vector2i, angle_degrees: float) -> Vector2:
	var normalized_angle := fposmod(angle_degrees, 360.0)
	# Preserve exact pixel masks for the common orientations and avoid floating
	# point boundary ambiguity at cardinal and 45-degree angles.
	if is_equal_approx(normalized_angle, 0.0):
		return Vector2(pixel.x, pixel.y)
	if is_equal_approx(normalized_angle, 45.0):
		return Vector2(pixel.x - pixel.y, pixel.x + pixel.y)
	if is_equal_approx(normalized_angle, 90.0):
		return Vector2(-pixel.y, pixel.x)
	if is_equal_approx(normalized_angle, 135.0):
		return Vector2(-pixel.x - pixel.y, pixel.x - pixel.y)
	var radians := deg_to_rad(normalized_angle)
	var cosine := cos(radians)
	var sine := sin(radians)
	return Vector2(float(pixel.x) * cosine - float(pixel.y) * sine, float(pixel.x) * sine + float(pixel.y) * cosine)


static func is_pattern_foreground(pixel: Vector2i, preset: int) -> bool:
	match preset:
		PatternPreset.CHECKER_2X2:
			return (pixel.x + pixel.y) % 2 == 0
		PatternPreset.HORIZONTAL_STRIPES:
			return pixel.y % 2 == 0
		PatternPreset.VERTICAL_STRIPES:
			return pixel.x % 2 == 0
		PatternPreset.DIAGONAL_STRIPES:
			# Stable four-pixel mask: one foreground pixel where (x + y) mod 4 is zero.
			return (pixel.x + pixel.y) % 4 == 0
		PatternPreset.DOTS_4X4:
			# Stable four-pixel mask: the top-left pixel is the dot in every 4x4 cell.
			return pixel.x % 4 == 0 and pixel.y % 4 == 0
	return false


func _draw_line(from_pixel: Vector2i, to_pixel: Vector2i) -> void:
	_draw_line_internal(from_pixel, to_pixel, true)


func _draw_line_unmirrored(from_pixel: Vector2i, to_pixel: Vector2i) -> void:
	_draw_line_internal(from_pixel, to_pixel, false)


func _draw_line_internal(from_pixel: Vector2i, to_pixel: Vector2i, apply_mirror: bool) -> void:
	var distance := from_pixel.distance_to(to_pixel)
	var steps := max(1, int(ceil(distance / max(1.0, float(brush_size) * 0.16))))
	for index in range(steps + 1):
		var weight := float(index) / float(steps)
		var pixel := Vector2(from_pixel).lerp(Vector2(to_pixel), weight)
		var stamp_pixel := Vector2i(roundi(pixel.x), roundi(pixel.y))
		if apply_mirror:
			_stamp(stamp_pixel)
		else:
			_stamp_unmirrored(stamp_pixel)


func _draw_uv_triangle_line(from_pixel: Vector2i, to_pixel: Vector2i, triangle_uvs: PackedVector2Array) -> void:
	var distance := from_pixel.distance_to(to_pixel)
	var steps := max(1, int(ceil(distance / max(1.0, float(brush_size) * 0.16))))
	for index in range(steps + 1):
		var weight := float(index) / float(steps)
		var pixel := Vector2(from_pixel).lerp(Vector2(to_pixel), weight)
		_stamp_uv_triangle(Vector2i(roundi(pixel.x), roundi(pixel.y)), triangle_uvs)


func _draw_uv_3d_line(from_pixel: Vector2i, to_pixel: Vector2i, triangle_uvs: PackedVector2Array, previous_triangle_uvs := PackedVector2Array()) -> void:
	var distance := from_pixel.distance_to(to_pixel)
	var steps := max(1, int(ceil(distance / max(1.0, float(brush_size) * 0.16))))
	# Treat extreme jumps as disconnected samples rather than freezing the editor.
	var stamp_budget := maxi(16, mini(16384, int(4194304.0 / maxf(1.0, float(brush_size) * brush_size))))
	if _uv_stroke_repeat and steps > stamp_budget:
		_stamp_uv_3d(to_pixel, triangle_uvs)
		return
	for index in range(steps + 1):
		var weight := float(index) / float(steps)
		var pixel := Vector2(from_pixel).lerp(Vector2(to_pixel), weight)
		_stamp_uv_3d(Vector2i(roundi(pixel.x), roundi(pixel.y)), triangle_uvs, previous_triangle_uvs)


func _draw_rectangle_outline(from_pixel: Vector2i, to_pixel: Vector2i) -> void:
	var rect: Rect2i = _get_pixel_rect(from_pixel, to_pixel)
	var left: int = rect.position.x
	var top: int = rect.position.y
	var right: int = rect.position.x + rect.size.x - 1
	var bottom: int = rect.position.y + rect.size.y - 1
	_draw_line(Vector2i(left, top), Vector2i(right, top))
	_draw_line(Vector2i(right, top), Vector2i(right, bottom))
	_draw_line(Vector2i(right, bottom), Vector2i(left, bottom))
	_draw_line(Vector2i(left, bottom), Vector2i(left, top))


func _draw_filled_rectangle(from_pixel: Vector2i, to_pixel: Vector2i, fill_color: Color) -> void:
	var rect: Rect2i = _get_pixel_rect(from_pixel, to_pixel)
	for y in range(rect.position.y, rect.position.y + rect.size.y):
		for x in range(rect.position.x, rect.position.x + rect.size.x):
			_paint_mirrored_pixel(x, y, fill_color, 1.0)


func _draw_ellipse_outline(from_pixel: Vector2i, to_pixel: Vector2i) -> void:
	var rect: Rect2i = _get_pixel_rect(from_pixel, to_pixel)
	if rect.size.x <= 1 or rect.size.y <= 1:
		_draw_line(from_pixel, to_pixel)
		return

	var center := Vector2(rect.position) + (Vector2(rect.size) - Vector2.ONE) * 0.5
	var radius := (Vector2(rect.size) - Vector2.ONE) * 0.5
	var steps: int = max(16, int(ceil(TAU * maxf(radius.x, radius.y) * 1.5)))
	for index in range(steps):
		var angle := TAU * float(index) / float(steps)
		var pixel := center + Vector2(cos(angle) * radius.x, sin(angle) * radius.y)
		_stamp(Vector2i(roundi(pixel.x), roundi(pixel.y)))


func _draw_filled_ellipse(from_pixel: Vector2i, to_pixel: Vector2i, fill_color: Color) -> void:
	var rect: Rect2i = _get_pixel_rect(from_pixel, to_pixel)
	var center := Vector2(rect.position) + (Vector2(rect.size) - Vector2.ONE) * 0.5
	var radius := Vector2(rect.size) * 0.5
	for y in range(rect.position.y, rect.position.y + rect.size.y):
		for x in range(rect.position.x, rect.position.x + rect.size.x):
			var normalized := Vector2(
				(float(x) - center.x) / radius.x,
				(float(y) - center.y) / radius.y
			)
			if normalized.length_squared() <= 1.0:
				_paint_mirrored_pixel(x, y, fill_color, 1.0)


func _draw_shape_preview() -> void:
	if not _is_shape_previewing:
		return
	var endpoints := _get_active_shape_endpoints()
	var from_pixel: Vector2i = endpoints[0]
	var to_pixel: Vector2i = endpoints[1]
	for mirrored_endpoints in _get_mirrored_shape_preview_endpoints(from_pixel, to_pixel):
		_draw_single_shape_preview(mirrored_endpoints[0], mirrored_endpoints[1])


func _draw_single_shape_preview(from_pixel: Vector2i, to_pixel: Vector2i) -> void:
	if active_tool == ToolMode.LINE:
		_draw_line_preview(from_pixel, to_pixel)
	elif active_tool == ToolMode.RECTANGLE:
		if shape_fill_mode != ShapeFillMode.NONE:
			_draw_filled_rectangle_preview(from_pixel, to_pixel, _get_shape_fill_color())
		_draw_rectangle_outline_preview(from_pixel, to_pixel)
	elif active_tool == ToolMode.ELLIPSE:
		if shape_fill_mode != ShapeFillMode.NONE:
			_draw_filled_ellipse_preview(from_pixel, to_pixel, _get_shape_fill_color())
		_draw_ellipse_outline_preview(from_pixel, to_pixel)


func _get_mirrored_shape_preview_endpoints(from_pixel: Vector2i, to_pixel: Vector2i) -> Array[Array]:
	var result: Array[Array] = []
	_append_shape_preview_endpoints(result, from_pixel, to_pixel)
	var mirror_x := mirror_mode == MirrorMode.VERTICAL or mirror_mode == MirrorMode.BOTH
	var mirror_y := mirror_mode == MirrorMode.HORIZONTAL or mirror_mode == MirrorMode.BOTH
	if mirror_x:
		_append_shape_preview_endpoints(
			result,
			_mirror_shape_preview_pixel(from_pixel, true, false),
			_mirror_shape_preview_pixel(to_pixel, true, false)
		)
	if mirror_y:
		_append_shape_preview_endpoints(
			result,
			_mirror_shape_preview_pixel(from_pixel, false, true),
			_mirror_shape_preview_pixel(to_pixel, false, true)
		)
	if mirror_x and mirror_y:
		_append_shape_preview_endpoints(
			result,
			_mirror_shape_preview_pixel(from_pixel, true, true),
			_mirror_shape_preview_pixel(to_pixel, true, true)
		)
	return result


func _append_shape_preview_endpoints(result: Array[Array], from_pixel: Vector2i, to_pixel: Vector2i) -> void:
	for existing in result:
		if _shape_preview_endpoints_match(existing[0], existing[1], from_pixel, to_pixel):
			return
	result.push_back([from_pixel, to_pixel])


func _shape_preview_endpoints_match(
	left_from: Vector2i,
	left_to: Vector2i,
	right_from: Vector2i,
	right_to: Vector2i
) -> bool:
	if active_tool == ToolMode.RECTANGLE or active_tool == ToolMode.ELLIPSE:
		return _get_pixel_rect(left_from, left_to) == _get_pixel_rect(right_from, right_to)
	return (
		(left_from == right_from and left_to == right_to)
		or (left_from == right_to and left_to == right_from)
	)


func _mirror_shape_preview_pixel(pixel: Vector2i, mirror_x: bool, mirror_y: bool) -> Vector2i:
	var result := pixel
	if mirror_x:
		result.x = _document_rect.position.x * 2 + _document_rect.size.x - 1 - result.x
	if mirror_y:
		result.y = _document_rect.position.y * 2 + _document_rect.size.y - 1 - result.y
	return result


func _draw_line_preview(from_pixel: Vector2i, to_pixel: Vector2i) -> void:
	var display_scale: float = _get_display_scale()
	if display_scale <= 0.0:
		return

	var distance: float = from_pixel.distance_to(to_pixel)
	var steps: int = max(1, int(ceil(distance / max(1.0, float(brush_size) * 0.16))))
	for index in range(steps + 1):
		var weight: float = float(index) / float(steps)
		var pixel: Vector2 = Vector2(from_pixel).lerp(Vector2(to_pixel), weight)
		var stamp_pixel: Vector2i = Vector2i(roundi(pixel.x), roundi(pixel.y))
		_draw_brush_preview_stamp(stamp_pixel, brush_color, false)


func _draw_brush_preview_stamp(stamp_pixel: Vector2i, preview_color: Color, draw_border: bool) -> void:
	var display_scale: float = _get_display_scale()
	if display_scale <= 0.0:
		return

	if pixel_perfect:
		var brush_rect := _image_pixels_to_local_rect(_get_brush_rect(stamp_pixel))
		if brush_head == BrushHead.CIRCLE:
			var center := brush_rect.position + brush_rect.size * 0.5
			var radius := maxf(1.0, minf(brush_rect.size.x, brush_rect.size.y) * 0.5)
			draw_circle(center, radius, preview_color)
			if draw_border:
				draw_arc(center, radius, 0.0, TAU, 32, Color.WHITE, 1.5, true)
		else:
			draw_rect(brush_rect, preview_color, true)
			if draw_border:
				draw_rect(brush_rect, Color.WHITE, false, 1.5)
		return

	var local_position: Vector2 = _image_pixel_center_to_local(stamp_pixel)
	var radius: float = maxf(1.0, float(brush_size) * display_scale * 0.5)
	if brush_head == BrushHead.CIRCLE:
		draw_circle(local_position, radius, preview_color)
		if draw_border:
			draw_arc(local_position, radius, 0.0, TAU, 48, Color.WHITE, 1.5, true)
	else:
		var local_rect := Rect2(local_position - Vector2(radius, radius), Vector2(radius * 2.0, radius * 2.0))
		draw_rect(local_rect, preview_color, true)
		if draw_border:
			draw_rect(local_rect, Color.WHITE, false, 1.5)


func _draw_rectangle_outline_preview(from_pixel: Vector2i, to_pixel: Vector2i) -> void:
	var rect: Rect2i = _get_pixel_rect(from_pixel, to_pixel)
	var left: int = rect.position.x
	var top: int = rect.position.y
	var right: int = rect.position.x + rect.size.x - 1
	var bottom: int = rect.position.y + rect.size.y - 1
	_draw_line_preview(Vector2i(left, top), Vector2i(right, top))
	_draw_line_preview(Vector2i(right, top), Vector2i(right, bottom))
	_draw_line_preview(Vector2i(right, bottom), Vector2i(left, bottom))
	_draw_line_preview(Vector2i(left, bottom), Vector2i(left, top))


func _draw_filled_rectangle_preview(from_pixel: Vector2i, to_pixel: Vector2i, fill_color: Color) -> void:
	var rect: Rect2i = _get_pixel_rect(from_pixel, to_pixel)
	draw_rect(_image_pixels_to_local_rect(rect), fill_color, true)


func _draw_ellipse_outline_preview(from_pixel: Vector2i, to_pixel: Vector2i) -> void:
	var rect: Rect2i = _get_pixel_rect(from_pixel, to_pixel)
	if rect.size.x <= 1 or rect.size.y <= 1:
		_draw_line_preview(from_pixel, to_pixel)
		return

	var center := Vector2(rect.position) + (Vector2(rect.size) - Vector2.ONE) * 0.5
	var radius := (Vector2(rect.size) - Vector2.ONE) * 0.5
	var steps: int = max(16, int(ceil(TAU * maxf(radius.x, radius.y) * 1.5)))
	for index in range(steps):
		var angle := TAU * float(index) / float(steps)
		var pixel := center + Vector2(cos(angle) * radius.x, sin(angle) * radius.y)
		var stamp_pixel := Vector2i(roundi(pixel.x), roundi(pixel.y))
		_draw_brush_preview_stamp(stamp_pixel, brush_color, false)


func _draw_filled_ellipse_preview(from_pixel: Vector2i, to_pixel: Vector2i, fill_color: Color) -> void:
	var rect: Rect2i = _get_pixel_rect(from_pixel, to_pixel)
	var local_rect := _image_pixels_to_local_rect(rect)
	var center := local_rect.position + local_rect.size * 0.5
	var radius := local_rect.size * 0.5
	var points := PackedVector2Array()
	var steps: int = max(24, int(ceil(TAU * maxf(radius.x, radius.y) / 8.0)))
	for index in range(steps):
		var angle := TAU * float(index) / float(steps)
		points.push_back(center + Vector2(cos(angle) * radius.x, sin(angle) * radius.y))
	draw_colored_polygon(points, fill_color)


func _draw_selection() -> void:
	if _is_selecting:
		_draw_selection_rect(_get_pixel_rect(_selection_start_pixel, _selection_end_pixel), true)
	elif _is_lasso_selecting:
		_draw_lasso_path(_lasso_points, true)
	elif _has_selection:
		var clip_to_canvas := not _has_floating_selection
		if _selection_mask:
			_draw_lasso_mask_selection(_selection_rect, _selection_mask)
			if _is_selection_tool():
				_draw_selection_bounds_controls(_selection_rect, false, true, clip_to_canvas)
		else:
			_draw_selection_rect(_selection_rect, false, true, clip_to_canvas)


func _draw_crop_preview() -> void:
	if not _has_crop_preview:
		return
	var clipped_rect := _clip_pixel_rect(_crop_preview_rect)
	if clipped_rect.size.x <= 0 or clipped_rect.size.y <= 0:
		return
	var local_rect := _image_pixels_to_local_rect(clipped_rect)
	var work_rect := _image_pixels_to_local_rect(_document_rect)
	var shade := Color(0.0, 0.0, 0.0, 0.48)
	if local_rect.position.y > work_rect.position.y:
		draw_rect(Rect2(work_rect.position, Vector2(work_rect.size.x, local_rect.position.y - work_rect.position.y)), shade, true)
	if local_rect.end.y < work_rect.end.y:
		draw_rect(Rect2(Vector2(work_rect.position.x, local_rect.end.y), Vector2(work_rect.size.x, work_rect.end.y - local_rect.end.y)), shade, true)
	if local_rect.position.x > work_rect.position.x:
		draw_rect(Rect2(Vector2(work_rect.position.x, local_rect.position.y), Vector2(local_rect.position.x - work_rect.position.x, local_rect.size.y)), shade, true)
	if local_rect.end.x < work_rect.end.x:
		draw_rect(Rect2(Vector2(local_rect.end.x, local_rect.position.y), Vector2(work_rect.end.x - local_rect.end.x, local_rect.size.y)), shade, true)
	_draw_dashed_rect(local_rect, Color(1.0, 0.85, 0.2, 1.0), 2.0, 8.0)


func _draw_floating_selection() -> void:
	if not _has_floating_selection or _is_transforming_selection or not _floating_texture:
		return
	_draw_texture_in_pixel_rect(_floating_texture, _floating_rect, _floating_angle, false)


func _draw_selection_transform_preview() -> void:
	if not _is_transforming_selection or not _selection_preview_texture:
		return

	var clip_to_canvas := not _selection_transform_started_floating
	_draw_texture_in_pixel_rect(_selection_preview_texture, _selection_preview_rect, _selection_preview_angle, clip_to_canvas)
	if _selection_mask:
		_draw_lasso_mask_selection(_selection_preview_rect, _selection_mask)
		_draw_selection_bounds_controls(_selection_preview_rect, true, true, clip_to_canvas)
	else:
		_draw_selection_rect(_selection_preview_rect, true, true, clip_to_canvas)


func _draw_texture_in_pixel_rect(texture: Texture2D, pixel_rect: Rect2i, angle: float, clip_to_canvas := true) -> void:
	var local_rect := _image_pixels_to_local_rect(pixel_rect)
	if is_zero_approx(angle) and clip_to_canvas:
		var clipped_pixel_rect := _clip_pixel_rect(pixel_rect)
		if clipped_pixel_rect.size.x <= 0 or clipped_pixel_rect.size.y <= 0:
			return
		var clipped_local_rect := _image_pixels_to_local_rect(clipped_pixel_rect)
		var texture_size := Vector2(texture.get_width(), texture.get_height())
		var source_rect := Rect2(
			Vector2(clipped_pixel_rect.position - pixel_rect.position) / Vector2(pixel_rect.size) * texture_size,
			Vector2(clipped_pixel_rect.size) / Vector2(pixel_rect.size) * texture_size
		)
		draw_texture_rect_region(texture, clipped_local_rect, source_rect)
		return

	var center := local_rect.position + local_rect.size * 0.5
	draw_set_transform(center, angle, Vector2.ONE)
	draw_texture_rect(texture, Rect2(-local_rect.size * 0.5, local_rect.size), false)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_selection_rect(pixel_rect: Rect2i, preview: bool, controls := false, clip_to_canvas := true) -> void:
	var display_pixel_rect := _clip_pixel_rect(pixel_rect) if clip_to_canvas else pixel_rect
	if display_pixel_rect.size.x <= 0 or display_pixel_rect.size.y <= 0:
		return
	var local_rect := _image_pixels_to_local_rect(display_pixel_rect)
	var fill_color := Color(0.2, 0.55, 1.0, 0.16 if preview else 0.07)
	var border_color := Color(0.95, 0.98, 1.0, 0.95)
	draw_rect(local_rect, fill_color, true)
	_draw_dashed_rect(local_rect, border_color, 2.0, 8.0)
	if controls:
		_draw_selection_controls(local_rect)


func _draw_selection_bounds_controls(pixel_rect: Rect2i, preview: bool, controls := false, clip_to_canvas := true) -> void:
	var display_pixel_rect := _clip_pixel_rect(pixel_rect) if clip_to_canvas else pixel_rect
	if display_pixel_rect.size.x <= 0 or display_pixel_rect.size.y <= 0:
		return
	var local_rect := _image_pixels_to_local_rect(display_pixel_rect)
	var border_color := Color(0.95, 0.98, 1.0, 0.95 if not preview else 0.8)
	_draw_dashed_rect(local_rect, border_color, 2.0, 8.0)
	if controls:
		_draw_selection_controls(local_rect)


func _draw_selection_controls(local_rect: Rect2) -> void:
	var handle_color := Color(0.95, 0.98, 1.0)
	var handle_border := Color(0.05, 0.12, 0.2)
	for handle_rect in _get_scale_handle_rects(local_rect):
		draw_rect(handle_rect, handle_color, true)
		draw_rect(handle_rect, handle_border, false, 1.0)

	var rotate_center := _get_rotate_handle_center(local_rect)
	draw_line(Vector2(local_rect.position.x + local_rect.size.x * 0.5, local_rect.position.y), rotate_center, handle_color, 1.0)
	draw_circle(rotate_center, SELECTION_HANDLE_SIZE * 0.55, handle_color)
	draw_arc(rotate_center, SELECTION_HANDLE_SIZE * 0.55, 0.0, TAU, 20, handle_border, 1.0)


func _draw_dashed_rect(rect: Rect2, color: Color, width: float, dash_length: float) -> void:
	_draw_dashed_line(rect.position, Vector2(rect.end.x, rect.position.y), color, width, dash_length)
	_draw_dashed_line(Vector2(rect.end.x, rect.position.y), rect.end, color, width, dash_length)
	_draw_dashed_line(rect.end, Vector2(rect.position.x, rect.end.y), color, width, dash_length)
	_draw_dashed_line(Vector2(rect.position.x, rect.end.y), rect.position, color, width, dash_length)


func _draw_dashed_line(from_point: Vector2, to_point: Vector2, color: Color, width: float, dash_length: float) -> void:
	var distance := from_point.distance_to(to_point)
	if distance <= 0.0:
		draw_circle(from_point, width, color)
		return

	var direction := (to_point - from_point) / distance
	var cursor := 0.0
	while cursor < distance:
		var segment_end := minf(cursor + dash_length, distance)
		draw_line(from_point + direction * cursor, from_point + direction * segment_end, color, width)
		cursor += dash_length * 2.0


func _draw_lasso_path(points: Array[Vector2i], preview: bool) -> void:
	if points.is_empty():
		return
	var local_points := PackedVector2Array()
	for point in points:
		local_points.push_back(_image_pixel_center_to_local(point))
	var path_color := Color(0.2, 0.55, 1.0, 0.35 if preview else 0.2)
	var border_color := Color(0.95, 0.98, 1.0, 0.95)
	for index in range(local_points.size() - 1):
		draw_line(local_points[index], local_points[index + 1], path_color, 5.0)
		_draw_dashed_line(local_points[index], local_points[index + 1], border_color, 2.0, 8.0)
	if not preview and local_points.size() > 2:
		draw_line(local_points[local_points.size() - 1], local_points[0], path_color, 5.0)
		_draw_dashed_line(local_points[local_points.size() - 1], local_points[0], border_color, 2.0, 8.0)


func _draw_lasso_mask_selection(pixel_rect: Rect2i, mask: Image, controls := false) -> void:
	var clipped_rect := _clip_pixel_rect(pixel_rect)
	if clipped_rect.size.x <= 0 or clipped_rect.size.y <= 0:
		return
	var fill_color := Color(0.2, 0.55, 1.0, 0.07)
	var border_color := Color(0.95, 0.98, 1.0, 0.95)
	for y in range(clipped_rect.position.y, clipped_rect.position.y + clipped_rect.size.y):
		for x in range(clipped_rect.position.x, clipped_rect.position.x + clipped_rect.size.x):
			var mask_position := Vector2i(x, y) - pixel_rect.position
			if not _mask_has_pixel(mask, mask_position):
				continue
			var pixel_local_rect := _image_pixels_to_local_rect(Rect2i(Vector2i(x, y), Vector2i.ONE))
			draw_rect(pixel_local_rect, fill_color, true)
			_draw_mask_edge_if_needed(mask, pixel_rect, Vector2i(x, y), Vector2i.LEFT, border_color)
			_draw_mask_edge_if_needed(mask, pixel_rect, Vector2i(x, y), Vector2i.RIGHT, border_color)
			_draw_mask_edge_if_needed(mask, pixel_rect, Vector2i(x, y), Vector2i.UP, border_color)
			_draw_mask_edge_if_needed(mask, pixel_rect, Vector2i(x, y), Vector2i.DOWN, border_color)
	if controls:
		_draw_selection_controls(_image_pixels_to_local_rect(clipped_rect))


func _draw_mask_edge_if_needed(mask: Image, pixel_rect: Rect2i, pixel: Vector2i, direction: Vector2i, color: Color) -> void:
	var neighbor := pixel + direction
	if _mask_has_pixel(mask, neighbor - pixel_rect.position):
		return
	var local_rect := _image_pixels_to_local_rect(Rect2i(pixel, Vector2i.ONE))
	if direction == Vector2i.LEFT:
		draw_line(local_rect.position, Vector2(local_rect.position.x, local_rect.end.y), color, 1.5)
	elif direction == Vector2i.RIGHT:
		draw_line(Vector2(local_rect.end.x, local_rect.position.y), local_rect.end, color, 1.5)
	elif direction == Vector2i.UP:
		draw_line(local_rect.position, Vector2(local_rect.end.x, local_rect.position.y), color, 1.5)
	elif direction == Vector2i.DOWN:
		draw_line(Vector2(local_rect.position.x, local_rect.end.y), local_rect.end, color, 1.5)


# Brush stamping, UV painting, coverage, and low-level pixel writes.
func _stamp(center: Vector2i) -> void:
	_begin_mirror_raster_scope()
	_stamp_pixels(center, true)
	_end_mirror_raster_scope()


func _stamp_unmirrored(center: Vector2i) -> void:
	_stamp_pixels(center, false)


func _stamp_pixels(center: Vector2i, apply_mirror: bool) -> void:
	if material_coverage_mode and material_texture_repeat:
		_stamp_wrapped_uv(center, PackedVector2Array(), apply_mirror)
		return
	if not pixel_perfect:
		_stamp_antialiased(center, apply_mirror)
		return

	var brush_rect := _get_brush_rect(center)
	for y in range(brush_rect.position.y, brush_rect.position.y + brush_rect.size.y):
		if y < 0 or y >= _image.get_height():
			continue
		for x in range(brush_rect.position.x, brush_rect.position.x + brush_rect.size.x):
			if x < 0 or x >= _image.get_width():
				continue
			if brush_head == BrushHead.CIRCLE and not _brush_circle_contains_pixel(center, Vector2i(x, y)):
				continue
			if apply_mirror:
				_paint_mirrored_pixel(x, y, brush_color, 1.0, _is_eraser_tool())
			elif _can_paint_pixel(Vector2i(x, y)):
				_paint_pixel(x, y, brush_color, 1.0, _is_eraser_tool())


func _stamp_antialiased(center: Vector2i, apply_mirror := true) -> void:
	var radius := maxf(0.5, float(brush_size) * 0.5)
	var pixel_radius := int(ceil(radius + 1.0))
	for y in range(center.y - pixel_radius, center.y + pixel_radius + 1):
		if y < 0 or y >= _image.get_height():
			continue
		for x in range(center.x - pixel_radius, center.x + pixel_radius + 1):
			if x < 0 or x >= _image.get_width():
				continue
			var coverage := _get_brush_pixel_coverage(center, Vector2i(x, y), radius)
			if coverage > 0.0:
				if apply_mirror:
					_paint_mirrored_pixel(x, y, brush_color, coverage, _is_eraser_tool())
				elif _can_paint_pixel(Vector2i(x, y)):
					_paint_pixel(x, y, brush_color, coverage, _is_eraser_tool())


func _stamp_uv_triangle(center: Vector2i, triangle_uvs: PackedVector2Array) -> void:
	if triangle_uvs.size() < 3:
		_stamp_unmirrored(center)
		return

	var triangle := _uv_triangle_to_image_points(triangle_uvs)
	var radius := maxf(0.5, float(brush_size) * 0.5)
	var pixel_radius := int(ceil(radius + (1.0 if not pixel_perfect else 0.0)))
	var brush_rect := Rect2i(
		Vector2i(center.x - pixel_radius, center.y - pixel_radius),
		Vector2i(pixel_radius * 2 + 1, pixel_radius * 2 + 1)
	)

	for y in range(brush_rect.position.y, brush_rect.position.y + brush_rect.size.y):
		if y < 0 or y >= _image.get_height():
			continue
		for x in range(brush_rect.position.x, brush_rect.position.x + brush_rect.size.x):
			if x < 0 or x >= _image.get_width():
				continue
			if not _pixel_touches_triangle_2d(Vector2i(x, y), triangle[0], triangle[1], triangle[2]):
				continue
			var coverage := _get_brush_pixel_coverage(center, Vector2i(x, y), radius)
			if coverage <= 0.0:
				continue
			if _can_paint_pixel(Vector2i(x, y)):
				_paint_pixel(x, y, brush_color, coverage, _is_eraser_tool())


func _stamp_uv_3d(center: Vector2i, triangle_uvs: PackedVector2Array, previous_triangle_uvs := PackedVector2Array()) -> void:
	if _uv_stroke_repeat:
		_stamp_wrapped_uv(center, triangle_uvs if not brush_touch_pixels else PackedVector2Array(), false, previous_triangle_uvs)
	elif brush_touch_pixels:
		_stamp_unmirrored(center)
	else:
		_stamp_uv_triangle(center, triangle_uvs)


func _stamp_wrapped_uv(center: Vector2i, triangle_uvs: PackedVector2Array, apply_mirror := false, previous_triangle_uvs := PackedVector2Array()) -> void:
	if brush_size <= 256:
		_stamp_cached_wrapped_uv(center, triangle_uvs, apply_mirror, previous_triangle_uvs)
		return
	var radius := maxf(0.5, float(brush_size) * 0.5)
	var extent := ceili(radius + (0.0 if pixel_perfect else 1.0))
	var triangle := PackedVector2Array()
	for uv in triangle_uvs: triangle.append(Vector2(_document_rect.position) + uv * Vector2(_document_rect.size))
	var previous_triangle := PackedVector2Array()
	for uv in previous_triangle_uvs: previous_triangle.append(Vector2(_document_rect.position) + uv * Vector2(_document_rect.size))
	# A footprint may cover the same texel in several tiles. Use its strongest
	# contribution once, including when stroke overlap is enabled.
	var coverage_by_pixel := {}
	for y in range(center.y - extent, center.y + extent + 1):
		for x in range(center.x - extent, center.x + extent + 1):
			var sample := Vector2i(x, y)
			if triangle.size() == 3 and not _pixel_touches_triangle_2d(sample, triangle[0], triangle[1], triangle[2]):
				if previous_triangle.size() != 3 or not _pixel_touches_triangle_2d(sample, previous_triangle[0], previous_triangle[1], previous_triangle[2]): continue
			var coverage := _get_brush_pixel_coverage(center, sample, radius)
			if coverage <= 0: continue
			var pixel := _document_rect.position + Vector2i(posmod(x - _document_rect.position.x, _document_rect.size.x), posmod(y - _document_rect.position.y, _document_rect.size.y))
			coverage_by_pixel[pixel] = maxf(coverage, coverage_by_pixel.get(pixel, 0.0))
	for pixel in coverage_by_pixel:
		if apply_mirror: _paint_mirrored_pixel(pixel.x, pixel.y, brush_color, coverage_by_pixel[pixel], _is_eraser_tool())
		elif _can_paint_pixel(pixel): _paint_pixel(pixel.x, pixel.y, brush_color, coverage_by_pixel[pixel], _is_eraser_tool())


func _stamp_cached_wrapped_uv(center: Vector2i, triangle_uvs: PackedVector2Array, apply_mirror: bool, previous_triangle_uvs: PackedVector2Array) -> void:
	# A single bounded footprint cache; placement, selection, strength and erase
	# still go through the same pixel writer. No approximation of soft coverage.
	var key := str([brush_size, brush_head, pixel_perfect, brush_hardness, brush_touch_pixels])
	var radius := maxf(0.5, float(brush_size) * 0.5)
	var extent := ceili(radius + (0.0 if pixel_perfect else 1.0))
	if key != _wrapped_brush_key:
		_wrapped_brush_key = key
		_wrapped_brush_samples.clear()
		_wrapped_brush_coverage.clear()
		for y in range(-extent, extent + 1):
			for x in range(-extent, extent + 1):
				var coverage := _get_brush_pixel_coverage(Vector2i.ZERO, Vector2i(x, y), radius)
				if coverage > 0:
					_wrapped_brush_samples.append(Vector2i(x, y))
					_wrapped_brush_coverage.append(coverage)
	var triangle := PackedVector2Array()
	for uv in triangle_uvs: triangle.append(Vector2(_document_rect.position) + uv * Vector2(_document_rect.size))
	var previous := PackedVector2Array()
	for uv in previous_triangle_uvs: previous.append(Vector2(_document_rect.position) + uv * Vector2(_document_rect.size))
	var inside := _document_rect.encloses(Rect2i(center - Vector2i.ONE * extent, Vector2i.ONE * (extent * 2 + 1)))
	var overlaps_tiles := extent * 2 + 1 > _document_rect.size.x or extent * 2 + 1 > _document_rect.size.y
	var coverage_by_pixel := {}
	var erase := _is_eraser_tool()
	for i in _wrapped_brush_samples.size():
		var sample := center + Vector2i(_wrapped_brush_samples[i])
		var coverage := _wrapped_brush_coverage[i]
		if triangle.size() == 3 and not _pixel_touches_triangle_2d(sample, triangle[0], triangle[1], triangle[2]):
			if previous.size() != 3 or not _pixel_touches_triangle_2d(sample, previous[0], previous[1], previous[2]): continue
		var pixel := sample if inside else _document_rect.position + Vector2i(posmod(sample.x - _document_rect.position.x, _document_rect.size.x), posmod(sample.y - _document_rect.position.y, _document_rect.size.y))
		if overlaps_tiles:
			coverage_by_pixel[pixel] = maxf(coverage, coverage_by_pixel.get(pixel, 0.0))
		elif apply_mirror:
			_paint_mirrored_pixel(pixel.x, pixel.y, brush_color, coverage, erase)
		elif _can_paint_pixel(pixel):
			_paint_pixel(pixel.x, pixel.y, brush_color, coverage, erase)
	for pixel in coverage_by_pixel:
		if apply_mirror: _paint_mirrored_pixel(pixel.x, pixel.y, brush_color, coverage_by_pixel[pixel], erase)
		elif _can_paint_pixel(pixel): _paint_pixel(pixel.x, pixel.y, brush_color, coverage_by_pixel[pixel], erase)


func _get_brush_pixel_coverage(center: Vector2i, pixel: Vector2i, radius: float) -> float:
	if pixel_perfect:
		if brush_head == BrushHead.CIRCLE and not _brush_circle_contains_pixel(center, pixel):
			return 0.0
		if brush_head == BrushHead.SQUARE:
			var rect := _get_brush_rect(center)
			return 1.0 if rect.has_point(pixel) else 0.0
		return 1.0

	var distance: float
	if brush_head == BrushHead.CIRCLE:
		distance = _distance_to_pixel_rect(Vector2(center) + Vector2(0.5, 0.5), pixel) if brush_touch_pixels else Vector2(pixel.x - center.x, pixel.y - center.y).length()
	else:
		var distance_x := abs(float(pixel.x - center.x))
		var distance_y := abs(float(pixel.y - center.y))
		distance = maxf(distance_x, distance_y)
	var outer_radius := radius + 0.75
	if distance >= outer_radius:
		return 0.0
	if brush_hardness >= 0.999:
		return 1.0
	var inner_radius := radius * brush_hardness
	if distance <= inner_radius:
		return 1.0
	var falloff_width := maxf(0.0001, outer_radius - inner_radius)
	var weight := clampf((outer_radius - distance) / falloff_width, 0.0, 1.0)
	return weight * weight * (3.0 - 2.0 * weight)


func _uv_triangle_to_image_points(triangle_uvs: PackedVector2Array) -> PackedVector2Array:
	var points := PackedVector2Array()
	for index in range(3):
		var uv := triangle_uvs[index]
		points.push_back(Vector2(
			clampf(uv.x, 0.0, 1.0) * float(_image.get_width()),
			clampf(uv.y, 0.0, 1.0) * float(_image.get_height())
		))
	return points


func _point_in_triangle_2d(point: Vector2, a: Vector2, b: Vector2, c: Vector2) -> bool:
	var v0 := c - a
	var v1 := b - a
	var v2 := point - a
	var dot00 := v0.dot(v0)
	var dot01 := v0.dot(v1)
	var dot02 := v0.dot(v2)
	var dot11 := v1.dot(v1)
	var dot12 := v1.dot(v2)
	var denominator := dot00 * dot11 - dot01 * dot01
	if absf(denominator) <= 0.000001:
		return false
	var inverse_denominator := 1.0 / denominator
	var u := (dot11 * dot02 - dot01 * dot12) * inverse_denominator
	var v := (dot00 * dot12 - dot01 * dot02) * inverse_denominator
	return u >= -0.001 and v >= -0.001 and u + v <= 1.001


func _pixel_touches_triangle_2d(pixel: Vector2i, a: Vector2, b: Vector2, c: Vector2) -> bool:
	var top_left := Vector2(pixel)
	var top_right := top_left + Vector2.RIGHT
	var bottom_left := top_left + Vector2.DOWN
	var bottom_right := top_left + Vector2.ONE
	var pixel_rect := Rect2(top_left, Vector2.ONE)
	var center := top_left + Vector2(0.5, 0.5)
	if _point_in_triangle_2d(center, a, b, c):
		return true
	for corner in [top_left, top_right, bottom_right, bottom_left]:
		if _point_in_triangle_2d(corner, a, b, c):
			return true
	for vertex in [a, b, c]:
		if pixel_rect.has_point(vertex):
			return true
	var pixel_edges := [
		PackedVector2Array([top_left, top_right]),
		PackedVector2Array([top_right, bottom_right]),
		PackedVector2Array([bottom_right, bottom_left]),
		PackedVector2Array([bottom_left, top_left]),
	]
	var triangle_edges := [
		PackedVector2Array([a, b]),
		PackedVector2Array([b, c]),
		PackedVector2Array([c, a]),
	]
	for triangle_edge in triangle_edges:
		for pixel_edge in pixel_edges:
			if _segments_intersect_2d(triangle_edge[0], triangle_edge[1], pixel_edge[0], pixel_edge[1]):
				return true
	return false


func _segments_intersect_2d(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> bool:
	var direction_a := _orientation_2d(a, b, c)
	var direction_b := _orientation_2d(a, b, d)
	var direction_c := _orientation_2d(c, d, a)
	var direction_d := _orientation_2d(c, d, b)
	if is_zero_approx(direction_a) and _point_on_segment_2d(c, a, b):
		return true
	if is_zero_approx(direction_b) and _point_on_segment_2d(d, a, b):
		return true
	if is_zero_approx(direction_c) and _point_on_segment_2d(a, c, d):
		return true
	if is_zero_approx(direction_d) and _point_on_segment_2d(b, c, d):
		return true
	return (direction_a > 0.0) != (direction_b > 0.0) and (direction_c > 0.0) != (direction_d > 0.0)


func _orientation_2d(a: Vector2, b: Vector2, c: Vector2) -> float:
	var value := (b - a).cross(c - a)
	return 0.0 if absf(value) <= 0.000001 else value


func _point_on_segment_2d(point: Vector2, a: Vector2, b: Vector2) -> bool:
	return (
		point.x >= minf(a.x, b.x) - 0.000001
		and point.x <= maxf(a.x, b.x) + 0.000001
		and point.y >= minf(a.y, b.y) - 0.000001
		and point.y <= maxf(a.y, b.y) + 0.000001
	)


func _distance_to_pixel_rect(point: Vector2, pixel: Vector2i) -> float:
	var left := float(pixel.x)
	var top := float(pixel.y)
	var right := left + 1.0
	var bottom := top + 1.0
	var closest := Vector2(clampf(point.x, left, right), clampf(point.y, top, bottom))
	return point.distance_to(closest)


func _local_to_image_pixel(local_position: Vector2) -> Vector2i:
	if _image_rect.size.x <= 0.0 or _image_rect.size.y <= 0.0:
		return Vector2i.ZERO
	var normalized := Vector2(
		clampf((local_position.x - _image_rect.position.x) / _image_rect.size.x, 0.0, 1.0),
		clampf((local_position.y - _image_rect.position.y) / _image_rect.size.y, 0.0, 1.0)
	)
	return Vector2i(
		clampi(floori(normalized.x * float(_image.get_width())), 0, _image.get_width() - 1),
		clampi(floori(normalized.y * float(_image.get_height())), 0, _image.get_height() - 1)
	)


func _local_to_snapped_image_pixel(local_position: Vector2) -> Vector2i:
	var pixel := _local_to_image_pixel(local_position)
	return _snap_image_pixel(pixel) if _can_snap_to_grid() else pixel


func _local_to_snapped_brush_pixel(local_position: Vector2) -> Vector2i:
	var pixel := _local_to_image_pixel(local_position)
	return _snap_brush_pixel(pixel) if _can_snap_to_grid() else pixel


func _can_snap_to_grid() -> bool:
	return snap_to_grid and grid_size > 0 and _image != null and not _image.is_empty()


func _snap_image_pixel(pixel: Vector2i) -> Vector2i:
	if not _can_snap_to_grid():
		return pixel
	var step := maxi(1, grid_size)
	return Vector2i(
		clampi(roundi(float(pixel.x) / float(step)) * step, 0, _image.get_width() - 1),
		clampi(roundi(float(pixel.y) / float(step)) * step, 0, _image.get_height() - 1)
	)


func _snap_brush_pixel(pixel: Vector2i) -> Vector2i:
	if not _can_snap_to_grid():
		return pixel
	var step := maxi(1, grid_size)
	var brush_offset := floori(float(maxi(1, brush_size)) * 0.5)
	var cell_origin := Vector2i(
		floori(float(pixel.x) / float(step)) * step,
		floori(float(pixel.y) / float(step)) * step
	)
	return Vector2i(
		clampi(cell_origin.x + brush_offset, 0, _image.get_width() - 1),
		clampi(cell_origin.y + brush_offset, 0, _image.get_height() - 1)
	)


func _update_preview(local_position: Vector2) -> void:
	_has_preview = _image_rect.has_point(local_position)
	_preview_position = local_position
	_update_canvas_mouse_visibility()
	mouse_default_cursor_shape = _get_cursor_shape_at_position(local_position)
	queue_redraw()


func _clear_preview() -> void:
	_has_preview = false
	_navigator_drag_mode = 0
	_navigator_hovered = false
	hover_uv_changed.emit(Vector2.ZERO, false)
	if _is_shape_previewing and not _surface_shape_previewing:
		_is_shape_previewing = false
		_use_lightweight_shape_preview = false
		_clear_shape_preview_image()
	_update_canvas_mouse_visibility()
	queue_redraw()


func _get_mirrored_pixels(pixel: Vector2i) -> Array[Vector2i]:
	var pixels: Array[Vector2i] = [pixel]
	var mirror_horizontal := mirror_mode == MirrorMode.HORIZONTAL or mirror_mode == MirrorMode.BOTH
	var mirror_vertical := mirror_mode == MirrorMode.VERTICAL or mirror_mode == MirrorMode.BOTH
	if mirror_vertical:
		_append_unique_pixel(pixels, Vector2i(_document_rect.position.x * 2 + _document_rect.size.x - 1 - pixel.x, pixel.y))
	if mirror_horizontal:
		_append_unique_pixel(pixels, Vector2i(pixel.x, _document_rect.position.y * 2 + _document_rect.size.y - 1 - pixel.y))
	if mirror_horizontal and mirror_vertical:
		_append_unique_pixel(
			pixels,
			Vector2i(
				_document_rect.position.x * 2 + _document_rect.size.x - 1 - pixel.x,
				_document_rect.position.y * 2 + _document_rect.size.y - 1 - pixel.y
			)
		)
	return pixels


func _append_unique_pixel(pixels: Array[Vector2i], pixel: Vector2i) -> void:
	if not pixels.has(pixel):
		pixels.push_back(pixel)


func _begin_mirror_raster_scope() -> void:
	if _mirror_raster_scope_depth == 0:
		_mirror_generated_pixels.clear()
	_mirror_raster_scope_depth += 1


func _end_mirror_raster_scope() -> void:
	_mirror_raster_scope_depth = maxi(0, _mirror_raster_scope_depth - 1)
	if _mirror_raster_scope_depth == 0:
		_mirror_generated_pixels.clear()


func _paint_mirrored_pixel(x: int, y: int, color: Color, coverage: float, erase := false) -> bool:
	var source := Vector2i(x, y)
	var owns_scope := _mirror_raster_scope_depth == 0
	if owns_scope:
		_begin_mirror_raster_scope()
	var source_index := y * _image.get_width() + x
	if _mirror_generated_pixels.has(source_index):
		if owns_scope:
			_end_mirror_raster_scope()
		return false

	var changed := false
	var destinations := _get_mirrored_pixels(source)
	for destination in destinations:
		if not _can_paint_pixel(destination):
			continue
		var destination_index := destination.y * _image.get_width() + destination.x
		if _is_shape_fill_rasterizing and _shape_outline_pixels.has(destination_index):
			continue
		if _is_shape_outline_rasterizing and coverage > 0.0:
			_shape_outline_pixels[destination_index] = true
		changed = _paint_pixel(destination.x, destination.y, color, coverage, erase) or changed
		if destination != source:
			_mirror_generated_pixels[destination.y * _image.get_width() + destination.x] = true
	if owns_scope:
		_end_mirror_raster_scope()
	return changed


func _can_paint_pixel(pixel: Vector2i) -> bool:
	if pixel.x < 0 or pixel.y < 0 or pixel.x >= _image.get_width() or pixel.y >= _image.get_height():
		return false
	if not _has_selection:
		return true
	if not _selection_rect.has_point(pixel):
		return false
	if not _selection_mask:
		return true
	return _mask_has_pixel(_selection_mask, pixel - _selection_rect.position)


func _paint_pixel(x: int, y: int, color: Color, coverage: float, erase := false) -> bool:
	var coverage_index := y * _image.get_width() + x
	var effective_coverage := clampf(coverage, 0.0, 1.0)
	var track_coverage := _is_drawing and not stroke_overlap_enabled and (_stroke_start_image != null or _stroke_uses_tiles or _is_shape_preview_rasterizing) and coverage_index >= 0 and coverage_index < _stroke_coverage.size()
	# Most overlapping brush stamps revisit already covered pixels. Avoid the
	# native pixel read and color work when this sample cannot change the stroke.
	if track_coverage and effective_coverage <= _stroke_coverage.read(coverage_index): return false
	var current: Color = _image.get_pixel(x, y)
	if _is_shape_preview_rasterizing and not _shape_preview_original_pixels.has(coverage_index):
		_shape_preview_original_pixels[coverage_index] = current
	var base := current
	if track_coverage:
		_stroke_coverage.write(coverage_index, effective_coverage)
		if _is_shape_preview_rasterizing:
			base = _shape_preview_original_pixels[coverage_index]
		elif _stroke_uses_tiles:
			base = _remember_stroke_tile(x, y).get_pixel(x % 128, y % 128)
		else:
			base = _stroke_start_image.get_pixel(x, y)
	if effective_coverage <= 0.0:
		return false

	var result := base
	if material_coverage_mode:
		var amount := clampf(effective_coverage * material_strength, 0.0, 1.0)
		result = Color(1, 1, 1, base.a * (1.0 - amount) if erase else amount + base.a * (1.0 - amount))
	elif erase:
		var erase_amount := clampf(effective_coverage * color.a, 0.0, 1.0)
		if erase_amount <= 0.0:
			return false
		if alpha_lock and base.a <= 0.0:
			return false
		if _has_eraser_restore_image():
			result = base.lerp(_get_eraser_color(x, y), erase_amount)
			if alpha_lock:
				result.a = base.a
		elif not alpha_lock:
			result.a = base.a * (1.0 - erase_amount)
			# Fully erased pixels are visually identical. Canonicalizing them also
			# prevents hidden RGB from splitting a later clicked-color bucket region.
			if result.a <= (0.5 / 255.0):
				result = Color.TRANSPARENT
	else:
		var source_alpha := clampf(color.a * effective_coverage, 0.0, 1.0)
		if source_alpha <= 0.0:
			return false
		if alpha_lock:
			if base.a <= 0.0:
				return false
			result.r = lerpf(base.r, color.r, source_alpha)
			result.g = lerpf(base.g, color.g, source_alpha)
			result.b = lerpf(base.b, color.b, source_alpha)
			result.a = base.a
		elif (
			base.a <= 0.0
			and effective_coverage >= 1.0
			and (_is_shape_outline_rasterizing or _is_shape_fill_rasterizing)
		):
			# A fully covered shape pixel on transparency is the source color itself.
			# Assigning it directly avoids losing one RGBA8 unit to divide/multiply
			# roundoff while leaving the shared brush/fill compositing path unchanged.
			result = color
		else:
			var out_alpha := source_alpha + base.a * (1.0 - source_alpha)
			if out_alpha <= 0.0:
				result = Color(0, 0, 0, 0)
			else:
				result.r = (color.r * source_alpha + base.r * base.a * (1.0 - source_alpha)) / out_alpha
				result.g = (color.g * source_alpha + base.g * base.a * (1.0 - source_alpha)) / out_alpha
				result.b = (color.b * source_alpha + base.b * base.a * (1.0 - source_alpha)) / out_alpha
				result.a = out_alpha

	if _is_shape_outline_rasterizing or _is_shape_fill_rasterizing:
		result = _round_color_for_rgba8_storage(result)
	if result.to_rgba32() == current.to_rgba32():
		return false
	if _stroke_uses_tiles: _remember_stroke_tile(x, y)
	_image.set_pixel(x, y, result)
	if material_coverage_mode:
		var pixel_rect := Rect2i(x, y, 1, 1)
		material_dirty_rect = material_dirty_rect.merge(pixel_rect) if material_dirty_rect.has_area() else pixel_rect
		material_preview_dirty_rect = material_preview_dirty_rect.merge(pixel_rect) if material_preview_dirty_rect.has_area() else pixel_rect
		var tile := Vector2i(x, y) / preload("res://addons/GDDraw/gddraw_dirty_regions.gd").TILE
		material_dirty_tiles[tile] = true
		material_preview_dirty_tiles[tile] = true
	_stroke_has_changes = true
	_mark_live_composite_pixel_dirty(Vector2i(x, y))
	return true


func _remember_stroke_tile(x: int, y: int) -> Image:
	var tile := Vector2i(x, y) / 128
	if not _stroke_start_tiles.has(tile):
		var area := Rect2i(tile * 128, Vector2i(128, 128)).intersection(Rect2i(Vector2i.ZERO, _image.get_size()))
		_stroke_start_tiles[tile] = _image.get_region(area)
	return _stroke_start_tiles[tile]


func _round_color_for_rgba8_storage(color: Color) -> Color:
	var rgba := color.to_rgba32()
	# Image.FORMAT_RGBA8 truncates float channels during storage. Bias values
	# inside their rounded byte bins so the stored bytes match Color.to_rgba32().
	const STORAGE_BIAS := 0.25
	return Color(
		(float((rgba >> 24) & 0xff) + STORAGE_BIAS) / 255.0,
		(float((rgba >> 16) & 0xff) + STORAGE_BIAS) / 255.0,
		(float((rgba >> 8) & 0xff) + STORAGE_BIAS) / 255.0,
		(float(rgba & 0xff) + STORAGE_BIAS) / 255.0
	)


func _begin_stroke_coverage() -> void:
	_stroke_coverage = StrokeCoverage.new()
	if stroke_overlap_enabled:
		return
	_stroke_coverage.resize(_image.get_width() * _image.get_height())


func _pixel_matches_fill_target(x: int, y: int, target_color: Color) -> bool:
	return _colors_match_with_tolerance(_image.get_pixel(x, y), target_color)


# Fill tolerance is the maximum absolute difference between any RGBA8 channel.
func _colors_match_with_tolerance(left: Color, right: Color) -> bool:
	var tolerance := fill_tolerance
	var left_alpha := roundi(clampf(left.a, 0.0, 1.0) * 255.0)
	var right_alpha := roundi(clampf(right.a, 0.0, 1.0) * 255.0)
	# RGB has no visible meaning at zero alpha. Treat legacy transparent pixels
	# with different hidden RGB values as one bucket color.
	if left_alpha == 0 and right_alpha == 0:
		return true
	return (
		absi(roundi(clampf(left.r, 0.0, 1.0) * 255.0) - roundi(clampf(right.r, 0.0, 1.0) * 255.0)) <= tolerance
		and absi(roundi(clampf(left.g, 0.0, 1.0) * 255.0) - roundi(clampf(right.g, 0.0, 1.0) * 255.0)) <= tolerance
		and absi(roundi(clampf(left.b, 0.0, 1.0) * 255.0) - roundi(clampf(right.b, 0.0, 1.0) * 255.0)) <= tolerance
		and absi(left_alpha - right_alpha) <= tolerance
	)


func _fill_pixel_visited(visited: PackedByteArray, width: int, x: int, y: int) -> bool:
	return visited[y * width + x] != 0


func _mark_fill_pixel_visited(visited: PackedByteArray, width: int, x: int, y: int) -> void:
	visited[y * width + x] = 1


func _images_equal(left: Image, right: Image) -> bool:
	return (
		left != null
		and right != null
		and left.get_width() == right.get_width()
		and left.get_height() == right.get_height()
		and left.get_format() == right.get_format()
		and left.get_data() == right.get_data()
	)


# Tool predicates, geometry helpers, selection masks, and canvas coordinate utilities.
func _is_stroke_tool() -> bool:
	return active_tool == ToolMode.BRUSH or active_tool == ToolMode.ERASER


func _uses_brush_hover_preview() -> bool:
	return _is_stroke_tool() or _is_shape_tool()


func _is_shape_tool() -> bool:
	return (
		active_tool == ToolMode.LINE
		or active_tool == ToolMode.RECTANGLE
		or active_tool == ToolMode.ELLIPSE
	)


func _is_selection_tool() -> bool:
	return active_tool == ToolMode.SELECT or active_tool == ToolMode.LASSO_SELECT


func _is_eraser_tool() -> bool:
	return active_tool == ToolMode.ERASER


func _has_eraser_restore_image() -> bool:
	return (
		_eraser_restore_image != null
		and not _eraser_restore_image.is_empty()
		and _eraser_restore_image.get_width() == _image.get_width()
		and _eraser_restore_image.get_height() == _image.get_height()
	)


func _get_eraser_color(x: int, y: int) -> Color:
	if _has_eraser_restore_image():
		return _eraser_restore_image.get_pixel(x, y)
	return Color(0, 0, 0, 0)


func _get_pixel_rect(from_pixel: Vector2i, to_pixel: Vector2i) -> Rect2i:
	var left: int = mini(from_pixel.x, to_pixel.x)
	var top: int = mini(from_pixel.y, to_pixel.y)
	var right: int = maxi(from_pixel.x, to_pixel.x)
	var bottom: int = maxi(from_pixel.y, to_pixel.y)
	return Rect2i(Vector2i(left, top), Vector2i(right - left + 1, bottom - top + 1))


func _get_constrained_shape_end_pixel(pixel: Vector2i) -> Vector2i:
	if not _shift_constrain:
		return pixel
	var origin := _get_effective_shape_origin_pixel()
	if active_tool == ToolMode.LINE:
		return _get_constrained_line_end_pixel(origin, pixel)
	if active_tool == ToolMode.RECTANGLE or active_tool == ToolMode.ELLIPSE:
		return _get_square_end_pixel(origin, pixel, false)
	return pixel


func _get_active_shape_endpoints() -> Array[Vector2i]:
	if _surface_shape_previewing:
		return [_shape_start_pixel, _shape_pointer_pixel]
	var origin := _get_effective_shape_origin_pixel()
	var end_pixel := _get_constrained_shape_end_pixel(_shape_pointer_pixel)
	if shape_origin_mode == ShapeOriginMode.CORNER_TO_CORNER:
		return [origin, end_pixel]
	var delta := end_pixel - origin
	return [origin - delta, origin + delta]


func _get_effective_shape_origin_pixel() -> Vector2i:
	if shape_origin_mode == ShapeOriginMode.FROM_CANVAS_CENTER:
		return _get_canvas_center_pixel()
	return _shape_start_pixel


func _get_canvas_center_pixel() -> Vector2i:
	# Even dimensions choose the upper/left pixel of the central four/two pixels.
	return _document_rect.position + Vector2i(
		(_document_rect.size.x - 1) / 2,
		(_document_rect.size.y - 1) / 2
	)


func _get_constrained_selection_end_pixel(pixel: Vector2i) -> Vector2i:
	if not _shift_constrain or active_tool != ToolMode.SELECT:
		return pixel
	return _get_square_end_pixel(_selection_start_pixel, pixel)


func _get_constrained_line_end_pixel(from_pixel: Vector2i, to_pixel: Vector2i) -> Vector2i:
	var delta := to_pixel - from_pixel
	if delta == Vector2i.ZERO:
		return to_pixel
	var angle := Vector2(delta).angle()
	var snapped_angle := roundf(angle / (PI * 0.25)) * PI * 0.25
	var length := maxi(abs(delta.x), abs(delta.y))
	return Vector2i(
		from_pixel.x + roundi(cos(snapped_angle) * float(length)),
		from_pixel.y + roundi(sin(snapped_angle) * float(length))
	)


func _get_square_end_pixel(from_pixel: Vector2i, to_pixel: Vector2i, clamp_result := true) -> Vector2i:
	var delta := to_pixel - from_pixel
	var side := maxi(abs(delta.x), abs(delta.y))
	var end_pixel := Vector2i(
		from_pixel.x + _sign_int(delta.x) * side,
		from_pixel.y + _sign_int(delta.y) * side
	)
	return _clamp_pixel(end_pixel) if clamp_result else end_pixel


func _clamp_pixel(pixel: Vector2i) -> Vector2i:
	return Vector2i(
		clampi(pixel.x, 0, _image.get_width() - 1),
		clampi(pixel.y, 0, _image.get_height() - 1)
	)


func _sign_int(value: int) -> int:
	if value < 0:
		return -1
	if value > 0:
		return 1
	return 0


func _clip_pixel_rect(pixel_rect: Rect2i) -> Rect2i:
	return pixel_rect.intersection(Rect2i(Vector2i.ZERO, _image.get_size()))


func _expand_workspace_to_include(pixel_rect: Rect2i) -> void:
	var current_bounds := Rect2i(Vector2i.ZERO, _image.get_size())
	var expanded_bounds := current_bounds.merge(pixel_rect)
	if expanded_bounds == current_bounds:
		return
	if expanded_bounds.size.x > MAX_WORKSPACE_SIZE or expanded_bounds.size.y > MAX_WORKSPACE_SIZE:
		return
	var expanded := Image.create_empty(expanded_bounds.size.x, expanded_bounds.size.y, false, Image.FORMAT_RGBA8)
	expanded.fill(Color.TRANSPARENT)
	var shift := -expanded_bounds.position
	expanded.blit_rect(_image, current_bounds, shift)
	if _has_eraser_restore_image():
		var expanded_eraser := Image.create_empty(expanded_bounds.size.x, expanded_bounds.size.y, false, Image.FORMAT_RGBA8)
		expanded_eraser.fill(Color.TRANSPARENT)
		expanded_eraser.blit_rect(_eraser_restore_image, current_bounds, shift)
		_eraser_restore_image = expanded_eraser
	_image = expanded
	_workspace_origin_before_expansion = _workspace_origin
	_workspace_origin += expanded_bounds.position
	_document_rect.position += shift
	_floating_rect.position += shift
	_selection_rect.position += shift
	if _has_crop_preview:
		_crop_preview_rect.position += shift
	if _has_text_draft:
		_text_box.position += shift
	_clamp_pan_offset()


func _copy_image_rect(pixel_rect: Rect2i) -> Image:
	var clipped_rect := _clip_pixel_rect(pixel_rect)
	var copied_image := Image.create_empty(clipped_rect.size.x, clipped_rect.size.y, false, Image.FORMAT_RGBA8)
	copied_image.fill(Color(0, 0, 0, 0))
	if clipped_rect.size.x > 0 and clipped_rect.size.y > 0:
		copied_image.blit_rect(_image, clipped_rect, Vector2i.ZERO)
	return copied_image


func _copy_selected_image() -> Image:
	var clipped_rect := _clip_pixel_rect(_selection_rect)
	if clipped_rect.size.x <= 0 or clipped_rect.size.y <= 0:
		return Image.create_empty(1, 1, false, Image.FORMAT_RGBA8)
	if not _selection_mask:
		return _copy_image_rect(clipped_rect)

	var copied_image := Image.create_empty(clipped_rect.size.x, clipped_rect.size.y, false, Image.FORMAT_RGBA8)
	copied_image.fill(Color(0, 0, 0, 0))
	for y in range(clipped_rect.size.y):
		for x in range(clipped_rect.size.x):
			var source_pixel := clipped_rect.position + Vector2i(x, y)
			var mask_position := source_pixel - _selection_rect.position
			if _mask_has_pixel(_selection_mask, mask_position):
				copied_image.set_pixel(x, y, _image.get_pixel(source_pixel.x, source_pixel.y))
	return copied_image


func _get_mask_occupied_rect(mask: Image) -> Rect2i:
	var left := mask.get_width()
	var top := mask.get_height()
	var right := -1
	var bottom := -1
	for y in range(mask.get_height()):
		for x in range(mask.get_width()):
			if mask.get_pixel(x, y).a8 > 0:
				left = mini(left, x)
				top = mini(top, y)
				right = maxi(right, x)
				bottom = maxi(bottom, y)
	if right < left or bottom < top:
		return Rect2i()
	return Rect2i(Vector2i(left, top), Vector2i(right - left + 1, bottom - top + 1))


func _clear_pixels(pixel_rect: Rect2i) -> void:
	var clipped_rect := _clip_pixel_rect(pixel_rect)
	for y in range(clipped_rect.position.y, clipped_rect.position.y + clipped_rect.size.y):
		for x in range(clipped_rect.position.x, clipped_rect.position.x + clipped_rect.size.x):
			_image.set_pixel(x, y, Color(0, 0, 0, 0))


func _clear_selected_pixels() -> void:
	var clipped_rect := _clip_pixel_rect(_selection_rect)
	if clipped_rect.size.x <= 0 or clipped_rect.size.y <= 0:
		return
	if not _selection_mask:
		_clear_pixels(clipped_rect)
		return
	for y in range(clipped_rect.position.y, clipped_rect.position.y + clipped_rect.size.y):
		for x in range(clipped_rect.position.x, clipped_rect.position.x + clipped_rect.size.x):
			if _mask_has_pixel(_selection_mask, Vector2i(x, y) - _selection_rect.position):
				_image.set_pixel(x, y, Color(0, 0, 0, 0))


func _blit_image_alpha(source_image: Image, target_position: Vector2i) -> void:
	_blit_image_alpha_to_image(_image, source_image, target_position)


func _blit_image_alpha_to_image(target_image: Image, source_image: Image, target_position: Vector2i) -> void:
	if not target_image or not source_image or target_image.is_empty() or source_image.is_empty():
		return
	var target_bounds := Rect2i(Vector2i.ZERO, target_image.get_size())
	var placed_source_bounds := Rect2i(target_position, source_image.get_size())
	var visible_bounds := placed_source_bounds.intersection(target_bounds)
	if not visible_bounds.has_area():
		return
	var source_rect := Rect2i(visible_bounds.position - target_position, visible_bounds.size)
	# Image.blend_rect performs the same source-over alpha blend in native code.
	# Keeping clipping explicit preserves negative/out-of-bounds floating-layer
	# placement without walking millions of pixels in GDScript.
	target_image.blend_rect(source_image, source_rect, visible_bounds.position)


func _alpha_blend(source: Color, base: Color) -> Color:
	var out_alpha := source.a + base.a * (1.0 - source.a)
	if out_alpha <= 0.0:
		return Color(0, 0, 0, 0)
	return Color(
		(source.r * source.a + base.r * base.a * (1.0 - source.a)) / out_alpha,
		(source.g * source.a + base.g * base.a * (1.0 - source.a)) / out_alpha,
		(source.b * source.a + base.b * base.a * (1.0 - source.a)) / out_alpha,
		out_alpha
	)


func _get_centered_paste_position(paste_size: Vector2i) -> Vector2i:
	return Vector2i(
		floori(float(_image.get_width() - paste_size.x) * 0.5),
		floori(float(_image.get_height() - paste_size.y) * 0.5)
	)


func _clamp_rect_position(position: Vector2i, rect_size: Vector2i) -> Vector2i:
	return Vector2i(
		clampi(position.x, 0, maxi(0, _image.get_width() - rect_size.x)),
		clampi(position.y, 0, maxi(0, _image.get_height() - rect_size.y))
	)


func _clamp_rect_position_partial(position: Vector2i, rect_size: Vector2i) -> Vector2i:
	return Vector2i(
		clampi(position.x, mini(0, 1 - rect_size.x), _image.get_width() - 1),
		clampi(position.y, mini(0, 1 - rect_size.y), _image.get_height() - 1)
	)


func _get_scaled_selection_rect(pixel: Vector2i, preserve_aspect := false) -> Rect2i:
	if preserve_aspect and _selection_scale_handle in [0, 2, 4, 6]:
		pixel = _get_aspect_locked_scale_pixel(pixel)

	var left := _selection_transform_start_rect.position.x
	var top := _selection_transform_start_rect.position.y
	var right := _selection_transform_start_rect.position.x + _selection_transform_start_rect.size.x - 1
	var bottom := _selection_transform_start_rect.position.y + _selection_transform_start_rect.size.y - 1
	match _selection_scale_handle:
		0:
			left = pixel.x
			top = pixel.y
		1:
			top = pixel.y
		2:
			right = pixel.x
			top = pixel.y
		3:
			right = pixel.x
		4:
			right = pixel.x
			bottom = pixel.y
		5:
			bottom = pixel.y
		6:
			left = pixel.x
			bottom = pixel.y
		7:
			left = pixel.x

	_selection_transform_flip_h = left > right
	_selection_transform_flip_v = top > bottom
	var scaled_rect := _get_pixel_rect(Vector2i(left, top), Vector2i(right, bottom))
	scaled_rect.size.x = maxi(1, scaled_rect.size.x)
	scaled_rect.size.y = maxi(1, scaled_rect.size.y)
	return _clip_pixel_rect(scaled_rect)


func _get_aspect_locked_scale_pixel(pixel: Vector2i) -> Vector2i:
	var start_rect := _selection_transform_start_rect
	if start_rect.size.x <= 0 or start_rect.size.y <= 0:
		return pixel

	var left := start_rect.position.x
	var top := start_rect.position.y
	var right := start_rect.position.x + start_rect.size.x - 1
	var bottom := start_rect.position.y + start_rect.size.y - 1
	var anchor := Vector2i.ZERO
	match _selection_scale_handle:
		0:
			anchor = Vector2i(right, bottom)
		2:
			anchor = Vector2i(left, bottom)
		4:
			anchor = Vector2i(left, top)
		6:
			anchor = Vector2i(right, top)
		_:
			return pixel

	var direction_x := _sign_int(pixel.x - anchor.x)
	var direction_y := _sign_int(pixel.y - anchor.y)
	if direction_x == 0:
		direction_x = -1 if _selection_scale_handle in [0, 6] else 1
	if direction_y == 0:
		direction_y = -1 if _selection_scale_handle in [0, 2] else 1

	var width := maxi(1, abs(pixel.x - anchor.x) + 1)
	var height := maxi(1, abs(pixel.y - anchor.y) + 1)
	var aspect := float(start_rect.size.x) / float(start_rect.size.y)
	var target_width := width
	var target_height := height
	if float(width) / float(height) > aspect:
		target_height = maxi(1, roundi(float(width) / aspect))
	else:
		target_width = maxi(1, roundi(float(height) * aspect))

	return _clamp_pixel(Vector2i(
		anchor.x + direction_x * (target_width - 1),
		anchor.y + direction_y * (target_height - 1)
	))


func _get_lasso_bounds(points: Array[Vector2i]) -> Rect2i:
	var min_pixel := points[0]
	var max_pixel := points[0]
	for point in points:
		min_pixel.x = mini(min_pixel.x, point.x)
		min_pixel.y = mini(min_pixel.y, point.y)
		max_pixel.x = maxi(max_pixel.x, point.x)
		max_pixel.y = maxi(max_pixel.y, point.y)
	return _clip_pixel_rect(Rect2i(min_pixel, max_pixel - min_pixel + Vector2i.ONE))


func _create_lasso_mask(points: Array[Vector2i], bounds: Rect2i) -> Image:
	var mask := Image.create_empty(bounds.size.x, bounds.size.y, false, Image.FORMAT_RGBA8)
	mask.fill(Color(0, 0, 0, 0))
	if bounds.size.x <= 0 or bounds.size.y <= 0:
		return mask
	var polygon: Array[Vector2] = []
	for point in points:
		polygon.push_back(Vector2(point) + Vector2(0.5, 0.5))
	for y in range(bounds.size.y):
		for x in range(bounds.size.x):
			var image_point := Vector2(bounds.position + Vector2i(x, y)) + Vector2(0.5, 0.5)
			if _point_in_polygon(image_point, polygon):
				mask.set_pixel(x, y, Color(1, 1, 1, 1))
	return mask


func _create_alpha_mask(source_image: Image, clipped_rect: Rect2i, source_position: Vector2i) -> Image:
	var mask := Image.create_empty(clipped_rect.size.x, clipped_rect.size.y, false, Image.FORMAT_RGBA8)
	mask.fill(Color(0, 0, 0, 0))
	for y in range(clipped_rect.size.y):
		for x in range(clipped_rect.size.x):
			var source_pixel := clipped_rect.position - source_position + Vector2i(x, y)
			if source_pixel.x < 0 or source_pixel.y < 0 or source_pixel.x >= source_image.get_width() or source_pixel.y >= source_image.get_height():
				continue
			if source_image.get_pixel(source_pixel.x, source_pixel.y).a > 0.0:
				mask.set_pixel(x, y, Color(1, 1, 1, 1))
	return mask


func _mask_has_pixel(mask: Image, position: Vector2i) -> bool:
	if not mask:
		return false
	if position.x < 0 or position.y < 0 or position.x >= mask.get_width() or position.y >= mask.get_height():
		return false
	return mask.get_pixel(position.x, position.y).a > 0.0


func _point_in_polygon(point: Vector2, polygon: Array[Vector2]) -> bool:
	var inside := false
	var count := polygon.size()
	var previous := count - 1
	for current in range(count):
		var current_point := polygon[current]
		var previous_point := polygon[previous]
		var intersects := (
			(current_point.y > point.y) != (previous_point.y > point.y)
			and point.x < (previous_point.x - current_point.x) * (point.y - current_point.y) / (previous_point.y - current_point.y) + current_point.x
		)
		if intersects:
			inside = not inside
		previous = current
	return inside


func _get_scale_handle_rects(local_rect: Rect2) -> Array[Rect2]:
	var half_size := SELECTION_HANDLE_SIZE * 0.5
	var points: Array[Vector2] = [
		local_rect.position,
		Vector2(local_rect.position.x + local_rect.size.x * 0.5, local_rect.position.y),
		Vector2(local_rect.end.x, local_rect.position.y),
		Vector2(local_rect.end.x, local_rect.position.y + local_rect.size.y * 0.5),
		local_rect.end,
		Vector2(local_rect.position.x + local_rect.size.x * 0.5, local_rect.end.y),
		Vector2(local_rect.position.x, local_rect.end.y),
		Vector2(local_rect.position.x, local_rect.position.y + local_rect.size.y * 0.5),
	]
	var handle_rects: Array[Rect2] = []
	for point in points:
		handle_rects.push_back(Rect2(point - Vector2(half_size, half_size), Vector2(SELECTION_HANDLE_SIZE, SELECTION_HANDLE_SIZE)))
	return handle_rects


func _get_scale_handle_at_position(local_position: Vector2) -> int:
	var pixel_rect := _selection_rect if _has_floating_selection else _clip_pixel_rect(_selection_rect)
	var local_rect := _image_pixels_to_local_rect(pixel_rect)
	var handle_rects := _get_scale_handle_rects(local_rect)
	for index in range(handle_rects.size()):
		if handle_rects[index].has_point(local_position):
			return index
	return -1


func _get_rotate_handle_center(local_rect: Rect2) -> Vector2:
	return Vector2(local_rect.position.x + local_rect.size.x * 0.5, local_rect.position.y - SELECTION_ROTATE_OFFSET)


func _rotate_handle_has_point(local_position: Vector2) -> bool:
	var pixel_rect := _selection_rect if _has_floating_selection else _clip_pixel_rect(_selection_rect)
	var local_rect := _image_pixels_to_local_rect(pixel_rect)
	return local_position.distance_to(_get_rotate_handle_center(local_rect)) <= SELECTION_HANDLE_SIZE


func is_material_loading() -> bool:
	return material_source_loading and material_paint_mode and active_tool in [ToolMode.BRUSH, ToolMode.ERASER, ToolMode.FILL]


func set_material_source_loading(value: bool) -> void:
	material_source_loading = value
	_update_canvas_mouse_visibility()
	mouse_default_cursor_shape = Control.CURSOR_ARROW if _navigator_hovered else _get_cursor_shape_at_position(_preview_position)
	queue_redraw()


func _get_base_cursor_shape() -> int:
	if is_material_loading(): return Control.CURSOR_BUSY
	if active_tool == ToolMode.PAN:
		return Control.CURSOR_DRAG
	if active_tool == ToolMode.TEXT:
		return Control.CURSOR_IBEAM if _has_text_draft else Control.CURSOR_CROSS
	return Control.CURSOR_CROSS


func _get_cursor_shape_at_position(local_position: Vector2) -> int:
	if _is_panning or active_tool == ToolMode.PAN:
		return Control.CURSOR_DRAG
	if is_material_loading(): return Control.CURSOR_BUSY
	if _is_transforming_selection:
		if _selection_transform_mode == SelectionTransformMode.MOVE:
			return Control.CURSOR_MOVE
		if _selection_transform_mode == SelectionTransformMode.ROTATE:
			return Control.CURSOR_POINTING_HAND
		if _selection_transform_mode == SelectionTransformMode.SCALE:
			return _get_scale_cursor_shape(_selection_scale_handle)
	if active_tool == ToolMode.TEXT and _has_text_draft:
		if _text_drag_mode == TextDragMode.MOVE:
			return Control.CURSOR_MOVE
		if _text_drag_mode == TextDragMode.ROTATE:
			return Control.CURSOR_POINTING_HAND
		if _text_drag_mode == TextDragMode.RESIZE:
			return _get_text_resize_cursor_shape(_text_resize_handle)
		var local_box := _image_pixels_to_local_rect(_text_box)
		if local_position.distance_to(_get_rotate_handle_center(local_box)) <= SELECTION_HANDLE_SIZE:
			return Control.CURSOR_POINTING_HAND
		var text_handle := _get_text_handle_at_position(local_position)
		if text_handle >= 0:
			return _get_text_resize_cursor_shape(text_handle)
		if _text_box_border_has_point(local_position, local_box):
			return Control.CURSOR_MOVE
		if local_box.has_point(local_position):
			return Control.CURSOR_IBEAM
	if _is_selection_tool() and _has_selection:
		if _rotate_handle_has_point(local_position):
			return Control.CURSOR_POINTING_HAND
		var scale_handle := _get_scale_handle_at_position(local_position)
		if scale_handle != -1:
			return _get_scale_cursor_shape(scale_handle)
		var selection_hit_rect := _selection_rect if _has_floating_selection else _clip_pixel_rect(_selection_rect)
		if _image_pixels_to_local_rect(selection_hit_rect).has_point(local_position):
			return Control.CURSOR_MOVE
	return _get_base_cursor_shape()


func _get_text_resize_cursor_shape(handle_index: int) -> int:
	match handle_index:
		0, 4:
			return Control.CURSOR_FDIAGSIZE
		1, 5:
			return Control.CURSOR_VSIZE
		2, 6:
			return Control.CURSOR_BDIAGSIZE
		3, 7:
			return Control.CURSOR_HSIZE
	return _get_base_cursor_shape()


func _get_scale_cursor_shape(handle_index: int) -> int:
	match handle_index:
		0, 4:
			return Control.CURSOR_FDIAGSIZE
		1, 5:
			return Control.CURSOR_VSIZE
		2, 6:
			return Control.CURSOR_BDIAGSIZE
		3, 7:
			return Control.CURSOR_HSIZE
	return _get_base_cursor_shape()


func _get_angle_from_selection_center(local_position: Vector2) -> float:
	var local_rect := _image_pixels_to_local_rect(_selection_transform_start_rect)
	var center := local_rect.position + local_rect.size * 0.5
	return (local_position - center).angle()


func _get_transformed_preview_image() -> Image:
	var transformed_image := _selection_preview_image.duplicate()
	if _selection_transform_mode == SelectionTransformMode.SCALE:
		if _selection_transform_flip_h:
			transformed_image.flip_x()
		if _selection_transform_flip_v:
			transformed_image.flip_y()
		if transformed_image.get_width() != _selection_preview_rect.size.x or transformed_image.get_height() != _selection_preview_rect.size.y:
			transformed_image.resize(_selection_preview_rect.size.x, _selection_preview_rect.size.y, Image.INTERPOLATE_NEAREST)
	elif _selection_transform_mode == SelectionTransformMode.ROTATE:
		transformed_image = _rotate_image_nearest(transformed_image, _selection_preview_angle)
	return transformed_image


func _rotate_image_nearest(source_image: Image, angle: float) -> Image:
	if is_zero_approx(angle):
		return source_image.duplicate()

	var source_size := Vector2(source_image.get_width(), source_image.get_height())
	var source_center := (source_size - Vector2.ONE) * 0.5
	var corners: Array[Vector2] = [
		Vector2.ZERO - source_center,
		Vector2(source_size.x - 1.0, 0.0) - source_center,
		Vector2(source_size.x - 1.0, source_size.y - 1.0) - source_center,
		Vector2(0.0, source_size.y - 1.0) - source_center,
	]
	var min_point := Vector2(INF, INF)
	var max_point := Vector2(-INF, -INF)
	for corner in corners:
		var rotated := corner.rotated(angle)
		min_point = min_point.min(rotated)
		max_point = max_point.max(rotated)

	var target_size := Vector2i(
		maxi(1, ceili(max_point.x - min_point.x + 1.0)),
		maxi(1, ceili(max_point.y - min_point.y + 1.0))
	)
	var target_image := Image.create_empty(target_size.x, target_size.y, false, Image.FORMAT_RGBA8)
	target_image.fill(Color(0, 0, 0, 0))
	var target_center := (Vector2(target_size) - Vector2.ONE) * 0.5
	for y in range(target_size.y):
		for x in range(target_size.x):
			var target_offset := Vector2(x, y) - target_center
			var source_point := target_offset.rotated(-angle) + source_center
			var source_x := roundi(source_point.x)
			var source_y := roundi(source_point.y)
			if source_x >= 0 and source_y >= 0 and source_x < source_image.get_width() and source_y < source_image.get_height():
				target_image.set_pixel(x, y, source_image.get_pixel(source_x, source_y))
	return target_image


func _set_floating_selection(image: Image, pixel_rect: Rect2i, mask: Image = null, cancel_image: Image = null) -> void:
	_floating_image = image.duplicate()
	_floating_texture = ImageTexture.create_from_image(_floating_image)
	_floating_rect = Rect2i(
		_clamp_rect_position_partial(pixel_rect.position, Vector2i(_floating_image.get_width(), _floating_image.get_height())),
		Vector2i(_floating_image.get_width(), _floating_image.get_height())
	)
	_floating_angle = 0.0
	_floating_mask = mask.duplicate() if mask else null
	_floating_cancel_image = cancel_image.duplicate() if cancel_image else null
	_floating_history_recorded = false
	_has_floating_selection = true
	_selection_rect = _floating_rect
	_selection_mask = _floating_mask
	_has_selection = true


func _clear_floating_selection(redraw := true) -> void:
	_has_floating_selection = false
	_floating_image = null
	_floating_texture = null
	_floating_rect = Rect2i()
	_floating_angle = 0.0
	_floating_mask = null
	_floating_cancel_image = null
	_floating_history_recorded = false
	if redraw:
		queue_redraw()


func _commit_floating_selection(keep_selection := true) -> void:
	if not editing_enabled:
		return
	if not _has_floating_selection:
		return
	var previous_image := _image.duplicate()
	var committed_mask := _floating_mask.duplicate() if _floating_mask else null
	var history_recorded := _floating_history_recorded
	_expand_workspace_to_include(_floating_rect)
	_blit_image_alpha(_get_rotated_floating_image(), _floating_rect.position)
	_selection_rect = _floating_rect
	_has_selection = keep_selection
	_clear_floating_selection(false)
	_selection_mask = committed_mask
	_refresh_texture()
	if not history_recorded and not _images_equal(previous_image, _image):
		stroke_committed.emit(previous_image)
	if keep_selection:
		selection_committed.emit(_selection_rect)
	floating_selection_committed.emit()


func _get_rotated_floating_image() -> Image:
	if not _has_floating_selection:
		return Image.create_empty(1, 1, false, Image.FORMAT_RGBA8)
	return _rotate_image_nearest(_floating_image, _floating_angle)


func _flip_selection(horizontal: bool) -> bool:
	if _has_floating_selection:
		var previous_image := get_image_copy()
		var flipped_image := _floating_image.duplicate()
		if horizontal:
			flipped_image.flip_x()
		else:
			flipped_image.flip_y()
		_set_floating_selection(flipped_image, _floating_rect)
		stroke_committed.emit(previous_image)
		selection_committed.emit(_selection_rect)
		queue_redraw()
		return true

	if not _has_selection:
		return false
	var clipped_rect := _clip_pixel_rect(_selection_rect)
	if clipped_rect.size.x <= 0 or clipped_rect.size.y <= 0:
		return false

	var previous_image := get_image_copy()
	var flipped_selection := _copy_image_rect(clipped_rect)
	if horizontal:
		flipped_selection.flip_x()
	else:
		flipped_selection.flip_y()
	_clear_pixels(clipped_rect)
	_blit_image_alpha(flipped_selection, clipped_rect.position)
	_refresh_texture()
	_selection_mask = null
	stroke_committed.emit(previous_image)
	selection_committed.emit(_selection_rect)
	return true


func _get_brush_rect(center: Vector2i) -> Rect2i:
	var size_pixels: int = maxi(1, brush_size)
	var offset: int = floori(float(size_pixels) * 0.5)
	return Rect2i(
		Vector2i(center.x - offset, center.y - offset),
		Vector2i(size_pixels, size_pixels)
	)


func _brush_circle_contains_pixel(center: Vector2i, pixel: Vector2i) -> bool:
	if brush_size <= 1:
		return pixel == center
	if brush_touch_pixels:
		return _brush_circle_touches_pixel(center, pixel)
	var radius := maxf(0.5, float(maxi(1, brush_size)) * 0.5)
	var pixel_center := Vector2(pixel) + Vector2(0.5, 0.5)
	var brush_center := Vector2(center) + Vector2(0.5, 0.5)
	return pixel_center.distance_to(brush_center) <= radius


func _brush_circle_touches_pixel(center: Vector2i, pixel: Vector2i) -> bool:
	var radius := maxf(0.5, float(maxi(1, brush_size)) * 0.5)
	var brush_center := Vector2(center) + Vector2(0.5, 0.5)
	return _distance_to_pixel_rect(brush_center, pixel) < radius


func _image_pixels_to_local_rect(pixel_rect: Rect2i) -> Rect2:
	var display_scale := _get_display_scale()
	return Rect2(
		_image_rect.position + Vector2(pixel_rect.position) * display_scale,
		Vector2(pixel_rect.size) * display_scale
	)


func _image_pixel_center_to_local(pixel: Vector2i) -> Vector2:
	var display_scale: float = _get_display_scale()
	return _image_rect.position + (Vector2(pixel) + Vector2(0.5, 0.5)) * display_scale


func _draw_pixel_grid(canvas_rect: Rect2) -> void:
	var display_scale := _get_display_scale()
	if display_scale <= 0.0:
		return

	var base_step := float(grid_size) * display_scale
	if base_step <= 0.0:
		return

	var skip := maxi(1, ceili(float(grid_min_cell_size) / base_step))
	var image_step := grid_size * skip
	var step := float(image_step) * display_scale
	if step < 1.0:
		return

	var line_color := grid_color
	var major_line_color := grid_color.lightened(0.35)
	major_line_color.a = minf(1.0, grid_color.a * 1.2)
	var width := 1.0
	var columns := int(ceil(float(_document_rect.size.x) / float(image_step)))
	var rows := int(ceil(float(_document_rect.size.y) / float(image_step)))
	var visible_rect := canvas_rect.intersection(_get_work_rect())
	if visible_rect.size.x <= 0.0 or visible_rect.size.y <= 0.0:
		return

	for x in range(columns + 1):
		var pixel_x := mini(x * image_step, _document_rect.size.x)
		var local_x := canvas_rect.position.x + float(pixel_x) * display_scale
		if local_x < visible_rect.position.x or local_x > visible_rect.end.x:
			continue
		var color := major_line_color if pixel_x % 8 == 0 else line_color
		draw_line(Vector2(local_x, visible_rect.position.y), Vector2(local_x, visible_rect.end.y), color, width)
	for y in range(rows + 1):
		var pixel_y := mini(y * image_step, _document_rect.size.y)
		var local_y := canvas_rect.position.y + float(pixel_y) * display_scale
		if local_y < visible_rect.position.y or local_y > visible_rect.end.y:
			continue
		var color := major_line_color if pixel_y % 8 == 0 else line_color
		draw_line(Vector2(visible_rect.position.x, local_y), Vector2(visible_rect.end.x, local_y), color, width)


func _draw_canvas_outline(canvas_rect: Rect2) -> void:
	var visible_rect := canvas_rect.intersection(_get_work_rect())
	if visible_rect.size.x <= 0.0 or visible_rect.size.y <= 0.0:
		return

	var color := Color(0.78, 0.78, 0.78)
	if canvas_rect.position.x >= 0.0 and canvas_rect.position.x <= size.x:
		draw_line(Vector2(canvas_rect.position.x, visible_rect.position.y), Vector2(canvas_rect.position.x, visible_rect.end.y), color, 2.0)
	if canvas_rect.end.x >= 0.0 and canvas_rect.end.x <= size.x:
		draw_line(Vector2(canvas_rect.end.x, visible_rect.position.y), Vector2(canvas_rect.end.x, visible_rect.end.y), color, 2.0)
	if canvas_rect.position.y >= 0.0 and canvas_rect.position.y <= size.y:
		draw_line(Vector2(visible_rect.position.x, canvas_rect.position.y), Vector2(visible_rect.end.x, canvas_rect.position.y), color, 2.0)
	if canvas_rect.end.y >= 0.0 and canvas_rect.end.y <= size.y:
		draw_line(Vector2(visible_rect.position.x, canvas_rect.end.y), Vector2(visible_rect.end.x, canvas_rect.end.y), color, 2.0)


func _get_image_rect() -> Rect2:
	return _get_image_rect_for_viewport(_get_drawable_viewport_size(), zoom_multiplier)


func _get_work_rect() -> Rect2:
	return Rect2(Vector2.ZERO, _get_drawable_viewport_size())


func _get_display_scale() -> float:
	if _image.get_width() <= 0:
		return 0.0
	return _image_rect.size.x / float(_image.get_width())


func _clear_image(color: Color) -> void:
	_image.fill(color)
	_refresh_texture()


func _clear_selection() -> void:
	_is_selecting = false
	_is_lasso_selecting = false
	_has_selection = false
	_selection_rect = Rect2i()
	_selection_mask = null
	_lasso_points.clear()


func _refresh_texture() -> void:
	# A separate pixel edit (cut/delete/paste/etc.) invalidates the captured base.
	# Gradient previews never enter this mutation path.
	if _gradient_base: cancel_gradient()
	if (
		_is_drawing
		and _display_region_compositor.is_valid()
		and _display_image_cache
		and _display_image_cache.get_size() == _image.get_size()
	):
		_live_composite_refresh_pending = not _live_composite_dirty_tiles.is_empty()
	else:
		_refresh_display_texture()
	image_changed.emit(_image)
	queue_redraw()


func _mark_live_composite_pixel_dirty(pixel: Vector2i) -> void:
	if not _is_drawing or not _display_region_compositor.is_valid():
		return
	var tile := Vector2i(
		floori(float(pixel.x) / float(LIVE_COMPOSITE_TILE_SIZE)),
		floori(float(pixel.y) / float(LIVE_COMPOSITE_TILE_SIZE))
	)
	_live_composite_dirty_tiles[tile] = true


func _mark_live_composite_rect_dirty(rect: Rect2i) -> void:
	if not _is_drawing or not _display_region_compositor.is_valid() or not rect.has_area():
		return
	var first_tile := Vector2i(
		floori(float(rect.position.x) / float(LIVE_COMPOSITE_TILE_SIZE)),
		floori(float(rect.position.y) / float(LIVE_COMPOSITE_TILE_SIZE))
	)
	var last_pixel := rect.end - Vector2i.ONE
	var last_tile := Vector2i(
		floori(float(last_pixel.x) / float(LIVE_COMPOSITE_TILE_SIZE)),
		floori(float(last_pixel.y) / float(LIVE_COMPOSITE_TILE_SIZE))
	)
	for tile_y in range(first_tile.y, last_tile.y + 1):
		for tile_x in range(first_tile.x, last_tile.x + 1):
			_live_composite_dirty_tiles[Vector2i(tile_x, tile_y)] = true


func _flush_live_composite_refresh() -> void:
	if not _live_composite_refresh_pending or _live_composite_dirty_tiles.is_empty():
		return
	if not _display_image_cache or _display_image_cache.get_size() != _image.get_size():
		_live_composite_dirty_tiles.clear()
		_live_composite_refresh_pending = false
		_refresh_display_texture()
		return
	for tile_value in _live_composite_dirty_tiles.keys():
		var tile: Vector2i = tile_value
		var region := Rect2i(
			tile * LIVE_COMPOSITE_TILE_SIZE,
			Vector2i(LIVE_COMPOSITE_TILE_SIZE, LIVE_COMPOSITE_TILE_SIZE)
		).intersection(Rect2i(Vector2i.ZERO, _image.get_size()))
		if not region.has_area():
			continue
		var composed: Variant = _display_region_compositor.call(region, _image)
		if not composed is Image or composed.is_empty() or composed.get_size() != region.size:
			continue
		_display_image_cache.blit_rect(composed, Rect2i(Vector2i.ZERO, region.size), region.position)
	_live_composite_dirty_tiles.clear()
	_live_composite_refresh_pending = false
	if _texture and _texture.get_width() == _display_image_cache.get_width() and _texture.get_height() == _display_image_cache.get_height():
		_texture.update(_display_image_cache)
	else:
		_texture = ImageTexture.create_from_image(_display_image_cache)
	queue_redraw()


func _refresh_display_texture() -> void:
	_live_composite_dirty_tiles.clear()
	_live_composite_refresh_pending = false
	var display_image := _make_display_image(_image)
	_display_image_cache = display_image
	if (
		_texture
		and _texture.get_width() == display_image.get_width()
		and _texture.get_height() == display_image.get_height()
	):
		_texture.update(display_image)
	else:
		_texture = ImageTexture.create_from_image(display_image)


func _make_display_image(editable_image: Image) -> Image:
	if not _display_compositor.is_valid():
		return editable_image
	var composed: Variant = _display_compositor.call(editable_image)
	if not composed is Image or composed.is_empty() or composed.get_size() != editable_image.get_size():
		return editable_image
	if not composed.has_mipmaps() and composed.get_format() == Image.FORMAT_RGBA8:
		return composed
	var display_image: Image = composed.duplicate()
	if display_image.has_mipmaps():
		display_image.clear_mipmaps()
	if display_image.get_format() != Image.FORMAT_RGBA8:
		display_image.convert(Image.FORMAT_RGBA8)
	return display_image


func release_pointer_input() -> void:
	_pointer_input_suspended = true
	_set_canvas_mouse_hidden(false)
	_is_panning = false
	_canvas_scrollbar_dragging = false
	_gradient_drag_handle = -1
	_gradient_drag_stop = -1
	_text_drag_mode = TextDragMode.NONE
	_is_selecting = false
	_is_lasso_selecting = false
	if _is_transforming_selection: _cancel_selection_transform()
	# Finish an ordinary stroke at its last accepted position. Never keep
	# drawing after a modal consumes its mouse-up; keep editable drafts intact.
	_end_stroke()
	_clear_preview()
	mouse_default_cursor_shape = _get_base_cursor_shape()

func _set_canvas_mouse_hidden(hidden: bool) -> void:
	if hidden:
		if _pointer_input_suspended or PointerInput.is_blocked(self): return
		if _mouse_hidden_by_canvas:
			return
		# Captured/hidden modes may belong to Godot's editor or another preview.
		# Saving one here can reinstate its stale capture after an import dialog.
		if Input.mouse_mode not in [Input.MOUSE_MODE_VISIBLE, Input.MOUSE_MODE_CONFINED]: return
		_previous_mouse_mode = Input.mouse_mode
		Input.mouse_mode = PointerInput.hidden_mode(_previous_mouse_mode)
		_mouse_hidden_by_canvas = true
		return

	if not _mouse_hidden_by_canvas:
		return
	if Input.mouse_mode == PointerInput.hidden_mode(_previous_mouse_mode):
		Input.mouse_mode = PointerInput.visible_mode(_previous_mouse_mode)
	_mouse_hidden_by_canvas = false


func _update_canvas_mouse_visibility() -> void:
	_set_canvas_mouse_hidden(not is_material_loading() and _has_preview and (_uses_brush_hover_preview() or _is_shape_previewing))


func _zoom_at_position(new_zoom: float, local_position: Vector2) -> void:
	var old_rect := _get_image_rect()
	var old_scale := old_rect.size.x / float(_image.get_width()) if _image.get_width() > 0 else 0.0
	var workspace_anchor := (
		(local_position - old_rect.position) / old_scale
		if old_scale > 0.0
		else Vector2(_document_rect.get_center())
	)
	var previous_zoom := zoom_multiplier
	zoom_multiplier = new_zoom
	if is_equal_approx(previous_zoom, zoom_multiplier):
		return
	var viewport_size := _get_drawable_viewport_size()
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		queue_redraw()
		return
	var unpanned_rect := _get_image_rect_for_viewport(viewport_size, zoom_multiplier, Vector2.ZERO)
	var new_scale := unpanned_rect.size.x / float(_image.get_width()) if _image.get_width() > 0 else 0.0
	_pan_offset = local_position - unpanned_rect.position - workspace_anchor * new_scale
	_clamp_pan_offset()
	queue_redraw()


func _on_drawable_viewport_resized() -> void:
	var viewport_size := _get_drawable_viewport_size()
	if viewport_size.is_equal_approx(_last_viewport_size):
		return
	var previous_viewport_size := _last_viewport_size
	_last_viewport_size = viewport_size
	_clamp_zoom_after_viewport_resize(previous_viewport_size, viewport_size)


func _clamp_zoom_after_viewport_resize(
	previous_viewport_size: Vector2,
	viewport_size: Vector2
) -> void:
	var previous_zoom := zoom_multiplier
	var target_zoom := previous_zoom
	var workspace_anchor := Vector2(_document_rect.get_center())
	if previous_viewport_size.x > 0.0 and previous_viewport_size.y > 0.0:
		var old_rect := _get_image_rect_for_viewport(previous_viewport_size, previous_zoom)
		if old_rect.size.x > 0.0 and old_rect.size.y > 0.0:
			var old_scale := old_rect.size.x / float(_image.get_width()) if _image.get_width() > 0 else 0.0
			if old_scale > 0.0:
				workspace_anchor = (previous_viewport_size * 0.5 - old_rect.position) / old_scale
		var previous_fit_scale := _get_fit_scale_for_viewport(previous_viewport_size)
		var new_fit_scale := _get_fit_scale_for_viewport(viewport_size)
		if previous_fit_scale > 0.0 and new_fit_scale > 0.0:
			target_zoom = previous_fit_scale * previous_zoom / new_fit_scale

	zoom_multiplier = target_zoom
	var zoom_changed := not is_equal_approx(previous_zoom, zoom_multiplier)
	if zoom_changed:
		var new_rect := _get_image_rect_for_viewport(viewport_size, zoom_multiplier, Vector2.ZERO)
		var new_scale := new_rect.size.x / float(_image.get_width()) if _image.get_width() > 0 else 0.0
		_pan_offset = viewport_size * 0.5 - new_rect.position - workspace_anchor * new_scale
	_clamp_pan_offset()
	queue_redraw()
	# The maximum changes even when the current zoom does not, so refresh
	# readouts and zoom-in availability after every drawable viewport resize.
	if not zoom_changed:
		view_changed.emit(get_zoom_percent())


func _get_image_rect_for_viewport(
	viewport_size: Vector2,
	zoom: float,
	pan := _pan_offset
) -> Rect2:
	var image_size := Vector2(_image.get_width(), _image.get_height())
	var document_size := Vector2(_document_rect.size)
	var available := viewport_size - Vector2(16, 16)
	if (
		image_size.x <= 0.0
		or image_size.y <= 0.0
		or document_size.x <= 0.0
		or document_size.y <= 0.0
		or available.x <= 0.0
		or available.y <= 0.0
	):
		return Rect2()
	# Fit and center the fixed document/export frame, not the selected layer's
	# potentially larger workspace. This keeps the canvas stationary when layer
	# selection changes while still drawing out-of-frame layer pixels around it.
	var scale := minf(available.x / document_size.x, available.y / document_size.y) * zoom
	var document_display_size := document_size * scale
	var document_position := (viewport_size - document_display_size) * 0.5 + pan
	var image_position := document_position - Vector2(_document_rect.position) * scale
	return Rect2(image_position, image_size * scale)


func _get_fit_scale_for_viewport(viewport_size: Vector2) -> float:
	var document_size := Vector2(_document_rect.size)
	var available := viewport_size - Vector2(16, 16)
	if document_size.x <= 0.0 or document_size.y <= 0.0 or available.x <= 0.0 or available.y <= 0.0:
		return 0.0
	return minf(available.x / document_size.x, available.y / document_size.y)


func _get_max_pixel_scale(viewport_size: Vector2) -> float:
	return maxf(0.0, minf(viewport_size.x, viewport_size.y) * MAX_PIXEL_VIEWPORT_FRACTION)


func _get_drawable_viewport_size() -> Vector2:
	var viewport_size := size
	var canvas_host := get_parent() as Control
	if canvas_host:
		viewport_size = viewport_size.min(canvas_host.size)
	return viewport_size.max(Vector2.ZERO)


func _clamp_pan_offset() -> void:
	var limits := _get_canvas_pan_limits()
	if limits.is_empty():
		_pan_offset = Vector2.ZERO
		_update_text_editor_rect()
		_update_canvas_scrollbars()
		return
	var minimum_pan: Vector2 = limits["minimum"]
	var maximum_pan: Vector2 = limits["maximum"]
	_pan_offset = _pan_offset.clamp(minimum_pan, maximum_pan)
	_update_text_editor_rect()
	_update_canvas_scrollbars()


func _get_canvas_pan_limits() -> Dictionary:
	var document_size := Vector2(_document_rect.size)
	var viewport_size := _get_drawable_viewport_size()
	var available := viewport_size - Vector2(16, 16)
	if document_size.x <= 0.0 or document_size.y <= 0.0 or available.x <= 0.0 or available.y <= 0.0:
		return {}
	var fit_scale := minf(available.x / document_size.x, available.y / document_size.y)
	var display_size := document_size * fit_scale * zoom_multiplier
	var centered_position := (viewport_size - display_size) * 0.5
	var margin := Vector2(8.0, 8.0)
	var minimum_pan := Vector2.ZERO
	var maximum_pan := Vector2.ZERO
	for axis in range(2):
		var near_bound: float = margin[axis] - centered_position[axis]
		var far_bound: float = viewport_size[axis] - margin[axis] - display_size[axis] - centered_position[axis]
		minimum_pan[axis] = minf(near_bound, far_bound)
		maximum_pan[axis] = maxf(near_bound, far_bound)
	return {
		"minimum": minimum_pan,
		"maximum": maximum_pan,
		"available": available,
		"display_size": display_size,
	}
