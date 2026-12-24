"""Jiggle physics for the character, baked into looping animations.

A skeleton is added (root > body > head > hair1..hair4) and the parts are
attached to it. Then damped springs are simulated in plain Python and the
result is keyed on the bones, so the jiggle plays in Blender and exports to
game engines (glTF/FBX) as ordinary animations:

  Idle  (2 s)    breathing; the head and hair settle and sway a little
  Hop   (0.8 s)  hops in place: stretch going up, squash on landing,
                 the head sinks into the body and the hair whips
  Shake (1.2 s)  shakes its head no; the head lags and the hair flops sideways

Each loop is taken from the end of a long simulation, so it repeats without a jump.
Tune the springs in SPRINGS below and run make_blend.py again.
"""
import math
import bpy
from mathutils import Vector

FPS = 30
SUB = 8                      # simulation steps per frame
HEAD_Z, HAIR_BASE, HAIR_LEN = 0.78, 0.97, 0.22

# stiffness k (1/s^2) and damping c (1/s) of each spring
SPRINGS = {
    "squash": (320, 7),      # body squash and stretch
    "head": (380, 9),        # head bobbing into the body
    "head_turn": (260, 10),  # head lagging behind a turn
    "hair": [(150, 3.0), (120, 2.6), (95, 2.2), (75, 1.9)],  # base to tip
}


def hair_point(s):
    """Centre line of the hair (same curve as build_model.py), in Blender axes."""
    a = s * 3.4 * math.pi
    x = 0.038 * math.sin(a) - 0.015 * s
    y_gltf = HAIR_BASE + HAIR_LEN * s
    z_gltf = 0.03 * math.cos(a) - 0.03
    return Vector((x, -z_gltf, y_gltf))       # glTF Y-up -> Blender Z-up


class Spring:
    def __init__(self, k, c):
        self.k, self.c, self.x, self.v = k, c, 0.0, 0.0

    def step(self, dt, force=0.0, target=0.0):
        a = -self.k * (self.x - target) - self.c * self.v + force
        self.v += a * dt
        self.x += self.v * dt
        return self.x


# ---------------------------------------------------------------- the rig
def build_rig():
    objs = {o.name: o for o in bpy.context.scene.objects}
    arm_data = bpy.data.armatures.new("Rig")
    arm = bpy.data.objects.new("Rig", arm_data)
    bpy.context.scene.collection.objects.link(arm)
    arm.show_in_front = True
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="EDIT")
    eb = arm_data.edit_bones

    def bone(name, head, tail, parent=None, inherit_scale="FULL"):
        b = eb.new(name)
        b.head, b.tail, b.roll = head, tail, 0.0
        if parent:
            b.parent = eb[parent]
            b.use_connect = (b.head - eb[parent].tail).length < 1e-4
        b.inherit_scale = inherit_scale
        return b

    bone("root", (0, 0, 0), (0, 0, 0.12))
    bone("body", (0, 0, 0), (0, 0, 0.56), "root")
    bone("head", (0, 0, 0.56), (0, 0, HAIR_BASE), "body", inherit_scale="NONE")
    prev = "head"
    for i in range(4):
        bone(f"hair{i + 1}", hair_point(i / 4), hair_point((i + 1) / 4), prev)
        prev = f"hair{i + 1}"
    eb["root"].use_deform = eb["body"].use_deform = False
    bpy.ops.object.mode_set(mode="OBJECT")

    for pb in arm.pose.bones:
        pb.rotation_mode = "XYZ"

    # Rigid parts follow one bone each.
    parts = {"body": "body", "body_outline": "body", "head": "head", "head_outline": "head",
             "eye_left": "head", "eye_right": "head", "mouth": "head"}
    bpy.context.view_layer.update()
    for name, bname in parts.items():
        ob = objs[name]
        mw = ob.matrix_world.copy()
        ob.parent, ob.parent_type, ob.parent_bone = arm, "BONE", bname
        bpy.context.view_layer.update()
        ob.matrix_world = mw

    # The hair bends: skin it to the hair bones by height.
    hair = objs["antenna"]
    hair.name = hair.data.name = "hair"
    groups = {n: hair.vertex_groups.new(name=n) for n in ["head", "hair1", "hair2", "hair3", "hair4"]}
    for v in hair.data.vertices:
        s = (v.co.z - HAIR_BASE) / HAIR_LEN * 4      # 0..4 along the chain
        if s <= 0:
            groups["head"].add([v.index], 1.0, "REPLACE")
            continue
        # overlapping "hat" weights centred on each bone, for a smooth bend
        w = [max(0.0, 1.0 - abs(s - (j + 0.5))) for j in range(4)]
        w[0] = w[0] if s >= 0.5 else 1.0
        w[3] = w[3] if s <= 3.5 else 1.0
        tot = sum(w)
        for j in range(4):
            if w[j] > 0:
                groups[f"hair{j + 1}"].add([v.index], w[j] / tot, "REPLACE")
    hair.parent = arm
    hair.modifiers.new("Rig", "ARMATURE").object = arm
    return arm


