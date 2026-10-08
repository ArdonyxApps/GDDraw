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
Tiles show only the sphere; hover to read the material name and path.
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
   **Export & Assign** (or **Update & Assign**) rows, then save. Each row saves all
   six channels and assigns the material to the listed objects. Save the Godot scene afterwards.

This 3D pass supports opaque StandardMaterial3D and GDDraw displacement shader surfaces with albedo tint and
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
- Color targets sharing one albedo texture also reassign every linked object when
  using **Save As & Reassign**. Their saved paths and baselines advance together;
  restoring an older scene assignment marks the target as needing another save.
- Select Albedo, Roughness, Metallic, Normal, AO, or Height in the review to inspect
  each baked channel.
- The first export uses a new `.tres` destination, with five PNGs and a height EXR in a `textures/`
  subfolder. Subsequent saves remember that destination and show **Update & Assign**
  (or **Update Material** for 2D). The material keeps its path and Godot resource UID.
  Edit the destination to a new filename when you want a separate copy.
- Updates write changed textures in a revision folder before replacing the `.tres`. Earlier
  texture versions remain available for undo; they are not automatically deleted,
  so repeated updates increase disk usage. Imported source assets stay untouched.
- Matching completed previews supply the export pixels directly. Updates reuse
  unchanged textures when their pixels, files, and import settings still match the
  saved records. An albedo-only edit can therefore write and import just one map.
  Old exports without channel records need one save to establish this information.
- The saved project records the exported material's file hash. If that `.tres`
  was moved or edited outside GDDraw, choose a new destination. Older projects
  without this verification record need one fresh export before updates are available.
- The material uses the imported textures, white tint, unit channel factors, and
  the original scene UV placement. It becomes available outside GDDraw and in-game
  once you **save the Godot scene**.
- Scene assignment is one editor undo action per target, covering all its bindings.
  Artwork undo stays in GDDraw. Undoing artwork after export marks the output as
  needing another export; an exported target keeps its imported surface baseline.
  Undoing an update restores the previous material as a scene subresource using
  its earlier textures, including when you save and reopen that undone scene.
  Assignment undo does not roll back the exported file itself. Other scenes using
  the exported `.tres` will see the updated material when they load it.
- A missing scene, changed source material, or incomplete import prevents
  assignment. Failures before publishing keep the previous material and clean up
  the new textures for retry. If publishing succeeds but assignment fails, the saved
  files remain available. Successful rows remain saved if another row fails.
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
Creating a new material refuses to overwrite existing files or bundled originals.

### Editing library materials

The gear panel keeps placement and channel inspection close to painting. Below
the preview image and above the Preview dropdown, edit a library material's display name and choose **Rename** (or
press Enter). This keeps its file path and resource UID unchanged. Layer names
are edited in Layers; built-in and bundled materials require a saved copy.

Choose **Edit Material…** for the shared New/Import/Edit dialog. Channel rows
combine the file picker, clear button, and applicable tint, value, component,
strength, or inversion controls. Texture size, mapping, and displacement have
separate sections. The preview sits below the scrollable controls with zoom out,
zoom in, and reset. The gear panel offers the same zoom controls for its sphere
and channel images, at the lower right of the preview area. Zoom does not change
texture size or material settings.

The displacement icon beside the quick preview's zoom controls mirrors
**⋮ > Displacement previews**, affecting the sphere and library thumbnails only.
It is disabled for flat channel previews and materials without a height map.
Saved **Use displacement** settings and the 3D viewport toggle remain independent.

**Save Changes** updates a supported project `.tres` at its existing path and UID.
Changed textures are written under a new `revisions/` folder so original/shared
textures remain intact. These retained revisions use additional disk space.
**Save Copy…** creates an independent material. Built-ins, bundled resources,
binary `.res` materials, and materials using unsupported settings are edited as
copies. Changing **Use displacement** with a height map switches the saved
material between StandardMaterial3D and GDDraw's shader. The preview-only toggles
in the viewport and Materials menu remain independent of this saved setting.

Saved library edits do not replace existing painted-layer snapshots. Use
**Replace Selected Layer Material** when that is intended. Direct scene resource
references update; a change of material type updates assignments in the currently
edited scene through editor undo.

