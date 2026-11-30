# Materials

GDDraw 0.5.0 supports material coverage painting in **2D documents and compatible imported 3D surfaces**. Each Material layer contains albedo, roughness, metallic, normal, AO, height, and emission values or textures, controlled by one coverage mask. The canvas keeps its normal artwork view; inspect the selected material's channels inside the Materials panel.

## Channels and coverage

- **Albedo** supplies the visible base color or texture.
- **Roughness** controls smooth versus rough reflections. Smoothness maps belong here with **Invert** enabled.
- **Metallic** controls metallic versus nonmetallic response.
- **Normal** supplies small surface-lighting detail without adding geometry.
- **AO** (ambient occlusion) darkens ambient light in crevices.
- **Height** supplies relief data used by optional parallax or vertex displacement.
- **Emission** supplies self-lit color or a texture, with strength retained above 1.

Brush and Fill paint one mask for all seven channels; Material Eraser removes that coverage. An absent texture uses its channel's constant or neutral value. Layer and group opacity blend the complete surface together. Inspecting Roughness or Height in **Preview** does not turn painting into a single-channel tool.

Source-map resolution and paint-target resolution are separate. Importing a 4K material does not enlarge a 128 px canvas or give a model's UV islands more pixels. Choose the target size before Material painting where resizing is supported; Scale/Offset/Repeat change placement rather than the target's pixel count.

For a first session, follow **Try it** below or **Try it on a model**. Use **Exporting and applying** when the result is ready for Godot. Source import, quick settings, and displacement guidance are documented later on this page.

## Emission

In Create/Edit Material, assign an optional **Emission** texture, choose its color, and set strength from **0 to 64**. Without a texture, black emits nothing. With a texture, **Tint** multiplies the texture by the chosen color; **Add** adds the color to the texture. Imported Godot materials retain their authored combination. New materials start with black emission, and older projects reopen without added emission.

To paint an emissive detail:

1. Create or edit a material and scroll to **Emission** under **Channels**.
2. Choose a map, or leave the file empty and choose a non-black emission color. Adding a map supplies a white tint by default so its colors remain visible.
3. Set strength; values above **1** increase HDR brightness. With a map assigned, choose **Tint** to multiply its color or **Add** to add the selected color.
4. Inspect the Material sphere, or select **Emission** in **Preview** when a map is assigned. Constant-only emission appears in the Material view; it does not add an image-channel dropdown entry.
5. Create/save the material and paint in **Material** mode. Save the artwork as `.gddraw` for continued editing, or export a Godot material to use the painted emission in a scene.

Filename matching recognizes `emission`, `emissive`, `emit`, and emission-color variants. Supported UV1 emission from Godot materials is retained when painting; static Blender model import converts supported Principled emission color/image inputs and constant strength. Unsupported shader nodes still produce conversion notes.

Emission shares Material-layer coverage, opacity, groups, erase, and undo/redo. Painting a non-emissive material replaces emission in its coverage; erasing reveals the lower material. Color layers change Albedo only. Assigned emission maps are available in the shared **Preview** dropdown, and material spheres and the 3D viewport display their emission.

Emission is stored and blended as linear floating-point color. `.gddraw` projects retain the data exactly; library and painted-material exports use an RGB **EXR** emission texture so brightness above 1 survives saving. These materials work without GDDraw, including with generated displacement. Bloom/glow and indirect lighting depend on Godot's renderer and scene environment, rather than the painted texture alone. Emission using UV2 is unsupported.

An emissive surface can remain visible without direct lighting, but emission does not automatically add a light node or enable a glow halo. The 2D canvas displays Albedo; use the material/channel previews or exported scene to inspect emission. See [Troubleshooting](troubleshooting.md) if emission looks flat or is missing from a save.

## Try it

1. Create or open a 2D document and choose Pencil/Brush, Eraser, or Fill.
2. Change **Color** to **Material** in the tool options. The Materials panel opens.
3. Use **+** to create or import a material, or choose one from your project library.
4. Paint on the canvas. The first stroke creates a Material layer; subsequent strokes with the same material and placement continue that layer.
5. Open the gear button and choose **Roughness** or **Metallic** from **Preview:** to inspect that material without changing the canvas.
6. Save with **File > Save Layered Project** to preserve all channels and coverage.

Materials and Palettes have independent rail toggles. Their tabs and split positions use the existing panel layout controls. Opening Materials keeps Palettes open. The search field beside the gear filters material names as you type, ignoring case. Tiles show only the sphere; hover to read the material name and path. The tile block is centered within the available panel width, including filtered results. Authored displacement appears in material previews and thumbnails; older display preferences no longer hide it. Use its clear button to show all materials again. Filtering keeps your current paint material selected, including when it is hidden from the results. Choosing a material switches painting to Material mode. Choosing a palette color or a recent color switches back to Color mode, retaining the chosen material for later use.

## Try it on a model

For a quick start without an existing model, use **Create CSG…** or **Create Mesh…** in the empty 3D view. Choose a shape, texture resolution, and available mesh detail, then **Create** to add it to the scene and open it for painting. See [Painting in 3D](3d-painting.md) for supported shapes, undo, and saving.

Drag a model from Godot's FileSystem into GDDraw's 3D view. Imported FBX, glTF/GLB, OBJ, DAE, and other supported 3D scene/mesh resources can be used without first placing an instance in the scene. The drop adds an undoable instance to the current edited scene and opens the surface/hierarchy picker. Save the Godot scene to retain the object and its assigned material.

External FBX, GLB, and glTF files can also be dropped from the operating system; Godot's built-in readers load them without Blender. Keep referenced textures and buffers alongside external model files. Other external formats must first be imported through Godot's FileSystem. Source files are retained in their location. Meshes without usable UVs still need UV preparation before texture painting.

Empty mesh material slots use the same creation flow as CSG: Open offers creation of a StandardMaterial3D and albedo PNG. The material is assigned to that instance's surface override, leaving shared mesh resources and other surfaces unchanged.

