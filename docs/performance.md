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

Resolved sources use an LRU cache capped at 256 MiB of decoded channel pixels and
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

The library retains its 256 MiB strong LRU cache and adds at most 32 weak source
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
