extends RefCounted
## Explicit fixtures for tests that need predictable brushes. Never packaged.
const MaterialLibrary := preload("res://addons/GDDraw/gddraw_material_library.gd")

class FixtureLibrary extends MaterialLibrary:
	func scan(folder: String, additional_folders := PackedStringArray()) -> void:
		super.scan(folder, additional_folders)
		entries.push_front({"name": "Polished metal", "source": Source.create(Color(0.65, 0.68, 0.72), 0.18, 1.0), "scale": Vector2.ONE, "offset": Vector2.ZERO, "repeat": true})
		entries.push_front({"name": "Matte white", "source": Source.create(), "scale": Vector2.ONE, "offset": Vector2.ZERO, "repeat": true})

static func use_library(panel) -> void:
	panel.library = FixtureLibrary.new()
	panel.references = panel.References.new("res://fixture_references/run_%d.json" % Time.get_ticks_usec())

static func install(panel) -> void:
	use_library(panel)
	panel.rescan()
