extends SceneTree

const DocumentationBrowser := preload("res://addons/GDDraw/gddraw_documentation_browser.gd")
const DockScript := preload("res://addons/GDDraw/gddraw_dock.gd")
const MANIFEST_PATH := "res://addons/GDDraw/docs/navigation.json"
const DOCUMENTATION_ROOT := "res://addons/GDDraw/docs/"

var _assertions := 0
var _failures: Array[String] = []


class MockSettings:
	extends RefCounted
	var values: Dictionary = {}
	func has_setting(_key: String) -> bool:
		return false # This fixture supplies project metadata, not editor-wide settings.
	func get_project_metadata(section: String, key: String, fallback: Variant = null) -> Variant:
		return values.get(section + "/" + key, fallback)
	func set_project_metadata(section: String, key: String, value: Variant) -> void:
		values[section + "/" + key] = value


class UpdateNoticeDock:
	extends DockScript
	var settings := MockSettings.new()
	func _get_editor_settings() -> Object:
		return settings


func _initialize() -> void:
	call_deferred("_run_tests")


func _run_tests() -> void:
	_test_packaged_documentation_files()
	await _test_documentation_browser()
	await _test_help_menu_routes()
	await _test_update_notice()
	if _failures.is_empty():
		print("Documentation: %d assertions passed." % _assertions)
		quit(0)
		return
	for failure in _failures:
		push_error(failure)
	print("Documentation: %d failures across %d assertions." % [_failures.size(), _assertions])
	quit(1)


func _test_packaged_documentation_files() -> void:
	_assert_true(FileAccess.file_exists(MANIFEST_PATH), "the navigation manifest is packaged with GDDraw")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH))
	_assert_true(parsed is Dictionary, "the navigation manifest is valid JSON")
	if not parsed is Dictionary:
		return
	var page_count := 0
	var screenshot_placeholders := 0
	for section_value in parsed.get("sections", []):
		if not section_value is Dictionary:
			continue
		for page_value in section_value.get("pages", []):
			if not page_value is Dictionary:
				continue
			page_count += 1
			var page_path := DOCUMENTATION_ROOT + str(page_value.get("path", ""))
			_assert_true(FileAccess.file_exists(page_path), "manifest page exists: %s" % page_path)
			if FileAccess.file_exists(page_path):
				var source := FileAccess.get_file_as_string(page_path)
				_assert_true(source.begins_with("# "), "documentation page has a top-level title: %s" % page_path)
				screenshot_placeholders += source.count("Screenshot placeholder")
	_assert_true(page_count >= 12, "the manual contains the planned multi-page guide")
	_assert_true(screenshot_placeholders >= 6, "the manual identifies the planned screenshot polishing work")
	_assert_true(FileAccess.get_file_as_string(DOCUMENTATION_ROOT + "tools.md").contains("## Paint Bucket"), "the dedicated Tools page documents individual tools")
	var shortcuts_source := FileAccess.get_file_as_string(DOCUMENTATION_ROOT + "shortcuts.md")
	_assert_true(shortcuts_source.contains("## Layers tree"), "the shortcut reference has a dedicated Layers tree section")
	_assert_true(shortcuts_source.contains("`Ctrl+J`") and shortcuts_source.contains("`Ctrl+Shift+N`") and shortcuts_source.contains("`Ctrl+G`"), "the shortcut reference documents Affinity-style duplicate, new-layer, and group bindings")
	var layers_source := FileAccess.get_file_as_string(DOCUMENTATION_ROOT + "layers.md")
	_assert_true(layers_source.contains("right-aligned column") and layers_source.contains("`Ctrl+J`"), "the Layers guide explains context-menu accelerator labels and keyboard use")
	var preferences_source := FileAccess.get_file_as_string(DOCUMENTATION_ROOT + "preferences.md")
	_assert_true(preferences_source.contains("## Files tab"), "the manual includes a dedicated Preferences page")
	_assert_true(preferences_source.contains("### Default Save Location") and preferences_source.contains("### Fonts"), "file and font defaults are documented")


