"""Port Solano facade kit generator (Blender, original geometry).

Builds the 3D facade modules the Istanbul buildings are assembled from: for
every architectural style a set of one-bay modules (ground floor: shop, door,
plain; upper floors: two window variants, balcony, bay window). The game
instances them along the street walls of the OpenStreetMap footprints, so each
building keeps its real plan but gets real window recesses, frames, sills,
balconies, shutters and bay windows instead of a flat painted wall.

Run:  blender -b --python tools/blender/buildings/build_facade_kit.py -- \
          --out assets/models/buildings/facade_kit.glb

Module space (Blender): x 0..W along the wall, z 0..H up, facade plane y = 0,
outside is -y. Exported Y-up, so in Godot: x along the wall, y up, +z outside.
Vertex colour = surface colour (linear). UV = metres on the wall.
UV2.x = material id / 16 (see MAT below; the game shader switches on it).
"""
import argparse
import math
import os
import sys

import bmesh
import bpy

W = 3.0        # bay width
H = 3.25       # upper floor height
HG = 3.75      # ground floor height

# Material ids (UV2.x * 16). "wall" kinds are tinted per building in the game.
MAT = {"plaster": 0, "brick": 1, "wood": 2, "stone": 3, "trim": 4, "metal": 5, "glass": 6,
       "trim_tint": 7, "louvre": 8, "tile": 9, "concrete": 10, "shopglass": 11, "panel": 12}


def lin(c):
    return tuple(((x / 12.92) if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4) for x in c)


WHITE = (0.9, 0.89, 0.86)
CREAM = (0.86, 0.82, 0.72)
STONE = (0.74, 0.71, 0.65)
DARK = (0.13, 0.13, 0.14)
IRON = (0.08, 0.08, 0.09)
ALU = (0.62, 0.64, 0.66)
WOOD = (0.36, 0.24, 0.15)
WOOD_D = (0.22, 0.15, 0.1)
GREEN = (0.2, 0.36, 0.28)
BLUE = (0.22, 0.34, 0.48)
OXBLOOD = (0.42, 0.16, 0.13)
CONCRETE = (0.62, 0.61, 0.58)
GLASS = (0.06, 0.08, 0.09)
TURQ = (0.1, 0.5, 0.55)
BRASS = (0.6, 0.47, 0.22)


class Mesh:
    """Collects quads/tris with an explicit outward normal (winding is fixed here)."""

    def __init__(self):
        self.v = []
        self.f = []
        self.col = []
        self.mid = []

    def poly(self, pts, n, col, mat):
        a, b, c = pts[0], pts[1], pts[2]
        ux, uy, uz = b[0] - a[0], b[1] - a[1], b[2] - a[2]
        vx, vy, vz = c[0] - a[0], c[1] - a[1], c[2] - a[2]
        cx, cy, cz = uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx
        if cx * n[0] + cy * n[1] + cz * n[2] < 0.0:
            pts = pts[::-1]
        i0 = len(self.v)
        self.v.extend(pts)
        self.f.append(tuple(range(i0, i0 + len(pts))))
        self.col.append(col)
        self.mid.append(MAT[mat])

    def rect_y(self, x0, x1, z0, z1, y, col, mat, n=(0, -1, 0)):
        if x1 - x0 < 1e-4 or z1 - z0 < 1e-4:
            return
        self.poly([(x0, y, z0), (x1, y, z0), (x1, y, z1), (x0, y, z1)], n, col, mat)

    def box(self, x0, x1, y0, y1, z0, z1, col, mat, skip=""):
        """Axis box. skip: letters of faces to omit (f front -y, b back +y, l, r, t top, u under)."""
        if "f" not in skip:
            self.poly([(x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1)], (0, -1, 0), col, mat)
        if "b" not in skip:
            self.poly([(x0, y1, z0), (x1, y1, z0), (x1, y1, z1), (x0, y1, z1)], (0, 1, 0), col, mat)
        if "l" not in skip:
            self.poly([(x0, y0, z0), (x0, y1, z0), (x0, y1, z1), (x0, y0, z1)], (-1, 0, 0), col, mat)
        if "r" not in skip:
            self.poly([(x1, y0, z0), (x1, y1, z0), (x1, y1, z1), (x1, y0, z1)], (1, 0, 0), col, mat)
        if "t" not in skip:
            self.poly([(x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)], (0, 0, 1), col, mat)
        if "u" not in skip:
            self.poly([(x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0)], (0, 0, -1), col, mat)

    def to_object(self, name):
        me = bpy.data.meshes.new(name)
        me.from_pydata(self.v, [], self.f)
        me.update()
        uv = me.uv_layers.new(name="UVMap")
        uv2 = me.uv_layers.new(name="MatId")
        colattr = me.color_attributes.new(name="Col", type="FLOAT_COLOR", domain="CORNER")
        for p in me.polygons:
            c = lin(self.col[p.index])
            m = self.mid[p.index]
            nx, ny, nz = p.normal
            for li in p.loop_indices:
                co = me.vertices[me.loops[li].vertex_index].co
                # Wall-space metres; side faces use depth so patterns do not smear.
                u = co.x if abs(nx) < 0.7 else co.y
                v = co.z if abs(nz) < 0.7 else co.y
                uv.data[li].uv = (u, v)
                uv2.data[li].uv = (m / 16.0, 0.0)
                colattr.data[li].color = (c[0], c[1], c[2], 1.0)
        me.color_attributes.active_color = colattr
        me.color_attributes.render_color_index = 0
        bm = bmesh.new()
        bm.from_mesh(me)
        bmesh.ops.triangulate(bm, faces=bm.faces)
        bm.to_mesh(me)
        bm.free()
        ob = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(ob)
        return ob


