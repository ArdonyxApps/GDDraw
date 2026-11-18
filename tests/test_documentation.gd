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
	await _test_outline_navigation()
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
	_assert_true(rendered.contains("[font_size=32]") and rendered.contains("[b]bold[/b]"), "the renderer formats headings and inline emphasis")
	_assert_true(rendered.contains("[url=layers.md]"), "the renderer creates internal documentation links")
	var missing_image := browser.render_markdown_for_tests("![Layer overview](images/not-added-yet.webp)")
	_assert_true(missing_image.contains("Image: Layer overview"), "missing documentation images render a readable fallback instead of breaking the page")
	browser.open_documentation("../outside.md")
	_assert_eq(browser.get_current_page_path(), "index.md", "invalid relative paths safely fall back to the manual home")
	browser.queue_free()
	await process_frame


func _test_outline_navigation() -> void:
	var browser := DocumentationBrowser.new()
	get_root().add_child(browser)
	browser.open_documentation("tools.md")
	for tick in 3: await process_frame
	var tools: TreeItem = browser._navigation_items["tools.md"]
	var selection: TreeItem = browser._navigation_items["tools.md#selection"]
	var capture: TreeItem = browser._navigation_items["tools.md#capture-a-desktop-region"]
	_assert_true(tools.collapsed and selection.collapsed, "pages and their nested topics start collapsed")
	_assert_true(browser._navigation_items["tools.md#brush"].get_parent() == tools, "Tools expands into individual tools")
	_assert_true(capture.get_parent() == selection, "desktop capture is nested beneath Selection")
	_assert_true(not browser._navigation_items.has("tools.md#tools"), "the page title is not repeated as an outline topic")
	tools.collapsed = false
	selection.collapsed = false
	_assert_eq(browser.get_current_page_path(), "tools.md", "expanding a branch does not navigate away from its page")
	capture.select(0)
	for tick in 3: await process_frame
	_assert_eq(browser.get_current_section_anchor(), "capture-a-desktop-region", "selecting a topic opens that exact section")
	_assert_true(browser._content.get_v_scroll_bar().value > 100.0, "selecting a late topic scrolls down to its content")
	_assert_true(browser._breadcrumb.text.contains("Selection") and browser._breadcrumb.text.ends_with("Capture a desktop region"), "breadcrumbs include the full subsection hierarchy")
	_assert_eq(str(browser._navigation_tree.get_selected().get_metadata(0)), "tools.md#capture-a-desktop-region", "the selected navigation row stays on the subsection")
	browser._navigate_history(-1)
	for tick in 3: await process_frame
	_assert_true(browser.get_current_section_anchor().is_empty() and browser._content.get_v_scroll_bar().value == 0, "Back returns from a subsection to the page overview")
	var history_size := browser._history.size()
	browser._show_page("tools.md", true)
	_assert_true(browser._history.size() == history_size and not browser._forward_button.disabled, "reselecting the current page preserves Forward history")
	browser._navigate_history(1)
	for tick in 3: await process_frame
	_assert_true(browser.get_current_section_anchor() == "capture-a-desktop-region" and browser._content.get_v_scroll_bar().value > 100.0, "Forward restores the subsection and its scroll destination")
	browser._on_content_meta_clicked("#brush")
	for tick in 3: await process_frame
	_assert_eq(browser.get_current_section_anchor(), "brush", "same-page Markdown anchors jump to a tool")
	browser._on_content_meta_clicked("materials.md#emission")
	for tick in 3: await process_frame
	_assert_true(browser.get_current_page_path() == "materials.md" and browser.get_current_section_anchor() == "emission", "cross-page Markdown anchors open the correct material section")
	browser._navigate_history(-1)
	for tick in 3: await process_frame
	_assert_true(browser.get_current_page_path() == "tools.md" and browser.get_current_section_anchor() == "brush", "Back restores a topic from another page")
	tools = browser._navigation_items["tools.md"]
	tools.collapsed = true
	browser._filter_field.text = "CAPTURE A DESKTOP"
	browser._on_filter_changed(browser._filter_field.text)
	_assert_true(browser._navigation_items.has("tools.md#capture-a-desktop-region") and browser._navigation_items.has("tools.md#selection"), "filtering finds subsection titles case-insensitively and retains ancestors")
	_assert_true(not browser._navigation_items["tools.md"].collapsed and not browser._navigation_items["tools.md#selection"].collapsed, "matching branches automatically expand during filtering")
	_assert_true(not browser._navigation_items.has("tools.md#brush"), "subsection filtering hides unrelated tool branches")
	browser._filter_field.clear()
	browser._on_filter_changed("")
	_assert_true(browser._navigation_items["tools.md"].collapsed, "clearing a filter restores the user's previous collapsed state")
	browser._filter_field.text = "no-such-documentation-topic"
	browser._on_filter_changed(browser._filter_field.text)
	_assert_eq(browser._navigation_tree.get_root().get_first_child().get_text(0), "No matching topics", "an empty filter result explains that no topics match")
	browser._show_page("materials.md#emission", true)
	_assert_true(browser._filter_field.text.is_empty() and browser._navigation_items.has("materials.md#emission"), "explicit navigation clears a filter that would conceal the destination")
	browser._on_content_meta_clicked("./tools.md#no-such-heading")
	for tick in 3: await process_frame
	_assert_true(browser.get_current_page_path() == "tools.md" and browser.get_current_section_anchor().is_empty(), "an unknown heading safely opens the page overview")
	var before := browser._history.duplicate()
	browser._on_content_meta_clicked("../outside.md#brush")
	_assert_true(browser._history == before, "section links cannot escape the documentation directory")

	# Outline generation and rendering share parsing, including fenced examples,
	# inline formatting, duplicate headings, and a skipped heading level.
	var sample := "# Sample\n\n## **Repeat**!\n\n```gdscript\n## Not a topic\n```\n\n### Child `code`\n#### [Leaf](tools.md)\n##### Deep detail\n###### Last detail\n## Repeat!\n## Repeat-1\n~~~markdown\n## Also not a topic\n~~~\n#### Skipped level\n"
	browser._index_page("tools.md", sample)
	browser._rebuild_navigation()
	_assert_eq(browser._page_headings["tools.md"].size(), 8, "fenced-code headings and the main page title do not become topics")
	_assert_eq(browser._navigation_items["tools.md#repeat"].get_text(0), "Repeat!", "outline labels remove inline Markdown formatting")
	_assert_true(browser._navigation_items.has("tools.md#repeat-1") and browser._navigation_items.has("tools.md#repeat-1-1"), "duplicate headings and naturally suffixed titles receive unique anchors")
	_assert_eq(browser._navigation_items["tools.md#leaf"].get_parent().get_text(0), "Child code", "fourth-level headings nest beneath their third-level parent")
	_assert_eq(browser._navigation_items["tools.md#last-detail"].get_parent().get_text(0), "Deep detail", "deeper Markdown subsection levels retain their hierarchy")
	_assert_eq(browser._navigation_items["tools.md#skipped-level"].get_parent().get_text(0), "Repeat-1", "skipped heading levels retain their nearest actual ancestor")
	browser._navigation_items["tools.md#repeat-1"].select(0)
	for tick in 3: await process_frame
	_assert_eq(browser.get_current_section_anchor(), "repeat-1", "duplicate topic labels can still navigate to distinct sections")
	_assert_true(browser.get_rendered_document_text().contains("Not a topic"), "excluding code examples from navigation preserves them in the rendered document")
	browser._index_page("tools.md", FileAccess.get_file_as_string(DOCUMENTATION_ROOT + "tools.md"))
	browser._rebuild_navigation()
	browser._show_page("tools.md#pan-and-canvas-navigation", true)
	browser._show_page("index.md", true)
	for tick in 3: await process_frame
	_assert_true(browser.get_current_page_path() == "index.md" and browser._content.get_v_scroll_bar().value == 0, "rapid navigation cancels an older section's pending scroll")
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
