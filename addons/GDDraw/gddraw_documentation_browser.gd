@tool
class_name GDDrawDocumentationBrowser
extends AcceptDialog

const DEFAULT_MANIFEST_PATH := "res://addons/GDDraw/docs/navigation.json"
const DOCUMENTATION_ROOT := "res://addons/GDDraw/docs/"
const ACCENT_COLOR := "#6EA7E8"
const MUTED_COLOR := "#A7ADB5"
const CODE_COLOR := "#D7BA7D"
const CALLOUT_COLOR := "#8FB9E8"

var _manifest_path := DEFAULT_MANIFEST_PATH
var _manifest: Dictionary = {}
var _pages: Dictionary = {}
var _page_order := PackedStringArray()
var _current_page := ""
var _current_anchor := ""
var _page_blocks: Dictionary = {}
var _page_markdown: Dictionary = {}
var _page_headings: Dictionary = {}
var _anchor_characters: Dictionary = {}
var _navigation_items: Dictionary = {}
var _navigation_collapsed: Dictionary = {}
var _scroll_serial := 0
var _history := PackedStringArray()
var _history_index := -1
var _rebuilding_navigation := false

var _navigation_tree: Tree
var _filter_field: LineEdit
var _back_button: Button
var _forward_button: Button
var _breadcrumb: Label
var _content: RichTextLabel
var _empty_message: Label


func _ready() -> void:
	title = "GDDraw Documentation"
	min_size = Vector2i(760, 500)
	dialog_text = ""
	get_ok_button().text = "Close"
	_build_interface()
	_load_manifest()


func configure(manifest_path := DEFAULT_MANIFEST_PATH) -> void:
	_manifest_path = manifest_path
	if is_node_ready():
		_load_manifest()


func open_documentation(page_path := "index.md") -> void:
	if _pages.is_empty():
		_load_manifest()
	var destination := _location_parts(page_path)
	var resolved: String = destination.page
	if not _pages.has(resolved):
		resolved = _normalize_page_path(str(_manifest.get("home", "index.md")))
		destination.anchor = ""
	if not _pages.has(resolved) and not _page_order.is_empty():
		resolved = _page_order[0]
	if not resolved.is_empty():
		_show_page(_location(resolved, destination.anchor), true)
	popup_centered_clamped(Vector2i(960, 660), 0.9)


func get_current_page_path() -> String:
	return _current_page


func get_current_section_anchor() -> String:
	return _current_anchor


func get_page_count() -> int:
	return _pages.size()


func get_rendered_document_text() -> String:
	return _content.get_parsed_text() if _content else ""


func render_markdown_for_tests(markdown: String) -> String:
	return _markdown_to_bbcode(markdown)


