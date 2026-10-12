# Dense-mesh texture-paint performance

Measured in Godot 4.7 on July 28, 2026. Diagnostics are disabled in normal
editor use (`DEBUG_MESH_PAINT_PERFORMANCE` is `false`).

## Root causes

- Every 3D pointer event called `surface_get_arrays()` and tested every
  triangle. A successful ray hit immediately triggered another full scan for
  overlapping UVs.
- Linked 2D hover called `surface_get_arrays()` and tested every triangle in UV
  space for every mouse event.
- Fixed model-space area (`1e-7`) and determinant (`1e-6`) thresholds rejected
  valid small triangles. On a dense import at a small scale this could reject
  every ray candidate, which explains the permanently missing 3D cursor.
- The active-target poll rebuilt geometry fingerprints with
  `surface_get_arrays()` every 0.5 seconds even when nothing changed.
- The UV overlay submitted two line calls per edge and two circle calls per
  vertex on every redraw. Linked hover causes frequent redraws, multiplying
  that cost.
- `surface_get_arrays()` returns a new outer `Array`/Variant collection on
  every call. Packed array storage is copy-on-write, but repeated calls still
  create return containers and cross the engine/script boundary. Twenty calls
  took roughly 11–19 ms in the synthetic benchmark, depending on mesh size and
  run.

## Implementation

`GDDrawMeshPaintCache` is created when the 3D preview session starts. It reads
each active material surface once and stores validated, flattened triangle
records with source indices, source surface/triangle ids, positions, UVs,
normals, and 3D/UV bounds.

Two independent midpoint-partition BVHs are built:

- a local-space 3D BVH for two-sided ray picking;
- a UV-space BVH for linked hover, point-in-triangle candidates, brush-edge
  proximity, and shared-UV candidates.

UV-edge adjacency and island membership are also precomputed. Shared-UV
analysis now runs when a stroke begins rather than during ordinary hover.
Mouse motion is coalesced to one pick per rendered frame; existing canvas
stroke interpolation connects the processed samples.

Ray and degeneracy predicates use triangle-relative tolerances. Rays remain in
mesh-local space, so node transforms do not require rebuilding the index.
Normals use inverse-transpose transformation for non-uniform/negative scales.

The 2D UV overlay deduplicates numeric edge/vertex keys, filters by the active
material surfaces, culls to the visible UV rectangle, batches all edges with
`draw_multiline()`, and caches the transformed/clipped points. Vertex crosses
and shadows are progressively disabled at 5k and 25k edges.

## Cache lifecycle

The cache is built after a texture-paint target and material slot are selected.
It is discarded synchronously when the 3D preview/session is cleared.

It is invalidated and rebuilt when:

- the source `Mesh` resource emits `changed`;
- a `MeshInstance3D.mesh` reference changes;
- the selected material slot changes (new session/index);
- the target geometry/UV signature changes;
- generated CSG geometry changes (CSG retains a periodic snapshot check).

Transform-only changes update preview transforms and keep the local-space
cache. Unchanged `MeshInstance3D` targets no longer read mesh arrays every
0.5 seconds.

## Benchmarks

The naive baseline deliberately performs a full scan and one
`surface_get_arrays()` call per query. Its ray primitive uses the native
`Geometry3D` helper, so it is a conservative (faster than the former
GDScript-loop) baseline.

| Mesh | Triangles | Cache build | Naive ray | Cached ray | Avg ray candidates | Naive UV | Cached UV | Avg UV candidates |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Simple grid | 2 | 0.45 ms | 0.35 ms | 5.7 µs | 2.0 | 0.34 ms | 1.6 µs | 2.0 |
| Synthetic dense | 16,928 | 0.315 s | 1.48 ms | 25.0 µs | 4.6 | 6.69 ms | 9.9 µs | 4.6 |
| Synthetic large | 100,352 | 2.36 s | 7.22 ms | 31.7 µs | 4.4 | 38.1 ms | 13.5 µs | 4.4 |
| Imported marble-bust FBX | 17,456 | 0.362 s | — | 133.9 µs | 41.1 | — | — | — |

The imported FBX ray sample cast a 10×10 grid over the mesh bounds; 77 rays
hit. Candidate count remains far below the 17,456-triangle total.

Shared-UV lookup examined 4–8 candidates and took about 29–43 µs on the dense
synthetic meshes. It is no longer part of hover.

Overlay measurements:

| Mesh | Extraction | First clipped-point rebuild | Cached redraw check | Old draw calls/redraw | New batched calls |
|---|---:|---:|---:|---:|---:|
| 16,928 triangles | 52.4 ms | 12.3 ms | 0.27 µs | 68,450 | 3 |
| 100,352 triangles | 314.8 ms | 75.9 ms | 0.27 µs | 403,202 | 2 |

Extraction and clipped-point rebuild happen only when their cache keys change,
not on linked-hover redraws.

## Verification and limitations

`res://tests/test_gddraw_mesh_paint_cache.gd` covers:

- indexed and non-indexed triangle surfaces;
- ray hits at geometry scales from `1e-6` through `1e6`;
- front- and back-facing hits;
- material-surface filtering and cache identity/invalidation keys;
- UVs outside 0–1, overlapping/mirrored-facing shells, and UV islands;
- negative and non-uniform transforms;
- valid tiny triangles and degenerate geometry;
- numeric UV-overlay deduplication;
- sublinear ray queries at 16,928 and 100,352 triangles.

The focused suite currently passes 7 tests and 164 assertions. A clean editor
plugin reload reports no GDScript errors.

Cache construction remains synchronous. It is short for the reported 17k
case, but multi-million-triangle assets may still warrant a future incremental
or worker-thread BVH builder with an editor progress UI. UV hover uses camera
distance as the existing visibility proxy for stacked shells; exact
occlusion-aware 2D-to-3D selection would require an additional accelerated
visibility ray.

## Material import and Create (0.5.0)

