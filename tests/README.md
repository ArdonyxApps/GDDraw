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

`test_pointer_input.gd` requires a native display and checks mouse-mode ownership,
embedded/native modal interruptions, focus loss, missed navigation releases,
external reimports, and cursor release before filesystem scans. It skips headless
runs because the dummy display cannot set real hidden/captured mouse modes.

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
