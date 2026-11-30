# Material painting workflow review — October 13, 2026

The original review below describes the October 13 working tree, including the asynchronous
crossing queue and temporary 512px albedo feedback. It supersedes the initial
workflow description in the October 11 audit. The original review changed no production
behavior; the dated implementation sections record the subsequent changes.
Experiments ran in the isolated `local_test/displacement_toggle_fixture`
copy; the experimental normal-map change was restored afterward.

## Assessment

The design has a sound foundation for 0.5.0: material sources and coverage are
the artwork; albedo feedback and detailed maps are derived views. Most expensive
preparation and preview baking already use threads. Exact export and multi-object
undo are protected from incomplete previews.

The main opportunities are reducing redundant full-image work, retaining more
precise invalidation, and separating background computation from publication.
Adding workers can help after those issues, but is not a substitute for them.
The remaining delays have several different causes and should be measured
separately: first usable material, first visible dab, crossing cost, detail-ready
latency, and save/import latency.

## Current pipeline

| Stage | What actually happens | Ownership/scheduling |
| --- | --- | --- |
| Material selection | A threaded resource load is followed by albedo readback and CPU conversion. A pending-source ticket allows painting while the other maps resolve. | Main-thread resource/GPU handoff; low-priority CPU job; separate detail loader. |
| Source reuse | A 1 GiB/32-entry strong LRU and weak references to sources still owned by artwork/history support switching back. | A source-cache limit, not a whole-editor RAM cap. |
| Object preload | Original materials and UV validity are captured; private snapshots become compact channel baselines and optional empty brush buffers. | One background preload, a 512 MiB cache, active-target warmup and one standby. Large entries may be reduced to source conversions. |
| First press | Route the target, check readiness, capture the transaction, adopt/prepare the material layer and coverage workspace, stamp the brush. | Main thread. A cold initial press is still gated on readiness; the new temporary feedback primarily covers crossings during an accepted gesture. |
| Live paint | Edit an RGBA coverage workspace; composite changed albedo tiles; upload the display image. | Main thread. The 2D canvas and 3D surface share the albedo texture. |
| Unprepared crossing | Commit the departing segment, start a private preparation worker, retain ordered input, and display small private albedo previews at incoming positions. | Background preparation; foreground preview; budgeted replay of exact samples. |
| Detail refinement | Snapshot committed artwork; compose roughness, metallic, normal, AO and height sequentially; upload one channel per frame; publish the batch. | One refinement worker. New computation and publication both use the global “not painting” gate. |
| Save/export | Reuse exact current cached channels where valid, otherwise bake missing/stale maps; hash, encode and write changed files, then import and assign resources. | The painted-material batch write path still invokes its complete per-target write synchronously. Source loading is awaited; pending refinement is not shared as a bake future. |

The existing 50 ms dock refresh interval is not necessarily a 20 Hz cap on live
albedo: the canvas also flushes its shared texture from its own process callback.
Lowering that timer alone is not an established fix.

Relevant code:

- [Selection](../addons/GDDraw/gddraw_material_selection.gd): `request`, `_process`, `_advance_details`.
- [Preload](../addons/GDDraw/gddraw_material_surface_preload.gd): `_process`, `surface_bytes`.
- [Preparation](../addons/GDDraw/gddraw_material_paint_prepare.gd): `snapshot`, `prepare_surface`, `prepare_brush`, `compose_channel`.
- [Refinement](../addons/GDDraw/gddraw_material_refinement.gd): `request`, `_process`, `compose`.
- [Canvas](../addons/GDDraw/gddraw_canvas.gd): `begin_uv_triangle_stroke`, `_paint_pixel`, `_flush_live_composite_refresh`.
- [Dock](../addons/GDDraw/gddraw_dock.gd): `_on_3d_paint_uv_started`, `_suspend_material_3d_stroke`, `_advance_material_crossing`, `_resolve_3d_brush_gesture`, `_build_material_refinement`, `_advance_3d_batch_writes`.

## Measurements from this review

Godot 4.7 Compatibility renderer, Radeon RX 9070 XT, hidden/offscreen native test
window. Two simple meshes with distinct targets; a 12px brush; a material with
albedo, normal and scalar image maps; constrained preload cache; no standby,
to reproduce a conversion-only crossing deterministically. These are diagnostic
runs, not p95 guarantees or measurements of the complete ship scene. The source
images are synthetic and mostly constant, so real texture content may cost more.

| Measurement | 2K | 4K |
| --- | ---: | ---: |
| First press plus explicit display sync, target already prepared | 5.5 ms | 13–16 ms |
| Cold crossing, including temporary feedback | 17.8 ms | 27–29 ms |
| Cold target: detail job start to published detail | 919 ms | 3,092–3,116 ms |
| Cold target: worker wall time including completion polling | 730 ms | 2,871–2,904 ms |
| Prepared target: detail job start to published detail | about 222–225 ms | about 234–249 ms |
| Session undo snapshot alone | 0.056 ms | 0.055–0.056 ms |

The first 4K target's detail request had a 12x12 changed region and five valid
baselines. Each channel composited one region. The cold destination also reported
a 12x12 change, but had no baselines: `compose_channel` expanded it to the entire
4096x4096 image, calling the compositor **1,024 times per channel**.

The instrumented cold 4K run spent approximately:

| Channel | Time inside tile compositing |
| --- | ---: |
| Roughness | 431 ms |
| Metallic | 401 ms |
| Normal | 1,336 ms |
| AO | 396 ms |
| Height | 256 ms |

These counters exclude some allocations, conversion, thread scheduling and
completion polling. They explain most of the roughly 2.9-second worker interval.

After CPU completion, publishing took another approximately 190–225 ms in these
runs, although actual texture-creation calls totaled roughly 3 ms at 2K and
10–36 ms at 4K. The process loop advanced at roughly 30 ms intervals in this
hidden-window fixture. Five one-channel upload steps plus publication therefore
add substantial scheduling delay. A foreground editor at a different frame rate
will have different wall time. Individual 4K upload steps also reached about
19–29 ms in some runs; a one-operation limit is not a strict millisecond budget.

### Isolated low-risk prototype

`NormalMap.normalize_composite` currently visits every pixel in GDScript even
when an entire tile already contains the canonical flat normal. It skips the
arithmetic per flat pixel, but still pays the loop cost. A native packed-array
uniformity check can return immediately for that exact case.