# --- Openings -------------------------------------------------------------------

def arch_points(x0, x1, zs, rise, kind, seg=8):
    """Top edge of an opening from (x0, zs) to (x1, zs)."""
    if kind == "rect" or rise <= 0.0:
        return [(x0, zs), (x1, zs)]
    cx, a = (x0 + x1) * 0.5, (x1 - x0) * 0.5
    pts = []
    for i in range(seg + 1):
        t = i / seg
        if kind == "pointed":
            x = x0 + (x1 - x0) * t
            z = zs + rise * (1.0 - abs(1.0 - 2.0 * t) ** 1.7)
        elif kind == "segmental":
            R = (a * a + rise * rise) / (2.0 * rise)
            ang0 = math.asin(a / R)
            ang = -ang0 + 2.0 * ang0 * t
            x = cx + R * math.sin(ang)
            z = zs + rise - R + R * math.cos(ang)
        else:  # round
            x = cx - a * math.cos(math.pi * t)
            z = zs + rise * math.sin(math.pi * t)
        pts.append((x, z))
    return pts


def wall_with_opening(m, w, h, x0, x1, z0, zs, top, depth, col, mat, reveal_col=None, reveal_mat=None):
    """Wall face 0..w x 0..h at y=0 with an opening x0..x1, z0..(zs + top curve), reveals `depth` deep."""
    zmax = max(z for _, z in top)
    m.rect_y(0, x0, 0, h, 0, col, mat)
    m.rect_y(x1, w, 0, h, 0, col, mat)
    m.rect_y(x0, x1, 0, z0, 0, col, mat)
    for (xa, za), (xb, zb) in zip(top[:-1], top[1:]):
        m.poly([(xa, 0, za), (xb, 0, zb), (xb, 0, h), (xa, 0, h)], (0, -1, 0), col, mat)
    rc = reveal_col or col
    rm = reveal_mat or mat
    m.poly([(x0, 0, z0), (x0, depth, z0), (x0, depth, zs), (x0, 0, zs)], (1, 0, 0), rc, rm)
    m.poly([(x1, 0, z0), (x1, depth, z0), (x1, depth, zs), (x1, 0, zs)], (-1, 0, 0), rc, rm)
    m.poly([(x0, 0, z0), (x1, 0, z0), (x1, depth, z0), (x0, depth, z0)], (0, 0, 1), rc, rm)
    cx = (x0 + x1) * 0.5
    for (xa, za), (xb, zb) in zip(top[:-1], top[1:]):
        n = (cx - (xa + xb) * 0.5, 0, -1.0) if len(top) > 2 else (0, 0, -1)
        m.poly([(xa, 0, za), (xb, 0, zb), (xb, depth, zb), (xa, depth, za)], n, rc, rm)
    return zmax


def glazing(m, x0, x1, z0, zs, top, y, frame_col, frame_mat="trim", fw=0.07, mull=1, transom=0.0,
            glass="glass", glass_col=GLASS, door_panel=0.0):
    """Frame + glass filling an opening at depth y. mull: vertical divisions, transom: height of a bar."""
    fy = y - 0.035
    zt = max(z for _, z in top)
    # Glass (rect part + curved head as a fan).
    m.rect_y(x0, x1, z0, zs, y, glass_col, glass)
    if len(top) > 2:
        cx = (x0 + x1) * 0.5
        for (xa, za), (xb, zb) in zip(top[:-1], top[1:]):
            m.poly([(xa, y, za), (xb, y, zb), (cx, y, zs)], (0, -1, 0), glass_col, glass)
            # Curved head frame.
            k = fw / max(0.3, (x1 - x0) * 0.5)
            ia = (xa + (cx - xa) * k, za - (za - zs) * k - fw * 0.3)
            ib = (xb + (cx - xb) * k, zb - (zb - zs) * k - fw * 0.3)
            m.poly([(xa, fy, za), (xb, fy, zb), (ib[0], fy, max(zs, ib[1])), (ia[0], fy, max(zs, ia[1]))],
                   (0, -1, 0), frame_col, frame_mat)
    else:
        m.box(x0, x1, fy, y, zs - fw, zs, frame_col, frame_mat, skip="btlr")
    # Frame sides + bottom, mullions, transom (front + inner returns only).
    m.box(x0, x0 + fw, fy, y, z0, zs, frame_col, frame_mat, skip="blu t")
    m.box(x1 - fw, x1, fy, y, z0, zs, frame_col, frame_mat, skip="bru t")
    m.box(x0 + fw, x1 - fw, fy, y, z0, z0 + fw, frame_col, frame_mat, skip="blru")
    for i in range(1, mull + 1):
        xm = x0 + (x1 - x0) * i / (mull + 1)
        m.box(xm - fw * 0.4, xm + fw * 0.4, fy, y, z0 + fw, zt if len(top) <= 2 else zs, frame_col, frame_mat, skip="btu")
    if transom > 0.0:
        m.box(x0 + fw, x1 - fw, fy, y, transom - fw * 0.4, transom + fw * 0.4, frame_col, frame_mat, skip="blr")
    if door_panel > 0.0:
        m.rect_y(x0 + fw, x1 - fw, z0 + fw, z0 + door_panel, y - 0.01, frame_col, frame_mat)


