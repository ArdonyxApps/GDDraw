# Materials

The 0.5.0 development build supports material coverage painting in **2D documents
and compatible imported 3D surfaces**.
Each Material layer contains albedo, roughness, metallic, normal, AO, and height values or textures,
controlled by one coverage mask. The canvas keeps its normal artwork view;
inspect the selected material's channels inside the Materials panel.

## Try it

1. Create or open a 2D document and choose Pencil/Brush, Eraser, or Fill.
2. Change **Color** to **Material** in the tool options. The Materials panel opens.
3. Choose **Matte white**, **Polished metal**, or a material from your project folder.
4. Paint on the canvas. The first stroke creates a Material layer; subsequent strokes
   with the same material and placement continue that layer.
5. Open the gear button and choose **Roughness** or **Metallic** from **Preview:**
   to inspect that material without changing the canvas.
6. Save with **File > Save Layered Project** to preserve all channels and coverage.

Materials and Palettes have independent rail toggles. Their tabs and split positions
use the existing panel layout controls. Opening Materials keeps Palettes open.
The search field beside the gear filters material names as you type, ignoring case.
Use its clear button to show all materials again. Filtering keeps your current paint
material selected, including when it is hidden from the results.
Choosing a material switches painting to Material mode. Choosing a palette color
or a recent color switches back to Color mode, retaining the chosen material for
later use.

## Try it on a model

1. Import textured objects through the 3D hierarchy picker and switch to **3D** view.
   The model preview uses the imported albedo, tint, roughness, metallic, normal, AO, and height settings
   immediately. Choosing a brush material affects only subsequent painting.
2. Choose **Material**, then **Polished metal**, and draw directly on the model.
3. The first changed stroke captures a locked **Imported surface** layer underneath
   your existing Color layers. Unpainted surface channels retain their original
   values. A private lit preview displays all six channels together.
4. Brush/Eraser strokes can cross compatible objects and material slots; the whole
   gesture is one undo step. Fill uses the visible albedo region under the click.
5. Switch to the flat texture view to paint the same target. The Materials panel's
   **Preview:** dropdown inspects the selected source; export review inspects baked channels.
6. Choose **File > Save** or **Export material…** in Materials. Review the
   **Export & Assign** rows, then save. Each row creates six textures and a new
   material and assigns it to the listed objects. Save the Godot scene afterwards.

This 3D pass supports opaque StandardMaterial3D surfaces with albedo tint and
usable UV1 coordinates. Enable **Texture Repeat** on the scene material to paint
UVs outside 0–1, including negative UVs, scale, and offsets. With repeat disabled,
transformed UVs must stay inside 0–1.
When a hierarchy is imported, bindings sharing an albedo texture are grouped by
their authored material settings. Different roughness, metallic, UV placement,
texture references, and other surface settings automatically get separate stacks.
Matching bindings continue to share one stack. Resource names do not affect sharing.
Both Color and Material painting respect these boundaries.

On repeating surfaces, Brush/Eraser footprints wrap across texture edges and Fill
connects matching regions across opposite edges. Material painting in the flat
texture view uses the same wrapping. Linked hover and UV overlays follow the
scene's texture placement. Painting one texel changes every place that texel
repeats on the model; tiles do not have independent artwork. Exports retain one
texture tile plus the scene material's original scale, offset, and repeat setting.

On a tinted surface, the first changed Material stroke places existing artwork
inside **Imported color layers**. This group applies the original tint after
compositing its children, preserving overlapping translucent artwork. Color pixels,
Gradient recipes, and Text recipes remain editable. New Material strokes are
created above the tinted group and use the chosen material's own color. Erasing
their coverage reveals the original tinted artwork and surface properties.

Keep existing artwork inside that group to retain its imported tint; moving a
layer out removes the inherited tint. Group visibility and opacity still work.
The original surface is opaque, so its material and texture alpha do not create
transparency. Undoing the first stroke restores the original hierarchy. Exports
bake the tint into albedo and use white material tint to avoid applying it twice.

