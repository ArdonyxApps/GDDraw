# Interface

GDDraw follows Godot's compact editor layout: menus and contextual options at the top, tools on the left, the drawing workspace in the center, and Layers on the right.

> **Screenshot placeholder:** Add a numbered interface overview. Label the menu bar, tool options, tool rail, 2D canvas, 3D preview, status bar, Layers panel, and 2D and 3D rail buttons.

## Menu bar

### File

Creates, opens, saves, exports, and closes drawing sessions. During a 3D hierarchy session, **Save** and **Stop Editing** use a combined review for changed Color and Material targets. Layered-project saving preserves editable artwork independently of exported textures/materials.

### Edit

Contains undo, redo, clipboard commands, clear, and Preferences. See [Preferences](preferences.md) for Tools, View, and Files defaults.

### Image

Scales the current document, resizes its canvas, crops to a rectangle, or trims transparent bounds. Imported 3D texture targets protect their texture dimensions while the 3D session is active.

### Select

Contains selection creation, transformation, clipboard, crop, commit, and cancellation commands.

### Tool

Provides brush presets and settings that complement the contextual options bar.

### View

Controls the 2D, 3D, and Split View layout, workspace panel visibility, panel layout reset, grids, UV overlays, linked hover, tile preview, Navigator, mirroring, and zoom. **Show displacement (preview only)** changes viewport display without changing saved material settings.

### Godot

Starts a 3D session from selected Scene nodes and creates Godot nodes from the current image.

### Help

Opens the searchable documentation reader, update checks, and About information. Shortcuts and Known Limitations are pages in the reader's left navigation.

The documentation sidebar has expandable pages and subsections. Click a page name for its overview, or expand its arrow and choose a topic to jump to that heading. **Tools** includes individual tools and nested Selection topics such as desktop capture and the image clipboard. Filtering reveals matching subsection titles and their ancestors; clearing it restores your collapsed branches. Back/Forward retain section destinations, and the breadcrumb shows the full topic path.

## Tool options bar

The row below the menus changes with the selected tool. Shared foreground and background colors remain available for tools that use color. Numeric fields display their unit, such as `px`, `%`, or degrees.

Brush, Eraser, and Fill offer **Color / Material** buttons, with the active mode highlighted. Material mode adds **Strength** for coverage; the selected material supplies the surface channels. The Materials panel opens when choosing Material mode or a library material. Brush and Eraser also offer **Pixel / AA** buttons for crisp or smooth edges; AA exposes Hardness for brush softness.

## Tool rail

The left rail selects Brush, Eraser, Paint Bucket, Gradient, Shapes, Text, Eyedropper, and Selection. Shape and Selection each expose related subtools in the options bar. Gradient keeps Linear/Radial and Reverse there; output defaults live in Tools preferences, stop opacity in the Gradient panel, and layer opacity in Layers.

See [Tools](tools.md) for every option and interaction.

## Drawing workspace

The **2D** and **3D** buttons above Layers toggle the image canvas and the isolated model preview. Each view reopens where you last docked it. You can keep both views visible in separate splits or switch between them as tabs in one group.

Use **View > 2D Mode** or **3D Mode** to show one view. **Split Horizontal** places both views side by side, and **Split Vertical** stacks them. You can also drag their tabs to arrange the workspace yourself.

When linked hover is enabled, pointing at a usable UV area in one view highlights its corresponding location in the other.

## 2D Navigator and scrollbars

When the image extends beyond the visible area, hover near the canvas edges to reveal horizontal or vertical scrollbars. Enable **View > Navigator** to show a small overview with a rectangle representing the visible portion of the image. Drag inside the Navigator to move the viewport.

## Layers panel

The Layers panel can be shown or hidden under **View > Layers Panel**. Its toolbar controls the selected layer's opacity and lock, filters the hierarchy, and optionally enables Scene Sync for a 3D session.

## Dock panels and placement

The icons below Layers toggle [Palettes](palettes.md) and [Materials](materials.md). The canvas, preview, and tool panels share the same tab groups. Drag a tab along its strip to reorder it, onto another strip to move it into that group, or near a group's edge to split the workspace. You can also use the group's three-dot menu to move or close a tab or collapse the whole group.

Drag split dividers to resize panels. GDDraw saves tab placement, visibility, and split sizes with the project. When tabs overflow, use the arrow buttons or the Left/Right and Home/End keys with the tab strip focused. Each open panel stays highlighted on the rail. **View > Reset Panel Layout** restores the 2D canvas in the center and the tool tabs on the right.

The [Gradient](gradients.md) helper is available when its tool or an editable Gradient layer is selected. Select the tool or begin a gradient gesture to reveal the helper. Enable **Preferences > Tools > Gradients > Always show Gradient panel button** to keep its rail button available at all times and persist its placement. Its rail button stays highlighted whenever the panel is open, including when a different tab is active.

## Materials panel

Use **+** to create or import a material, search to filter its tiles, and **⋮** for library actions and display options. A single click selects the next painting material; double-click or the gear opens quick settings. An adjusted tile's gear badge opens those same settings. Right-click provides quick adjustments, full editing, copies, re-import, location, and removal actions.

Quick settings place **Material Name** above the preview, then tint and placement controls below it, with **Edit Material…**, **Cancel**, and **Apply** at the bottom. The shared **Preview** dropdown in quick settings and material authoring lists only assigned image channels. Zoom and pan inspect the source without moving the texture placement. See [Materials](materials.md).

## Model tools and status

Before starting a 3D session, the empty-state card provides **Use Selected 3D Object**, followed by **Create CSG…** and **Create Mesh…**. Creation opens a shared shape/resolution/detail dialog, adds a paint-ready object to the edited 3D scene, and opens it in the viewport. See [Painting in 3D](3d-painting.md).

The pencil/ruler button in the 3D view opens **Model tools and status** for the current GDDraw object. It contains preparation/subdivision actions, the current surface's displacement action, and explanatory notes. Its colored dot highlights warnings or failures; unavailable actions remain visible with an explanation.

Click the Materials panel's status dot or message to open the same menu. The target is the current object in GDDraw, so changing Godot's Scene selection does not redirect preparation. Save scene changes after preparing geometry or assigning an exported material.

## Status bar

The bottom status line reports actions, validation failures, save progress, and 3D target information. Hover longer messages when the available width clips them.

The Materials footer shows brush-loading text and progress, or the current object's status. Blue indicates work in progress, amber a warning, and red a failure; accompanying text explains the state. A neutral ready state does not mean that a coarse mesh has enough geometry for every displacement detail.
