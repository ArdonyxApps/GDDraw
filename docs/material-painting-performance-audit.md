# Material painting performance audit — 2026-10-11

As of 2026-10-18, the Performance mode and selector have been removed. The
optimized full-material workflow is standard; the mode comparisons below record
the earlier audit. See [current preview behavior](performance.md#material-painting-previews).

## Original recommendation

Optimize the default Quality workflow first. Performance reduces retained detail
composites, but does not remove the foreground allocation, coverage commit,
texture upload, and layer UI costs shared by both modes. Keep it as an optional
memory/preview tradeoff while fixing that shared pipeline. No mode or runtime
behavior was changed during the initial audit. The implementation follow-up below
records the subsequent changes.

The largest reproduced problem is a **partially prepared destination**, not the
steady-state dab. A retained source conversion does not mean that the target has
editable buffers or GPU channel baselines ready. Quality can reconstruct these
synchronously while handling a brush crossing.

## Current flow

1. Selection loads the material source, initially albedo, then remaining maps.
   This cache is separate from preparation of the objects receiving the paint.
2. Surface preload captures original target materials and builds CPU baselines.
   Its 512 MiB cache may retain only resolved source conversions under pressure.
   The active target and one standby can have fully prepared brush/GPU state.
3. The brush edits an RGBA coverage workspace. Dirty albedo tiles are composited
   on the CPU; the canvas uploads the display image and shares its texture with
   the 3D surface. The normal live path already avoids a second albedo upload.
4. Responsive Quality normally retains existing detail maps during a stroke and
   refines those maps after the gesture. It requires a usable channel baseline;
   the missing-baseline fallback can instead composite all channels immediately.
5. Crossing commits the departing coverage into the layer, renders its changed
   albedo region, routes the new target, prepares/adopts its material layer, and
   starts/resumes the coverage stroke. Cold preparation is still synchronous.
6. Release commits one history transaction, refreshes the layer UI, and allows
   pending detail refinement and preparation to advance.

Relevant locations: `gddraw_dock.gd` functions `_prepare_material_gesture`,
`_take_material_paint_preparation`, `_suspend_material_3d_stroke`,
`_material_surface_channels`, `_resolve_material_3d_stroke`; and
`gddraw_canvas.gd` functions `_begin_stroke_coverage`,
`_flush_live_composite_refresh`.

## Measurements

Native Godot 4.7 Compatibility renderer, Radeon RX 9070 XT. Synthetic quads with
distinct target textures, a 12px brush, a continuous cross-target gesture, and
20 subsequent small movements. The seven-target case uses the normal 512 MiB
preload budget. The constrained 2K case deliberately uses a smaller budget to
exercise retained conversions. The cold case explicitly discards preparation.

Times below are input-handler plus explicit texture-sync elapsed times, not
end-to-end GPU frame latency. These are individual diagnostic runs, not p95
claims or a benchmark of the user's actual ship geometry/textures.

| Destination state | Quality crossing | Performance crossing |
| --- | ---: | ---: |
| Three 2K targets, prepared, constant detail maps | 14 ms | 15 ms |
| Three 2K targets, prepared, gradient roughness/metallic/AO maps | 23 ms | 17 ms |
| Three 2K targets, source retained, constrained cache | 827 ms | 28 ms |
| Three 2K targets, completely cold, constant detail maps | 1,063 ms | not measured in this audit |
| Three 4K targets, destination retained as prepared CPU surface | 153 ms | 49 ms |
| Seven 4K targets, source retained under normal cache limit | 3,698 ms | not measured in this audit |

For the seven-target Quality crossing, channel reconstruction accounted for
3,076 ms and gesture preparation for 554 ms. These timers are nested: do not
sum every reported stage. Routing/canvas synchronization itself was below 1 ms
in this fixture, so it was not the dominant cause of this reproduced hitch.

Ordinary warmed-up dab/sync medians were roughly 2–7 ms across these runs, but
individual calls reached 45 ms. This establishes the priority of first contact;
it does not establish hitch-free sustained painting.

Release is another independent issue. In the seven-target case release cost
276 ms, including 238 ms in layer thumbnail generation. In the constrained 2K
case it cost 82 ms, including 67 ms in thumbnails. The history-push timer was
below 1 ms in those cases; blaming the whole release delay on undo would be
incorrect. Layer-tree and canvas-sync timings overlap the thumbnail work.

Diagnostic script: `local_test/displacement_toggle_fixture/tests/probe_quality_path.gd`
(extends the existing local crossing probe). Flags: `--performance`, `--maps`,
`--pressure`, `--cold`, `--4k`, `--seven`. Run one instance at a time. Results:
`local_test/quality-path.log` and `local_test/path-*.log`; matching `.err` files
contain the environment's certificate warning and existing exit-time UI leaks,
with no script errors in these runs. All ten scenarios passed their eight
readiness/paint/refinement assertions. These are diagnostic checks, not a new
full regression-suite run.

## Why preload and albedo mode do not eliminate the pauses

- A compact CPU preload can still need synchronous brush allocation and GPU
  uploads at the crossing. A conversion-only entry needs substantially more.
- Quality's existing-albedo reuse is narrower than Performance's during first
  conversion. Its missing-channel path can rebuild full-resolution detail maps
  on the input thread, defeating the usual deferred refinement path.
- Preload scheduling, completion processing, uploads, and standby advancement
  are gated while a stroke is active. An already-running CPU worker may finish,
  but the preparation pipeline cannot keep advancing across a long gesture.
- Only one standby and one reusable editable coverage workspace are retained.
  Other destinations cannot all be assumed immediately ready.
- A new non-overlapping stroke allocates a full-image float coverage array.
  At 4K that array alone is 64 MiB. The RGBA editable workspace is another
  64 MiB; this excludes masks, layer images, undo references, source maps,
  channel composites, and GPU resources.
- Dirty CPU tiles still end in `ImageTexture.update` with the full display
  image. A small changed area does not currently imply a small GPU transfer.
- Segment commit also maintains the layer's own albedo image. That is separate
  from the displayed composite; removing it blindly would break layer tools,
  thumbnails, and history. It is a candidate for lazy/tiled derived data.

## Implementation order

1. **Give Quality a bounded first-contact path.** Separate source readiness,
   editable-target readiness, and detail-preview readiness. Reuse valid albedo
   and existing original PBR maps until replacement detail channels are ready.
   Never rebuild all channels in a brush event merely because preparation was
   trimmed. Move conversion/buffer preparation to isolated worker snapshots,
   and permit safe CPU preparation to advance during strokes. Budget main-thread
   result adoption/uploads separately. A cache miss must retain ordered input
   samples and gesture ownership, rather than drop dabs or block the editor.
   Handle release, next gesture, undo, cancellation, source changes, and object
   deletion before treating deferred input as correct.
2. **Remove expensive thumbnail work from release.** Commit artwork/history
   promptly; retain the last row image while asynchronously regenerating changed
   thumbnails. Cache/update content bounds and refresh affected rows rather than
   rebuilding the entire hierarchy. Preserve the current focused albedo swatches.
3. **Reduce shared buffer and transfer costs.** Tile stroke accumulation and
   editable coverage, retain a small byte-budgeted working set, and track dirty
   tiles through commit. Avoid full-size material-layer/eraser image allocation
   for an empty first dab. Measure upload stalls separately; investigate tiled
   GPU resources or GPU composition if uploads remain dominant after these fixes.
   A GPU/native rewrite is not yet justified as the first intervention.

Validation must include original scene appearance while details catch up,
exact final six-channel export, one-gesture multi-object undo/redo, no missing
first marks, rapid source/mode switching, and bounded RAM after repeated use.
Benchmark both cold and warm crossings, arbitrary destination order, multiple
objects sharing one texture, and texture targets exceeding the preparation
budget. Record first-contact worst cases, release times, full-frame p95/max,
refinement latency, and memory, not only average dab time.

A useful initial budget is a few milliseconds of foreground paint work per
frame so the editor can fit within a 16.7 ms frame. This is a target, not a
measured guarantee. Test the real 33-object/seven-texture ship and the kaiju at
2K/4K before judging release readiness. Actual-scene ray picking, geometry,
displacement, render scheduling, and total-process memory remain unmeasured in
this audit.

## Implementation follow-up

Implemented after the audit:

- Quality reuses unchanged albedo during first conversion and retains original
  scene PBR settings while replacement channels are pending. A compact crossing
  uploads albedo only; the exact detail composite is refined asynchronously.
- Unprepared or conversion-only destinations use a dedicated preparation worker.
  Incoming hits retain their order and brush settings, including returns to
  earlier objects. Normal mouse release leaves the editor responsive while the
  queue drains, then commits one history transaction. Pending source objects are
  tracked for cancellation. Explicit undo, tool/material changes, or another
  press resolve the existing transaction before proceeding; that exceptional
  interruption path can still perform synchronous work.
- CPU preparation/completion can advance during drawing. Ordinary preparation
  readbacks and uploads remain gated; the requested destination's worker can
  advance the GPU work needed to unblock its queued stroke.
- 3D layer-row thumbnails render on a private snapshot in one background job.
  Old icons remain visible, results are checked against current layer/session
  state, and publication updates icons without rebuilding or selecting rows.
- Non-overlapping strokes use lazily allocated float blocks instead of a full
  image-sized accumulation array. A tiny 4K stroke no longer reserves 64 MiB for
  this array. Full RGBA workspaces, layer images, and display uploads still exist;
  this is not a claim that all painting storage has become sparse.

Native measurements using the same diagnostic fixture:

| Case | Before | After |
| --- | ---: | ---: |
| Seven 4K targets, Quality crossing handler plus sync | 3,698 ms | 22 ms |
| Completely cold 2K Quality crossing handler plus sync | 1,063 ms | 7 ms |
| Prepared 2K Quality crossing | 14 ms | 11 ms |
| Prepared 2K Quality release | 64 ms | 12 ms |

The asynchronous case moves work out of input; it does not make preparation
instantaneous. The seven-target run finished draining 63 ms after mouse release,
following 20 frame-spaced movement samples. The largest measured replay batch
was 30 ms. Its very short queued-input timings must not be interpreted as actual
dab-rendering timings. Full-frame/GPU latency, full display-image transfers, and
explicit interruptions of a still-pending gesture remain performance limits.

Validation adds `tests/test_material_handoff.gd`: cold/trimmed destinations,
ordered cross-object samples, original detail preservation, release, cancellation,
source changes, another press, undo during preparation, eventual thumbnail
parity/selection stability, CPU preparation with GPU work gated, and sparse
accumulation parity against a dense reference for color/material brushes and
erasers across suspension. Existing cross-object tests now await a completed
asynchronous gesture before comparing history. Existing tool checks were also
updated for already-supported normal/AO/height channels and their actual formats;
their five stale failures were reproduced on the pre-change baseline.

### Immediate feedback during queued crossings (October 12)

The ordered queue avoided an editor freeze, but visible albedo still waited for
preparation and replay. Pending samples now also rasterize into disposable albedo
previews, capped at 512 pixels on their longest side. These use private, reduced
layer snapshots and the existing brush/UV and layer compositing code. Every
affected private viewport material displays the latest input independently of
the preparation queue, retaining its existing PBR/displacement settings.

The temporary albedo can look softer, especially with very small brushes. It is
never adopted by the canvas, history, source scene, or export. Full-resolution
replay still produces the authoritative result. The latest exact dab is flushed
before dropping the temporary textures; cancellation and interruptions restore
the underlying material textures and dispose of the private previews. Foreground
crossing preparation also skips the ordinary 75 ms warmup debounce.

Validation deliberately stops the preparation worker while moving across three
objects and back. It checks visible coverage at the latest input, actual preview
texture bindings, pointer gaps, unchanged document dimensions, eventual exact
albedo, cleanup, cancellation, source changes, undo, redo, and another press.
The native seven-target 4K cache-pressure probe measured a 36 ms first crossing
(including immediate feedback), 0.3 ms median subsequent input/update, and a
9 ms maximum replay batch. This synthetic run completed replay before release;
these are CPU handler timings, not a full ship-scene GPU/frame-time guarantee.