def surround(m, x0, x1, z0, zs, top, bw, proj, col, mat="trim", keystone=False, sill=True, sill_proj=0.12):
    """Raised moulding around an opening."""
    y = -proj
    m.box(x0 - bw, x0, y, 0, z0, zs, col, mat, skip="b")
    m.box(x1, x1 + bw, y, 0, z0, zs, col, mat, skip="b")
    if len(top) > 2:
        cx = (x0 + x1) * 0.5
        a = (x1 - x0) * 0.5
        s = (a + bw) / a
        for (xa, za), (xb, zb) in zip(top[:-1], top[1:]):
            oa = (cx + (xa - cx) * s, zs + (za - zs) * s + (bw if abs(xa - cx) < 1e-3 else 0.0))
            ob = (cx + (xb - cx) * s, zs + (zb - zs) * s + (bw if abs(xb - cx) < 1e-3 else 0.0))
            m.poly([(xa, y, za), (xb, y, zb), (ob[0], y, ob[1]), (oa[0], y, oa[1])], (0, -1, 0), col, mat)
            m.poly([(oa[0], y, oa[1]), (ob[0], y, ob[1]), (ob[0], 0, ob[1]), (oa[0], 0, oa[1])],
                   ((oa[0] + ob[0]) * 0.5 - cx, 0, 1.0), col, mat)
        if keystone:
            zt = max(z for _, z in top)
            m.box(cx - 0.11, cx + 0.11, y - 0.05, 0, zt - 0.06, zt + bw + 0.1, col, mat, skip="b")
    else:
        m.box(x0 - bw, x1 + bw, y, 0, zs, zs + bw, col, mat, skip="b")
        if keystone:
            cx = (x0 + x1) * 0.5
            m.box(cx - 0.1, cx + 0.1, y - 0.04, 0, zs - 0.02, zs + bw + 0.08, col, mat, skip="b")
    if sill:
        m.box(x0 - bw - 0.05, x1 + bw + 0.05, -sill_proj, 0, z0 - 0.09, z0, col, mat, skip="b")


def pediment(m, x0, x1, z, proj, col, kind="tri", mat="trim"):
    y = -proj
    m.box(x0 - 0.12, x1 + 0.12, y, 0, z, z + 0.1, col, mat, skip="b")
    cx = (x0 + x1) * 0.5
    if kind == "tri":
        m.poly([(x0 - 0.12, y, z + 0.1), (x1 + 0.12, y, z + 0.1), (cx, y, z + 0.42)], (0, -1, 0), col, mat)
        m.poly([(x0 - 0.12, y, z + 0.1), (cx, y, z + 0.42), (cx, 0, z + 0.42), (x0 - 0.12, 0, z + 0.1)], (-0.5, 0, 1), col, mat)
        m.poly([(x1 + 0.12, y, z + 0.1), (cx, y, z + 0.42), (cx, 0, z + 0.42), (x1 + 0.12, 0, z + 0.1)], (0.5, 0, 1), col, mat)
    elif kind == "flat":
        m.box(x0 - 0.2, x1 + 0.2, y - 0.06, 0, z + 0.1, z + 0.2, col, mat, skip="b")


def shutters(m, x0, x1, z0, z1, col, closed=False):
    """Louvred shutters: folded back on the wall, or closed over the window."""
    if closed:
        cx = (x0 + x1) * 0.5
        m.box(x0, cx - 0.01, -0.03, 0.0, z0, z1, col, "louvre", skip="b")
        m.box(cx + 0.01, x1, -0.03, 0.0, z0, z1, col, "louvre", skip="b")
    else:
        w = (x1 - x0) * 0.5
        m.box(x0 - w - 0.02, x0 - 0.02, -0.045, 0.0, z0, z1, col, "louvre", skip="b")
        m.box(x1 + 0.02, x1 + w + 0.02, -0.045, 0.0, z0, z1, col, "louvre", skip="b")


def ac_unit(m, x, z):
    m.box(x, x + 0.8, -0.3, 0.0, z, z + 0.55, (0.84, 0.84, 0.82), "trim", skip="b")
    m.rect_y(x + 0.08, x + 0.5, z + 0.07, z + 0.48, -0.305, (0.25, 0.26, 0.27), "metal")
    m.box(x + 0.1, x + 0.16, -0.28, 0.0, z - 0.1, z, IRON, "metal", skip="bt")
    m.box(x + 0.64, x + 0.7, -0.28, 0.0, z - 0.1, z, IRON, "metal", skip="bt")


def bar(m, x, y, z0, z1, t, col, mat="metal"):
    """Thin square post (4 sides)."""
    m.box(x - t, x + t, y - t, y + t, z0, z1, col, mat, skip="tu")


