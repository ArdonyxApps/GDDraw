# Troubleshooting

## A Layers visibility button appears unavailable

Check whether Scene Sync is enabled. When live source visibility hides an object, the Scene is an additional visibility gate. Disable Scene Sync to manage the isolated preview entirely from Layers, or make the matching source Scene node visible.

New sessions start with Scene Sync disabled, so ordinary Layers visibility controls should be immediately interactive.

## The model moved after I changed the Scene

Scene Sync is enabled. Disable it to freeze the current private preview state. Reset Preview Orientation restores the session-start transform without modifying the source Scene.

## Painting appears on more than one model piece

The pieces may use mirrored or shared UV coordinates, or several material slots may reference the same PNG. They intentionally display the same underlying texture pixels.

## A 3D object cannot be imported

Verify that it has supported triangle geometry, usable UV1 coordinates, and a compatible material. GDDraw 0.5.0 paints Color artwork or seven-channel Material coverage, including Emission, on supported opaque `StandardMaterial3D` and unmodified GDDraw displacement materials. Arbitrary shaders and unsupported surface effects are rejected with a reason; see [Known Limitations](known-limitations.md).

For an external model drop, FBX, GLB, and glTF are supported directly. Import other formats through Godot's FileSystem first. Keep external texture/buffer dependencies beside the model, and make sure a Godot scene is open for the new instance.

## A new material or texture is requested

The selected surface has no compatible albedo target. GDDraw asks before creating and assigning a `StandardMaterial3D` or PNG. This Scene modification integrates with Godot editor undo and redo.

## A large texture pauses on first selection

The first use may need to initialize image data, a GPU texture, thumbnails, and 3D paint caches. Subsequent target switches reuse cached preview resources. Extremely large textures still require more memory and processing than small pixel-art documents.

## The Materials library is empty

GDDraw ships no sample materials. Use **+** to create/import one, or drag a supported project `.tres`/`.res` into the list. Set the primary library and other search folders in **Preferences > Files > Materials**. A downloaded folder of images or a packed `.blend` file must go through import before it becomes a Godot material resource; a search-folder scan does not create that material for you.

## Import found only one map or split a texture set

Review **Material / resolution** first: a pack can contain separate sets. Channel names such as Albedo/BaseColor, Roughness/Smoothness, Metallic, Normal, AO, Height/Displacement, and Emission/Emissive are recognized. Precision and file-copy suffixes are ignored for grouping, while material numbers, folders, and resolutions stay separate.

If the review says **Additional matching maps found**, inspect the suggested dropdown entries and their tooltips. **Use Suggested Maps** fills empty channels with one candidate; multiple candidates still require a dropdown choice. You can manually choose any supported image from the import selection. Originals are not renamed.

Check the skipped-files list too. Raw EXR/HDR/TIFF and other unsupported formats are not decoded by texture-pack import. Missing channels use their constant or neutral values. A pack containing Emission but no Albedo does not automatically use Emission as its color texture. See [Materials](materials.md).

## A Blender material looks different after import

Packed `.blend` import recovers supported image maps without running Blender. It does not evaluate shader nodes, procedural effects, or node-based adjustments. Review assignments before creating the Godot material. If there are no packed images, export or bake a supported texture set first. Godot procedural textures can supply generated pixels where readable, but GDDraw does not edit their generator controls.

## Selecting a material did not replace an existing painted area

A library selection prepares the next stroke. To retain an existing Material layer's mask and replace its appearance, select that layer and use **Replace Selected Layer Material** in the Materials menu. Quick settings adjust the selected layer or current brush with **Apply** and **Cancel**; full **Edit Material…** changes or copies the library asset instead.

## Albedo tint is unavailable

Quick tint requires an assigned Albedo texture. For a constant-only material, change its Albedo color in **Edit Material…**, using a copy where required. Tint multiplies existing color; it cannot lighten a dark map beyond its original color. The quick-preview tile updates after **Apply**, while the library file stays intact.

## Emission is missing or has no glow

In **Edit Material > Channels > Emission**, check the map or choose a non-black color, then use a strength above zero. **Tint** multiplies the map by the selected color, so black tint suppresses it; **Add** adds color to the map. Inspect the **Material** sphere or choose **Emission** in **Preview** when a map is assigned. The 2D canvas displays Albedo, and constant-only emission is inspected in the Material view.

A self-lit surface does not automatically enable bloom/glow or create a light node. The final scene's renderer, environment, and lighting settings control those effects. Material painting also replaces emission wherever a non-emissive material covers it; erase that Material layer's coverage to reveal the emissive material below.

Ordinary PNG saves contain Albedo only. Use **Save Layered Project** to retain editable emission, or **Export Painted Material…** to write its RGB EXR texture and Godot material with HDR brightness retained. UV2 emission and unsupported Blender emission node graphs remain unsupported; inspect import notes. See [Materials](materials.md) and [Saving and Files](saving-and-files.md).

## Height produces ridges even with displacement disabled