1. Import textured objects through the 3D hierarchy picker and switch to **3D** view. The model preview uses the imported albedo, tint, roughness, metallic, normal, AO, height, and emission settings immediately. Choosing a brush material affects only subsequent painting.
2. Choose **Material**, select a material you created or imported, and draw directly on the model.
3. The first changed stroke captures a locked **Imported surface** layer underneath your existing Color layers. Unpainted surface channels retain their original values. A private lit preview displays all seven channels together.
4. Brush/Eraser strokes can cross compatible objects and material slots; the whole gesture is one undo step. Fill uses the visible albedo region under the click.
5. Switch to the flat texture view to paint the same target. The Materials panel's **Preview:** dropdown inspects the selected source; export review inspects baked channels.
6. Choose **File > Save** or **Export Painted Material…** in Materials. Review the **Export & Assign** (or **Update & Assign**) rows, then save. Each row saves all seven channels and assigns the material to the listed objects. Save the Godot scene afterwards.

3D Material painting supports opaque StandardMaterial3D and GDDraw displacement shader surfaces with albedo tint and usable UV1 coordinates. Enable **Texture Repeat** on the scene material to paint UVs outside 0–1, including negative UVs, scale, and offsets. With repeat disabled, transformed UVs must stay inside 0–1. When a hierarchy is imported, bindings sharing an albedo texture are grouped by their authored material settings. Different roughness, metallic, UV placement, texture references, and other surface settings automatically get separate stacks. Matching bindings continue to share one stack. Resource names do not affect sharing. Both Color and Material painting respect these boundaries.

On repeating surfaces, Brush/Eraser footprints wrap across texture edges and Fill connects matching regions across opposite edges. Material painting in the flat texture view uses the same wrapping. Linked hover and UV overlays follow the scene's texture placement. Painting one texel changes every place that texel repeats on the model; tiles do not have independent artwork. Exports retain one texture tile plus the scene material's original scale, offset, and repeat setting.

On a tinted surface, the first changed Material stroke places existing artwork inside **Imported color layers**. This group applies the original tint after compositing its children, preserving overlapping translucent artwork. Color pixels, Gradient recipes, and Text recipes remain editable. New Material strokes are created above the tinted group and use the chosen material's own color. Erasing their coverage reveals the original tinted artwork and surface properties.

Keep existing artwork inside that group to retain its imported tint; moving a layer out removes the inherited tint. Group visibility and opacity still work. The original surface is opaque, so its material and texture alpha do not create transparency. Undoing the first stroke restores the original hierarchy. Exports bake the tint into albedo and use white material tint to avoid applying it twice.

Older shared Color stacks are separated when their layered project is reattached. Each new stack retains a copy of its artwork, groups, and selected layer. Save the layered project to preserve that migration. Separate texture resources remain separate even if their current pixels happen to match; import does not decode maps just to search for equivalent resources. If scene settings change during editing, reopen the hierarchy to rebuild the sharing boundaries.

Reopening checks that the original scene surface still matches its saved binding. If the scene material has changed, restore it or open the document as layers only. The archive retains the captured material data independently of library files. Reattachment accepts the original source or a material previously exported by this document, so saving the scene with the applied material does not break editing.

## Exporting and applying

**File > Save Layered Project** saves editable artwork only. In a coordinated 3D session, ordinary **File > Save** opens the combined output and layered-project review. **Export Painted Material…** in Materials also opens this review.

- A 3D Material row uses **Export & Assign**; it applies to every binding named in that row's preview label/tooltip. Shared targets export once and share one new material. Ordinary Color targets retain their PNG save actions.
- Separated Color targets must use **Save As & Reassign** with a new destination. This updates every matching binding in that stack and protects the shared source image used by other stacks.
- Color targets sharing one albedo texture also reassign every linked object when using **Save As & Reassign**. Their saved paths and baselines advance together; restoring an older scene assignment marks the target as needing another save.
- Select Albedo, Roughness, Metallic, Normal, AO, Height, or Emission in the review to inspect each baked channel.
- The first export uses a new `.tres` destination, with five PNGs plus Height and Emission EXRs in a `textures/` subfolder. Subsequent saves remember that destination and show **Update & Assign** (or **Update Material** for 2D). The material keeps its path and Godot resource UID. Edit the destination to a new filename when you want a separate copy.
- Updates write changed textures in a revision folder before replacing the `.tres`. Earlier texture versions remain available for undo; they are not automatically deleted, so repeated updates increase disk usage. Imported source assets stay untouched.
- Matching completed previews supply the export pixels directly. Updates reuse unchanged textures when their pixels, files, and import settings still match the saved records. An albedo-only edit can therefore write and import just one map. Old exports without channel records need one save to establish this information.
- The saved project records the exported material's file hash. If that `.tres` was moved or edited outside GDDraw, choose a new destination. Older projects without this verification record need one fresh export before updates are available.
- The material uses the imported textures, white tint, unit channel factors, and the original scene UV placement. It becomes available outside GDDraw and in-game once you **save the Godot scene**.
- Scene assignment is one editor undo action per target, covering all its bindings. Artwork undo stays in GDDraw. Undoing artwork after export marks the output as needing another export; an exported target keeps its imported surface baseline. Undoing an update restores the previous material as a scene subresource using its earlier textures, including when you save and reopen that undone scene. Assignment undo does not roll back the exported file itself. Other scenes using the exported `.tres` will see the updated material when they load it.
- A missing scene, changed source material, or incomplete import prevents assignment. Failures before publishing keep the previous material and clean up the new textures for retry. If publishing succeeds but assignment fails, the saved files remain available. Successful rows remain saved if another row fails.
- Keep **Save layered project** checked to retain editable layers. Saving only `.gddraw` does not assign a scene material or mark the export as applied.

For a 2D document, **Export Painted Material…** creates the same seven textures and material with identity UV placement. It does not assign a scene object. You can reuse the exported resource from the Inspector or the material library. Ordinary 2D PNG save continues to export albedo alone.

