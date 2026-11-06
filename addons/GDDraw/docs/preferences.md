# Preferences

Open **Edit > Preferences** to configure GDDraw drawing, view, and file behavior. Changes apply immediately. File defaults and selected workspace preferences are remembered through Godot's project editor metadata.

> **Screenshot placeholder:** Show Preferences with the Tools, View, and Files tabs visible, including the Brush and Gradients sections under Tools.

## Project-specific settings

Remembered Preferences apply to the current Godot project rather than every project opened by the editor. This prevents one project's asset folders, canvas defaults, or display choices from unexpectedly changing another project.

Changing a default does not rewrite existing drawings, textures, or saved files. It affects new documents or later operations as described below.

Close Preferences with the **Close** button or `Escape`. Values are updated as their controls are changed; there is no separate Apply button. Brush settings and several grid controls describe the active dock state, while the Files defaults, checkerboard colors, and grid snapping choice are saved as project-specific preferences.

## Tools tab

The Tools tab groups settings by tool. The Brush section retains the existing draw mode, hardness, and stroke-overlap controls.

### Draw Mode

- **Pixel Perfect** aligns brush coverage to exact image pixels and produces crisp edges.
- **Antialiasing** enables smoother partial coverage around the brush edge.

The selected mode also appears in the contextual Brush options bar.

Draw mode, hardness, and stroke overlap affect the active GDDraw dock. Save a custom Brush preset when a reusable brush configuration is needed. The size limits below are remembered for the project.

### Hardness

Hardness controls the falloff of the antialiased brush from `0%` to `100%`. It is hidden when Pixel Perfect mode is active because crisp pixel coverage has no antialiased falloff.

### Allow Stroke Overlap

When enabled, repeatedly passing over a pixel during one continuous stroke can build additional color or opacity. Disable it when one stroke should apply consistent coverage regardless of how often its path overlaps itself.

See [Tools](tools.md) for the other Brush options and their drawing behavior.

### Brush size and Material

**Brush > Maximum size** defaults to **256 px** and can be raised to **1,024 px**.
It controls the normal size range for color brushes, material brushes, and the
eraser. Large brushes can take considerably longer to paint.

The **Material** subsection lives under Brush. **Maximum displacement** defaults
to **1.0** and can be raised to **10.0** mesh-local units. This changes the amount
range in material authoring and preview controls, not brush diameter. Strong
displacement can stretch or intersect the mesh; Preserve edges does not prevent
interior deformation. The initial amount for a new material remains 0.08.

These are editing limits, saved for the current project. Lowering them does not
change current tool values, saved presets, or existing materials. A loaded value
above the preferred maximum remains available until reduced; the control then
returns to the preferred range. Values cannot exceed the application ceilings.
Each limit has an information tooltip and a **Reset** button for its default.

### Gradients

**Always show Gradient panel button** is off by default. Enable it to keep the
right-side Gradient button available with any tool or layer. Enabling it alone does
not force the panel open; its open state and placement are saved with the project layout. An
already-open contextual Gradient panel retains its position when enabled.
Selecting the Gradient tool or starting a gradient gesture opens its helper panel.
On ordinary layers, the panel previews the next gradient using current foreground
and background colors. Saved Gradient layers retain their own stops.

**Default output** is saved for the current project:

- **New Gradient Layer** (default) creates an editable layer when a canvas drag ends.
- **Paint on Current Layer** applies pixels to the selected paint layer.

Existing Gradient handles always edit their own layer. A new drag on a selected
Gradient layer creates another editable layer; pixel painting requires explicit
rasterization. Changing this preference does not alter an in-progress preview.

Linear/Radial and Reverse remain in the toolbar. Use Layers for overall layer
opacity and the Gradient panel for individual stop colors and opacity. Set a
stop's opacity to zero for a fade to transparent.

### Text

**Maximum size** defaults to **256 px** and can be raised to **1,024 px**. This
project preference controls the font-size range in the toolbar. Existing Text
layers keep their saved size even when it exceeds the preferred maximum. Larger
text can take more memory and time to rasterize. **Reset** restores the default
limit without resizing existing text.

**Default output** is saved for the current project:

- **New Text Layer** (default) creates an editable layer when text is committed.
- **Paint on Current Layer** commits raster text to the selected paint layer.

Existing Text layers remain editable regardless of this preference. New boxes on
a selected Text layer create another editable layer; use **Rasterize Text Layer**
for direct pixel painting. A preference change applies after any active draft
finishes. Text editing controls remain in the top toolbar.

## View tab

### Grid

- **Show** displays the 2D image grid once zoom is high enough for its cells to remain readable.
- **Snap** constrains brush strokes, shape endpoints, and selection geometry to grid-cell boundaries. Snapping can remain active even when the grid is hidden.
- **Size px** sets the grid-cell size in image pixels.
- **Min px** sets the minimum displayed cell size before the grid becomes visible at the current zoom.
- **Color** changes the grid-line color and alpha.

