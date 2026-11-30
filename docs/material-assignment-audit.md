# GDDraw 0.5.0 material assignment audit

The normal layered-material save path uses node-level material assignments. It
does not replace materials inside an imported/shared Mesh resource. That is the
appropriate default for painting one object without changing every instance of
its mesh. The albedo-only Save As path now also replaces material resources
independently, honors supported mesh-wide overrides, and verifies the effective
assignment before reporting success.

## Godot's material locations

| Location | Scope | Consequence |
| --- | --- | --- |
| `Mesh.surface_set_material(surface, material)` / a primitive mesh's `material` | Mesh resource | Every instance sharing that resource sees the material. Imported meshes may be regenerated on reimport. |
| `MeshInstance3D.set_surface_override_material(surface, material)` | One surface of one node | Replaces that surface's mesh material without changing the Mesh resource. This is GDDraw's usual painted-material destination. |
| `GeometryInstance3D.material_override` | Every surface of one node | Takes precedence over surface overrides and mesh materials. A per-surface assignment underneath an existing mesh-wide override is not the visible material. |
| `GeometryInstance3D.material_overlay` | Additional pass over the node's materials | Draws over the existing material; it is not a replacement destination for ordinary texture painting. |
| CSG primitive `material` | Material-bearing CSG shape | GDDraw assigns the shape's material property; generated mesh slots are not stable editing destinations. |

Godot documents the active-material order as mesh-wide override, surface override,
then mesh resource material. See [MeshInstance3D](https://docs.godotengine.org/en/stable/classes/class_meshinstance3d.html#class-meshinstance3d-method-get-active-material)
and [GeometryInstance3D](https://docs.godotengine.org/en/stable/classes/class_geometryinstance3d.html#class-geometryinstance3d-property-material-override).
The same GeometryInstance3D reference describes the additional overlay pass.

## Current GDDraw paths

| Operation | Implementation | Behavior |
| --- | --- | --- |
| Discover/open a surface | `gddraw_3d_surface_target.gd`: `get_material_for_slot`, `select_material` | Reads the effective material, honoring mesh-wide overrides. Accepts StandardMaterial3D and supported GDDraw displacement materials. Empty mesh/CSG slots can enter the existing material-and-PNG creation flow. |
| Create material on an empty mesh slot | `assign_new_material_and_texture` | Creates a local-to-scene StandardMaterial3D with a PNG albedo texture and assigns a per-surface node override. Other slots and instances retain their materials. CSG uses the shape's material property. |
| Paint in GDDraw's 3D viewport | `gddraw_dock.gd`: `_sync_3d_paint_view`, material preview helpers | Uses private preview materials/mesh instances in GDDraw's isolated viewport. This does not itself assign the composed material to the source scene object. |
| Save/export a painted layered material | `gddraw_material_export.gd`: `validate_target`, `_apply_assignments` | Normally assigns a surface override. If the source already has a mesh-wide override, updates that property after requiring all affected surfaces to be included. CSG uses `material`. Changes participate in editor undo. |
| Save As an albedo PNG | `gddraw_3d_texture_session.gd` and `gddraw_3d_surface_target.gd`: `assign_texture` | Duplicates the material and replaces its node assignment. A single-surface mesh-wide override stays mesh-wide. Partial assignment beneath a multi-surface mesh-wide override is rejected; use a reviewed hierarchy target instead. Checks the effective material before updating the session baseline. |
| Edit a library asset and propagate it to the scene | `gddraw_material_asset.gd`: `scene_assignments`; dock `_update_scene_material_assignments` | Finds existing references, including overlay references, and replaces those explicit assignments. Updating a matching overlay reference is distinct from using overlays as the painted-material destination. |

## Resolved Save As findings

1. PNG Save As now uses the effective assignment location. It no longer places
   a new surface material beneath a masking mesh-wide override. Multi-surface
   mesh-wide replacements require a hierarchy target that includes every
   affected slot, matching layered export's policy. A rejected assignment retains
   the written PNG, the original scene materials, and the session's old baseline.
2. PNG Save As now assigns a fresh local-to-scene material instead of changing
   an existing shared material's albedo texture. Other nodes keep their material
   and original texture; mesh-resource materials remain untouched. Generated
   displacement materials retain their other maps and displacement settings.

`test_material_assignment.gd` covers both previous failures, mesh-resource
materials, CSG, generated displacement, rejected partial assignment, and the
reviewed hierarchy path. It also verifies the empty production material library.

## Remaining overlay limitation

Existing overlays are not sampled into GDDraw's layer stack. An overlay can
continue covering the painted result in the source scene, even though the
underlying assignment is correct. The audit found no ordinary paint/export
path assigning the output to `material_overlay`.

Per-surface overrides remain the default. Overlay and layered export assignment
policies are unchanged.
