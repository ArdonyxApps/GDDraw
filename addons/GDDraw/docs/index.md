# Welcome to GDDraw

GDDraw 0.5.0 is a Godot editor plugin for layered 2D artwork and multi-object texture painting. Paint colors or [complete materials](materials.md) on a flat canvas and compatible imported 3D surfaces, then save editable projects or export Godot-ready assets.

> **Screenshot placeholder:** Add a wide overview of GDDraw in Split View. Show a layered texture in the 2D canvas, the painted model in the 3D preview, and the Layers panel with a small hierarchy expanded.

## What you can create

- Layered 2D drawings with Paint, Material, editable Text, and editable Gradient layers, nested groups, and editable project files.
- Reusable color palettes with standard HEX saving and RGB/RGBA export.
- PNG sprites and texture assets stored directly in the Godot project.
- Color texture edits and seven-channel material painting, including self-lit Emission, on supported `MeshInstance3D` and CSG surfaces.
- Reusable Godot materials with Albedo, Roughness, Metallic, Normal, AO, Height, and Emission textures, optional parallax, and supported vertex displacement.
- Coordinated 3D painting sessions containing several objects, materials, and textures from one Scene hierarchy.
- Textured `Sprite2D` and supported CSG nodes created through editor-aware workflows with undo and redo.

## Start here

See [What's New](whats-new.md) for the latest changes and highlights from earlier releases.

New users should begin with [Getting Started](getting-started.md), then read [Interface](interface.md) and [Tools](tools.md).

For layered artwork, continue with [Layers](layers.md), [Gradients](gradients.md), and [Palettes](palettes.md). Start with [Materials](materials.md) to import a texture set, paint coverage, adjust its appearance, and export a material. For continuous painting across model textures, see [Painting in 3D](3d-painting.md). Arrange tabs and splits using [Interface](interface.md).

## Finding a topic

Click a page name in the left navigation to open its overview. Expand the arrow beside a page to browse its sections; for example, **Tools > Selection > Capture a desktop region** opens the desktop snipping instructions directly. Subsections start collapsed and expand further where a topic has its own sections.

**Filter documentation** searches page names and subsection titles, reveals matching branches, and keeps their parents visible. Clearing the filter restores the previous collapsed state. The breadcrumb identifies the current topic, and Back/Forward revisit pages and sections. Links to a specific section also jump directly to that heading.

## Compatibility

GDDraw supports Godot 4.4 and later and is tested through Godot 4.7. It requires a desktop editor build. Native clipboard and file-dialog details can vary by operating system.

## Documentation conventions

- Menu paths appear as **File > Save Layered Project**.
- Keyboard shortcuts appear as `Ctrl+S`.
- Godot node and resource types appear as `MeshInstance3D` or `StandardMaterial3D`.
- A note beginning with **Screenshot placeholder** describes an image that can be added during the documentation polishing pass.

> **Note:** This manual is installed with GDDraw. It describes the same plugin version you are currently running and remains available offline.