The first material-import performance pass moves CPU image decoding, channel
preparation, and PNG encoding/writing off the main thread. A progress dialog
reports the current map and supports cancellation between maps. One validated
ZIP reader serves all selected maps in a decoding operation. PNGs are written
directly from the canonical CPU source, avoiding a GPU upload/readback round trip.

Raw texture imports initially upload previews bounded to 512 pixels per side,
retaining the original images for Create. The live authoring sphere now resizes
from those originals in a debounced worker and uploads the chosen resolution;
Original can therefore retain full-resolution GPU maps while the dialog is open.
Changing scalar/UV settings reuses those maps. Closing the dialog releases them.
GPU/resource operations still run on the main thread. New material folders remain hidden from the importer behind a temporary
`.gdignore` until complete; cancellation removes only their owned partial files.
The library scanner also skips these unfinished folders.

Measured locally in Godot 4.7 Compatibility, AMD Radeon RX 9070 XT, using the
46,367,361-byte Broken Wall 4K JPG ZIP (five assigned maps; GL normal preferred
over its DX alternate):

| Measurement | Result |
|---|---:|
| Previous synchronous discovery | 45 ms |
| Previous synchronous map loading | 619 ms |
| Previous synchronous source preparation | 2,272 ms |
| Previous synchronous save | 14,382 ms |
| New full UI import through preview | 992 ms; 17 main-loop frames |
| New full UI Create through save/selection | 16,431 ms; 540 main-loop frames |
| Longest measured frame interval during new Create/save | 110 ms |

This improves responsiveness, with little change in total encoding time. The
previous numbers time individual synchronous helpers; the new numbers include
UI updates and resource publication. They are single local runs, not a throughput
benchmark. The new import run still had a 497 ms longest frame interval during
preview setup; removing every rendering pause is outside this pass. Godot's
filesystem reimport after publication is also outside these timing measurements.
The library-selection follow-up below addresses repeated selection stalls.

The saved 4096×4096 channel pixels and complete source fingerprint matched the
baseline exactly. Native Godot import and fresh-process reload also preserved all
six supported channels in the synthetic fixture. Cancelling the real pack during
its first PNG save completed in 3.8 seconds, removed its partial folder, and
published no material; PNG encoding cannot be interrupted mid-map.

`tests/test_material_jobs.gd` covers full-resolution retention, bounded previews,
manual texture loading/clearing, protected existing files, cancellation before
writing and between maps, cancellation after worker completion, owner teardown,
duplicate requests, failed operations, and Save Copy. Job/import/UI suites pass
on Godot 4.4 and 4.7. Material model, height/detail, persistence, export, painting
performance, and 3D regressions also pass on 4.7.

Local test assets and logs live under Git-ignored `local_test/material_performance/`.
The ZIP and generated profiling outputs are not shipped with the addon.

### Output resolution

With the initial output-resolution control, the same 4K pack measured as follows
in the native creation dialog on the same machine:

| Maximum edge | Prepare | Save and publish | Total Create | Owned PNG size |
|---|---:|---:|---:|---:|
| 4096 | 2.19 s | 14.13 s | 16.33 s | 87.43 MiB |
| 2048 | 0.91 s | 3.80 s | 4.72 s | 24.32 MiB |
| 1024 | 0.34 s | 0.98 s | 1.32 s | 6.98 MiB |

These are individual local runs; timings include frame scheduling and resource
publication, but exclude initial ZIP decoding and Godot's subsequent filesystem
import. Smaller maps are filtered from original CPU images before channel
preparation and PNG encoding. The current UI uses a shared Texture Size slider and
editable X/Y fields; selecting dimensions applies them to every map, including
smaller maps. Original preserves each map's imported dimensions.
Normal RG values are reconstructed and normalized after filtering.

All saved maps had the selected dimensions and decoded back to the exact pixels
of the corresponding painting source. The 4096 source fingerprint remained
identical to the original baseline. Switching the limit back to Original restores
the unchanged original images. Job tests cover that round trip, all six channels,
mixed dimensions, very thin maps, factors/selectors, normal normalization, and
saved PNG dimensions. Logs are in `local_test/material_performance/sizes.log`.

### Library selection profiling

Rapid switching was profiled separately in Godot 4.7 Compatibility on the same
GPU, using copies of the project's saved Broken Wall materials. The fixture uses
the real material panel inside PanelHost, waits for its three thumbnails to finish,
then cycles through 4096, 64, and 512 pixel materials six times (18 selections).
It activates the material panel on each selection, matching the dock callback.
Settings remain closed; this measures normal library browsing.

| Material resolution | Mean synchronous selection | Range, six selections |
|---|---:|---:|
| 4096 | 3075 ms | 3046–3083 ms |
| 512 | 58 ms | 56–60 ms |
| 64 | 12 ms | 11–14 ms |

Before the selection optimization, `MaterialPanel._choose()` called `Library.resolve_entry()` synchronously on every
click, including revisits. File entries retain paths, not resolved sources.
One separate 4096 breakdown measured 1234 ms loading the resource, 157 ms reading
texture images, and 1880 ms preparing the immutable painting source. Normal-map
conversion alone accounted for 1402 ms of that preparation. The remaining work
includes channel conversion, image ownership, validation, and fingerprints.
Loading uses `CACHE_MODE_IGNORE` for the material; external textures may still
use Godot's dependency cache. These measurements do not imply every dependency
is always reloaded from disk.

Thumbnail objects remained unchanged on all 18 clicks and no thumbnail jobs were
pending. Object counts stabilized at 3440, video memory remained about 18.87 MiB,
and tracked CPU allocations returned to roughly 55 MiB after selecting the 512
material. The roughly 22 KiB increase across the run includes the profiler's
retained records. This run shows repeated blocking work, without evidence of a
growing preview queue or substantial resource leak. It does not establish leak
behavior for long editor sessions or open material settings.

The local reproducer is
`local_test/material_ui_editor_fixture/profile_material_switching.gd`, with raw
results in `material-switching-profile.json` alongside it.

### Background selection and source reuse