Older shared Color stacks are separated when their layered project is reattached.
Each new stack retains a copy of its artwork, groups, and selected layer. Save the
layered project to preserve that migration. Separate texture resources remain
separate even if their current pixels happen to match; import does not decode maps
just to search for equivalent resources. If scene settings change during editing,
reopen the hierarchy to rebuild the sharing boundaries.

Reopening checks that the original scene surface still matches its saved binding.
If the scene material has changed, restore it or open the document as layers only.
The archive retains the captured material data independently of library files.
Reattachment accepts the original source or a material previously exported by this
document, so saving the scene with the applied material does not break editing.

## Exporting and applying

**File > Save Layered Project** saves editable artwork only. In a coordinated 3D
session, ordinary **File > Save** opens the combined output and layered-project
review. **Export material…** in Materials also opens this review.

- A 3D Material row uses **Export & Assign**; it applies to every binding named in
  that row's preview label/tooltip. Shared targets export once and share one new
  material. Ordinary Color targets retain their PNG save actions.
- Separated Color targets must use **Save As & Reassign** with a new destination.
  This updates every matching binding in that stack and protects the shared source
  image used by other stacks.
- Select Albedo, Roughness, or Metallic in the review to inspect each baked channel.
- Choose a fresh `.tres` destination. Default destinations have a folder per
  material. The export writes `<name>_albedo.png`, `<name>_roughness.png`, and
  `<name>_metallic.png` into a `textures/` subfolder beside the material.
  Existing outputs are protected; subsequent exports use a new name so originals
  and previous versions remain available for scene undo.
- The material uses the imported textures, white tint, unit channel factors, and
  the original scene UV placement. It becomes available outside GDDraw and in-game
  once you **save the Godot scene**.
- Scene assignment is one editor undo action per target, covering all its bindings.
  Artwork undo stays in GDDraw. Undoing artwork after export marks the output as
  needing another export; an exported target keeps its imported surface baseline.
- A missing scene, changed source material, or incomplete import prevents
  assignment. Written outputs may remain after a later failure; the review reports
  the affected item and allows a retry with a fresh destination. Successful rows
  remain saved if another row fails.
- Keep **Save layered project** checked to retain editable layers. Saving only
  `.gddraw` does not assign a scene material or mark the export as applied.

For a 2D document, **Export material…** creates the same six textures and material
with identity UV placement. It does not assign a scene object. You can reuse the
exported resource from the Inspector or the material library. Ordinary 2D PNG save
continues to export albedo alone.

## Coverage tools

- Pencil/Brush adds coverage with the existing size, head, hardness, pixel mode,
  mirror, and stroke-overlap settings. **Strength** in the tool bar controls the amount;
  foreground color alpha and Color alpha-lock do not affect material coverage.
- Eraser removes coverage from the selected Material layer, revealing lower layers.
- Fill adds coverage using visible **albedo at the start of the operation** for its
  tolerance and region matching, even when viewing Roughness or Metallic. Contiguous
  and global modes are supported. Material Fill is solid; color patterns and dithers
  remain Color-mode tools.
- Rectangle and lasso selections clip coverage. Hidden layers/groups and locked
  layers/groups reject material strokes. Layer opacity controls all channels together.
- A completed stroke is one undo step. Canceling a stroke or painting a no-op does
  not leave an empty automatically created layer behind.

**Strength** appears before Size in Material mode for Brush, Eraser, and Fill.
It uses a percentage and retains its value when switching between Color and Material.

Changing the panel preview channel leaves the canvas and model unchanged. Painting
still affects shared coverage of **all six channels**. Panel previews show the
selected material with its placement, independently of coverage and other layers.
Roughness runs from smooth black to rough white; metallic runs from nonmetal black
to metal white.

## Choosing versus replacing