## Coverage tools

- Pencil/Brush adds coverage with the existing size, head, hardness, pixel mode, mirror, and stroke-overlap settings. **Strength** in the tool bar controls the amount; foreground color alpha and Color alpha-lock do not affect material coverage.
- Eraser removes coverage from the selected Material layer, revealing lower layers.
- Fill adds coverage using visible **albedo at the start of the operation** for its tolerance and region matching, even when viewing Roughness or Metallic. Contiguous and global modes are supported. Material Fill is solid; color patterns and dithers remain Color-mode tools.
- Rectangle and lasso selections clip coverage. Hidden layers/groups and locked layers/groups reject material strokes. Layer opacity controls all channels together.
- A completed stroke is one undo step. Canceling a stroke or painting a no-op does not leave an empty automatically created layer behind.

**Strength** appears before Size in Material mode for Brush, Eraser, and Fill. It uses a percentage and retains its value when switching between Color and Material.

Changing the panel preview channel leaves the canvas and model unchanged. Painting still affects shared coverage of **all seven channels**. Panel previews show the selected material with its placement, independently of coverage and other layers. Roughness runs from smooth black to rough white; metallic runs from nonmetal black to metal white.

## Choosing versus replacing

Undo and redo restore artwork and layer values while keeping the material you are browsing selected. Quick settings refresh restored values when you are editing the same layer; selecting a layer explicitly still opens its material for editing.

Choosing another library material prepares it for the **next stroke**, which creates a new layer by default. It does not change existing artwork.

To keep the selected layer's coverage, choose another material and click **⋮ > Replace Selected Layer Material**. This explicitly replaces its source while preserving coverage and placement, and can be undone. Selecting a Material layer restores its saved source and placement in the panel, including sources no longer in the library.

Open the gear button to set X/Y scale, offset, and repeat/clamp. The shared **Preview:** dropdown in placement settings and New/Edit/Import Material defaults to **Material**. It lists only channels with an assigned texture: Albedo, Roughness, Metallic, Normal, AO, Height, and Emission as available. Choosing a channel replaces the sphere with its image in the same preview area. Clearing the displayed channel's file returns to Material. Constant-only materials offer Material alone. The editor's channel images reflect the saved result, including channel selection, roughness inversion and value, normal strength, height depth/inversion, and output size. The sphere's checkerboard uses the transparency colors from Settings.

Scroll over a channel to zoom around the cursor; middle-drag to pan, or enable **Move** and left-drag. Move and middle-drag also pan the zoomed Material view. **Fit** centers the complete image. The percentage reports image zoom; non-square maps retain their aspect ratio. Navigation changes only the inspected view. Scale, Offset, and Repeat continue to control material placement. The Material view keeps its shape/light controls and separate zoom. Scale and Offset each have adjacent X/Y fields. Hover the gear or sphere to identify the material or layer being edited. **Apply** commits the settings; **Cancel** restores the previous values. Layer placement changes are one undo step and preserve coverage. Draft values do not affect painting. Coordinates are normalized to the full canvas and independent of coverage.

**Albedo tint** in quick settings adjusts a brush or selected Material layer while retaining the original material's texture detail. The picker and reset button are disabled when no Albedo texture is assigned. The preview updates while choosing a color. **Apply** commits the tint along with placement; **Cancel** restores the previous settings. The adjacent reset button returns the draft to white, which restores the original color. Library materials and source images stay unchanged. Applying a shade updates the matching library tile for this session; selecting that tile again restores the shade. Adding a material preserves unchanged thumbnails and loaded material sources instead of rebuilding the whole library.

**Use parallax** is also available in quick settings when the material has a Height map. It changes depth shading for this brush or selected Material layer; it does not move vertices. Apply commits the choice, and Cancel restores it.

Quick settings and **Edit Material…** serve different purposes:

- **Quick settings** adjusts the next painting brush or selected Material layer without rewriting its library asset. A selected layer's adjustments affect its existing coverage and participate in undo.
- **Edit Material…** opens the full channel, output-size, mapping, and displacement editor. **Save Changes** updates a writable material asset, which can also be referenced by scene objects. **Save Copy…** creates another asset.
- The quick **Displacement** checkbox controls the current painted surface, including when no brush is selected. It is separate from brush placement and the library material. **Apply** commits it; the model-tools equivalent acts immediately. See the displacement guidance below for saving and restoring it.

Double-click any material tile to open quick settings; a single click selects the painting material. An adjusted library tile also shows a small settings gear. Click it, or choose **Quick adjustments…** from the tile's right-click menu, to open the same quick settings. The **Adjusted** summary lists changed tint, Scale, Offset, Repeat, and Parallax values. Its tooltip shows the saved defaults. **Reset Material** restores those defaults as a draft; press Apply to commit the reset or Cancel to keep the current adjustments. A material saved with custom mapping resets to that mapping, rather than unit scale. The original library asset is retained throughout.

A brush shade affects upcoming strokes. When its tint differs from the selected layer, painting creates a separate Material layer so earlier strokes retain their shade. Applying a tint to an existing selected layer recolors its existing coverage as one undoable change. Roughness, metallic, normal, AO, and height stay unchanged. Tint multiplies the original albedo in linear color space; it preserves texture detail but cannot lighten a dark source beyond its original color.

Editable tints, parallax adjustments, and saved material defaults are retained in layered document format 10, with shared original textures so settings can be reset after reopening. Existing documents still load. Documents without this adjustment metadata continue using format 9. Material exports bake the visible tint into their albedo texture and render without GDDraw installed.

Use **+** to create a material with a name, albedo color/texture, roughness and metallic values/maps, scalar channel selectors, and texture placement. A sphere previews the settings. **Create** saves it into the project material folder and selects it for the next stroke. **Cancel** leaves artwork unchanged. Use **⋮ > Save as New Material…** to save an independent copy of the selected snapshot. Creating a new material refuses to overwrite existing files.

