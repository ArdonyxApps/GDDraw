# Painting in 3D

GDDraw paints UV-mapped Color artwork and complete materials through an isolated preview of compatible Scene geometry. Color mode edits Albedo; Material mode blends Albedo, Roughness, Metallic, Normal, AO, Height, and Emission together. The source model stays in the Godot scene; editable artwork is saved in `.gddraw` projects and exported textures/materials can be used outside GDDraw.

> **Screenshot placeholder:** Show Split View while painting a multi-object character. Include the brush preview on the model, the corresponding 2D texture location, and the Scene-like object hierarchy in Layers.

## Start a session

Select a `MeshInstance3D`, supported material-bearing CSG node, or a hierarchy root in Godot. Then choose **Godot > Use Selected 3D Object**, use the empty-state action, or drag Scene nodes into GDDraw.

The import window mirrors the Scene hierarchy and provides checkboxes for compatible textures. All compatible textures begin selected. Parent checkboxes include or exclude their compatible descendants, while indeterminate states indicate partial selection.

Missing supported materials or albedo textures are created only after confirmation.

You can also drag a model from Godot's FileSystem into the 3D view. GDDraw adds an instance to the current edited scene through editor undo, then opens the surface/hierarchy picker. External file drops support FBX, GLB, glTF, and supported static `.blend` files. Other formats should first be imported into Godot. Save the scene to keep the new object.

Empty `MeshInstance3D` material slots use the same confirmed material/texture creation flow as supported CSG. The new material belongs to the instance's surface assignment, leaving shared Mesh resources and other objects intact.

## Import a static Blender model without Blender

Open a destination scene, then drop a `.blend` file into GDDraw's 3D view. You can also drop a folder containing exactly one supported model file. If it contains several models, drop the specific file instead.

GDDraw reuses its packed-texture reader to recover saved mesh geometry, per-corner UVs, object transforms/parenting, material slots, and a limited set of Principled materials. Packed PNG, JPEG, and WebP textures are embedded in the generated scene resources. Supported material inputs include base color, roughness, metallic, tangent normal maps, emission color/image inputs with constant strength, and constant-factor Color Mix/Multiply adjustments with one image. The source download is read only and Blender is not launched. Files already imported by Godot use their existing imported scene instead.

Reading and mesh preparation run in the background with progress and cancellation. The surface picker shows conversion notes before you start painting. Adding the model is one scene undo action; save the Godot scene to retain the generated geometry and textures. Canceling the import or changing scenes while it runs adds nothing.

If a model cannot be imported, **Model Import Failed** opens with the filename and reason. Unsupported Blender features identify the affected object and, when available, the modifier name, with guidance for exporting a compatible model. Failed imports leave the destination scene unchanged; canceling does not show an error popup.

This reads saved static data rather than evaluating Blender. Rigs, animation, constraints, modifiers, shape keys, collection instances, and linked libraries require an evaluated GLB/glTF export. External images are not followed automatically. Unsupported shader nodes/effects use available material defaults with notes; procedural textures, displacement, arbitrary mapping nodes, and transparency are not reproduced. Supported Principled emission is retained; unsupported emission graphs or linked strength inputs are reported in conversion notes. Normals are regenerated from face smoothing, including on meshes with custom split normals. Collection visibility and Blender scene settings are not evaluated. Review the result before painting or saving it.

Imports are bounded to 256 objects, 256 unique materials, 1 million vertices and 1.5 million triangulated face corners in total, 64 material slots per object, and 64 megapixels of decoded packed textures. See [Known Limitations](known-limitations.md).

## Create a painting primitive

With no active 3D texture session, the start card offers **Create CSG…** and **Create Mesh…** below **Use Selected 3D Object**. Both buttons use the same compact dialog:

- **Scene:** **Add to current scene** uses the edited 3D scene. **Create new scene** asks for a new `.tscn` location, saves a standalone 3D scene, and opens it in a separate editor tab. It works even without an open scene, and leaves other scenes intact.
- **Shape:** CSG offers Box, Sphere, and Cylinder. MeshInstance3D offers Box, Capsule, Cylinder, Plane, Prism, Quad, Sphere, and Torus. Plane lies horizontally; Quad faces vertically, and both use a double-sided material.
- **Texture resolution:** 128, 256, 512, 1,024, or 2,048 pixels per side, defaulting to 512. This creates a new opaque-white Albedo PNG in the configured image folder.
- **Mesh detail:** Low, Medium, or High where supported. Mesh primitives gain segments/subdivisions; procedural CSG spheres/cylinders gain radial detail. CSG boxes keep native geometry and do not show this field.

