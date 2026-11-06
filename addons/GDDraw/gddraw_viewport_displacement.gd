@tool
extends Node
## Owns only the render overrides on a private GDDraw mesh. CPU paint geometry
## and the StandardMaterial used for UV mapping/export stay untouched.
const Adapter := preload("res://addons/GDDraw/gddraw_material_displacement.gd")
const Edges := preload("res://addons/GDDraw/gddraw_displacement_edges.gd")
const UNPROTECTED_RIG_MESSAGE := "Height displacement can separate faces on this rigged mesh at hard edges or UV seams. GDDraw cannot currently prepare Preserve edges for rigged meshes. Disable displacement for this surface to keep painting with its height maps retained."
var enabled := true
var source: StandardMaterial3D
var preview: MeshInstance3D
var slots: PackedInt32Array
var _shader: ShaderMaterial
var _queued := false
var _original_margin := 0.0
var _original_mesh: Mesh
var _prepared_mesh: Mesh
var _preparation_attempted := false
var preparation_error := ""
var preparation_block_reason := ""

func configure(mesh: MeshInstance3D, material: StandardMaterial3D, surface_slots: PackedInt32Array, show_displacement: bool) -> void:
	if source and source.changed.is_connected(_schedule): source.changed.disconnect(_schedule)
	if _original_mesh and _original_mesh.changed.is_connected(_mesh_changed): _original_mesh.changed.disconnect(_mesh_changed)
	preview = mesh
	source = material
	slots = surface_slots
	enabled = show_displacement
	_original_margin = mesh.extra_cull_margin
	_original_mesh = mesh.mesh
	_prepared_mesh = null
	_preparation_attempted = false
	preparation_error = ""
	if _original_mesh and not _original_mesh.changed.is_connected(_mesh_changed): _original_mesh.changed.connect(_mesh_changed)
	source.changed.connect(_schedule)
	refresh()

func set_enabled(value: bool) -> void:
	enabled = value
	refresh()

func _schedule() -> void:
	if _queued: return
	_queued = true
	refresh.call_deferred()

func refresh() -> void:
	_queued = false
	if not is_instance_valid(preview) or not source: return
	var displayed: Material = source
	var settings := Adapter.settings(source)
	var available: bool = not settings.is_empty() and Adapter.HeightMap.has_height(source) and not source.get_meta(Adapter.DISABLED, false) and not source.uv1_triplanar and source.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED
	preview.extra_cull_margin = _original_margin
	var displayed_mesh := _original_mesh
	if enabled and available:
		if not _shader: _shader = Adapter.create(source)
		else: Adapter.update(_shader, source)
		# Match the saved material exactly; height alone only enables parallax.
		var amount: float = settings.amount
		if settings.get("preserve_edges", false):
			if not _preparation_attempted:
				_preparation_attempted = true
				var prepared := _prepare_mesh_edges()
				if prepared.ok: _prepared_mesh = prepared.mesh
				else: preparation_error = prepared.message
			if _prepared_mesh: displayed_mesh = _prepared_mesh
		if settings.get("preserve_edges", false) and not _prepared_mesh: amount = 0.0
		_shader.set_shader_parameter("amount", amount)
		_shader.set_shader_parameter("midlevel", settings.get("midlevel", 1.0))
		preview.extra_cull_margin = maxf(_original_margin, amount)
		displayed = _shader
	if preview.mesh != displayed_mesh: preview.mesh = displayed_mesh
	for slot in slots:
		if slot >= 0 and slot < preview.mesh.get_surface_count():
			if preview.get_surface_override_material(slot) != displayed: preview.set_surface_override_material(slot, displayed)

func _prepare_mesh_edges() -> Dictionary:
	if not preparation_block_reason.is_empty(): return {"ok": false, "message": preparation_block_reason}
	return Edges.prepare(_original_mesh)

func preparation_status(selected_settings: Dictionary = {}) -> Dictionary:
	if source and source.get_meta(Adapter.DISABLED, false):
		return {"label": "Displacement disabled", "message": "Displacement is disabled for this painted surface, including its saved material. Height maps and previous settings are retained. Re-enable it here when wanted; rigged meshes still cannot use Preserve edges. Save the material and layered document to retain this change."}
	var settings := Adapter.settings(source) if Adapter.HeightMap.has_height(source) else {}
	if settings.is_empty(): settings = selected_settings
	if settings.is_empty(): return {"label": "", "message": ""}
	if not preparation_block_reason.is_empty():
		# A known capability limit is relevant only when the material requests it.
		# Keep this independent of the display toggle: saving still uses the material.
		if not settings.get("preserve_edges", false):
			return {"label": "Unprotected displacement", "message": UNPROTECTED_RIG_MESSAGE}
		return {"label": "Protected displacement unavailable", "message": preparation_block_reason}
	if not settings.get("preserve_edges", false): return {"label": "", "message": ""}
	if not preparation_error.is_empty():
		return {"label": "Preparation failed", "message": preparation_error + " Displacement with Preserve edges is suppressed in this preview."}
	if Edges.prepared(_original_mesh):
		return {"label": "Prepared", "message": "The current mesh contains edge-protection data. Save the Godot scene to retain preparation. Preserve edges protects boundaries, not interior deformation; enough subdivisions are still needed for detail."}
	if _prepared_mesh:
		return {"label": "Preview prepared only", "message": "Edge protection is available on GDDraw's private preview copy. The scene mesh is still unprepared. Use Prepare current object to prepare it and optionally add subdivisions, then save the scene."}
	return {"label": "Preparation required", "message": "The current mesh has no edge-protection data. Use Prepare current object before relying on Preserve edges. Turning protection off allows ordinary displacement and can separate faces at hard edges or UV seams."}

func _mesh_changed() -> void:
	_prepared_mesh = null
	_preparation_attempted = false
	preparation_error = ""
	_schedule()

func _exit_tree() -> void:
	if source and source.changed.is_connected(_schedule): source.changed.disconnect(_schedule)
	if _original_mesh and _original_mesh.changed.is_connected(_mesh_changed): _original_mesh.changed.disconnect(_mesh_changed)

func _enter_tree() -> void:
	if source and not source.changed.is_connected(_schedule): source.changed.connect(_schedule)
	if _original_mesh and not _original_mesh.changed.is_connected(_mesh_changed): _original_mesh.changed.connect(_mesh_changed)