### Link existing materials

Drag a supported project `.tres` or `.res` material from Godot's FileSystem into Materials to add a reference. Its material and texture files stay in their original folders. Dropping the same file again selects its existing entry. References live in `res://gddraw/materials/library.json`; keep this file with the project.

References use Godot resource UIDs when available, with the last known path as a fallback. Moves through Godot update paths; UID-backed references also resolve after a rescan. If the source is missing or its identity changed, its tile remains available with **Locate File…** in the context menu. Locate reconnects the entry without changing the source file.

The material editor shows the current **Location**, with buttons to reveal it in the FileSystem and copy the full path. Importing maps or a ZIP shows the **Source** separately from **Save location**. **Browse…** chooses the output file. **Save Copy…** starts beside the source material, or in the configured library for embedded and read-only materials. Copies saved to an explicit filename keep their new textures in a sibling `<filename>_assets/textures/` folder.

Each channel's **Choose file…** starts in that channel's source folder, falling back to the material's source or library folder. For packed `.blend` and ZIP maps it opens the folder containing the source file. Packed maps are decoded in memory, rather than extracted beside the source; saving the material writes its individual texture files.

Use **Reassign source textures** (the refresh icon beside Source) to reread the same folder, texture files, ZIP or `.blend` and reopen **Choose Material Textures**. Matching channel choices and the selected material/resolution are restored. **Use These Maps** applies the revised assignments while retaining your material name, tint, strengths and placement; **Cancel** keeps the current draft. The button is available while editing an imported texture source; saved Godot materials continue using their individual channel file controls.

### Editing library materials

The gear panel keeps placement and channel inspection close to painting. Below the preview image and above the Preview dropdown, edit a library material's display name and choose **Rename** (or press Enter). This keeps its file path and resource UID unchanged. Layer names are edited in Layers; embedded and read-only materials require a saved copy.

Choose **Edit Material…** for the shared New/Import/Edit dialog. Channel rows combine the file picker, clear button, and applicable tint, value, component, strength, or inversion controls. Texture size, mapping, and displacement have separate sections. The preview sits below the scrollable controls with zoom out, zoom in, and reset. The gear panel offers the same zoom controls for its sphere and channel images, at the lower right of the preview area. Zoom does not change texture size or material settings.

The Roughness row has an **Invert** toggle beside its component and Value controls. Use it for smoothness maps: the selected component becomes `1 - value` before the Roughness multiplier is applied. Smoothness filenames enable Invert during import; when both roughness and smoothness maps exist, roughness is preferred. You can change the detection manually. The source image and displayed filename are preserved. Saved materials contain the resolved roughness map for ordinary Godot rendering, plus a lossless input copy and editing settings so reopening or saving a copy retains the toggle without applying inversion twice.

The sphere and library thumbnails show the material's saved displacement. Height-only materials follow their saved **Use parallax** setting. There is no separate material-preview visibility switch to hide authored displacement.

**Save Changes** updates a supported project `.tres` at its existing path and UID. Changed textures are written under a new `revisions/` folder so original/shared textures remain intact. These retained revisions use additional disk space. **Save Copy…** creates an independent material. Embedded or read-only resources, binary `.res` materials, and materials using unsupported settings are edited as copies. Changing **Use displacement** with a height map switches the saved material between StandardMaterial3D and GDDraw's shader. The viewport's View menu display preference remains independent of this saved setting.

Saved library edits do not replace existing painted-layer snapshots. Use **Replace Selected Layer Material** when that is intended. Direct scene resource references update; a change of material type updates assignments in the currently edited scene through editor undo.

Right-click a tile for **Edit Material…**, **Save Copy…**, **Re-import…**, **Show in FileSystem**, or **Remove from Library…**. Right-clicking does not switch the painting material. Re-import uses the recorded source paths when available; otherwise choose the original pack or files. Review the draft before saving. Removal hides the library entry and keeps the material, its textures, and scene references intact. It remains removed after rescanning; drag it in again to restore it. Removing an entry retains unchanged material thumbnails and loaded brushes. If the selected material is removed, the panel selects a remaining material or clears the quick settings when the library is empty.

Closing the authoring dialog clears its fields, source images, messages, and preview. **New Material** always starts fresh; **Edit Material** reloads the saved resource. Import details are available through the info button beside Channels (hover or click); errors preventing creation or saving remain visible below. Direct 2D channel-layer editing is planned after 0.5.0.

## Importing a material

Click **+** in Materials, then **Import…** in the New Material dialog. Select one or more PNG, JPEG, or WebP textures, a ZIP texture pack, packed textures from a `.blend` file, a Godot `StandardMaterial3D`, or an unmodified GDDraw displacement shader `.tres`/`.res`. You can also drag a texture folder, `.blend` file, ZIP, or texture images onto the Materials list from Godot's FileSystem or your operating system's file browser. A folder is searched recursively and opens the same import review, with material/resolution choices when multiple sets are found. Source files stay in place; nothing is saved until **Create**. If a folder has no loose texture images and contains one `.blend` file, its packed textures open automatically. For multiple `.blend` files, choose or drop one file. Drop one material folder at a time (up to 512 texture files).

Common filename words map to these slots:

- Albedo: `albedo`, `basecolor`, `base_color`, `diffuse`, `color`.
- Roughness: `roughness`, `rough`, `rgh`; `smoothness` also enables **Invert**.
- Metallic: `metallic`, `metalness`.
- Normal: `normal`, `norm`, `nrm`, `nor`, with common OpenGL/DirectX suffixes.
- AO: `ao`, `ambient_occlusion`, `ambientocclusion`, `occlusion`.
- Height: `height`, `heightmap`, `displacement`, `displace`, `disp`.

For example, `stone_basecolor_2k.png`, `stone_roughness_2k.png`, and `stone_height_16bit_2k.png` belong to the same Stone material/resolution set. These rules apply to loose files, ZIP entries, and packed Blender image names.