The Scene choice defaults to **Add to current scene** when an edited 3D scene is available. Otherwise, it defaults to **Create new scene**, so you can begin without an existing scene. New scenes open alongside your existing tabs, retaining their unsaved changes.

**Create** adds a scene-owned node with its own material and texture, then opens it in GDDraw and frames it. Unsaved document/session checks still apply when switching to the new target. If you cancel that switch, your artwork remains open and the created node stays in the scene for later use.

Adding to the current scene is one editor undo action. Undo removes the node while retaining its generated PNG; redo restores the same node and texture. Save that scene to retain created objects. A new scene starts with the primitive already saved as its initial contents. Canceling creation or the new-scene save chooser writes nothing; existing scene files are never overwritten.

Texture pixels, mesh density, and UV layout are separate. More detail does not add texture pixels or repack UVs. Cylinder caps can need additional subdivision for fine displacement; use **Model tools and status** where appropriate. CSG shapes remain editable until an explicit bake/preparation action creates a static copy.

The existing **Godot > Create Textured CSG3D…** command remains available for creating CSG from the current image, including its selection and collision options.

The picker lists built-in geometric primitives. ArrayMesh and ImmediateMesh need supplied geometry, PlaceholderMesh is a placeholder, and PointMesh has no triangle surface to texture-paint. TextMesh and particle-trail meshes require their own content/setup workflows and are not offered by this creation dialog. Existing project meshes can still be imported where their geometry and UVs are compatible.

## Imported hierarchy

GDDraw includes the selected compatible objects in one coordinated Layers hierarchy. Object rows use Godot node icons, and material rows use concise names such as `MAT_0 · Albedo`.

Slots sharing the same Albedo texture and compatible authored material settings share one paint target and layer stack. Painting updates every bound preview, and the save review lists all affected bindings. Different surface settings, including roughness, other map references, or UV placement, create separate stacks even when the Albedo texture is shared. Color and Material modes use these same sharing boundaries. Reopen the hierarchy after changing source material settings.

## Initial Scene state and Scene Sync

At import time, GDDraw copies the source hierarchy's transforms and authored visibility so the isolated preview initially matches the Scene.

**Scene Sync is disabled by default.** This means:

- Layers visibility controls work independently immediately.
- Later Scene transform or visibility edits do not unexpectedly change the painting preview.
- GDDraw preview rotation remains independent.

Enable Scene Sync from the 3D controls when the preview should continuously follow every imported source node's transforms and effective visibility. Synchronization is one-way from the Scene into GDDraw and does not edit the source Scene.

## Select a paint target

Select an object's texture layer in Layers or paint a visible supported object in the 3D preview. A paint hit can activate its owning texture target unless Target Lock is enabled.

Selecting an object row activates its first compatible surface and moves the preview gizmo to that object. This also works for parents containing several material surfaces. Material and paint-layer rows retain their exact object binding when several objects share a texture. Target Lock prevents object-row selection from switching to another texture target.

Selecting a Layers row does not force Godot's Scene selection, avoiding editor focus changes and unnecessary hierarchy refreshes. Explicit **Select in Scene** actions remain available where appropriate.

## Painting and UV behavior

Brush and Eraser strokes use ray hits against the visible preview geometry and convert them into texture coordinates. Shape tools operate across compatible UV-connected triangles.

- A held Brush or Eraser gesture can cross imported objects and compatible material slots, including different texture targets. Each target uses its remembered selected layer and native texture dimensions.
- The complete gesture is one undo/redo action, even when it revisits earlier targets. Misses and disconnected surfaces break interpolation, preventing lines across unrelated texture areas.
- Target Lock restricts painting to the active target. Shape and single-click tools keep their existing per-operation behavior.
- Hidden objects are not paint targets.
- Locked paint layers reject 2D and 3D edits.
- Mirrored or shared UV regions display the same underlying pixels.
- Overlapping UV shells can be ambiguous when several surfaces map to the same texture location.

Use the UV overlay in 2D or Split View to understand the model's texture layout.

Color Brush strokes on a selected editable Text or Gradient layer create a paint layer above it, including during cross-target gestures. Layer creation shares the stroke's undo action. Eraser requires an ordinary paint layer or explicit rasterization.

## Paint materials on the model

