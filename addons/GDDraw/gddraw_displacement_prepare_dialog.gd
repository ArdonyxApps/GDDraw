@tool
extends ConfirmationDialog
const Subdivision := preload("res://addons/GDDraw/gddraw_displacement_subdivision.gd")
signal preparation_requested(captured: Dictionary, subdivisions: Array)
var density := OptionButton.new()
var estimate := Label.new()
var captured := {}
var _snapshots: Array[Dictionary] = []
var _results: Array = []
var _thread: Thread
var _requested := 0
var _running := 0
var _original_triangles := 0
var _snapshot_error := ""
var _invalidated := false

func configure(data: Dictionary, subdivide := false) -> void:
	captured = data
	title = "Prepare displacement edges"
	ok_button_text = "Prepare"
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 12)
	layout.custom_minimum_size.x = 520
	layout.size.x = 520
	add_child(layout)
	var object_label := Label.new()
	object_label.text = "Object: " + ", ".join(PackedStringArray(data.changes.map(func(change): return str(change.node.name))))
	object_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(object_label)
	var row := HBoxContainer.new()
	layout.add_child(row)
	var label := Label.new()
	label.text = "Subdivision:"
	row.add_child(label)
	row.add_child(density)
	density.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	density.add_item("Keep current geometry", 0)
	density.add_item("Low — 16 divisions", 16)
	density.add_item("Medium — 32 divisions", 32)
	density.add_item("High — 64 divisions", 64)
	density.add_item("Very high — 128 divisions", 128)
	layout.add_child(estimate)
	estimate.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	estimate.custom_minimum_size.x = 520
	estimate.size.x = 520
	var description := Label.new()
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.custom_minimum_size.x = 520
	description.size.x = 520
	description.text = "Adds surface divisions while keeping the original shape and sharp corners. Density is measured along each mesh's longest dimension."
	density.tooltip_text = "Subdivision adds vertices for displacement; it does not smooth a low-poly silhouette or simplify existing geometry."
	layout.add_child(description)
	var notice := Label.new()
	notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notice.custom_minimum_size.x = 520
	notice.size.x = 520
	notice.text = "Creates undoable mesh copies. Save the scene to retain them. Collision shapes stay unchanged."
	if data.bakes > 0:
		notice.text += "\n\nSelected CSG roots become static copies; editable originals are hidden and retain their collisions. Future CSG edits will not update the copies."
	layout.add_child(notice)
	for change in data.changes:
		var mesh: Mesh = change.before
		if not mesh.changed.is_connected(_source_changed): mesh.changed.connect(_source_changed)
		for s in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(s)
			_original_triangles += (arrays[Mesh.ARRAY_INDEX].size() if arrays[Mesh.ARRAY_INDEX] != null and not arrays[Mesh.ARRAY_INDEX].is_empty() else arrays[Mesh.ARRAY_VERTEX].size()) / 3
	density.item_selected.connect(func(index: int):
		_requested = density.get_item_id(index)
		_results = []
		_refresh())
	confirmed.connect(func():
		preparation_requested.emit(captured, _results)
		queue_free())
	canceled.connect(queue_free)
	if subdivide:
		density.select(1)
		_requested = density.get_item_id(1)
	_refresh()

func _refresh() -> void:
	if _invalidated: return
	get_ok_button().disabled = _requested != 0
	if _requested == 0:
		estimate.text = "Triangles: %s (unchanged)" % _original_triangles
		return
	estimate.text = "Calculating triangle count…"
	if _thread: return
	if _snapshots.is_empty() and _snapshot_error.is_empty():
		for change in captured.changes:
			var snapshot := Subdivision.snapshot(change.before)
			if not snapshot.ok:
				_snapshot_error = str(change.node.name) + ": " + snapshot.message
				break
			_snapshots.append(snapshot)
	if not _snapshot_error.is_empty():
		estimate.text = _snapshot_error
		return
	_running = _requested
	_thread = Thread.new()
	var error := _thread.start(_compute.bind(_snapshots, _running))
	if error != OK:
		_thread = null
		estimate.text = "Could not start subdivision. Choose Keep current or try again."

static func _compute(snapshots: Array[Dictionary], divisions: int) -> Dictionary:
	var results: Array = []
	var count := 0
	for snapshot in snapshots:
		var result := Subdivision.compute(snapshot, divisions, Subdivision.TRIANGLE_LIMIT - count)
		if not result.ok: return result
		count += result.triangles
		results.append(result)
	return {"ok": true, "results": results, "triangles": count}

func _process(_delta: float) -> void:
	if not _thread or _thread.is_alive(): return
	var result: Dictionary = _thread.wait_to_finish()
	_thread = null
	if _invalidated: return
	if _requested != _running:
		_refresh()
		return
	if not result.ok:
		estimate.text = result.message
		return
	_results = result.results
	estimate.text = "Triangles: %s → %s / %s maximum" % [_original_triangles, result.triangles, Subdivision.TRIANGLE_LIMIT]
	get_ok_button().disabled = false

func _source_changed() -> void:
	_invalidated = true
	captured.source_changed = true
	get_ok_button().disabled = true
	estimate.text = "The source mesh changed. Close this dialog and prepare it again."

func _exit_tree() -> void:
	if _thread:
		_thread.wait_to_finish()
		_thread = null
	for change in captured.get("changes", []):
		if change.before.changed.is_connected(_source_changed): change.before.changed.disconnect(_source_changed)