Right-click a tile for **Edit Material…**, **Save Copy…**, **Re-import…**,
**Show in FileSystem**, or **Delete…**. Right-clicking does not switch
the painting material. Re-import uses the recorded source paths when available;
otherwise choose the original pack or files. Review the draft before saving.
Deletion moves only the material resource to the system trash, keeps textures,
and requires confirmation because scene references may need replacement.

Closing the authoring dialog clears its fields, source images, messages, and
preview. **New Material** always starts fresh; **Edit Material** reloads the saved
resource. Import details are available through the info button beside Channels
(hover or click); errors preventing creation or saving remain visible below.
Direct 2D channel-layer editing is planned after 0.5.0.

## Importing a material

Use **+ > Import…** in the creation dialog. Select one or more PNG, JPEG, or WebP
textures, a ZIP texture pack, a Godot `StandardMaterial3D`, or an unmodified GDDraw displacement shader `.tres`/`.res`.
A single texture also discovers matching files in the same folder. Common names
such as BaseColor, Albedo, Diffuse, Roughness, Metallic, Metalness, Normal, AO, and Height populate the
supported slots. A lone unclassified image is suggested as Albedo for review.

Review dropdowns list likely channel matches first, followed by all other supported
image files from the import selection or ZIP. Files from another detected material
or resolution remain available for manual assignment, without changing automatic
defaults. Preview images are excluded from automatic channel matching.

Normal maps add lighting relief without changing geometry. OpenGL names such as
`nor_gl`, `NormalGL` or `normal_opengl` take precedence when a pack also includes DirectX normals.
DirectX-only maps (`nor_dx`, `normal_dx`, `normal_directx`) are converted by flipping green; normals
without a convention suffix are treated as OpenGL. **Normal strength** in the
creation dialog ranges from 0 (flat) to 1 (full strength).

AO (ambient occlusion) darkens ambient light in crevices. `ao`, `occlusion`, and
`ambient_occlusion` filenames are recognized. Both channels share the material's
paint coverage, UV placement, opacity, and undo history. Inspect them using the
panel's **Preview:** dropdown. Missing normals use a flat surface; missing AO uses
white (no occlusion). Existing materials and older projects retain those defaults.
Height/displacement maps (`disp`, `displacement`, `height`, `heightmap`) populate the
Height slot. **Height depth** in the creation dialog controls height-detail strength from 0 (flat)
to 16, starting at 5. White represents raised areas; enable **Invert height** if white
represents recesses. Inspect the stored map with **Preview: Height**. Reimport an
older texture set to pick up its height file, then explicitly replace the material
on existing layers if desired.

With **Use displacement** off, height uses Godot's deep parallax mapping, which shifts texture sampling to simulate
relief. It does not change mesh geometry, silhouettes, collision, or cast shadows.
Painting and cursor picking still use the underlying mesh UVs; at steep viewing
angles the apparent surface can differ from the brush's geometric hit point. Use
moderate depth or the 2D view for precise texture placement. Lighting and actual
geometry on a material website can still differ from this preview.

Depth and inversion are baked into the stored floating-point height map, with white as
zero displacement and a common output scale of 16. This lets several materials
retain different relief amounts under shared coverage. Saved maps can therefore
look lighter than the source. Standard materials use deep parallax at 16–32 layers;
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
Scripted, multipass, and arbitrary shader materials are rejected. External materials with
project-relative dependencies must first be brought into the current Godot project;
missing dependencies are listed rather than silently replaced.

Use the shared **Texture Size** slider in the creation dialog to choose common
sizes or return to **Original** (default). The **X** and **Y** fields on the right
show the output dimensions and accept custom values. They are linked by default;
use the chain button to edit them independently. Common slider points use the
original proportions of Albedo, or the largest assigned map if Albedo is absent.

A chosen size applies the same X/Y dimensions to every assigned map, including
smaller maps in mixed-resolution sets. **Original** instead preserves each map's
own imported dimensions. This applies to both the saved material and its painting
source; original files remain untouched.

