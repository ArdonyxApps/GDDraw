# Getting Started

This page covers installation and the shortest paths to a first 2D drawing or 3D texture-painting session.

## Installing the plugin

1. Copy the `GDDraw` folder into `res://addons/GDDraw` in the Godot project.
2. Open **Project > Project Settings > Plugins**.
3. Enable **GDDraw**.
4. Select the **GDDraw** bottom-panel tab.

> **Screenshot placeholder:** Show Godot's Plugins settings with GDDraw enabled and the GDDraw bottom-panel tab visible below the main viewport.

## Create a 2D drawing

1. Open GDDraw. A new 128 × 128 layered document is available by default.
2. Select the Brush tool and draw with the foreground color.
3. Add paint layers or groups from the bottom of the Layers panel.
4. Choose **File > Save Layered Project** to preserve the editable layer stack.
5. Choose **File > Save As** to export the visible result as a flattened PNG.

The default PNG folder is `res://gddraw/images`. The destination can be changed under **Edit > Preferences**.

## Start with a paint-ready 3D primitive

1. Switch GDDraw to **3D** or Split View.
2. Beneath **Use Selected 3D Object**, choose **Create CSG…** or **Create Mesh…**.
3. Choose **Add to current scene** for an open 3D scene, or **Create new scene**. Choose a shape and **Texture resolution**. New textures default to 512 × 512 px.
4. Set **Mesh detail** where available. It adds geometry; the texture resolution controls painting pixels. CSG boxes keep their editable native geometry.
5. Choose **Create**. For a new scene, choose a new `.tscn` save location; GDDraw saves it and opens it in a separate tab. The object has its own material/Albedo PNG and opens for painting with the preview framed. Unsaved drawings receive the normal transition prompt first.
6. Save the Godot scene after adding to an existing scene or making further changes. Save `.gddraw` for editable artwork, and export/assign the painted material when ready.

No existing scene is required: creation defaults to a new scene when there is no edited 3D scene. Canceling the new-scene save chooser creates no files or objects. See [Create a painting primitive](3d-painting.md#create-a-painting-primitive) for scene destinations and saving behavior.

CSG offers Box, Sphere, and Cylinder. Mesh creation offers Box, Capsule, Cylinder, Plane, Prism, Quad, Sphere, and Torus, with detail presets for each. CSG remains procedural; use model tools later for supported static preparation or subdivision. **Godot > Create Textured CSG3D…** retains the separate workflow for assigning the current drawing to a CSG shape.

## Paint your first material

1. Choose Brush and change **Color** to **Material** in the tool options. The Materials panel opens.
2. The library starts empty. Use **+** to create a material, then **Import…** in its dialog to choose texture files, a folder, ZIP, or a packed `.blend` file. You can also drop those sources directly onto the material list.
3. Review the channel assignments. Use suggested matches only after checking them; duplicate maps need an explicit choice. Choose a name and **Create**.
4. Draw on the 2D canvas. A Material layer paints Albedo, Roughness, Metallic, Normal, AO, Height, and Emission together through one coverage mask.
5. Double-click the material tile for quick settings. Adjust tint, scale, offset, or repeat, then **Apply**. Selecting an existing Material layer adjusts that layer; selecting a library material prepares it for upcoming strokes.
6. Save a `.gddraw` layered project for continued editing. Choose **Export Painted Material…** in the Materials menu for textures and a Godot material.

The canvas shows the combined color artwork. The material **Preview** dropdown inspects assigned texture channels; changing this preview does not change which channels are painted. See [Materials](materials.md) for the full workflow.

## Paint a 3D hierarchy

1. Select a `MeshInstance3D`, supported CSG node, or hierarchy root in Godot's Scene dock.
2. Open GDDraw and switch to 3D or Split View.
3. Choose **Godot > Use Selected 3D Object**, or drag the selected Scene node into GDDraw's 3D view.
4. In the import window, check the textures that should participate in the painting session.
5. Confirm creation if a supported surface needs a `StandardMaterial3D` or albedo texture.
6. Select a texture layer and paint on either the 3D model or its 2D texture.
7. Select **Stop Editing** to review and save every changed texture together.

For material painting, select a library material and use Brush, Eraser, or Fill on the same imported targets. Material rows save through **Export & Assign** or **Update & Assign**. Save the Godot scene afterwards to retain its new assignments. The model-tools button in the 3D view explains displacement warnings and offers supported edge-preparation or subdivision actions.

You can also drag models from Godot's FileSystem into the 3D view; external file drops support FBX, GLB, and glTF. Adding a model to the edited scene is undoable.

> **Screenshot placeholder:** Show the 3D hierarchy import window with object names visible, several texture checkboxes selected, and the selection count at the top.

## Choose the right output

- **PNG** stores flattened color/Albedo for one target. It does not contain the other material channels or editable layers.
- **GDDraw layered project (`.gddraw`)** preserves Paint, Material, Text, and Gradient layers, embedded source maps and fonts, groups, placement, adjustments, and 3D target bindings.
- **Material export (`.tres` with textures)** creates a reusable Godot material. Exporting and assigning a material does not replace saving the editable `.gddraw` project or the Godot scene.

See [Saving and Files](saving-and-files.md) for the complete workflow.

## Next steps

- Learn where controls live in [Interface](interface.md).
- Read every drawing mode in [Tools](tools.md).
- Learn layer organization in [Layers](layers.md).
- Import and paint surface detail with [Materials](materials.md).
- Build reusable colors in [Palettes](palettes.md) and editable fills in [Gradients](gradients.md).
- Choose Text and Gradient output defaults under [Preferences](preferences.md).