def railing(m, x0, x1, depth, z, kind, col, h=1.0):
    """Balcony guard around a slab x0..x1, y -depth..0 at floor height z."""
    y = -depth + 0.04
    if kind == "solid":      # rendered parapet with a metal top rail
        col, pm = ((1, 1, 1), "plaster") if col is None else (col, "concrete")
        m.box(x0, x1, -depth, -depth + 0.1, z, z + h - 0.14, col, pm, skip="u")
        m.box(x0, x0 + 0.1, -depth + 0.1, 0, z, z + h - 0.14, col, pm, skip="fbu")
        m.box(x1 - 0.1, x1, -depth + 0.1, 0, z, z + h - 0.14, col, pm, skip="fbu")
        m.box(x0, x1, -depth - 0.01, -depth + 0.05, z + h - 0.03, z + h + 0.02, IRON, "metal")
        return
    if kind == "glass":
        m.box(x0 + 0.03, x1 - 0.03, y - 0.012, y + 0.012, z + 0.08, z + h, (0.3, 0.42, 0.45), "shopglass", skip="u")
        m.box(x0 + 0.02, x0 + 0.045, y, 0, z + 0.08, z + h, (0.3, 0.42, 0.45), "shopglass", skip="fbu")
        m.box(x1 - 0.045, x1 - 0.02, y, 0, z + 0.08, z + h, (0.3, 0.42, 0.45), "shopglass", skip="fbu")
        m.box(x0, x1, y - 0.03, y + 0.03, z + h, z + h + 0.04, ALU, "metal")
        return
    # Iron: top + bottom rails and bars (front and both sides).
    t = 0.016
    m.box(x0, x1, y - 0.025, y + 0.025, z + h - 0.04, z + h, col, "metal")
    m.box(x0, x1, y - 0.015, y + 0.015, z + 0.1, z + 0.13, col, "metal", skip="lr")
    n = max(4, int((x1 - x0) / (0.14 if kind == "iron" else 0.24)))
    for i in range(n + 1):
        bar(m, x0 + 0.02 + (x1 - x0 - 0.04) * i / n, y, z + 0.13, z + h - 0.04, t, col)
    for xs in (x0 + 0.02, x1 - 0.02):
        m.box(xs - 0.02, xs + 0.02, y, 0, z + h - 0.04, z + h, col, "metal", skip="fb")
        ns = max(2, int(depth / 0.2))
        for i in range(1, ns):
            bar(m, xs, y + (0 - y) * i / ns, z + 0.1, z + h - 0.04, t, col)
    if kind == "iron_belly":   # curved-out look: a second, lower rail pushed outward
        m.box(x0, x1, y - 0.09, y - 0.05, z + 0.42, z + 0.46, col, "metal", skip="lr")


def corbel(m, x, depth, z, col, mat="trim", w=0.14):
    """Bracket under a balcony or bay: a triangular prism against the wall."""
    a, b, c = (x, 0, z), (x, -depth, z), (x, 0, z - depth * 0.8)
    a2, b2, c2 = (x + w, 0, z), (x + w, -depth, z), (x + w, 0, z - depth * 0.8)
    m.poly([a, b, c], (-1, 0, 0), col, mat)
    m.poly([a2, b2, c2], (1, 0, 0), col, mat)
    m.poly([b, b2, c2, c], (0, -1, -1), col, mat)


# --- Styles ---------------------------------------------------------------------

