# Blue shirt character 3D model

A 3D version of the hand-drawn concept art: round head, blue shirt body,
dot eyes, dash mouth and a thin curly hair. No hands (the game adds its own).

- `character.glb`: the model (use this one in Blender, Unity, Godot, three.js...)
- `character.obj` + `material.mtl`: same model as OBJ
- `index.html`: viewer (serve the folder, e.g. `python3 -m http.server`, and open it)
- `build_model.py`: rebuilds the model (`pip install trimesh numpy`)

The thick black outline is kept with an inverted hull: each coloured part
(`body`, `head`) has a black `*_outline` copy that is
slightly bigger and turned inside out. Keep back-face culling on (the glTF
default) and the outline shows around the silhouette from every angle. The
model is about 1.2 units tall and stands on y = 0, facing +Z.

## Blender file

- `character.blend`: the model as a Blender file (made by `make_blend.py`, `pip install bpy`).
  Toon (cel) shading for EEVEE: Diffuse -> Shader to RGB -> constant Color Ramp.
  Backface culling is on in its materials and viewport, so the outline shows.
- `download-page/`: a small page that saves the .blend (zipped, because the
  Claude app only saves certain file types) from inside the Claude app.

## Jiggle physics

`jiggle.py` (run through `make_blend.py`) adds a skeleton (`root` > `body` >
`head` > `hair1`-`hair4`) and simulates damped springs, baked into three looping
animations: **Idle** (2 s), **Hop** (0.8 s, squash and stretch, head bob, hair
whip) and **Shake** (1.2 s, head lag, hair flops sideways). They are plain
keyframes, so they play in Blender and export to game engines.
`character-rigged.glb` is the rigged, animated model for games. Tune the
springs in `SPRINGS` at the top of `jiggle.py`.
