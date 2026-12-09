"""Builds the Port Solano player character (female) in Blender.

The base is the CC0 Quaternius "Universal Base Characters" female body. It
already uses the same 65-bone skeleton as the Universal Animation Library, so
every existing animation, IK and weapon pose keeps working. Everything she
wears is built here in code:

  * garments cut from the body surface by region and moved out along the
    surface: leather moto jacket with an open V, T-shirt, high-waist jeans,
    sneakers. They keep the body's skin weights, so they deform with it.
  * garment details as real geometry: lapels and stand-up collar, zip with
    teeth and pull, pocket zips, cuffs, hem band, seams; belt with buckle and
    loops, fly and pocket stitching, rolled cuffs; sneaker soles, suede toe
    and heel panels, laces, heel tab.
  * hair: scalp layer, ~110 combed-back clumps into a high ponytail with a
    tie, a 40-clump tail and face-framing strands.
  * gold hoop earrings and a watch.
  * body faces hidden under clothes are removed (no skin poking through).
  * procedural textures (denim twill, leather grain, hair strands) written to
    assets/characters/solano_female/textures/ and packed into the GLB.

Usage (Blender 5.x):
  blender -b --factory-startup --python-exit-code 1 -P build_female.py -- \
      --out assets/characters/solano_female/solano_female.glb [--blend x.blend] \
      [--render out_prefix] [--pose Idle --frame 10]
"""
import argparse
import math
import os
import random
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "tools", "blender", "cars"))
import car_lib as cl  # noqa: E402  (materials, tubes, blades, UVs)

BASE = os.path.join(ROOT, "assets/characters/universal_base_characters/Superhero_Female_FullBody.gltf")
UAL = os.path.join(ROOT, "assets/animations/universal_animation_library/UAL1_Standard.glb")
TEX_DIR = os.path.join(ROOT, "assets/characters/solano_female/textures")

lerp, smoothstep = cl.lerp, cl.smoothstep

# Region boundaries (metres, rest T-pose; the character faces -Y, +X is her left).
Z_JACKET_HEM = 1.085
Z_TEE_HEM = 1.035
Z_JEANS_TOP = 1.06
Z_JEANS_HEM = 0.118
Z_SHOE_TOP = 0.094
X_WRIST = 0.612
V_BOTTOM = 1.25
FOOT_X = 0.111


# ----------------------------------------------------------------------------
# Procedural textures (own work, written as PNG and packed into the GLB)
# ----------------------------------------------------------------------------

def _periodic_noise(shape, scale, rng):
    """Tileable smooth noise in 0..1 (FFT low-pass of white noise)."""
    h, w = shape
    white = rng.standard_normal(shape)
    fy = np.fft.fftfreq(h)[:, None]
    fx = np.fft.fftfreq(w)[None, :]
    filt = np.exp(-((fx * scale) ** 2 + (fy * scale) ** 2) * 6.0)
    out = np.real(np.fft.ifft2(np.fft.fft2(white) * filt))
    return (out - out.min()) / (out.max() - out.min() + 1e-9)


