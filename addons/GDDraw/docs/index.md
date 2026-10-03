# Welcome to GDDraw

GDDraw 0.5.0 is a Godot editor plugin for layered 2D artwork and multi-object texture painting. This development build adds [Material coverage painting](materials.md) for 2D documents and compatible imported 3D surfaces.

> **Screenshot placeholder:** Add a wide overview of GDDraw in Split View. Show a layered texture in the 2D canvas, the painted model in the 3D preview, and the Layers panel with a small hierarchy expanded.

## What you can create

- Layered 2D drawings with paint, editable Text, and editable Gradient layers, nested groups, and non-destructive project files.
- Reusable color palettes with standard HEX saving and RGB/RGBA export.
- PNG sprites and texture assets stored directly in the Godot project.
- Albedo texture edits painted directly on supported `MeshInstance3D` and CSG surfaces.
- Coordinated 3D painting sessions containing several objects, materials, and textures from one Scene hierarchy.
- Textured `Sprite2D` and supported CSG nodes created through editor-aware workflows with undo and redo.

## Start here

See [What's New](whats-new.md) for the latest changes and highlights from earlier releases.

New users should begin with [Getting Started](getting-started.md), then read [Interface](interface.md) and [Tools](tools.md).

For layered artwork, continue with [Layers](layers.md), [Gradients](gradients.md),
and [Palettes](palettes.md). For continuous painting across model textures, see
[Painting in 3D](3d-painting.md). Arrange tabs and splits using [Interface](interface.md).

## Compatibility

GDDraw supports Godot 4.4 and later and is tested through Godot 4.7. It requires a desktop editor build. Native clipboard and file-dialog details can vary by operating system.

## Documentation conventions

- Menu paths appear as **File > Save Layered Project**.
- Keyboard shortcuts appear as `Ctrl+S`.
- Godot node and resource types appear as `MeshInstance3D` or `StandardMaterial3D`.
- A note beginning with **Screenshot placeholder** describes an image that can be added during the documentation polishing pass.

> **Note:** This manual is installed with GDDraw. It describes the same plugin version you are currently running and remains available offline.