func _build_interface() -> void:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_bottom", 8)
	add_child(margin)

	var root := VBoxContainer.new()
	root.custom_minimum_size = Vector2(900, 570)
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_theme_constant_override("separation", 8)
	margin.add_child(root)

	var toolbar := HBoxContainer.new()
	toolbar.add_theme_constant_override("separation", 4)
	root.add_child(toolbar)

	_back_button = Button.new()
	_back_button.text = "‹"
	_back_button.custom_minimum_size = Vector2(30, 28)
	_back_button.tooltip_text = "Previous documentation page"
	_back_button.disabled = true
	_back_button.pressed.connect(_navigate_history.bind(-1))
	toolbar.add_child(_back_button)

	_forward_button = Button.new()
	_forward_button.text = "›"
	_forward_button.custom_minimum_size = Vector2(30, 28)
	_forward_button.tooltip_text = "Next documentation page"
	_forward_button.disabled = true
	_forward_button.pressed.connect(_navigate_history.bind(1))
	toolbar.add_child(_forward_button)

	_breadcrumb = Label.new()
	_breadcrumb.text = "GDDraw Documentation"
	_breadcrumb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_breadcrumb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_breadcrumb.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_breadcrumb.clip_text = true
	_breadcrumb.add_theme_color_override("font_color", Color("#C9CDD2"))
	toolbar.add_child(_breadcrumb)

	root.add_child(HSeparator.new())

	var split := HSplitContainer.new()
	split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.split_offset = 235
	root.add_child(split)

	var navigation_panel := PanelContainer.new()
	navigation_panel.custom_minimum_size.x = 210
	split.add_child(navigation_panel)
	var navigation_column := VBoxContainer.new()
	navigation_column.add_theme_constant_override("separation", 6)
	navigation_panel.add_child(navigation_column)

	_filter_field = LineEdit.new()
	_filter_field.placeholder_text = "Filter documentation"
	_filter_field.clear_button_enabled = true
	_filter_field.tooltip_text = "Filter documentation pages and subsections"
	_filter_field.text_changed.connect(_on_filter_changed)
	navigation_column.add_child(_filter_field)

	_navigation_tree = Tree.new()
	_navigation_tree.name = "Documentation Navigation"
	_navigation_tree.hide_root = true
	_navigation_tree.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_navigation_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_navigation_tree.item_selected.connect(_on_navigation_item_selected)
	_navigation_tree.item_collapsed.connect(_on_navigation_item_collapsed)
	navigation_column.add_child(_navigation_tree)

	var content_panel := PanelContainer.new()
	content_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_child(content_panel)

	var content_margin := MarginContainer.new()
	content_margin.add_theme_constant_override("margin_left", 24)
	content_margin.add_theme_constant_override("margin_top", 20)
	content_margin.add_theme_constant_override("margin_right", 24)
	content_margin.add_theme_constant_override("margin_bottom", 20)
	content_panel.add_child(content_margin)

	_content = RichTextLabel.new()
	_content.name = "Documentation Content"
	_content.bbcode_enabled = true
	_content.fit_content = false
	_content.scroll_active = true
	_content.selection_enabled = true
	_content.context_menu_enabled = true
	_content.add_theme_constant_override("line_separation", 3)
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.meta_clicked.connect(_on_content_meta_clicked)
	content_margin.add_child(_content)

	_empty_message = Label.new()
	_empty_message.text = "Documentation could not be loaded. Reinstall GDDraw to restore the packaged documentation files."
	_empty_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_message.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty_message.visible = false
	content_margin.add_child(_empty_message)


func _load_manifest() -> void:
	_scroll_serial += 1
	_manifest.clear()
	_pages.clear()
	_page_blocks.clear()
	_page_markdown.clear()
	_page_headings.clear()
	_page_order = PackedStringArray()
	if not FileAccess.file_exists(_manifest_path):
		_show_load_error("Missing documentation manifest: %s" % _manifest_path)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(_manifest_path))
	if not parsed is Dictionary:
		_show_load_error("The packaged documentation manifest is invalid.")
		return
	_manifest = parsed
	for section_value in _manifest.get("sections", []):
		if not section_value is Dictionary:
			continue
		var section: Dictionary = section_value
		for page_value in section.get("pages", []):
			if not page_value is Dictionary:
				continue
			var page: Dictionary = page_value
			var page_path := _normalize_page_path(str(page.get("path", "")))
			if page_path.is_empty():
				continue
			page["path"] = page_path
			page["section"] = str(section.get("title", "Documentation"))
			_pages[page_path] = page
			_page_order.push_back(page_path)
			var source_path := DOCUMENTATION_ROOT + page_path
			_index_page(page_path, FileAccess.get_file_as_string(source_path) if FileAccess.file_exists(source_path) else "")
	_rebuild_navigation()
	_empty_message.visible = _pages.is_empty()
	_content.visible = not _pages.is_empty()


func _index_page(page_path: String, markdown: String) -> void:
	_page_markdown[page_path] = markdown
	_page_blocks.erase(page_path)
	var blocks := _markdown_blocks(markdown, true)
	var headings: Array[Dictionary] = []
	var parents: Array[Dictionary] = []
	for block in blocks:
		if not block.has("heading"): continue
		var heading: Dictionary = block.heading.duplicate()
		if heading.level == 1:
			parents.clear()
			continue
		while not parents.is_empty() and parents.back().level >= heading.level: parents.pop_back()
		heading["parent"] = "" if parents.is_empty() else parents.back().anchor
		var trail: PackedStringArray = PackedStringArray() if parents.is_empty() else parents.back().trail.duplicate()
		trail.append(heading.title)
		heading["trail"] = trail
		heading["search"] = " ".join(trail)
		parents.append(heading)
		headings.append(heading)
	_page_headings[page_path] = headings


func _show_load_error(message: String) -> void:
	_scroll_serial += 1
	_navigation_items.clear()
	_anchor_characters.clear()
	if _navigation_tree:
		_navigation_tree.clear()
	if _content:
		_content.clear()
		_content.visible = false
	if _empty_message:
		_empty_message.text = message
		_empty_message.visible = true


