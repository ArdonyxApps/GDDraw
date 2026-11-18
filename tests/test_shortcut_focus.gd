extends SceneTree
const Dock := preload("res://addons/GDDraw/gddraw_dock.gd")
var assertions := 0
var failures := 0
var view: SubViewport

class TestDock extends Dock:
	var copies := 0
	var pastes := 0
	var cuts := 0
	var commands: Array[int] = []
	func _copy_selection() -> void: copies += 1
	func _paste_selection() -> void: pastes += 1
	func _cut_selection() -> void: cuts += 1
	func _on_menu_command(command: int) -> void: commands.append(command)

class SceneView extends Control:
	var received: Array[int] = []
	func _shortcut_input(event: InputEvent) -> void:
		if has_focus() and event is InputEventKey and event.pressed:
			received.append(event.keycode)
			get_viewport().set_input_as_handled()

func _initialize() -> void: run.call_deferred()

func check(value: bool, message: String) -> void:
	assertions += 1
	if not value:
		failures += 1
		push_error(message)

func key(code: Key, ctrl := true, shift := false, alt := false) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.ctrl_pressed = ctrl
	event.shift_pressed = shift
	event.alt_pressed = alt
	event.pressed = true
	view.push_input(event, true)
	event = event.duplicate()
	event.pressed = false
	view.push_input(event, true)

func pointer(position: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = position
	event.global_position = position
	view.push_input(event, true)

func run() -> void:
	if DisplayServer.get_name() == "headless":
		print("Shortcut focus: skipped; native input dispatch required.")
		quit()
		return
	root.size = Vector2i(1500, 1100)
	root.gui_embed_subwindows = true
	# An isolated viewport provides deterministic mouse coordinates even when
	# the native test window is off-screen, without moving the OS cursor.
	view = SubViewport.new()
	view.size = root.size
	view.gui_embed_subwindows = true
	root.add_child(view)
	var scene := SceneView.new()
	scene.focus_mode = Control.FOCUS_ALL
	scene.size = Vector2(1400, 250)
	view.add_child(scene)
	var dock := TestDock.new()
	view.add_child(dock)
	dock.position = Vector2(0, 300)
	dock.size = Vector2(1400, 720)
	for frame in 4: await process_frame
	# An active document with enabled clipboard menu items reproduces the global
	# accelerator leak. Spies avoid changing the real system clipboard or files.
	for code in [KEY_C, KEY_V, KEY_X, KEY_N, KEY_O, KEY_S, KEY_Z, KEY_Y, KEY_W, KEY_D, KEY_DELETE]:
		scene.grab_focus()
		pointer(Vector2(100, 100))
		for menu in [dock._edit_menu, dock._file_menu]:
			for index in menu.item_count: menu.set_item_disabled(index, false)
		var received := scene.received.size()
		key(code, code != KEY_DELETE)
		check(scene.received.size() == received + 1 and scene.received.back() == code, "outside scene receives " + OS.get_keycode_string(code))
	check(dock.copies == 0 and dock.pastes == 0 and dock.cuts == 0 and dock.commands.is_empty(), "outside scene shortcuts never run GDDraw commands")
	# Keyboard focus takes priority even when the pointer is over the addon.
	scene.grab_focus()
	pointer(dock.global_position + Vector2(40, 40))
	check(dock.get_global_rect().has_point(dock.get_global_mouse_position()), "pointer fixture is inside GDDraw")
	check(not dock._shortcut_is_scoped_to_gddraw(), "outside keyboard focus overrides pointer hover")
	var received := scene.received.size()
	key(KEY_C)
	key(KEY_V)
	check(scene.received.size() == received + 2 and dock.copies == 0 and dock.pastes == 0, "hovering GDDraw does not steal scene copy and paste")
	# GDDraw keeps its own keyboard commands, independently of pointer position.
	dock._canvas.grab_focus()
	pointer(Vector2(100, 100))
	check(dock._shortcut_is_scoped_to_gddraw(), "focused canvas owns shortcuts when pointer is outside")
	key(KEY_C)
	key(KEY_V)
	key(KEY_X)
	check(dock.copies == 1 and dock.pastes == 1 and dock.cuts == 1, "focused canvas receives clipboard commands exactly once")
	key(KEY_N)
	key(KEY_O)
	key(KEY_S)
	key(KEY_S, true, true)
	key(KEY_S, true, false, true)
	check(dock.commands == [dock.MenuCommand.FILE_NEW, dock.MenuCommand.FILE_OPEN, dock.MenuCommand.FILE_SAVE, dock.MenuCommand.FILE_SAVE_AS, dock.MenuCommand.FILE_SAVE_LAYERED], "focused canvas retains document menu accelerators")
	var copy_index: int = dock._edit_menu.get_item_index(dock.MenuCommand.EDIT_COPY)
	check(dock._edit_menu.get_item_accelerator(copy_index) == (KEY_MASK_CTRL | KEY_C), "Copy keeps its visible menu accelerator")
	# Text fields retain native editing; root menu accelerators must not leak.
	var text := LineEdit.new()
	dock.add_child(text)
	text.grab_focus()
	check(not dock._shortcut_is_scoped_to_gddraw(), "GDDraw text field retains text-editing shortcuts")
	var commands := dock.commands.size()
	key(KEY_N)
	check(dock.commands.size() == commands, "text field does not invoke a document menu accelerator")
	text.reparent(scene)
	text.grab_focus()
	pointer(dock.global_position + Vector2(40, 40))
	check(dock.get_global_rect().has_point(dock.get_global_mouse_position()), "outside text-field fixture is hovering GDDraw")
	check(not dock._shortcut_is_scoped_to_gddraw(), "outside text field keeps input while hovering GDDraw")
	key(KEY_O)
	check(dock.commands.size() == commands, "outside text field never invokes GDDraw Open")
	# The layer hierarchy owns whole-layer clipboard operations.
	dock._layers_tree.grab_focus()
	check(view.gui_get_focus_owner() == dock._layers_tree, "Layers tree owns keyboard focus before clipboard dispatch")
	key(KEY_C)
	check(not dock._layer_node_clipboard.is_empty() and dock.copies == 1, "focused Layers tree copies a layer rather than canvas pixels")
	dock._layers_tree.grab_focus()
	key(KEY_V)
	check(dock.pastes == 1, "focused Layers tree paste does not run pixel paste")
	var focused := view.gui_get_focus_owner()
	if focused: focused.release_focus()
	pointer(dock.global_position + Vector2(40, 40))
	check(dock._shortcut_is_scoped_to_gddraw(), "pointer hover remains available when no other control owns focus")
	dock.hide()
	scene.grab_focus()
	check(not dock._shortcut_is_scoped_to_gddraw(), "hidden dock does not claim shortcuts inside its old rectangle")
	received = scene.received.size()
	key(KEY_C)
	key(KEY_V)
	check(scene.received.size() == received + 2, "scene clipboard commands work with GDDraw hidden")
	dock.show()
	dock._canvas.grab_focus()
	dock._open_dialog.popup_centered()
	check(not dock._shortcut_is_scoped_to_gddraw(), "file dialog blocks canvas shortcuts")
	dock._open_dialog.hide()
	dock.free()
	scene.free()
	view.queue_free()
	await process_frame
	print("Shortcut focus: %d assertions, %d failures" % [assertions, failures])
	quit(0 if failures == 0 else 1)
