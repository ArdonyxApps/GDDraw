# Tools

This page describes every drawing and editing tool, its contextual options, and important differences between 2D and 3D use.

> **Screenshot placeholder:** Show the complete tool rail with each icon numbered. Place a second cropped image beside it showing the contextual options row for the Brush tool.

## Shared colors

Foreground and background colors appear in the options bar when the active tool uses them.

- **Foreground** is the primary drawing, outline, and text color.
- **Background** is used by selected shape fills, text-box fill, dithering, and patterns.
- **Swap Colors** exchanges the foreground and background values.
- Recent color swatches provide quick access to previously committed colors.

Both color controls support alpha. Transparent colors can therefore paint, fill, or rasterize partially transparent pixels.

## Color and Material modes

Brush, Eraser, and Paint Bucket share a **Color / Material** button group. Click either option to select it; the highlighted button shows the active painting mode. Color edits ordinary pixel artwork. Material paints shared coverage for Albedo, Roughness, Metallic, Normal, AO, Height, and Emission from the selected library source.

Selecting a material tile enables Material mode. Choosing a palette or recent color returns to Color mode and retains the material for later use. **Strength** in Material mode controls coverage as a percentage; foreground color and alpha do not tint or fade the material stroke. Use its **Albedo tint** quick adjustment where an Albedo texture is available.

Changing the material's **Preview** channel only changes the inspected image. Material painting continues to affect all seven channels. Shapes, Gradient, Text, and ordinary color fills retain their Color workflows. See [Materials](materials.md).

## Brush

The Brush paints the foreground color in Color mode, or material coverage in Material mode, while the primary mouse button or pen is dragged.

### Brush options

- **Size** controls the footprint in image pixels.
- **Square or Circle head** selects the footprint shape.
- **Pixel / AA** buttons select crisp pixel coverage or antialiased soft coverage. AA enables the Hardness control for brush softness.
- **Hardness** adjusts the falloff of an antialiased brush.
- **Touch Pixels** includes every texture pixel touched by the brush footprint.
- **Stroke Overlap** allows repeated passes within one continuous stroke to build additional color. Disable it for consistent one-pass stroke opacity.
- **Lock Alpha** preserves destination alpha, preventing paint from appearing on fully transparent pixels.
- Brush presets store frequently used size and behavior combinations.

Material mode uses the same footprint, hardness, pixel/AA mode, selections, mirroring, and stroke-overlap controls. **Lock Alpha** is a Color-mode control. Brush and Eraser sizes default to a maximum of 256 px; change the editing limit up to 1,024 px in **Preferences > Tools > Brush**.

In 3D, the brush is projected through the model's UV mapping. A held gesture can cross imported objects and texture targets, using each target's selected layer. Undo restores the complete gesture. Target Lock restricts it to the active target. See [Painting in 3D](3d-painting.md).

> **Tip:** For crisp pixel art, use Pixel mode with a square head and integer brush sizes.

## Eraser

The Eraser uses the Brush footprint and most Brush options, but removes or restores pixels instead of adding the foreground color.

- In a normal 2D document, erasing makes affected pixels transparent.
- In a 3D texture session, erasing restores pixels from the texture baseline captured when the session began.
- Layer locking and inherited group locking prevent erasing just as they prevent painting.

In **Material** mode, Eraser removes the selected Material layer's coverage across all its channels, revealing the layers and imported surface beneath it. It does not delete the library material or its source maps.

Color Eraser requires an ordinary paint layer; Material Eraser requires a Material layer. Rasterize a Text or Gradient layer explicitly before erasing its pixels; Undo restores its editable form. Material layers cannot be rasterized into albedo-only pixels without losing their surface channels.

## Paint Bucket

The Paint Bucket replaces an area based on the clicked pixel and the configured tolerance.

### Matching modes

- **Contiguous** fills only the connected region around the clicked pixel.
- **Global** fills every matching pixel in the active layer.
- **Replace Color** replaces the matching source color according to the selected fill settings.
- **Tolerance** controls the maximum per-channel difference. `0%` matches only the exact source color.

### Fill styles

- **Solid** uses the foreground color.
- **Dither** alternates foreground and background colors with a configurable ordered matrix.
- **Pattern** repeats checker, stripe, dot, or configured pattern arrangements.
- **Custom** repeats an imported or pasted image source.

Open Fill Settings to preview and configure fill colors, target behavior, matrix or pattern scale, offset, rotation, filtering, and custom-image color interpretation.

In **Material** mode, Fill uses visible Albedo at the start of the operation for region/tolerance matching and applies solid material coverage. Contiguous and global matching are available; patterns, dithers, and custom color fills belong to Color mode. The Preview dropdown does not change Fill's matching channel.