In the isolated fixture, adding that check changed the cold 4K result from
**3,116 ms to 2,146 ms** (about 31% lower). Normal-channel compositing fell from
1,336 ms to 408 ms. No additional worker was involved. This is a promising
prototype, not a production fix or a general speedup claim for arbitrary normals.
The production file was not edited, and the fixture copy was restored and
hash-checked against it. Before shipping, validate byte parity for flat,
non-flat, transparent, grouped, soft-mask and layered normal cases.

### First-dab copy cost

An isolated 4K RGBA image test measured approximately 0.01 ms to duplicate the
image, **6.5 ms for its first subsequent write**, and 0.001 ms for another write.
This illustrates copy-on-write: a cheap snapshot can make the first mutation
pay for a full 64 MiB copy. The warmed first-dab path also contains full albedo
uploads. The measurements do not support blaming undo snapshot creation as the
dominant cause in this fixture. Dense-mesh picking and truly cold initial setup
remain separate measurements needed on the user's scene.

Diagnostics: `local_test/displacement_toggle_fixture/tests/probe_pipeline_audit.gd`;
`local_test/audit-oct13-2k.log`, `audit-oct13-4k.log`,
`audit-oct13-4k-detail.log`, `audit-oct13-flat-fastpath.log`, with matching stderr
files. Each completed diagnostic passed its 14 or 15 checks. The previous full
handoff/Quality/cross-object regression results are separate; this review did not
rerun the entire regression suite. Stderr contains the existing root-certificate
warning and exit-time fixture UI leaks, not script errors in the completed runs.

## Strengths worth preserving

1. **A useful separation between artwork and display.** Coverage, placement and
   immutable sources remain authoritative. Temporary albedo and deferred detail
   can change without corrupting saved texture quality.
2. **Meaningful worker isolation.** Preparation and refinement own private
   snapshots. Worker sampling disables the shared UI tile cache. Generation and
   content checks discard stale results. Pending source tickets are published
   only when readers permit it.
3. **Good existing reuse.** Albedo-first selection, retained source references,
   prepared empty brushes, compact baselines and a standby avoid repeated work.
   Warm CPU albedo composition is regional, and the shared canvas/3D texture
   avoids a redundant second full albedo upload.
4. **Correct cross-object transaction ownership.** One gesture remains one undo
   operation despite changing targets. Ordered pending samples, brush settings,
   cancellation and stale-job handling already have regression coverage.
5. **Some important costs are already removed.** Sparse non-overlap accumulation,
   asynchronous thumbnails, cached geometry/UV acceleration, and independently
   keyed detail maps keep color-only painting from needlessly rebuilding PBR.
6. **Export has useful correctness and reuse checks.** Pending sources cannot be
   saved as finished material maps; valid cached channels and unchanged files
   are reused; versioned resource assignment preserves scene undo semantics.

## Weaknesses and room for improvement

### Full-image work leaks back into otherwise regional operations

The live canvas tracks dirty tiles, but coverage commit and refinement mostly
carry one merged rectangle. Distant UV islands, revisits or a long diagonal can
make that rectangle vastly larger than the actual painted area. Returning to a
target also retains the gesture's accumulated region. Layer-albedo commit and
detail refinement then revisit pixels already handled earlier.

Without a valid channel baseline, even a tiny region becomes a full rebuild.
Compact crossing adoption deliberately discards detail channels when switching
to responsive albedo, and conversion-only entries lack them entirely. This is
reasonable for immediate responsiveness, but pushes a large bill into refinement.
CPU-ready baselines, GPU-ready maps and editable brush readiness should become
explicitly separate states.

Refinement always composes and uploads five channels. It has no unchanged-channel
result, unlike a comparison in the synchronous regional path. A missing source
image is NOT sufficient reason to skip a channel: painting flat material can
legitimately remove the normal/height/metallic detail underneath. Compare actual
regional results against a valid baseline, preserving all blending semantics.

### Scheduling introduces delay and contention

The refinement state machine combines computing, waiting to publish, uploading
and starting the next target. It starts no new job during any active stroke, even
when the pending target is a different, already-committed object. A running worker
can continue, but its finished upload queue also prevents the next CPU job.

Selection decoding, detail loading, active warmup, standby, preload, crossing,
refinement, thumbnails and fill have independent job owners. Most create new
low-priority threads via `MaterialJob.start`. Local limits exist, but there is no
overall admission policy for CPU work or transient memory, and no strong global
priority for the specific target preventing the next dab.

Normal mouse release is asynchronous, but a new press, undo or material/tool
change still resolves all pending exact samples synchronously. The replay loop's
2 ms budget is checked between samples; it cannot interrupt one expensive sample.
The queue stores complete hit dictionaries and has no aggregate cost limit.

The source loader can deliver provisional albedo while detail maps are loading.
The refinement request path does not reject still-loading source tickets, so it
can bake their temporary detail values. Later source publication invalidates the
whole target's detail region and requests another bake. This is an identified
code path, not a quantified share of the user's observed delay. Prioritize final
source resolution and retain existing surface details while that dependency waits.

### Foreground memory and GPU costs remain substantial

The coverage accumulator is sparse, but editable coverage is still full RGBA.
The canvas retains a stroke-start image, and layer coverage commits copy and
modify full-size image storage even when compositing only a small region.
Copy-on-write postpones those costs; it does not eliminate them.

At 4K, one RGBA8 image is 64 MiB; one R8 mask is 16 MiB. Full CPU previews use
15 bytes per pixel across six channels: **240 MiB per target**, or **1.64 GiB for
seven distinct targets**. That excludes source images, editing buffers, derived
layer images, history, worker results, scene textures and GPU copies. The source
and preload cache limits do not constrain that total. Images/sources can share
storage, so summing all logical references would also overestimate physical RAM.

Dirty CPU albedo tiles still result in a full-image `ImageTexture.update`. Detail
refinement creates new full channel textures and publishes them as a batch.
Reusing GPU textures blindly would expose partially updated batches and needs an
explicit ownership/publication policy.

The 512px crossing preview makes input visible promptly, but creates/resizes a
private layer snapshot on the main thread and later repeats rasterization at
full resolution. Its cost grows with layer count and pending targets; the pixel
cap is per preview, not a global memory/time budget. It is effective feedback,
not a complete removal of underlying work.

### Two integration edges need attention

- The real ray-miss branch in `_process_pending_3d_pointer_motion` appends an empty
  exact-replay sample directly. It bypasses the temporary preview's last-hit
  reset. The helper-level gap test uses `_on_3d_paint_uv_dragged({})`, so it does
  not cover this actual event branch. A transient preview can bridge a gap even
  though the final exact stroke does not. Route this through the same queue/reset
  path and test it through the real pointer handler.