func _rebuild_navigation(filter_text := "") -> void:
	if not _navigation_tree:
		return
	_rebuilding_navigation = true
	_navigation_tree.clear()
	_navigation_items.clear()
	var root := _navigation_tree.create_item()
	var normalized_filter := filter_text.strip_edges().to_lower()
	for section_value in _manifest.get("sections", []):
		if not section_value is Dictionary:
			continue
		var section: Dictionary = section_value
		var matching_pages: Array[Dictionary] = []
		for page_value in section.get("pages", []):
			if not page_value is Dictionary:
				continue
			var page: Dictionary = page_value
			var page_path := _normalize_page_path(str(page.get("path", "")))
			var searchable := "%s %s %s %s" % [str(page.get("title", "")), page_path, str(section.get("title", "")), str(page.get("description", ""))]
			var page_matches := normalized_filter.is_empty() or searchable.to_lower().contains(normalized_filter)
			var visible_headings := _matching_headings(page_path, normalized_filter, page_matches)
			if page_matches or not visible_headings.is_empty():
				page = page.duplicate()
				page["visible_headings"] = visible_headings
				matching_pages.push_back(page)
		if matching_pages.is_empty():
			continue
		var section_item := _navigation_tree.create_item(root)
		section_item.set_text(0, str(section.get("title", "Documentation")))
		section_item.set_selectable(0, false)
		section_item.set_custom_color(0, Color("#B9C5D3"))
		for page in matching_pages:
			var page_path := _normalize_page_path(str(page.get("path", "")))
			var page_item := _navigation_tree.create_item(section_item)
			page_item.set_text(0, str(page.get("title", page_path.get_file().get_basename())))
			page_item.set_tooltip_text(0, str(page.get("description", page_item.get_text(0))))
			page_item.set_metadata(0, page_path)
			_navigation_items[page_path] = page_item
			for heading in _page_headings.get(page_path, []):
				if not page.visible_headings.has(heading.anchor): continue
				var parent: TreeItem = _navigation_items.get(_location(page_path, heading.parent), page_item)
				var heading_item := _navigation_tree.create_item(parent)
				heading_item.set_text(0, heading.title)
				heading_item.set_tooltip_text(0, "%s › %s" % [page_item.get_text(0), " › ".join(heading.trail)])
				var destination := _location(page_path, heading.anchor)
				heading_item.set_metadata(0, destination)
				_navigation_items[destination] = heading_item
				heading_item.collapsed = bool(_navigation_collapsed.get(destination, true)) if normalized_filter.is_empty() else false
			page_item.collapsed = bool(_navigation_collapsed.get(page_path, true)) if normalized_filter.is_empty() else false
		section_item.collapsed = false
	var selected: TreeItem = _navigation_items.get(_location(_current_page, _current_anchor), _navigation_items.get(_current_page))
	if selected: selected.select(0)
	if root.get_first_child() == null and not normalized_filter.is_empty():
		var empty := _navigation_tree.create_item(root)
		empty.set_text(0, "No matching topics")
		empty.set_selectable(0, false)
	_rebuilding_navigation = false


func _matching_headings(page_path: String, filter_text: String, page_matches: bool) -> Dictionary:
	var visible := {}
	var parents := {}
	for heading in _page_headings.get(page_path, []):
		parents[heading.anchor] = heading.parent
		if page_matches or str(heading.search).to_lower().contains(filter_text):
			var anchor: String = heading.anchor
			while not anchor.is_empty():
				visible[anchor] = true
				anchor = str(parents.get(anchor, ""))
	return visible


func _on_navigation_item_collapsed(item: TreeItem) -> void:
	if _rebuilding_navigation or not _filter_field.text.strip_edges().is_empty(): return
	var destination = item.get_metadata(0)
	if destination is String: _navigation_collapsed[destination] = item.collapsed


func _on_filter_changed(filter_text: String) -> void:
	_rebuild_navigation(filter_text)


func _on_navigation_item_selected() -> void:
	if _rebuilding_navigation or not _navigation_tree:
		return
	var selected := _navigation_tree.get_selected()
	if not selected:
		return
	var page_path := str(selected.get_metadata(0))
	if not page_path.is_empty():
		_show_page(page_path, true)