# ---------------------------------------------------------- the simulation
def simulate(length, drive, cycles=6):
    """Run the springs for `cycles` loops; return the poses of the last loop.

    drive(t) -> dict with root_z, yaw (body turn), breath/stretch (squash
    targets), sway (hair push) and air (True while off the ground).
    """
    sq = Spring(*SPRINGS["squash"])
    hd = Spring(*SPRINGS["head"])
    turn = Spring(*SPRINGS["head_turn"])
    flop = [Spring(*kc) for kc in SPRINGS["hair"]]     # forward/back
    side = [Spring(*kc) for kc in SPRINGS["hair"]]     # left/right
    frames = round(length * FPS)
    dt = 1.0 / (FPS * SUB)
    out, prev_yaw_v, prev_yaw, prev_air = [], 0.0, None, False
    total = frames * cycles
    for f in range(total + 1):
        for sub in range(SUB):
            t = (f * SUB + sub) * dt
            d = drive(t % length, dt)
            yaw = d["yaw"]
            yaw_v = 0.0 if prev_yaw is None else (yaw - prev_yaw) / dt
            yaw_a = (yaw_v - prev_yaw_v) / dt if prev_yaw is not None else 0.0
            prev_yaw, prev_yaw_v = yaw, yaw_v
            air = d.get("air", False)
            ev = [] if air == prev_air else ["takeoff" if air else "land"]
            prev_air = air
            for ev in ev:
                if ev == "land":
                    sq.v -= 5.5; hd.v -= 0.5
                    for i, s in enumerate(flop): s.v += 2.5 + 1.2 * i
                elif ev == "takeoff":
                    sq.v += 3.2; hd.v -= 0.3
                    for i, s in enumerate(flop): s.v -= 1.5 + 0.7 * i
            sq_prev_v = sq.v
            sq.step(dt, target=d.get("breath", 0.0) + d.get("stretch", 0.0))
            sq.x = max(-0.35, min(0.35, sq.x))
            sq_a = (sq.v - sq_prev_v) / dt
            hd_prev_v = hd.v
            hd.step(dt, force=-sq_a * 0.56 * 0.25)    # head lags the top of the body
            hd_a = (hd.v - hd_prev_v) / dt
            turn.step(dt, force=-yaw_a * 0.7)
            for i in range(4):
                flop[i].step(dt, force=-hd_a * (0.5 + 0.25 * i) - d.get("sway", 0.0) * 400)
                flop[i].x = max(-0.7, min(0.7, flop[i].x))
                side[i].step(dt, force=-yaw_a * (0.35 + 0.15 * i))
        if f >= total - frames:
            out.append(dict(root_z=d["root_z"], yaw=yaw, squash=sq.x, head=hd.x, turn=turn.x,
                            flop=[s.x for s in flop], side=[s.x for s in side]))
    return out


def drive_idle(t, dt):
    p = 2 * math.pi * t / 2.0
    return dict(root_z=0.0, yaw=0.0, breath=0.035 * math.sin(p), sway=0.012 * math.sin(p + 1.2))


HOP_T, HOP_AIR, HOP_H = 0.8, 0.7, 0.22


def drive_hop(t, dt):
    p = t / HOP_T
    air = p < HOP_AIR
    q = p / HOP_AIR
    z = HOP_H * 4 * q * (1 - q) if air else 0.0
    stretch = 0.06 if p < HOP_AIR * 0.45 else 0.0
    return dict(root_z=z, yaw=0.0, stretch=stretch, air=air)


def drive_shake(t, dt):
    # three quick "no" shakes, easing in and out over the loop
    env = math.sin(math.pi * t / 1.2) ** 2
    return dict(root_z=0.0, yaw=0.5 * env * math.sin(2 * math.pi * t / 0.4))


# ------------------------------------------------------------------ baking
def bake(arm, name, poses):
    act = bpy.data.actions.new(name)
    act.use_fake_user = True
    if not arm.animation_data:
        arm.animation_data_create()
    arm.animation_data.action = act
    pb = arm.pose.bones
    for i, p in enumerate(poses):
        f = i + 1
        pb["root"].location = (0, p["root_z"], 0)           # bone Y = up
        pb["body"].rotation_euler = (0, p["yaw"], 0)        # turn about the bone's length
        s = 1 + p["squash"]
        pb["body"].scale = (1 / math.sqrt(s), s, 1 / math.sqrt(s))
        pb["head"].location = (0, p["head"], 0)
        pb["head"].rotation_euler = (0.25 * p["head"], p["turn"], 0)
        for j in range(4):
            pb[f"hair{j + 1}"].rotation_euler = (p["flop"][j], 0, p["side"][j])
        for b in pb:
            for path in ("location", "rotation_euler", "scale"):
                b.keyframe_insert(path, frame=f)
    for fc in getattr(act, "fcurves", []):
        for k in fc.keyframe_points:
            k.interpolation = "LINEAR"
    return act


def add_jiggle():
    arm = build_rig()
    acts = {
        "Idle": bake(arm, "Idle", simulate(2.0, drive_idle)),
        "Shake": bake(arm, "Shake", simulate(1.2, drive_shake)),
        "Hop": bake(arm, "Hop", simulate(HOP_T, drive_hop)),
    }
    arm.animation_data.action = acts["Hop"]
    scene = bpy.context.scene
    scene.render.fps = FPS
    scene.frame_start, scene.frame_end = 1, round(HOP_T * FPS)
    for pb in arm.pose.bones:
        pb.location, pb.rotation_euler, pb.scale = (0, 0, 0), (0, 0, 0), (1, 1, 1)
    return arm, acts
