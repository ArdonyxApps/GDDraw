# Known Limitations

This page describes the supported inputs and current editing boundaries of GDDraw 0.5.0.

## Material coverage painting

Material Brush/Eraser/Fill supports 2D documents and compatible imported 3D surfaces. Individual-channel painting, ORM/ARM packed output, and material-mask pixel transforms are not available. Unsupported sizing and albedo-only merge/rasterize operations are blocked where they would discard material data. A normal PNG export still produces flattened Albedo. See [Materials](materials.md).

## 3D materials and channels

- Color mode edits albedo; Material mode edits shared albedo/roughness/metallic/normal/AO/height coverage.
- Material mode requires a supported opaque `StandardMaterial3D` or an unmodified GDDraw displacement material, standard-range albedo tint, usable UV1, and compatible surface settings across shared bindings. UVs outside 0–1 require Texture Repeat; transformed coordinates must stay within ±16384.
- Brush/Eraser/Fill support tiled surfaces. Repeated texels share artwork across all occurrences; this does not create independent tiles or UDIM textures.
- Extremely large pointer jumps break stroke continuity to bound raster work. Linked hover/island previews skip queries spanning more than 4096 tiles; UV overlays omit extreme edges and cap their generated segments.
- Shared albedo bindings automatically separate by authored material settings on import/reopen. Different texture resources are conservatively kept separate even if their pixels match. Reopen the hierarchy after changing scene material settings.
- The first material export uses a new `.tres`; later updates require its saved export record. Arbitrary existing material files are not overwritten by painted export. Save the Godot scene to retain reviewed assignments.
- Mesh-wide overrides require every affected slot in the same reviewed target.
- Arbitrary shaders, scripted/multipass materials, emission, and other unsupported surface effects cannot be painted. GDDraw's generated displacement shader is supported; changing its shader code makes it unsupported.
- Normal maps, UV1 ambient occlusion, and height parallax are supported. Normal strength is limited to 0–1 and height depth to 0–16. Parallax does not move mesh geometry or picking coordinates.
- Supported CSG painting is limited to generated geometry and material configurations that provide deterministic triangle UVs.
- Multi-material generated CSG results must be prepared outside GDDraw.
- `CSGTorus3D` creation is deferred because its generated seam triangles can interpolate across unrelated texture regions. Native `TorusMesh` is supported through **Create Mesh…**.

## Import and procedural materials

- Texture-pack imports decode PNG, JPEG, and WebP. Raw EXR/HDR/TIFF and other unsupported files are reported as skipped; supported Godot materials can carry readable floating-point height textures. Height output uses EXR.
- Packed `.blend` images can be recovered without Blender. Blender node graphs, procedural effects, modifiers, and node-based color adjustments are not converted. External linked images are not followed by the packed-image reader.
- A Godot procedural texture may be usable when it supplies a readable generated image in a supported material. Painting captures its pixels; GDDraw does not expose or retain a live editor for its generator parameters.
- Uncertain grouping is suggested for review; unsupported/unclassified maps are not silently assigned. Different material numbers, folders, and resolutions remain separate, and duplicate channel matches require a choice.

## Displacement and geometry

- Vertex displacement needs sufficient mesh density. Edge preparation and subdivision support compatible static meshes; skinning, blend shapes, existing custom vertex channels, generated LODs, and excessive mesh sizes can prevent preparation.
- Protected materials require prepared geometry at their destination. Preparing GDDraw's private preview does not prepare the saved scene mesh. Model-tool preparation and supported painted-material assignment can create undoable scene mesh copies.
- Skinned meshes can still be used for supported texture painting, but GDDraw's static edge preparation cannot follow their deformation. Use the surface displacement disable action or prepare a suitable static copy outside that rig.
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
- In-app documentation supports the Markdown subset used by the packaged manual rather than every GitHub Markdown extension.

## Drawing and layer boundaries

- Gradient gestures use the 2D canvas, including the texture canvas in a 3D session. Direct gradient dragging on the model is not supported.
- Multi-layer grouping and moves stay within one paint target. Clear the Layers filter before dragging to reorder.
- Color Eraser requires a paint layer; Material Eraser requires a Material layer. Editable Text/Gradient content needs explicit rasterization before pixel erasing. Color drawing tools create paint layers above editable content; Material Brush/Fill create Material layers as needed.
- Numeric Width/Height fields with aspect locking for floating selections are deferred to a later revision. Existing selection handles and transforms remain available.

## File format boundaries

- PNG export is flattened by design.
- Use `.gddraw` to preserve editable Text/Gradient/Material content, source maps, adjustments, tint groups, bindings, and eraser baselines. GDDraw 0.5.0 reads formats 1–10; current coordinated saves use 9 or 10 depending on their metadata. Older plugin builds may not read newer formats.
- Layered 3D documents reference their source Godot Scene; they do not embed a silent duplicate of the model geometry.

If behavior falls outside these documented boundaries without an explanation in the status bar, it may be a defect rather than a limitation.