Check **Use parallax** and Height Depth. Parallax shifts texture sampling to simulate relief without moving vertices; strong depth can produce ridges or distorted sampling around steep viewing angles and painted boundaries. Turn parallax off to retain the height map and depth data without that effect, or reduce depth. New texture imports default parallax off.

## Displacement warns about edges or an unsupported mesh

Open **Model tools and status** in the 3D view, or click the Materials status dot/message. **Prepare edges…** works on the current GDDraw object and creates an undoable scene mesh copy where supported. **Subdivide…** adds geometry for detail; it is not an error repair or a UV unwrap. Save the scene after preparation.

Skinned meshes and certain custom vertex data cannot use static edge preparation. Use **Disable displacement for this surface**, or uncheck **Displacement** in quick settings and **Apply**. This suspends the surface's height effects while keeping its height maps, layers, and previous settings; the library asset stays unchanged. Re-enable it through the same controls. Save the painted material and layered project to retain the choice. **Reset Material** resets brush/layer adjustments; it does not remove this object-level override.

Hiding **View > Show displacement (preview only)** changes display, not saved material settings or compatibility. For precise direct painting, remember that the brush hits the undisplaced mesh. See [Materials](materials.md) for preparation limits.

## Displacement looks coarse or I need more painting detail

Geometry and texture detail are different. Subdivision adds vertices for displacement but does not add texture pixels or smooth the original outline. A higher texture resolution gives existing UV islands more pixels; it cannot separate overlapping islands. UV unwrapping/repacking is an external modeling step. Material layers protect unsupported resizing that would discard their data.

## A saved PNG lost the surface detail

PNG contains flattened Albedo only. Use **Export Painted Material…** or **Export & Assign** to save all surface channels and a Godot material, and `.gddraw` for editable layers. **Update & Assign** updates a recorded export. Save the Godot scene after assignment; saving only the layered project does not change scene materials.

If a scene still shows another material, check mesh-wide overrides and overlays. Every surface under a mesh-wide override must be included in the reviewed target. An overlay can cover a correctly assigned painted material and is not baked by GDDraw.

## Some thumbnails load again when I scroll

The library renders visible materials and nearby rows, with up to two pending requests and 64 cached thumbnail images across display variants. Evicted images can render again when revisited. Changing shape/lighting or an affected material can require another preview. Adding/removing unrelated entries retains cached previews and pending work rather than refreshing the entire library.

## My imported image extends outside the canvas

This is intentional. The image remains at its native size as layer content. The document outline shows the export boundary. Use Selection controls to move or scale the content, or resize the document canvas at the document level.

## Save is unavailable during a 3D hierarchy session

Use **File > Save** or **Stop Editing** to open the combined review. Color targets save PNGs; Material targets export/update their material and channels. Saving through that review prevents other changed targets from being overlooked.

## A layered 3D project opens without a model

The recorded source Scene may not be active or available. Use the relink workflow to open the source Scene or match compatible object paths. You can also open embedded layers without the 3D preview when only the pixel data is needed.

## Text fonts are missing

Open the Text font selector after placing supported fonts in the configured custom-font folder, or select an installed system font. The default project folder is `res://gddraw/fonts/`.

## The interface is cramped

Increase the bottom-panel height or editor width, collapse the Layers panel, or choose a single 2D or 3D view instead of Split View.

## A panel is open but its content is hidden behind another tab

A blue rail button means the panel is open, including an inactive tab. Select its tab to view it; clicking the highlighted rail button closes it. Drag tabs to reorder them or use the group's placement menu. **View > Reset Panel Layout** restores the default group. The small arrows reveal tabs that do not fit the available width.

## The Gradient button disappears when I change tools

Its default availability follows the Gradient tool or selected Gradient layer. Enable **Preferences > Tools > Gradients > Always show Gradient panel button** to keep it available. Selecting Gradient or starting a gesture reveals the helper. On ordinary layers, the panel previews current drawing colors; existing Gradient layers retain their own stops.

## Painting on Text or Gradient adds a layer

This preserves editable content. Brush, Fill, and shapes start on a new paint layer above it. Use **Rasterize Text Layer** or **Rasterize Gradient Layer** if you want to paint or erase that layer's existing pixels. Undo restores editability.

## A bulk layer action or drag is unavailable

Check locks on the selected items, their descendants, and the destination group. Deletion must leave at least one paint layer in the target. Multi-layer moves stay within one target, cannot create hierarchy cycles, and require the layer filter to be cleared. Selected parents carry their descendants once.

## A palette file does not import or appear in the selector

Check **Preferences > Files > Palettes** and use **Rescan Palette Folder**. HEX/TXT files need one six- or eight-digit color per line, with an optional leading `#`. GPL files use the GIMP Palette format. Import errors identify invalid lines; see [Palettes](palettes.md) for the accepted syntax. Save, Export, and Import refresh the configured folder automatically. Unsaved palette drafts are preserved during scans.

## Update installation fails

GDDraw keeps validation, staging, installation, and activation separate. A failed installation attempts to restore the verified previous package. Restart Godot, check the Help update status, and retry only from the authoritative stable release workflow.
