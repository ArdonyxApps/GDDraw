@tool
class_name GDDrawLayerNode
extends RefCounted

const MaterialPayload := preload("res://addons/GDDraw/gddraw_material_layer.gd")

enum Kind {
	PAINT,
	GROUP,
	GRADIENT,
	TEXT,
	MATERIAL,
}

var id := ""
var kind := Kind.PAINT
var name := "Layer"
var visible := true
var opacity := 1.0
var locked := false
## Document-space position of the paint image's top-left pixel. Paint layers
## may extend beyond their paint target's fixed canvas/export bounds.
var origin := Vector2i.ZERO
var image: Image
var eraser_source: Image
var children: Array = []
## Imported opaque scene tint is applied after compositing this group's children.
var albedo_tint := Color.WHITE
var albedo_opaque := false
var text_recipe: Dictionary = {}
var text_mask: Image
var gradient_recipe: Dictionary = {}
var gradient_mask: Image
var material_payload: MaterialPayload

func is_material_layer() -> bool:
	return kind == Kind.MATERIAL

func is_text_layer() -> bool:
	return kind == Kind.TEXT

func is_editable_layer() -> bool:
	return kind in [Kind.GRADIENT, Kind.TEXT, Kind.MATERIAL]

func is_gradient_layer() -> bool:
	return kind == Kind.GRADIENT

func rasterize() -> void:
	if is_material_layer(): return # Albedo-only rasterization would lose channels.
	if not is_editable_layer(): return
	kind = Kind.PAINT
	text_recipe = {}
	text_mask = null
	gradient_recipe = {}
	gradient_mask = null


func is_paint_layer() -> bool:
	return kind in [Kind.PAINT, Kind.GRADIENT, Kind.TEXT, Kind.MATERIAL]


func is_group() -> bool:
	return kind == Kind.GROUP


func capture_state() -> Dictionary:
	var child_states: Array[Dictionary] = []
	for child in children:
		if child and child.has_method("capture_state"):
			child_states.push_back(child.capture_state())
	return {
		"id": id,
		"kind": kind,
		"material": material_payload.capture_state() if material_payload else {},
		"text_recipe": text_recipe.duplicate(true),
		"text_mask": text_mask.duplicate() if text_mask else null,
		"gradient_recipe": gradient_recipe.duplicate(true),
		"gradient_mask": gradient_mask.duplicate() if gradient_mask else null,
		"name": name,
		"visible": visible,
		"opacity": opacity,
		"locked": locked,
		"origin": origin,
		"image": image.duplicate() if image and not is_material_layer() else null,
		"eraser_source": eraser_source.duplicate() if eraser_source and not is_material_layer() else null,
		"children": child_states,
		"albedo_tint": albedo_tint,
		"albedo_opaque": albedo_opaque,
	}


func capture_history_state(
	image_override_id := "",
	image_override: Image = null,
	origin_override = null,
	eraser_override: Image = null
) -> Dictionary:
	var child_states: Array[Dictionary] = []
	for child in children:
		if child and child.has_method("capture_history_state"):
			child_states.push_back(child.capture_history_state(
				image_override_id,
				image_override,
				origin_override,
				eraser_override
			))
	var uses_override := is_paint_layer() and not is_material_layer() and id == image_override_id and image_override != null
	return {
		"id": id,
		"kind": kind,
		"material": material_payload.capture_state() if material_payload else {},
		"text_recipe": text_recipe.duplicate(true),
		"text_mask": text_mask.duplicate() if text_mask else null,
		"gradient_recipe": gradient_recipe.duplicate(true),
		"gradient_mask": gradient_mask.duplicate() if gradient_mask else null,
		"name": name,
		"visible": visible,
		"opacity": opacity,
		"locked": locked,
		"origin": origin_override if uses_override and origin_override != null else origin,
		# The stroke-start image is already an owned copy. Other editable images
		# need one snapshot because later layer edits mutate them in place.
		"image": null if is_material_layer() else (image_override if uses_override else (image.duplicate() if image else null)),
		# Eraser sources are immutable after creation; resize/move operations replace
		# the Image object instead of modifying it, so history can safely share them.
		"eraser_source": null if is_material_layer() else (eraser_override if uses_override and eraser_override else eraser_source),
		"children": child_states,
		"albedo_tint": albedo_tint,
		"albedo_opaque": albedo_opaque,
	}


func restore_state(state: Dictionary) -> void:
	id = str(state.get("id", ""))
	kind = int(state.get("kind", Kind.PAINT))
	material_payload = MaterialPayload.from_state(state.get("material", {})) if kind == Kind.MATERIAL else null
	text_recipe = state.get("text_recipe", {}).duplicate(true)
	var saved_text_mask: Image = state.get("text_mask")
	text_mask = saved_text_mask.duplicate() if saved_text_mask else null
	gradient_recipe = state.get("gradient_recipe", {}).duplicate(true)
	var mask: Image = state.get("gradient_mask")
	gradient_mask = mask.duplicate() if mask else null
	name = str(state.get("name", "Layer"))
	visible = bool(state.get("visible", true))
	opacity = clampf(float(state.get("opacity", 1.0)), 0.0, 1.0)
	locked = bool(state.get("locked", false))
	albedo_tint = state.get("albedo_tint", Color.WHITE)
	albedo_opaque = state.get("albedo_opaque", false)
	origin = state.get("origin", Vector2i.ZERO)
	var state_image: Image = state.get("image", null)
	image = state_image.duplicate() if state_image else null
	var state_eraser_source: Image = state.get("eraser_source", null)
	eraser_source = state_eraser_source.duplicate() if state_eraser_source else null
	children.clear()
	if kind != Kind.GROUP:
		return
	for child_state in state.get("children", []):
		if not child_state is Dictionary:
			continue
		var child := GDDrawLayerNode.new()
		child.restore_state(child_state)
		children.push_back(child)