Choosing another library material prepares it for the **next stroke**, which creates
a new layer by default. It does not change existing artwork.

To keep the selected layer's coverage, choose another material and click
**⋮ > Replace Selected Layer Material**. This explicitly replaces its source while preserving coverage
and placement, and can be undone. Selecting a Material layer restores its saved
source and placement in the panel, including sources no longer in the library.

Open the gear button to set X/Y scale, offset, and repeat/clamp.
The **Preview:** dropdown defaults to **Material Sphere**. Choose Albedo,
Roughness, or Metallic to replace the sphere with that channel in the same preview
area; placement controls remain visible below. The sphere's checkerboard uses the
transparency colors from Settings.
Scale and Offset each have adjacent X/Y fields. Hover the gear or sphere to identify
the material or layer being edited. **Apply**
commits the settings; **Cancel** restores the previous values. Layer placement
changes are one undo step and preserve coverage. Draft values do not affect painting.
Coordinates are normalized to the full canvas and independent of coverage.

Use **+** to create a material with a name, albedo color/texture, roughness and
metallic values/maps, scalar channel selectors, and texture placement. A sphere
previews the settings. **Create** saves it into the project material folder and
selects it for the next stroke. **Cancel** leaves artwork unchanged. Use
**⋮ > Save as New Material…** to save an independent copy of the selected snapshot.
Existing library files and bundled originals are protected from overwriting.

## Importing a material

Use **+ > Import…** in the creation dialog. Select one or more PNG, JPEG, or WebP
textures, a ZIP texture pack, or a Godot `StandardMaterial3D` `.tres`/`.res`.
A single texture also discovers matching files in the same folder. Common names
such as BaseColor, Albedo, Diffuse, Roughness, Metallic, Metalness, Normal, AO, and Height populate the
supported slots. A lone unclassified image is suggested as Albedo for review.

Normal maps add lighting relief without changing geometry. OpenGL names such as
`nor_gl` or `NormalGL` take precedence when a pack also includes DirectX normals.
DirectX-only maps (`nor_dx`, `normal_dx`) are converted by flipping green; normals
without a convention suffix are treated as OpenGL. **Normal strength** in the
creation dialog ranges from 0 (flat) to 1 (full strength).

AO (ambient occlusion) darkens ambient light in crevices. `ao`, `occlusion`, and
`ambient_occlusion` filenames are recognized. Both channels share the material's
paint coverage, UV placement, opacity, and undo history. Inspect them using the
panel's **Preview:** dropdown. Missing normals use a flat surface; missing AO uses
white (no occlusion). Existing materials and older projects retain those defaults.
Height/displacement maps (`disp`, `displacement`, `height`, `heightmap`) populate the
Height slot. **Height depth** in the creation dialog controls parallax from 0 (flat)
to 16, starting at 5. White represents raised areas; enable **Invert height** if white
represents recesses. Inspect the stored map with **Preview: Height**. Reimport an
older texture set to pick up its height file, then explicitly replace the material
on existing layers if desired.

Height uses Godot's deep parallax mapping, which shifts texture sampling to simulate
relief. It does not change mesh geometry, silhouettes, collision, or cast shadows.
Painting and cursor picking still use the underlying mesh UVs; at steep viewing
angles the apparent surface can differ from the brush's geometric hit point. Use
moderate depth or the 2D view for precise texture placement. Lighting and actual
geometry on a material website can still differ from this preview.

Depth and inversion are baked into the stored linear R8 height map, with white as
zero displacement and a common output scale of 16. This lets several materials
retain different relief amounts under shared coverage. Saved maps can therefore
look lighter than the source. Previews/exports use deep parallax at 16–32 layers;
imported Godot materials are normalized to this quality setting for painting.
Negative depth and custom tangent/binormal flips are not supported for painting.
The original scene material stays intact until an explicit Export & Assign.