> **Screenshot placeholder:** Show Fill Settings with the Dither tab selected and its live preview visible. The image should make the distinction between foreground, background, target mode, and preview clear.

## Gradient

The Gradient tool sits below Paint Bucket and above Shapes. Press **G** to select it. Drag a linear or radial gradient and release to apply. Drag existing handles to edit that layer; drag elsewhere to create another. **Escape** cancels an unfinished gesture. **Shift** constrains the angle. Linear/Radial and Reverse stay in the toolbar; output defaults live in **Preferences > Tools > Gradients**. Edit stop colors and opacity in the right panel and overall layer opacity in Layers. Selections and layer locks are respected. See [Gradients](gradients.md) for the full workflow.

## Shapes

The Shapes tool contains Line, Rectangle, and Ellipse modes. Drag to preview a shape and release to commit it as one undoable action.

### Line

Uses the foreground color and current stroke size. Hold `Shift` to constrain the line angle.

### Rectangle and Ellipse

The outline uses the foreground color. The paint-bucket button matches the Text tool's compact fill control:

- **Off** leaves the interior unchanged.
- **On** uses the background color inside a foreground outline.

Use the shared Swap Colors button to reverse the outline and interior colors. Set foreground and background to the same value when a single solid color should cover both the outline and interior.

Shape origin modes are:

- **Corner to Corner** uses the initial and current pointer positions as opposite bounds.
- **From Start Point** treats the initial click as the center and expands symmetrically.
- **From Canvas Center** fixes the shape at the image canvas center.

Hold `Shift` to constrain rectangles to squares and ellipses to circles.

On supported 3D surfaces, Line, Rectangle, and Ellipse preview and commit across compatible UV-connected triangles.

## Text

By default, the Text tool creates a dedicated, editable Text layer. Its controls stay in the top toolbar; it does not open a separate right-side panel.

Under **Preferences > Tools > Text**, set **Default output** to **New Text Layer** or **Paint on Current Layer**. The latter commits raster pixels to the selected paint layer. This preference is saved per project and affects subsequent drafts. Existing Text layers always retain their editable behavior.

1. Drag a text box or click to use the default box size.
2. Type and edit text while the draft remains active.
3. Choose a theme, installed, or project font.
4. Set font size, alignment, wrapping, rotation, text color, and optional box fill.
5. Press `Ctrl+Enter` or select Commit to save the Text layer as one undoable action.

Select a Text layer to restore its text box and toolbar settings. Editing and committing updates that layer. After committing, draw another box to create a new Text layer. Changing tools or layers finishes the current nonempty draft. Click the selected layer's letters or anywhere inside its text box to reopen the editor and handles after committing or canceling. Rotated boxes are supported. Reopening requires the Text tool. Other drawing tools retain your explicit tool choice and start on a new paint layer. Clicking outside the box with Text starts a new draft. Cancel or `Escape` restores the saved text when editing an existing layer.

Text layers retain their font, text, box position and size, rotation, alignment, wrapping, colors, and original selection clipping. Layer opacity and visibility stay in Layers. Save a **Layered Project** to preserve editability and embedded font data. PNG output is flattened. Use **Rasterize Text Layer** in the layer context menu before painting directly on its pixels; Undo restores editability.

The paint-bucket icon in the Text options toggles the text-box background:

- **Off:** the text box remains transparent.
- **On:** the current background color fills the text box.

Changing this option updates the text preview immediately.

Press `Escape` to discard an uncommitted text draft. Copying highlighted characters copies text; copying with no highlighted characters copies the rendered text box as an image selection.

> **Screenshot placeholder:** Show an active text draft with its resize handles and the Text options row. Include the font selector, size, fill toggle, alignment, wrapping, rotation, Commit, and Cancel controls.

## Eyedropper

The Eyedropper samples the visible composited color beneath the pointer and assigns it to the foreground color.

While hovering the 2D canvas, a magnified loupe shows nearby pixels and the exact sampled color. The center pixel is outlined to make the sample location clear.

In linked Split View, hover synchronization can help locate the corresponding UV position before sampling the 2D texture.

## Selection

Selection provides rectangular and freeform Lasso modes. A selected area can be moved, transformed, copied, cut, duplicated, cropped, or deleted.

### Create and transform

- Drag with Rectangular Selection to define an axis-aligned area.
- Draw a closed boundary with Lasso Selection for an irregular area.
- Drag inside a floating selection to move it.
- Drag handles to resize it.
- Use rotation controls for exact-angle rotation.
- Arrow keys nudge one pixel; `Shift+Arrow` nudges ten pixels.
- Press `Enter` to commit or `Escape` to cancel the active floating transform.

