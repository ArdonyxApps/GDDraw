extends SceneTree
const Dock := preload("res://addons/GDDraw/gddraw_dock.gd")
var assertions := 0
var failures := 0

class TestDock extends Dock:
	var external := {}
	func _get_system_clipboard_image_source() -> Dictionary: return external
	func _system_clipboard_available() -> bool: return false

func _initialize() -> void: run.call_deferred()

func check(value: bool, message: String) -> void:
	assertions += 1
	if not value:
		failures += 1
		push_error(message)

func picture(color: Color, size := Vector2i(8, 8)) -> Image:
	var image := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	image.fill(color)
	return image

func matches(source: Dictionary, image: Image) -> bool:
	return source.has("image") and source.image.get_size() == image.get_size() and source.image.get_data() == image.get_data()

func run() -> void:
	var dock := TestDock.new()
	root.add_child(dock)
	var red := picture(Color.RED)
	var blue := picture(Color.BLUE)
	var green := picture(Color.GREEN)
	dock._canvas.set_image(red)
	dock.external = {"image": green, "label": "old Windows image"}
	dock._canvas.select_all()
	dock._copy_selection()
	check(matches(dock.external, green), "Copy preserves the preexisting external image clipboard")
	var source: Dictionary = dock._resolve_image_paste_source()
	check(matches(source, red) and source.get("internal", false), "a local Copy wins over the unchanged older Windows image")
	dock.external = {"image": blue, "label": "new Windows image"}
	source = dock._resolve_image_paste_source()
	check(matches(source, blue) and not source.get("internal", false), "a newer Windows image wins over a cached selection")
	dock._on_custom_fill_paste_pressed()
	check(dock._custom_fill_staged_image.get_data() == blue.get_data(), "custom fill also accepts the newer Windows image")
	check(not dock._resolve_image_paste_source().get("internal", false), "staging a fill never marks the old Canvas clipboard as current")
	dock._paste_selection()
	check(dock._canvas.has_floating_selection() and dock._canvas.get_clipboard_image_copy().get_data() == blue.get_data(), "Paste imports the newer Windows image into the existing selection workflow")
	check(dock._resolve_image_paste_source().get("internal", false), "repeated pastes reuse the accepted image without another resize prompt")
	dock.external = {"image": green, "label": "C:/sample.png"}
	check(matches(dock._resolve_image_paste_source(), green), "image paths copied from Windows also replace the cached image")
	dock._paste_external_clipboard_image_now(blue, "pending image", false)
	check(matches(dock._resolve_image_paste_source(), green), "a newer copy made while Resize/Paste is open still wins on the next paste")
	dock._cut_selection()
	check(matches(dock.external, green), "Cut preserves the external image clipboard")
	check(dock._resolve_image_paste_source().get("internal", false) and matches(dock._resolve_image_paste_source(), blue), "Cut publishes the cut pixels and remembers its clipboard baseline")
	dock.external = {}
	check(matches(dock._resolve_image_paste_source(), blue), "non-image system clipboard contents leave the internal image usable")
	dock._canvas.set_clipboard_image(red)
	dock._on_text_draft_copied(true)
	check(matches(dock._resolve_image_paste_source(), red), "rendered text uses the same image transfer path")
	dock.external = {"image": green}
	check(matches(dock._resolve_image_paste_source(), green), "a later external image replaces rendered text too")
	dock._on_screen_captured(blue)
	check(matches(dock.external, green), "desktop snipping preserves the external image clipboard")
	check(matches(dock._resolve_image_paste_source(), blue), "a completed desktop snip becomes the current image copy")
	dock.external = {"image": red}
	check(matches(dock._resolve_image_paste_source(), red), "a later external image replaces a desktop snip")
	# A newly opened addon must never prefer an untracked private cache.
	dock._image_clipboard.free()
	dock._image_clipboard = null
	check(matches(dock._resolve_image_paste_source(), red) and not dock._resolve_image_paste_source().get("internal", false), "untracked cache does not hide a system image")
	dock.free()
	await process_frame
	await layer_paste()
	print("Clipboard interoperability: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)

func reset_document(dock, image: Image) -> void:
	if dock._canvas.has_floating_selection(): dock._cancel_selection_or_preview()
	dock._replace_canvas_layer_session(image)
	dock._history.clear()
	dock.external = {}

func layer_paste() -> void:
	var dock := TestDock.new()
	root.add_child(dock)
	var blank := picture(Color.TRANSPARENT)
	var red := picture(Color.RED)
	var blue := picture(Color.BLUE)
	reset_document(dock, blank)
	var target = dock._layer_session.get_active_target()
	var base_id: String = target.selected_layer_id
	dock.external = {"image": blue, "label": "blue image"}
	dock._paste_selection()
	check(target.get_paint_layer_count() == 1 and target.selected_layer_id == base_id, "first paste reuses the sole empty default Base")
	check(dock._canvas.has_floating_selection() and target.get_selected_layer_image().is_invisible(), "first paste stays transformable before committing to Base")
	check(not dock._history.can_undo(), "an unconfirmed paste does not record a partial history entry")
	check(not dock._edit_menu.is_item_disabled(dock._edit_menu.get_item_index(dock.MenuCommand.EDIT_UNDO)), "Undo shortcut is available immediately while the first paste is floating")
	dock._document_baseline_image = blank.duplicate()
	dock._layer_document_path = "res://saved.gddraw"
	check(dock._is_2d_document_dirty(), "an unconfirmed Base paste prompts before discarding a saved layered document")
	dock._layer_document_path = ""
	dock._canvas.nudge_selection(Vector2i(1, 0))
	dock._commit_selection_transform()
	check(dock._history.capture_state().undo.size() == 1, "placement and Base paste make one undo entry")
	check(target.composite().get_pixel(1, 1) == Color.BLUE and target.composite().get_pixel(0, 1) == Color.TRANSPARENT, "pasted pixels retain their chosen position")
	dock._undo()
	target = dock._layer_session.get_active_target()
	check(target.get_paint_layer_count() == 1 and target.selected_layer_id == base_id and target.composite().is_invisible(), "one undo returns the first paste to a blank Base")
	dock._redo()
	target = dock._layer_session.get_active_target()
	check(target.get_paint_layer_count() == 1 and target.composite().get_pixel(1, 1) == Color.BLUE, "redo restores the Base paste and position")

	reset_document(dock, red)
	target = dock._layer_session.get_active_target()
	base_id = target.selected_layer_id
	dock.external = {"image": blue}
	dock._paste_selection()
	var pasted_id: String = target.selected_layer_id
	check(target.get_paint_layer_count() == 2 and target.nodes[0].id == pasted_id and pasted_id != base_id, "existing artwork gets a new selected Paint layer directly above Base")
	check(target.find_node(base_id).image.get_data() == red.get_data(), "floating paste preserves existing artwork")
	dock._canvas.nudge_selection(Vector2i(1, 0))
	dock._commit_selection_transform()
	check(dock._history.capture_state().undo.size() == 1, "layer creation, placement and commit form a single undo action")
	dock._undo()
	target = dock._layer_session.get_active_target()
	check(target.get_paint_layer_count() == 1 and target.composite().get_data() == red.get_data(), "one undo removes the pasted layer and preserves Base pixels")
	dock._redo()
	target = dock._layer_session.get_active_target()
	check(target.get_paint_layer_count() == 2 and target.find_node(pasted_id) != null and target.composite().get_pixel(0, 1) == Color.RED, "redo restores the pasted layer and its positioning")
	dock._paste_selection()
	check(target.get_paint_layer_count() == 3 and dock._canvas.has_floating_selection(), "a repeated internal paste creates another independent layer")
	dock._undo()
	target = dock._layer_session.get_active_target()
	check(target.get_paint_layer_count() == 2 and not dock._canvas.has_floating_selection(), "Undo during placement removes only the latest paste")
	dock._redo()
	check(dock._layer_session.get_active_target().get_paint_layer_count() == 3, "redo restores a paste undone during placement")
	dock._undo()
	dock._paste_selection()
	dock._redo()
	check(not dock._canvas.has_floating_selection() and dock._dropped_layer_import_context.is_empty() and not dock._history.can_redo(), "Redo cannot restore stale history over an active new paste")

	reset_document(dock, blank)
	target = dock._layer_session.get_active_target()
	var empty_id: String = target.add_paint_layer("Empty layer")
	dock._select_paint_layer(target.target_id, empty_id)
	dock._refresh_layers_tree()
	dock.external = {"image": blue}
	dock._paste_selection()
	check(target.get_paint_layer_count() == 3 and target.selected_layer_id != empty_id, "an empty layer inside an existing document is not treated as a blank document")
	dock._cancel_selection_or_preview()
	target = dock._layer_session.get_active_target()
	check(target.get_paint_layer_count() == 2 and target.selected_layer_id == empty_id and not dock._history.can_undo(), "Escape removes the temporary pasted layer and restores selection without an undo entry")
	base_id = target.nodes.back().id
	target.remove_node(base_id)
	dock._sync_canvas_to_active_layer()
	dock._refresh_layers_tree()
	dock._paste_selection()
	check(target.get_paint_layer_count() == 2 and target.selected_layer_id != empty_id, "a single user-created empty layer is preserved")

	reset_document(dock, red)
	target = dock._layer_session.get_active_target()
	var group_id: String = target.add_group("Details")
	var child_id: String = target.add_paint_layer("Child", red, group_id)
	dock._select_paint_layer(target.target_id, child_id)
	dock._refresh_layers_tree()
	dock.external = {"image": blue}
	dock._paste_selection()
	var location: Dictionary = target.get_node_location(target.selected_layer_id)
	check(location.parent_group_id == group_id and location.index == 0 and target.get_node_location(child_id).index == 1, "paste retains the selected layer's group and inserts directly above it")
	dock._cancel_selection_or_preview()
	target = dock._layer_session.get_active_target()
	target.set_node_locked(group_id, true)
	dock._sync_canvas_to_active_layer()
	dock._refresh_layers_tree()
	dock._paste_external_clipboard_image_now(blue, "locked destination", false)
	check(target.get_paint_layer_count() == 2 and not dock._canvas.has_floating_selection() and not dock._history.can_undo(), "a locked destination group refuses paste without modifying artwork or history")

	reset_document(dock, red)
	target = dock._layer_session.get_active_target()
	base_id = target.selected_layer_id
	target.set_node_locked(base_id, true)
	dock._sync_canvas_to_active_layer()
	dock._refresh_layers_tree()
	dock.external = {"image": blue}
	dock._paste_selection()
	check(target.get_paint_layer_count() == 2 and dock._canvas.has_floating_selection() and target.find_node(base_id).locked, "paste can create an unlocked sibling without modifying a locked layer")

	reset_document(dock, red)
	target = dock._layer_session.get_active_target()
	target.add_paint_layer("Second", picture(Color.GREEN))
	dock._sync_canvas_to_active_layer()
	dock._refresh_layers_tree()
	var large := picture(Color.BLUE, Vector2i(16, 12))
	dock._paste_external_clipboard_image_now(large, "large image", true)
	check(target.size == Vector2i(16, 12) and target.get_paint_layer_count() == 3, "Resize and Paste resizes the target and adds its floating layer")
	dock._commit_selection_transform()
	check(dock._history.capture_state().undo.size() == 1, "resize, layer creation and paste share one history entry")
	dock._undo()
	target = dock._layer_session.get_active_target()
	check(target.size == Vector2i(8, 8) and target.get_paint_layer_count() == 2 and target.composite().get_pixel(0, 0) == Color.GREEN, "one undo restores the former canvas size and every preexisting layer")
	dock._redo()
	target = dock._layer_session.get_active_target()
	check(target.size == Vector2i(16, 12) and target.get_paint_layer_count() == 3 and target.composite().get_pixel(15, 11) == Color.BLUE, "redo restores the resized paste completely")
	dock._undo()
	dock._paste_external_clipboard_image_now(large, "cancel resize", true)
	dock._cancel_selection_or_preview()
	target = dock._layer_session.get_active_target()
	check(target.size == Vector2i(8, 8) and target.get_paint_layer_count() == 2 and dock._history.can_redo(), "canceling a resized paste restores dimensions, layers and the existing redo stack")

	reset_document(dock, blank)
	dock._paste_external_clipboard_image_now(large, "blank resize", true)
	target = dock._layer_session.get_active_target()
	check(target.get_paint_layer_count() == 1 and target.size == Vector2i(16, 12), "resizing a blank first paste still reuses Base")
	dock._commit_selection_transform()
	dock._undo()
	target = dock._layer_session.get_active_target()
	check(target.get_paint_layer_count() == 1 and target.size == Vector2i(8, 8) and target.composite().is_invisible(), "one undo restores a resized first paste to the original blank document")

	reset_document(dock, blank)
	target = dock._layer_session.get_active_target()
	var payload_class = preload("res://addons/GDDraw/gddraw_material_layer.gd")
	var payload = payload_class.create_uniform(payload_class.Source.create(Color.RED), Vector2i(8, 8), 255)
	var material_id: String = target.add_material_layer(payload)
	dock._select_paint_layer(target.target_id, material_id)
	dock._refresh_layers_tree()
	var fingerprint: String = target.find_node(material_id).material_payload.get_fingerprint()
	dock._paste_external_clipboard_image_now(blue, "over material", false)
	check(target.get_paint_layer_count() == 3 and not target.get_selected_layer().is_editable_layer() and dock._canvas.has_floating_selection(), "pasting above a Material layer creates an ordinary editable Paint layer")
	dock._commit_selection_transform()
	check(target.find_node(material_id).material_payload.get_fingerprint() == fingerprint and dock._history.capture_state().undo.size() == 1, "material maps and coverage remain unchanged and paste stays one undo action")
	dock.free()
	await process_frame