See [Godot's height mapping properties](https://docs.godotengine.org/en/4.4/classes/class_basematerial3d.html#class-basematerial3d-property-heightmap-enabled)
for the engine's parallax behavior.

Packs containing several material sets or resolutions open a selection dialog.
Duplicate channel matches remain unassigned until you choose a file. Review the
suggested name, filenames, scalar channel selectors, values, placement, and sphere;
each map can be replaced or cleared. Missing maps use constant values. Notices
identify unsupported or unclassified files. Packed ORM/ARM and gloss-to-roughness
conversion are deferred; those maps are not assigned automatically.

Godot material import copies supported settings into a new draft and reports
properties that cannot be carried over. It does not modify the original resource.
Scripted, multipass, and shader materials are rejected. External materials with
project-relative dependencies must first be brought into the current Godot project;
missing dependencies are listed rather than silently replaced.

Nothing is written by Import. **Create** saves a new folder beneath the configured
material library, for example:

```text
painted_copper/
    painted_copper.tres
    textures/
        albedo.png
        roughness.png
        metallic.png
        normal.png
        ao.png
        heightmap.png
```

Only channels with textures produce PNGs; constants stay in the `.tres`. Save as
New Material uses the same layout. Existing folders or matching legacy material
files are protected. Failed saves remove their own partial output. Canceling the
creation dialog creates no files, and canceling set selection preserves the draft.

ZIPs are read in memory without extraction, with limits of 512 entries, 256 MiB
compressed, 512 MiB expanded, and 64 MiB per entry. Unsafe/duplicate paths,
encrypted entries, and ZIP64 are rejected. Imported image files are limited to
64 MiB and 64 megapixels, with a maximum dimension of 16,384 pixels.

## Project library

The default folder is `res://gddraw/materials`, configurable in **Edit > Preferences
> Files > Materials**. GDDraw also scans `res://addons/GDDraw/resources/materials`.
Subfolders are included, with a 512-resource scan limit. Overlapping roots are
deduplicated. Built-in solid materials remain available when folders are missing.
Use **⋮ > Refresh Materials** to rescan and **Small / Medium / Large Tiles** to choose
the grid size, remembered per project. Sphere thumbnails load on demand for visible
rows and a small scroll buffer. The panel releases offscreen thumbnails and bounds
pending requests; Godot manages its own resource preview cache separately.

Supported `.tres` and `.res` resources use opaque `StandardMaterial3D`, per-pixel
shading, and Mix blending. Albedo tint, roughness/metallic factors, scalar texture
channel selectors, normal strength, AO, height depth/inversion, and UV1 scale/offset/repeat are resolved into an independent
snapshot. Source files and textures are never modified. Refreshing the library
does not change existing layers; layered files embed their source data.

Full painting snapshots are decoded when chosen. Thumbnail requests are limited to
nearby entries, so opening the panel does not request every material preview.
Unsupported resources report a reason in the panel and leave the previous source selected.
Hover the library status text for scan-limit details.
Transparency, HDR textures/colors, custom specular strength, scripted/multipass
materials, shaders, triplanar mapping, vertex tint, and additional surface effects
such as emission, clearcoat, and detail are not supported in this step.
Normal strength outside 0–1 and AO using UV2 or a custom direct-light effect are
not supported for painting. Godot material import reports any omitted AO settings.
Texture previews currently use nearest-neighbor sampling, independent of the source
material's filter setting.

## Current boundaries

- Packed texture output is not implemented; exports use six separate textures.
- Replacing existing exported files in place is not supported. Choose a new name.
- Resize, crop, scale, and albedo-only merging/rasterizing are blocked when they
  would lose material data. Material masks cannot yet be moved or transformed as
  pixel selections.
- Individual-channel painting, geometry displacement, and emission remain future work.
- Source tiles share a bounded cache, and short strokes update their affected area.
  Large fills, source imports, full previews, and history restoration can still pause;
  this build does not promise a 50 ms update budget on large canvases.
