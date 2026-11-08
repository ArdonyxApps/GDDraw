@tool
extends RefCounted
## A popup can take input without the pointer leaving its former Control.

static func is_blocked(control: Control) -> bool:
	if not is_instance_valid(control) or not control.is_inside_tree() or not control.is_visible_in_tree():
		return true
	var window := control.get_window()
	return not window.has_focus() or control.get_last_exclusive_window() != window

static func hidden_mode(previous: int) -> int:
	return Input.MOUSE_MODE_CONFINED_HIDDEN if previous == Input.MOUSE_MODE_CONFINED else Input.MOUSE_MODE_HIDDEN

static func visible_mode(previous: int) -> int:
	# Also recover leases saved by an older version before a script reload.
	return previous if previous in [Input.MOUSE_MODE_VISIBLE, Input.MOUSE_MODE_CONFINED] else Input.MOUSE_MODE_VISIBLE
