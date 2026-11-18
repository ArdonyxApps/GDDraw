# 2D Drawing

The 2D workspace combines a movable image canvas, layered pixel content, selections, and image-level operations.

## Canvas and layer bounds

The document canvas is the export boundary. Individual paint layers may contain pixels outside that boundary, including oversized images dragged or pasted into the document.

The canvas outline remains visible so the exported area is always identifiable. Use Selection tools to move, resize, or rotate oversized layer content.

Middle-drag moves the view of the canvas within the 2D drawing panel; it does not move the document canvas relative to its layers.

## Importing images

Drag a PNG or other supported image onto the 2D canvas or directly into the Layers tree.

- Dropping into an active layered setup imports the image as a new layer.
- The inserted layer is selected automatically.
- Oversized images remain at their original size and enter a workflow where Selection controls can position or scale them.
- Dropping into the Layers tree honors the indicated hierarchy placement where valid.

**Paste** (`Ctrl+V`) reuses Base when the document contains only its default empty layer. In an existing document, it creates a new Paint layer above the selected layer, retaining its group. An empty layer within an existing document is preserved. A locked group prevents insertion; a locked layer can receive a new unlocked sibling above it.

Pasted images start as floating content: move, scale, or rotate them, then press **Enter** to confirm. **Escape** cancels the paste and removes its temporary layer. Layer creation, positioning, and any confirmed **Resize & Paste** canvas change are one undo action. Oversized images retain their complete pixels beyond the canvas boundary.

## Editable content and drawing layers

Text and Gradient create editable layers by default. Set their defaults under **Preferences > Tools**. Select a saved Text layer to resume its canvas editor; select a Gradient layer to restore its handles and color-stop controls.

Starting Color Brush, Color Fill, or a shape with an editable layer selected creates a paint layer above it in the same group. Creation and drawing are one undo step, and canceled or ineffective gestures leave no empty layer. Use explicit rasterization when you want to change the editable layer's own pixels, including with Eraser.

Use [Palettes](palettes.md) to choose foreground/background colors. Save as a layered project to retain editable Text and Gradient content; PNG exports the combined visible pixels. See [Layers](layers.md) for multi-selection and grouping.

## Material painting on a flat canvas

Set Brush, Eraser, or Fill to **Material** and choose a source in the Materials panel. Brush and Fill create Material layers as needed; Eraser removes coverage from the selected Material layer. One coverage mask blends all seven surface channels together, including Emission. Selections, layer/group opacity, visibility, and locks apply.

The canvas displays combined Albedo. Use **Preview** in the Materials panel to inspect an assigned map, with zoom and pan, or export review to inspect baked output channels. These controls do not enable individual-channel painting.

Choosing another material affects upcoming strokes. To change an existing layer while keeping its mask, select that layer and use **Replace Selected Layer Material** in the Materials menu. Quick settings use **Apply** and **Cancel** for placement, supported tint, and parallax changes.

Save `.gddraw` to keep this editable data. **Export Painted Material…** creates the surface textures and `.tres`; ordinary PNG output exports Albedo alone. Image resizing, cropping, and albedo-only merges that would discard material data are unavailable while Material layers are present. See [Materials](materials.md).

## Image operations

### Scale Image

Resamples the complete document to new dimensions. Nearest-neighbor is appropriate for pixel art; bilinear interpolation is useful for smoother imagery.

### Resize Canvas

Changes the document boundary. Existing pixels can be retained and anchored according to the resize controls. Layer content is not unintentionally dragged merely because another layer has larger bounds.

### Crop Rectangle

Uses an explicit rectangle to define the new canvas bounds.

### Trim Transparent Bounds

Shrinks the document around visible non-transparent content.

### Crop to Selection

Uses the occupied selected area as the new canvas boundary.

> **Screenshot placeholder:** Show an oversized imported layer extending beyond a clearly visible canvas outline, with Selection handles active and the Navigator visible in the lower-left corner.

## Grid, snapping, and mirroring

The View menu controls the 2D grid and grid snapping. Mirror modes repeat brush and supported tool actions across horizontal, vertical, or both symmetry axes.

## Tile Preview

Tile Preview repeats the current canvas around the main image, helping evaluate seamless textures. The central editable document remains visually identifiable.

## Navigator

Enable **View > Navigator** when zoomed into a large image. The miniature preview displays the complete drawing and a viewport rectangle. Drag the rectangle or click within the Navigator to move to another portion of the document.

## Create a Sprite2D

Choose **Godot > Create Sprite2D** to create a node from the current visible image in the edited 2D Scene. Save the image first when a persistent project texture is required. Node creation integrates with Godot editor undo and redo.