The panel now uses one threaded resource request and one cancellable CPU preparation
job, with at most one replacement selection waiting. A 100 ms delay coalesces rapid
uncached clicks. Texture readbacks remain on the main thread, one map per frame.
Normal conversion checks cancellation between batches of 65,536 pixels. Results
from superseded requests cannot publish or enter the cache. Uncancellable resource
loads are drained before starting the latest request.

Resolved sources use an LRU cache capped at 1 GiB of decoded channel pixels and
32 entries. The bound excludes sources retained by existing layers, the selected
material, and transient conversion allocations. Oversized sources remain usable
without caching. File size/mtime stamps include material dependencies and their
import metadata; editor reload/reimport signals invalidate affected entries.
Explicit Refresh clears the cache and re-resolves the current library choice.
Independent dependency loading does not replace resources used by scene objects.

The same three saved materials, with settings closed and thumbnails already ready,
measured as follows in the native 4.7 fixture:

| Measurement | Result |
|---|---:|
| Uncached click handler, all three sizes | 0.20–0.21 ms |
| First 4K source ready (includes delay, loading, and preparation) | 3.35 s |
| Main-loop frames during that first 4K selection | 107 |
| Longest frame interval during that selection | 48.1 ms |
| Cached selections, 15 clicks | 2.4–3.1 ms |
| Cached channel pixels for the three materials | 178.79 MiB |

First 64/512 selections became ready in 403/438 ms in this fixture, including the
coalescing delay and frame-paced readbacks. This trades some initial small-material
latency for responsive large-material selection. Cached revisits need no new worker
or texture readback. These are local measurements, not a universal frame-time bound.
During a separate rapid-switch sequence only the last material was published;
existing thumbnail textures stayed unchanged. The reproducer is
`local_test/material_ui_editor_fixture/profile_material_switching_async.gd`, with
results in `material-switching-async-profile.json` alongside it.

While loading or after a failed selection, no previous source is available for a
new material stroke. Switching back to Color remains effective even if a material
finishes later. Selecting an existing material layer cancels pending library work
and restores that layer's source. `tests/test_material_selection.gd` covers these
cases, exact source equivalence, rapid changes, bounded eviction, file/dependency
invalidation, reparenting, failures, and destruction with an active worker.

## Painted material saves (0.5.0)

Saving can now snapshot the existing committed 3D preview instead of baking the
same six channels again. The cache must match the target identity/revision,
hierarchy, size and channel formats, and must not contain a live stroke. Each
snapshot owns its pixels; later painting cannot alter pending export images.

Updates compare canonical pixel fingerprints with saved channel receipts. When a
map's pixels, PNG contents and import parameters match, its previous file is reused.
Only changed channels get new PNGs and import work. Reused files are checked again
before publishing, and cleanup removes only newly written files. A batch needing
no new textures skips the pre-import scan. The final scan still discovers the
published material resource. Original assets and prior versions remain intact.

Local Godot 4.7 headless measurements using the actual broken-wall maps at
4096 x 4096, full material coverage, one run of each case:

| Export case | Channels baked | PNGs written | Prepare and write time |
|---|---:|---:|---:|
| Full bake and write | 6 | 6 | 22.04 s |
| Matching preview, first export | 0 | 6 | 15.59 s |
| Matching preview, unchanged update | 0 | 0 | 0.60 s |
| Matching preview, 32 x 32 Color stroke | 0 | 1 | 5.24 s |

The full bake spent 6.10 s preparing channels and 15.31 s writing PNGs/import
configuration and recording file hashes. The Color-only update reused five maps
and spent 4.20 s writing albedo. These timings include pixel comparisons and export
content hashing, but exclude initial material loading, prior preview construction,
Godot import, scene assignment and layered-document saving. They measure the CPU
and file-writing portion, not end-to-end editor latency. The fixture records are
`local_test/material_ui_editor_fixture/material-save-profile.json`; its reproducer
is `profile_material_save.gd` in the same directory.

The dock retains `_last_material_save_timings` and prints it with verbose logging.
Per-material records include validation, preparation, pixel/file comparison,
writing, import wait, resource loading and publish/assignment, plus cache/reuse
counts. Batch records include total elapsed and layered-save time. Import wait is
measured from the batch entering its import stage until that row can be assigned;
later rows can include time spent completing earlier assignments.

`tests/test_material_save_performance.gd` covers exact cache/compositor parity,
stale/live/invalid preview rejection, snapshot ownership, unchanged-channel reuse,
archive persistence, external PNG/import-setting edits, publish-time conflicts,
cleanup ownership and skipping unnecessary scans. Batch tests exercise two material
targets with cached previews; real Godot import/reload tests validate channel
receipts after the importer fills in its default parameters. Tests pass on 4.4/4.7.

Baking and PNG writing still run synchronously in this export path. Large first
exports and edits affecting all six channels can still block the editor. Moving
that remaining work to a background job is a separate responsiveness improvement;
this pass reduces duplicate work and the number of files written/imported.

## Material painting after displacement and import changes

The October 2026 kaiju investigation found an active 4096 × 4096 painting target,
a 96-pixel brush, and an 11,140-triangle visible mesh. On a private copy of that
mesh, BVH construction took approximately 243–252 ms once, while 100 ray queries
averaged 0.017 ms (p95 approximately 0.065 ms). Geometry picking was not the main
continuous-stroke bottleneck.

Changes in this pass:

- Cache one brush footprint up to 256 pixels, retaining full-precision coverage.
  Avoid per-stamp coverage recomputation and the wrap-deduplication dictionary
  when each sample maps to a distinct texel. Oversized footprints still combine
  repeated destinations by maximum coverage; larger brushes retain the old path.
- Skip reads of pixels already fully covered by a non-overlapping stroke.
- Compare small channel patches before uploading a complete texture; unchanged
  normal, AO, height and other patches no longer cause redundant uploads.
- Retain completed channel images, preview meshes, picking structures and
  displacement controllers when committing a successful material stroke.
  Cancellation and undo still restore the prior state.
