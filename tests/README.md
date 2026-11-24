# Running GDDraw tests

These scripts are standalone Godot test entry points. The `.gdignore` file keeps
this directory out of the editor's resource scan and exports, so test inheritance
and test-only dependencies do not cause parse errors during normal startup.
Keep `.gdignore` in place when running tests: explicit script paths still work.

From the repository root, import the plugin's resources, then run the desired
suite (PowerShell examples):

```powershell
& '<Godot console executable>' --headless --editor --path . --import
& '<Godot console executable>' --headless --path . --script res://tests/test_material_model.gd
```

Suites that require native rendering should run without `--headless`. Prefer a
disposable project containing `addons/GDDraw/` and `tests/` for tests that write
fixtures or change project settings. Keep that project's cache separate from an
open editor, especially when checking multiple Godot versions.

`test_layer_workflows.gd` includes 3D Layers-selection regressions for parent
objects, multi-material meshes, shared-texture branches, gizmo positioning,
Target Lock, and undo isolation. Pass `-- --3d-selection-only` to run those
checks independently, including in headless mode.

`test_documentation.gd` verifies the packaged manual, Help/upgrade routes, and
Markdown rendering. It also checks generated heading trees, nested and duplicate
topics, fenced-code exclusions, subsection filtering, collapse-state restoration,
anchor scrolling, breadcrumbs, Back/Forward, and rapid-navigation scroll isolation.

`test_pointer_input.gd` requires a native display and checks mouse-mode ownership,
embedded/native modal interruptions, focus loss, missed navigation releases,
external reimports, and cursor release before filesystem scans. It skips headless
runs because the dummy display cannot set real hidden/captured mouse modes.

`test_shortcut_focus.gd` requires a native display and dispatches real viewport
input to focused canvas, Layers tree, text fields, and an outside scene control.
It checks clipboard/menu accelerator isolation, focus priority over pointer hover,
hidden-panel behavior, and continued document shortcuts without writing files or
changing the OS clipboard.

`test_clipboard_interop.gd` checks external-image priority after local Copy/Cut,
rendered text and snips, copied file paths, repeated Paste, pending-resize changes,
and Custom fill. It also checks blank Base reuse, new Paint layer placement,
group/lock handling, retained material data, floating positioning, cancellation,
single-step undo/redo, saved-document guards and atomic Resize & Paste.
Runs use mock system images and never change the system clipboard. Image copy
stays internal; system-image paste uses Godot's available display-server APIs.
No shell, native clipboard helper, or platform-specific process is used.

`test_screen_capture.gd` checks normalized/clipped crop coordinates, negative
monitor origins, mixed display scaling, seams, transparent display gaps, invalid
inputs, and output limits. Native runs open separate synthetic monitor windows
to check native positions/resolutions, per-monitor images, focus transitions,
cross-monitor selection, cancellation, pixel-accurate crops without overlay
decorations, input isolation, and reuse through image paste/custom fill. Its fixture images contain
no actual desktop screenshots. Image files are written only when explicitly
passing `-- --capture-fixtures`. Headless runs check crop math and unavailable
capture reporting.

`test_material_adjustments.gd` checks quick tint/mapping/parallax changes, tile
badges and context actions, saved-default resets after reopening, and layer undo.
Run it without `--headless` to also capture the quick settings and section headers.
It also checks that undo/redo retain the browsed material, drafts, preview navigation,
and pending loads while restoring coverage and values on the edited layer.
`test_displacement_override.gd` checks disabling and restoring displacement on a
painted surface, including the quick settings action after reopening a saved asset.
`test_model_tools.gd` checks empty mesh material creation, dropped PackedScenes,
external GLB/FBX readers, model insertion undo, centered tile hit testing, and the
shared viewport/status model menu. Run without `--headless` for its menu screenshot.
`test_material_assignment.gd` checks independent PNG Save As assignment, effective
mesh-wide overrides, partial-assignment rejection, and a genuinely empty production
library. Other painting suites explicitly use `material_fixtures.gd` and
`material_test_dock.gd` for predictable test brushes; these files live outside the
addon and are not part of a release package.

`test_blend_images.gd` builds its own packed-image fixtures and needs no Blender
installation. Optionally set `GDDRAW_BLEND_FIXTURES` to a local materials directory
with per-asset subfolders to also check downloaded `.blend` files. These assets
are read only and are not distributed with the tests.

`test_blend_models.gd` uses `blend_model_fixture.gd` to build small synthetic static
Blender files. It checks 32/64-bit and modern headers, compression, triangulation,
UV seams, axis/parent transforms, material slots and overrides, image/color conversion,
shared meshes, malformed/unsupported data, cancellation, background drop/picker flow,
scene-switch protection, scene ownership, undo/redo, painting, and portable scene saves.
Failure checks cover visible popups for unsupported modifiers, damaged files and
ambiguous folders, precise causes and recovery guidance, successful retries, and
quiet cancellation. Native runs also capture the failure popup.
Run on both Godot 4.4 and 4.7. Optionally set `GDDRAW_BLEND_MODEL_FIXTURE` to one local
static `.blend` model; native runs also open and paint that model in GDDraw and save
a viewport screenshot. No downloaded model or texture is included in the test suite.

`test_material_emission.gd` checks default-off compatibility, linear/HDR emission,
Godot Add/Tint imports, filename aliases, editor controls, bounded values, UV2
rejection, shared coverage/compositors, displacement shader compatibility, lossless
archive round trips, .tres/EXR saves, 3D painting and undo/redo. Native runs also
verify emission without scene lights and compare the portable displacement shader.
After a native run, run the fixture project's Godot editor import, then rerun the
script with `-- --verify-imported-emission` to check imported EXR textures and
saved scenes in a fresh process. Emissive documents use format 11; older documents
retain their existing format when emission is unused.

`test_material_grouping.gd` checks missing-map suggestions across folder, ZIP and
single-image imports, numeric/resolution/folder boundaries, duplicate choices,
manual-choice preservation, cancellation, actual import acceptance, and cleanup
explanations. It runs headless; use a native run to inspect the review controls.

`test_material_library_updates.gd` checks thumbnail reuse after adding/removing
materials, in-flight callback identity, retained brush caches, selection reindexing,
and empty-library cleanup. Run without `--headless` to also verify tint rendering.

After adding `.gdignore` to an already-open project, restart the editor to verify
a fresh startup. Existing error messages can remain in the current editor log.

`test_primitive_creation.gd` checks paint-ready CSG/Mesh primitives, bounded resolution
and density choices, usable painting UVs, file/scene ownership, undo/redo, cancellation,
scene changes, automatic session opening, and unsaved-artwork protection. Native runs
also save dialog and viewport screenshots. `test_textured_csg_creation.gd` verifies
the existing current-image CSG workflow remains compatible.
The primitive suite also checks Capsule/Prism/Quad/Torus density, direct ray and
UV painting queries, double-sided Quad materials, and native Torus UV seam safety.
It also checks current/new scene destinations, saved standalone CSG/Mesh reopening,
save-chooser cancellation, existing-file protection, and automatic painting without
an existing 3D scene.