- Painted-material export invokes `MaterialExport.write_textures` synchronously
  per target from the frame loop. Missing channels may be recomputed even while
  refinement is preparing the same revision. Incremental file reuse helps, but
  a single uncached bake/encode/write can still monopolize the editor. This is
  separate from import-dialog/save-copy jobs that already have workers.

## Improvements ordered by risk/reward

Effort and risk are relative, not delivery-time estimates. Keep exact output,
source ownership and one-gesture undo as acceptance requirements.

| Priority | Improvement | Likely reward | Risk / effort |
| --- | --- | --- | --- |
| 1 | Native early-out for exactly flat normal tiles; use existing uniform-coverage metadata where valid rather than repeatedly scanning it | Measured prototype removed about 1 second from this cold 4K detail update | Low / small; verify exact bytes and benchmark genuinely varied maps too |
| 2 | Regional equality checks before copying/uploading unchanged detail channels | Less CPU copying, GPU traffic and publication time on common edits | Low–medium / small–medium; needs per-channel completion state and valid baselines |
| 3 | Time/byte-budgeted upload draining and immediate publication once a batch finishes | Removes unnecessary frame gaps; makes background work obey an actual foreground budget | Low–medium / small–medium; one large GPU call can still overrun, so use measured estimates and defer expensive calls during input |
| 4 | Avoid placeholder-detail bakes, coalesce requests by target/revision, prioritize final source data and the visible target | Less work that will immediately be invalidated; better time to meaningful detail | Low–medium / medium; preserve load errors, cancellation and fairness |
| 5 | Carry dirty tile sets through coverage commit and refinement | High payoff for scattered UV islands, long strokes and repeated object visits | Medium / medium; retain full invalidation for placement, hierarchy and source changes |
| 6 | Split “CPU may compute” from “GPU may publish”; pin immutable source versions in snapshots | Lets committed object A refine while painting B, and permits bounded overlap between compute and upload | Medium / medium; current global source-ticket reader guards must not simply be removed |
| 7 | Avoid redundant material stroke-start copies where the outer transaction already owns history; otherwise preserve touched tiles, and prepare writable active-target buffers | Reduces first-dab copy cost and repeated 4K allocations | Medium / medium; overlap rules, erasing, cancellation and 2D callers need explicit tests |
| 8 | Seed exact original detail baselines cheaply and retain useful CPU readiness separately from GPU readiness | Largest structural opportunity for first-time detail convergence | Medium–high / medium–large; only take fast paths with proven UV, tint, channel-selector and blend equivalence; respect RAM limits |
| 9 | Reuse a bounded worker pool with shared priority and memory admission; trial two detail workers | Can shorten remaining CPU-heavy bakes and avoid thread churn | Medium / medium; benchmark under painting load, not only idle throughput; cap in-flight bytes |
| 10 | Share revision-specific completed/pending bakes with export; move pure snapshot bake/encode/write into a worker | More responsive save flow and fewer duplicate bakes | Medium / medium; scene validation, import and resource assignment remain on the main thread |
| Later | Tiled editing/history storage, regional GPU resources, GPU composition or a focused native kernel | Higher ceiling for RAM, sustained brush speed and very large scenes | High / large; defer broad rewrites until the narrower fixes are measured |

Alongside the first items, fix the ray-miss preview reset and add tracing that
reports time to first visible dab, refinement CPU time, upload wait time, stale
jobs discarded and retained/in-flight bytes. The existing diagnostic CPU timings
must not be presented as end-to-end frame latency.

## Recommended sequencing for 0.5.0

Start with priorities 1–4 plus the pointer-gap correction and targeted tracing.
They preserve the current data model and address demonstrated waste and latency.
Then measure the ship and kaiju with cold/warm starts, rapid re-presses, arbitrary
object order, scattered UV islands, multiple materials and repeated undo/redo.

If the remaining delay is dominated by large dirty rectangles, take priority 5.
If it is dominated by jobs waiting while unrelated painting continues, take
priority 6. Trial limited extra workers after removing wasted work, while keeping
foreground latency and peak memory in the comparison. Do not bundle a worker-pool
rewrite, tiled history, new GPU compositor and asynchronous export into one
pre-release change.

The longer-term shape should be: immediate brush/albedo feedback; a bounded,
versioned queue of exact CPU work; a separately budgeted GPU publication stage;
and save/export that consumes the same exact revisions. Each stage must be able
to report readiness without treating every other stage as a prerequisite.

