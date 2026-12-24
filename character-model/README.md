# Blue shirt character 3D model

A 3D version of the hand-drawn concept art: round head, blue shirt body,
floating hands, dot eyes, dash mouth and curly antenna.

- `character.glb`: the model (use this one in Blender, Unity, Godot, three.js...)
- `character.obj` + `material.mtl`: same model as OBJ
- `index.html`: viewer (serve the folder, e.g. `python3 -m http.server`, and open it)
- `build_model.py`: rebuilds the model (`pip install trimesh numpy`)

The thick black outline is kept with an inverted hull: each coloured part
(`body`, `head`, `hand_left`, `hand_right`) has a black `*_outline` copy that is
slightly bigger and turned inside out. Keep back-face culling on (the glTF
default) and the outline shows around the silhouette from every angle. The
model is about 1.2 units tall and stands on y = 0, facing +Z.

## Blender file

- `character.blend`: the model as a Blender file (made by `make_blend.py`, `pip install bpy`).
  Backface culling is on in its materials and viewport, so the outline shows.
- `download-page/`: a small page that saves the .blend (zipped, because the
  Claude app only saves certain file types) from inside the Claude app.
