# Known Limitations

This page describes the supported inputs and current editing boundaries of GDDraw 0.5.0.

## Material coverage painting

Material Brush/Eraser/Fill supports 2D documents and compatible imported 3D surfaces. Individual-channel painting, ORM/ARM packed output, and material-mask pixel transforms are not available. Unsupported sizing and albedo-only merge/rasterize operations are blocked where they would discard material data. A normal PNG export still produces flattened Albedo. See [Materials](materials.md).

## 3D materials and channels

- Color mode edits albedo; Material mode edits shared albedo/roughness/metallic/normal/AO/height/emission coverage.
- Material mode requires a supported opaque `StandardMaterial3D` or an unmodified GDDraw displacement material, standard-range albedo tint, usable UV1, and compatible surface settings across shared bindings. UVs outside 0–1 require Texture Repeat; transformed coordinates must stay within ±16384.
- Brush/Eraser/Fill support tiled surfaces. Repeated texels share artwork across all occurrences; this does not create independent tiles or UDIM textures.
- Extremely large pointer jumps break stroke continuity to bound raster work. Linked hover/island previews skip queries spanning more than 4096 tiles; UV overlays omit extreme edges and cap their generated segments.
- Shared albedo bindings automatically separate by authored material settings on import/reopen. Different texture resources are conservatively kept separate even if their pixels match. Reopen the hierarchy after changing scene material settings.
- The first material export uses a new `.tres`; later updates require its saved export record. Arbitrary existing material files are not overwritten by painted export. Save the Godot scene to retain reviewed assignments.
- Mesh-wide overrides require every affected slot in the same reviewed target.
- Arbitrary shaders, scripted/multipass materials, and unsupported surface effects cannot be painted. UV1 emission color/maps and strength from 0 to 64 are supported; UV2 emission is rejected. GDDraw's generated displacement shader is supported; changing its shader code makes it unsupported.
- Normal maps, UV1 ambient occlusion, and height parallax are supported. Normal strength is limited to 0–1 and height depth to 0–16. Parallax does not move mesh geometry or picking coordinates.
- Supported CSG painting is limited to generated geometry and material configurations that provide deterministic triangle UVs.
- Multi-material generated CSG results must be prepared outside GDDraw.
- `CSGTorus3D` creation is deferred because its generated seam triangles can interpolate across unrelated texture regions. Native `TorusMesh` is supported through **Create Mesh…**.

## Import and procedural materials