func _show_page(page_path: String, add_to_history: bool) -> void:
	var destination := _location_parts(page_path)
	var normalized: String = destination.page
	if not _pages.has(normalized):
		return
	var absolute_path := DOCUMENTATION_ROOT + normalized
	if not FileAccess.file_exists(absolute_path):
		_show_load_error("Missing documentation page: %s" % absolute_path)
		return
	_current_page = normalized
	_current_anchor = ""
	for heading in _page_headings.get(normalized, []):
		if heading.anchor == destination.anchor:
			_current_anchor = destination.anchor
			break
	var page: Dictionary = _pages[normalized]
	_breadcrumb.text = "%s  ›  %s" % [str(page.get("section", "Documentation")), str(page.get("title", normalized.get_file().get_basename()))]
	for heading in _page_headings.get(normalized, []):
		if heading.anchor == _current_anchor:
			_breadcrumb.text += "  ›  " + "  ›  ".join(heading.trail)
			break
	_breadcrumb.tooltip_text = _breadcrumb.text
	_content.visible = true
	_empty_message.visible = false
	_content.clear()
	_anchor_characters.clear()
	if not _page_blocks.has(normalized):
		_page_blocks[normalized] = _markdown_blocks(str(_page_markdown.get(normalized, "")))
	for block in _page_blocks.get(normalized, []):
		if block.has("heading"):
			_anchor_characters[block.heading.anchor] = _content.get_total_character_count()
		_content.append_text(block.text)
	_content.scroll_to_line(0)
	_scroll_serial += 1
	_scroll_to_section_after_layout(_scroll_serial)
	var location := _location(normalized, _current_anchor)
	if add_to_history and (_history_index < 0 or _history[_history_index] != location):
		while _history.size() - 1 > _history_index:
			_history.remove_at(_history.size() - 1)
		_history.push_back(location)
		_history_index = _history.size() - 1
	_update_history_buttons()
	_select_navigation_page(location)


func _scroll_to_section_after_layout(serial: int) -> void:
	# Popup sizing and wrapped table cells settle after the first layout pass.
	for pass_index in 2:
		await get_tree().process_frame
		if serial != _scroll_serial: return
		if _current_anchor.is_empty():
			_content.scroll_to_line(0)
		elif _anchor_characters.has(_current_anchor):
			var paragraph := _content.get_character_paragraph(int(_anchor_characters[_current_anchor]))
			if paragraph >= 0: _content.scroll_to_paragraph(paragraph)


func _select_navigation_page(page_path: String) -> void:
	if not _navigation_tree:
		return
	if not _navigation_items.has(page_path) and not _filter_field.text.is_empty():
		_filter_field.clear()
		_rebuild_navigation()
	var item: TreeItem = _navigation_items.get(page_path)
	if not item: return
	_rebuilding_navigation = true
	_navigation_tree.deselect_all()
	item.select(0)
	var parent := item.get_parent()
	while parent and parent != _navigation_tree.get_root():
		parent.collapsed = false
		var destination = parent.get_metadata(0)
		if destination is String and _filter_field.text.is_empty(): _navigation_collapsed[destination] = false
		parent = parent.get_parent()
	_navigation_tree.scroll_to_item(item)
	_rebuilding_navigation = false


func _navigate_history(direction: int) -> void:
	var next_index := _history_index + direction
	if next_index < 0 or next_index >= _history.size():
		return
	_history_index = next_index
	_show_page(_history[_history_index], false)


func _update_history_buttons() -> void:
	if _back_button:
		_back_button.disabled = _history_index <= 0
	if _forward_button:
		_forward_button.disabled = _history_index < 0 or _history_index >= _history.size() - 1


func _on_content_meta_clicked(meta: Variant) -> void:
	var target := str(meta).strip_edges()
	if target.begins_with("http://") or target.begins_with("https://"):
		OS.shell_open(target)
		return
	if _pages.has(_location_parts(target).page): _show_page(target, true)


func _location(page_path: String, anchor: String) -> String:
	return page_path if anchor.is_empty() else page_path + "#" + anchor


func _location_parts(target: String) -> Dictionary:
	var parts := target.strip_edges().split("#", true, 1)
	var page := _normalize_page_path(parts[0])
	if page.is_empty() and target.begins_with("#"): page = _current_page
	return {"page": page, "anchor": parts[1].uri_decode() if parts.size() > 1 else ""}


func _normalize_page_path(page_path: String) -> String:
	var normalized := page_path.strip_edges().replace("\\", "/")
	while normalized.begins_with("./"):
		normalized = normalized.trim_prefix("./")
	if normalized.begins_with(DOCUMENTATION_ROOT):
		normalized = normalized.trim_prefix(DOCUMENTATION_ROOT)
	if normalized.contains("..") or normalized.begins_with("/"):
		return ""
	return normalized