Changing this choice always starts from the original imported images. Returning
to Original restores their full resolution. The sphere updates automatically after
size edits, using textures at the selected resolution before you create the material.
An "Updating preview…" label indicates background resizing; stale results are
discarded when you change the size again. The shared X/Y fields show the selected
resolution. Lower resolutions reduce
preparation time, PNG saving time, and texture memory, at the cost of fine detail.
Height is saved as lossless floating-point EXR; other maps remain PNGs at the
chosen resolution. Sixteen-bit height PNGs retain their precision during import,
resizing, painting, and export. Height sampling stays smooth when color uses pixel
filtering. Layered documents use format 9 for float height sources and still open
older formats, including their original 8-bit height data.

Nothing is written by Import. **Create** saves a new folder beneath the configured
material library, for example:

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

Only channels with textures produce image files; constants stay in the `.tres`. Save as
New Material uses the same layout. Folder and material filenames preserve the
entered spaces and capitalization; invalid filename characters are sanitized.
Existing folders or matching legacy material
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
pending requests. A single shared sphere renderer produces independent thumbnails
with consistent lighting and framing; it stops rendering between requests.

Supported `.tres` and `.res` resources use opaque `StandardMaterial3D` or GDDraw's generated displacement shader, per-pixel
shading, and Mix blending. Albedo tint, roughness/metallic factors, scalar texture
channel selectors, normal strength, AO, height depth/inversion, and UV1 scale/offset/repeat are resolved into an independent
snapshot. Source files and textures are never modified. Refreshing the library
does not change existing layers; layered files embed their source data.

Full painting snapshots are prepared in the background when chosen. Recently used
sources share a cache limited to 256 MiB of decoded channel pixels and 32 entries;
larger sources still work but are not retained in that cache. Rapid clicks replace
waiting selections, and only the latest choice becomes active. A loading message
appears in a reserved footer while preparing a new choice, keeping the grid fixed.
A busy cursor appears over the material grid and the 2D/3D painting views while
the source is loading; material strokes wait until it is ready. Color tools and
view navigation remain usable, and normal cursor feedback returns on completion.
Unsupported resources report a reason and require choosing a valid material before
painting, so a failed selection cannot silently paint with the previous source.
Material/texture reloads and Refresh Materials invalidate affected cached sources.
Existing painted layers retain their independent snapshots. Thumbnail requests
remain limited to nearby entries.
Hover the library status text for scan-limit details.
Transparency, HDR textures/colors, custom specular strength, scripted/multipass
materials, arbitrary/modified shaders, triplanar mapping, vertex tint, and additional surface effects
such as emission, clearcoat, and detail are not supported in this step.
Normal strength outside 0–1 and AO using UV2 or a custom direct-light effect are
not supported for painting. Godot material import reports any omitted AO settings.
Texture previews currently use nearest-neighbor sampling, independent of the source
material's filter setting.

## Geometry displacement preview

The Materials panel's three-dot menu contains **Displacement previews**, enabled
by default and remembered per project. It controls the library thumbnails and
selected-material sphere together. Select a material with a height map, open the
gear, and keep **Preview: Material Sphere** selected to adjust Amount and Midlevel.
The **New Material** dialog has a separate **Use displacement** creation setting
beneath the sphere, using your selected output texture resolution. With it enabled,
Create saves a **ShaderMaterial** with Amount and Midlevel; with it disabled,
Create saves **StandardMaterial3D**. A height texture is required. Importing a
GDDraw displacement material restores this setting and its values.

- **Amount** controls geometry depth relative to the sphere's diameter of 1.
- **Midlevel** sets the neutral height after height strength and inversion are
  applied. The default of 1 keeps white at the original surface and moves darker
  heights inward, matching GDDraw's saved height convention. Lower values move
  more of the surface outward; framing adjusts to keep it visible.
- Turning displacement off restores the original parallax preview. A height map
  is required. Amount and Midlevel in New Material are saved settings, measured in
  mesh-local units. The gear panel's controls remain temporary preview adjustments.

