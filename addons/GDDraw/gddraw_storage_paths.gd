@tool
class_name GDDrawStoragePaths
extends RefCounted

const PROJECT_ASSET_ROOT := "res://gddraw"
const DEFAULT_IMAGE_DIR := PROJECT_ASSET_ROOT + "/images"
const DEFAULT_BRUSH_DIR := PROJECT_ASSET_ROOT + "/brushes"
const DEFAULT_FONT_DIR := PROJECT_ASSET_ROOT + "/fonts"
const UPDATE_STAGING_DIR := "user://gddraw/updates"
const PLUGIN_PACKAGE_ROOT := "res://addons/GDDraw"
const SETTINGS_SECTION := "GDDraw"
const DEFAULT_FONT_DIRECTORY_KEY := "default_font_directory"
const CUSTOM_BRUSH_PRESETS_KEY := "custom_brush_presets"
const SEARCH_DIRECTORY_KEYS := {"materials": "material_search_directories", "palettes": "palette_search_directories", "fonts": "font_search_directories"}
const MAX_SEARCH_FOLDERS := 32


static func normalize_path(path: String) -> String:
	var normalized_path := path.strip_edges().replace("\\", "/")
	if normalized_path.is_empty():
		return ""
	normalized_path = normalized_path.simplify_path()
	if normalized_path in ["res://", "user://"]:
		return normalized_path
	if normalized_path.length() == 3 and normalized_path.ends_with(":/"): return normalized_path
	return normalized_path.trim_suffix("/")


static func is_plugin_package_path(path: String) -> bool:
	var normalized_path := normalize_path(path).to_lower()
	var plugin_root := PLUGIN_PACKAGE_ROOT.to_lower()
	return normalized_path == plugin_root or normalized_path.begins_with(plugin_root + "/")


static func is_writable_project_path(path: String) -> bool:
	var normalized_path := normalize_path(path)
	return normalized_path.begins_with("res://") and not is_plugin_package_path(normalized_path)


static func get_default_font_dir(editor_settings: Object) -> String:
	if editor_settings:
		return str(editor_settings.get_project_metadata(SETTINGS_SECTION, DEFAULT_FONT_DIRECTORY_KEY, DEFAULT_FONT_DIR))
	return DEFAULT_FONT_DIR


static func set_default_font_dir(editor_settings: Object, path: String) -> void:
	if editor_settings:
		editor_settings.set_project_metadata(SETTINGS_SECTION, DEFAULT_FONT_DIRECTORY_KEY, path)


static func get_custom_brush_presets(editor_settings: Object) -> Variant:
	if editor_settings:
		return editor_settings.get_project_metadata(SETTINGS_SECTION, CUSTOM_BRUSH_PRESETS_KEY, [])
	return []


static func set_custom_brush_presets(editor_settings: Object, presets: Array[Dictionary]) -> void:
	if editor_settings:
		editor_settings.set_project_metadata(SETTINGS_SECTION, CUSTOM_BRUSH_PRESETS_KEY, presets)


static func search_path(path: String) -> String:
	# Project paths stay portable even when chosen through a filesystem dialog.
	return normalize_path(ProjectSettings.localize_path(normalize_path(path))) if not path.strip_edges().is_empty() else ""


static func path_key(path: String) -> String:
	var canonical := normalize_path(ProjectSettings.globalize_path(search_path(path)))
	return canonical.to_lower() if OS.get_name() == "Windows" else canonical


static func search_folder_error(path: String, project_only := false) -> String:
	var input := normalize_path(path)
	if input.is_empty(): return "Enter a folder path."
	if not input.begins_with("res://") and not input.is_absolute_path(): return "Choose a project or absolute filesystem folder."
	var folder := search_path(path)
	if folder.split("/").has(".."): return "Choose a folder without unresolved parent segments."
	if project_only and not folder.begins_with("res://"): return "Materials need a project folder (res://)."
	return ""


static func unique_search_folders(values: Variant, project_only := false) -> PackedStringArray:
	var result := PackedStringArray()
	if not values is Array and not values is PackedStringArray: return result
	var seen := {}
	for value in values:
		if not value is String or not search_folder_error(value, project_only).is_empty(): continue
		var folder := search_path(value)
		var key := path_key(folder)
		if seen.has(key): continue
		seen[key] = true
		result.append(folder)
	return result


static func get_search_folders(settings: Object, kind: String) -> PackedStringArray:
	if not settings or not SEARCH_DIRECTORY_KEYS.has(kind): return PackedStringArray()
	return unique_search_folders(settings.get_project_metadata(SETTINGS_SECTION, SEARCH_DIRECTORY_KEYS[kind], []), kind == "materials").slice(0, MAX_SEARCH_FOLDERS)


static func set_search_folders(settings: Object, kind: String, folders: PackedStringArray) -> void:
	if settings and SEARCH_DIRECTORY_KEYS.has(kind):
		settings.set_project_metadata(SETTINGS_SECTION, SEARCH_DIRECTORY_KEYS[kind], unique_search_folders(folders, kind == "materials").slice(0, MAX_SEARCH_FOLDERS))


static func discover_files(folders: PackedStringArray, extensions: PackedStringArray, max_files := 512, max_directories := 4096) -> Dictionary:
	var pending := unique_search_folders(folders)
	var paths := PackedStringArray()
	var warnings := PackedStringArray()
	var visited := {}
	while not pending.is_empty():
		var folder := pending[0]
		pending.remove_at(0)
		var key := path_key(folder)
		if visited.has(key): continue
		if visited.size() >= max_directories:
			warnings.append("Library scan limited to %d folders." % max_directories)
			break
		visited[key] = true
		var directory := DirAccess.open(folder)
		if not directory or FileAccess.file_exists(folder.path_join(".gdignore")): continue
		var files := directory.get_files()
		files.sort()
		for file in files:
			if file.begins_with(".") or file.get_extension().to_lower() not in extensions: continue
			if paths.size() >= max_files:
				warnings.append("Library scan limited to %d files." % max_files)
				return {"paths": paths, "warnings": warnings}
			paths.append(folder.path_join(file))
		var children := directory.get_directories()
		children.sort()
		for child in children:
			if not child.begins_with(".") and not directory.is_link(child): pending.append(folder.path_join(child))
	return {"paths": paths, "warnings": warnings}