STYLES = {
    # Pera / Galata neoclassical apartment block.
    "levanten": dict(wall="plaster", ground="stone", win=(1.15, 0.72, 2.25), arch=("round", 0.0), depth=0.22,
                     frame=WHITE, sur=(0.13, 0.06, CREAM, True), ped=None, shut=None, mull=1, transom=2.0,
                     bal=("iron_belly", 0.75, 2.2, IRON, "corbel"), bay="angled", shop="arch", accent=CREAM),
    # Art nouveau: segmental heads, paired lights, bowed iron.
    "artnouveau": dict(wall="plaster", ground="plaster", win=(1.55, 0.8, 2.2), arch=("segmental", 0.28), depth=0.2,
                       frame=(0.82, 0.8, 0.72), sur=(0.16, 0.05, WHITE, False), ped=None, shut=None, mull=1, transom=1.95,
                       bal=("iron_belly", 0.7, 2.5, (0.1, 0.16, 0.14), "corbel"), bay="box", shop="segmental", accent=WHITE),
    # Ottoman timber house: boards, tall sash windows, cumba on brackets.
    "ahsap": dict(wall="wood", ground="wood", win=(0.82, 0.85, 2.45), arch=("rect", 0.0), depth=0.09,
                  frame=WHITE, sur=(0.09, 0.035, WHITE, False), ped="flat", shut=None, mull=0, transom=1.7,
                  bal=("iron", 0.55, 1.9, WOOD_D, "wood"), bay="cumba", shop="timber", accent=WHITE, pair=True),
    # 1960s apartment: wide three-light windows, rendered balcony parapets.
    "apartman60": dict(wall="plaster", ground="tile", win=(1.9, 0.95, 2.35), arch=("rect", 0.0), depth=0.14,
                       frame=WHITE, sur=None, ped=None, shut=None, mull=2, transom=0.0,
                       bal=("solid", 1.1, 2.7, None, "slab"), bay="box", shop="plain", accent=CONCRETE, ac=True),
    # 1980s apartment: square aluminium windows, mosaic spandrel, railings.
    "apartman80": dict(wall="plaster", ground="plaster", win=(1.5, 1.0, 2.3), arch=("rect", 0.0), depth=0.12,
                       frame=ALU, sur=None, ped=None, shut=None, mull=1, transom=0.0, spandrel=True,
                       bal=("iron", 1.2, 2.8, (0.2, 0.2, 0.22), "slab"), bay="box", shop="plain", accent=(0.5, 0.56, 0.6), ac=True),
    # Contemporary: floor-to-ceiling glazing, glass balustrades, dark frames.
    "modern": dict(wall="panel", ground="panel", win=(2.3, 0.18, 2.85), arch=("rect", 0.0), depth=0.16,
                   frame=DARK, sur=None, ped=None, shut=None, mull=1, transom=0.0,
                   bal=("glass", 1.25, 2.9, None, "slab"), bay="box", shop="glass", accent=DARK),
    # Karakoy commercial han: ashlar stone, tripartite windows, deep reveals.
    "han": dict(wall="stone", ground="stone", win=(2.0, 0.85, 2.6), arch=("segmental", 0.2), depth=0.3,
                frame=(0.2, 0.22, 0.2), sur=(0.12, 0.05, STONE, True), ped=None, shut=None, mull=2, transom=2.05,
                bal=("iron", 0.5, 2.3, IRON, "corbel"), bay=None, shop="arch", accent=STONE),
    # Brick warehouse / workshop.
    "tugla": dict(wall="brick", ground="brick", win=(1.3, 0.9, 2.35), arch=("segmental", 0.22), depth=0.24,
                  frame=(0.16, 0.2, 0.18), sur=None, ped=None, shut=None, mull=1, transom=1.75, lintel=WHITE,
                  bal=("iron", 0.6, 2.0, IRON, "corbel"), bay=None, shop="segmental", accent=WHITE),
    # Office block: ribbon windows between spandrels.
    "ofis": dict(wall="concrete", ground="panel", win=(2.84, 0.95, 2.55), arch=("rect", 0.0), depth=0.1,
                 frame=ALU, sur=None, ped=None, shut=None, mull=2, transom=0.0,
                 bal=None, bay=None, shop="glass", accent=ALU, ribbon=True),
    # Plain rendered row house: shutters, small balconies, AC units.
    "sivali": dict(wall="plaster", ground="plaster", win=(1.05, 0.95, 2.3), arch=("rect", 0.0), depth=0.13,
                   frame=WHITE, sur=(0.07, 0.025, WHITE, False), ped=None, shut=GREEN, mull=1, transom=0.0,
                   bal=("iron", 0.8, 2.2, IRON, "slab"), bay="box", shop="plain", accent=WHITE, ac=True),
    # First National style: pointed arches, tile panels, wide eaves.
    "neoosmanli": dict(wall="plaster", ground="stone", win=(1.1, 0.8, 1.95), arch=("pointed", 0.55), depth=0.2,
                       frame=WOOD, sur=(0.11, 0.05, STONE, False), ped=None, shut=None, mull=1, transom=1.9, tile=True,
                       bal=("iron", 0.65, 2.1, IRON, "corbel"), bay="cumba", shop="pointed", accent=STONE),
    # Exposed concrete with vertical fins.
    "brutal": dict(wall="concrete", ground="concrete", win=(2.0, 1.05, 2.5), arch=("rect", 0.0), depth=0.32,
                   frame=DARK, sur=None, ped=None, shut=None, mull=2, transom=0.0, fins=True,
                   bal=("solid", 1.0, 2.6, CONCRETE, "slab"), bay=None, shop="plain", accent=CONCRETE),
}


def wall_mat(st, ground=False):
    return st["ground"] if ground else st["wall"]


def wcol(mat):
    """Vertex colour of tinted wall materials is the shade multiplied with the building tint."""
    return {"plaster": (1, 1, 1), "brick": (1, 1, 1), "wood": (1, 1, 1), "stone": (0.96, 0.95, 0.93),
            "tile": (0.78, 0.76, 0.72), "concrete": (0.66, 0.65, 0.62), "panel": (1, 1, 1)}[mat]


def extras(m, st, x0, x1, z0, zs, top):
    """Style-specific decoration around a standard window."""
    zt = max(z for _, z in top)
    if st.get("sur"):
        bw, proj, col, key = st["sur"]
        surround(m, x0, x1, z0, zs, top, bw, proj, col, keystone=key)
    else:
        m.box(x0 - 0.06, x1 + 0.06, -0.08, 0, z0 - 0.07, z0, st["accent"], "trim", skip="b")
    if st.get("ped"):
        pediment(m, x0, x1, zt + 0.12, 0.1, st["accent"], st["ped"])
    if st.get("lintel"):
        m.box(x0 - 0.18, x1 + 0.18, -0.03, 0, zt + 0.02, zt + 0.2, st["lintel"], "trim", skip="b")
    if st.get("tile"):
        m.rect_y(x0 - 0.05, x1 + 0.05, zt + 0.2, zt + 0.55, -0.012, TURQ, "tile")
        m.box(x0 - 0.1, x1 + 0.1, -0.03, 0, zt + 0.55, zt + 0.61, STONE, "trim", skip="b")
    if st.get("spandrel"):
        m.rect_y(x0, x1, z0 - 0.75, z0 - 0.1, -0.012, st["accent"], "tile")
    if st.get("fins"):
        for xf in (0.0, W - 0.16):
            m.box(xf, xf + 0.16, -0.38, 0, 0, H, CONCRETE, "concrete", skip="b")


