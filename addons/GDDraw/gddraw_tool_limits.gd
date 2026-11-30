@tool
extends RefCounted
## Editing preferences are separate from the fixed bounds used by stored data.
const BRUSH := &"brush"
const TEXT := &"text"
const DISPLACEMENT := &"displacement"
const MAX_BRUSH_SIZE := 1024
const MAX_TEXT_SIZE := 1024
const MAX_DISPLACEMENT := 10.0
const DEFAULTS := {BRUSH: 256.0, TEXT: 256.0, DISPLACEMENT: 1.0}
const CEILINGS := {BRUSH: float(MAX_BRUSH_SIZE), TEXT: float(MAX_TEXT_SIZE), DISPLACEMENT: MAX_DISPLACEMENT}
var _values := DEFAULTS.duplicate()
var _settings: Object

func load_settings(settings: Object) -> void:
	_settings = settings
	for kind in DEFAULTS:
		var stored: Variant = settings.get_project_metadata("GDDraw", "tool_limit_" + str(kind), DEFAULTS[kind]) if settings else DEFAULTS[kind]
		_values[kind] = sanitize(kind, stored)

func value(kind: StringName) -> float:
	return _values[kind]

func set_limit(kind: StringName, requested: Variant) -> void:
	_values[kind] = sanitize(kind, requested)
	if is_instance_valid(_settings):
		_settings.set_project_metadata("GDDraw", "tool_limit_" + str(kind), _values[kind])

static func sanitize(kind: StringName, requested: Variant) -> float:
	if not (requested is float or requested is int) or not is_finite(float(requested)): return DEFAULTS[kind]
	var lower := 0.01 if kind == DISPLACEMENT else 1.0
	var result := clampf(float(requested), lower, CEILINGS[kind])
	return result if kind == DISPLACEMENT else floorf(result)

static func apply_field(field: Range, preferred: float, ceiling: float, current: float) -> void:
	# A loaded value may exceed this user's preference. Show it faithfully and
	# let the range shrink back as the user lowers it; never emit an artwork edit.
	var preserved := clampf(current, field.min_value, ceiling)
	var blocked := field.is_blocking_signals()
	field.set_block_signals(true)
	field.max_value = maxf(preferred, preserved)
	field.value = preserved
	field.set_block_signals(blocked)