- Cache failed edge-preparation attempts until the mesh changes, and avoid
  rebinding unchanged surface overrides.

Controlled native Godot 4.7 Compatibility measurements on the local RX 9070 XT:
96-pixel pixel-mode brush, repeat enabled, 24 eight-pixel drag updates, six mapped
channels and a synthetic triangle target. These measure the painting pipeline,
not a recorded user gesture or the kaiju scene's overall frame rate.

| Work | Before | After |
|---|---:|---:|
| 4K drag callback, average | 21.45 ms | 9.75 ms |
| 4K drag callback, p95 | 23.66 ms | 10.24 ms |
| 4K stroke completion | 1,248 ms | 118 ms |
| 512-pixel drag callback, average | 20.95 ms | 9.68 ms |
| 512-pixel stroke completion | 32.95 ms | 11.52 ms |

Remaining costs: initial 4K stroke setup was approximately 0.86–0.94 seconds and
channel synchronization averaged approximately 15 ms in this fixture. Changed
channels still upload full-size textures, and the canvas has its own display
upload. This pass does not reduce painting resolution, drop channels, change
height precision, or claim a guaranteed frame rate. Partial GPU updates/compositing
and reducing first-stroke allocations remain candidates for subsequent work.

Run `tests/test_material_performance.gd -- --paint-benchmark` with a native Godot
renderer for the repeatable 512/4K diagnostic. Normal runs check pixel parity
against the original wrapped-brush algorithm, unchanged-upload suppression,
changed-channel updates, retained preview geometry, cancellation and undo/redo.
The material 3D, tiling, cross-object and displacement-edge suites cover the
surrounding workflows. Tests run in an isolated project; user artwork and scene
geometry are not modified by profiling.

## Mixed material and color painting

The follow-up reproduced the reported regression with two material strokes and
then a color layer on a 4096-square target. Every raster revision invalidated the
entire material preview, recompositing six full-size channels. Entering a material
stroke also regenerated the displayed composite despite unchanged coverage.

The preview now tracks a separate material-hierarchy key for non-albedo channels.
Color strokes and erasing share the canvas's dirty-tile albedo image and texture;
normal, roughness, metallic, AO and height remain cached. Material visibility,
opacity, parent groups, source/coverage changes and channel defaults still
invalidate those channels. Out-of-bounds workspaces retain the document-space
albedo fallback.

Starting a coverage stroke retains the existing displayed image. Adding an empty
material layer promotes the unchanged channel baseline, so the first dab only
recomposites its dirty region. One committed coverage workspace is retained, up
to 64 MiB (4K RGBA), with payload fingerprint validation. It is removed from the
cache before painting and independently copied back after committing, preserving
cancel/undo ownership. Unchanged material dabs no longer restore the whole model
or rebuild geometry. Color-layer creation also retains the displayed composite.

Save-status checks short-circuit when already known dirty or never exported;
visibility checks stop at the first visible pixel instead of computing bounds.

Controlled headless CPU measurements (same triangle, 4K target, 96-pixel brush,
two materials followed by color; these are not scene FPS):

| Work | Before | After |
|---|---:|---:|
| Start second material layer | 766 ms | 117 ms |
| First channel refresh for that layer | 4,081 ms | dirty-region refresh |
| Start repeated material stroke | 706 ms | 5.5 ms |
| Complete unchanged material stroke | 5,161 ms | 3.5 ms |
| Start color layer after materials | 5,398 ms | 23 ms |
| Color drag plus channel sync | about 3,700 ms | 13–20 ms |

A native Godot 4.7 Compatibility run with normal, AO and height maps verified
color/eraser press times of approximately 19/16 ms and average drag-plus-sync
times of 16/22 ms. The first color release still took approximately 285 ms
(including layer/history/status work); eraser release took 33 ms. These timings
exclude an overall scene-frame-rate guarantee and do not reduce texture quality.

Remaining costs include initial conversion of a previously color-only surface
(approximately 0.83 seconds for setup in this fixture, plus its first full-channel
initialization), full GPU uploads for channels that actually change, and exact
saved-document fingerprint/history work. The mixed-document fixes prevent that
initialization work from being repeated for ordinary color strokes or empty new
material layers; they do not yet move first-time conversion to a background job.

`tests/test_mixed_paint_performance.gd` checks channel parity through painting,
erasing, no-op strokes, cancel, undo/redo, material visibility, group opacity and
source replacement, plus texture sharing, bounded-region refreshes and workspace
reuse/invalidation. Add `-- --mixed-benchmark` with a native renderer for its 4K
diagnostic. Regression suites pass in isolated Godot 4.4 and 4.7 projects.

## Preparing selected materials and large fills

Material targets of at least one megapixel now prepare on selection/idle, before
mouse-down. The existing material-library loader still handles source loading;
the new preparation worker handles the active document's coverage workspace,
new-layer allocation, first surface conversion and missing channel composites.
Only a private snapshot is edited. The live target is updated inside the stroke
transaction, so selection creates no artwork or undo entry. Reusing an existing
layer does not replace its live nodes or increment its content revision.

One job runs at a time. Selection, target revision, layer, placement, tool or mode
changes invalidate its key; generation checks also reject a cancelled A request
after an A -> B -> A switch. Background samplers bypass the shared UI tile cache.
Texture readbacks and prepared texture uploads stay on the main thread, one map
per frame. The materials footer and busy drawing cursor cover target preparation
as well as source loading. Reload the plugin/editor to initialize the new helpers
when updating a running development session.

Live material strokes now share the canvas's albedo composite and GPU texture
with the 3D view, as raster strokes already did. Non-albedo channels retain their
existing dirty-region composition and unchanged-patch upload checks.