### Selection actions

- Flip horizontally or vertically.
- Rotate clockwise or counterclockwise.
- Copy, cut, paste, and duplicate.
- Crop the canvas to the occupied selected bounds.
- Delete selected pixels.

Selections work with layer content that extends beyond the document canvas. This allows oversized imported images to be positioned and transformed while the canvas outline remains the export boundary.

### Capture a desktop region

Use desktop capture to sample visible imagery for artwork, texture experiments, or decals:

1. Click the **camera** beside the Selection clipboard controls, or choose **Edit > Capture Screen…**. GDDraw freezes the visible desktop across connected displays.
2. Drag a rectangle and release to copy the region. Each monitor keeps its picture at its original position and size; selection continues across monitors with different scaling. The overlay shows the output dimensions, and its dimming, border, and instructions are excluded from the copied image.
3. **Image copied to GDDraw clipboard** confirms the capture and shows its dimensions and **Ctrl+V** shortcut, then fades automatically. The notice does not take keyboard focus or block clicks.
4. Use **Ctrl+V** or **Paste selection** in GDDraw, or **Fill Settings > Custom > Paste Image** to stage a repeated fill source.

Capture alone does not paint, resize a canvas, or save a project file. Press **Escape**, right-click, or switch away from capture to cancel and keep both previous clipboards. A completed capture returns keyboard focus to GDDraw's canvas so you can paste immediately.

For a decal image, paste into a Color/Paint layer, use the existing Lasso/Eraser controls to remove unwanted background, and save a PNG. The capture records visible color, lighting, shadows, and perspective; it does not recover a surface's original material maps, unwrap UVs, create a Godot Decal node, or make the sample seamless. Face a surface straight on for less perspective distortion.

Desktop capture is available on supported Windows, macOS, and Linux X11 display servers. macOS requires screen-recording permission; unsupported display servers can use an OS snipping tool followed by GDDraw paste. Capture is limited to 64 megapixels and 16,384 pixels per image side. Different display origins and scaling are handled; a capture crossing displays uses the highest intersected pixel density, with transparent gaps between displays.

### Copy images between applications

Paste accepts a system clipboard image where Godot's display server supports it, or a copied image-file path. A changed external image takes priority over an older GDDraw image copy, including when using **Custom > Paste Image**. Copying/cutting canvas pixels, rendered text images, and desktop snips uses GDDraw's internal image clipboard while preserving the operating system clipboard.

The clipboard workflow uses GDScript and Godot APIs. Godot 4.4 and 4.7 do not expose a system-image clipboard writer, so GDDraw cannot copy image pixels directly into other applications. Export a PNG and open it in the other application to transfer artwork. Text fields retain their normal system clipboard behavior.

Canvas paste follows the document's layer state:

- With only the default empty **Base**, the pasted image uses that layer.
- In an existing document, paste creates and selects a new **Paint layer** directly above the selected layer, retaining its group. An empty layer within an existing document is preserved.
- Move, resize, or rotate the floating image, then press **Enter** to confirm. **Escape** cancels the entire paste, including its temporary layer and any accepted canvas resize.
- One **Undo** removes the paste, its new layer, placement changes, and any accepted **Resize & Paste** change together. Undo also works before confirmation; Redo restores the confirmed result.

External images with different dimensions use the existing canvas-size choice. Choosing **Paste** keeps the canvas size; oversized pixels remain available outside its export boundary. Custom fill staging chooses the copied image as a repeated source for the Fill tool.

Clipboard shortcuts follow keyboard focus: Godot's Scene tree, 3D viewport, Inspector, and text fields retain their own controls while GDDraw is open, even when the pointer is over the addon. Copying an editable layer/group from GDDraw's Layers tree uses its separate layer clipboard. See [Shortcuts](shortcuts.md) for the focus rules and bindings.

## Pan and canvas navigation

Middle-drag pans the 2D canvas regardless of the active drawing tool. The dedicated Pan mode provides the same interaction through primary-button dragging.

The mouse wheel zooms around the pointer. **View > Reset View** restores the default framing. When zoomed or panned beyond the viewport, use the edge scrollbars or Navigator for precise movement.

In 3D:

- Middle-drag orbits.
- `Shift+Middle` pans.
- Mouse wheel zooms.
- Hold the secondary mouse button and use `W`, `A`, `S`, and `D` for freelook.
- `Q` and `E` move vertically.
- `Shift` increases freelook speed; `Alt` decreases it.
- `F` frames the active surface.
