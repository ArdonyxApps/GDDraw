extends SceneTree

const Source := preload("res://addons/GDDraw/gddraw_material_source.gd")
const Payload := preload("res://addons/GDDraw/gddraw_material_layer.gd")
const Session := preload("res://addons/GDDraw/gddraw_layer_session.gd")
const Document := preload("res://addons/GDDraw/gddraw_layer_document.gd")
const History := preload("res://addons/GDDraw/gddraw_history.gd")

var assertions := 0
var failures := 0
var temporary_paths: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, message: String) -> void:
	assertions += 1
	if not condition:
		failures += 1
		push_error(message)


func solid(size: Vector2i, color: Color, format := Image.FORMAT_RGBA8) -> Image:
	var image := Image.create_empty(size.x, size.y, false, format)
	image.fill(color)
	return image


func make_session():
	var session := Session.new()
	session.initialize_2d(Vector2i(8, 6))
	return session


func payload():
	var roughness := solid(Vector2i(2, 3), Color(0.2, 0, 0), Image.FORMAT_R8)
	roughness.set_pixel(1, 2, Color.WHITE)
	var source = Source.create(Color.RED, 0.4, 0.8, {"roughness": roughness})
	var mask := solid(Vector2i(8, 6), Color(0.5, 0, 0), Image.FORMAT_R8)
	mask.set_pixel(0, 0, Color.BLACK)
	var layer = Payload.create(source, mask)
	layer.name = "Copper"
	layer.uv_scale = Vector2(2, -1)
	layer.uv_offset = Vector2(-0.25, 0.5)
	return layer