Large material fills use a cancellable worker instead of blocking the input
callback. It compares packed RGBA pixels against immutable reference albedo and
writes R8 coverage by spans, with a native uniform-surface fast path. Fractional
strength uses a lookup table matching the existing brush's float32 arithmetic,
no-change checks and RGBA8 storage. Selection masks, tolerance, mirrored seeds,
global matching and repeat-edge connectivity retain the old fill behavior.
Region discovery, coverage hashing, layer rendering and channel composition run
off-thread. Valid channel baselines restrict compositing to the affected bounds;
2D-only fills generate albedo alone. Commit reuses those channel images. Cancel
restores the pre-fill transaction; obsolete results cannot overwrite a changed
document. Small fills retain the synchronous path.

Controlled native Godot 4.7 Compatibility measurements, 4096-square synthetic
triangle, cached built-in materials, 96-pixel brush, RX 9070 XT:

| Interaction | Measured time |
|---|---:|
| First surface preparation, in background | 3,226 ms |
| Prepared first stroke, mouse-down through channel sync | 32 ms |
| Selecting another material on the initialized surface, through ready | 276 ms |
| That material's first stroke through channel sync | 24 ms |
| Large solid-surface fill input callback | 105 ms |
| Complete 4K solid fill, including channel composition | 3,868 ms |

The legacy headless coverage-writing loop alone took 40,701 ms for the same
solid 4K mask. That comparison excludes the legacy preview/commit cost and uses
a different renderer, so it is not an overall FPS comparison. The new native fill
allowed 114 editor frames while processing. Complex color boundaries and mapped
materials will have different costs; cold resource decoding is additional to the
cached-source preparation measurements above.

This is still a CPU compositor. First-time preparation can take seconds, changed
maps still require full texture uploads, and undo/cancel of large documents can
still incur restoration work. There is no reduced-resolution painting, delayed
export-only preview, or GPU baking architecture in this change.

Tests: `test_material_paint_prepare.gd` covers non-mutating preparation,
latest-generation selection, stale-layer rejection, first-dab regional refresh,
undo/redo and leaving Material mode. `test_material_fill.gd` compares coverage
against the original fill across strengths/tolerances/mirroring/wrapping and
selection masks, checks regional channel output against full live composition,
and exercises asynchronous 2D/3D fill, undo/redo and cancellation. Use
`-- --prepare-benchmark` and `-- --fill-benchmark` for their native 4K diagnostics.

## Reducing selection-to-ready time

Surface preparation and source loading now start independently. The surface job
converts the object's original material and prepares missing preview channels
while the library loader resolves the selected material. A second, smaller job
allocates the selected brush's coverage workspace. Changing the chosen material
keeps the unchanged surface baseline; changes to artwork, the selected layer or
original surface settings invalidate it. Independent generation checks protect
both stages against late completion, including A -> B -> A selection changes.
The baseline is private, limited to the current target, and released on stroke
adoption or leaving Material mode. Selection still creates no artwork or history.

Identical original materials shared by multiple scene members are captured and
resolved once, after validating every member's UVs and settings. Uniform scalar
and normal channels use a one-pixel composition followed by native image fill.
This retains the normal compositor's opacity/rounding behavior; mapped or varying
coverage falls back to the existing tile compositor. All output remains at the
document's full resolution, including floating-point height.

The library now retains a 1 GiB strong LRU cache and at most 32 weak source
references. If a layer or undo history still owns an evicted immutable source,
selecting that material can reuse it without decoding/converting again. Weak
metadata retains no pixel buffers. File/dependency changes and explicit refresh
invalidate both forms of reuse. Normal conversion packs RGBA into native integer
arrays so each pixel takes one lookup and assignment, with unchanged output.

Controlled Godot 4.7 headless comparisons on the same machine:

| Preparation operation | Before | After |
|---|---:|---:|
| 4K original albedo surface + built-in material, selection through ready | 2,909 ms | 965 ms |
| Normal conversion, actual 4K Broken Wall maps | 1,156 ms | 503 ms |
| Complete CPU source conversion, same Broken Wall maps | 2,671 ms | 2,066 ms |

The final native Compatibility diagnostic on the RX 9070 XT measured 1,410 ms
for cold 4K surface preparation, 155 ms to ready another built-in material on an
initialized surface, and 25 ms for its first stroke through channel sync. The
current fixture also includes a second instance sharing the original material.
An initialized surface skips the debounce, surface worker and empty upload stage
entirely when its existing preview channels are current.

These are separate measurements, not additive end-to-end timings. Source CPU
conversion excludes disk/resource loading and GPU readback. The surface fixture
uses uniform non-albedo channels; an already mapped original surface will cost
more. First use of a new 4K material can still take seconds, especially height
validation and content hashing. Source loading and target preparation now overlap
instead of necessarily contributing consecutive waits.

For further profiling, the library loader's `last_timings` records resource wait,
per-map readback, CPU conversion and channel conversion timings. The warmup's
`last_timings` records surface conversion, channel composites, coverage setup,
readback/upload work and total preparation time. These are local diagnostics;
they do not print during normal painting.

Regression coverage includes starting/completing surface preparation while the
source loader is paused, reusing that baseline across material changes, weak
cache reuse/eviction/reimport, uniform-channel parity with nested opacity and
varying masks, and all 65,536 normal RG pairs at multiple strengths in OpenGL and
DirectX conventions. Painting, fill, undo/redo and stale-result checks remain in
the existing preparation and material suites.

## Object preloading and responsive material preview

Opening a 3D painting session now queues original surfaces of at least one
megapixel for preparation, including while Color mode is selected. Shared
texture targets are queued once. A single low-priority worker converts private
snapshots; it does not create layers in the document, alter scene materials, or
add history entries. Work is prioritized for the active target, and new preload
work pauses during strokes. The material footer reports preparation progress.

The compact queue retains CPU images, with uniform detail channels stored as one
pixel, under a 512 MiB cache budget. The active object and one additional untouched
object of up to 4096-square pixels advance to full brush preparation, including
coverage allocation and staged GPU uploads, even before entering Material mode.
This consumes their compact cache entries before later objects can evict them.
The next object's completed result is adopted directly on crossing; this avoids
expanding channels, building the layer and uploading six maps in the input callback.
The footer shows `Preparing next object…` while that extra preparation is pending.