- Texture-pack imports decode PNG, JPEG, and WebP. Raw EXR/HDR/TIFF and other unsupported files are reported as skipped; supported Godot materials can carry readable floating-point Height and Emission textures. Height and RGB Emission output use EXR.
- Material-library `.blend` imports recover packed images without Blender; that workflow does not convert Blender node graphs or procedural effects. External linked images are not followed by the packed-image reader.
- Dropping a static `.blend` model into the 3D view also reads saved geometry, UVs, transforms, slots, and a limited Principled/image subset, including simple constant-factor Color Mix/Multiply and supported emission inputs. It does not evaluate modifiers, rigs, animation, constraints, shape keys, collection instances, linked libraries, procedural nodes, arbitrary texture mapping, displacement or transparency. Unsupported geometry is rejected with a reason; unsupported material effects retain available defaults with notes. Use evaluated GLB/glTF exports for more complete conversion.
- Static Blender model import regenerates normals from face smoothing rather than preserving custom split normals or sharp-edge attributes. It reads saved mesh/empty objects, without evaluating active-scene membership, collection visibility, or Blender scene settings. A folder drop must contain exactly one supported model file. Saved destination scenes embed the recovered resources; the source `.blend` remains unchanged. See [Painting in 3D](3d-painting.md#import-a-static-blender-model-without-blender).
- A Godot procedural texture may be usable when it supplies a readable generated image in a supported material. Painting captures its pixels; GDDraw does not expose or retain a live editor for its generator parameters.
- Uncertain grouping is suggested for review; unsupported/unclassified maps are not silently assigned. Different material numbers, folders, and resolutions remain separate, and duplicate channel matches require a choice.

## Desktop capture

- Capture reads the visible desktop on an explicit request and copies only the selected color image into GDDraw's internal clipboard. It does not recover original material maps or remove scene lighting and perspective. Cancelling preserves the previous internal copy; the system clipboard stays unchanged throughout capture.
- Desktop capture requires a supported display server (Windows, macOS, or Linux X11). macOS requires screen-recording permission. Use your OS snipping tool and GDDraw paste where native capture is unavailable.
- Snapshots are bounded to 64 megapixels, with a maximum of 16,384 pixels per source/output image side. Cross-display regions use the highest intersected pixel density; gaps between monitors become transparent.

## Displacement and geometry

- Vertex displacement needs sufficient mesh density. Edge preparation and subdivision support compatible static meshes; skinning, blend shapes, existing custom vertex channels, generated LODs, and excessive mesh sizes can prevent preparation.
- Protected materials require prepared geometry at their destination. Preparing GDDraw's private preview does not prepare the saved scene mesh. Model-tool preparation and supported painted-material assignment can create undoable scene mesh copies.
- Skinned meshes can still be used for supported texture painting, including Emission. Preserve edges preparation and subdivision currently reject skinning and blend shapes, even on dense meshes. Use the surface displacement disable action or prepare a suitable static copy outside that rig; an object animated only through position, rotation or scale keeps its static-mesh preparation requirements.
- Subdivision adds vertices without repacking UVs, smoothing the original outline, or rebuilding collision. Repeating the same density does not add another level.
- Painting and cursor picking follow the undisplaced surface. Strong displacement or parallax can make the visible detail differ from the brush hit position.
- Displacement is a setting of the combined painted surface, not an independent vertex shader for every Material layer. Height detail still blends through coverage.

## UV ambiguity

- Overlapping UV shells can make linked 2D-to-3D hover choose a hidden or rear surface.
- Mirrored and shared UV pieces display the same texture pixels by design.
- Spatially separate shared pieces can often be disambiguated by the 3D ray hit, but coincident mappings may be rejected.
- Dense seams, tiny islands, and heavy overlap should be manually checked after painting.

## Texture and performance boundaries

- Very large textures require more memory and may pause briefly during first-time cache and preview initialization.
- Material previews reuse completed channels and render changed regions during strokes. GPU uploads still transfer whole channel textures; undo/redo and major layer changes can require synchronous rebuilds. Dense soft masks and many layers can still be expensive.
- Complex models and visually busy textures can make brush, hover, or UV previews harder to read.
- Active imported 3D sessions protect ordinary canvas resizing and image scaling. Target-level resizing applies where supported; Material data can make that action unavailable. GDDraw does not unwrap/repack UVs or give overlapping islands unique pixels.

## Interface boundaries

- Split View and Preferences can feel crowded in narrow bottom-panel layouts.
- Native clipboard and file-dialog behavior can differ across desktop operating systems.
- Clipboard handling uses GDScript and Godot APIs. Godot 4.4 and 4.7 expose system-image reads but no system-image writer. Image copy/cut and snips therefore remain inside GDDraw; use PNG export to transfer artwork to another application. Normal text copy/paste uses the system clipboard.
- A changed external image replaces a cached internal image when pasting. Godot does not expose a clipboard-change sequence, so copying an identical external image again cannot be distinguished from leaving that image unchanged on the system clipboard.
- In-app documentation supports the Markdown subset used by the packaged manual rather than every GitHub Markdown extension.

## Drawing and layer boundaries

- Gradient gestures use the 2D canvas, including the texture canvas in a 3D session. Direct gradient dragging on the model is not supported.
- Multi-layer grouping and moves stay within one paint target. Clear the Layers filter before dragging to reorder.
- Color Eraser requires a paint layer; Material Eraser requires a Material layer. Editable Text/Gradient content needs explicit rasterization before pixel erasing. Color drawing tools create paint layers above editable content; Material Brush/Fill create Material layers as needed.
- Numeric Width/Height fields with aspect locking for floating selections are deferred to a later revision. Existing selection handles and transforms remain available.

## File format boundaries

- PNG export is flattened by design.
- Use `.gddraw` to preserve editable Text/Gradient/Material content, source maps, adjustments, tint groups, bindings, and eraser baselines. GDDraw 0.5.0 reads formats 1–11; current coordinated saves use 9 or 10 depending on their metadata, or 11 when Emission data is present. Older plugin builds may not read newer formats.
- Layered 3D documents reference their source Godot Scene; they do not embed a silent duplicate of the model geometry.

If behavior falls outside these documented boundaries without an explanation in the status bar, it may be a defect rather than a limitation.