func _markdown_to_bbcode(markdown: String) -> String:
	var output := PackedStringArray()
	for block in _markdown_blocks(markdown): output.push_back(block.text)
	return "".join(output)


func _markdown_blocks(markdown: String, outline_only := false) -> Array[Dictionary]:
	var output: Array[Dictionary] = []
	var code_fence := ""
	var code_lines := PackedStringArray()
	var used_anchors := {}
	var skip_heading_spacer := false
	for raw_line in markdown.replace("\r\n", "\n").split("\n"):
		var line := str(raw_line)
		var stripped := line.strip_edges()
		if skip_heading_spacer:
			skip_heading_spacer = false
			if stripped.is_empty(): continue
		var fence := stripped.left(3) if stripped.begins_with("```") or stripped.begins_with("~~~") else ""
		if not fence.is_empty() and (code_fence.is_empty() or fence == code_fence):
			if not code_fence.is_empty() and not outline_only:
				output.push_back({"text": "[bgcolor=#202328][color=%s]%s[/color][/bgcolor]\n" % [CODE_COLOR, _escape_bbcode("\n".join(code_lines))]})
				code_lines = PackedStringArray()
			code_fence = fence if code_fence.is_empty() else ""
			continue
		if not code_fence.is_empty():
			if not outline_only: code_lines.push_back(line)
			continue
		var heading := _markdown_heading(stripped, used_anchors)
		if outline_only:
			if not heading.is_empty(): output.push_back({"heading": heading})
			continue
		var bbcode := ""
		if not heading.is_empty():
			var title := _inline_markdown_to_bbcode(heading.markdown)
			# Non-shrinking cells keep short section bars and title dividers at
			# the full reading width, including after the sidebar is resized.
			match int(heading.level):
				1: bbcode = "[font_size=32][b][color=#EEF3FA]%s[/color][/b][/font_size]\n[font_size=1][table=1][cell expand=1 shrink=false bg=%s padding=0,0,0,0][font_size=2] [/font_size][/cell][/table]\n[/font_size]" % [title, ACCENT_COLOR]
				2: bbcode = "[font_size=1][table=1][cell expand=1 shrink=false bg=#29323D border=#3C4C60 padding=14,10,14,10][center][font_size=21][b]%s[/b][/font_size][/center][/cell][/table]\n[/font_size]" % title
				3: bbcode = "\n[font_size=18][b][color=%s]%s[/color][/b][/font_size]\n" % [ACCENT_COLOR, title]
				4, 5, 6: bbcode = "[font_size=16][b]%s[/b][/font_size]\n" % title
			# Tables have their own compact paragraph break. Avoid doubling it
			# with Markdown's heading spacer, keeping section anchors distinct.
			skip_heading_spacer = heading.level <= 2
			output.push_back({"text": bbcode, "heading": heading})
			continue
		elif stripped.is_empty():
			bbcode = "\n"
		elif stripped.begins_with("> "):
			bbcode = "[indent][color=%s]▌ %s[/color][/indent]\n" % [CALLOUT_COLOR, _inline_markdown_to_bbcode(stripped.trim_prefix("> "))]
		elif stripped.begins_with("- "):
			bbcode = _list_item_bbcode("•", stripped.trim_prefix("- "))
		elif _is_numbered_list_line(stripped):
			var separator := stripped.find(". ")
			bbcode = _list_item_bbcode(stripped.left(separator) + ".", stripped.substr(separator + 2))
		elif stripped == "---":
			bbcode = "[color=#50555C]────────────────────────────────────────[/color]\n"
		else:
			bbcode = "%s\n" % _inline_markdown_to_bbcode(stripped)
		output.push_back({"text": bbcode})
	if not code_fence.is_empty() and not code_lines.is_empty():
		output.push_back({"text": "[bgcolor=#202328][color=%s]%s[/color][/bgcolor]\n" % [CODE_COLOR, _escape_bbcode("\n".join(code_lines))]})
	return output