Only one inactive object is fully readied. Its full CPU/GPU maps, private brush
workspace and worker snapshots are additional to the compact 512 MiB cache and
active target; a 4K standby can use substantial memory. Larger, evicted, edited,
or different unprepared targets retain the foreground fallback. Thus this is
bounded preparation ahead of use, not a guarantee of instant readiness for every
object in a large hierarchy. New uploads and preparation pause during strokes.
Color edits invalidate obsolete preparations without continually starting new
material warmups during ordinary color painting.

An unadopted empty brush layer can also change source/name/placement without
reallocating its coverage or textures. Cold source loading overlaps speculative
empty-layer preparation; the provisional brush cannot be used until the real
source resolves. Choosing the original layer's material still reuses that layer
through normal preparation, and erasing never uses the empty-layer shortcut.
Selection debounce is 40 ms; resource decoding/conversion remains asynchronous.

The Materials three-dot menu includes **Responsive painting preview**, enabled
by default and saved per project. For brush/eraser strokes on large 3D targets,
including their flat canvas in split view, albedo remains live at full resolution.
Roughness, metallic, normal, AO and height retain their last completed state while
dragging. After release, one background worker composites the accumulated dirty
region, then uploads one detail map per frame while no stroke is active. This
prototype does not reduce texture resolution or replace the material with a
constant brush color. Small targets and Fill retain their existing preview paths.

Coverage and undo commit independently of refinement. Another stroke can begin
while detail is pending; its dirty region accumulates until the latest snapshot
is published. Revision checks reject obsolete results after undo, edits or
session changes. Refinement only replaces detail channels, preserving intervening
color strokes. Export may reuse current albedo but rebakes deferred detail from
the committed artwork. Fill likewise excludes deferred maps from its baseline.

Layer tree refreshes also reuse resized UI icons and their tiny CPU marker images.
This avoids repeated GPU readbacks that previously waited behind large painting
uploads when a stroke committed. Artwork thumbnails still scan their content
bounds, so release can remain noticeably slower than an individual drag update.

In the native Godot 4.7 Compatibility synthetic 4096-square fixture (RX 9070 XT,
96-pixel brush, six measured drag updates), the final comparison averaged 54 ms
per drag-plus-preview update with full live detail and 18 ms with responsive
preview. Release measured about 180 ms in both modes after icon reuse; earlier
runs without icon reuse measured 594 ms/full and 268 ms/responsive. Runs vary,
and these are CPU callback timings on a synthetic mesh, not Kaiju viewport FPS
or end-to-end background refinement latency. Large uploads and cold material
decoding remain potential pauses.

`test_material_responsive.gd` checks bounded/non-mutating preloads, exact compact
expansion, continuous cross-object strokes, pending/in-flight replacement,
intervening color edits, undo/redo, split-view canvas painting, export and fill
during pending refinement, and icon cache invalidation. The focused suite passes
on Godot 4.4 and 4.7. Add `-- --responsive-benchmark` for the native 4K comparison.
To compare manually, save work and restart the editor to initialize the new
helpers, open the painting hierarchy, wait for preparation, then toggle
**Materials > ⋮ > Responsive painting preview** between equivalent strokes.

A subsequent native two-object 4K diagnostic measured first crossing at 344 ms
with compact preloads alone and 61 ms with the completed standby. Selecting an
already-loaded preset measured 1,421 ms when the active compact entry had been
evicted, versus 48 ms after the full initial preparation. The latter moves work
earlier and reuses the empty workspace; it is not a 48 ms cold texture-pack load.
The fixture uses synthetic albedo-only originals and a 32-pixel brush on the same
Godot 4.7 Compatibility/RX 9070 XT setup. Startup work and memory increase in
exchange for reducing these first-use stalls.

## Progressive material selection

Material selection publishes an albedo-only source as soon as that channel has
been read and converted. Painting can then start once the object/brush workspace
is ready. A second low-priority conversion lane prepares normal, roughness,
metallic, AO and floating-point height. GPU detail readbacks pause during a live
stroke. Publication waits for strokes, fills and model-reading workers to finish.

Pending strokes and their undo snapshots share a load ticket. The ticket resolves
to the final immutable source, so early marks receive the completed detail even
after switching materials, changing objects or undoing/redoing. Existing 3D
albedo stays visible; affected objects refresh their other channels through the
background refinement queue. No extra history entry is created.

Batch exports, layered saves and Save Copy wait for pending authored sources.
The archive/export/library writers also reject incomplete or failed sources.
Changing a source file during preparation rejects that old pending result rather
than silently saving temporary channel defaults. Such painted layers need their
source replaced with the reimported material.

The source cache is bounded to 1 GiB and 32 entries, evicting least recently used
entries first. Four canonical six-channel 4K sources occupy approximately
960 MiB (RGBA8 albedo/normal, R8 roughness/metallic/AO, RF height). Smaller maps
allow more entries; larger maps allow fewer. Layers/history can still own sources
outside this budget, and weak references permit reuse without another strong
allocation. At most four progressive sources are pending at once; further choices
use ordinary full preparation until a slot is available. Working images, loaded
Godot resources, active/standby surfaces and undo data are additional memory.

Native Godot 4.7 Compatibility/RX 9070 XT measurement using a synthetic six-channel
4K material resource, with warm filesystem data:

| Source preparation | Usable for painting | Full detail ready |
|---|---:|---:|
| Full preparation before selection | 3,003 ms | 3,003 ms |
| Albedo-first selection | 514 ms | 3,479 ms |

This measures source readiness, not unprepared-object setup or cold ZIP import.
Godot still loads the material's resource dependencies before albedo readback;
the change defers channel preparation rather than eliminating disk I/O. Total
preparation is slightly longer because albedo participates in both stages, while
time before painting is substantially shorter. Cached selections bypass both.

`tests/test_material_progressive.gd` covers early painting on two objects,
switching pending sources, exact channel completion on active/inactive targets,
undo/redo, publication during strokes, save waiting, displacement in saved copies,
reimport rejection, four-material hot switching and bounded progressive queues.
Pass `--progressive-benchmark` after `--` to include the rendered 4K comparison.

