# Saving and Files

GDDraw distinguishes flattened image output from editable layered project data.

## PNG files

PNG is the final visible image for a single paint target.

- **Save** writes to the current PNG destination.
- **Save As** chooses a new PNG destination.
- PNG output merges visible layers and groups using their opacity.
- Content outside the canvas boundary is not part of the exported image.

PNG cannot preserve the editable layer hierarchy.

## Layered projects

Choose **File > Save Layered Project** to write a `.gddraw` document. It preserves:

- Paint layers and nested groups.
- Editable Gradient layers, including color stops, endpoints, and fixed selection masks.
- Editable Text layers, including text, embedded font data, layout, colors, and fixed selection masks.
- Material layer source snapshots, coverage masks, and texture placement, when present.
- Layer pixels and out-of-canvas bounds.
- Names, order, visibility, opacity, and locking.
- Per-target canvas dimensions.
- Active target and layer selection.
- 3D hierarchy and material bindings.
- Eraser baselines required for restored 3D texture editing.

For 3D projects, mesh geometry remains in the Godot Scene and is not silently duplicated into the layered file.

Layered documents now use format version 8 to preserve height, normal/AO maps and imported albedo tint groups.
This version reads older version 1/2/3/4/5/6/7 files; older plugin builds cannot open
version 8 files. PNG exports remain
flattened albedo images and do not retain editable layers or other surface channels.
Converted 3D material targets use **Export & Assign** in the save review. This writes
six PNG channels (albedo, roughness, metallic, normal, AO, height) plus a fresh `.tres` and assigns it to all listed bindings with
editor undo support. Existing assets remain untouched. **Save the Godot scene** to
persist that assignment. `.gddraw` saves editable artwork independently; saving only
the layered project does not apply the material. Reattachment accepts the original
or a recorded exported surface and checks its properties and UV placement.

For 2D material documents, **Export material…** in Materials writes the same output
resources without scene assignment. Existing destinations are protected in both
workflows; use a fresh material name for each export.

Bindings sharing an original PNG can have separate stacks when their surface
settings differ. Their original shared PNG is protected: Color saves require a new
destination and assign it to every matching binding in that stack. Reopened legacy
shared artwork is copied into the new stacks; save the layered project afterwards.

See [Materials](materials.md) for the 2D/3D coverage-painting workflow and current
material export limitations.

## Closing a document

**File > Close** closes or discards the current drawing session; it does not minimize the GDDraw bottom panel. Dirty documents receive Save, Discard, and Cancel protection.

During a 3D hierarchy session, use **Stop Editing** for the consolidated texture review. Ordinary File-menu Save commands are disabled or redirected appropriately so one texture cannot be saved accidentally while other edited targets are overlooked.

## Drag-and-drop

- Drop images into a layered 2D document to create new paint layers.
- Drop images directly into the Layers tree to control their placement.
- Drop Godot Scene nodes into the 3D view to inspect their compatible hierarchy.
- Dragging a complete hierarchy discovers every compatible descendant instead of stopping at the first texture.

## Project storage

By default, project-owned files are separated from replaceable plugin files:

- `res://addons/GDDraw/` contains installed plugin code, icons, and this manual.
- `res://gddraw/images/` contains generated or saved PNG files.
- `res://gddraw/fonts/` is the default custom-font discovery folder.
- `res://gddraw/materials/` is the default Material library folder, configurable in Preferences > Files > Materials. Bundled materials in `res://addons/GDDraw/resources/materials/` are scanned as well.
- `res://gddraw/palettes/collection.json` stores imported [palettes](palettes.md),
  stable IDs, order, draft snapshots, and the active palette independently of artwork and layout.
- Plain `.hex` files store RGBA colors; names remain in the internal collection. The default folder
  is `res://gddraw/palettes`, configurable under Preferences > Files > Palettes.
  Palette Save offers Save Changes and Save as New. Export HEX offers RGB or RGBA
  copies. GPL/TXT/legacy GDDraw originals are kept when converted to HEX.
- `res://gddraw/brushes/` is reserved for file-backed brush assets; parameter-only presets use project editor metadata.
- `user://gddraw/updates/` stores explicitly downloaded update staging and recovery data.

Folders are created lazily when an operation actually needs to write into them.

Use **Edit > Preferences > Files** to change the default blank-canvas dimensions,
PNG save folder, custom-font folder, or palette folder. See [Preferences](preferences.md)
for when each default applies and which settings leave existing documents unchanged.

## Safe updates

Use **Help > Check for Updates** to perform a manual release check. Downloading and installing remain separate explicit actions. A validated update is staged before **Install and Restart** replaces the complete plugin package.

User-created assets under `res://gddraw/` are outside the replaceable plugin package and are not removed by the updater.
