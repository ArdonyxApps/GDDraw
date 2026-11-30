# GDDraw

GDDraw 0.5.0 is a Godot editor plugin for layered artwork and material painting in 2D and on supported 3D surfaces. Paint Albedo, Roughness, Metallic, Normal, Ambient Occlusion, Height, and Emission together, then export reusable Godot materials.

## Requirements

- Godot 4.4 or later. GDDraw 0.5.0 has been tested on Godot 4.4 and 4.7.
- A desktop editor build. Clipboard and native file-dialog behavior can vary by operating system.

## Documentation

GDDraw includes an offline user manual under **Help > Documentation**. The same canonical Markdown pages render directly on GitHub:

- [Getting Started](addons/GDDraw/docs/getting-started.md)
- [What's New](addons/GDDraw/docs/whats-new.md)
- [Interface](addons/GDDraw/docs/interface.md)
- [Preferences](addons/GDDraw/docs/preferences.md)
- [Tools](addons/GDDraw/docs/tools.md)
- [Gradients](addons/GDDraw/docs/gradients.md)
- [Palettes](addons/GDDraw/docs/palettes.md)
- [Materials](addons/GDDraw/docs/materials.md)
- [Layers](addons/GDDraw/docs/layers.md)
- [2D Drawing](addons/GDDraw/docs/2d-drawing.md)
- [Painting in 3D](addons/GDDraw/docs/3d-painting.md)
- [Saving and Files](addons/GDDraw/docs/saving-and-files.md)
- [Shortcuts](addons/GDDraw/docs/shortcuts.md)
- [Troubleshooting](addons/GDDraw/docs/troubleshooting.md)
- [Known Limitations](addons/GDDraw/docs/known-limitations.md)

Repository-level [`docs`](docs) remain developer and maintainer references. User documentation lives inside `addons/GDDraw/docs` so it is version-matched and included with every installed release.

## Installation

1. Copy the `GDDraw` folder to `res://addons/GDDraw` in your project.
2. Open **Project > Project Settings > Plugins**.
3. Enable **GDDraw**.
4. Open the **GDDraw** bottom panel.

For an Asset Store package, `addons/GDDraw` is the package boundary. Do not include the repository's `docs`, development files, `.godot` cache, generated `.import` files, or user-created content.

## What Is Included

- 2D drawing with brush, eraser, fill, line, rectangle, ellipse, editable Text and Gradient layers, eyedropper, selection, lasso, transforms, crop, scale, mirror, grid, and tile preview tools.
- Palette creation and editing, GPL/HEX/TXT import, RGBA HEX saving, and RGB/RGBA export. A configurable palette folder is scanned on startup and refreshed after file operations.
- PNG new/open/save/save-as workflows plus `Sprite2D` and configurable textured `CSGBox3D`, `CSGSphere3D`, and `CSGCylinder3D` creation.
- Undo/redo and exact dirty-state tracking for independent 2D documents.
- A shared Layers panel with type indicators, multi-selection, bulk actions, nested-group moves, and editable `.gddraw` project files. Pixel tools automatically create paint layers above selected editable tool layers.
- Reorderable panel tabs and horizontal/vertical splits, with independent panel toggles and saved workspace placement. Tools preferences collect Brush, Gradient, and Text defaults.
- Color and Material painting on compatible 3D surfaces. Brush and Eraser strokes can cross compatible texture targets as one undoable action.
- A material library that imports individual images, folders, ZIP packs, and packed textures from `.blend` files. GDDraw suggests channel assignments for review and can link existing Godot materials.
- Material exports that save channel textures and a reusable `.tres`. **Export & Assign** applies the material to the 3D targets listed in the export review.
- Paint-ready CSG shapes and meshes with configurable texture resolution and geometry detail. Import FBX, GLB, glTF, or supported static `.blend` models directly into the 3D view.
- Desktop region capture and image paste on supported desktop platforms. Position, scale, and rotate a pasted image before confirming it.
- 2D, 3D, and linked split views with UV overlays and editor-style 3D navigation.
- Protected session replacement, save/discard/cancel flows, 2D workspace restoration, and editor undo/redo for material or texture assignment.
- A staged stable-release updater in the Help menu with explicit download and Install and Restart consent.

## Quick Start: 2D

1. Open the GDDraw bottom panel and draw on the canvas.
2. Use the Layers panel for non-destructive paint layers and groups. **File > Save Layered Project** preserves the editable stack; **Save As** exports its merged PNG.
3. Use **Godot > Create Sprite2D** to add the current saved image to the edited 2D scene.

The default save folder is `res://gddraw/images`, and it can be changed in Preferences.

## Asset Storage

GDDraw keeps the installed plugin replaceable by separating package files from project-owned content:

- `res://addons/GDDraw/` contains only plugin code, bundled icons and resources, licenses, and notices. Checks, downloads, validation, preferences, and asset workflows never write there; only the explicitly confirmed installation transaction may replace the complete package.
- `res://gddraw/images/` is the default folder for generated and saved PNGs.
- `res://gddraw/brushes/` is reserved for future file-backed brush assets. Current custom brush presets contain parameters only and remain in Godot's project-scoped editor metadata.
- `res://gddraw/fonts/` is the default project-specific custom-font folder. Fonts are discovered in place and are not copied.
- `res://gddraw/palettes/` is the default palette scan/save folder; RGBA `.hex` files are portable, while `collection.json` retains names, drafts, and collection state.
- `res://addons/GDDraw/resources/palettes/` is the bundled starter palette source. Bundled entries save as user copies and can be hidden or restored per project.
- `user://gddraw/updates/downloads/` holds completed update archives and unique `.part` downloads, `staged/` holds validated packages and manifests, and `backups/` holds verified previous plugin packages. These locations are created only after an explicit update action.

These asset folders are lazy: installing or enabling the plugin, initializing the dock, opening Preferences, and scanning missing font or brush folders do not create them. A missing folder is created only immediately before an operation writes there; for example, the first PNG save creates its configured image folder. Existing project metadata always wins over the new defaults, so legacy choices such as `res://gddraw` and `res://fonts` remain unchanged. GDDraw does not migrate, copy, rename, or delete existing user assets.

## Safe Updates

For the repeatable maintainer release checklist and a step-by-step explanation of checking, staging, installation, rollback, restart, and activation, see the [GDDraw Updater Guide](docs/updater-guide.md).

GDDraw performs at most one lightweight HTTPS check per editor session against the latest stable release from the authoritative [ArdonyxApps/GDDraw GitHub repository](https://github.com/ArdonyxApps/GDDraw). Drafts, prereleases, non-semantic tags, branch archives, and releases without exactly one contracted update asset are ignored or rejected. Use **Help > Check for Updates…** to check again manually. If the installed development build is newer than the published release, the manual result says so explicitly instead of calling it up to date.

Manual checks reuse a dock-confined popup for checking, current, ahead-of-release, available, downloading, verifying, ready-to-install, installing, restart-required, and recoverable-failure states. When a newer version is available, a red exclamation badge appears on **Help** and the menu gains an **Update Available - vX.Y.Z...** entry. Automatic checks remain silent unless a safe newer release is available, and never download or install.

**Download Update** is explicit. It accepts only the release asset named `GDDraw-vX.Y.Z.zip`, downloads it over HTTPS to a unique `.part` file, enforces a 64 MiB archive limit, and renames the file only after a complete response. The asset URL must belong to the validated release, and the SHA-256 digest must come from GitHub's authenticated release-asset metadata. TLS and certificate validation remain enabled. GDDraw then inspects the complete ZIP entry list before extraction, confines every package file to `addons/GDDraw/`, rejects traversal, alternate roots, generated content, link-like names, and unexpected native payloads, and requires the tag, asset name, `GDDraw.gd` `PLUGIN_VERSION`, and `plugin.cfg` version to agree. Godot 4.4's ZIP API does not expose external attributes, so a specially encoded symlink that is not apparent from its path cannot be identified directly; exact extraction confinement and the external digest remain the defense at that boundary. The GitHub digest authenticates transport and publication metadata, but it is not maintainer code signing.

Validation only stages files under `user://gddraw/updates/`; it never changes the installed plugin. **Install and Restart** is a separate explicit action. It revalidates the staged bytes and versions, creates and verifies a complete backup, records a transaction, copies and verifies an exact replacement candidate, and uses a two-rename swap inside `res://addons/`. This removes obsolete package files without touching paths outside the GDDraw package. If copying, swapping, installed-file verification, or restart preparation fails, the verified backup is restored. Godot's supported editor restart API is requested only after successful verification. The update is not considered active until the next editor session loads and validates the target version; startup recovery completes that transaction or restores the verified backup. The immediately previous known-good backup is retained.

Checking, downloading, validation, installation, and activation are distinct phases. **Later** after validation leaves the staged package untouched. Canceling or failing a download removes only that operation's `.part` file. GDDraw sends a fixed generic User-Agent and no telemetry, project paths, project names, or user content.

## Create a Textured CSG Shape

1. Use **Godot > Create Textured CSG3D…** and choose **Box**, **Sphere**, or **Cylinder**.
2. Leave **Assign Current Image** enabled to save the visible canvas as a unique RGBA8 PNG in the configured project save folder and assign it through a local-to-scene, nearest-filtered `StandardMaterial3D`. Disable it to create an untextured shape even when the canvas is empty.
3. Choose whether to select the new node and whether to enable the CSG node's native collision support, then select **Create**.

Node creation, ownership, material/texture assignment, collision configuration, and optional selection are one editor undo/redo action. Undo leaves the generated PNG in place as a non-destructive project asset. The canvas, canvas history, dirty state, and any active 3D texture session are not changed. Created textured shapes can be opened through the normal 3D surface picker.

## Quick Start: Paint a 3D Surface Texture

1. Open GDDraw and switch to 3D or Split view.
2. Select a `MeshInstance3D`, a supported CSG shape, or a parent containing one and choose **Use Selected 3D Object**. You can also drag a node from the Scene tree.
3. Choose one surface, the selected hierarchy, or all selected objects. GDDraw previews the compatible targets and asks before creating missing materials or textures. To start from scratch, use **Create CSG…** or **Create Mesh…** in the empty 3D view.
4. Choose **Color** to paint albedo or **Material** to paint material channels together with Brush, Eraser, or Fill. Target Lock restricts painting to the active target.
5. Save Color targets as flattened PNGs or use **Export & Assign** for Material targets, then save the Godot scene to keep the assignment. Use **Save Layered Project** to preserve the editable multi-object session.

Starting a 3D session preserves the independent 2D workspace. Unsaved 2D or 3D changes are guarded by save/discard/cancel prompts.

An active 3D session also survives editor scene-tab changes. GDDraw retains its private mesh snapshot, material, paint cache, and editable PNG when the source scene becomes inactive or is closed, so the model remains visible and paintable. **Scene Transform Link** is greyed out while no live source node is available and becomes usable again if the same source scene returns.

Layered 3D `.gddraw` files keep paint data in the archive while referencing their Godot source scene externally. If the recorded scene is not active when a document is opened, GDDraw can open it, relink compatible saved object paths in the current scene, or open the embedded layers without a 3D preview. A missing source scene is reported before the current workspace is replaced; mesh geometry is never silently duplicated into the layered file.

The 3D preview's lighting, perspective grid, transform gizmo, and transform reset controls affect only GDDraw's private preview. They never modify the source scene, mesh, material, or painted texture. **Scene Transform Link** is one-way from the live source transform into the private preview.

## Controls

- 2D: left drag uses the active tool, mouse wheel zooms, and middle drag pans.
- Shape tools provide **Corner to Corner**, **From Start Point**, and **From Canvas Center** origin modes; hold Shift for constrained lines, squares, and circles.
- 2D zoom starts at 10% and uses the visible 2D viewport to set its maximum, allowing detailed pixel inspection without unbounded zoom.
- 3D: left drag paints with Brush/Eraser or previews and commits Line, Rectangle, and Ellipse tools across compatible UV-connected surface triangles; middle drag orbits, Shift+middle drag pans, and the mouse wheel zooms.
- 3D freelook: hold right mouse and use WASD; Q/E move vertically; Shift/Alt adjust speed.
- Press F to frame the active 3D surface.
- Use **Help > Documentation** and select **Shortcuts** in the left navigation for the complete compact reference.

## Known Limitations

- Overlapping UV shells can make linked 2D-to-3D hover highlight a hidden or rear surface.
- 3D Material painting requires usable UV1 coordinates and a supported opaque `StandardMaterial3D` or an unmodified GDDraw displacement material. Material tools edit coverage shared by all channels.
- Objects or material slots that share an albedo texture and compatible surface settings can share a paint target and layer stack. Different surface settings can give the same texture separate stacks.
- **Create Mesh…** supports `TorusMesh`. `CSGTorus3D` creation is deferred because its generated UV seams can produce unreliable paint hits.
- Unsupported shader materials, texture channels, and multi-material CSG results must be prepared outside GDDraw.
- Spatially distinct mirrored/shared UV pieces can be painted from a ray-selected 3D surface and may display the same pixels on every sharing piece; coincident mappings that cannot be ray-disambiguated are rejected.
- Split mode and Preferences can crowd narrow bottom-panel layouts.
- Active 3D texture sessions lock canvas resizing to protect the source texture.
- PNG export is flattened by design; use `.gddraw` layered projects to preserve editable layers, groups, target bindings, and eraser sources.

See [`docs/feature-backlog.md`](docs/feature-backlog.md) for non-blocking follow-up work and [`docs/architecture.md`](docs/architecture.md) for implementation boundaries.

## Release Packaging

Stable updater releases use this maintainer contract:

1. Update `GDDraw.gd` `PLUGIN_VERSION` to `X.Y.Z`.
2. Update `plugin.cfg` `version` to the same value.
3. Build a ZIP containing `addons/GDDraw/plugin.cfg` at that exact root-relative path. Ship only the `addons/GDDraw` package, including `addons/GDDraw/docs`, and keep source `.gd.uid` files. Exclude generated `.import` sidecars, editor caches, repository-level documentation/development metadata, native binaries, and project-owned `res://gddraw/` content. Do not include material assets or sample presets; each project's material library starts empty.
4. Name the uploaded asset `GDDraw-vX.Y.Z.zip`.
5. Ensure GitHub publishes the asset's `sha256:<64 lowercase hex digits>` digest in the Release API metadata.
6. Create a non-draft, non-prerelease GitHub Release tagged exactly `vX.Y.Z`.
7. Verify that the tag, asset name, `PLUGIN_VERSION`, and `plugin.cfg` version agree.

Development occurs on the active development branch, while maintained lines may use version branches such as `0.2` or `0.3`. Branch names never establish stability and branch/source archives are never updater artifacts. Stable GitHub Releases and their contracted uploaded assets are the only public updater input.

## AI-Assisted Development

AI-assisted development tools were used during implementation, refactoring, documentation, and code review. All changes were directed, reviewed, tested, and approved by the maintainer.

## License

GDDraw is released under the MIT License. See [`LICENSE`](LICENSE) for the full license text.

The bundled icons are derived from Lucide and require Lucide's ISC license notice; see [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).