def _height_to_normal(hgt, strength):
    dx = (np.roll(hgt, -1, 1) - np.roll(hgt, 1, 1)) * strength
    dy = (np.roll(hgt, -1, 0) - np.roll(hgt, 1, 0)) * strength
    n = np.stack([-dx, dy, np.ones_like(hgt)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    return n * 0.5 + 0.5


def _save_png(name, rgb, non_color=False):
    os.makedirs(TEX_DIR, exist_ok=True)
    h, w, _ = rgb.shape
    rgba = np.concatenate([np.clip(rgb, 0, 1), np.ones((h, w, 1))], axis=2).astype(np.float32)
    img = bpy.data.images.new(name, w, h, alpha=False)
    img.pixels.foreach_set(rgba[::-1].ravel())
    img.filepath_raw = os.path.join(TEX_DIR, name + ".png")
    img.file_format = "PNG"
    img.save()
    if non_color:
        img.colorspace_settings.name = "Non-Color"
    img.pack()
    return img


def make_textures():
    rng = np.random.default_rng(1994)
    n = 512
    y, x = np.mgrid[0:n, 0:n]
    # Denim: 2/1 twill diagonals, warp slubs (vertical streaks), soft fading.
    twill = 0.5 + 0.5 * np.sin(2 * np.pi * (x + y) / 8.0)
    warp = _periodic_noise((n, n), 3.0, rng)
    slub = np.repeat(_periodic_noise((1, n), 2.0, rng), n, axis=0) * 0.6 + 0.4 * _periodic_noise((n, n), 40.0, rng)
    t = 0.38 * twill + 0.32 * slub + 0.30 * warp
    dark, light = np.array([0.11, 0.16, 0.29]), np.array([0.33, 0.42, 0.60])
    denim = dark + (light - dark) * t[..., None]
    tex = {"denim": _save_png("denim_albedo", denim),
           "denim_n": _save_png("denim_normal", _height_to_normal(0.7 * twill + 0.3 * warp, 1.4), True)}
    # Leather: fine pebbled grain.
    grain = 0.6 * _periodic_noise((n, n), 2.0, rng) + 0.4 * _periodic_noise((n, n), 7.0, rng)
    tex["leather_n"] = _save_png("leather_normal", _height_to_normal(grain, 2.2), True)
    # Hair: strand streaks along v, dark brown with lighter strands.
    hw, hh = 256, 1024
    streak = np.repeat(_periodic_noise((1, hw), 1.2, rng), hh, axis=0)
    along = np.repeat(_periodic_noise((hh, 1), 30.0, rng), hw, axis=1)
    b = 0.62 + 0.55 * streak * (0.8 + 0.2 * along)
    base = np.array([0.30, 0.19, 0.12])
    tex["hair"] = _save_png("hair_strands", base[None, None, :] * b[..., None])
    return tex


def textured_material(name, color, roughness, albedo=None, normal=None, normal_strength=1.0, metallic=0.0,
                      coat=0.0):
    mat = cl.make_material(name, color, metallic, roughness, coat=coat)
    nt = mat.node_tree
    bsdf = next(nd for nd in nt.nodes if nd.type == "BSDF_PRINCIPLED")
    if albedo is not None:
        t = nt.nodes.new("ShaderNodeTexImage")
        t.image = albedo
        nt.links.new(t.outputs["Color"], bsdf.inputs["Base Color"])
    if normal is not None:
        t = nt.nodes.new("ShaderNodeTexImage")
        t.image = normal
        nm = nt.nodes.new("ShaderNodeNormalMap")
        nm.inputs["Strength"].default_value = normal_strength
        nt.links.new(t.outputs["Color"], nm.inputs["Color"])
        nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def build_materials(tex):
    M = {
        "Leather": textured_material("Leather", (0.06, 0.055, 0.056), 0.62, normal=tex["leather_n"],
                                     normal_strength=0.55, coat=0.0),
        "Lining": cl.make_material("Lining", (0.12, 0.10, 0.10), 0.0, 0.7),
        "Tee": cl.make_material("Tee", (0.90, 0.89, 0.86), 0.0, 0.85),
        "Denim": textured_material("Denim", (1, 1, 1), 0.82, albedo=tex["denim"], normal=tex["denim_n"],
                                   normal_strength=0.8),
        "DenimLight": cl.make_material("DenimLight", (0.40, 0.48, 0.64), 0.0, 0.85),
        # tone-on-tone: pocket / fly / yoke stitching reads as relief, not lines
        "Stitch": cl.make_material("Stitch", (0.13, 0.19, 0.33), 0.0, 0.85),
        "Seam": cl.make_material("Seam", (0.025, 0.022, 0.022), 0.0, 0.6),
        "Belt": cl.make_material("Belt", (0.30, 0.17, 0.08), 0.0, 0.45, coat=0.3),
        "Metal": cl.make_material("Metal", (0.80, 0.80, 0.82), 1.0, 0.25),
        "Gold": cl.make_material("Gold", (0.95, 0.74, 0.36), 1.0, 0.22),
        "Sneaker": cl.make_material("Sneaker", (0.93, 0.92, 0.90), 0.0, 0.55),
        "Suede": cl.make_material("Suede", (0.62, 0.64, 0.66), 0.0, 0.9),
        "Sole": cl.make_material("Sole", (0.97, 0.96, 0.93), 0.0, 0.75),
        "Outsole": cl.make_material("Outsole", (0.32, 0.25, 0.18), 0.0, 0.85),
        "Lace": cl.make_material("Lace", (0.97, 0.97, 0.97), 0.0, 0.8),
        "Accent": cl.make_material("Accent", (0.06, 0.42, 0.45), 0.0, 0.5),
        "Hair": textured_material("Hair", (1, 1, 1), 0.62, albedo=tex["hair"]),
        "HairTie": cl.make_material("HairTie", (0.05, 0.05, 0.06), 0.0, 0.5),
        "Strap": cl.make_material("Strap", (0.04, 0.04, 0.045), 0.0, 0.5),
        "WatchFace": cl.make_material("WatchFace", (0.02, 0.03, 0.04), 0.3, 0.08, coat=1.0),
    }
    bsdf = next(nd for nd in M["Hair"].node_tree.nodes if nd.type == "BSDF_PRINCIPLED")
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.25
    return M


# ----------------------------------------------------------------------------
# Base character
# ----------------------------------------------------------------------------

def import_base():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=BASE)
    for o in list(bpy.data.objects):
        if o.name.startswith("Icosphere"):
            bpy.data.objects.remove(o, do_unlink=True)
    arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    body = bpy.data.objects["Superhero_Female"]
    return arm, body


class Source:
    """Pristine copy of the body: geometry, per-vertex weights and a BVH, used
    to move garments off the skin and to skin new detail geometry."""

    def __init__(self, body):
        me = body.data
        self.groups = [g.name for g in body.vertex_groups]
        self.co = [v.co.copy() for v in me.vertices]
        self.w = [{g.group: g.weight for g in v.groups if g.weight > 0.0} for v in me.vertices]
        self.faces = [list(p.vertices) for p in me.polygons]
        self.bvh = BVHTree.FromPolygons(self.co, self.faces)

    def weights_at(self, p):
        loc, _n, fi, _d = self.bvh.find_nearest(p)
        if fi is None:
            return {}
        acc = {}
        vs = self.faces[fi]
        ws = [1.0 / max((self.co[i] - loc).length, 1e-5) for i in vs]
        tot = sum(ws)
        for i, wv in zip(vs, ws):
            for g, x in self.w[i].items():
                acc[g] = acc.get(g, 0.0) + x * wv / tot
        top = sorted(acc.items(), key=lambda kv: -kv[1])[:4]
        s = sum(x for _, x in top) or 1.0
        return {g: x / s for g, x in top}


def skin(ob, arm, src, fixed=None):
    """Parents to the armature and assigns weights (copied from the nearest
    body surface, or a fixed {bone: weight} map)."""
    if not ob.vertex_groups:
        for g in src.groups:
            ob.vertex_groups.new(name=g)
    if fixed is not None:
        idx = {g: i for i, g in enumerate(src.groups)}
        allv = range(len(ob.data.vertices))
        for g in ob.vertex_groups:
            g.remove(allv)
        for bone, wv in fixed.items():
            ob.vertex_groups[idx[bone]].add(range(len(ob.data.vertices)), wv, "REPLACE")
    elif src is not None and not any(v.groups for v in ob.data.vertices):
        for v in ob.data.vertices:
            for g, wv in src.weights_at(ob.matrix_world @ v.co).items():
                ob.vertex_groups[g].add([v.index], wv, "REPLACE")
    ob.parent = arm
    mod = ob.modifiers.new("Armature", "ARMATURE")
    mod.object = arm
    return ob


def apply_modifier(ob, mod):
    with bpy.context.temp_override(object=ob, active_object=ob, selected_objects=[ob],
                                   selected_editable_objects=[ob]):
        bpy.ops.object.modifier_apply(modifier=mod.name)


def solidify(ob, thickness, offset=-1.0):
    m = ob.modifiers.new("Solidify", "SOLIDIFY")
    m.thickness = thickness
    m.offset = offset
    m.use_rim = True
    m.use_even_offset = True
    apply_modifier(ob, m)


# ----------------------------------------------------------------------------
# Region predicates (face centres in rest pose)
# ----------------------------------------------------------------------------

def neckline(p, drop=0.0):
    back = smoothstep(-0.03, 0.05, p.y)
    z = lerp(1.445, 1.478, back) - drop
    return z + max(0.0, abs(p.x) - 0.065) * 0.55


def in_jacket(p):
    if p.z < Z_JACKET_HEM or abs(p.x) > X_WRIST:
        return False
    if abs(p.x) < 0.16 and p.z > neckline(p):
        return False
    if p.y < 0.0 and p.z > V_BOTTOM:
        half = 0.085 * (p.z - V_BOTTOM) / (1.45 - V_BOTTOM)
        if abs(p.x) < half:
            return False
    return True


def in_tee(p):
    if p.z < Z_TEE_HEM or abs(p.x) > (0.2 if p.z > 1.2 else 0.26):
        return False
    return p.z < neckline(p, drop=0.004)


def in_jeans(p):
    return Z_JEANS_HEM < p.z < Z_JEANS_TOP and abs(p.x) < 0.30


def in_shoe(p):
    return p.z < Z_SHOE_TOP


def hair_line(p):
    front = smoothstep(0.02, -0.08, p.y)
    z = lerp(1.548, 1.718, front)
    if abs(p.x) > 0.05 and -0.035 < p.y < 0.045:
        z = max(z, 1.672)
    return z


def near_ear(p):
    return abs(p.x) > 0.06 and -0.045 < p.y < 0.075 and p.z < 1.69


def in_scalp(p):
    if near_ear(p):
        return False  # keep the ears (front and back) out of the hair cap
    return p.z > hair_line(p) and abs(p.x) < 0.11 and p.z > 1.5


# ----------------------------------------------------------------------------
# Garments
# ----------------------------------------------------------------------------

def _islands(bm):
    seen, out = set(), []
    for f in bm.faces:
        if f.index in seen:
            continue
        stack, isl = [f], []
        seen.add(f.index)
        while stack:
            g = stack.pop()
            isl.append(g)
            for e in g.edges:
                for h in e.link_faces:
                    if h.index not in seen:
                        seen.add(h.index)
                        stack.append(h)
        out.append(isl)
    return out


def boundary_loops(bm):
    """Ordered boundary cycles, walked through the faces so vertices where
    two boundaries touch don't make the walk jump between them."""
    seen, loops = set(), []
    for e in bm.edges:
        if not e.is_boundary or e in seen:
            continue
        l0 = e.link_loops[0]
        loop, l = [], l0
        for _ in range(100000):
            seen.add(l.edge)
            loop.append(l.vert)
            n = l.link_loop_next
            guard = 0
            while not n.edge.is_boundary and guard < 64:
                n = n.link_loop_radial_next.link_loop_next
                guard += 1
            l = n
            if l.edge is e or l.edge in seen:
                break
        if len(loop) >= 8:
            loops.append(loop)
    return loops


def push_out(v, src, offset):
    loc, nor, _fi, _d = src.bvh.find_nearest(v.co)
    if loc is not None and (v.co - loc).dot(nor) < offset:
        v.co = loc + nor * offset


def garment(name, body, src, pred, offset, mat, snap=None, smooth=2, offset_fn=None):
    """Cuts the faces matching `pred` out of the body, moves them `offset`
    off the skin and returns (object, boundary loops as point lists).
    `snap(loop_centroid)` may return ("z" | "x", value) to straighten a hem."""
    bm = bmesh.new()
    bm.from_mesh(body.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5)
    kill = [f for f in bm.faces if not pred(f.calc_center_median())]
    bmesh.ops.delete(bm, geom=kill, context="FACES")
    bm.faces.ensure_lookup_table()
    bm.faces.index_update()
    small = [f for isl in _islands(bm) if len(isl) < 40 for f in isl]
    if small:
        bmesh.ops.delete(bm, geom=small, context="FACES")
    loose = [v for v in bm.verts if not v.link_faces]
    bmesh.ops.delete(bm, geom=loose, context="VERTS")
    bm.normal_update()
    off = {v: (offset_fn(v.co) if offset_fn else offset) for v in bm.verts}
    for v in bm.verts:
        v.co = v.co + v.normal * off[v]
    # Hems that get snapped are smoothed with the cloth so they bridge hollows
    # (lower back) like the cloth above them; free edges (V, neckline) stay.
    free = set()
    for loop in boundary_loops(bm):
        c = sum((v.co for v in loop), Vector()) / len(loop)
        if not snap or snap(c) is None:
            free.update(loop)
    movable = [v for v in bm.verts if v not in free]
    for _ in range(smooth):
        bmesh.ops.smooth_vert(bm, verts=movable, factor=0.5, use_axis_x=True, use_axis_y=True, use_axis_z=True)
        for v in bm.verts:
            push_out(v, src, off[v] * 0.85)
    loops = boundary_loops(bm)
    out_loops = []
    for loop in loops:
        c = sum((v.co for v in loop), Vector()) / len(loop)
        how = snap(c) if snap else None
        if how is None:
            # free edge (neckline, V, hairline): relax the per-face sawtooth
            n = len(loop)
            for _ in range(6):
                new = [(loop[(k - 1) % n].co + loop[k].co * 2 + loop[(k + 1) % n].co) / 4 for k in range(n)]
                for v, q in zip(loop, new):
                    v.co = q
            for v in loop:
                push_out(v, src, off[v] * 0.85)
        if how is not None:
            axis, val = how
            for v in loop:
                if axis == "z":
                    v.co.z = val
                else:
                    v.co.x = math.copysign(val, v.co.x)
                push_out(v, src, off[v] * 0.85)
        out_loops.append(([v.co.copy() for v in loop], how))
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    while len(me.uv_layers) > 1:
        me.uv_layers.remove(me.uv_layers[-1])
    for a in [a.name for a in me.attributes if a.name in ("custom_normal",)]:
        me.attributes.remove(me.attributes[a])
    me.materials.clear()
    me.materials.append(mat)
    for p in me.polygons:
        p.material_index = 0
        p.use_smooth = True
    ob = bpy.data.objects.new(name, me)
    cl.link(ob)
    for g in src.groups:
        ob.vertex_groups.new(name=g)
    return ob, out_loops


def set_face_materials(ob, rules):
    """rules: list of (material, predicate(face_centre)) applied in order."""
    me = ob.data
    for mat, _ in rules:
        if mat.name not in [m.name for m in me.materials]:
            me.materials.append(mat)
    names = [m.name for m in me.materials]
    for p in me.polygons:
        c = ob.matrix_world @ p.center
        for mat, pred in rules:
            if pred(c):
                p.material_index = names.index(mat.name)
                break


# ----------------------------------------------------------------------------
# Detail geometry helpers
# ----------------------------------------------------------------------------

def band(name, loop, axis_fn, width, out, mat, thick=0.003):
    """Rounded rib around a hem loop: starts at the loop and runs `width`
    along axis_fn(p) (into the garment), `out` off its surface."""
    c = sum(loop, Vector()) / len(loop)
    bm = bmesh.new()
    rings = []
    for t, o in ((0.0, 0.45), (0.25, 0.95), (0.75, 1.0), (1.0, 0.4)):
        ring = []
        for p in loop:
            ax = axis_fn(p)
            r = p - c
            r = (r - ax * r.dot(ax)).normalized()
            ring.append(bm.verts.new(p + ax * (width * t) + r * (out * o)))
        rings.append(ring)
    n = len(loop)
    for a, b in zip(rings, rings[1:]):
        for i in range(n):
            j = (i + 1) % n
            f = bm.faces.new((a[i], a[j], b[j], b[i]))
            f.normal_update()
            if f.normal.dot(f.calc_center_median() - c) < 0:
                f.normal_flip()
    ob = cl.bm_object(name, bm, mat)

    solidify(ob, thick)
    return ob


def resample(pts, step):
    """Evenly spaced points along a polyline."""
    out = [pts[0]]
    acc = 0.0
    for a, b in zip(pts, pts[1:]):
        seg = (b - a).length
        while acc + seg >= step:
            t = (step - acc) / seg
            a = a + (b - a) * t
            seg = (b - a).length
            out.append(a.copy())
            acc = 0.0
        acc += seg
    if (out[-1] - pts[-1]).length > step * 0.3:
        out.append(pts[-1])
    return out


def ray_point(bvh, guess, direction, reach=None):
    d = Vector(direction).normalized()
    if reach is None:
        # Start a metre before the plane through the world origin normal to
        # the view, so the guess's depth coordinate doesn't matter.
        origin, dist = guess - d * guess.dot(d) - d * 1.0, 2.0
    else:
        origin, dist = guess - d * reach, reach * 2.0
    loc, nor, _i, _d = bvh.ray_cast(origin, d, dist)
    if loc is None:
        loc, nor, _i, _d = bvh.find_nearest(guess)
    if nor.dot(d) > 0:
        nor = -nor
    return loc, nor


def surface_blade(name, bvh, guesses, direction, width, depth, mat, base=0.0013, closed=False, step=0.008,
                  reach=None):
    """Raised strip following points projected onto a surface (stitching,
    seams, zips, laces)."""
    hits = [ray_point(bvh, Vector(g), direction, reach) for g in guesses]
    pts = resample([h[0] for h in hits], step) if not closed else [h[0] for h in hits]
    frames = []
    for i, p in enumerate(pts):
        _l, n, _fi, _d = bvh.find_nearest(p)
        n = n if n.dot(Vector(direction)) < 0 else -n
        q0 = pts[(i - 1) % len(pts)] if closed else pts[max(i - 1, 0)]
        q1 = pts[(i + 1) % len(pts)] if closed else pts[min(i + 1, len(pts) - 1)]
        frames.append((p + n * base, n, n.cross(q1 - q0)))
    ob = cl.blade_along(name, frames, width, depth, mat, closed=closed)

    return ob


def ribbon_grid(name, rows, mat, thick=0.003):
    """Quad grid from rows of points (each row a list of Vectors)."""
    bm = bmesh.new()
    vs = [[bm.verts.new(p) for p in row] for row in rows]
    for a, b in zip(vs, vs[1:]):
        for i in range(len(a) - 1):
            bm.faces.new((a[i], a[i + 1], b[i + 1], b[i]))
    for f in bm.faces:
        f.normal_update()
        c = f.calc_center_median()
        r = Vector((c.x, c.y - 0.012, 0.0))
        if f.normal.dot(r) < 0:
            f.normal_flip()
    ob = cl.bm_object(name, bm, mat)
    if thick:
        solidify(ob, thick)
    return ob


def make_bvh(ob):
    me = ob.data
    mw = ob.matrix_world
    return BVHTree.FromPolygons([mw @ v.co for v in me.vertices], [list(p.vertices) for p in me.polygons])


# ----------------------------------------------------------------------------
# Build
# ----------------------------------------------------------------------------

def build_jacket(body, src, M):
    def snap(c):
        if c.z < 1.1:
            return ("z", Z_JACKET_HEM)
        if abs(c.x) > 0.5:
            return ("x", X_WRIST)
        return None

    jacket, loops = garment("Jacket", body, src, in_jacket, 0.0085, M["Leather"], snap=snap, smooth=3)
    cl.box_uv(jacket, 6.0)
    bvh = make_bvh(jacket)
    parts = [jacket]
    for pts, how in loops:
        if how and how[0] == "z":
            parts.append(band("JacketHem", pts, lambda p: Vector((0, 0, 1)), 0.035, 0.004, M["Leather"]))
        elif how and how[0] == "x":
            sx = 1.0 if pts[0].x > 0 else -1.0
            parts.append(band("JacketCuff" + ("L" if sx > 0 else "R"), pts, lambda p, s=sx: Vector((-s, 0, 0)),
                              0.045, 0.004, M["Leather"]))
            # cuff zip
            parts.append(surface_blade("CuffZip" + ("L" if sx > 0 else "R"), bvh,
                                       [Vector((sx * (X_WRIST - 0.002), 0.0, 1.418 - 0.045)),
                                        Vector((sx * (X_WRIST - 0.07), 0.0, 1.418 - 0.05))],
                                       (0, 0, 1), 0.004, 0.003, M["Metal"]))
    necks = [pts for pts, how in loops if how is None and sum(q[2] for q in pts) / len(pts) > 1.3]
    if necks:
        parts.extend(collar([Vector(q) for q in max(necks, key=len)], bvh, M))
    # Centre zip from the bottom of the V to the hem, with teeth and a pull.
    guesses = [Vector((0.0, 0.0, z)) for z in np.linspace(V_BOTTOM + 0.004, Z_JACKET_HEM + 0.002, 24)]
    parts.append(surface_blade("ZipTape", bvh, guesses, (0, 1, 0), 0.014, 0.0022, M["Seam"]))
    parts.append(surface_blade("ZipTeeth", bvh, guesses, (0, 1, 0), 0.0055, 0.0042, M["Metal"]))
    top, n = ray_point(bvh, Vector((0.0, 0.0, V_BOTTOM - 0.01)), (0, 1, 0))
    parts.append(pull_tab("ZipPull", top + n * 0.006, n, M["Metal"]))
    # Diagonal pocket zips and shoulder / sleeve seams.
    for sx in (1, -1):
        parts.append(surface_blade(f"PocketZip{sx:+d}", bvh, [Vector((sx * 0.065, 0, 1.205)),
                                                              Vector((sx * 0.135, 0, 1.135))],
                                   (0, 1, 0), 0.006, 0.0035, M["Metal"]))
        parts.append(surface_blade(f"ShoulderSeam{sx:+d}", bvh,
                                   [Vector((sx * x, 0.03, 1.6)) for x in np.linspace(0.105, 0.22, 8)],
                                   (0, 0, -1), 0.003, 0.0016, M["Seam"]))
        parts.append(surface_blade(f"SleeveSeam{sx:+d}", bvh,
                                   [Vector((sx * x, 0.045, 1.6)) for x in np.linspace(0.23, X_WRIST - 0.05, 14)],
                                   (0, 0, -1), 0.003, 0.0016, M["Seam"]))
        parts.append(surface_blade(f"BackYoke{sx:+d}", bvh,
                                   [Vector((sx * x, 0.5, 1.36 + 0.25 * x)) for x in np.linspace(0.0, 0.17, 8)],
                                   (0, -1, 0), 0.003, 0.0016, M["Seam"]))
    return parts, bvh


def surface_patch(name, bvh, grid, view, offset, mat, thick=0.003):
    """Quad patch from a grid of 2D points (front view: (x, z), side: (y, z),
    top: (x, y)) projected onto `bvh` and lifted offset(i, j) along the
    surface normal."""
    rows = []
    for i, row in enumerate(grid):
        out = []
        for j, (a, b) in enumerate(row):
            if view[1] != 0:
                g = Vector((a, 0.0, b))
            elif view[0] != 0:
                g = Vector((0.0, a, b))
            else:
                g = Vector((a, b, 0.0))
            p, n = ray_point(bvh, g, view)
            out.append(p + n * offset(i, j))
        rows.append(out)
    return ribbon_grid(name, rows, mat, thick=thick)


def v_half(z):
    return 0.085 * (z - V_BOTTOM) / (1.45 - V_BOTTOM)


def collar(loop, bvh, M):
    """Notched lapels folded onto the chest along the V and a stand collar
    around the back of the neck."""
    parts = []
    nt, nu = 14, 6
    for sx in (1, -1):
        grid, edge = [], []
        for i in range(nt):
            t = i / (nt - 1)
            z = lerp(V_BOTTOM + 0.006, 1.452, t)
            x_in = v_half(z) + 0.004
            w = lerp(0.010, 0.060, smoothstep(0.0, 0.7, t)) * (1.0 - 0.45 * smoothstep(0.82, 1.0, t))
            row = []
            for j in range(nu):
                u = j / (nu - 1)
                row.append((sx * (x_in + w * u), z - 0.014 * u * smoothstep(0.2, 0.8, t)))
            grid.append(row)
            edge.append(Vector((sx * (x_in - 0.001), 0.0, z)))
        parts.append(surface_patch(f"Lapel{sx:+d}", bvh, grid, (0, 1, 0),
                                   lambda i, j: 0.0032 + 0.0016 * (j / (nu - 1)), M["Leather"], thick=0.0025))
        # rolled fold along the V edge
        pts = []
        for g in edge:
            p, n = ray_point(bvh, g, (0, 1, 0))
            pts.append(p + n * 0.0016)
        parts.append(cl.tube_along(f"LapelRoll{sx:+d}", pts, 0.0032, M["Leather"], segs=8))
    # Stand collar on the neck part of the opening.
    k = min(range(len(loop)), key=lambda i: loop[i].z + (10 if loop[i].y > 0 else 0))
    ring = loop[k:] + loop[:k]
    arc = [p for p in ring if p.z > 1.435 and p.y > -0.075]
    arc = resample(arc, 0.008)
    rows = [[], [], []]
    axis = Vector((0.0, 0.012, 0.0))
    for i, p in enumerate(arc):
        e = min(i, len(arc) - 1 - i) / max(len(arc) - 1, 1)
        h = 0.045 * (0.55 + 0.45 * smoothstep(0.0, 0.18, e))
        r = Vector((p.x - axis.x, p.y - axis.y, 0.0)).normalized()
        rows[0].append(p + r * 0.001)
        rows[1].append(p + Vector((0, 0, h * 0.5)) + r * 0.004)
        rows[2].append(p + Vector((0, 0, h)) + r * 0.009)
    parts.append(ribbon_grid("StandCollar", rows, M["Leather"], thick=0.003))
    return parts


def pull_tab(name, p, n, mat):
    bm = bmesh.new()
    down = Vector((0, 0, -1))
    side = n.cross(down).normalized()
    corners = []
    for dz in (0.0, 0.022):
        for ds in (-0.004, 0.004):
            corners.append(p + down * dz + side * ds)
    v = [bm.verts.new(q) for q in corners] + [bm.verts.new(q + n * 0.002) for q in corners]
    for f in ((0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)):
        bm.faces.new([v[i] for i in f])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    ob = cl.bm_object(name, bm, mat)

    return ob


def build_tee(body, src, M):
    tee, _ = garment("Tee", body, src, in_tee, 0.0035, M["Tee"])
    cl.box_uv(tee, 4.0)
    solidify(tee, 0.002)
    return [tee]


def build_jeans(body, src, M):
    def snap(c):
        if c.z > 0.9:
            return ("z", Z_JEANS_TOP)
        if c.z < 0.3:
            return ("z", Z_JEANS_HEM)
        return None

    def ease(co):
        """Fitted at the waist, a little room at the thigh and a straight,
        looser leg from the knee down."""
        thigh = smoothstep(0.98, 0.80, co.z)
        lower = smoothstep(0.62, 0.28, co.z)
        return 0.0055 + 0.0085 * thigh + 0.016 * lower

    jeans, loops = garment("Jeans", body, src, in_jeans, 0.0055, M["Denim"], snap=snap, smooth=9,
                           offset_fn=ease)
    cl.box_uv(jeans, 4.0)
    bvh = make_bvh(jeans)
    parts = [jeans]
    for pts, how in loops:
        if how and how[1] == Z_JEANS_TOP:
            parts.append(band("Belt", pts, lambda p: Vector((0, 0, -1)), 0.03, 0.0045, M["Belt"]))
        elif how:
            parts.append(band("JeansCuff", pts, lambda p: Vector((0, 0, 1)), 0.04, 0.006, M["DenimLight"],
                              thick=0.004))
    # Buckle and belt loops.
    bp, bn = ray_point(bvh, Vector((0.0, 0.0, Z_JEANS_TOP - 0.016)), (0, 1, 0))
    parts.append(buckle(bp + bn * 0.006, bn, M["Metal"]))
    for x, view in ((0.09, (0, 1, 0)), (-0.09, (0, 1, 0)), (0.06, (0, -1, 0)), (-0.06, (0, -1, 0))):
        y = -0.5 if view[1] > 0 else 0.5
        parts.append(surface_blade(f"BeltLoop{x:+.2f}{view[1]:+d}", bvh,
                                   [Vector((x, y, Z_JEANS_TOP + 0.002)), Vector((x, y, Z_JEANS_TOP - 0.042))],
                                   view, 0.011, 0.0085, M["Denim"]))
    for sx in (1, -1):
        parts.append(surface_blade(f"SideLoop{sx:+d}", bvh,
                                   [Vector((sx * 0.5, 0.01, Z_JEANS_TOP + 0.002)),
                                    Vector((sx * 0.5, 0.01, Z_JEANS_TOP - 0.042))],
                                   (-sx, 0, 0), 0.011, 0.0085, M["Denim"]))
    # Fly (J-stitch), front pocket openings, side seams, back pockets, yoke.
    fly = [Vector((0.032, 0, z)) for z in np.linspace(Z_JEANS_TOP - 0.035, 0.905, 8)]
    fly += [Vector((0.032 * math.cos(a), 0, 0.905 - 0.03 * math.sin(a))) for a in np.linspace(0.3, math.pi / 2, 5)]
    parts.append(surface_blade("FlyStitch", bvh, fly, (0, 1, 0), 0.0028, 0.0012, M["Stitch"]))
    for sx in (1, -1):
        pocket = [Vector((sx * (0.075 + 0.085 * (1 - math.cos(a))), 0, Z_JEANS_TOP - 0.035 - 0.075 * math.sin(a)))
                  for a in np.linspace(0, math.pi / 2, 9)]
        parts.append(surface_blade(f"FrontPocket{sx:+d}", bvh, pocket, (0, 1, 0), 0.0035, 0.0018, M["Stitch"]))
        cx = sx * 0.085
        bp_pts = [Vector((cx - 0.06, 0.5, 0.985)), Vector((cx + 0.06, 0.5, 0.985)), Vector((cx + 0.055, 0.5, 0.885)),
                  Vector((cx, 0.5, 0.862)), Vector((cx - 0.055, 0.5, 0.885))]
        dense = []
        for a, b in zip(bp_pts, bp_pts[1:] + bp_pts[:1]):
            dense += [a + (b - a) * t for t in np.linspace(0, 1, 7)[:-1]]
        parts.append(surface_blade(f"BackPocket{sx:+d}", bvh, dense, (0, -1, 0), 0.0035, 0.0018, M["Stitch"],
                                   closed=True))
        parts.append(surface_blade(f"Yoke{sx:+d}", bvh, [Vector((sx * x, 0.5, 0.995 - 0.12 * x))
                                                         for x in np.linspace(0.0, 0.17, 8)],
                                   (0, -1, 0), 0.003, 0.0016, M["Stitch"]))
    return parts


def buckle(p, n, mat):
    side = Vector((1, 0, 0))
    up = n.cross(side).normalized()
    outer = [p + side * x + up * z for x, z in ((-0.027, -0.019), (0.027, -0.019), (0.027, 0.019), (-0.027, 0.019))]
    inner = [p + side * x + up * z for x, z in ((-0.017, -0.010), (0.017, -0.010), (0.017, 0.010), (-0.017, 0.010))]
    bm = bmesh.new()
    vo = [bm.verts.new(q) for q in outer]
    vi = [bm.verts.new(q) for q in inner]
    for i in range(4):
        j = (i + 1) % 4
        bm.faces.new((vo[i], vo[j], vi[j], vi[i]))
    ob = cl.bm_object("Buckle", bm, mat)

    for f in ob.data.polygons:
        if f.normal.dot(n) < 0:
            ob.data.flip_normals()
            break
    solidify(ob, 0.005)
    return ob


def sole_slab(name, verts, M):
    """Cupsole under one shoe: outline traced from the upper's lowest
    vertices, a rubber outsole band and a rounded midsole lip."""
    pts = [v for v in verts if v.z < 0.03]
    c = sum(pts, Vector()) / len(pts)
    c.z = 0.0
    nb = 56
    rad = [0.0] * nb
    for v in pts:
        d = Vector((v.x - c.x, v.y - c.y))
        k = int((math.atan2(d.y, d.x) + math.pi) / (2 * math.pi) * nb) % nb
        rad[k] = max(rad[k], d.length)
    for _ in range(3):  # fill gaps, then smooth
        rad = [r if r > 0 else max(rad[(k - 1) % nb], rad[(k + 1) % nb]) for k, r in enumerate(rad)]
    for _ in range(7):
        rad = [0.25 * rad[(k - 1) % nb] + 0.5 * rad[k] + 0.25 * rad[(k + 1) % nb] for k in range(nb)]
    rings = [(-0.011, -0.004), (-0.0085, 0.0005), (-0.004, 0.0015), (0.010, 0.0035), (0.020, 0.003),
             (0.026, -0.003)]
    verts_out, faces, fm = [], [], []
    for z, dr in rings:
        for k in range(nb):
            a = (k + 0.5) / nb * 2 * math.pi - math.pi
            r = rad[k] + 0.004 + dr
            verts_out.append((c.x + math.cos(a) * r, c.y + math.sin(a) * r, z))
    for ri in range(len(rings) - 1):
        for k in range(nb):
            k2 = (k + 1) % nb
            faces.append((ri * nb + k, ri * nb + k2, (ri + 1) * nb + k2, (ri + 1) * nb + k))
            fm.append(1 if ri < 2 else 0)
    bot = len(verts_out)
    verts_out.append((c.x, c.y, rings[0][0]))
    top = len(verts_out)
    verts_out.append((c.x, c.y, rings[-1][0]))
    last = (len(rings) - 1) * nb
    for k in range(nb):
        k2 = (k + 1) % nb
        faces.append((bot, k2, k))
        fm.append(1)
        faces.append((top, last + k, last + k2))
        fm.append(0)
    ob = cl.mesh_object(name, verts_out, faces, [M["Sole"], M["Outsole"]], fm)
    cl.recalc_normals(ob)
    return ob


def build_shoes(body, src, M):
    def snap(c):
        return ("z", Z_SHOE_TOP) if c.z > 0.05 else None

    def offset_fn(co):
        return 0.0065 + 0.004 * smoothstep(0.05, 0.0, co.z)

    shoes, loops = garment("Sneakers", body, src, in_shoe, 0.0065, M["Sneaker"], snap=snap, offset_fn=offset_fn,
                           smooth=7)
    me = shoes.data
    for v in me.vertices:
        if v.co.z < 0.006:
            v.co.z = 0.006
    me.update()
    cl.box_uv(shoes, 5.0)
    bvh = make_bvh(shoes)
    parts = [shoes]
    for sx in (1, -1):
        parts.append(sole_slab(f"Sole{sx:+d}", [v.co.copy() for v in me.vertices if v.co.x * sx > 0], M))
    for pts, how in loops:
        if how:
            parts.append(band("ShoeCollar", pts, lambda p: Vector((0, 0, -1)), 0.016, 0.0045, M["Suede"],
                              thick=0.004))
    for sx in (1, -1):
        fx = sx * FOOT_X
        for i, y in enumerate(np.linspace(-0.012, -0.088, 6)):
            parts.append(surface_blade(f"Lace{sx:+d}_{i}", bvh,
                                       [Vector((fx - 0.021, y, 0.3)), Vector((fx, y - 0.004, 0.3)),
                                        Vector((fx + 0.021, y, 0.3))], (0, 0, -1), 0.0048, 0.003, M["Lace"],
                                       step=0.004))
        parts.append(surface_blade(f"HeelTab{sx:+d}", bvh, [Vector((fx, 0.5, z)) for z in (0.03, 0.06, Z_SHOE_TOP)],
                                   (0, -1, 0), 0.022, 0.0025, M["Accent"]))
        # suede side panels: a heel counter line and a toe-cap line on both sides
        for side in (1, -1):
            view = (-side, 0, 0)
            parts.append(surface_blade(f"Counter{sx:+d}{side:+d}", bvh,
                                       [Vector((fx, y, z)) for y, z in
                                        ((0.13, 0.072), (0.085, 0.06), (0.05, 0.035), (0.035, 0.012))],
                                       view, 0.010, 0.002, M["Suede"], step=0.005, reach=0.09))
            parts.append(surface_blade(f"ToeLine{sx:+d}{side:+d}", bvh,
                                       [Vector((fx, y, z)) for y, z in
                                        ((-0.095, 0.012), (-0.088, 0.038), (-0.1, 0.055))],
                                       view, 0.007, 0.0018, M["Suede"], step=0.005, reach=0.09))
    return parts


# --- Hair --------------------------------------------------------------------

def cap_offset(p):
    above = p.z - hair_line(p)
    return 0.003 + 0.004 * smoothstep(0.0, 0.03, above) + 0.008 * smoothstep(1.66, 1.75, p.z)


def clump(name, path, normals, w0, w1, h0, h1, segs=6, taper_in=0.0, wpow=1.0):
    """Flattened strand bundle along `path`, lying on `normals`; u across,
    v along the clump."""
    bm = bmesh.new()
    uvl = bm.loops.layers.uv.new("UVMap")
    rings = []
    n = len(path)
    for i, (p, nr) in enumerate(zip(path, normals)):
        t = i / (n - 1)
        tg = (path[min(i + 1, n - 1)] - path[max(i - 1, 0)]).normalized()
        s = nr.cross(tg).normalized()
        up = tg.cross(s).normalized()
        k_in = 1.0 - taper_in * (1.0 - smoothstep(0.0, 0.14, t))
        w = lerp(w0, w1, t ** wpow) * k_in
        h = lerp(h0, h1, t ** wpow) * k_in
        ring = []
        for k in range(segs):
            a = 2 * math.pi * k / segs
            ring.append(bm.verts.new(p + up * (h * 0.5) + s * math.cos(a) * w * 0.5 + up * math.sin(a) * h * 0.5))
        rings.append(ring)
    for i in range(n - 1):
        for k in range(segs):
            k2 = (k + 1) % segs
            f = bm.faces.new((rings[i][k], rings[i][k2], rings[i + 1][k2], rings[i + 1][k]))
            for loop, (u, v) in zip(f.loops, ((k / segs, i / (n - 1)), ((k + 1) / segs, i / (n - 1)),
                                               ((k + 1) / segs, (i + 1) / (n - 1)), (k / segs, (i + 1) / (n - 1)))):
                loop[uvl].uv = (u, v)
    bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return bm


def build_hair(body, src, M):
    rng = random.Random(7)
    parts = []
    cap, _ = garment("HairCap", body, src, in_scalp, 0.008, M["Hair"], smooth=3,
                     offset_fn=lambda co: cap_offset(co))
    cl.box_uv(cap, 3.0)
    parts.append(cap)
    head_bvh = src.bvh
    C = Vector((0.0, 0.012, 1.63))

    def on_head(d, extra):
        d = d.normalized()
        loc, nor, _i, _dd = head_bvh.ray_cast(C + d * 0.35, -d, 0.5)
        if loc is None:
            loc, nor, _i, _dd = head_bvh.find_nearest(C + d * 0.1)
        if nor.dot(d) < 0:
            nor = -nor
        return loc + nor * (cap_offset(loc) + extra), nor

    dG = Vector((0.0, 0.78, 0.62)).normalized()
    G, nG = on_head(dG, 0.012)
    bms = []
    # Combed-back clumps from the hairline (and rows above it) into the tie.
    starts = []
    for row, frac in enumerate((0.0, 0.12, 0.26, 0.42, 0.6)):
        count = (56, 46, 36, 26, 16)[row]
        for j in range(count):
            az = -math.pi * 0.98 + 2 * math.pi * 0.98 * (j + 0.5 * (row % 2) + rng.uniform(-0.3, 0.3)) / count
            # direction on the head at azimuth `az` (0 = front), on the hairline
            for el in np.linspace(-0.2, 1.2, 60):
                d = Vector((math.sin(az) * math.cos(el), -math.cos(az) * math.cos(el), math.sin(el)))
                p, _n = on_head(d, 0.0)
                if p.z > hair_line(p) + 0.004 and not near_ear(p):
                    break
            ds = (p - C).normalized()
            ds = ds.slerp(dG, frac) if frac > 0 else ds
            # layer each clump at its own height so overlaps never coincide
            starts.append((ds, 0.0009 * row + 0.0005 * (j % 2) + 0.00025 * (j % 3)))
    for i, (ds, layer) in enumerate(starts):
        path, nors = [], []
        steps = 14
        for k in range(steps + 1):
            t = k / steps
            d = ds.slerp(dG, t)
            p, nr = on_head(d, 0.0012 + 0.0032 * math.sin(math.pi * t) + layer
                            + rng.uniform(0, 0.001))
            path.append(p)
            nors.append(nr)
        bms.append(clump(f"Clump{i}", path, nors, rng.uniform(0.019, 0.027), 0.010, 0.0028, 0.0024,
                         taper_in=0.3))
    # Tie and tail.
    back = Vector((0, 1, 0))
    tail_dir = (back * 0.55 - Vector((0, 0, 1)) * 0.45).normalized()
    ring_pts = []
    side = Vector((1, 0, 0))
    other = tail_dir.cross(side).normalized()
    for a in np.linspace(0, 2 * math.pi, 25):
        ring_pts.append(G + tail_dir * 0.012 + (side * math.cos(a) + other * math.sin(a)) * 0.016)
    tie = cl.tube_along("HairTie", ring_pts, 0.0055, M["HairTie"], segs=10, caps=False)

    parts.append(tie)
    for i in range(70):
        a = rng.uniform(0, 2 * math.pi)
        r = 0.018 * math.sqrt(rng.uniform(0.0, 1.0))
        o = (side * math.cos(a) + other * math.sin(a)) * r
        lat = (o.x / 0.018) + rng.uniform(-0.4, 0.4)
        length = rng.uniform(0.27, 0.34)
        P0 = G + tail_dir * 0.004 + o
        P1 = P0 + back * 0.05 + Vector((0, 0, 0.03))
        P2 = P0 + back * 0.09 + Vector((lat * 0.02, 0, -0.10))
        P3 = P0 + back * rng.uniform(0.06, 0.095) + Vector((lat * 0.035, 0, -length))
        path, nors = [], []
        for k in range(19):
            t = k / 18
            p = (1 - t) ** 3 * P0 + 3 * (1 - t) ** 2 * t * P1 + 3 * (1 - t) * t ** 2 * P2 + t ** 3 * P3
            path.append(p)
            nors.append((p - (G + back * 0.03 + Vector((0, 0, -0.12)))).normalized())
        bms.append(clump(f"Tail{i}", path, nors, rng.uniform(0.018, 0.026), 0.003, 0.0065, 0.0018, wpow=1.6))
    # Join all clumps into one mesh.
    me = bpy.data.meshes.new("HairStrands")
    big = bmesh.new()
    uvl = big.loops.layers.uv.new("UVMap")
    for b in bms:
        src_uv = b.loops.layers.uv.active
        vmap = {}
        for v in b.verts:
            vmap[v] = big.verts.new(v.co)
        for f in b.faces:
            nf = big.faces.new([vmap[v] for v in f.verts])
            for l_new, l_old in zip(nf.loops, f.loops):
                l_new[uvl].uv = l_old[src_uv].uv
        b.free()
    big.to_mesh(me)
    big.free()
    me.materials.append(M["Hair"])
    for p in me.polygons:
        p.use_smooth = True
    strands = bpy.data.objects.new("HairStrands", me)
    cl.link(strands)
    parts.append(strands)
    return parts


def build_accessories(src, M):
    parts = []
    # Gold hoops at the ear lobes.
    ear = [p for p in src.co if abs(p.x) > 0.066 and 1.54 < p.z < 1.68 and -0.03 < p.y < 0.05]
    for sx in (1, -1):
        side = [p for p in ear if p.x * sx > 0]
        if not side:
            continue
        lobe = min(side, key=lambda p: p.z)
        c = lobe + Vector((sx * 0.003, 0.002, -0.011))
        pts = [c + Vector((0, math.cos(a) * 0.011, math.sin(a) * 0.011)) for a in np.linspace(0, 2 * math.pi, 33)]
        o = cl.tube_along(f"Earring{sx:+d}", pts, 0.0013, M["Gold"], segs=8, caps=False)

        parts.append(o)
    # Watch on the left wrist.
    xw = X_WRIST + 0.016
    ring = [p for p in src.co if abs(p.x - xw) < 0.006]
    if ring:
        cy = sum(p.y for p in ring) / len(ring)
        cz = sum(p.z for p in ring) / len(ring)
        r = max(math.hypot(p.y - cy, p.z - cz) for p in ring) + 0.003
        pts = [Vector((xw, cy + math.cos(a) * r, cz + math.sin(a) * r * 0.92)) for a in np.linspace(0, 2 * math.pi, 33)]
        strap = cl.tube_along("WatchStrap", pts, 0.0035, M["Strap"], segs=8, caps=False)
        for v in strap.data.vertices:
            v.co.x = xw + (v.co.x - xw) * 2.4  # wide flat strap

        parts.append(strap)
        top = Vector((xw, cy, cz + r * 0.92 + 0.003))
        v, f, fm = cl.revolve([(0.0, 0.0045), (0.012, 0.0045), (0.0135, 0.002), (0.0135, -0.002), (0.0, -0.002)], 24)
        case = cl.mesh_object("WatchCase", v, f, [M["Metal"]], fm)
        case.data.transform(__import__("mathutils").Matrix.Translation(top))

        cl.recalc_normals(case)
        parts.append(case)
        v, f, fm = cl.revolve([(0.0, 0.0047), (0.0105, 0.0047)], 24)
        face = cl.mesh_object("WatchFace", v, f, [M["WatchFace"]], fm)
        face.data.transform(__import__("mathutils").Matrix.Translation(top))

        parts.append(face)
    for o in parts:
        cl.box_uv(o, 8.0)
    return parts


def choker(body, M):
    """Thin leather choker with a small gold ring. It sits on the base mesh's
    neck/chest UV seam, where the two texture islands differ in tone."""
    me = body.data
    uv = me.uv_layers.active.data
    island = {}
    for p in me.polygons:
        u = sum(uv[i].uv[0] for i in p.loop_indices) / p.loop_total
        island[p.index] = u > 0.6
    edge_faces = {}
    for p in me.polygons:
        for ek in p.edge_keys:
            edge_faces.setdefault(ek, []).append(p.index)
    pts = []
    for ek, fs in edge_faces.items():
        if len(fs) != 2 or island[fs[0]] == island[fs[1]]:
            continue
        c = (me.vertices[ek[0]].co + me.vertices[ek[1]].co) / 2
        if 1.40 < c.z < 1.56 and abs(c.x) < 0.09:
            pts.append(c)
    if len(pts) < 8:
        # fall back to a ring at the base of the neck
        pts = [Vector((math.cos(a) * 0.055, 0.012 + math.sin(a) * 0.06, 1.47)) for a in np.linspace(0, 6.28, 24)]
    axis = Vector((0.0, 0.012, 0.0))
    nb = 40
    zs, rs = [[] for _ in range(nb)], [[] for _ in range(nb)]
    for q in pts:
        a = math.atan2(q.y - axis.y, q.x)
        k = int((a + math.pi) / (2 * math.pi) * nb) % nb
        zs[k].append(q.z)
        rs[k].append(math.hypot(q.x, q.y - axis.y))
    zf = sum(map(sum, zs)) / max(1, sum(map(len, zs)))
    z = [sum(v) / len(v) if v else None for v in zs]
    r = [max(v) if v else None for v in rs]
    for arr in (z, r):
        for _ in range(nb):
            for k in range(nb):
                if arr[k] is None:
                    arr[k] = arr[(k - 1) % nb] if arr[(k - 1) % nb] is not None else arr[(k + 1) % nb]
        if any(v is None for v in arr):
            arr[:] = [zf if arr is z else 0.06] * nb
        for _ in range(4):
            arr[:] = [0.25 * arr[(k - 1) % nb] + 0.5 * arr[k] + 0.25 * arr[(k + 1) % nb] for k in range(nb)]
    ring = []
    for k in range(nb):
        a = (k + 0.5) / nb * 2 * math.pi - math.pi
        ring.append(Vector((math.cos(a) * r[k], axis.y + math.sin(a) * r[k], z[k])))
    ob = band("Choker", ring, lambda p: Vector((0, 0, 1)), 0.016, 0.0032, M["Strap"], thick=0.0025)
    for v in ob.data.vertices:
        v.co.z -= 0.008
    front = min(ring, key=lambda q: q.y)
    pts = [front + Vector((math.sin(a) * 0.006, -0.0045, -0.012 + math.cos(a) * 0.006))
           for a in np.linspace(0, 2 * math.pi, 21)]
    pend = cl.tube_along("ChokerRing", pts, 0.0011, M["Gold"], segs=8, caps=False)
    return [ob, pend]


def hide_covered_skin(body, preds, rings=2):
    """Deletes body faces under the clothes, keeping a margin at every hem."""
    bm = bmesh.new()
    bm.from_mesh(body.data)
    cov = {f for f in bm.faces if any(p(f.calc_center_median()) for p in preds)}
    for _ in range(rings):
        edge = set()
        for f in cov:
            for v in f.verts:
                if any(g not in cov for g in v.link_faces):
                    edge.add(f)
                    break
        cov -= edge
    bmesh.ops.delete(bm, geom=list(cov), context="FACES")
    bm.to_mesh(body.data)
    bm.free()
    return len(cov)


def join_parts(parts, name):
    objs = [o for o in parts if o is not None]
    base = objs[0]
    with bpy.context.temp_override(active_object=base, selected_editable_objects=objs, selected_objects=objs,
                                   object=base):
        bpy.ops.object.join()
    base.name = name
    base.data.name = name
    return base


def tint_eyebrows(rgb=(0.24, 0.15, 0.10)):
    """The base eyebrow texture is near white (tinted at runtime by the old
    head setup); bake a brown tint into a copy so the GLB is self-contained."""
    for mat in bpy.data.materials:
        if not mat.name.startswith("MI_Hair"):
            continue
        for nd in mat.node_tree.nodes:
            if nd.type == "TEX_IMAGE" and nd.image and "Normal" not in nd.image.name:
                src_img = nd.image
                w, h = src_img.size
                px = np.empty(w * h * 4, dtype=np.float32)
                src_img.pixels.foreach_get(px)
                px = px.reshape(-1, 4)
                px[:, :3] *= np.array(rgb, dtype=np.float32)
                img = bpy.data.images.new("eyebrows_tinted", w, h, alpha=True)
                img.pixels.foreach_set(px.ravel())
                img.filepath_raw = os.path.join(TEX_DIR, "eyebrows_tinted.png")
                img.file_format = "PNG"
                img.save()
                img.pack()
                nd.image = img


def build(args):
    arm, body = import_base()
    src = Source(body)
    tex = make_textures()
    M = build_materials(tex)
    tint_eyebrows()

    jacket_parts, _ = build_jacket(body, src, M)
    tee_parts = build_tee(body, src, M)
    jeans_parts = build_jeans(body, src, M)
    shoe_parts = build_shoes(body, src, M)
    hair_parts = build_hair(body, src, M)
    acc = build_accessories(src, M) + choker(body, M)

    removed = hide_covered_skin(body, [in_jacket, in_tee, in_jeans, in_shoe])

    groups = {
        "Jacket": jacket_parts,
        "Tee": tee_parts,
        "Jeans": jeans_parts,
        "Sneakers": shoe_parts,
        "Hair": hair_parts,
        "Accessories": acc,
    }
    out = {}
    for name, parts in groups.items():
        fixed = {"Head": 1.0} if name == "Hair" else None
        if name not in ("Hair", "Accessories"):
            for p in parts[1:]:  # trims, seams, laces: give them real UVs too
                cl.box_uv(p, 8.0)
        for p in parts:
            if name == "Accessories" and p.name.startswith("Earring"):
                skin(p, arm, src, fixed={"Head": 1.0})
            else:
                skin(p, arm, src, fixed=fixed)
        out[name] = join_parts(parts, name) if len(parts) > 1 else parts[0]
        out[name].name = name
    body.name = "Body"
    stats = {o.name: sum(len(p.vertices) - 2 for p in o.data.polygons)
             for o in bpy.data.objects if o.type == "MESH"}
    stats["total_tris"] = sum(stats.values())
    stats["skin_faces_removed"] = removed
    return arm, stats


def export_glb(path, arm):
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    for o in bpy.data.objects:
        o.select_set(o == arm or o.parent == arm)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_yup=True,
                              export_apply=True, export_skins=True, export_animations=False, export_morph=False,
                              export_materials="EXPORT", export_image_format="AUTO", export_texcoords=True,
                              export_normals=True, export_extras=False, export_cameras=False, export_lights=False)