The progressive suite passes 94 assertions on Godot 4.4 and 4.7. Selection,
responsive painting, preparation, cross-object gestures, fill, mixed painting,
persistence, export, import, editing and save-performance regressions also pass.
The older `test_material_tools.gd` still has five failures: three assertions reject
normal/AO/height support and two compare legacy normal/height preview output.
The same five fail with the committed source/library/layer implementations;
they are not introduced by progressive loading.

## Material preview shapes and retained thumbnails

The Materials menu offers sphere, box, plane and cylinder previews alongside the
tile-size choices, plus separate key/fill light toggles. The quick settings and
import/edit previews expose the same preferences as side buttons. Choices persist
per project and affect only preview rendering; saved materials and scene lighting
are unchanged. Key lighting defaults on and fill defaults off, retaining the
previous sphere lighting. Material/channel selection and bottom-right zoom remain
independent of the shape/light controls.

One shared thumbnail viewport renders requested tiles, with two pending requests
at most. A 64-entry LRU retains owned 192 x 192 textures across hiding, reparenting,
scrolling and quick-settings round trips. Shape/light/displacement variants share
that limit (approximately 9 MiB of RGBA pixels, excluding rendering overhead).
Returning to a cached variant requires no new render. Explicit refresh clears the
cache; material/dependency edits invalidate all retained variants for that entry,
including hidden entries. Hidden lists enqueue no new work, but retain completed
in-flight thumbnails. This cache is separate from the 1 GiB painting-source cache.

Preview meshes are reused and bounded to four plain/dense pairs. Dense primitives
remain below 100,000 vertices each. Cylinder caps receive 32 radial subdivisions
in addition to wall rings, preserving the native UVs and triangle winding so
height maps can displace the cap interior. No scene object is subdivided by these
controls. UI regression tests cover cache reuse, eviction, invalidation and saved
preferences; native-render tests check distinct geometry, independent lights,
displacement on all four shapes, and cached settings/list round trips.

## Material undo and scene selection

Automatic object selection follows Scene Sync in both directions. With the link
off, GDDraw painting and target changes leave Godot's selection alone, and Godot
selection changes do not reroute the active paint target. Explicit Select in
Scene actions remain available independently of the automatic link.

For restored material surfaces of at least one megapixel, responsive preview mode
restores exact albedo immediately and schedules the remaining maps through the
existing refinement worker. It reuses the restored albedo for the canvas instead
of compositing it again. Full detail-map rebuilds avoid copying old map baselines
that the worker would overwrite. Revision checks reject results superseded by
another undo, redo or stroke. Export still bakes from restored artwork whenever
preview details are pending.

Godot 4.7 headless measurements on two synthetic 2048-square material targets:
first undo fell from 2112 ms to 486 ms, with the subsequent redo/undo falling from
1800/1850 ms to 328/338 ms. Synchronous detail preview work fell from roughly
1.5 seconds to less than a millisecond; background completion is excluded from
these foreground timings. Two 4096-square targets still took 1976/1468/1350 ms
for undo/redo/undo after this change. Image compositing and history restoration
remain synchronous and are the next cost to address at 4K.

Reproduce with `tests/test_cross_object_gesture.gd -- --history-benchmark`, adding
`--history-4k` for the larger case. The regular GPU run compares all preview
pixels and restored detail samples in both crossing directions, including rapid
history changes, object revisits and cancelled follow-up strokes. The headless
dummy renderer does not reflect texture updates in readback, so visible-stroke
regressions must also be run with a real renderer.

## First stroke across an untouched object

Compact surface preloads now also prepare an empty material layer and coverage
workspace on the background worker, independently of the chosen brush. Crossing
into a cached object consumes that private layer instead of copying the surface,
allocating coverage, hashing it, and preparing its workspace during input. The
existing same-material reuse and eraser paths remain unchanged.

All retained brush images count toward the existing 512 MiB CPU preload budget.
For a large entry, empty preview images are discarded first, then the workspace,
then the optional brush itself, retaining the surface baseline when it fits.
Missing empty buffers are allocated on adoption. The active and single standby
warmups continue to own their separately prepared workspaces.

Responsive crossings keep uniform detail maps at 1x1 until background refinement
needs full-resolution maps. Textured channels retain their original detail. A
synchronous edit expands compact maps over the whole target so pixels outside
the edited region remain correct.

In a three-object 2048-square headless benchmark, the first crossing into the
compact third object fell from 52.7 ms to 19.5 ms; preparation within that callback
fell from 33.9 ms to 1.2 ms. Native Godot 4.7 Compatibility rendering measured
7.8 ms at 1024 square and 87.4 ms at 4096 square after the changes. These are
synthetic callback timings, not end-to-end frame latency. At 4K, committing the
departing object's coverage still took about 44 ms and remains a foreground cost.

Run `tests/test_material_responsive.gd -- --cross-benchmark`, optionally with
`--cross-4k`. The regular suite covers seeded/reused/erased layers, trimmed memory
entries, exact synchronous fallback, cross-object refinement, cache eviction, and
single-stroke undo. `test_cross_object_gesture.gd` separately checks rendered
undo/redo across both object orders.

## Material layer reordering

Drag/drop, Move Up/Down, and moves into or out of groups share an albedo-first
refresh for active 3D material targets of at least one megapixel when responsive
preview is enabled. The canvas composites albedo once and shares its image and
texture with the 3D preview. The existing refinement worker rebuilds the other
five channels for the new stack order; newer moves or history operations reject
superseded results. Other channels, small targets, missing preview caches, and
responsive-preview opt-out retain the synchronous path. History recording is
unchanged: profiling found its cost negligible compared with compositing.

Preview publication and surface uploads pause during GUI dragging. CPU jobs can
finish, but their completed textures wait until the drag ends. Pending detail
continues to use the existing refining-preview message and export validation.