Displacement uses one reusable PBR shader and a dense preview sphere allocated on demand.
It retains albedo, roughness, metallic, normal, and AO, with lighting normals following
the displaced surface while retaining authored smooth normals on flat areas. It does
not run parallax on top of displacement. Grid thumbnails share one renderer and
dense sphere; switching the menu option invalidates cached previews and regenerates
only nearby tiles. Old in-flight results cannot replace the new display mode.
Nonseamless maps can expose seams
on the sphere, and detail is limited by mesh density and preview map resolution.

The **3D viewport** has an independent displacement toggle immediately left of the
grid button, also enabled by default and remembered per project. It displays live
painted height on active and context objects using their existing geometry. Depth
uses saved Amount and Midlevel for shader materials. Ordinary materials use preview
defaults of 20% of the mesh's longest dimension and white as the neutral height.
Height strength still applies. The toggle preserves viewport lighting, UV placement,
and material slot visibility. It never subdivides or changes the original scene mesh.

**Direct 3D brush picking still follows the original surface.** Use the 2D canvas
with the live displaced viewport for precise placement, or disable viewport
displacement while drawing directly on the model. The display remains stable during
strokes rather than automatically flattening. Accurate displaced-surface picking is
still pending.

**Shader materials remain shaders through painting, Save, Update, and Export.**
The generated shader code is embedded in the `.tres`, alongside a surface description;
PNG maps and the EXR height map stay in the material's texture folder. The asset renders without GDDraw
installed. Only our generated, unmodified shader is recognized for continued editing.
Editing its supported uniforms is understood on reimport; changing shader code is
outside the supported workflow.

Layered documents retain shader settings with their material sources. An imported
shader surface supplies output Amount and Midlevel. For a new document, the first
visible displacement material layer in stack order supplies them on the first
export. That export retains the settings for subsequent saves, including when
layers are hidden. These are whole-output settings; different layers do not run
separate vertex shaders. Their height detail continues to blend through coverage.

Library and viewport display preferences never change the saved material type.
Scene assignment remains undoable. The mesh still needs enough vertices to show
the requested detail; material export does not subdivide it or change collision.

### Preserving displacement edges

Enable **Use displacement → Preserve edges** in New/Edit Material to keep sharp
joins, open borders and UV seams connected. **Edge width** controls the transition
as a percentage of the mesh's longest dimension (default 3%). Boundary vertices
remain at their original positions; displacement increases toward the interior.
This flattens a border rather than wrapping rocks around corners or clamping the
entire surface to its original bounds.

For an existing scene object:

1. Select the static mesh in Godot's scene tree.
2. Open the Materials **⋮ → Prepare selected mesh edges…** action.
3. Choose **Keep current geometry**, or a subdivision density for coarse meshes.
   Check the resulting triangle count, then **Prepare**.
4. Enable **Preserve edges** in its material's edit dialog and save the material.
5. Save the Godot scene to retain the prepared mesh.

Preparation replaces only the selected node's mesh with a copy, retaining its
surface shape, UVs, colors and material assignments. Subdivision interpolates
attributes for new vertices. Editor undo restores the
original resource. CSG roots offer an explicit bake: a static mesh copy is added
and the editable original is hidden. The original keeps its collisions; later CSG
changes do not update the copy. Stop painting the original and reopen the copy to
paint it. Nested boolean operands must be prepared through their complete root.

Painted-material saves automatically prepare supported MeshInstance3D targets when
Preserve edges is enabled, including separate meshes sharing one material. The mesh
replacement and material assignment share one undo action. CSG targets require the
explicit bake first. Library materials and standalone 2D exports cannot prepare
an unknown destination mesh: with protection enabled, unprepared meshes remain
undisplaced until prepared. Turning protection off restores ordinary displacement.

The generated shader and mesh data are portable; saved scenes do not need GDDraw
installed. Edge distances occupy CUSTOM0. Existing CUSTOM0, skinning, blend shapes,
generated LODs, and meshes above 500,000 vertices are rejected without changing the
source. Automatic preparation during painting/export keeps existing subdivisions;
additional geometry is an explicit choice in the preparation dialog. Subdivision
uses a shared grid in mesh-local space, including cylinder caps, without smoothing
or shrinking the original surface. A low-poly cylinder retains its original
faceted silhouette; start with sufficient radial segments for a round outline.

