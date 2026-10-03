# Known Limitations

This page describes the current boundaries of GDDraw 0.5.0 development.

## Material coverage painting

Material Brush/Eraser/Fill supports 2D documents and compatible imported 3D surfaces.
Individual-channel editing and packed texture output remain pending.
Material layers protect their data by blocking
unsupported sizing and albedo-only flattening operations. See [Materials](materials.md).

## 3D materials and channels

- Color mode edits albedo; Material mode edits shared albedo/roughness/metallic/normal/AO/height coverage.
- Material mode requires supported opaque `StandardMaterial3D`, standard-range albedo tint,
  usable UV1, and compatible surface settings across shared bindings. UVs outside
  0–1 require Texture Repeat; transformed coordinates must stay within ±16384.
- Brush/Eraser/Fill support tiled surfaces. Repeated texels share artwork across
  all occurrences; this does not create independent tiles or UDIM textures.
- Extremely large pointer jumps break stroke continuity to bound raster work.
  Linked hover/island previews skip queries spanning more than 4096 tiles; UV
  overlays omit extreme edges and cap their generated segments.
- Shared albedo bindings automatically separate by authored material settings on
  import/reopen. Different texture resources are conservatively kept separate even
  if their pixels match. Reopen the hierarchy after changing scene material settings.
- Material export writes fresh separate textures and a new `.tres`; existing outputs
  are protected. Save the Godot scene to retain reviewed assignment to its objects.
- Mesh-wide overrides require every affected slot in the same reviewed target.
- Shader materials, geometry displacement, and emission are not editable. Normal maps, UV1 ambient occlusion, and height parallax are supported. Normal strength is limited to 0–1 and height depth to 0–16. Parallax does not move mesh geometry or picking coordinates.
- Supported CSG painting is limited to generated geometry and material configurations that provide deterministic triangle UVs.
- Multi-material generated CSG results must be prepared outside GDDraw.
- `CSGTorus3D` creation is deferred because its generated seam triangles can interpolate across unrelated texture regions.

## UV ambiguity

- Overlapping UV shells can make linked 2D-to-3D hover choose a hidden or rear surface.
- Mirrored and shared UV pieces display the same texture pixels by design.
- Spatially separate shared pieces can often be disambiguated by the 3D ray hit, but coincident mappings may be rejected.
- Dense seams, tiny islands, and heavy overlap should be manually checked after painting.

## Texture and performance boundaries

- Very large textures require more memory and may pause briefly during first-time cache and preview initialization.
- Material previews reuse completed channels and render changed regions during
  strokes. GPU uploads still transfer whole channel textures; undo/redo and major
  layer changes can require synchronous rebuilds. Dense soft masks and many layers
  can still be expensive.
- Complex models and visually busy textures can make brush, hover, or UV previews harder to read.
- Active imported 3D texture sessions protect ordinary canvas resizing and image scaling. Use target-level texture resizing instead.

## Interface boundaries

- Split View and Preferences can feel crowded in narrow bottom-panel layouts.
- Native clipboard and file-dialog behavior can differ across desktop operating systems.
- In-app documentation supports the Markdown subset used by the packaged manual rather than every GitHub Markdown extension.

## Drawing and layer boundaries

- Gradient gestures use the 2D canvas, including the texture canvas in a 3D session. Direct gradient dragging on the model is not supported.
- Multi-layer grouping and moves stay within one paint target. Clear the Layers filter before dragging to reorder.
- Eraser requires a paint layer or explicit rasterization of editable Text/Gradient content. Other pixel drawing tools create a new paint layer above editable content.
- Numeric Width/Height fields with aspect locking for floating selections are deferred to a later revision. Existing selection handles and transforms remain available.

## File format boundaries

- PNG export is flattened by design.
- Use `.gddraw` layered projects to preserve editable Text/Gradient/Material content, embedded source data, imported tint groups, target bindings, oversized layer content, and eraser baselines. Format 8 includes height maps and reads older formats 1–7; older plugin builds cannot read format 8.
- Layered 3D documents reference their source Godot Scene; they do not embed a silent duplicate of the model geometry.

If behavior falls outside these documented boundaries without an explanation in the status bar, it may be a defect rather than a limitation.