def upper(st, variant):
    """One upper-floor bay. variant: a, b, balcony, bay."""
    m = Mesh()
    wm = wall_mat(st)
    wc = wcol(wm)
    ww, z0, z1 = st["win"]
    kind, rise = st["arch"]
    if variant == "bay" and st["bay"]:
        return bay_module(st)
    if variant == "balcony" and st["bal"]:
        bk, bdepth, door_w, bcol, support = st["bal"]
        ww = min(ww, 1.5) if not st.get("ribbon") else ww
        if st["win"][1] > 0.3:
            z0 = 0.06
    if variant == "b":
        ww = ww * (0.72 if ww > 1.4 else 1.0)
    x0, x1 = (W - ww) * 0.5, (W + ww) * 0.5
    if st.get("pair") and variant in ("a", "b"):
        # Two narrow sashes per bay.
        return paired(st, variant)
    r = rise if kind != "round" else ww * 0.5
    zs = z1 - (r if kind != "rect" else 0.0)
    top = arch_points(x0, x1, zs, r, kind)
    wall_with_opening(m, W, H, x0, x1, z0, zs, top, st["depth"], wc, wm,
                      reveal_col=wc if wm != "wood" else WHITE, reveal_mat=wm if wm != "wood" else "trim")
    is_door = variant == "balcony"
    tr = st["transom"] if kind == "rect" else zs
    glazing(m, x0, x1, z0, zs, top, st["depth"], st["frame"], mull=st["mull"] if ww > 1.0 else 0,
            transom=tr if tr > z0 + 0.5 and st["transom"] > 0.0 else 0.0,
            door_panel=0.5 if is_door and st["win"][1] > 0.3 else 0.0)
    extras(m, st, x0, x1, z0 if not is_door else 0.0, zs, top)
    if st.get("shut") and not is_door:
        shutters(m, x0, x1, z0, z1, st["shut"] if variant == "a" else BLUE, closed=(variant == "b"))
    if st.get("ac") and variant == "b":
        ac_unit(m, x1 + 0.12 if x1 + 0.95 < W else 0.1, 0.25)
    if is_door:
        bk, bdepth, door_w, bcol, support = st["bal"]
        bx0, bx1 = (W - door_w) * 0.5, (W + door_w) * 0.5
        slab = CONCRETE if support != "wood" else WOOD_D
        m.box(bx0, bx1, -bdepth, 0, -0.14, 0.02, slab, "concrete" if support != "wood" else "trim", skip="b")
        if support == "corbel":
            corbel(m, bx0 + 0.12, bdepth * 0.85, -0.14, st["accent"])
            corbel(m, bx1 - 0.26, bdepth * 0.85, -0.14, st["accent"])
        elif support == "wood":
            corbel(m, bx0 + 0.08, bdepth * 0.9, -0.14, WOOD_D, w=0.08)
            corbel(m, bx1 - 0.16, bdepth * 0.9, -0.14, WOOD_D, w=0.08)
        railing(m, bx0, bx1, bdepth, 0.02, bk, bcol)
    return m


def paired(st, variant):
    m = Mesh()
    wm = wall_mat(st)
    wc = wcol(wm)
    ww, z0, z1 = st["win"]
    gap = 0.34
    xa0 = (W - 2 * ww - gap) * 0.5
    spans = [(xa0, xa0 + ww), (xa0 + ww + gap, xa0 + 2 * ww + gap)]
    # Wall: left, between, right, under, over.
    m.rect_y(0, spans[0][0], 0, H, 0, wc, wm)
    m.rect_y(spans[0][1], spans[1][0], 0, H, 0, wc, wm)
    m.rect_y(spans[1][1], W, 0, H, 0, wc, wm)
    for x0, x1 in spans:
        m.rect_y(x0, x1, 0, z0, 0, wc, wm)
        m.rect_y(x0, x1, z1, H, 0, wc, wm)
        d = st["depth"]
        m.poly([(x0, 0, z0), (x0, d, z0), (x0, d, z1), (x0, 0, z1)], (1, 0, 0), WHITE, "trim")
        m.poly([(x1, 0, z0), (x1, d, z0), (x1, d, z1), (x1, 0, z1)], (-1, 0, 0), WHITE, "trim")
        m.poly([(x0, 0, z0), (x1, 0, z0), (x1, d, z0), (x0, d, z0)], (0, 0, 1), WHITE, "trim")
        m.poly([(x0, 0, z1), (x1, 0, z1), (x1, d, z1), (x0, d, z1)], (0, 0, -1), WHITE, "trim")
        top = [(x0, z1), (x1, z1)]
        glazing(m, x0, x1, z0, z1, top, d, st["frame"], mull=0, transom=st["transom"], fw=0.055)
        surround(m, x0, x1, z0, z1, top, 0.08, 0.035, WHITE)
        if variant == "b":
            shutters(m, x0, x1, z0, z0 + (z1 - z0) * 0.55, WOOD, closed=True)   # lattice (kafes) on the lower sash
    pediment(m, spans[0][0], spans[1][1], z1 + 0.1, 0.07, WHITE, "flat")
    return m