### Transparency

The Light and Dark colors control the checkerboard shown behind transparent pixels. These are display settings only; changing them does not alter image pixels or exported PNG files.

Select **Reset** to restore the neutral default checkerboard colors.

## Files tab

### Materials

Choose the project material folder (default `res://gddraw/materials`). It is scanned
recursively along with any additional folders you configure. No materials are bundled.
New materials and saved copies go into the project folder. The folder is remembered
per project and created only when saving.

Use **Add folder…** to include other project material
libraries, such as `res://bk_assets/materials`. Each row can be edited, browsed, or
removed. Absolute paths inside the project are stored as portable `res://` paths.
Library discovery lists supported Godot `.tres`/`.res` resources. To use a BlendKit
`.blend` download, drag it into the Materials list to import its packed textures
without installing Blender, then create a Godot material. Imported resources in added
folders appear after Godot refreshes its filesystem; **Refresh Materials** also
rescans them. The original material files are referenced in place.

Additional folders are remembered per project and do not change the default save
folder. Scans include subfolders, deduplicate overlapping roots, and skip hidden
folders, directory links and `.gdignore` folders. Missing roots are not created.
Discovery is bounded to 512 matching files and 4,096 folders per resource category.


### Default Canvas

Width and height determine the starting dimensions of newly created blank GDDraw documents.

- The default is `128 × 128 px` unless changed.
- Each dimension is limited to GDDraw's supported `1–4096 px` canvas range.
- Updating these values does not resize the current document.
- Existing `.gddraw` files and imported PNGs retain their saved or native dimensions.
- Use **Image > Resize Canvas** or the document context menu when the current document itself must change.

### Default Save Location

This folder is offered when saving new PNG files. The initial value is `res://gddraw/images`.

- Enter a `res://` project folder or select the folder button to browse. The destination must remain outside `res://addons/GDDraw`.
- Project overrides are remembered.
- GDDraw does not create a missing folder merely because Preferences was opened.
- A missing valid folder is created only when an image is actually written.
- Changing the default does not move or rename existing PNGs.
- **Save** continues using an existing document's current path; the default primarily affects new **Save As** destinations and generated image assets.

Keeping generated artwork outside `res://addons/GDDraw` ensures plugin updates can replace the installed package without touching project-owned images.

### Fonts

The font folder controls where the Text tool discovers project-specific custom fonts. The initial project folder is `res://gddraw/fonts`.

- Project `res://` folders and supported external filesystem folders can be selected.
- Existing overrides are preserved.
- Scanning does not create a missing folder.
- Supported formats are TTF, OTF, WOFF, and WOFF2.
- Fonts remain in their selected location and are not copied into GDDraw.
- Reopen the Text font selector after adding files so its available choices can refresh.

**Add folder…** adds more project or external font locations.
All custom font folders are searched recursively, with overlapping paths listed
only once. Adding folders preserves the selected font even if the list order
changes. Removing a folder does not change the font already used by the current
text tool or existing text layers.

### Palette folder and view

**Files > Palettes** chooses the scan and default save folder, initially
`res://gddraw/palettes`. Project and absolute folders outside `addons/GDDraw` are
supported. Save writes RGBA `.hex`; Export HEX offers RGB or RGBA copies.
Startup scans HEX, TXT, GPL, and legacy `.gddrawpalette` files; the
palette menu also offers Rescan. Scanning does not create missing folders.
Use **Add folder…** for other project or external palette locations.
The default folder and additional folders are scanned recursively, and palette
sources are linked in place. Removing a search folder stops future discovery
there; palettes already in the saved collection and their unsaved edits remain.
Palette tile size or horizontal-row view is remembered through the palette menu.
**Show palette files in Godot's FileSystem > Enable** opens a confirmation.
**Continue** adds missing HEX/GPL
extensions to Godot's editor-wide text file list and refreshes the FileSystem.
It preserves existing extensions, applies across projects, and remains enabled
when GDDraw is disabled. This is optional; GDDraw loads palettes independently.
The button reads **Enabled** when both extensions are already registered.
**Cancel** leaves editor settings unchanged. Preference tabs scroll when their
contents exceed the available space, with focused controls brought into view.
See [Palettes](palettes.md) for editing, saving, and source-update behavior.

## Other remembered workspace settings

Some frequently adjusted controls are remembered automatically even though they do not appear as fields in the Preferences overlay. These include Split View orientation and ratios, linked hover state, Layers panel expansion and width, preview-light settings, transform-gizmo visibility, and 3D grid visibility.

These values affect workspace presentation and do not modify document pixels or source Scene resources.

## Resetting defaults

Transparency colors provide a dedicated Reset action. Other fields can be returned manually to the documented defaults.

GDDraw does not currently provide one destructive “Reset All Preferences” button. This avoids unexpectedly replacing established project folders and other project-specific choices.
