# What's New

New features, improvements, and fixes in GDDraw, with the latest version first. Scroll down for earlier releases.

## 0.5.1 — Updater restart fix

- Fixed a rollback that could occur when Godot imported GDDraw's icons during an update restart. After GDDraw verifies the installed update, **What's New** opens automatically.

## 0.5.0 — Material painting, smarter imports, and model tools

Paint complete materials, including self-lit emissive details, in 2D and on compatible 3D objects. Import packed textures from `.blend` files without installing Blender, and create paint-ready objects without leaving GDDraw.

### Materials and texture painting

- Paint **Albedo, Roughness, Metallic, Normal, AO, Height, and Emission** together with Brush, Eraser, and Fill. Material layers support editable coverage, opacity, groups, selections, placement, and undo/redo; replace a material without repainting its coverage.
- **Emission painting:** add self-lit scales, signs, and screens with maps, color, and strength. Preview emission alongside the other channels; HDR brightness survives saves and material exports. Older materials keep emission off by default. See [Materials](materials.md) for controls and scene-glow setup.
- Paint across compatible objects and repeating UV boundaries while retaining imported tint and surface settings. Shared Albedo textures can have separate stacks when surface settings differ.
- Double-click a material or choose **Quick adjustments** for available tint, placement, repeat, parallax, and surface displacement. Apply/Cancel, changed-value indicators, tile settings badges, and **Reset Material** manage adjustments without changing the library asset.
- Preview assigned channels with shared zoom, pan, and fit controls. Thumbnails show authored displacement; aligned controls and clearer sections improve editing. Compact **Color / Material** and **Pixel / AA** buttons highlight the active modes. New materials and re-imports clear stale previews.
- Save editable artwork in `.gddraw`; export channel textures and a reusable Godot material, or **Export & Assign** to 3D objects. Later saves can update existing paths and reuse unchanged outputs. PNG exports contain flattened Albedo only.

See [Materials](materials.md) for painting, adjustments, and export.

### Easier material imports, including .blend files

- **Import packed image textures directly from `.blend` files without installing Blender.** Review the recovered maps, choose their channels, and create a material ready to paint with in GDDraw.
- Bring in individual images, whole texture folders, or ZIP packs. Automatic filename matching groups related maps and recognizes common channel names; **Use Suggested Maps** helps fill missing channels while leaving uncertain matches reviewable. Smoothness enables Roughness **Invert**, and DirectX normals convert automatically.
- Emission and emissive filenames populate the new channel automatically. Supported Godot materials and static Blender model imports retain supported emission color/maps and strength.
- Use the refresh icon beside **Source** to reopen texture assignments for the same folder, files, ZIP or `.blend`. Matching map choices are restored, and applying changes retains material settings. Channel file pickers start in the source folder; packed images stay in memory until the material is saved.
- Link existing project materials without moving their files. UID tracking and **Locate File** help maintain references; removing a library entry preserves the source files. The library starts empty, ready for your own materials.