Channel names determine map assignments; material names and resolutions determine which maps belong together. Image precision and copy suffixes after a channel, such as `height_16bit` or `height - Copy (2)`, do not create another material set. Original filenames stay unchanged. If both an original and a copied map exist, choose between them during review; GDDraw does not silently prefer one.

Import also checks for nearly matching material groups in the same folder and resolution. When a missing channel has a likely companion map, the review shows **Additional matching maps found** and marks its dropdown entry **(suggested)**. Hover the entry to see its source group and matching reason. Suggestions stay unassigned until you choose them. **Use Suggested Maps** fills empty channels that each have one suggestion; it preserves existing choices and leaves multiple candidates for manual selection. Different material numbers, resolutions, and folders are not suggested together. Unsupported and unclassified images are not guessed into missing channels.

Known precision/copy cleanup is explained in the review and the Channels info button after importing. Accepted suggestions are also recorded in those import details. No source files are renamed or changed.

**Packed Blender textures do not require Blender or Python to be installed.** GDDraw reads the embedded PNG, JPEG, and WebP images in memory and presents channel assignments for review. It supports little-endian 32/64-bit legacy headers and the newer 17-byte header, including gzip and concatenated Zstandard compression with declared frame sizes. Original files are never modified or unpacked to disk. The source `.blend` path remains visible in the material editor; **Create** uses the normal material save workflow.

This imports image maps, not Blender's material node graph: procedural textures, color adjustments, shader mixing, and linked external images are not converted. Unsupported formats such as EXR are listed as skipped. Materials without packed images show an explanation instead of claiming a successful conversion. Blend inputs are limited to 256 MiB on disk, 512 MiB expanded, 512 packed images, and 64 MiB per packed image. Scripts stored in a `.blend` file are never executed. A single texture also discovers matching files in the same folder. Common names such as BaseColor, Albedo, Diffuse, Roughness, Metallic, Metalness, Normal, AO, Height, and Emission populate the supported slots. A lone unclassified image is suggested as Albedo for review. When a pack contains both recognized texture sets and unclassified images, the recognized sets appear first. A separate image such as `Material_2001.png` remains available without replacing the default assignments for the named texture set.

Review dropdowns list likely channel matches first, followed by all other supported image files from the import selection or ZIP. Files from another detected material or resolution remain available for manual assignment, without changing automatic defaults. Preview images are excluded from automatic channel matching. Importing again replaces the draft and immediately displays the new import's preview while its full-resolution textures are prepared. Cancelling file selection or assignment review keeps the current draft and preview.

Normal maps add lighting relief without changing geometry. OpenGL names such as `nor_gl`, `NormalGL` or `normal_opengl` take precedence when a pack also includes DirectX normals. DirectX-only maps (`nor_dx`, `normal_dx`, `normal_directx`) are converted by flipping green; normals without a convention suffix are treated as OpenGL. **Normal strength** in the creation dialog ranges from 0 (flat) to 1 (full strength).

AO (ambient occlusion) darkens ambient light in crevices. `ao`, `occlusion`, and `ambient_occlusion` filenames are recognized. Both channels share the material's paint coverage, UV placement, opacity, and undo history. Inspect them using the panel's **Preview:** dropdown. Missing normals use a flat surface; missing AO uses white (no occlusion). Existing materials and older projects retain those defaults. Height/displacement maps (`disp`, `displacement`, `height`, `heightmap`) populate the Height slot. **Height depth** in the creation dialog controls height-detail strength from 0 (flat) to 16, starting at 5. White represents raised areas; enable **Invert height** if white represents recesses. Inspect the stored map with **Preview: Height**. Reimport an older texture set to pick up its height file, then explicitly replace the material on existing layers if desired.

**Use parallax**, beside Height Depth, is off for new materials and texture imports. Existing materials retain their previous setting. Enable it to use Godot's deep parallax mapping, which shifts texture sampling to simulate relief. It does not change mesh geometry, silhouettes, collision, or cast shadows. Painting and cursor picking still use the underlying mesh UVs; at steep viewing angles the apparent surface can differ from the brush's geometric hit point. Use moderate depth or the 2D view for precise texture placement. Lighting and actual geometry on a material website can still differ from this preview.

Turning **Use parallax** off retains the height map, Depth, inversion, and normal-map lighting. Mesh displacement can still use the height map independently; with both effects off, height does not produce visible relief. The editor saves the original height input separately so reopening or saving a copy preserves editable Depth and inversion, including zero Depth.

Depth and inversion are baked into the rendered floating-point height map, with white as zero displacement and a common output scale of 16. This lets several materials retain different relief amounts under shared coverage. Saved maps can therefore look lighter than the source. When enabled, standard materials use deep parallax at 16–32 layers; imported Godot materials are normalized to this quality setting for painting. Negative depth and custom tangent/binormal flips are not supported for painting. The original scene material stays intact until an explicit Export & Assign.