func _test_documentation_browser() -> void:
	var browser := DocumentationBrowser.new()
	get_root().add_child(browser)
	await process_frame
	browser.configure(MANIFEST_PATH)
	_assert_true(browser.get_page_count() >= 11, "the browser loads every manifest page")
	browser.open_documentation("tools.md")
	_assert_eq(browser.get_current_page_path(), "tools.md", "the browser opens a requested page")
	_assert_true(browser.get_rendered_document_text().contains("Paint Bucket"), "the browser renders Markdown content")
	var rendered := browser.render_markdown_for_tests("# Heading\n\n- Item with **bold** and [link](layers.md).")
	_assert_true(rendered.contains("[font_size=26]") and rendered.contains("[b]bold[/b]"), "the renderer formats headings and inline emphasis")
	_assert_true(rendered.contains("[url=layers.md]"), "the renderer creates internal documentation links")
	var missing_image := browser.render_markdown_for_tests("![Layer overview](images/not-added-yet.webp)")
	_assert_true(missing_image.contains("Image: Layer overview"), "missing documentation images render a readable fallback instead of breaking the page")
	browser.open_documentation("../outside.md")
	_assert_eq(browser.get_current_page_path(), "index.md", "invalid relative paths safely fall back to the manual home")
	browser.queue_free()
	await process_frame


func _test_help_menu_routes() -> void:
	var dock = DockScript.new()
	get_root().add_child(dock)
	await process_frame
	_assert_true(dock._documentation_browser != null, "the dock creates the packaged documentation browser")
	var documentation_index: int = dock._help_menu.get_item_index(dock.MenuCommand.HELP_DOCUMENTATION)
	_assert_true(documentation_index >= 0, "Help contains a Documentation command")
	_assert_eq(dock._help_menu.get_item_text(documentation_index), "Documentation...", "the Help command uses the expected user-facing label")
	_assert_true(not _popup_contains_text(dock._help_menu, "Controls"), "Help no longer duplicates the manual with a separate Controls command")
	_assert_true(not _popup_contains_text(dock._help_menu, "Known Limitations"), "Help no longer duplicates the manual with a separate limitations command")
	dock._on_menu_command(dock.MenuCommand.HELP_DOCUMENTATION)
	_assert_eq(dock._documentation_browser.get_current_page_path(), "index.md", "Help > Documentation opens the documentation reader home")
	_assert_true(dock._documentation_browser._filter_field != null and dock._documentation_browser._navigation_tree != null, "the reader provides search and left-side navigation")
	dock.free()
	await process_frame


func _test_update_notice() -> void:
	var dock := UpdateNoticeDock.new()
	get_root().add_child(dock)
	await process_frame
	var browser = dock._documentation_browser
	_assert_true(not browser.visible, "fresh installs do not show What's New")
	var version: String = dock._get_installed_plugin_version()
	for status in ["none", "rolled_back", "manual_recovery"]:
		dock._show_whats_new_after_update({"status": status, "target_version": version})
		_assert_true(not browser.visible, "non-successful update state stays quiet: " + status)
	dock._show_whats_new_after_update({"status": "completed", "target_version": "0.0.0"})
	_assert_true(not browser.visible, "a different installed version cannot trigger the notice")
	var completed := {"status": "completed", "target_version": version}
	dock._show_whats_new_after_update(completed)
	_assert_true(browser.visible, "a validated update opens What's New")
	_assert_eq(browser.get_current_page_path(), "whats-new.md", "update notice opens release history")
	_assert_true(browser.get_rendered_document_text().contains("0.1.0"), "the popup includes earlier releases")
	browser.hide()
	dock._show_whats_new_after_update(completed)
	_assert_true(not browser.visible, "the same version is only announced once")
	var settings = dock.settings
	dock.free()
	dock = UpdateNoticeDock.new()
	dock.settings = settings
	get_root().add_child(dock)
	await process_frame
	dock._show_whats_new_after_update(completed)
	_assert_true(not dock._documentation_browser.visible, "remembered version suppresses the notice after dock recreation")
	_assert_true(dock._help_menu.get_item_index(dock.MenuCommand.HELP_WHATS_NEW) >= 0, "Help exposes What's New")
	dock._on_menu_command(dock.MenuCommand.HELP_WHATS_NEW)
	_assert_true(dock._documentation_browser.visible, "Help can reopen an already shown release history")
	_assert_eq(dock._documentation_browser.get_current_page_path(), "whats-new.md", "Help opens the release-history page")
	dock.free()
	await process_frame


func _popup_contains_text(popup: PopupMenu, expected: String) -> bool:
	for item_index in range(popup.item_count):
		if popup.get_item_text(item_index) == expected:
			return true
	return false


func _assert_true(condition: bool, message: String) -> void:
	_assertions += 1
	if not condition:
		_failures.push_back(message)


func _assert_eq(actual: Variant, expected: Variant, message: String) -> void:
	_assertions += 1
	if actual != expected:
		_failures.push_back("%s (expected %s, got %s)" % [message, str(expected), str(actual)])
