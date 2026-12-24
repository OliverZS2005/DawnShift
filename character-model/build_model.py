"""Builds the blue-shirt character from the concept art as a 3D model.

The thick black outline from the drawing is kept with an "inverted hull":
each coloured part gets a slightly larger black copy with its faces turned
inside out, so only its back shows and it reads as an outline in any glTF
viewer or game engine (back-face culling must be on, which is the glTF default).

Run:  python3 build_model.py   ->  writes character.glb and character.obj
Needs: pip install trimesh numpy
"""
import numpy as np
import trimesh
from trimesh.visual.material import PBRMaterial
from trimesh.visual import TextureVisuals

OUTLINE = 0.022          # outline thickness (model is ~1.2 units tall)
SKIN = [222, 173, 106, 255]
SHIRT = [62, 124, 222, 255]
INK = [24, 22, 20, 255]


def mat(name, rgba):
    return PBRMaterial(name=name, baseColorFactor=rgba, metallicFactor=0.0,
                       roughnessFactor=1.0, doubleSided=False)


def paint(mesh, material):
    mesh.merge_vertices()
    _ = mesh.vertex_normals  # cache smooth normals so they are exported
    mesh.visual = TextureVisuals(material=material)
    return mesh


def hull(mesh, thickness=OUTLINE):
    """Inside-out, pushed-out black copy of a mesh: the outline."""
    m = mesh.copy()
    m.merge_vertices()
    m.vertices = m.vertices + m.vertex_normals * thickness
    m.invert()
    return paint(m, mat("outline", INK))


def ellipsoid(radii, subdiv=4):
    m = trimesh.creation.icosphere(subdivisions=subdiv)
    m.apply_scale(radii)
    return m


def place(m, pos=(0, 0, 0), rot=(0, 0, 0)):
    R = trimesh.transformations.euler_matrix(*np.radians(rot), axes="sxyz")
    R[:3, 3] = pos
    m.apply_transform(R)
    return m


def tube(points, radius, sides=16):
    """A round tube along a polyline (for the curly antenna)."""
    pts = np.asarray(points, float)
    rings, n = [], len(pts)
    t0 = pts[1] - pts[0]
    t0 /= np.linalg.norm(t0)
    prev_normal = np.eye(3)[np.argmin(np.abs(t0))]  # axis least along the tube
    for i in range(n):
        t = pts[min(i + 1, n - 1)] - pts[max(i - 1, 0)]
        t /= np.linalg.norm(t)
        nrm = prev_normal - t * np.dot(prev_normal, t)
        nrm /= np.linalg.norm(nrm)
        prev_normal = nrm
        b = np.cross(t, nrm)
        a = np.linspace(0, 2 * np.pi, sides, endpoint=False)
        rings.append(pts[i] + radius * (np.outer(np.cos(a), nrm) + np.outer(np.sin(a), b)))
    verts = np.vstack(rings)
    faces = []
    for i in range(n - 1):
        for j in range(sides):
            a0, a1 = i * sides + j, i * sides + (j + 1) % sides
            b0, b1 = a0 + sides, a1 + sides
            faces += [[a0, a1, b0], [a1, b1, b0]]
    body = trimesh.Trimesh(verts, faces, process=False)
    caps = [place(trimesh.creation.icosphere(2, radius=radius), p) for p in (pts[0], pts[-1])]
    return trimesh.util.concatenate([body] + caps)


def build():
    skin, shirt, ink = mat("skin", SKIN), mat("shirt", SHIRT), mat("ink", INK)
    parts = {}

    # Body: rounded column standing on the ground (y = 0 is the floor).
    r = 0.205
    body = trimesh.creation.capsule(height=0.17, radius=r, count=[32, 32])
    body.apply_transform(trimesh.transformations.rotation_matrix(np.pi / 2, [1, 0, 0]))
    body.apply_scale([1.0, 1.0, 0.88])
    place(body, (0, r + 0.085, 0))
    parts["body"] = paint(body, shirt)

    # Head: a big round ball sitting on the body.
    head = place(ellipsoid([0.225, 0.215, 0.215]), (0, 0.78, 0))
    parts["head"] = paint(head, skin)

    # Hands: floating ovals beside the body, like the drawing (no arms).
    parts["hand_left"] = paint(place(ellipsoid([0.055, 0.1, 0.05], 3), (-0.33, 0.2, 0.04), (0, 0, -14)), skin)
    parts["hand_right"] = paint(place(ellipsoid([0.055, 0.1, 0.05], 3), (0.33, 0.24, 0.04), (0, 0, 22)), skin)

    # Face: two dot eyes and a little dash mouth on the front of the head.
    hc, hr = np.array([0, 0.78, 0]), 0.215

    def on_head(x, y, depth=0.006):
        z = np.sqrt(max(hr ** 2 - x ** 2 - (y - hc[1]) ** 2, 0)) - depth
        return np.array([x, y, z])

    for side, x in (("left", -0.145), ("right", 0.145)):
        eye = ellipsoid([0.03, 0.034, 0.02], 3)
        p = on_head(x, 0.765)
        yaw = np.degrees(np.arctan2(p[0], p[2]))
        parts[f"eye_{side}"] = paint(place(eye, p, (0, yaw, 0)), ink)

    mouth_pts = [on_head(x, 0.762 + 0.004 * np.cos(x * 30), 0.002) for x in np.linspace(-0.075, 0.075, 14)]
    parts["mouth"] = paint(tube(mouth_pts, 0.024, 12), ink)

    # Antenna: the curly squiggle on top of the head.
    s = np.linspace(0, 1, 60)
    ant = np.stack([0.038 * np.sin(s * 3.4 * np.pi) - 0.015 * s,
                    0.97 + 0.22 * s,
                    0.03 * np.cos(s * 3.4 * np.pi) - 0.03], axis=1)
    parts["antenna"] = paint(tube(ant, 0.024), ink)

    scene = trimesh.Scene()
    for name, m in parts.items():
        scene.add_geometry(m, node_name=name, geom_name=name)
        if name in ("body", "head", "hand_left", "hand_right"):
            scene.add_geometry(hull(m), node_name=name + "_outline", geom_name=name + "_outline")
    return scene


if __name__ == "__main__":
    import os
    here = os.path.dirname(os.path.abspath(__file__))
    scene = build()
    scene.export(os.path.join(here, "character.glb"))
    scene.export(os.path.join(here, "character.obj"))
    print("faces:", sum(len(g.faces) for g in scene.geometry.values()))
