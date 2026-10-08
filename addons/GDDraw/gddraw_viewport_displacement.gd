@tool
extends Node
## Owns only the render overrides on a private GDDraw mesh. CPU paint geometry
## and the StandardMaterial used for UV mapping/export stay untouched.
const Adapter := preload("res://addons/GDDraw/gddraw_material_displacement.gd")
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
	var available := source.heightmap_enabled and source.heightmap_texture != null and not source.uv1_triplanar and source.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED
	preview.extra_cull_margin = _original_margin
	var displayed_mesh := _original_mesh
	if enabled and available:
		if not _shader: _shader = Adapter.create(source)
		else: Adapter.update(_shader, source)
		# Match the library sphere's depth relative to object size. No subdivision
		# or readback of full-resolution textures is needed for display updates.
		var amount := preview.mesh.get_aabb().get_longest_axis_size() * 0.2
		var settings := Adapter.settings(source)
		if settings.get("preserve_edges", false):
			if not _preparation_attempted:
				_preparation_attempted = true
				var prepared := _prepare_mesh_edges()
				if prepared.ok: _prepared_mesh = prepared.mesh
			if _prepared_mesh: displayed_mesh = _prepared_mesh
		if not settings.is_empty(): amount = settings.amount
		_shader.set_shader_parameter("amount", amount)
		_shader.set_shader_parameter("midlevel", settings.get("midlevel", 1.0))
		preview.extra_cull_margin = maxf(_original_margin, amount)
		displayed = _shader
	if preview.mesh != displayed_mesh: preview.mesh = displayed_mesh
	for slot in slots:
		if slot >= 0 and slot < preview.mesh.get_surface_count():
			if preview.get_surface_override_material(slot) != displayed: preview.set_surface_override_material(slot, displayed)

func _prepare_mesh_edges() -> Dictionary:
	return preload("res://addons/GDDraw/gddraw_displacement_edges.gd").prepare(_original_mesh)

func _mesh_changed() -> void:
	_prepared_mesh = null
	_preparation_attempted = false
	_schedule()

func _exit_tree() -> void:
	if source and source.changed.is_connected(_schedule): source.changed.disconnect(_schedule)
	if _original_mesh and _original_mesh.changed.is_connected(_mesh_changed): _original_mesh.changed.disconnect(_mesh_changed)

func _enter_tree() -> void:
	if source and not source.changed.is_connected(_schedule): source.changed.connect(_schedule)
	if _original_mesh and not _original_mesh.changed.is_connected(_mesh_changed): _original_mesh.changed.connect(_mesh_changed)
