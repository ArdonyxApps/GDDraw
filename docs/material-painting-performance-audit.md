# Material painting performance audit — 2026-10-11

## Recommendation

Optimize the default Quality workflow first. Performance reduces retained detail
composites, but does not remove the foreground allocation, coverage commit,
texture upload, and layer UI costs shared by both modes. Keep it as an optional
memory/preview tradeoff while fixing that shared pipeline. No mode or runtime
behavior was changed during this audit.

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