Material-library `.blend` import recovers packed images; that workflow does not convert Blender shader graphs or procedural effects. See [Importing materials](materials.md#importing-a-material) for supported inputs and the review workflow.

### Faster 3D setup and model tools

- Use **Create CSG…** or **Create Mesh…** in the empty 3D view. **Add to current scene** supports undo/redo; **Create new scene** saves a `.tscn` and opens a separate tab, preserving existing scenes and unsaved changes. Objects open ready for painting with configurable texture resolution and mesh detail.
- Create editable CSG boxes, spheres, and cylinders, or Mesh primitives: Box, Capsule, Cylinder, Plane, Prism, Quad, Sphere, and Torus. Painting resolution and geometry detail are independent.
- Drag FBX, GLB, or glTF models into the 3D editor through editor undo. Meshes with empty material slots can use the confirmed material/texture creation flow.
- Drop supported **static `.blend` models without installing Blender**, including a folder containing one model. Background import recovers saved meshes, UVs, hierarchy, and supported Principled/packed-image materials, with cancellation and conversion notes. Save the destination scene to retain embedded resources; rigs, modifiers, and procedural effects require an evaluated GLB/glTF export. See [Static Blender models](3d-painting.md#import-a-static-blender-model-without-blender).
- Open **Model tools and status** for edge preparation, subdivision, and displacement guidance. A colored dot highlights warnings; unsupported meshes, including skinned meshes, explain their limitations.
- Disable/re-enable displacement per painted surface without changing the library material or losing Height. Displacement and parallax are independent; parallax defaults off for new imports. Exported displacement works outside GDDraw without the plugin.

See [Create a painting primitive](3d-painting.md#create-a-painting-primitive) and [Painting in 3D](3d-painting.md).

### Desktop capture and image clipboard

- Snip a region anywhere on the visible desktop with the **camera** beside Selection's clipboard controls or **Edit > Capture Screen…**. Each monitor keeps its picture in place, with shared selection across displays and support for different scaling. A compact confirmation shows the copied image size and paste shortcut, then fades without taking focus. Escape/right-click cancels without changing artwork or either clipboard.
- Copy canvas pixels, rendered text images, and desktop snips into GDDraw's internal image clipboard, then paste into artwork or stage a Custom fill source. Changed system clipboard images take priority over an older internal selection. This workflow uses GDScript and Godot APIs; export PNGs to transfer artwork to other applications.
- Paste into the default empty Base in a blank document, or into a new Paint layer above the selected layer in existing artwork. Move, scale, or rotate before confirming with Enter. Layer creation, placement, and any accepted canvas resize undo together; Escape cancels the complete paste.

See [Desktop capture](tools.md#capture-a-desktop-region) and [Image clipboard](tools.md#copy-images-between-applications) for the workflow and platform support.

### Bug fixes

- Fixed Layers controls: lock/visibility stay aligned with long names, **Delete** stays inside its toolbar, and row/toolbar lock states stay synchronized. Visibility, disclosure, and drag actions avoid accidental renaming.
- Fixed the 3D preview gizmo staying on the previous object after selecting another object in Layers. It now follows selection immediately, including parents with multiple material surfaces and objects sharing a texture.
- Fixed keyboard focus handling: GDDraw no longer intercepts copy/paste, duplication, file commands, or text editing while Godot's Scene tree, 3D viewport, Inspector, or another control has focus. Hovering GDDraw does not override another control's keyboard focus.
- Fixed hidden or captured cursors surviving import/rescan dialogs and focus changes. Interrupted navigation releases the pointer so Godot's main editor stays usable without an extra right-click or switching applications.
- Undo and redo retain the material you are browsing, including its quick-setting drafts and preview navigation, while restoring painted marks and layer values.
- PNG **Save As** updates the visible material while protecting other objects sharing it. Partial assignments beneath a mesh-wide override require review of affected surfaces.
- Improved startup ordering keeps icon imports and test-only scripts from causing addon startup parse errors.

### Performance

- Visible/nearby material thumbnails load on demand and stay cached when adding or removing entries. Painting reuses channel textures and updates affected regions; loading text, progress bars, and status indicators show brush preparation.

### Preferences and upgrading

- Browse documentation through expandable pages and subsections. Filtering reveals matching topics, section links jump to their heading, and Back/Forward retain section destinations. Pages start compact with their subsections collapsed.
- Add search folders for **materials, palettes, and fonts** under **Preferences > Files**. Import/edit dialogs show file locations; material copies can be saved beside the original.
- Brush and Text maximum sizes default to **256 px** and can be raised to **1,024 px** under **Preferences > Tools**. Brush > Material provides a maximum displacement setting, defaulting to **1.0** and adjustable up to **10.0**.
- Existing layered projects remain readable. Save the Godot scene after assigning exported materials, adding objects to an existing scene, or preparing geometry to retain those changes.

Learn more in [Layers](layers.md), [Preferences](preferences.md), and [Saving and Files](saving-and-files.md).

## 0.4.0 — Palettes, editable tools, and flexible panels

### Palettes for drawing and texture painting

- Create palettes, add colors with Godot's color picker, and edit or remove individual swatches.
- Remove focused swatches with Delete or use Edit/Remove Selected Color in the palette menu. Palette-local Undo/Redo reverses swatch edits independently of artwork history.
- Import GIMP `.gpl` palettes and RGB/RGBA `.hex` or `.txt` files, with or without a leading `#` on hex colors.
- Save palettes as standard RGBA HEX files. Export separate RGB or RGBA copies for use in other applications.
- Support bundled starter HEX palettes from `addons/GDDraw/resources/palettes`, with Save as Copy and per-project Hide/Restore actions.
- Show author credits and links beneath attributed palettes. Saved user copies retain their original author credit in the project collection.
- Optionally enable HEX/GPL visibility in Godot's FileSystem from Preferences > Files > Palettes, preserving existing editor-wide text extensions.
- Choose a palette folder under **Preferences > Files > Palettes**, defaulting to `res://gddraw/palettes`. Palettes are discovered on startup, and successful saves, exports, and imports refresh the folder.
- Use left-click for foreground and right-click for background. Choose small, medium, or large swatches, or horizontal rows with hex values.

See [Palettes](palettes.md) for editing, file formats, and keyboard controls.

### Editable Gradient and Text layers

- Draw linear or radial gradients with the new **Gradient** tool (`G`), between Paint Bucket and Shapes. Release the drag to create an editable Gradient layer.
- Adjust endpoints on the canvas or edit colors, positions, and opacity in the Gradient panel. Add, duplicate, and delete intermediate stops. Drag away from existing handles to create another gradient.
- Keep Text editable in its own layer, with font, content, layout, rotation, colors, and optional background fill preserved. Select the layer to resume editing; with Text active, click the letters or text box to reopen its handles.
- Preview Text background-fill changes immediately. Text controls remain in the top bar and canvas editor.
- Choose the default output for Text and Gradients under **Preferences > Tools**. Both default to new editable layers; raster output remains available.
- Save `.gddraw` projects to retain editable tool layers, selection masks, and embedded Text fonts. PNG output remains flattened. Layer thumbnails have small type indicators, and context menus provide explicit rasterization.

Learn more in [Gradients](gradients.md), [Text](tools.md#text), and [Saving and Files](saving-and-files.md).

### A configurable right-side workspace

- Toggle Layers and Palettes independently. A blue rail button means its panel is open, even when another tab is active.
- Reorder tabs by dragging, move panels between groups, or split groups horizontally or vertically. Placement, tab order, and open states are remembered for persistent panels.
- Use the panel placement menu or **View > Reset Panel Layout** to reorganize the workspace. Compact Godot-style arrows navigate overflowing tabs.
- Keep the Gradient button available through **Preferences > Tools > Gradients > Always show Gradient panel button**. Selecting Gradient or starting a gesture reveals its helper panel.
- On ordinary layers, the Gradient panel previews the next gradient using current foreground/background colors. Existing Gradient layers and active drafts retain their edited stops.

See [Interface](interface.md) and [Preferences](preferences.md).

### Layer workflow improvements

- **Shift-click** selects a range; **Ctrl-click** toggles individual layers. Right-click offers Show, Hide, Lock, Unlock, Duplicate, Group, and Delete for the selection.
- Drag selected layers together to reorder them or move them into groups and subgroups. Relative stacking order is preserved, and selected descendants travel with their selected parent only once.
- Bulk edits and moves each use one undo step. Locks and the final paint layer remain protected. Delete confirmation counts all affected layers and groups, including nested contents.
- Starting Brush, Fill, or a shape on a selected Text or Gradient layer creates a paint layer above it. The editable original remains intact, and creation plus drawing share one undo step. Canceled or ineffective gestures leave no empty layer.
- Eraser still requires a paint layer or explicit rasterization. Selecting a tool, panning, or sampling a color does not create layers.

See [Layers](layers.md) and [Shortcuts](shortcuts.md).

### Continuous painting across 3D objects

- Hold a Brush or Eraser gesture across imported objects and compatible material slots, including different texture targets. Each target uses its remembered selected layer and native resolution.
- Undo or redo the whole gesture as one action, including strokes that leave and revisit a target.
- Misses and disconnected surfaces break interpolation instead of drawing a line across unrelated texture areas. Hidden objects, locks, UV validation, and Target Lock continue to apply.
- Target handoffs reuse painting state and avoid repeatedly rebuilding the Layers tree during a stroke.

See [Painting in 3D](3d-painting.md).

## 0.3.0 — Layers and multi-object painting

### Layered artwork

- Build artwork with paint layers and nested groups in a shared Layers panel, available in 2D, 3D, and both split layouts.
- Organize layers with names, thumbnails, filtering, drag-and-drop reordering, visibility, opacity, and locking. Duplicate, copy, paste, and merge layers through their context menus.
- Save editable artwork as a `.gddraw` project, preserving layers and groups. PNG output uses the combined visible result.
- Keep layer pixels beyond the canvas edges and bring them back into view when resizing the canvas. Layer operations participate in undo and redo.

Learn more in [Layers](layers.md) and [2D Drawing](2d-drawing.md).

### Paint an imported hierarchy

- Import a selected surface, an object hierarchy, or multiple selected objects into one 3D painting workspace.
- Paint across imported objects and material slots. Objects using the same texture share one layer stack and update together in the preview.
- Use Target Lock to keep painting on the active texture target.
- Enable Scene Sync to follow source-scene transforms and visibility. Reset restores every imported object's preview transform in one press.
- Reopen layered 3D projects with their source scene, relink them to a compatible current scene, or open their layers alone.
- Review texture changes together in the hierarchy save dialog, including original, edited, and split comparisons. Texture rows default to **Save As & Reassign** each time the dialog opens; choose **Save** deliberately to overwrite an existing texture.

See [Painting in 3D](3d-painting.md) and [Saving and Files](saving-and-files.md).

### Workflow improvements

- Toggle the Text tool's background fill on or off: use the background color behind the text, or leave the text box unfilled.
- Choose colors with an updated color picker that more closely matches Godot's familiar controls.
- Enable **View > Navigator** for a miniature canvas preview showing the visible area. Drag inside it to navigate around the artwork.
- Reduce duplicate image and preview-texture memory when many objects share textures, and improve undo/redo responsiveness for large painting sessions.
- Prepare large hierarchy imports in stages with progress and cancellation.
- Read the bundled offline manual through **Help > Documentation**.
- See **What's New** once after a successful built-in update, or revisit the release history through **Help > What's New**.
- Use GDDraw on Godot 4.4 and later.

## 0.2.0 — More drawing tools and built-in updates

### Drawing and creation

- Add raster text with an editable text box, font size, color, alignment, and wrapping. Position the draft before committing it as one undoable edit.
- Fill 2D regions with Solid, Dither, Pattern, or Custom Image styles. Configure repetition, spacing, scale, rotation, and offsets for patterned artwork.
- Choose how shapes grow: Corner to Corner, From Start Point, or From Canvas Center.
- Draw lines, rectangles, and ellipses on compatible 3D surfaces with previews before committing.
- Create textured CSG spheres and cylinders as well as boxes, with configurable collision and creation options.

### Preview and updates

- Use adjustable preview lighting to make surface depth easier to see, or switch to an unshaded view for texture-color inspection.
- Receive stable-release notifications in Help, download and validate an update, then explicitly choose **Install and Restart**. The updater backs up the installed plugin and supports recovery if installation fails.
- Keep project artwork and settings separate from the replaceable plugin package. Generated images default to `res://gddraw/images`.

## 0.1.0 — Initial release

- Draw directly inside Godot with brush, eraser, fill, line, rectangle, ellipse, and eyedropper tools.
- Edit rectangular and lasso selections with copy, cut, paste, movement, flipping, and rotation. Crop, trim, and scale images with undo and redo.
- Use mirror drawing, a configurable grid, snapping, transparency checkerboards, and tile previews.
- Create, open, and save PNG artwork, then create a `Sprite2D` or textured `CSGBox3D` from a saved image.
- Paint albedo textures on supported meshes and CSG surfaces with usable UVs. Preview UV overlays and use editor-style 3D navigation.
- Work in 2D, 3D, or horizontal and vertical split views, with linked texture and model feedback.
- Protect unsaved work with Save, Discard, and Cancel transitions, and restore the independent 2D workspace after a 3D painting session.

New to GDDraw? Start with [Getting Started](getting-started.md).
