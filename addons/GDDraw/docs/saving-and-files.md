# Saving and Files

Choose output by what you need to keep:

- **PNG** is flattened color/Albedo for one target.
- **`.gddraw` layered project** retains editable artwork and material data.
- **Material export** creates a Godot `.tres` and its channel textures.
- **Godot scene save** retains object creation, prepared meshes, and material assignments.

## PNG files

PNG is the final visible color/Albedo image for a single paint target.

- **Save** writes to the current PNG destination.
- **Save As** chooses a new PNG destination.
- PNG output merges visible layers and groups using their opacity.
- Content outside the canvas boundary is not part of the exported image.

PNG cannot preserve the editable layer hierarchy, Roughness, Metallic, Normal, AO, Height, or Emission. Use material export for those channels.

For 3D **Save As & Reassign**, GDDraw assigns a new local material rather than changing a material shared by other objects. An existing mesh-wide override must include every affected surface in the reviewed hierarchy; a hidden per-surface assignment is not treated as success. Save the scene to retain reassignment.

## Layered projects

Choose **File > Save Layered Project** to write a `.gddraw` document. It preserves:

- Paint layers and nested groups.
- Editable Gradient layers, including color stops, endpoints, and fixed selection masks.
- Editable Text layers, including text, embedded font data, layout, colors, and fixed selection masks.
- Material layer source snapshots, coverage masks, and texture placement, including floating-point Emission data when present.
- Editable Albedo tints, parallax choices, saved material defaults, and surface displacement overrides.
- Layer pixels and out-of-canvas bounds.
- Names, order, visibility, opacity, and locking.
- Per-target canvas dimensions.
- Active target and layer selection.
- 3D hierarchy and material bindings.
- Eraser baselines required for restored 3D texture editing.

For 3D projects, mesh geometry remains in the Godot Scene and is not silently duplicated into the layered file.

GDDraw 0.5.0 reads layered formats 1–11. New coordinated documents use format 9, format 10 when editable material adjustments need their original maps and defaults, or format 11 when Emission data is present. Documents without emission retain their existing format requirements. Older plugin builds may not read newer formats. Saving a layered project does not export textures or assign a scene material.

## Material export and updates

For a 3D Material target, **File > Save** or **Export Painted Material…** opens the combined review. The first **Export & Assign** uses a new `.tres` destination and writes Albedo, Roughness, Metallic, Normal, and AO as PNG, plus floating-point Height and RGB Emission as EXR. Emission brightness above 1 survives export. Displacement exports contain GDDraw's embedded shader; other exports use `StandardMaterial3D`. Both render without GDDraw installed.

Assignments affect every binding listed for that target and use editor undo. Save the Godot scene afterwards. Reopening the `.gddraw` checks the original or recorded exported material and its placement before reattaching it to the scene.

Later saves offer **Update & Assign** at the recorded material path and UID. Changed textures are written into a new revision folder; unchanged channel outputs can be reused. Older texture revisions remain available for undo and use disk space. If the destination was moved or edited outside GDDraw, choose a new export destination rather than overwriting an unverified file.

For 2D Material documents, **Export Painted Material…** writes the same resources without scene assignment. Later saves offer **Update Material**. These outputs become available to Godot's Inspector and can be linked into the library.

Artwork undo belongs to GDDraw; material-assignment undo belongs to Godot's editor. Undoing an assignment does not roll back an already written `.tres` or texture file. Other scenes referencing an updated shared `.tres` will see that update when loaded.

Bindings sharing an original PNG can have separate stacks when their surface settings differ. Their original shared PNG is protected: Color saves require a new destination and assign it to every matching binding in that stack. Reopened legacy shared artwork is copied into the new stacks; save the layered project afterwards.

Keep **Save layered project** checked in the review for continued editing. See [Materials](materials.md) for channel previews, assignment review, and update limits.

## Closing a document

**File > Close** closes or discards the current drawing session; it does not minimize the GDDraw bottom panel. Dirty documents receive Save, Discard, and Cancel protection.

During a 3D hierarchy session, use **Stop Editing** for the consolidated texture review. Ordinary File-menu Save commands are disabled or redirected appropriately so one texture cannot be saved accidentally while other edited targets are overlooked.

## Drag-and-drop

- Drop images into a layered 2D document to create new paint layers.
- Drop images directly into the Layers tree to control their placement.
- Drop Godot Scene nodes into the 3D view to inspect their compatible hierarchy.
- Dragging a complete hierarchy discovers every compatible descendant instead of stopping at the first texture.
- Drop model resources into the 3D view to add a scene instance and start import; external FBX, GLB, and glTF files are supported directly.
- Drop texture folders, images, ZIP packs, packed `.blend` files, or supported project materials into the Materials list. Image imports create a draft; project materials are linked without moving their files.

## Project storage

By default, project-owned files are separated from replaceable plugin files:

- `res://addons/GDDraw/` contains installed plugin code, icons, and this manual.
- `res://gddraw/images/` contains generated or saved PNG files.
- `res://gddraw/fonts/` is the default custom-font discovery folder.
- `res://gddraw/materials/` is the default Material library folder, configurable in Preferences > Files > Materials. Additional configured folders are scanned too. The addon ships no material assets or presets.
- `res://gddraw/materials/library.json` records linked/hidden material entries and their resource identities. Keep it with the project; removing an entry does not delete its source material or textures.
- `res://gddraw/palettes/collection.json` stores imported [palettes](palettes.md), stable IDs, order, draft snapshots, and the active palette independently of artwork and layout.
- Plain `.hex` files store RGBA colors; names remain in the internal collection. The default folder is `res://gddraw/palettes`, configurable under Preferences > Files > Palettes. Palette Save offers Save Changes and Save as New. Export HEX offers RGB or RGBA copies. GPL/TXT/legacy GDDraw originals are kept when converted to HEX.
- `res://gddraw/brushes/` is reserved for file-backed brush assets; parameter-only presets use project editor metadata.
- `user://gddraw/updates/` stores explicitly downloaded update staging and recovery data.

Folders are created lazily when an operation actually needs to write into them.

Use **Edit > Preferences > Files** to change the default blank-canvas dimensions, PNG save folder, font folders, palette folders, or material libraries. See [Preferences](preferences.md) for when each default applies and which settings leave existing documents unchanged.

## Safe updates

Use **Help > Check for Updates** to perform a manual release check. Downloading and installing remain separate explicit actions. A validated update is staged before **Install and Restart** replaces the complete plugin package.

User-created assets under `res://gddraw/` are outside the replaceable plugin package and are not removed by the updater.