The 2048-square headless reorder benchmark fell from 1245 ms to 185 ms. The
layer-tree rebuild took about 2 ms; synchronous detail composites fell to zero.
A native Compatibility-renderer run measured 46 ms for a 1024-square move.
These timings cover the foreground operation, excluding background completion.

Run `tests/test_material_reorder.gd`, with `-- --reorder-benchmark` for 2K.
The suite checks exact channel output, rendered albedo, rapid move supersession,
single/multi-row drops, group boundaries, locked/no-op actions, synchronous
fallbacks, drag publication gating, and undo/redo.

## Shared scene material preparation

Scene painting normalizes inactive importer switches on a private material
capture: black emission without an emission texture, and vertex-color tinting
when every applicable vertex is white or the mesh has no color attribute.
Authored emission and non-white vertex colors still require unsupported-feature
feedback. Scene materials remain unchanged. Export validation uses the same
geometry-aware normalization, and shared resources are decoded once per
inspection rather than once for every object using them.

Background preparation fingerprints each shared material once per process frame.
Brush entry clears this short-lived cache so an immediate Inspector edit cannot
adopt stale preparation. Unsupported surface failures retain their message and
do not restart validation every frame; a changed material key permits retry.

On the ship fixture, a sweep of 59 surface bindings sharing seven materials cost
about 12.4 ms before caching. The first cached sweep cost 2.1 ms and subsequent
sweeps within that frame about 0.04 ms. These are preparation-key measurements,
not whole-frame or 4K texture preparation timings.

`tests/test_material_scene_compatibility.gd` covers 33 objects sharing seven
textures, actual material strokes on all seven targets, source-resource
preservation, export validation, meaningful unsupported features, background
failure feedback, and recovery after correcting an Inspector setting. A local
rendered check also exercised the ship's real geometry and seven material
settings using 64px placeholder maps to isolate compatibility from 4K I/O.

## Performance and Quality painting previews

The Materials menu has a Painting Preview section. Quality retains the existing
appearance and is the default; Performance uses albedo with basic lighting.
The choice is remembered per project. Library thumbnails and import previews
are independent of the document's painting quality setting.

Performance prepares, composites, and uploads only albedo, including initial
object preloads, the active brush, standby objects, fills, history restores,
and layer reordering. It does not schedule post-stroke detail refinement.
Switching finishes the current stroke, cancels obsolete background work, and
releases retained detail composites and GPU bindings. An in-flight fill finishes
before the switch applies. Quality rebuilds details in the background while
albedo remains visible; obsolete results cannot publish after another switch.
Selecting a detail channel for inspection switches back to Quality.

Original material sources and coverage remain intact in both modes. Initial
source decoding still captures all authored maps for correct artwork and export;
Performance avoids the additional per-target detail composites, not all source
memory. Saving/export bakes missing channels at full resolution and can therefore
take longer in Performance. Mode changes add no artwork history operations.

`tests/test_material_quality.gd` checks cross-object strokes, undo/redo, color
painting, reordering, fills, in-flight cancellation, preparation, and exact
six-channel export in Performance and during Quality rebuilding. Native
Compatibility-renderer checks measured CPU composite buffers at 32,768 bytes
versus 122,880 bytes for two 64-square targets: a 73.3% reduction in this buffer
category. The same formats use 64 MiB versus 240 MiB per 4K target. This excludes
source maps, layers, coverage, history, worker snapshots, and GPU storage; it is
not a claim of a 73% reduction in total editor RAM. The diagnostic
`_material_preview_buffer_bytes()` counts unique retained CPU composite images
without copying their pixels. Full-size ship testing remains a release check.

## Material strokes crossing between objects

Albedo-only painting still owns a material source, coverage mask, and disposable
layer image. A Color stroke edits its existing raster buffer. Profiling found
two additional costs at a material handoff: hashing all coverage pixels when
committing the departing object, and reconstructing a destination whose prepared
surface had been evicted. Disabling detail previews alone did not remove either.

Coverage fingerprints now hash 256px tiles. A patch updates only affected tiles;
the aggregate remains content-addressed, so rebuilding, erasing, saving/loading,
and undoing to the same pixels produce the same fingerprint. Sparse workspace
creation skips known-empty tiles. Uniform blank/full masks and validated payload
copies avoid rediscovering or hashing their contents during layer creation.
Full-coverage albedo images use the native source copy/sampling path directly.

The preparation cache now drops disposable brush/preview buffers before evicting
resolved source conversions. These smaller records stay inside the existing byte
budget. Active/standby preparation can rebuild from them off-thread; crossing
can adopt the same immutable source without another texture readback or decode.
Where the old opaque albedo is provably unchanged (neutral tint), Performance
mode shares that image and GPU texture through the first material conversion.
Tinted/translucent cases retain the exact compositor. Already-enabled scene
lighting no longer broadcasts another change to every preview material when a
new object becomes paintable.

Native Compatibility-renderer measurements on synthetic three-object fixtures:

| 2K crossing case | Before | After |
| --- | ---: | ---: |
| Fully prepared destination | 21 ms | 11 ms |
| Previously painted destination | 26 ms | 12 ms |
| Destination under cache pressure | 217 ms after conversion eviction | 23 ms with conversion retained |

A 4K cache-pressure crossing still cost about 83 ms, including full-size buffer
allocation and coverage commit. A completely uncached 2K destination measured
about 62 ms after removing redundant composition, versus 217 ms before. These
are foreground timings, not a guarantee of hitch-free input or whole-scene RAM
measurements. Sources exceeding the cache budget can still require conversion.

`tests/test_material_crossing.gd` covers tile-boundary edits, immutable history,
fingerprint reconstruction, uniform masks, bounded conversion retention, source
ownership transfer, exact albedo, and cross-object undo/redo. Use
`-- --cross-benchmark` for 2K and `-- --cross-4k` for 4K. The constrained fixture
retains all three conversions in a budget that cannot fit one fully prepared
surface. Material tint checks compare against each channel's actual format,
including RGBA normals and float height, rather than incorrectly coercing all
non-albedo channels to R8.
