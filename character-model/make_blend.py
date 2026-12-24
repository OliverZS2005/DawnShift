"""Turns character.glb into character.blend.  Needs: pip install bpy"""
import os, math, bpy

here = os.path.dirname(os.path.abspath(__file__))
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=os.path.join(here, "character.glb"))

for ob in bpy.context.scene.objects:
    if ob.type != "MESH":
        continue
    bpy.context.view_layer.objects.active = ob
    for m in ob.data.materials:
        m.use_backface_culling = True          # makes the inverted-hull outline work
        if hasattr(m, "use_backface_culling_shadow"):
            m.use_backface_culling_shadow = True
    if ob.name.endswith("_outline"):
        ob.visible_shadow = False

# Viewport: solid mode with material colours and backface culling, so the outline shows.
for scr in bpy.data.screens:
    for area in scr.areas:
        if area.type == "VIEW_3D":
            sh = area.spaces[0].shading
            sh.color_type = "MATERIAL"
            sh.show_backface_culling = True

# Camera and light, front view (Blender is Z-up; the model faces -Y after import).
cam = bpy.data.objects.new("Camera", bpy.data.cameras.new("Camera"))
bpy.context.scene.collection.objects.link(cam)
cam.location = (0, -3.6, 0.8)
cam.rotation_euler = (math.radians(86), 0, 0)
cam.data.lens = 60
bpy.context.scene.camera = cam
sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
bpy.context.scene.collection.objects.link(sun)
sun.rotation_euler = (math.radians(50), math.radians(10), math.radians(30))
sun.data.energy = 3
world = bpy.data.worlds.new("World")
world.color = (0.9, 0.85, 0.75)
bpy.context.scene.world = world

bpy.ops.wm.save_as_mainfile(filepath=os.path.join(here, "character.blend"), compress=True)
print("saved", [o.name for o in bpy.context.scene.objects])