Godot supports concurrent CPU work, but active scene-tree access and GPU
operations have different constraints. Moving texture transfers onto arbitrary
workers does not remove rendering synchronization. Godot also documents thread
creation overhead, particularly on Windows. These support bounded reusable workers
and explicit publication rather than unrestricted per-operation threads:
[thread-safe APIs](https://docs.godotengine.org/en/stable/tutorials/performance/thread_safe_apis.html),
[using multiple threads](https://docs.godotengine.org/en/stable/tutorials/performance/using_multiple_threads.html),
[ImageTexture updates](https://docs.godotengine.org/en/stable/classes/class_imagetexture.html).

## Step 1 implementation — October 14, 2026

Implemented the exact flat-normal shortcut in
[`gddraw_normal_map.gd`](../addons/GDDraw/gddraw_normal_map.gd).
Unlike the experimental version, it checks the first pixel before allocating
packed data, so an ordinarily detailed tile bypasses the native uniformity scan.
Only images without mipmaps containing exclusively opaque RGBA8 (128,128,255,255)
pixels return early. All other inputs retain the existing normalization loop.
There is no approximate threshold or change to normal strength, blending,
threading, queue scheduling, or exported pixel values.

Added [`test_normal_composite.gd`](../tests/test_normal_composite.gd), using the
frozen pre-optimization normalizer as a byte-equivalence oracle. Cases include
single pixels, partial edge tiles, one non-flat pixel at different positions,
every RG pair with varied blue/alpha, all alpha values for flat RGB, transparent
RGB, near-flat/degenerate directions, source sharing, nested groups, soft masks,
overlapping layers, erased coverage, regional previews and tiled preparation.

Validation in the isolated fixture:

- Godot 4.4 and 4.7: normal-composite parity, 79 checks each, no failures.
- Godot 4.7: material detail (42), preparation (66), export (115), and 4K pipeline
  diagnostic (15) checks, all passed. The normal-composite test had clean stderr;
  existing integration fixtures still report exit-time resource leaks and export
  tests report direct image-loading warnings. No script errors occurred in the
  completed validation runs.
- Godot 4.7 normalization benchmark, median of five alternating legacy/optimized
  rounds, each processing 256 independent 128x128 tiles:

  | Tile content | Legacy | Optimized |
  | --- | ---: | ---: |
  | Opaque flat | 232.729 ms | 1.408 ms |
  | Varied directions and alpha | 813.208 ms | 809.392 ms |
  | Varied content with a flat first pixel | 803.128 ms | 811.006 ms |

  These timings isolate normalization, not whole-stroke latency. The mixed case
  that requires a scan showed approximately 1% overhead in this run.
- The same 4K pipeline diagnostic completed its cold target refinement in
  2,316 ms, including 2,229 ms worker time and 471 ms normal tile compositing.
  The October 13 baseline was 3,116 ms total / 1,336 ms normal compositing.
  These are separate-run diagnostics, not a controlled end-to-end percentage
  guarantee: frame scheduling and the other channel timings also varied.

Logs: `local_test/normal-step1-47.log`, `normal-step1-44.log`, and
`normal-step1-test_material_detail.log`, `normal-step1-test_material_paint_prepare.log`,
`normal-step1-test_material_export.log`, `normal-step1-probe_pipeline_audit.log`,
with matching `.err` files. Run the optional microbenchmark with
`-s res://tests/test_normal_composite.gd -- --benchmark` in the test fixture.

Follow-ups noted, deliberately left for later work:

1. `Prepare._uniform_nodes` still scans coverage images even when the payload has
   valid uniform-coverage metadata. Reusing that knowledge could remove scans,
   but its validity through coverage edits and snapshot copies needs testing.
2. Flatness is detected after the compositor allocates and blends a normal tile.
   Proving earlier that no contributing layer changes it could skip construction
   too. A flat painted material can erase normals underneath, so source-map
   absence alone is insufficient proof.
3. The packed uniformity check briefly allocates four bytes per pixel when the
   first pixel is flat. That is 64 KiB for a normal preview tile; a full 4K
   reference-compositor image can require 64 MiB. Carrying proven uniformity
   through composition could eventually remove this temporary allocation.

No other numbered optimization or pointer-gap behavior was changed in step 1.

## Step 2 implementation — October 14, 2026

Background refinement now compares each composited dirty tile with the existing
channel's encoded pixels before writing to the baseline. It checks after channel
format conversion: scalar R8 quantization and full RF height precision therefore
retain exactly the previous output semantics. The first differing tile triggers
a private full-image copy-on-write; subsequent tiles take the normal write path
without further comparisons. If every tile matches, the worker returns no update
for that channel and its existing CPU image and GPU texture remain in the cache.

The opt-in `Prepare.compose_channel(..., reuse_unchanged=true)` contract returns
the supplied read-only baseline itself for equality. Other callers still receive
independent images as before. Refinement interprets that identity as an omitted
upload. The dock only supplies baselines with both a CPU image and a matching-size
GPU texture. Missing, compact or wrong-format CPU baselines and missing/wrong-size
GPU textures rebuild normally. A source without a normal map can still erase
normals underneath; reuse is based on the actual composited result, not the
presence or absence of source maps.

Changed maps still publish atomically through the existing revision checks and
publication gate. An empty batch is a valid completed revision: it clears the
deferred status without allocating textures, but cannot bypass a paused gate or
publish after a newer request supersedes it. Export can reuse the resulting mix
of retained and newly generated channel images.

Validation:

- [`test_material_refinement.gd`](../tests/test_material_refinement.gd): 144 checks
  passed on both Godot 4.4 and 4.7. Covers byte parity, source ownership, mixed
  changed/unchanged channels, first/last differing tiles, soft groups, flat paint
  over normals, erasing, R8 quantization, sub-8-bit height differences, invalid
  baselines, cancellation, empty-batch gating/supersession, retained CPU/GPU
  identities, and exact cached export.
- Godot 4.7 existing regressions passed: responsive painting (208), quality (110),
  fill (858), reorder (106), progressive loading (94), cross-object gestures and
  history (857), and normal-composite parity (79). No script errors; existing
  integration-fixture exit-time CanvasItem/ObjectDB leak warnings remain.
- Isolated 4K CPU benchmark: 12x12 edit, five alternating rounds, medians below.
  The comparison uses the same compositor with unchanged-channel reuse disabled
  versus enabled. Enabled timing also includes a private target snapshot.

  | Material edit | Previous CPU time | Reuse CPU time | Detail maps queued, before → after |
  | --- | ---: | ---: | ---: |
  | Albedo differs, all detail values match | 17.801 ms | 0.216 ms | 5 → 0 |
  | Roughness is the only changed detail | 19.055 ms | 1.894 ms | 5 → 1 |
  | All five detail channels change | 25.392 ms | 21.130 ms | 5 → 5 |

  Corresponding raw detail-image bytes queued were 176 MiB before, versus
  0 / 16 / 176 MiB respectively. These are image payload sizes, not measured GPU
  allocation or transfer times. The optimization is intended to benefit unchanged
  channels; the all-changed timing difference includes normal allocation/runtime
  variability and is not a claimed general speedup. These measurements do not
  include picking, stroke rendering, main-thread upload time, or full ship scenes.

Logs: `local_test/refinement-step2-44.log`, `refinement-step2-47.log`, and
`refinement-step2-test_*.log`, with corresponding `.err` files. Optional benchmark:
`-s res://tests/test_material_refinement.gd -- --benchmark` in the isolated fixture.

Follow-ups noted, not included in this change:

1. The dock intentionally still omits baselines for full invalidations. Cold
   objects, compact baselines, reorder/full rebuilds and source-resolution changes
   therefore retain the existing rebuild path. Reuse for these cases needs a
   separate comparison/ownership policy and measurements of full-map scan costs.
2. Fill has its own complete-channel result and upload contract. It does not opt
   into baseline identity reuse yet; applying the same idea requires its consumer
   to retain skipped maps safely rather than assume every map is newly returned.
3. A changed channel still requires a full image copy and upload. Dirty-tile
   propagation and upload scheduling remain separate priorities; no additional
   threads, upload-budget changes, or publication scheduling changes were made.

## Step 3 implementation — October 14, 2026

Refinement now drains ready uploads using a soft 2 ms / 32 MiB budget per process
callback instead of one channel per frame. It checks elapsed callback time, raw
image bytes and estimated cost before admitting each additional upload. A bounded
32-entry history records measured costs by image format and dimensions, including
height-statistics work. Estimates react immediately to slower calls and relax
gradually after faster ones. Unmeasured shapes use a conservative initial estimate
of 0.1 ms plus 8 MiB/ms; this is scheduling guidance, not a device guarantee.

The first upload in an idle callback is allowed to ensure progress even when it
is larger than a whole budget. Oversized byte payloads run alone; a slow call
stops further uploads in that callback. An individual GPU call cannot be paused,
and publication callbacks can add work, so the 2 ms target is explicitly soft.
The byte budget measures CPU image payloads, not physical GPU allocation.

Completed CPU work can start uploading in the callback that consumes its result.
After the last upload, the batch publishes immediately without another frame
gap. Changed channels still become visible together; unchanged maps retain the
step 2 ownership contract. Validity and input gates are checked between uploads
and again before publication. Cancellation, replacement and failure discard
unpublished maps; no-change batches still complete without creating textures.

The existing input gate now also pauses uploads during 3D orbit/pan/freelook,
gizmo drags, and 2D pan/navigator/scrollbar drags. Painting and layer-tree dragging
remain gated. Because computation and publication still share the existing gate,
new CPU jobs can also wait during navigation; already-running workers continue.
Separating those permissions remains priority 6.

Validation:

- [`test_material_uploads.gd`](../tests/test_material_uploads.gd): 46 deterministic
  checks pass on Godot 4.4 and 4.7. Covers time and byte limits, learned estimates,
  oversized-map progress, same-callback CPU handoff/publication, input beginning
  between calls or before publication, stale revisions, replacement, cancellation,
  failure, bounded estimate history and navigation gates. Final standalone runs
  have clean stderr; the navigation test avoids starting unrelated thumbnail jobs.
- Existing refinement/reuse/export integration: 144 checks pass on both versions.
- Godot 4.7 regressions pass: responsive painting (208), quality (110), reorder
  (106), progressive loading (94), and cross-object gestures/history (857).
  Existing integration-fixture CanvasItem/ObjectDB exit warnings remain; no
  script errors occurred in the completed runs.
- Native Godot 4.7 Compatibility upload benchmark, Radeon RX 9070 XT, hidden
  window with a requested 60 FPS cap: three alternating rounds of five ready
  detail maps at each size. The comparison uses the previous scheduling policy
  with the same native upload and height-statistics operations. Pixel readback
  after timing verifies every uploaded map. The optional benchmark adds 108
  checks, giving 154 passing assertions in its final run.

  | Map size | Previous median ready-to-publication time | Budgeted median | Process callbacks, before → after |
  | --- | ---: | ---: | ---: |
  | 512 | 99.903 ms | 1.411 ms | 7 → 1 |
  | 2K | 99.968 ms | 34.806 ms | 7 → 3 |
  | 4K | 83.297 ms | 37.069 ms | 7 → 4 |

  These isolate ready-result consumption, upload submission and publication;
  they exclude CPU baking, scene/material reconfiguration and display/GPU-fence
  latency. Frame cadence and allocation warmup vary. The largest budgeted 4K
  callback was 3.829 ms in this run, demonstrating the unavoidable single-call
  overrun rather than a hard 2 ms guarantee. The original scheduling also had
  variable individual upload costs. No general reduction in GPU work is claimed.

Logs: `local_test/uploads-step3-44.log`, `uploads-step3-47.log`,
`uploads-step3-refinement-44.log`, and `uploads-step3-test_*.log`, with matching
`.err` files. Optional benchmark:
`-s res://tests/test_material_uploads.gd -- --benchmark` in the isolated fixture.

Follow-ups noted, not included in this change:

1. Large changed textures still require indivisible full-image uploads. Smaller
   GPU updates or tiled resources would address that ceiling, but require a
   separate representation/ownership change.
2. Height-map center estimation still runs in the upload callback. Its pure CPU
   statistics could be prepared with the worker result to reduce foreground work.
3. Warmup/fill/import have independent upload owners. This budget applies to
   background detail refinement, not a combined per-frame budget for the entire
   plugin; central coordination remains a later scheduling task.
4. The prototype pipeline diagnostic's older counters assumed a separate CPU
   completion frame and one upload per frame. Use the new upload benchmark for
   step 3 timings; update those older counters before reusing their stage timings.

## Step 4 implementation — October 14, 2026

Deferred detail refinement now waits for the painted layers' source tickets to
finish loading before taking a snapshot or starting a CPU bake. Pending entries
retain unique ticket references and the build callback, with no additional pixel
maps. Other ready targets can proceed while one target waits. Hidden layers are
included, consistent with existing save/export dependency validation.

Repeated requests for the same target/revision retain queued, running and
awaiting-upload work. New revisions replace pending work without losing its FIFO
position, and cancel an obsolete active job. Returning to an earlier revision
after cancellation still schedules a replacement; it cannot reuse the cancelled
job. Failed jobs release their active state before notifying recovery callbacks,
so a retry of the same revision is not incorrectly coalesced away.

The scheduler favors the currently active target among ready targets. After two
priority bypasses it serves the oldest ready target, preventing repeated edits
to the active object from starving the remaining objects. This applies at job
admission; it does not interrupt an already-running valid bake.

Already-converted source details get publication priority before another
refinement reader starts. Existing brush, fill, warmup, preload and refinement
reader guards remain intact, including completed-but-unconsumed jobs. This does
not change source-ticket ownership or add concurrent workers. Albedo painting
continues through the existing responsive path while detail dependencies wait.

Source failures retire the queued request and preserve usable albedo. They do
not invoke the synchronous detail fallback or mark placeholders as finished.
The existing error reporting and save/export validation remain in effect.
Deleted targets, obsolete revisions, session cancellation and late source
completion cannot publish stale work.

Validation:

- [`test_material_refinement_queue.gd`](../tests/test_material_refinement_queue.gd):
  33 checks pass on Godot 4.4 and 4.7. Covers nested/repeated dependencies, waiting
  versus ready targets, latest-revision replacement, CPU/upload coalescing,
  priority and fairness, cancellation, source failure, retry and albedo retention.
- Extended [`test_material_progressive.gd`](../tests/test_material_progressive.gd):
  101 checks pass on both versions. In the two-object/two-source scenario,
  no provisional refinement snapshots start while details are pending; each
  object then bakes once using final sources, with the active object first.
  Final channel bytes match exact composition, early strokes survive, and
  undo/redo, deferred saving, failed loads and recent-material reuse still pass.
- Godot 4.7 regressions pass: uploads (46), refinement/reuse/export (144), quality
  modes (110), responsive painting (208), reorder (106), cross-object gestures
  and history (857). No script errors. Existing integration-fixture
  CanvasItem/ObjectDB exit warnings remain.
- Logs: `local_test/queue-step4-test_*-47.log` and
  `queue-step4-test_*-44.log`, with matching `.err` files. These checks establish
  eliminated provisional work and correct scheduling, not a measured FPS or
  latency improvement on the user's ship scene.

Follow-ups noted, not included:

1. A source conversion that finishes after a valid bake has already started still
   waits for that reader and other warmup/fill readers. Pinning immutable source
   versions and separating compute/publication permissions remains step 6.
2. Final source resolution still invalidates the full detail preview. The queue
   change avoids premature bakes; it does not reduce the remaining snapshot,
   full-image copy or upload costs. Dirty tile propagation remains step 5, with
   full invalidation retained for source, placement and hierarchy changes.

## Steps 5–10 implementation — October 15, 2026

These changes extend the same responsive painting path in Quality mode. They
retain full-resolution artwork, exact final channels and the existing gesture
history. They do not require another preview mode or a reduced-resolution export.

### Step 5: retain sparse dirty regions

Actual coverage changes now record document-space 128px tiles. These survive
cross-object suspend/resume, coverage commit, deferred preview accumulation and
detail composition. Two distant marks no longer force recomposition of every
pixel in the rectangle between them. Changed coverage and layer albedo are
copied once per commit, with only changed regions resampled and fingerprinted.

An empty tile set still means the whole supplied rectangle. Missing baselines
force a complete channel rebuild. Source resolution, mapping, hierarchy and
history changes retain full invalidation; a later sparse stroke cannot narrow
an already pending full invalidation.

[`test_material_sparse.gd`](../tests/test_material_sparse.gd) checks byte equality
against full composition, RF height precision, immutable history, repeated/no-op
marks, missing baselines, cancellation and sparse compositor area. In its
optional synthetic 2K benchmark, committing two distant painted islands took
**71.709 ms** using the bounding rectangle and **4.202 ms** using sparse regions,
with identical output. This measures coverage commit only, not complete stroke
latency, GPU uploads or the user's ship scene.

### Step 6: compute separately from GPU publication

Committed object A can now refine on a worker while the brush works on object B.
The actively painted target and unresolved crossing preparation retain priority.
GPU uploads and scene publication still wait for the existing input/navigation
gate, with revision checks before adoption.

Detail snapshots omit raster/albedo buffers, retain read-only coverage images,
and pin resolved immutable source versions instead of mutable loading tickets.
Production coverage changes replace the published mask rather than editing it
in place. Thus subsequent painting or source publication cannot change the
worker's input. Unpinned warmup/fill/preload readers retain their existing guards,
including completed results that have not yet been consumed.

[`test_material_compute.gd`](../tests/test_material_compute.gd) verifies snapshot
isolation, source reader ownership and actual two-object scheduling: A's CPU
work completes while B's stroke is held, but its textures publish only after
input permits it. Final detail channels match exact composition.

### Step 7: avoid an extra full stroke-start copy

When the outer 3D material gesture owns undo, the canvas retains original pixels
only for tiles touched by that stroke. These tiles preserve non-overlapping
brush strength and provide exact cancellation, including when a gesture returns
to an earlier object. The outer transaction still owns multi-object undo/redo.
Raster painting and standalone canvas history retain their established path.

[`test_material_stroke_baseline.gd`](../tests/test_material_stroke_baseline.gd)
compares sparse versus full baselines for brush/eraser, overlap on/off, soft and
repeated samples, tile boundaries, suspend/resume and cancellation. Small marks
retain less than one quarter of the full-image baseline bytes in the fixture.

### Step 8: use exact original detail baselines

A single fully covered, opaque, identity-mapped material can seed its detail
maps directly from its resolved source. Scalars and RF height preserve the
compositor's formats; normals use the same normalization. Uniform sources can
retain compact constant maps. Partial coverage, nonidentity mapping, opacity,
size mismatches and multiple contributing layers fall back to composition.
Rejected size mismatches do not first duplicate the unusable source image.

Coverage uniformity uses existing tile metadata rather than copying and scanning
the full mask repeatedly. A valid CPU baseline also remains useful when its GPU
texture is absent: an unchanged channel can be uploaded without rebaking it.

[`test_material_seed.gd`](../tests/test_material_seed.gd) establishes exact output
for scalar, normal and floating-point height sources, rejection of unsupported
shortcuts, and restoration of missing GPU textures from retained CPU images.

### Step 9: bounded shared worker admission

Material CPU jobs now use Godot's persistent `WorkerThreadPool`, with at most two
admitted GDDraw jobs and a 512 MiB estimated concurrent working-set budget.
Foreground paint preparation and export precede queued background work, with a
bounded priority bypass to avoid starvation. An oversized job can proceed alone;
queued cancellation completes without invoking its operation. Active work keeps
the existing cooperative cancellation checks. Native task completion is always
joined when its result is consumed, following the
[Godot 4.4 WorkerThreadPool lifecycle](https://docs.godotengine.org/en/4.4/classes/class_workerthreadpool.html).

The byte estimates limit concurrent work, **not total editor RAM**: retained
artwork, histories, source caches and already-owned queued snapshots are separate.
Queue length is capped at 16. This is shared admission across existing owners;
the refinement scheduler itself still owns one active batch at a time.

[`test_material_pool.gd`](../tests/test_material_pool.gd) covers memory admission,
priority, queued cancellation, oversized progress and reservation cleanup. Its
optional benchmark runs two independent 512px normal-map jobs while the main
thread performs 128 brush pixel operations per frame:

| Workers | Pair completion | Brush CPU p95 | Input frames sampled |
| --- | ---: | ---: | ---: |
| 1 | 105.478 ms | 0.153 ms | 16 |
| 2 | 57.148 ms | 0.155 ms | 9 |
| 2 | 58.293 ms | 0.173 ms | 9 |
| 1 | 107.191 ms | 0.158 ms | 16 |

These alternating runs demonstrate useful overlap in a small synthetic workload.
Brush CPU call time is not full frame latency, and these results do not establish
ship-scene FPS or justify unbounded workers. Large jobs may run serially under
the memory estimate even when a worker slot is available.

### Step 10: reuse refinement during asynchronous export

The painted-material batch save now shares an existing matching detail request.
It can consume the completed CPU maps before GPU uploads finish. With six valid
cached channels, export needs no new model snapshot or composition. Otherwise,
main-thread validation captures an owned snapshot with pinned source versions;
the worker bakes missing channels, hashes pixels, encodes and writes files.
Godot import, scene checks and material assignment remain on the main thread.

The pending export retains the original live content identity. Publication
revalidates artwork and scene bindings, so edits made after snapshot capture
cannot silently publish stale output. Cancellation cleans staged output, while
unchanged verified files retain the existing reuse behavior. The synchronous
export helper remains available to existing callers.

[`test_material_async_export.gd`](../tests/test_material_async_export.gd) verifies
isolated snapshots, exact channels, stale-export rejection, cancellation cleanup
and sharing a pending CPU bake. Existing export, batch save and save-performance
tests now advance frames while waiting for the real worker.

### Validation and remaining opportunities

The six new suites pass on Godot 4.4 and 4.7: sparse regions (65 assertions),
compute scheduling (29), stroke baselines (24), original detail seeds (68),
worker admission (8), and asynchronous export (21).

Godot 4.4 also passes progressive loading (101), cross-object gestures/history
(857), and save performance (37). Godot 4.7 additionally passes refinement
queueing (33), upload scheduling (46), refinement/reuse (144), responsive
painting (208), cross-object gestures/history (857), progressive loading (101),
reorder (106), Quality/Performance modes (110), material tools (90), export
(115), save performance (37) and albedo batch save (58). The final combined run
contains **27 suite runs and 3,330 passing assertions**, with no script errors.
`git diff --check` passes, with existing CRLF normalization notices.

The 4.4 cross-object fixture reported an OS
clipboard access error; its assertions still passed. Integration fixtures retain
their known CanvasItem/ObjectDB exit warnings. Standalone worker and stroke
baseline tests exit cleanly. Export readback tests also retain Godot's warnings
about opening imported image files directly from `res://`. These are isolated Compatibility-renderer runs,
not an interactive validation of the user's ship model.

Logs: `local_test/final-remaining-44-test_*.log` and
`local_test/final-remaining-47-test_*.log`, with matching `.err` files. Benchmark
logs: `local_test/remaining-benchmark-test_material_sparse.log` and
`local_test/remaining-benchmark-test_material_pool.log`. Run either benchmark
script with `-- --benchmark` to include its optional timing workload.

Follow-ups noted rather than expanding this implementation:

1. Changed images still need full GPU uploads. Sparse CPU composition does not
   make Godot's whole-image texture update divisible or remove its latency ceiling.
2. `_remember_material_workspace` still copies a full RGBA workspace per segment.
   Refinement baseline capture and export snapshot/cache capture also retain
   main-thread full-image copies. Ownership changes here need separate history,
   cancellation and mutation tests before replacing them with shared images.
3. Source conversion can still wait for unpinned warmup/fill/preload readers.
   Apply the same immutable-version boundary there only after auditing adoption.
4. CPU job estimates are not global memory accounting, and GPU upload budgets
   remain per owner. A combined cache/working-set and upload budget could better
   control large hierarchies, but is a separate scheduling change.
5. Main-thread import and final scene assignment can still pause the editor.
   The asynchronous writer reduces foreground baking/encoding work; it does not
   make Godot's asset importer asynchronous under GDDraw's control.
6. Measure first usable dab, crossing delay, detail-ready time and peak RAM on
   the real ship/kaiju scenes before setting release performance expectations.

## First-press and preview follow-up (2026-10-15)

The first click on an unprepared object was rejected while surface warmup was
busy. The viewport consequently never started a held gesture, so finishing the
warmup could not resume that press. Cold presses now enter the existing pending
stroke queue, show its bounded albedo feedback, and replay automatically when
the surface is ready. A quick click released during preparation is retained as
well. Preparation readbacks/uploads may finish while that first press is queued;
once exact painting starts, the normal input scheduling guards resume.

Preview preparation also performed avoidable work:

- Responsive warmup now uploads albedo first while retaining prepared CPU detail
  maps for refinement. It no longer requires uploading all detail maps before
  the first dab, only to replace them after the stroke.
- Compact preloads keep their constant 1x1 detail baselines. Regional composition
  treats these as valid uniform baselines, expands changed channels with a native
  fill, and recomputes only dirty regions. Missing, incompatible-size, or wrong-
  format baselines still trigger the complete fallback.
- Refinement uploads retained CPU maps when their GPU textures are missing, even
  if the values did not change. The final material is configured after the whole
  channel batch completes.

The optional `test_material_seed.gd -- --benchmark` workload compared a 2K
constant roughness map with a 16x16 changed patch. Full rebuilding took 102.103 ms;
regional composition from a compact baseline took 0.757 ms with identical pixel
bytes. This measures that CPU operation, not total preview latency, source
loading, or GPU upload time.

`test_material_first_press.gd` checks quick and held first presses, cancellation,
cross-object input, undo, and repeated refinement. It reads the published cache
directly so a synchronous fallback cannot conceal missing channel results. It
also verifies that the actual displayed displacement shader receives all six
final maps and retains edge-preservation and centered-height settings.

Validation:

- The new first-press/detail suite passes 183 assertions on Godot 4.7 in both
  Compatibility and Forward+ (D3D12), and on Godot 4.4 Compatibility.
- Compact baseline tests pass 81 assertions on both versions, as do refinement
  (144) and responsive painting (208).
- Godot 4.7 additionally passes progressive sources (101), queued handoffs (285),
  cross-object history (857), preparation (65), quality modes (110), compute
  scheduling (29), asynchronous export (21), refinement queueing (33), and upload
  scheduling (46). The preparation and fallback tests were updated where their
  old expectations explicitly required rejecting a cold click or rebuilding a
  valid constant baseline.

These runs report no script errors. The integration fixtures retain their known
CanvasItem/ObjectDB exit warnings. Logs are under `local_test/press-refine-*`,
`press-check-*`, `press-final-*`, and `press-shader-*`.

The reported incomplete refinement on the user's model has not been reproduced
in these fixtures. Both StandardMaterial and displacement shader publication
pass, including successive strokes on active and inactive objects. This is not
yet visual confirmation on the real ship scene. Whole-image GPU uploads, source
loading, and foreground snapshot copies remain separate costs; this follow-up
does not claim to eliminate every first-touch pause.

## Large-stroke follow-up (2026-10-16)

The editor log initially showed repeated `defer_detail_uploads` assignment errors
from old warmup instances alongside the updated dock. The user confirmed that a
project reload cleared the incomplete-preview symptom. A fresh log then contained
no material-painting script errors. A separate stress report concerned an entire
stroke disappearing after painting many objects.

The new `test_material_stress.gd` fixture uses 33 mesh bindings sharing seven
1024px targets. A cold crossing is held while samples are collected across every
binding. It checks every mark, all final channel bytes, completed refinement, and
one undo restoring all seven targets. The focused run completed. The same input
followed by focus loss after mouse-up reproduced the loss: the dock cancelled
the still-replaying transaction, even though the user had released the stroke.

Focus loss and hiding the dock now preserve a released, pending stroke and let
its queue finish asynchronously. Held/unreleased gesture cancellation, Escape,
source deletion, and teardown retain their existing behavior. This fixes a
confirmed discard path; it does not establish that focus loss caused the user's
specific stress incident.

First-time detail baking also did a full layered composition when no cached
baseline existed. For a flat layer stack over an opaque, identity-mapped source,
the worker now seeds detail from that original surface and blends only tiles
with occupied material coverage above it. It includes *all* painted layers,
not just the latest stroke's dirty tiles, so older marks and resolved progressive
sources remain correct. Groups, shifted/smaller masks, incompatible base mapping,
and fully covered tile sets retain the existing complete compositor. Preview
resolution and export pixels are unchanged.

The 2K roughness benchmark (16x16 patch, exact byte comparison) measured full
composition at 115.072 ms and first-time seeded composition at 8.593 ms. An already
cached baseline took 1.017 ms. These are CPU timings for one synthetic channel;
they exclude loading and GPU uploads and are not an end-to-end ship benchmark.

Validation: Godot 4.7 Compatibility passes stress retention (315
assertions, including focused, focus-loss, and hidden-dock cases), original
detail seeds (105; 107 with benchmarks), sparse updates (65), refinement (144),
first presses and shader publication (183), progressive sources (101),
asynchronous export (21), and cross-object gestures/history (857). Godot 4.4
Compatibility also passes stress retention (315) and detail seeds (105). The
Godot 4.7 Forward+ D3D12 first-press and shader-publication suite passes all 183
assertions. There are no script errors in these final runs, and `git diff --check`
passes with existing line-ending normalization notices. Logs:
`local_test/stress-fixed-*`, `stress-final-47-*`, `stress-final-44-*`,
`stress-forward-47.*`, and the before-fix reproduction in
`stress-seed-test_material_stress.*`. Existing integration-fixture RID/ObjectDB
exit warnings remain.

Further work noted: a separate test of shifted material masks exposed an existing
preview-compositor assumption that coverage fills the requested region; clipped
coverage can cause a size mismatch. The new seed path explicitly excludes those
layouts. That issue needs its own layer-movement regression and fix. Remaining
large-scene costs include full GPU uploads and normalization/conversion of source
maps; these changes reduce redundant blending without removing those costs.

## Partial refinement follow-up — 2026-10-17

The live ship session had no pending refinement jobs, and the displayed GPU
textures matched the finished CPU cache. However, its hull albedo cache contained
marks absent from the authoritative layer coverage and layer image. Detail maps
matched that coverage, explaining why some marks stayed flat after completion.

`MaterialLayer.copy()` assigned the two packed coverage-index arrays directly.
Godot shares those arrays on assignment. The temporary 512px crossing preview
resized a snapshot's mask and its index, also changing the live layer's index.
On a later object visit, `create_workspace()` skipped previously painted tiles;
committing that workspace lost coverage while the cached albedo retained those
marks. Coverage edits could similarly alter the metadata of older snapshots.

Copies now duplicate both coverage-index arrays, including snapshots that retain
read-only mask pixels. This preserves the sparse/refinement optimizations without
adding full texture copies. It prevents future losses; it cannot reconstruct
marks already removed from a committed mask by the old code.

The regression paints the first mark outside the temporary preview's tile index,
crosses to unprepared objects, and returns during the same stroke. Before the fix,
the handoff suite failed four assertions (lost first marks and mismatched albedo)
and the coverage-copy suite failed eight. The isolated ship geometry test also
failed: four stale workspaces and two mismatched albedo caches. After the fix,
the same ship test processes 3,807 samples across 59 bindings/seven textures at
1024px with no coverage-loss reports and exact agreement for all six channels.
This is a correctness stress test, not a full-resolution performance benchmark.

Validation passes on Godot 4.7 Compatibility: coverage isolation/sparse updates
(81 assertions), handoff including undo/redo and interruptions (285), ship
geometry (46), refinement (144), first press/detail publication (183), stress
including final per-mesh GPU texture checks (2,135), and repeated long segments
(89). Godot 4.4 Compatibility passes isolation/sparse updates (81) and handoff
(285); Godot 4.7 Forward+ D3D12 passes first press/detail publication (183).
No script errors appear in these final runs. Existing fixture CanvasItem/ObjectDB
exit warnings remain. `git diff --check` passes with the existing line-ending
notices. Logs: `local_test/isolation-before-*`, `isolation-fixed47-*`, and
`isolation-4.*`; the initial ship reproduction is `local_test/ship-stress2.*`.

## Unified full-material preview — 2026-10-18

Removed the Performance/Quality selector, saved-mode reads/writes, mode-change
signals and polling, and mode-specific branches in preparation, fill, undo,
reordering, channel inspection, preview binding, and refinement. Existing saved
Performance preferences are ignored, so they cannot suppress detail generation.

The responsive full-material workflow remains: immediate albedo feedback,
automatic detail refinement, bounded source/preload caches, and full-resolution
export. The responsive-preview checkbox is unchanged. Temporary `albedo_only`
cache entries still track incomplete map readiness and automatically refine.
Cold crossing preparation still defers detail composition; its internal option
is now named `defer_detail_compositing` to distinguish that phase from the removed
persistent mode. Active and standby preloads retain all CPU channels and defer
GPU uploads as before.

Replaced mode-switch tests with workflow checks covering ignored legacy settings,
cross-object painting, undo/redo, color over material layers, reordering, fill,
channel inspection, preloads, automatic refinement, and exact six-channel export
while refinement is pending and after it finishes. The constrained-cache crossing
test now also checks the completed full-material result.

Validation: Godot 4.7 Compatibility passes the unified workflow (265 assertions),
constrained crossing (71), handoff (285), first press/detail publication (183),
refinement (144), progressive sources (101), asynchronous export (21), material
tools (90), 33-object stress (2,135), layer reordering (106), and preparation (65).
Godot 4.4 Compatibility passes the unified workflow (265) and constrained crossing
(71). Godot 4.7 Forward+ D3D12 passes the unified workflow (265) and first
press/detail publication (183). Final runs have no script errors; existing
fixture CanvasItem/ObjectDB exit warnings remain. Production source searches
find no retired mode variables, methods, signals, or preference accesses, and
`git diff --check` passes with the existing line-ending notices. Logs:
`local_test/unified-final47-*` and `local_test/unified-4.*`.