See [Godot's height mapping properties](https://docs.godotengine.org/en/4.4/classes/class_basematerial3d.html#class-basematerial3d-property-heightmap-enabled) for the engine's parallax behavior.

Packs containing several material sets or resolutions open a selection dialog. Duplicate channel matches remain unassigned until you choose a file. Review the suggested name, filenames, scalar channel selectors, values, placement, and sphere; each map can be replaced or cleared. Missing maps use constant values. Notices identify unsupported or unclassified files. Packed ORM/ARM and gloss-to-roughness conversion are deferred; those maps are not assigned automatically.

Godot material import copies supported settings into a new draft and reports properties that cannot be carried over. It does not modify the original resource. Scripted, multipass, and arbitrary shader materials are rejected. External materials with project-relative dependencies must first be brought into the current Godot project; missing dependencies are listed rather than silently replaced.

Use the shared **Texture Size** slider in the creation dialog to choose common sizes or return to **Original** (default). The **X** and **Y** fields on the right show the output dimensions and accept custom values. They are linked by default; use the chain button to edit them independently. Common slider points use the original proportions of Albedo, or the largest assigned map if Albedo is absent.

A chosen size applies the same X/Y dimensions to every assigned map, including smaller maps in mixed-resolution sets. **Original** instead preserves each map's own imported dimensions. This applies to both the saved material and its painting source; original files remain untouched.

Changing this choice always starts from the original imported images. Returning to Original restores their full resolution. The sphere updates automatically after size edits, using textures at the selected resolution before you create the material. An "Updating preview…" label indicates background resizing; stale results are discarded when you change the size again. The shared X/Y fields show the selected resolution. Lower resolutions reduce preparation time, PNG saving time, and texture memory, at the cost of fine detail. Height is saved as lossless floating-point EXR; other maps remain PNGs at the chosen resolution. Sixteen-bit height PNGs retain their precision during import, resizing, painting, and export. Height sampling stays smooth when color uses pixel filtering. Layered documents use format 9 for float height sources and still open older formats, including their original 8-bit height data.

Nothing is written by Import. **Create** saves a new folder beneath the configured material library, for example:

```text
Painted Copper/
    Painted Copper.tres
    textures/
        albedo.png
        roughness.png
        metallic.png
        normal.png
        ao.png
        heightmap.exr
```

Only channels with textures produce image files; constants stay in the `.tres`. Choosing an explicit output file uses the sibling assets layout described above. Folder and material filenames preserve the entered spaces and capitalization; invalid filename characters are sanitized. Existing folders or matching legacy material files are protected. Failed saves remove their own partial output. Canceling the creation dialog creates no files, and canceling set selection preserves the draft.

ZIPs are read in memory without extraction, with limits of 512 entries, 256 MiB compressed, 512 MiB expanded, and 64 MiB per entry. Unsafe/duplicate paths, encrypted entries, and ZIP64 are rejected. Imported image files are limited to 64 MiB and 64 megapixels, with a maximum dimension of 16,384 pixels.

## Project library

The default folder is `res://gddraw/materials`, configurable in **Edit > Preferences > Files > Materials**. **Add folder…** includes other project libraries, such as `res://bk_assets/materials`, without moving resources or changing the default save destination. GDDraw ships no material assets or presets; a new project's material library starts empty. Subfolders are included, with a 512-resource scan limit. Overlapping roots are deduplicated. Use **+** to create or import the first material when the library is empty. Use **⋮ > Refresh Materials** to rescan and **Small / Medium / Large Tiles** to choose the grid size, remembered per project. Sphere thumbnails load on demand for visible rows and a small scroll buffer. Up to two thumbnail requests run at once, with up to 64 rendered images cached across shapes and lighting variants. Offscreen images remain reusable until evicted from that bounded cache. Adding or removing an entry keeps unchanged thumbnails and pending requests attached to their material. A single shared sphere renderer produces independent thumbnails with consistent lighting and framing; it stops rendering between requests.

Supported `.tres` and `.res` resources use opaque `StandardMaterial3D` or GDDraw's generated displacement shader, per-pixel shading, and Mix blending. Albedo tint, roughness/metallic factors, scalar texture channel selectors, normal strength, AO, height depth/inversion, and UV1 scale/offset/repeat are resolved into an independent snapshot. Source files and textures are never modified. Refreshing the library does not change existing layers; layered files embed their source data.

Painting snapshots are prepared in the background when chosen. Recently used sources share a bounded cache; larger sources still work but may need preparation again after eviction. Rapid clicks replace waiting selections, and only the latest choice becomes active. Loading text and progress appear in a reserved footer, keeping the grid fixed. Large sources can become ready for painting while their remaining detail continues to load; the status distinguishes brush loading from background detail loading. Operations requiring completed detail wait for it. A busy cursor appears over the material grid and the 2D/3D painting views while the source is loading; material strokes wait until it is ready. Color tools and view navigation remain usable, and normal cursor feedback returns on completion. Unsupported resources report a reason and require choosing a valid material before painting, so a failed selection cannot silently paint with the previous source. Material/texture reloads and Refresh Materials invalidate affected cached sources. Existing painted layers retain their independent snapshots. Thumbnail requests remain limited to nearby entries. Hover the library status text for scan-limit details. Transparency, HDR albedo textures/colors, custom specular strength, scripted/multipass materials, arbitrary/modified shaders, triplanar mapping, vertex tint, and additional surface effects such as clearcoat and detail are not supported for material painting. Normal strength outside 0–1 and AO using UV2 or a custom direct-light effect are not supported for painting. Godot material import reports any omitted AO settings. Texture previews currently use nearest-neighbor sampling, independent of the source material's filter setting.

**⋮ > Responsive painting preview** is enabled by default. On large surfaces, it can show Albedo while a stroke is active and refine the other material detail after release. It changes interactive feedback, not the final texture resolution or saved channels. Background refinement/loading is reported in the status area.

## Material displacement and preview visibility

**New/Edit Material → Use displacement** determines whether the saved material moves mesh vertices. With it enabled, saving creates a **ShaderMaterial** with the authored Amount, Midlevel and edge settings. With it disabled, saving creates **StandardMaterial3D** and height follows **Use parallax**. A height map makes displacement available but does not enable it automatically. Importing an existing GDDraw displacement material restores its settings.

Library thumbnails and selected-material previews show authored displacement automatically. A material without vertex displacement keeps its ordinary mesh shape; its Height map follows **Use parallax** instead.

- **Amount** controls geometry depth relative to the sphere's diameter of 1.
- **Midlevel** sets the neutral height after height strength and inversion are applied. The default of 1 keeps white at the original surface and moves darker heights inward, matching GDDraw's saved height convention. Lower values move more of the surface outward; framing adjusts to keep it visible.
- Amount and Midlevel in New/Edit Material are saved settings in mesh-local units. Turning **Use displacement** off retains the height map; **Use parallax** controls its simulated relief. Hiding displacement with a preview visibility control only changes the display.

Displacement uses one reusable PBR shader and a dense preview sphere allocated on demand. It retains albedo, roughness, metallic, normal, and AO, with lighting normals following the displaced surface while retaining authored smooth normals on flat areas. It does not run parallax on top of displacement. Grid thumbnails share one renderer and dense sphere. Previews are cached and rendered only for nearby tiles. Nonseamless maps can expose seams on the sphere, and detail is limited by mesh density and preview map resolution.

**View → Show displacement (preview only)** controls the **3D viewport**. It is enabled by default and remembered per project. Active and context objects use their saved displacement settings and existing geometry. Height-only materials follow their saved **Use parallax** setting and do not move vertices. Height strength still applies. The toggle preserves viewport lighting, UV placement, and material slot visibility. It never subdivides or changes the original scene mesh.

**Direct 3D brush picking still follows the original surface.** Use the 2D canvas with the live displaced viewport for precise placement, or disable viewport displacement while drawing directly on the model. The display remains stable during strokes rather than automatically flattening. Accurate displaced-surface picking is still pending.

**Shader materials remain shaders through painting, Save, Update, and Export.** The generated shader code is embedded in the `.tres`, alongside a surface description; PNG maps and the EXR height map stay in the material's texture folder. The asset renders without GDDraw installed. Only our generated, unmodified shader is recognized for continued editing. Editing its supported uniforms is understood on reimport; changing shader code is outside the supported workflow.

Layered documents retain shader settings with their material sources. An imported shader surface supplies output Amount and Midlevel. For a new document, the first visible displacement material layer in stack order supplies them on the first export. That export retains the settings for subsequent saves, including when layers are hidden. These are whole-output settings; different layers do not run separate vertex shaders. Their height detail continues to blend through coverage. The first visible layer with a height map supplies the combined surface's parallax setting. That setting is retained in painted previews, exported materials, and layered documents.

Library and viewport display preferences never change the saved material type. Scene assignment remains undoable. The mesh still needs enough vertices to show the requested detail; material export does not subdivide it or change collision.

### Preserving displacement edges

**Preserve edges** defaults on when enabling displacement for a new material. In New/Edit Material, expand **Advanced displacement** to change it or its **Edge width**. Existing materials retain their saved settings, including explicit opt-outs. Protection keeps sharp joins, open borders and UV seams connected. **Edge width** controls the transition as a percentage of the mesh's longest dimension (default 3%). Boundary vertices remain at their original positions; displacement increases toward the interior. This flattens a border rather than wrapping rocks around corners or clamping the entire surface to its original bounds.

Disabling protection can separate faces at hard edges or UV seams, producing gaps or spikes. It remains available for smooth surfaces or terrain where moving the boundary is intentional. An amber **i** beside Advanced displacement explains this risk even while the section is collapsed. The Materials panel's status dot also warns about unprotected displacement on the current surface, selected material, visible material layers, or neighboring material slots; matching settings do not suppress this warning.

Adding a protected material layer can change protection for the whole surface if the document has no imported or saved displacement settings. With those settings already present, they keep priority. Height detail blends only through layer coverage, while ordinary color paint leaves height unchanged. A smoother-looking painted area therefore does not mean its mesh seams have been repaired.

For an existing scene object:

1. Open the object for painting in GDDraw's 3D view.
2. Open **Model tools and status** in the 3D viewport, or click the Materials status dot/message, then choose **Prepare edges…**. The dialog names the object it will prepare; Godot's scene-tree selection does not change this target.
3. Choose **Keep current geometry**, or a subdivision density for coarse meshes. Check the resulting triangle count, then **Prepare**.
4. Confirm **Advanced displacement → Preserve edges** is enabled in its material's edit dialog and save the material.
5. Save the Godot scene to retain the prepared mesh.

The compact loading/status row also shows edge preparation, without covering the 3D preview. Click or hover its left-hand dot for the full explanation. A neutral dot means ready or preview-only preparation; blue indicates loading, amber a warning, and red a failure. Text describes the state as well. **Prepare edges…** keeps current geometry by default; **Subdivide…** opens the same dialog at Low density and waits for a triangle estimate before allowing confirmation. These actions live in the model-tools menu and remain listed when the object is ready. Actions are disabled with an explanation when the object is unsupported, its source scene is unavailable, or material loading is in progress. The viewport's tools icon has a colored dot when a warning or failure needs review. The same menu contains the surface displacement disable/re-enable action and scrollable notes. The status line keeps its text and thin progress bar without object-fix buttons.

Preview-only preparation protects GDDraw's private copy; it does not modify the scene mesh. If protection cannot be prepared, protected displacement is suppressed in the preview instead of deforming an unsupported mesh.

Rigged meshes show an amber **Protected displacement unavailable** notice only when their current or selected painting material requests displacement with Preserve edges. Selecting such a material warns before the first stroke, even while its detail maps are loading, and offers the surface disable action. Ordinary texture painting does not show a preparation failure. This is a current GDDraw limitation; the preview display toggle does not change the material's saved settings, so hiding displacement alone does not remove the assignment limitation.

Rigged meshes show **Unprotected displacement** for authored displacement with Preserve edges off. The warning appears on selection, including while maps load, and offers the same surface disable action. Height-only materials follow **Use parallax** in both preview and saved output, so they do not produce vertex-displacement or edge-preparation warnings. Existing materials are not silently converted: enable **Use displacement** in Edit Material and save to opt into geometry displacement.

Click the status dot and choose **Disable displacement for this surface** to turn off vertex displacement and parallax for the current painted surface. Height textures, painted layers, and the previous displacement settings are retained; library materials stay unchanged. The status becomes **Displacement disabled**, and the same dialog offers **Re-enable displacement for this surface**. Quick settings expose a **Displacement** checkbox, including after reopening a saved disabled surface. Checked means enabled for the current surface; unchecked means its height effects are suspended. **Apply** commits the change and **Cancel** restores the checkbox. The control remains usable on unsupported meshes, so their displacement can be turned off. It is disabled when there are no authored or suspended displacement settings. The model-tools action reflects the same saved surface state and acts immediately. Affected height-material tiles show a gear and explain that displacement is disabled on the current surface. Reset Material restores tint, mapping, and parallax without removing the object's displacement override. Re-enabling restores the previous settings and any compatibility warning. This is a surface/material setting, separate from the preview visibility menus. Save the painted material and layered document to persist it; the saved material retains its height texture and suspended settings for reopening. Shared bindings of the same painted surface share this choice. Undo and redo support the change.

Preparation replaces only the current object's mesh with a copy, retaining its surface shape, UVs, colors and material assignments. Subdivision interpolates attributes for new vertices. Editor undo restores the original resource. CSG roots offer an explicit bake: a static mesh copy is added and the editable original is hidden. The original keeps its collisions; later CSG changes do not update the copy. The active painting session follows the static copy, retaining painted layers. Save the scene and layered document to retain that new binding. Nested boolean operands must be prepared through their complete root.

Painted-material saves automatically prepare supported MeshInstance3D targets when Preserve edges is enabled, including separate meshes sharing one material. The mesh replacement and material assignment share one undo action. CSG targets require the explicit bake first. Library materials and standalone 2D exports cannot prepare an unknown destination mesh: with protection enabled, unprepared meshes remain undisplaced until prepared. Turning protection off restores ordinary displacement.

The generated shader and mesh data are portable; saved scenes do not need GDDraw installed. Edge distances occupy CUSTOM0. Existing CUSTOM0, skinning, blend shapes, generated LODs, and meshes above 500,000 vertices are rejected without changing the source. Automatic preparation during painting/export keeps existing subdivisions; additional geometry is an explicit choice in the preparation dialog. Subdivision uses a shared grid in mesh-local space, including cylinder caps, without smoothing or shrinking the original surface. A low-poly cylinder retains its original faceted silhouette; start with sufficient radial segments for a round outline.

Low/Medium/High/Very high correspond to 16/32/64/128 divisions along the mesh's longest dimension. Triangle counts are calculated in the background, with a limit of 250,000 triangles across the selection and 500,000 vertices per mesh. Choose a lower density or prepare fewer objects if the limit is exceeded. Existing prepared meshes can be subdivided again; their edge distances are recalculated. Repeating the same grid density does not add another subdivision level. Reducing density does not simplify an already dense mesh; undo to restore earlier geometry.

Subdivision supports standard normals, tangents, UV1/UV2 and vertex colors. It refuses unrelated custom vertex channels rather than discarding them; **Keep current geometry** retains the original preparation behavior. Collision is not rebuilt, and painting still uses the undisplaced surface. Preparation refreshes the active preview, UV overlay and paint geometry while retaining artwork and camera framing; undo and redo refresh them too. Preview preparation is cached, and changing Edge width needs no rebake.

### Centered displacement

Enable **Edit Material → Use displacement → Center displacement**, then **Save Changes**, to place displacement around the height map's estimated average rather than below the manual Midlevel. This reduces recessed box faces and pinched cylinder bodies when combined with Preserve edges. It can also be used without edge protection. Existing prepared meshes can be reused; no new mesh preparation is needed.

Centering changes the neutral height, not Amount or the height differences between stones and gaps. Height strength and inversion are included in the calculation. Manual Midlevel is disabled while centering is enabled and retained for when it is turned off. Existing materials remain in manual mode until explicitly changed.

Edge protection still tapers displacement near protected boundaries. Centering is not exact volume preservation and does not make stones wrap around corners. The reference is a bounded estimate over the whole height map; a cropped UV region may have a different average. Subdivision requirements, including cylinder caps, remain unchanged.

The reference is saved in the embedded shader, so the material works without GDDraw at runtime. Preview, library editing and painted export compute it from the current map. Live painting uses existing CPU buffers, with a bounded texture cache for unchanged maps. Generated shader v5 adds this option; v6 adds emission. Earlier shader versions remain readable.

### Smooth displacement and older materials

For contour bands in a material created by an earlier build, reimport the original texture pack and create a new material. Regenerating an existing 8-bit height file cannot recover the missing height levels. New imports preserve 16-bit height PNGs as float data and export them as EXR. EXR output is supported through Godot material resources; raw EXR texture-pack import remains separate work.

Displacement shading derives smooth normals from the height field when no authored normal map is available. A matching normal map supplies the lighting directly, without adding the same slopes twice. Geometry still needs subdivisions in both directions for a rounded silhouette. Start with a small Amount (new materials default to 0.08 mesh-local units); changing the mesh's size changes the relative strength of that depth.

Earlier GDDraw displacement shaders remain readable. To regenerate a library material, use **+ → Import**, select its `.tres`, keep **Use displacement** enabled, and create a new material folder. Amount, Midlevel and supported textures are retained. Apply the new resource to the mesh. Existing painted projects can use their normal **Update material** workflow to regenerate the embedded shader at the existing export destination. Existing `.tres` files are not rewritten on load.

Import feedback names skipped image formats, including EXR normal and roughness maps, without interrupting automatic assignment. Selection review is reserved for ambiguous files or multiple texture sets. PNG, JPEG and WebP remain the supported inputs. For example, the Ganges River Pebbles Blender pack contains EXR normal/roughness textures; choose supported versions of those maps to import their detail.

## Current boundaries

- Packed texture output is not implemented; exports use seven separate textures.
- Updates require the export record saved in the layered project; arbitrary existing materials cannot be overwritten through this workflow.
- Canvas resize, crop, scale, and albedo-only merging/rasterizing are blocked when they would lose material data. Material masks cannot yet be moved or transformed as pixel selections.
- Individual-channel painting and accurate picking on displaced geometry remain future work.
- Source tiles share a bounded cache, and short strokes update their affected area. Large fills, source imports, full previews, and history restoration can still pause; performance depends on texture size, model complexity, and layer count.