def bay_module(st):
    """Projecting bay window (cumba) one storey high; stacks vertically."""
    m = Mesh()
    wm = wall_mat(st)
    wc = wcol(wm)
    kind = st["bay"]
    bw, depth = 2.3, (0.85 if kind == "cumba" else 0.7)
    x0, x1 = (W - bw) * 0.5, (W + bw) * 0.5
    m.rect_y(0, x0, 0, H, 0, wc, wm)
    m.rect_y(x1, W, 0, H, 0, wc, wm)
    ww, z0, z1 = st["win"]
    z0, z1 = max(z0, 0.8), min(z1, 2.5)
    fy = -depth
    inset = 0.45 if kind == "angled" else 0.0
    # Front face with two windows (or one wide), side faces with a narrow light each.
    fx0, fx1 = x0 + inset, x1 - inset
    lights = 2 if kind != "angled" else 1
    lw = (fx1 - fx0 - 0.3 * (lights + 1)) / lights
    xs = [fx0 + 0.3 + i * (lw + 0.3) for i in range(lights)]
    prev = fx0
    for lx in xs:
        m.rect_y(prev, lx, 0, H, fy, wc, wm)
        m.rect_y(lx, lx + lw, 0, z0, fy, wc, wm)
        m.rect_y(lx, lx + lw, z1, H, fy, wc, wm)
        d = fy + 0.08
        m.poly([(lx, fy, z0), (lx, d, z0), (lx, d, z1), (lx, fy, z1)], (1, 0, 0), wc, wm)
        m.poly([(lx + lw, fy, z0), (lx + lw, d, z0), (lx + lw, d, z1), (lx + lw, fy, z1)], (-1, 0, 0), wc, wm)
        m.poly([(lx, fy, z0), (lx + lw, fy, z0), (lx + lw, d, z0), (lx, d, z0)], (0, 0, 1), wc, wm)
        m.poly([(lx, fy, z1), (lx + lw, fy, z1), (lx + lw, d, z1), (lx, d, z1)], (0, 0, -1), wc, wm)
        # Glazing sits in y-shifted space: build at depth d.
        glazing(m, lx, lx + lw, z0, z1, [(lx, z1), (lx + lw, z1)], d, st["frame"], mull=0, transom=st["transom"], fw=0.055)
        m.box(lx - 0.06, lx + lw + 0.06, fy - 0.05, fy, z0 - 0.07, z0, st["accent"], "trim", skip="b")
        prev = lx + lw
    m.rect_y(prev, fx1, 0, H, fy, wc, wm)
    # Sides (angled bays slope back to the wall).
    for side, xa, xb in ((-1, x0, fx0), (1, x1, fx1)):
        n = (side, -0.6 if inset else 0.0, 0)
        m.poly([(xa, 0, 0), (xb, fy, 0), (xb, fy, H), (xa, 0, H)], n, wc, wm)
        if inset == 0.0:
            sz0, sz1 = z0, z1
            y0s, y1s = fy + 0.2, -0.2
            if y1s - y0s > 0.3:
                xg = xa + side * 0.004
                m.poly([(xg, y0s, sz0), (xg, y1s, sz0), (xg, y1s, sz1), (xg, y0s, sz1)], n, GLASS, "glass")
                for ya, yb in ((y0s - 0.05, y0s), (y1s, y1s + 0.05)):
                    m.poly([(xg + side * 0.004, ya, sz0 - 0.05), (xg + side * 0.004, yb, sz0 - 0.05),
                            (xg + side * 0.004, yb, sz1 + 0.05), (xg + side * 0.004, ya, sz1 + 0.05)], n, st["frame"], "trim")
    # Floor and top bands, underside.
    m.box(x0 - 0.04, x1 + 0.04, fy - 0.05, 0, -0.1, 0.06, st["accent"], "trim", skip="b") if inset == 0.0 else \
        m.poly([(x0, 0, 0), (fx0, fy, 0), (fx1, fy, 0), (x1, 0, 0)], (0, 0, -1), st["accent"], "trim")
    m.poly([(x0, 0, H), (fx0, fy, H), (fx1, fy, H), (x1, 0, H)], (0, 0, 1), st["accent"], "trim")
    if kind == "cumba":
        for cxp in (x0 + 0.1, (x0 + x1) * 0.5 - 0.05, x1 - 0.2):
            corbel(m, cxp, depth * 0.95, -0.1, WOOD_D, w=0.1)
    return m