func _markdown_heading(line: String, used_anchors: Dictionary) -> Dictionary:
	var level := 0
	while level < line.length() and line[level] == "#": level += 1
	if level < 1 or level > 6 or level >= line.length() or line[level] != " ": return {}
	var closing := RegEx.new()
	closing.compile("\\s+#+\\s*$")
	var markdown := closing.sub(line.substr(level + 1), "").strip_edges()
	if markdown.is_empty(): return {}
	var links := RegEx.new()
	links.compile("!?\\[([^\\]]*)\\]\\([^)]*\\)")
	var title := links.sub(markdown, "$1", true).replace("**", "").replace("*", "").replace("`", "")
	var punctuation := RegEx.new()
	punctuation.compile("[^\\p{L}\\p{N}_\\-\\s]")
	var whitespace := RegEx.new()
	whitespace.compile("\\s+")
	var base := whitespace.sub(punctuation.sub(title.to_lower(), "", true).strip_edges(), "-", true)
	if base.is_empty(): base = "section"
	var anchor := base
	var suffix := 0
	while used_anchors.has(anchor):
		suffix += 1
		anchor = "%s-%d" % [base, suffix]
	used_anchors[anchor] = true
	return {"level": level, "title": title, "anchor": anchor, "markdown": markdown}


func _list_item_bbcode(marker: String, text: String) -> String:
	# Separate marker and body so wrapped lines align with the text. Cell padding
	# gives each item breathing room without inserting empty list entries.
	return "[table=2][cell padding=0,0,8,10][color=%s]%s[/color][/cell][cell expand=1 padding=0,0,0,10]%s[/cell][/table]\n" % [ACCENT_COLOR, marker, _inline_markdown_to_bbcode(text)]


func _is_numbered_list_line(line: String) -> bool:
	var separator := line.find(". ")
	if separator <= 0:
		return false
	return line.left(separator).is_valid_int()


func _inline_markdown_to_bbcode(text: String) -> String:
	var output := ""
	var index := 0
	while index < text.length():
		if text.substr(index, 2) == "![":
			var label_end := text.find("](", index + 2)
			var target_end := text.find(")", label_end + 2) if label_end >= 0 else -1
			if label_end >= 0 and target_end >= 0:
				var alt_text := text.substr(index + 2, label_end - index - 2)
				var image_target := text.substr(label_end + 2, target_end - label_end - 2)
				var image_path := _resolve_document_image_path(image_target)
				if not image_path.is_empty():
					output += "[img]%s[/img]\n[color=%s]%s[/color]" % [image_path, MUTED_COLOR, _escape_bbcode(alt_text)]
				else:
					output += "[color=%s]Image: %s[/color]" % [MUTED_COLOR, _escape_bbcode(alt_text)]
				index = target_end + 1
				continue
		if text.substr(index, 2) == "**":
			var close := text.find("**", index + 2)
			if close >= 0:
				output += "[b]%s[/b]" % _inline_markdown_to_bbcode(text.substr(index + 2, close - index - 2))
				index = close + 2
				continue
		if text[index] == "`":
			var close := text.find("`", index + 1)
			if close >= 0:
				output += "[bgcolor=#25282D][color=%s]%s[/color][/bgcolor]" % [CODE_COLOR, _escape_bbcode(text.substr(index + 1, close - index - 1))]
				index = close + 1
				continue
		if text[index] == "[":
			var label_end := text.find("](", index + 1)
			var target_end := text.find(")", label_end + 2) if label_end >= 0 else -1
			if label_end >= 0 and target_end >= 0:
				var label := text.substr(index + 1, label_end - index - 1)
				var target := text.substr(label_end + 2, target_end - label_end - 2)
				output += "[url=%s][color=%s]%s[/color][/url]" % [_escape_bbcode(target), ACCENT_COLOR, _escape_bbcode(label)]
				index = target_end + 1
				continue
		if text[index] == "*":
			var close := text.find("*", index + 1)
			if close >= 0:
				output += "[i]%s[/i]" % _inline_markdown_to_bbcode(text.substr(index + 1, close - index - 1))
				index = close + 1
				continue
		output += _escape_bbcode(text[index])
		index += 1
	return output


func _resolve_document_image_path(target: String) -> String:
	var normalized := target.strip_edges().replace("\\", "/")
	if normalized.contains("..") or normalized.begins_with("http://") or normalized.begins_with("https://"):
		return ""
	var resource_path := normalized if normalized.begins_with("res://") else DOCUMENTATION_ROOT + normalized.trim_prefix("./")
	if not resource_path.begins_with(DOCUMENTATION_ROOT) or not ResourceLoader.exists(resource_path):
		return ""
	return resource_path


func _escape_bbcode(text: String) -> String:
	return text.replace("[", "[lb]")