Low/Medium/High/Very high correspond to 16/32/64/128 divisions along the mesh's
longest dimension. Triangle counts are calculated in the background, with a limit
of 250,000 triangles across the selection and 500,000 vertices per mesh. Choose a
lower density or prepare fewer objects if the limit is exceeded. Existing prepared
meshes can be subdivided again; their edge distances are recalculated. Repeating
the same grid density does not add another subdivision level. Reducing density
does not simplify an already dense mesh; undo to restore earlier geometry.

Subdivision supports standard normals, tangents, UV1/UV2 and vertex colors. It
refuses unrelated custom vertex channels rather than discarding them; **Keep
current geometry** retains the original preparation behavior. Collision is not
rebuilt, and painting still uses the undisplaced surface. Stop an active painting
session before preparing its mesh, then reopen it. Preview preparation is cached,
and changing Edge width needs no rebake.

### Centered displacement

Enable **Edit Material → Use displacement → Center displacement**, then **Save
Changes**, to place displacement around the height map's estimated average rather
than below the manual Midlevel. This reduces recessed box faces and pinched cylinder
bodies when combined with Preserve edges. It can also be used without edge protection.
Existing prepared meshes can be reused; no new mesh preparation is needed.

Centering changes the neutral height, not Amount or the height differences between
stones and gaps. Height strength and inversion are included in the calculation.
Manual Midlevel is disabled while centering is enabled and retained for when it is
turned off. Existing materials remain in manual mode until explicitly changed.

Edge protection still tapers displacement near protected boundaries. Centering is
not exact volume preservation and does not make stones wrap around corners. The
reference is a bounded estimate over the whole height map; a cropped UV region may
have a different average. Subdivision requirements, including cylinder caps, remain
unchanged.

The reference is saved in the embedded shader, so the material works without
GDDraw at runtime. Preview, library editing and painted export compute it from the
current map. Live painting uses existing CPU buffers, with a bounded texture cache
for unchanged maps. Generated shader v5 adds this option; v1–v4 remain readable.

### Smooth displacement and older materials

For contour bands in a material created by an earlier build, reimport the original
texture pack and create a new material. Regenerating an existing 8-bit height file
cannot recover the missing height levels. New imports preserve 16-bit height PNGs
as float data and export them as EXR. EXR output is supported through Godot material
resources; raw EXR texture-pack import remains separate work.

Displacement shading derives smooth normals from the height field when no authored
normal map is available. A matching normal map supplies the lighting directly,
without adding the same slopes twice. Geometry still needs subdivisions in both
directions for a rounded silhouette. Start with a small Amount (new materials
default to 0.08 mesh-local units); changing the mesh's size changes the relative
strength of that depth.

Earlier GDDraw displacement shaders remain readable. To regenerate a library
material, use **+ → Import**, select its `.tres`, keep **Use displacement** enabled,
and create a new material folder. Amount, Midlevel and supported textures are
retained. Apply the new resource to the mesh. Existing painted projects can use
their normal **Update material** workflow to regenerate the embedded shader at
the existing export destination. Existing `.tres` files are not rewritten on load.

Import feedback names skipped image formats, including EXR normal and roughness
maps, without interrupting automatic assignment. Selection review is reserved for
ambiguous files or multiple texture sets. PNG, JPEG and WebP remain the supported inputs. For example, the
Ganges River Pebbles Blender pack contains EXR normal/roughness textures; choose
supported versions of those maps to import their detail.

## Current boundaries

- Packed texture output is not implemented; exports use six separate textures.
- Updates require the export record saved in the layered project; arbitrary
  existing materials cannot be overwritten through this workflow.
- Canvas resize, crop, scale, and albedo-only merging/rasterizing are blocked when they
  would lose material data. Material masks cannot yet be moved or transformed as
  pixel selections.
- Individual-channel painting, accurate picking on displaced geometry, and emission remain future work.
- Source tiles share a bounded cache, and short strokes update their affected area.
  Large fills, source imports, full previews, and history restoration can still pause;
  this build does not promise a 50 ms update budget on large canvases.