def ground(st, variant):
    """Ground-floor bay. variant: shop, door, plain."""
    m = Mesh()
    wm = wall_mat(st, True)
    wc = wcol(wm)
    shop = st["shop"]
    if variant == "shop":
        kind = {"arch": "round", "segmental": "segmental", "pointed": "pointed"}.get(shop, "rect")
        x0, x1 = (0.3, W - 0.3) if kind != "rect" else (0.14, W - 0.14)
        z1 = 3.1 if shop != "glass" else 3.35
        r = {"round": (x1 - x0) * 0.5, "segmental": 0.38, "pointed": 0.8}.get(kind, 0.0)
        zs = z1 - r
        top = arch_points(x0, x1, zs, r, kind, seg=10)
        z0 = 0.5 if shop not in ("glass",) else 0.12
        wall_with_opening(m, W, HG, x0, x1, 0.0, zs, top, 0.28, wc, wm)
        # Stall riser under the display window, door-less shop front.
        m.box(x0, x1, 0.2, 0.28, 0.0, z0, st["accent"] if shop != "timber" else WOOD, "trim", skip="blru")
        glazing(m, x0, x1, z0, zs, top, 0.28, st["frame"] if shop != "timber" else WOOD, mull=1 if shop != "glass" else 0,
                transom=min(zs, 2.55), glass="shopglass", glass_col=(0.1, 0.12, 0.13), fw=0.06)
        if shop in ("arch", "segmental", "pointed"):
            surround(m, x0, x1, 0.0, zs, top, 0.14, 0.05, st["accent"], keystone=(shop == "arch"), sill=False)
        if shop == "timber":
            m.box(0.05, W - 0.05, -0.1, 0, 3.15, 3.4, WOOD, "trim", skip="b")
        return m
    if variant == "door":
        dw = 1.25 if st["wall"] != "wood" else 1.05
        x0, x1 = (W - dw) * 0.5, (W + dw) * 0.5
        kind, rise = st["arch"]
        z1 = 2.85
        r = {"round": dw * 0.5, "segmental": 0.2, "pointed": 0.5}.get(kind, 0.0)
        zs = z1 - r
        top = arch_points(x0, x1, zs, r, kind)
        wall_with_opening(m, W, HG, x0, x1, 0.0, zs, top, 0.25, wc, wm)
        door_col = {"wood": WOOD_D, "plaster": WOOD, "stone": (0.16, 0.2, 0.17), "brick": (0.14, 0.18, 0.2),
                    "concrete": DARK, "panel": DARK, "tile": (0.3, 0.2, 0.14)}[st["wall"]]
        glass_door = st["wall"] in ("panel", "concrete")
        if glass_door:
            glazing(m, x0, x1, 0.0, zs, top, 0.25, DARK, mull=1, transom=2.2, glass="shopglass")
        else:
            # Panelled leaves with a fanlight above 2.15 m.
            m.rect_y(x0, x1, 0.0, min(zs, 2.15), 0.25, door_col, "trim")
            cxd = (x0 + x1) * 0.5
            for px0, px1 in ((x0 + 0.1, cxd - 0.06), (cxd + 0.06, x1 - 0.1)):
                for pz0, pz1 in ((0.2, 0.95), (1.1, 2.0)):
                    m.rect_y(px0, px1, pz0, pz1, 0.235, tuple(c * 0.72 for c in door_col), "trim")
            m.box(cxd - 0.012, cxd + 0.012, 0.23, 0.25, 0.0, 2.15, tuple(c * 0.5 for c in door_col), "trim", skip="btu")
            m.box(cxd + 0.05, cxd + 0.09, 0.2, 0.25, 1.0, 1.12, BRASS, "metal", skip="b")
            if zs > 2.2 or len(top) > 2:
                glazing(m, x0, x1, 2.15, max(zs, 2.16), top, 0.25, door_col, mull=0)
        if st.get("sur"):
            bw, proj, col, key = st["sur"]
            surround(m, x0, x1, 0.0, zs, top, bw + 0.03, proj + 0.02, col, keystone=key, sill=False)
        else:
            m.box(x0 - 0.5, x1 + 0.5, -0.55, 0, z1 + 0.25, z1 + 0.35, st["accent"], "concrete", skip="b")   # canopy
        m.box(x0 - 0.15, x1 + 0.15, -0.32, 0, 0.0, 0.16, STONE, "stone", skip="bu")                           # step
        m.box(x0 + 0.02, x0 + 0.34, -0.02, 0, 1.3, 1.75, (0.7, 0.68, 0.62), "metal", skip="b") if st.get("ac") else None  # buzzer panel
        return m
    # plain: a small barred window in the plinth floor (or garage shutter).
    ww = 1.1
    x0, x1 = (W - ww) * 0.5, (W + ww) * 0.5
    z0, z1 = 1.35, 2.75
    kind, rise = st["arch"]
    r = {"round": ww * 0.5, "segmental": 0.18, "pointed": 0.4}.get(kind, 0.0)
    zs = z1 - r
    top = arch_points(x0, x1, zs, r, kind)
    wall_with_opening(m, W, HG, x0, x1, z0, zs, top, st["depth"], wc, wm)
    glazing(m, x0, x1, z0, zs, top, st["depth"], st["frame"], mull=1, transom=0.0)
    if st.get("sur"):
        bw, proj, col, key = st["sur"]
        surround(m, x0, x1, z0, zs, top, bw, proj, col, keystone=key)
    else:
        m.box(x0 - 0.06, x1 + 0.06, -0.08, 0, z0 - 0.07, z0, st["accent"], "trim", skip="b")
    # Iron window grille.
    for i in range(7):
        bar(m, x0 + 0.08 + (ww - 0.16) * i / 6, -0.03, z0 + 0.02, zs - 0.02, 0.011, IRON)
    m.box(x0, x1, -0.045, -0.015, z0 + 0.3, z0 + 0.33, IRON, "metal", skip="lr")
    m.box(x0, x1, -0.045, -0.015, zs - 0.3, zs - 0.27, IRON, "metal", skip="lr")
    return m


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    a = ap.parse_args(argv)

    bpy.ops.wm.read_factory_settings(use_empty=True)
    mat = bpy.data.materials.new("facade_kit")
    total = 0
    names = []
    for sid, st in STYLES.items():
        mods = {"g_shop": ground(st, "shop"), "g_door": ground(st, "door"), "g_plain": ground(st, "plain"),
                "u_a": upper(st, "a"), "u_b": upper(st, "b")}
        if st["bal"]:
            mods["u_balcony"] = upper(st, "balcony")
        if st["bay"]:
            mods["u_bay"] = upper(st, "bay")
        for mid, m in mods.items():
            ob = m.to_object("%s__%s" % (sid, mid))
            ob.data.materials.append(mat)
            tris = len(ob.data.polygons)
            total += tris
            names.append("%s %d" % (ob.name, tris))
    print("FACADE_KIT modules=%d triangles=%d" % (len(names), total))
    print("FACADE_KIT " + ", ".join(names))
    os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.gltf(filepath=os.path.abspath(a.out), export_format="GLB", export_yup=True,
                              export_apply=True, export_vertex_color="ACTIVE", export_all_vertex_colors=True,
                              export_active_vertex_color_when_no_material=True, export_materials="EXPORT",
                              export_normals=True, export_texcoords=True, use_selection=True)
    print("FACADE_KIT wrote", a.out, os.path.getsize(a.out), "bytes")


if __name__ == "__main__":
    main()
