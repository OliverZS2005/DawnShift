"""Turns character.glb into character.blend (toon shading, rig, jiggle animations)
and character-rigged.glb (rig + animations for games).  Needs: pip install bpy"""
import os, math, bpy

here = os.path.dirname(os.path.abspath(__file__))
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=os.path.join(here, "character.glb"))

# Skeleton + baked jiggle animations (see jiggle.py).
import sys; sys.path.insert(0, here)
import jiggle
arm, actions = jiggle.add_jiggle()
# Game-ready export with the animations, before the Blender-only toon materials go on.
bpy.ops.export_scene.gltf(filepath=os.path.join(here, "character-rigged.glb"),
                          export_format="GLB", export_animation_mode="ACTIONS")


def toon(m):
    """Cel shading: light is cut into flat bands (shadow, base, highlight)."""
    base = tuple(m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value)
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial"); out.location = (600, 0)
    diff = nt.nodes.new("ShaderNodeBsdfDiffuse"); diff.location = (-400, 0)
    rgb = nt.nodes.new("ShaderNodeShaderToRGB"); rgb.location = (-200, 0)
    ramp = nt.nodes.new("ShaderNodeValToRGB"); ramp.location = (0, 0)
    emit = nt.nodes.new("ShaderNodeEmission"); emit.location = (350, 0)
    diff.inputs["Color"].default_value = (1, 1, 1, 1)
    cr = ramp.color_ramp
    cr.interpolation = "CONSTANT"
    shade = lambda k: (base[0] * k, base[1] * k, base[2] * k, 1)
    hi = tuple(min(1, c * 1.12 + 0.03) for c in base[:3]) + (1,)
    cr.elements[0].position, cr.elements[0].color = 0.0, shade(0.55)
    cr.elements[1].position, cr.elements[1].color = 0.45, base
    e = cr.elements.new(0.93); e.color = hi
    nt.links.new(diff.outputs[0], rgb.inputs[0])
    nt.links.new(rgb.outputs["Color"], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], emit.inputs["Color"])
    nt.links.new(emit.outputs[0], out.inputs["Surface"])
    m.diffuse_color = base


def flat_ink(m):
    """Outline, eyes, mouth and hair: flat black that light doesn't change."""
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    emit = nt.nodes.new("ShaderNodeEmission")
    emit.inputs["Color"].default_value = (0.012, 0.01, 0.009, 1)
    nt.links.new(emit.outputs[0], out.inputs["Surface"])
    m.diffuse_color = (0.012, 0.01, 0.009, 1)


done = set()
for ob in bpy.context.scene.objects:
    if ob.type != "MESH":
        continue
    for m in ob.data.materials:
        m.use_backface_culling = True          # makes the inverted-hull outline work
        if hasattr(m, "use_backface_culling_shadow"):
            m.use_backface_culling_shadow = True
        if m.name in done:
            continue
        done.add(m.name)
        (toon if m.name in ("skin", "shirt") else flat_ink)(m)
    if ob.name.endswith("_outline"):
        ob.visible_shadow = False

scene = bpy.context.scene
for engine in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT"):
    try:
        scene.render.engine = engine
        break
    except TypeError:
        pass
scene.view_settings.view_transform = "Standard"  # keep the flat cartoon colours exact

# Viewport: solid mode with material colours and backface culling, so the outline shows.
for scr in bpy.data.screens:
    for area in scr.areas:
        if area.type == "VIEW_3D":
            sh = area.spaces[0].shading
            sh.type = "MATERIAL"               # open in Material Preview: toon look shows
            sh.use_scene_lights = True
            sh.use_scene_world = True
            sh.color_type = "MATERIAL"
            sh.show_backface_culling = True

# Camera and light, front view (Blender is Z-up; the model faces -Y after import).
cam = bpy.data.objects.new("Camera", bpy.data.cameras.new("Camera"))
bpy.context.scene.collection.objects.link(cam)
cam.location = (0, -2.9, 0.62)
cam.rotation_euler = (math.radians(86), 0, 0)
cam.data.lens = 60
bpy.context.scene.camera = cam
sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
bpy.context.scene.collection.objects.link(sun)
sun.rotation_euler = (math.radians(50), math.radians(10), math.radians(30))
sun.data.energy = 2.2
world = bpy.data.worlds.new("World")
world.color = (0.9, 0.85, 0.75)
world.use_nodes = True
world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.9, 0.85, 0.75, 1)
world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.6
bpy.context.scene.world = world

scene.render.resolution_x, scene.render.resolution_y = 900, 1100
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(here, "character.blend"), compress=True)
print("saved", [o.name for o in bpy.context.scene.objects])