def pose(arm, clip, frame):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=UAL)
    for o in set(bpy.data.objects) - before:
        bpy.data.objects.remove(o, do_unlink=True)
    act = bpy.data.actions.get(clip) or next((a for a in bpy.data.actions if a.name.startswith(clip)), None)
    if act is None:
        print("POSE missing", clip, [a.name for a in bpy.data.actions][:20])
        return
    ad = arm.animation_data or arm.animation_data_create()
    ad.action = act
    if hasattr(ad, "action_slot") and len(getattr(act, "slots", [])) > 0:
        ad.action_slot = act.slots[0]
    bpy.context.scene.frame_set(frame)


def render(prefix):
    sc = bpy.context.scene
    engines = [e.identifier for e in bpy.types.RenderSettings.bl_rna.properties["engine"].enum_items]
    sc.render.engine = "BLENDER_EEVEE_NEXT" if "BLENDER_EEVEE_NEXT" in engines else "BLENDER_EEVEE"
    sc.render.resolution_x, sc.render.resolution_y = 1000, 1300
    sc.view_settings.view_transform = "AgX"
    w = bpy.data.worlds.new("W")
    sc.world = w
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (0.62, 0.66, 0.72, 1)
    w.node_tree.nodes["Background"].inputs[1].default_value = 0.7
    for name, loc, e in (("Key", (2.2, -2.8, 2.8), 520), ("Fill", (-2.6, -1.8, 1.8), 180),
                         ("Rim", (0.4, 3.0, 2.6), 380)):
        ld = bpy.data.lights.new(name, "AREA")
        ld.energy, ld.size = e, 2.0
        lo = bpy.data.objects.new(name, ld)
        lo.location = loc
        lo.rotation_euler = (Vector((0, 0, 1.1)) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
        sc.collection.objects.link(lo)
    for yaw, h, dist, tz, lens, tag in ((-28, 1.15, 3.6, 0.92, 50, "front"), (152, 1.2, 3.6, 0.92, 50, "back"),
                                        (-22, 1.62, 1.1, 1.56, 60, "face"), (-60, 0.55, 1.6, 0.35, 55, "legs")):
        cam = bpy.data.cameras.new("Cam")
        cam.lens = lens
        co = bpy.data.objects.new("Cam", cam)
        sc.collection.objects.link(co)
        a = math.radians(yaw)
        co.location = (math.sin(a) * dist, -math.cos(a) * dist, h)
        co.rotation_euler = (Vector((0, 0, tz)) - co.location).to_track_quat("-Z", "Y").to_euler()
        sc.camera = co
        sc.render.filepath = f"{prefix}_{tag}.png"
        bpy.ops.render.render(write_still=True)
        print("RENDER", sc.render.filepath)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser()
    ap.add_argument("--out")
    ap.add_argument("--blend")
    ap.add_argument("--render")
    ap.add_argument("--pose", default="")
    ap.add_argument("--frame", type=int, default=10)
    a = ap.parse_args(argv)
    arm, stats = build(a)
    print("STATS", stats)
    if a.out:
        export_glb(os.path.abspath(a.out), arm)
        print("EXPORTED", a.out)
    if a.blend:
        bpy.ops.wm.save_as_mainfile(filepath=a.blend)
    if a.render:
        if a.pose:
            pose(arm, a.pose, a.frame)
        render(a.render)


if __name__ == "__main__":
    main()