func _run() -> void:
	round_trip_and_sharing()
	history_and_dirty_state()
	operation_guards()
	malformed_documents()
	legacy_versions()
	if "--dock" in OS.get_cmdline_user_args():
		await dock_workflow()
	for path in temporary_paths:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("Material persistence: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)


func path_for_test() -> String:
	var path := "res://.material-test-%d-%d.gddraw" % [Time.get_ticks_usec(), temporary_paths.size()]
	temporary_paths.append(path)
	return path


func round_trip_and_sharing() -> void:
	var session = make_session()
	var target = session.get_active_target()
	var group: String = target.add_group("Surface")
	var material = payload()
	var first: String = target.add_material_layer(material, group)
	var second: String = target.add_material_layer(material, group)
	check(not first.is_empty() and not second.is_empty(), "material nodes enter a real target")
	target.set_node_opacity(first, 0.35)
	target.set_node_locked(second, true)
	target.set_node_opacity(group, 0.6)
	target.channel_defaults = {"roughness": 0.6, "metallic": 0.2, "ao": 1.0}
	var other_group: String = session.add_object_group("Another object")
	var other_target = session.create_target(other_group, target.size)
	other_target.add_material_layer(material)
	var expected: Dictionary = target.composite_channels()
	check(expected.albedo.get_data() == target.composite().get_data(), "legacy display cache matches material albedo composition")
	var build: Dictionary = Document._build_archive(session)
	check(build.ok, "format-six archive builds")
	var assets := 0
	for entry in build.files:
		if str(entry).begins_with("materials/images/"): assets += 1
	check(assets == 2, "shared coverage and map bytes are stored once")
	var manifest: Dictionary = JSON.parse_string(build.files[Document.MANIFEST_PATH].get_string_from_utf8())
	check(manifest.format_version == 8, "archive declares format eight")
	var legacy_files: Dictionary = build.files.duplicate(true)
	manifest.format_version = 5
	legacy_files[Document.MANIFEST_PATH] = JSON.stringify(manifest).to_utf8_buffer()
	var legacy_session = make_session()
	check(Document.load_into_session(write_archive(legacy_files), legacy_session).ok, "format-five material artwork remains readable")
	check(legacy_session.get_active_target().composite_channels().metallic.get_data() == expected.metallic.get_data(), "format-five material channels retain exact bytes")
	var destination := path_for_test()
	check(Document.save_session(session, destination).ok and not session.is_layered_dirty(), "successful save advances complete document baseline")
	var reopened = make_session()
	check(Document.load_into_session(destination, reopened).ok, "layered material document reopens without library resources")
	var restored = reopened.get_active_target()
	var actual: Dictionary = restored.composite_channels()
	for channel in Source.CHANNELS:
		check(actual[channel].get_data() == expected[channel].get_data(), "round-trip exact channel: %s" % channel)
	check(not reopened.is_layered_dirty(), "reopened material document is clean")
	check(restored.find_node(first).is_material_layer() and restored.find_node(first).name == "Copper", "material kind and label survive")
	check(restored.find_node(second).locked and restored.find_node(group).opacity == 0.6, "hierarchy properties survive")
	check(restored.find_node(first).material_payload.get_source() == restored.find_node(second).material_payload.get_source(), "decoded immutable sources are shared")
	check(reopened.paint_targets[1].get_selected_layer().material_payload.get_source() == restored.find_node(first).material_payload.get_source(), "sources also share across targets")
	check(restored.find_node(first).material_payload.get_fingerprint() == target.find_node(first).material_payload.get_fingerprint(), "source, mask and placement fingerprint survives")
	check(restored.selected_layer_id == target.selected_layer_id and restored.channel_defaults == target.channel_defaults, "selection and target defaults survive")
	check(restored.duplicate_node(group).is_empty(), "locked descendants prevent duplication")
	restored.set_node_locked(second, false)
	var duplicate_id: String = restored.duplicate_node(group)
	check(not duplicate_id.is_empty() and restored.find_node(duplicate_id).children[0].is_material_layer(), "group duplication preserves material payloads")
	var state: Dictionary = restored.capture_node_state(first)
	var pasted: String = restored.insert_node_state(state)
	check(not pasted.is_empty() and restored.find_node(pasted).material_payload.get_source() == restored.find_node(first).material_payload.get_source(), "node clipboard owns masks and shares sources")


func history_and_dirty_state() -> void:
	var session = make_session()
	var target = session.get_active_target()
	var id: String = target.add_material_layer(payload())
	session.mark_layered_saved()
	var before: Dictionary = session.capture_state()
	var before_albedo: PackedByteArray = target.composite().get_data()
	var history := History.new()
	history.push_undo_state(before)
	check(target.replace_material_source(id, Source.create(Color.RED, 0.9, 0.1)), "material source replacement")
	check(target.composite().get_data() == before_albedo, "roughness/metallic edit leaves albedo unchanged")
	check(session.is_layered_dirty(), "scalar-only change marks layered document dirty")
	var after: Dictionary = session.capture_state()
	history.push_redo_state(after)
	check(session.restore_state(history.get_entry_state(history.pop_undo())), "history restores complete session")
	check(not session.is_layered_dirty(), "undo to saved state is clean")
	check(session.restore_state(history.get_entry_state(history.pop_redo())) and session.is_layered_dirty(), "redo restores material changes")
	target = session.get_active_target()
	var retained_source = target.find_node(id).material_payload.get_source()
	check(target.replace_material_coverage(id, solid(target.size, Color.BLACK, Image.FORMAT_R8)), "mask edit accepted")
	check(target.find_node(id).material_payload.get_source() == retained_source, "mask edits retain material identity")
	check(session.restore_state(after), "mask edit undo restores snapshot")
	check(session.get_active_target().find_node(id).material_payload.get_coverage_copy().get_pixel(1, 1).r > 0, "history mask is not mutated by later edits")
	target = session.get_active_target()
	var before_placement: Dictionary = session.capture_state()
	var saved_mask: PackedByteArray = target.find_node(id).material_payload.get_coverage_copy().get_data()
	check(target.set_material_placement(id, Vector2(3, 2), Vector2(0.5, 0.1), false), "placement update accepted")
	check(target.find_node(id).material_payload.get_coverage_copy().get_data() == saved_mask, "placement preserves coverage")
	check(not target.set_material_placement(id, Vector2(NAN, 1), Vector2.ZERO, false), "invalid placement rejected")
	check(session.restore_state(before_placement), "placement snapshot restores")
	check(session.get_active_target().find_node(id).material_payload.uv_scale == Vector2(2, -1), "undo restores exact placement")
	session.mark_layered_saved()
	session.get_active_target().channel_defaults.metallic = 0.9
	check(session.is_layered_dirty(), "channel defaults participate in dirty tracking")


func operation_guards() -> void:
	var session = make_session()
	var target = session.get_active_target()
	var id: String = target.add_material_layer(payload())
	var node = target.find_node(id)
	var previous: Dictionary = target.capture_state()
	node.rasterize()
	check(node.is_material_layer(), "generic rasterize cannot discard channels")
	check(not target.can_merge_node_down(id) and not target.can_merge_visible_nodes(), "lossy merge is disabled")
	check(not target.set_selected_layer_image(node.image) and not target.adopt_selected_layer_workspace(node.image, Vector2i.ONE), "pixel APIs cannot overwrite material preview")
	check(not target.set_selected_layer_origin(Vector2i.ONE), "unsupported material movement is blocked")
	check(not target.resize_layers(Vector2i(9, 9), false), "resize cannot lose masks")
	check(not target.scale_layers(Vector2i(4, 3), 0) and not target.crop_layers(Rect2i(0, 0, 4, 3)), "scale and crop are blocked until channel-aware")
	check(not target.match_size_to_node(id), "fit canvas cannot transform material implicitly")
	var group: String = target.add_group("Locked")
	target.move_node(id, group)
	target.set_node_locked(group, true)
	check(not target.replace_material_source(id, Source.create()), "ancestor lock protects material replacement")
	check(not target.replace_material_coverage(id, solid(target.size, Color.WHITE, Image.FORMAT_R8)), "ancestor lock protects coverage")
	var bad: Dictionary = previous.duplicate(true)
	bad.nodes[0].material.coverage = solid(Vector2i.ONE, Color.WHITE, Image.FORMAT_R8)
	var live_node = target.find_node(id)
	check(not target.restore_state(bad) and target.find_node(id) == live_node, "failed target restore leaves live target intact")
	check(session.requires_layered_persistence(), "material data always requires layered saving")


func write_archive(files: Dictionary) -> String:
	var path := path_for_test()
	var packer := ZIPPacker.new()
	check(packer.open(path) == OK, "open test archive")
	for entry in files:
		packer.start_file(entry)
		packer.write_file(files[entry])
		packer.close_file()
	packer.close()
	return path


func malformed_documents() -> void:
	var session = make_session()
	session.get_active_target().add_material_layer(payload())
	var build: Dictionary = Document._build_archive(session)
	var original: String = session._make_layered_fingerprint()
	for defect in ["missing", "traversal", "nan", "wrong_size", "wrong_channel", "wrong_coverage", "old_version", "checksum", "opacity", "children"]:
		var files: Dictionary = build.files.duplicate(true)
		var manifest: Dictionary = JSON.parse_string(files[Document.MANIFEST_PATH].get_string_from_utf8())
		var record: Dictionary = manifest.session.paint_targets[0].nodes[0].material
		match defect:
			"missing": files.erase(record.coverage.path)
			"traversal": record.coverage.path = "materials/images/../../outside.png"
			"nan": record.uv_scale = ["NaN", 1]
			"wrong_size": record.coverage.size = [100000, 100000]
			"wrong_channel": record.source.maps.height = record.source.maps.roughness
			"wrong_coverage": record.coverage = record.source.maps.roughness
			"old_version": manifest.format_version = 4
			"checksum":
				var bytes: PackedByteArray = files[record.coverage.path].duplicate()
				bytes[bytes.size() - 1] = bytes[bytes.size() - 1] ^ 1
				files[record.coverage.path] = bytes
			"opacity": manifest.session.paint_targets[0].nodes[0].opacity = 2.0
			"children": manifest.session.paint_targets[0].nodes[0].children = [{"kind": 0}]
		files[Document.MANIFEST_PATH] = JSON.stringify(manifest).to_utf8_buffer()
		check(not Document.load_into_session(write_archive(files), session).ok, "reject malformed material: %s" % defect)
		check(session._make_layered_fingerprint() == original, "failed open preserves current artwork: %s" % defect)


func legacy_versions() -> void:
	var session = make_session()
	var target = session.get_active_target()
	target.set_selected_layer_image(solid(target.size, Color(0.2, 0.6, 0.8, 0.5)))
	var expected: PackedByteArray = target.composite().get_data()
	for version in [1, 2, 3, 4, 5, 6, 7]:
		var build: Dictionary = Document._build_archive(session)
		var manifest: Dictionary = JSON.parse_string(build.files[Document.MANIFEST_PATH].get_string_from_utf8())
		manifest.format_version = version
		manifest.session.paint_targets[0].erase("channel_defaults")
		build.files[Document.MANIFEST_PATH] = JSON.stringify(manifest).to_utf8_buffer()
		var reopened = make_session()
		check(Document.load_into_session(write_archive(build.files), reopened).ok, "read legacy schema %d" % version)
		check(reopened.get_active_target().composite().get_data() == expected, "legacy pixels preserved: %d" % version)
		check(not reopened.get_active_target().has_material_layers(), "legacy nodes are not reinterpreted: %d" % version)


func dock_workflow() -> void:
	var dock = load("res://addons/GDDraw/gddraw_dock.gd").new()
	root.add_child(dock)
	for frame in range(5): await process_frame
	dock._layer_session.initialize_2d(Vector2i(8, 6))
	var target = dock._layer_session.get_active_target()
	var id: String = target.add_material_layer(payload())
	check(dock._sync_canvas_to_active_layer(), "dock displays selected material")
	dock._refresh_layers_tree()
	check(not dock._canvas.editing_enabled, "generic pixel editing stays disabled on material")
	check(dock._is_canvas_resize_locked(), "dock disables unsupported canvas sizing")
	var before: Dictionary = dock._layer_session.capture_state()
	check(target.replace_material_source(id, Source.create(Color.BLUE, 0.9, 0.1)), "dock model replacement")
	dock._push_layer_session_state_undo(before)
	dock._sync_canvas_to_active_layer()
	dock._undo()
	target = dock._layer_session.get_active_target()
	check(target.find_node(id).material_payload.get_source().get_value(&"albedo") == Color.RED, "dock undo restores material source")
	dock._redo()
	target = dock._layer_session.get_active_target()
	check(target.find_node(id).material_payload.get_source().get_value(&"albedo") == Color.BLUE, "dock redo restores material source")
	var material_count: int = target.get_paint_layer_count()
	dock._set_material_mode(false)
	check(dock._prepare_drawing_layer(dock._canvas.ToolMode.BRUSH), "color brush prepares a separate Paint layer")
	check(target.get_paint_layer_count() == material_count + 1 and target.find_node(id).is_material_layer(), "color brush preserves material payload")
	dock._finish_auto_layer_if_idle()
	check(dock._layer_session.get_active_target().get_paint_layer_count() == material_count, "cancel/no-op removes automatically prepared layer")
	dock.free()
	for frame in range(3): await process_frame