1. Select Brush or Fill, change **Color** to **Material**, and choose or import a source in the Materials panel. The library starts empty; use **+** or drop a texture set, ZIP, or packed `.blend` file onto its list.
2. Paint the model or its flat texture in Split View. The first changed Material stroke captures a locked **Imported surface** layer below your artwork so untouched areas keep their original surface channels.
3. Use Material Eraser to remove coverage and reveal what is underneath. Brush, Eraser, and Fill respect selections, opacity, visibility, and locks; each gesture is undoable. Fill matches the visible Albedo region at the start of the operation.
4. Select a Material layer to adjust its placement, supported tint, or parallax in quick settings. **Apply** changes that layer; **Cancel** restores its settings. Selecting another library tile prepares a material for future strokes.
5. Use **Replace Selected Layer Material** when the source should change while its mask remains. Finish with **Export & Assign**, then save the scene and editable layered project.

The 2D canvas shows Albedo, while the model preview combines all seven channels. The Materials **Preview** dropdown inspects the selected source; the save review inspects baked output channels. Neither enables painting a single channel. See [Materials](materials.md) for import, authoring, and surface settings.

## Displacement and model preparation

The model preview follows authored displacement. The **Model tools and status** button, or the Materials status dot/message, explains the current object's readiness and provides **Prepare edges…** and **Subdivide…** where supported. Preparation targets the active object inside GDDraw, independently of Godot's Scene selection. It creates an undoable mesh copy; save the scene to retain it.

**Preserve edges** reduces cracks at sharp joins, open boundaries, and UV seams. It does not add geometric detail by itself. Subdivide a coarse supported static mesh for more vertices; this does not create more texture pixels, repack UVs, smooth the original silhouette, or rebuild collision. Preparation and subdivision currently reject skinned and blend-shape meshes, even when those meshes are dense. Supported material painting, including Emission, remains available; use the surface displacement disable option while painting. Moving, rotating or scaling an otherwise static mesh does not introduce skinning.

For an incompatible object, use the menu's surface displacement action or the quick settings **Displacement** checkbox and **Apply**. This retains height maps and layers while suspending height effects on that painted surface; it leaves the library material unchanged. The setting can be re-enabled after reopening. Save the painted material and `.gddraw` project to retain the surface choice.

**Use parallax** simulates relief by shifting texture sampling; **Use displacement** moves vertices. They have separate saved settings. Direct model picking still uses the undisplaced surface, so Split View can be easier for precise painting with strong displacement. See [Materials](materials.md) for preparation limits.

## Preview controls

The 3D preview provides:

- Orbit, pan, zoom, and freelook navigation.
- Frame active surface with `F`.
- A perspective grid.
- Neutral preview lighting with intensity and camera-link controls.
- A transform gizmo for private preview orientation.
- Reset preview orientation.
- Scene Sync for optional live source following.
- Model tools and status for geometry preparation and surface displacement actions.

Navigation, lighting, and private transform controls do not modify the source scene or material placement. Explicit model-tool preparation and exported-material assignment do change scene resources through editor undo.

## Texture resolution

Existing albedo textures retain their native dimensions. New textures use GDDraw's configured default until resized through the texture-target context menu.

Texture resizing is a target-level action, not a paint-layer property. It updates the complete texture stack and the texture applied to the model. Active imported texture sessions otherwise protect ordinary canvas-resize actions from accidentally changing UV texture dimensions.

More texture pixels give existing UV islands more painting detail; they do not give overlapping islands independent space. UV unwrapping/repacking remains an external modeling step. Geometry subdivision adds displacement detail without increasing texture resolution. Targets containing Material data block unsupported resizing that would discard their channels; see [Known Limitations](known-limitations.md).

Plan the target size before the first Material stroke. Importing a higher-resolution library material changes its source detail, not the model's target dimensions.

## Save and stop editing

Use **File > Save** or **Stop Editing** to open the combined save review for changed targets.

- Color targets save PNG output or use **Save As & Reassign** for a new destination. Separated stacks protect their original shared PNG and require reassignment.
- Material targets use **Export & Assign** initially, then **Update & Assign** at the remembered `.tres` destination. All bindings named in the row are affected.
- Include checkboxes select which targets to save. Before/after and material channel previews help verify each output.
- Keep **Save layered project** enabled to retain editable layers and material data.
- Save the Godot scene to persist material assignments and prepared geometry.

**Stop Editing** closes the 3D session after its save/discard review and restores the independent 2D workspace. Ordinary Save keeps the painting session open.

Material assignment uses node-level surface overrides, or the object's existing mesh-wide override when all affected surfaces are reviewed together. Shared source materials remain intact. Existing material overlays can still visually cover the painted result; GDDraw does not bake overlays into the layer stack.

See [Saving and Files](saving-and-files.md) for file types, update revisions, and the difference between artwork undo and scene-assignment undo.

Layered 3D projects preserve editable layers and target bindings while referencing their source Godot Scene. If that Scene is unavailable when reopened, GDDraw can relink it or open only the embedded layers without a 3D preview.
