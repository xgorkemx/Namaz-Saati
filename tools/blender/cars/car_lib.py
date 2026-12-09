"""Procedural car builder for Blender 5.3 (bpy, headless-safe, no operators).

A car is described by a design dict (see designs.py). The builder makes:
* Body: a lofted shell (cross-sections along the length) that is subdivided,
  given an inner trim shell (Solidify) and cut with wheel wells (Boolean).
  Glass, pillars, roof and window trim are regions of that one surface, so the
  glass sits flush like on a real car.
* Details conformed to the body by ray projection: lights (housing, LEDs,
  lens), grilles, intakes, vents, panel gaps, handles, plates.
* Mirrors, interior (seats, dashboard, steering wheel), roof rails, wing,
  exhaust tips.
* Four wheels (tyre with tread grooves, multi-spoke rim, lug nuts, centre
  cap, brake disc) and four fixed brake calipers.

Conventions: metres, Z up, car front toward -Y (glTF / Godot +Z after export),
driver (left-hand drive) on +X, origin on the ground at the wheelbase centre.
"""
import math

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree
from mathutils.geometry import delaunay_2d_cdt


# ----------------------------------------------------------------------------
# Small math helpers
# ----------------------------------------------------------------------------

def lerp(a, b, t):
    return a + (b - a) * t


def smoothstep(e0, e1, x):
    t = min(max((x - e0) / (e1 - e0), 0.0), 1.0)
    return t * t * (3.0 - 2.0 * t)


class Curve:
    """Monotone cubic (Fritsch-Carlson) curve through (s, value) keys."""

    def __init__(self, keys):
        keys = sorted(keys)
        self.x = [float(k[0]) for k in keys]
        self.y = [float(k[1]) for k in keys]
        n = len(keys)
        if n == 1:
            self.m = [0.0]
            return
        d = [(self.y[i + 1] - self.y[i]) / (self.x[i + 1] - self.x[i]) for i in range(n - 1)]
        m = [0.0] * n
        m[0], m[-1] = d[0], d[-1]
        for i in range(1, n - 1):
            if d[i - 1] * d[i] <= 0.0:
                m[i] = 0.0
            else:
                w1 = 2 * (self.x[i + 1] - self.x[i]) + (self.x[i] - self.x[i - 1])
                w2 = (self.x[i + 1] - self.x[i]) + 2 * (self.x[i] - self.x[i - 1])
                m[i] = (w1 + w2) / (w1 / d[i - 1] + w2 / d[i])
        self.m = m

    def __call__(self, s):
        x, y, m = self.x, self.y, self.m
        if len(x) == 1 or s <= x[0]:
            return y[0]
        if s >= x[-1]:
            return y[-1]
        i = 0
        while s > x[i + 1]:
            i += 1
        h = x[i + 1] - x[i]
        t = (s - x[i]) / h
        t2, t3 = t * t, t * t * t
        return ((2 * t3 - 3 * t2 + 1) * y[i] + (t3 - 2 * t2 + t) * h * m[i]
                + (-2 * t3 + 3 * t2) * y[i + 1] + (t3 - t2) * h * m[i + 1])


def chaikin(poly, iters=2, closed=True):
    """Corner-cutting smoothing for 2D outlines."""
    pts = [tuple(p) for p in poly]
    for _ in range(iters):
        out = []
        n = len(pts)
        rng = range(n) if closed else range(n - 1)
        if not closed:
            out.append(pts[0])
        for i in rng:
            a, b = pts[i], pts[(i + 1) % n]
            out.append((0.75 * a[0] + 0.25 * b[0], 0.75 * a[1] + 0.25 * b[1]))
            out.append((0.25 * a[0] + 0.75 * b[0], 0.25 * a[1] + 0.75 * b[1]))
        if not closed:
            out.append(pts[-1])
        pts = out
    return pts


def rounded_rect(cx, cy, w, h, r, seg=4):
    r = min(r, w / 2, h / 2)
    pts = []
    for (ox, oy, a0) in ((w / 2 - r, h / 2 - r, 0), (-w / 2 + r, h / 2 - r, 90),
                         (-w / 2 + r, -h / 2 + r, 180), (w / 2 - r, -h / 2 + r, 270)):
        for k in range(seg + 1):
            a = math.radians(a0 + 90 * k / seg)
            pts.append((cx + ox + r * math.cos(a), cy + oy + r * math.sin(a)))
    return pts


def ellipse(cx, cy, rx, ry, seg=24):
    return [(cx + rx * math.cos(2 * math.pi * k / seg), cy + ry * math.sin(2 * math.pi * k / seg))
            for k in range(seg)]


def point_in_poly(p, poly):
    x, y = p
    inside = False
    n = len(poly)
    for i in range(n):
        x1, y1 = poly[i]
        x2, y2 = poly[(i + 1) % n]
        if (y1 > y) != (y2 > y) and x < (x2 - x1) * (y - y1) / (y2 - y1) + x1:
            inside = not inside
    return inside


# ----------------------------------------------------------------------------
# Materials (Principled BSDF; names are the contract with the game)
# ----------------------------------------------------------------------------

def _srgb_to_lin(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def make_material(name, color=(0.5, 0.5, 0.5), metallic=0.0, roughness=0.5, coat=0.0,
                  coat_rough=0.03, transmission=0.0, ior=1.5, emission=None, emission_strength=0.0,
                  alpha=1.0, srgb=True, thin_wall=False):
    mat = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    col = tuple(_srgb_to_lin(c) for c in color) if srgb else tuple(color)
    bsdf.inputs["Base Color"].default_value = (*col, 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["IOR"].default_value = ior
    bsdf.inputs["Coat Weight"].default_value = coat
    bsdf.inputs["Coat Roughness"].default_value = coat_rough
    bsdf.inputs["Transmission Weight"].default_value = transmission
    if thin_wall and "Thin Wall" in bsdf.inputs:
        bsdf.inputs["Thin Wall"].default_value = True
    if emission is not None:
        e = tuple(_srgb_to_lin(c) for c in emission)
        bsdf.inputs["Emission Color"].default_value = (*e, 1.0)
        bsdf.inputs["Emission Strength"].default_value = emission_strength
    if alpha < 1.0:
        bsdf.inputs["Alpha"].default_value = alpha
        mat.surface_render_method = "BLENDED"
    mat.diffuse_color = (*col, 1.0)
    return mat


def build_materials(D):
    """Returns {name: material}. Colours are sRGB 0..1."""
    p = D["paint"]
    caliper = D.get("caliper_color", (0.75, 0.05, 0.04))
    rim = D.get("rim", {})
    mats = {
        "Paint": make_material("Paint", p["color"], p.get("metallic", 0.0), p.get("roughness", 0.32),
                               coat=1.0, coat_rough=0.03),
        # Second body colour (two-tone roofs, stripes); defaults to the paint.
        "Paint2": make_material("Paint2", D.get("paint2", p)["color"], D.get("paint2", p).get("metallic", 0.0),
                                D.get("paint2", p).get("roughness", 0.32), coat=1.0, coat_rough=0.03),
        "Glass": make_material("Glass", D.get("glass_tint", (0.80, 0.86, 0.86)), 0.0, 0.0, transmission=1.0,
                               ior=1.5, thin_wall=True),
        "Trim": make_material("Trim", (0.03, 0.03, 0.035), 0.0, 0.18, coat=0.5),
        "TrimMatte": make_material("TrimMatte", (0.035, 0.035, 0.04), 0.0, 0.62),
        "Chrome": make_material("Chrome", (0.95, 0.95, 0.96), 1.0, 0.06),
        "Aluminium": make_material("Aluminium", (0.86, 0.87, 0.88), 1.0, 0.28),
        "WheelWell": make_material("WheelWell", (0.025, 0.025, 0.025), 0.0, 0.9),
        "Underbody": make_material("Underbody", (0.03, 0.03, 0.03), 0.0, 0.85),
        "Gap": make_material("Gap", (0.015, 0.015, 0.015), 0.0, 0.6),
        "Carbon": make_material("Carbon", (0.04, 0.04, 0.045), 0.0, 0.3, coat=1.0, coat_rough=0.02),
        "Tire": make_material("Tire", (0.157, 0.157, 0.157), 0.0, 0.85),
        "TireSidewall": make_material("TireSidewall", (0.13, 0.13, 0.13), 0.0, 0.72),
        "Rim": make_material("Rim", rim.get("color", (0.35, 0.36, 0.38)), rim.get("metallic", 1.0),
                             rim.get("roughness", 0.32), coat=rim.get("coat", 0.0)),
        "RimAccent": make_material("RimAccent", rim.get("accent", (0.82, 0.83, 0.85)), 1.0, 0.18),
        "BrakeDisc": make_material("BrakeDisc", (0.56, 0.56, 0.57), 1.0, 0.42),
        "Caliper": make_material("Caliper", caliper, 0.0, 0.28, coat=1.0),
        "LightHousing": make_material("LightHousing", (0.28, 0.29, 0.31), 1.0, 0.16),
        "LightLens": make_material("LightLens", (0.95, 0.96, 0.97), 0.0, 0.02, transmission=1.0, thin_wall=True),
        "Headlight": make_material("Headlight", (1.0, 1.0, 1.0), 0.0, 0.2, emission=(1.0, 0.97, 0.92),
                                   emission_strength=12.0),
        "TailLight": make_material("TailLight", (0.55, 0.02, 0.02), 0.0, 0.25, emission=(1.0, 0.06, 0.03),
                                   emission_strength=5.0),
        "TailLens": make_material("TailLens", (0.75, 0.05, 0.05), 0.0, 0.05, transmission=0.85, thin_wall=True),
        "Indicator": make_material("Indicator", (1.0, 0.55, 0.1), 0.0, 0.2, emission=(1.0, 0.5, 0.05),
                                   emission_strength=0.5),
        "Mirror": make_material("Mirror", (0.92, 0.93, 0.95), 1.0, 0.02),
        "Interior": make_material("Interior", (0.06, 0.06, 0.065), 0.0, 0.55),
        "InteriorAccent": make_material("InteriorAccent", D.get("interior_accent", (0.45, 0.08, 0.07)),
                                        0.0, 0.6),
        "Screen": make_material("Screen", (0.02, 0.02, 0.03), 0.0, 0.05, emission=(0.25, 0.45, 0.75),
                                emission_strength=1.2),
        "Plate": make_material("Plate", (0.92, 0.92, 0.9), 0.0, 0.35),
    }
    return mats


# ----------------------------------------------------------------------------
# Mesh helpers
# ----------------------------------------------------------------------------

def link(ob, coll=None):
    (coll or bpy.context.scene.collection).objects.link(ob)
    return ob


def mesh_object(name, verts, faces, mats=None, face_mats=None, smooth=True):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(v) for v in verts], [], [tuple(f) for f in faces])
    me.validate()
    me.update()
    ob = bpy.data.objects.new(name, me)
    if mats:
        for m in mats:
            me.materials.append(m)
        if face_mats is not None:
            me.polygons.foreach_set("material_index", face_mats)
    if smooth:
        me.shade_smooth()
    return link(ob)


def bm_object(name, bm, mat=None, smooth=True):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    if mat is not None:
        me.materials.append(mat)
    if smooth:
        me.shade_smooth()
    return link(ob)


def apply_modifiers(ob):
    """Bakes the modifier stack into the mesh (no operators)."""
    dg = bpy.context.evaluated_depsgraph_get()
    new_me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg))
    old = ob.data
    names = [m.name for m in ob.modifiers]
    for n in names:
        ob.modifiers.remove(ob.modifiers[n])
    ob.data = new_me
    bpy.data.meshes.remove(old)
    return ob


def subdivide(ob, levels):
    if levels <= 0:
        return ob
    m = ob.modifiers.new("Subsurf", "SUBSURF")
    m.levels = levels
    m.render_levels = levels
    m.use_limit_surface = True
    m.use_creases = True
    return apply_modifiers(ob)


def join(objs, name):
    """Joins mesh objects into one (materials merged by name)."""
    objs = [o for o in objs if o is not None]
    bm = bmesh.new()
    mats = []
    for o in objs:
        me = o.data
        remap = []
        for m in me.materials:
            if m not in mats:
                mats.append(m)
            remap.append(mats.index(m))
        tmp = me.copy()
        tmp.transform(o.matrix_world)
        if remap:
            idx = [0] * len(tmp.polygons)
            tmp.polygons.foreach_get("material_index", idx)
            tmp.polygons.foreach_set("material_index", [remap[i] if i < len(remap) else 0 for i in idx])
        bm.from_mesh(tmp)
        bpy.data.meshes.remove(tmp)
    for o in objs:
        me = o.data
        bpy.data.objects.remove(o)
        if me.users == 0:
            bpy.data.meshes.remove(me)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for m in mats:
        me.materials.append(m)
    ob = bpy.data.objects.new(name, me)
    return link(ob)


def revolve(profile, segs, mat_ids=None, angle0=0.0):
    """Revolves (r, x) profile points around the X axis.
    Points with r == 0 become a single pole vertex (no zero-length edges).
    Returns verts, faces, face_mats (mat_ids per profile segment)."""
    verts, faces, fm = [], [], []
    n = len(profile)
    idx = []  # idx[i] -> list of vertex indices around the ring (len 1 for poles)
    for (r, x) in profile:
        if r < 1e-7:
            verts.append((x, 0.0, 0.0))
            idx.append([len(verts) - 1] * segs)
        else:
            ring = []
            for k in range(segs):
                a = angle0 + 2 * math.pi * k / segs
                verts.append((x, r * math.cos(a), r * math.sin(a)))
                ring.append(len(verts) - 1)
            idx.append(ring)
    for i in range(n - 1):
        A, B = idx[i], idx[i + 1]
        pa, pb = profile[i][0] < 1e-7, profile[i + 1][0] < 1e-7
        if pa and pb:
            continue
        for k in range(segs):
            k2 = (k + 1) % segs
            if pa:
                faces.append((A[0], B[k], B[k2]))
            elif pb:
                faces.append((A[k], B[0], A[k2]))
            else:
                faces.append((A[k], B[k], B[k2], A[k2]))
            fm.append(mat_ids[i] if mat_ids else 0)
    return verts, faces, fm


def box_bm(bm, center, size, rot=None):
    m = Matrix.Translation(Vector(center))
    if rot is not None:
        m = m @ rot.to_4x4()
    m = m @ Matrix.Diagonal((*size, 1.0))
    bmesh.ops.create_cube(bm, size=1.0, matrix=m)


def rounded_box(name, center, size, mat, rot=None, levels=2, bevel=0.0):
    """A soft box: cube subdivided (Catmull-Clark) -> pillow-like seat parts."""
    bm = bmesh.new()
    box_bm(bm, (0, 0, 0), size)
    if bevel > 0:
        bmesh.ops.bevel(bm, geom=bm.edges[:], offset=bevel, segments=1, affect="EDGES", profile=0.5)
    ob = bm_object(name, bm, mat)
    ob = subdivide(ob, levels)
    mw = Matrix.Translation(Vector(center))
    if rot is not None:
        mw = mw @ rot.to_4x4()
    ob.data.transform(mw)
    return ob


# ----------------------------------------------------------------------------
# Body loft
# ----------------------------------------------------------------------------

UPPER_N = 12  # upper profile points (shoulder -> roof centre), excluding shoulder


class Body:
    def __init__(self, D):
        self.D = D
        c = D["curves"]
        self.L = D["length"]
        self.axle_r, self.axle_f = D["axle_r"], D["axle_f"]
        self.s_mid = 0.5 * (self.axle_r + self.axle_f)
        self.zb = Curve(c["z_bot"])
        self.hw = Curve(c["hw"])
        self.zw = Curve(c["z_wide"])
        self.zs = Curve(c["z_sh"])
        self.hs = Curve(c["hw_sh"])
        self.top = Curve(c["top"])
        self.cab = Curve(c["cab"])
        self.hr = Curve(c["hw_roof"])
        # Optional raised centre panel on the hood (power dome), metres by s.
        self.dome = Curve(c["hood_dome"]) if "hood_dome" in c else None
        self.flare = D.get("flare", 0.0)
        self.flare_len = D.get("flare_len", 0.42)
        self.bow = D.get("glass_bow", 0.012)

    def y(self, s):
        """World Y of a length station (front is -Y)."""
        return -(s - self.s_mid)

    def s_of(self, y):
        return self.s_mid - y

    def flare_at(self, s):
        f = 0.0
        for ax in (self.axle_r, self.axle_f):
            f += self.flare * math.exp(-((s - ax) / self.flare_len) ** 2)
        return f

    def half_profile(self, s):
        zb, zw, zs, zt = self.zb(s), self.zw(s), self.zs(s), self.top(s)
        fl = self.flare_at(s)
        hw = self.hw(s) + fl
        hs = min(self.hs(s) + fl * 0.75, hw - 0.004)
        g = min(max(self.cab(s), 0.0), 1.0)
        hr = min(self.hr(s), hs - 0.09)
        k = min(1.0, hw / 0.8)
        zw = min(max(zw, zb + 0.13), zs - 0.1)
        lower = [
            (0.0, zb),
            (0.55 * hw, zb),
            (hw - 0.11 * k, zb + 0.004),
            (hw - 0.035 * k, zb + 0.03),
            (hw - 0.008 * k, zb + 0.09),
            (hw, zw),
            (lerp(hw, hs, 0.42) + 0.012 * k, lerp(zw, zs, 0.52)),
            (hs + 0.006 * k, zs - 0.014),
            (hs, zs),
        ]
        # Deck (hood / trunk / engine cover) shape.
        deck = []
        dome = max(self.dome(s), 0.0) if self.dome else 0.0
        for i in range(1, UPPER_N + 1):
            u = i / UPPER_N
            x = hs * (1.0 - u)
            z = zs + (zt - zs) * (1.0 - (1.0 - u) ** 2.4)
            if dome > 0.0:
                # flat-topped dome with two crisp shoulders (hood creases)
                z += dome * smoothstep(0.64 * hs, 0.44 * hs, x)
            deck.append((x, z))
        # Greenhouse shape.
        h = max(zt - zs, 0.0)
        cab = [(hs - 0.035, zs + min(0.02, 0.1 * h))]
        gb = (hs - 0.065, zs + min(0.035, 0.2 * h))
        gt = (hr + 0.045, zt - min(self.D.get("gt_drop", 0.075), 0.3 * h))
        for t in (0.0, 1 / 3, 2 / 3, 1.0):
            bow = self.bow * math.sin(math.pi * t) * min(1.0, h / 0.3)
            cab.append((lerp(gb[0], gt[0], t) + bow, lerp(gb[1], gt[1], t)))
        cab.append((hr + 0.018, zt - min(self.D.get("rail_drop", 0.028), 0.12 * h)))
        cab.append((hr - 0.02, zt - min(0.008, 0.04 * h)))
        for i in range(1, 6):
            v = i / 5
            x = (hr - 0.02) * (1.0 - v)
            cab.append((x, zt - 0.028 * (x / max(hr, 0.1)) ** 2 * min(1.0, h / 0.2)))
        upper = [(lerp(d[0], c_[0], g), lerp(d[1], c_[1], g)) for d, c_ in zip(deck, cab)]
        return lower + upper, g

    def stations(self):
        D = self.D
        L = self.L
        n = D.get("stations", 64)
        ss = set()
        for i in range(n + 1):
            u = i / n
            ss.add(round(L * (0.5 - 0.5 * math.cos(math.pi * u)), 4))  # dense at the ends
        for v in D["markers"].values():
            if isinstance(v, (list, tuple)):
                for x in v:
                    ss.add(round(x, 4))
            else:
                ss.add(round(v, 4))
        M = D["markers"]
        fr = D.get("frit", 0.05)
        for key in ("cowl", "ws_top", "roof_rear", "deck"):
            for d in (-fr, fr):
                ss.add(round(M[key] + d, 4))
        out = sorted(x for x in ss if 0.0 <= x <= L)
        merged = [out[0]]
        for x in out[1:]:
            if x - merged[-1] > 0.008:
                merged.append(x)
        return merged

    # Face region -> material name
    def face_material(self, s, k_lower, k_upper, g):
        """k_lower: segment index in the lower profile (or None);
        k_upper: segment index in the upper profile (0 = shoulder->belt)."""
        D, M = self.D, self.D["markers"]
        if k_upper is None:
            return "Underbody" if k_lower is not None and k_lower <= 1 else "Paint"
        if g < 0.5 or k_upper == 0:
            return "Paint"
        if not (M["deck"] < s < M["cowl"]):
            return "Paint"
        belt = D.get("belt_trim", "Trim")
        frame = D.get("frame_trim", "Trim")
        roof = D.get("roof_mat", "Paint")
        frit = D.get("frit", 0.05)
        if k_upper == 1:
            return belt
        side = 2 <= k_upper <= 4
        if k_upper == 5:
            return frame
        if k_upper == 6:
            return D.get("rail_mat", roof)
        top = k_upper >= 7
        if top:
            if s > M["ws_top"]:  # windshield
                near = min(s - M["ws_top"], M["cowl"] - s)
                return "Trim" if near < frit or k_upper == 7 else "Glass"
            if s > M["roof_rear"]:
                return roof
            near = min(M["roof_rear"] - s, s - M["deck"])  # rear window
            return "Trim" if near < frit or k_upper == 7 else "Glass"
        # side glass band
        if s > M.get("side_front", M["cowl"]):
            return D.get("a_pillar", "Trim")
        for (a, b) in D.get("pillars", []):
            if a <= s <= b:
                return D.get("pillar_mat", "Trim")
        if s < M["side_rear"]:
            return D.get("c_pillar", "Paint")
        return "Glass"

    def build(self, mats):
        st = self.stations()
        rings = []
        gs = []
        for s in st:
            half, g = self.half_profile(s)
            rings.append(half)
            gs.append(g)
        n_half = len(rings[0])  # bottom centre ... top centre
        n_low = 9
        # Full ring: right side (+x) up from bottom centre to top centre, then
        # left side back down (excluding the two centre points).
        ring_len = 2 * n_half - 2
        verts = []
        for s, half in zip(st, rings):
            y = self.y(s)
            right = [(x, y, z) for (x, z) in half]
            left = [(-x, y, z) for (x, z) in reversed(half[1:-1])]
            verts.extend(right + left)

        def seg_info(j):
            """Ring edge j (between ring vertex j and j+1) -> (k_lower, k_upper)."""
            jj = j if j < n_half - 1 else ring_len - 1 - j
            if jj < n_low - 1:
                return jj, None
            return None, jj - (n_low - 1)

        names = list(mats.keys())
        faces, fmats = [], []
        for i in range(len(st) - 1):
            a0, b0 = i * ring_len, (i + 1) * ring_len
            s_mid = 0.5 * (st[i] + st[i + 1])
            g = 0.5 * (gs[i] + gs[i + 1])
            for j in range(ring_len):
                j2 = (j + 1) % ring_len
                # Winding: outward normals (stations go rear -> front = -Y).
                faces.append((a0 + j, a0 + j2, b0 + j2, b0 + j))
                kl, ku = seg_info(j)
                fmats.append(names.index(self.face_material(s_mid, kl, ku, g)))
        # End caps: concentric rings toward the centroid, bulging outward.
        for end, sign in ((0, 1.0), (len(st) - 1, -1.0)):
            base = end * ring_len
            ring = [Vector(verts[base + j]) for j in range(ring_len)]
            c = sum(ring, Vector()) / ring_len
            prev = list(range(base, base + ring_len))
            for f, bulge in ((0.93, 0.010), (0.75, 0.024), (0.48, 0.034), (0.22, 0.04)):
                cur = []
                for j in range(ring_len):
                    p = c + (ring[j] - c) * f
                    p.y += sign * bulge
                    verts.append(tuple(p))
                    cur.append(len(verts) - 1)
                for j in range(ring_len):
                    j2 = (j + 1) % ring_len
                    if sign > 0:  # rear cap faces +Y
                        faces.append((prev[j2], prev[j], cur[j], cur[j2]))
                    else:
                        faces.append((prev[j], prev[j2], cur[j2], cur[j]))
                    fmats.append(names.index("Paint"))
                prev = cur
            cp = c.copy()
            cp.y += sign * 0.042
            verts.append(tuple(cp))
            ci = len(verts) - 1
            for j in range(ring_len):
                j2 = (j + 1) % ring_len
                faces.append((prev[j2], prev[j], ci) if sign > 0 else (prev[j], prev[j2], ci))
                fmats.append(names.index("Paint"))
        ob = mesh_object("Body", verts, faces, list(mats.values()), fmats)
        me = ob.data
        bm = bmesh.new()
        bm.from_mesh(me)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        # Character line at the shoulder (consumed by the applied subdivision).
        cl = bm.edges.layers.float.get("crease_edge") or bm.edges.layers.float.new("crease_edge")
        n_ring_verts = len(st) * ring_len
        sh_col = n_low - 1
        for e in bm.edges:
            a, b = e.verts[0].index, e.verts[1].index
            if a >= n_ring_verts or b >= n_ring_verts:
                continue
            ja, jb = a % ring_len, b % ring_len
            if ja != jb:
                continue  # only longitudinal edges
            jj = ja if ja < n_half else ring_len - ja
            if jj == sh_col:
                e[cl] = self.D.get("shoulder_crease", 0.5)
        bm.to_mesh(me)
        bm.free()
        self.ring_len = ring_len
        self.n_half = n_half
        self.st = st
        return ob


# ----------------------------------------------------------------------------
# Ray-projected details ("decals with depth")
# ----------------------------------------------------------------------------

class Projector:
    """Projects 2D outlines in a view plane onto the body surface."""

    VIEWS = {
        # name: (axis_a, axis_b, ray_dir)   a/b are world-axis indices
        "front": ("x", "z", Vector((0, 1, 0))),
        "rear": ("x", "z", Vector((0, -1, 0))),
        "right": ("y", "z", Vector((-1, 0, 0))),
        "left": ("y", "z", Vector((1, 0, 0))),
        "top": ("x", "y", Vector((0, 0, -1))),
    }

    def __init__(self, body_ob, body: Body):
        dg = bpy.context.evaluated_depsgraph_get()
        self.bvh = BVHTree.FromObject(body_ob, dg)
        self.body = body

    def _world(self, view, a, b):
        """2D view coords -> a point well outside the car + ray dir.
        front/rear: a=x, b=z ; right/left: a=s (length station), b=z ;
        top: a=x, b=s."""
        if view in ("front", "rear"):
            y = -6.0 if view == "front" else 6.0
            return Vector((a, y, b)), self.VIEWS[view][2]
        if view in ("right", "left"):
            x = 4.0 if view == "right" else -4.0
            return Vector((x, self.body.y(a), b)), self.VIEWS[view][2]
        if view == "top":
            return Vector((a, self.body.y(b), 6.0)), self.VIEWS[view][2]
        if isinstance(view, tuple):  # (origin_fn, dir)
            fn, d = view
            return fn(a, b), d
        raise ValueError(view)

    def hit(self, view, a, b):
        o, d = self._world(view, a, b)
        loc, nor, _i, _dist = self.bvh.ray_cast(o, d)
        return loc, nor

    def _center2d(self, view):
        if view in ("front", "rear"):
            return (0.0, 0.55)
        if view in ("right", "left"):
            return (self.body.s_mid, 0.6)
        return (0.0, self.body.s_mid)

    def hit_or_edge(self, view, a, b):
        """Ray hit; a ray that misses the silhouette walks toward the car's
        centre until it hits (so outlines that overhang the edge wrap onto it)."""
        d = self._world(view, a, b)[1]
        loc, nor = self.hit(view, a, b)
        if loc is not None and -nor.dot(d) > 0.2:
            return loc, nor, False
        ca, cb = self._center2d(view)
        da, db = ca - a, cb - b
        ln = math.hypot(da, db) or 1.0
        for k in range(1, 80):
            t = 0.004 * k
            loc, nor = self.hit(view, a + da / ln * t, b + db / ln * t)
            if loc is not None and -nor.dot(d) > 0.2:
                return loc, nor, True
        o, d = self._world(view, a, b)
        loc, nor, _i, _d = self.bvh.find_nearest(o)
        return loc, nor, True

    def _project_bm(self, bm, view, lift):
        bad = 0
        nrm = {}
        for v in bm.verts:
            loc, nor, miss = self.hit_or_edge(view, v.co.x, v.co.y)
            bad += miss
            v.co = loc + nor * lift
            nrm[v] = nor
        # Faces that span convex curvature cut below the lift height: inflate
        # their vertices until every face clears the surface by ~lift.
        if lift > 0:
            for _ in range(4):
                extra = {}
                for f in bm.faces:
                    c = f.calc_center_median()
                    loc, nor, _i, _d = self.bvh.find_nearest(c)
                    if loc is None:
                        continue
                    d = (c - loc).dot(nor)
                    if d < lift * 0.85:
                        for v in f.verts:
                            extra[v] = max(extra.get(v, 0.0), lift - d)
                if not extra:
                    break
                for v, e in extra.items():
                    v.co += nrm[v] * e
        return bad

    def _instances(self, view, poly, mirror):
        """(view, poly, tag) per side. Mirroring flips x for front/rear/top
        views and swaps right/left for side views."""
        out = [(view, list(poly), "R")]
        if mirror:
            if view in ("right", "left"):
                out.append(("left" if view == "right" else "right", list(reversed(poly)), "L"))
            else:
                out.append((view, [(-p[0], p[1]) for p in reversed(poly)], "L"))
        return out

    @staticmethod
    def _fill_bm(poly, spacing):
        """Even triangulation of a 2D outline: resampled boundary + interior
        grid, constrained Delaunay (inside only)."""
        bnd = []
        n = len(poly)
        for i in range(n):
            a, b = poly[i], poly[(i + 1) % n]
            k = max(1, int(math.dist(a, b) / spacing))
            for j in range(k):
                t = j / k
                bnd.append((lerp(a[0], b[0], t), lerp(a[1], b[1], t)))
        clean = [bnd[0]]
        for p in bnd[1:]:
            if math.dist(p, clean[-1]) > spacing * 0.25:
                clean.append(p)
        if math.dist(clean[0], clean[-1]) < spacing * 0.25:
            clean.pop()
        bnd = clean
        xs = [p[0] for p in bnd]
        ys = [p[1] for p in bnd]
        pts = list(bnd)
        x = min(xs) + spacing * 0.5
        while x < max(xs):
            y = min(ys) + spacing * 0.5
            while y < max(ys):
                if point_in_poly((x, y), bnd) and min(math.dist((x, y), q) for q in bnd) > spacing * 0.6:
                    pts.append((x, y))
                y += spacing
            x += spacing
        out = delaunay_2d_cdt([Vector(p) for p in pts], [], [list(range(len(bnd)))], 1, 1e-7)
        bm = bmesh.new()
        vs = [bm.verts.new((v.x, v.y, 0.0)) for v in out[0]]
        for f in out[2]:
            try:
                bm.faces.new([vs[i] for i in f])
            except ValueError:
                pass
        for v in [v for v in bm.verts if not v.link_faces]:
            bm.verts.remove(v)
        return bm

    def _add_skirt(self, bm, boundary_edges):
        """Side walls from a raised sheet down into the body surface."""
        base = {}
        for e in boundary_edges:
            for v in e.verts:
                if v not in base:
                    loc, nor, _i, _d = self.bvh.find_nearest(v.co)
                    co = (loc - nor * 0.0015) if loc is not None else v.co.copy()
                    base[v] = bm.verts.new(co)
        for e in boundary_edges:
            a_, b_ = e.verts
            try:
                bm.faces.new((a_, b_, base[b_], base[a_]))
            except ValueError:
                pass

    def patch(self, name, outline, view, mat, lift=0.0018, density=None, skirt=False, mirror=False,
              extra_mats=None):
        """Filled outline projected onto the body, lifted along the normal.
        `skirt` adds side walls down to the surface (for raised covers)."""
        objs = []
        for (v_, poly, tag) in self._instances(view, outline, mirror):
            size = max(max(p[0] for p in poly) - min(p[0] for p in poly),
                       max(p[1] for p in poly) - min(p[1] for p in poly))
            spacing = density or min(max(0.006, size / 40.0), 0.015)
            bm = self._fill_bm(poly, spacing)
            if not bm.faces:
                bm.free()
                continue
            boundary_edges = [e for e in bm.edges if e.is_boundary]
            self._project_bm(bm, v_, lift)
            if skirt:
                self._add_skirt(bm, boundary_edges)
            bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
            ob = bm_object(f"{name}_{tag}", bm, mat, smooth=True)
            face_out(ob, self.bvh)
            objs.append(ob)
        return objs

    def strip(self, name, polyline, width, view, mat, lift=0.0018, step=0.01, mirror=False, closed=False,
              skirt=False):
        """A ribbon of constant width along a 2D polyline, projected."""
        objs = []
        src = list(polyline) + ([polyline[0]] if closed else [])
        for (v_, poly, tag) in self._instances(view, src, mirror):
            pts = []
            for i in range(len(poly) - 1):
                a, b = poly[i], poly[i + 1]
                n = max(1, int(math.dist(a, b) / step))
                for k in range(n):
                    t = k / n
                    pts.append((lerp(a[0], b[0], t), lerp(a[1], b[1], t)))
            pts.append(poly[-1])
            bm = bmesh.new()
            left, right = [], []
            for i, p in enumerate(pts):
                q0 = pts[max(i - 1, 0)]
                q1 = pts[min(i + 1, len(pts) - 1)]
                tx, ty = q1[0] - q0[0], q1[1] - q0[1]
                ln = math.hypot(tx, ty) or 1.0
                nx, ny = -ty / ln, tx / ln
                left.append(bm.verts.new((p[0] + nx * width / 2, p[1] + ny * width / 2, 0)))
                right.append(bm.verts.new((p[0] - nx * width / 2, p[1] - ny * width / 2, 0)))
            for i in range(len(pts) - 1):
                try:
                    bm.faces.new((left[i], right[i], right[i + 1], left[i + 1]))
                except ValueError:
                    pass
            boundary_edges = [e for e in bm.edges if e.is_boundary]
            self._project_bm(bm, v_, lift)
            if skirt:
                self._add_skirt(bm, boundary_edges)
                bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
            ob = bm_object(f"{name}_{tag}", bm, mat)
            face_out(ob, self.bvh)
            objs.append(ob)
        return objs


def recalc_normals(ob):
    """Consistent outward normals for a closed mesh."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.to_mesh(ob.data)
    bm.free()


def orient_outward(ob, direction):
    """Flips all faces if most of them face against `direction`."""
    me = ob.data
    tot = sum(p.normal.dot(direction) * p.area for p in me.polygons)
    if tot < 0:
        bm = bmesh.new()
        bm.from_mesh(me)
        bmesh.ops.reverse_faces(bm, faces=bm.faces[:])
        bm.to_mesh(me)
        bm.free()


# ----------------------------------------------------------------------------
# Wheels
# ----------------------------------------------------------------------------

def tire_profile(R, r_rim, w):
    """(r, x) points from the inner bead over the tread to the outer bead."""
    hw = w / 2
    side_h = R - r_rim
    pts = [
        (r_rim + 0.004, -hw + 0.012),
        (r_rim + 0.25 * side_h, -hw - 0.004),
        (r_rim + 0.6 * side_h, -hw - 0.008),
        (R - 0.028, -hw - 0.002),
        (R - 0.010, -hw + 0.012),
        (R - 0.002, -hw + 0.032),
    ]
    # Tread with 4 circumferential grooves.
    grooves = [-0.3, -0.1, 0.1, 0.3]
    xs = [-hw + 0.04]
    for g in grooves:
        gx = g * w
        xs += [gx - 0.007, gx - 0.006, gx + 0.006, gx + 0.007]
    xs.append(hw - 0.04)
    tread = []
    for i, x in enumerate(xs):
        in_groove = any(abs(x - g * w) < 0.0065 for g in grooves)
        tread.append((R - (0.009 if in_groove else 0.0), x))
    pts += tread
    pts += [
        (R - 0.002, hw - 0.032),
        (R - 0.010, hw - 0.012),
        (R - 0.028, hw + 0.002),
        (r_rim + 0.6 * side_h, hw + 0.008),
        (r_rim + 0.25 * side_h, hw + 0.004),
        (r_rim + 0.004, hw - 0.012),
    ]
    mat_ids = []
    for i in range(len(pts) - 1):
        x0, x1 = pts[i][1], pts[i + 1][1]
        on_tread = abs(x0) < hw - 0.02 and abs(x1) < hw - 0.02
        mat_ids.append(0 if on_tread else 1)
    return pts, mat_ids


def build_wheel(name, D, mats, front=True):
    """Wheel centred at the origin, axis X, outer face toward +X."""
    W = D["wheel"]
    R = W["radius"]
    w = W["width_f"] if front else W["width_r"]
    r_rim = W["rim_radius"]
    hw = w / 2
    parts = []
    segs = W.get("segments", 72)
    # Tyre
    prof, mids = tire_profile(R, r_rim, w)
    v, f, fm = revolve(prof, segs, mids)
    parts.append(mesh_object(name + "_tire", v, f, [mats["Tire"], mats["TireSidewall"]], fm))
    # Rim barrel + lip + inner face (dish edge)
    lip_x = hw - 0.004
    rim_prof = [
        (r_rim - 0.012, -hw + 0.02),
        (r_rim + 0.002, -hw + 0.014),
        (r_rim + 0.004, lip_x - 0.03),
        (r_rim + 0.014, lip_x - 0.012),
        (r_rim + 0.016, lip_x),
        (r_rim + 0.006, lip_x + 0.006),
        (r_rim - 0.006, lip_x + 0.002),
        (r_rim - 0.02, lip_x - 0.012),
        (r_rim - 0.03, lip_x - 0.03),
    ]
    v, f, fm = revolve(rim_prof, segs, [0, 0, 1, 1, 1, 1, 0, 0])
    rim_ob = mesh_object(name + "_rim", v, f, [mats["Rim"], mats["RimAccent"]], fm)
    orient_outward(rim_ob, Vector((1, 0, 0)))
    parts.append(rim_ob)
    # Spokes
    style = W.get("style", "split5")
    n_sp = W.get("spokes", {"split5": 5, "y5": 5, "turbine": 10, "mesh10": 10, "steel": 0}.get(style, 5))
    r_hub = W.get("hub_radius", 0.085)
    r_out = r_rim - 0.022
    dish = W.get("dish", 0.045)  # how far the hub sits inward of the lip
    face_x = lip_x - 0.012
    for k in range(n_sp):
        base = 2 * math.pi * k / n_sp
        if style == "split5":
            subs = [(-0.105, 0.016, 0.03), (0.105, 0.016, 0.03)]
        elif style == "y5":
            subs = [(0.0, 0.03, 0.03)]
        elif style == "turbine":
            subs = [(0.0, 0.02, 0.022)]
        else:
            subs = [(0.0, 0.018, 0.026)]
        for (da, wid, dep) in subs:
            bm = bmesh.new()
            rings = []
            nseg = 6
            for i in range(nseg + 1):
                t = i / nseg
                r = lerp(r_hub, r_out, t)
                if style == "y5":
                    # Y spoke: splits into two arms near the rim
                    pass
                twist = (0.55 * t if style == "turbine" else 0.0)
                ang = base + da * (0.35 + 0.65 * t) + twist
                half_w = lerp(wid * 1.25, wid * 0.8, t) * (1.0 if style != "turbine" else lerp(1.0, 1.6, t))
                x_front = face_x - dish * (1.0 - t) ** 1.6
                x_back = x_front - dep
                # 4 corners in a plane perpendicular to the radius
                c = Vector((0, math.cos(ang) * r, math.sin(ang) * r))
                tang = Vector((0, -math.sin(ang), math.cos(ang)))
                ring = []
                for (sx, xx) in ((-1, x_back), (-1, x_front), (1, x_front), (1, x_back)):
                    p = c + tang * (sx * half_w * (0.8 if xx == x_front else 1.0))
                    p.x = xx
                    ring.append(bm.verts.new(p))
                rings.append(ring)
            for i in range(nseg):
                a, b = rings[i], rings[i + 1]
                for j in range(4):
                    j2 = (j + 1) % 4
                    bm.faces.new((a[j], a[j2], b[j2], b[j]))
            bm.faces.new(rings[0][::-1])
            bm.faces.new(rings[-1])
            bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
            sp = bm_object(f"{name}_spoke{k}", bm, mats["Rim"])
            sp = subdivide(sp, 1)
            parts.append(sp)
        if style == "y5":
            # Two arms from mid-spoke to the rim.
            for side in (-1, 1):
                bm = bmesh.new()
                rings = []
                for i in range(5):
                    t = i / 4
                    r = lerp((r_hub + r_out) * 0.55, r_out, t)
                    ang = base + side * 0.16 * t
                    c = Vector((0, math.cos(ang) * r, math.sin(ang) * r))
                    tang = Vector((0, -math.sin(ang), math.cos(ang)))
                    x_front = face_x - dish * (1.0 - (0.45 + 0.55 * t)) ** 1.6
                    ring = []
                    for (sx, xx) in ((-1, x_front - 0.024), (-1, x_front), (1, x_front), (1, x_front - 0.024)):
                        p = c + tang * (sx * 0.014)
                        p.x = xx
                        ring.append(bm.verts.new(p))
                    rings.append(ring)
                for i in range(4):
                    a, b = rings[i], rings[i + 1]
                    for j in range(4):
                        j2 = (j + 1) % 4
                        bm.faces.new((a[j], a[j2], b[j2], b[j]))
                bm.faces.new(rings[0][::-1])
                bm.faces.new(rings[-1])
                bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
                parts.append(subdivide(bm_object(f"{name}_arm{k}{side}", bm, mats["Rim"]), 1))
    if style == "steel":
        # Pressed steel wheel: a dished disc with round vent holes (+ optional hubcap).
        prof = [(r_hub, face_x - dish), (r_hub + 0.035, face_x - dish + 0.004), ((r_hub + r_out) * 0.5, face_x - dish * 0.5),
                (r_out - 0.02, face_x - 0.006), (r_out + 0.012, face_x - 0.014)]
        v, f, fm = revolve(prof, segs)
        dob = mesh_object(name + "_disc_face", v, f, [mats["Rim"]], fm)
        orient_outward(dob, Vector((1, 0, 0)))
        parts.append(dob)
        bm = bmesh.new()
        rr = (r_hub + r_out) * 0.52
        n_h = W.get("holes", 8)
        for k in range(n_h):
            a = 2 * math.pi * k / n_h
            m = Matrix.Translation((face_x - dish * 0.48 + 0.0035, math.cos(a) * rr, math.sin(a) * rr)) @ \
                Matrix.Rotation(math.pi / 2, 4, "Y")
            bmesh.ops.create_circle(bm, cap_ends=True, segments=12, radius=(r_out - r_hub) * 0.16, matrix=m)
        hob = bm_object(name + "_vents", bm, mats["Gap"], smooth=False)
        orient_outward(hob, Vector((1, 0, 0)))
        parts.append(hob)
        if W.get("hubcap"):
            hc = W["hubcap"]
            cap_p = [(0.0, face_x + 0.02), (hc * 0.5, face_x + 0.016), (hc * 0.85, face_x + 0.006), (hc, face_x - 0.008),
                     (hc * 0.98, face_x - 0.02)]
            v, f, fm = revolve(cap_p, segs)
            cob = mesh_object(name + "_hubcap", v, f, [mats["RimAccent"]], fm)
            orient_outward(cob, Vector((1, 0, 0)))
            parts.append(cob)
    # Hub disc + centre cap + lug nuts
    hx = face_x - dish
    hub_prof = [(0.0, hx + 0.012), (0.03, hx + 0.012), (0.034, hx + 0.008), (r_hub + 0.01, hx),
                (r_hub + 0.012, hx - 0.03), (0.0, hx - 0.03)]
    v, f, fm = revolve(hub_prof, 32)
    hub = mesh_object(name + "_hub", v, f, [mats["Rim"]], fm)
    recalc_normals(hub)
    parts.append(hub)
    cap_prof = [(0.0, hx + 0.02), (0.022, hx + 0.019), (0.03, hx + 0.014), (0.031, hx + 0.006)]
    v, f, fm = revolve(cap_prof, 32)
    cap = mesh_object(name + "_cap", v, f, [mats["RimAccent"]], fm)
    orient_outward(cap, Vector((1, 0, 0)))
    parts.append(cap)
    for k in range(5):
        a = 2 * math.pi * k / 5 + math.pi / 5
        cy, cz = math.cos(a) * 0.058, math.sin(a) * 0.058
        nut = [(0.0, hx + 0.03), (0.007, hx + 0.03), (0.0105, hx + 0.024), (0.0105, hx + 0.004)]
        v, f, fm = revolve(nut, 6)
        nob = mesh_object(f"{name}_nut{k}", [(p[0], p[1] + cy, p[2] + cz) for p in v], f,
                          [mats["Chrome"]], fm, smooth=False)
        orient_outward(nob, Vector((1, 0, 0)))
        parts.append(nob)
    # Brake disc (rotates with the wheel) with drilled holes as dark dots
    r_d = W.get("disc_radius", r_rim - 0.055)
    dx = hx - 0.075
    disc = [(r_d * 0.52, dx + 0.016), (r_d, dx + 0.014), (r_d + 0.002, dx), (r_d, dx - 0.014),
            (r_d * 0.52, dx - 0.016)]
    v, f, fm = revolve(disc, 64)
    parts.append(mesh_object(name + "_disc", v, f, [mats["BrakeDisc"]], fm))
    hat = [(0.0, dx + 0.035), (r_d * 0.5, dx + 0.035), (r_d * 0.52, dx + 0.016)]
    v, f, fm = revolve(hat, 32)
    hat_ob = mesh_object(name + "_hat", v, f, [mats["BrakeDisc"]], fm)
    orient_outward(hat_ob, Vector((1, 0, 0)))
    parts.append(hat_ob)
    bm = bmesh.new()
    for k in range(36):
        a = 2 * math.pi * k / 36
        rr = r_d * (0.66 + 0.24 * ((k % 3) / 2))
        x_face = dx + 0.016 - (rr / r_d - 0.52) / 0.48 * 0.002  # disc face is slightly coned
        m = Matrix.Translation((x_face + 0.0014, math.cos(a) * rr, math.sin(a) * rr)) @ \
            Matrix.Rotation(math.pi / 2, 4, "Y")
        bmesh.ops.create_circle(bm, cap_ends=True, segments=6, radius=0.0035, matrix=m)
    holes = bm_object(name + "_holes", bm, mats["Gap"], smooth=False)
    orient_outward(holes, Vector((1, 0, 0)))
    parts.append(holes)
    ob = join(parts, name)
    return ob


def build_caliper(name, D, mats, front=True):
    """Fixed caliper (does not spin): an arc block over the disc edge."""
    W = D["wheel"]
    r_rim = W["rim_radius"]
    r_d = W.get("disc_radius", r_rim - 0.055)
    hw = (W["width_f"] if front else W["width_r"]) / 2
    face_x = hw - 0.004 - 0.012
    hx = face_x - W.get("dish", 0.045)
    dx = hx - 0.075
    a0, a1 = math.radians(W.get("caliper_a0", 20)), math.radians(W.get("caliper_a1", 70))
    bm = bmesh.new()
    nseg = 8
    r_in, r_out = r_d - 0.045, r_d + 0.022
    x_in, x_out = dx - 0.034, dx + 0.034
    rings = []
    for i in range(nseg + 1):
        a = lerp(a0, a1, i / nseg)
        # Angle measured from +Y (rear) toward +Z (up): calipers sit at the
        # rear-top of the disc.
        ca, sa = math.cos(a), math.sin(a)
        ring = [bm.verts.new((x, r * ca, r * sa)) for (x, r) in
                ((x_in, r_in), (x_out, r_in), (x_out, r_out), (x_in, r_out))]
        rings.append(ring)
    for i in range(nseg):
        a, b = rings[i], rings[i + 1]
        for j in range(4):
            j2 = (j + 1) % 4
            bm.faces.new((a[j], a[j2], b[j2], b[j]))
    bm.faces.new(rings[0][::-1])
    bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    ob = bm_object(name, bm, mats["Caliper"])
    ob = subdivide(ob, 2)
    return ob


# ----------------------------------------------------------------------------
# Interior, mirrors, accessories
# ----------------------------------------------------------------------------

def build_seat(name, x, y, z_floor, mats, sport=True, scale=1.0, recline=18.0):
    parts = []
    w = 0.52 * scale
    cush = rounded_box(name + "_cushion", (x, y, z_floor + 0.09), (w, 0.52, 0.12), mats["Interior"], levels=2)
    parts.append(cush)
    rot = Matrix.Rotation(math.radians(-recline), 3, "X")
    back_c = Vector((x, y + 0.27, z_floor + 0.42))
    parts.append(rounded_box(name + "_back", back_c, (w, 0.11, 0.62), mats["Interior"], rot=rot, levels=2))
    if sport:
        for sx in (-1, 1):  # side bolsters
            parts.append(rounded_box(name + f"_bol{sx}", (x + sx * (w / 2 - 0.03), y + 0.255, z_floor + 0.40),
                                     (0.07, 0.15, 0.55), mats["InteriorAccent"], rot=rot, levels=2))
    head_c = back_c + rot @ Vector((0, 0.0, 0.30))
    parts.append(rounded_box(name + "_base", (x, y + 0.02, z_floor), (w * 0.8, 0.44, 0.2), mats["TrimMatte"],
                             levels=1))
    parts.append(rounded_box(name + "_head", head_c, (0.26 * scale, 0.09, 0.17), mats["Interior"], rot=rot, levels=2))
    return parts


def build_steering(name, center, mats, tilt=65.0):
    parts = []
    R, r = 0.185, 0.016
    prof = [(R - r + r * math.cos(2 * math.pi * k / 10), r * math.sin(2 * math.pi * k / 10)) for k in range(11)]
    v, f, fm = revolve(prof, 40)
    rim = mesh_object(name + "_rim", v, f, [mats["Interior"]], fm)
    parts.append(rim)
    bm = bmesh.new()
    for a in (0, 180, 270):
        ang = math.radians(a)
        box_bm(bm, (0.0, math.cos(ang) * R * 0.52, math.sin(ang) * R * 0.52), (0.02, R * 0.9, 0.03 if a != 270 else 0.04),
               rot=Matrix.Rotation(ang, 3, "X"))
    parts.append(bm_object(name + "_spokes", bm, mats["Trim"], smooth=False))
    v, f, fm = revolve([(0.0, 0.02), (0.06, 0.02), (0.065, 0.0), (0.06, -0.03), (0.0, -0.03)], 24)
    hub = mesh_object(name + "_hub", v, f, [mats["Trim"]], fm)
    recalc_normals(hub)
    parts.append(hub)
    v, f, fm = revolve([(0.035, -0.03), (0.035, -0.35), (0.0, -0.35)], 16)
    parts.append(mesh_object(name + "_column", v, f, [mats["TrimMatte"]], fm))
    ob = join(parts, name)
    # Wheel axis X -> pointing at the driver (+Y rearward and up), tilted.
    m = Matrix.Translation(Vector(center)) @ Matrix.Rotation(math.radians(-90), 4, "Z") @ \
        Matrix.Rotation(math.radians(-(90 - tilt)), 4, "Y")
    ob.data.transform(m)
    return ob


def build_mirror(name, base, side, mats, size=(0.2, 0.09, 0.105)):
    """Door mirror: a soft head on a short arm. base: point on the door."""
    sx, sy, sz = size
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=20, v_segments=12, radius=0.5)
    for v in bm.verts:
        v.co.x *= sx
        v.co.y *= sy * 1.6
        v.co.z *= sz
        # Flatten the rear (glass) face.
        if v.co.y > sy * 0.18:
            v.co.y = sy * 0.18 + (v.co.y - sy * 0.18) * 0.08
    head = bm_object(name + "_head", bm, mats["Paint"])
    me = head.data
    me.materials.append(mats["Mirror"])
    me.materials.append(mats["Indicator"])
    for p in me.polygons:
        if p.normal.y > 0.8:
            p.material_index = 1
        elif p.normal.y < -0.2 and p.center.z < -sz * 0.05 and abs(p.center.x) > sx * 0.25:
            p.material_index = 2 if p.center.x * 1.0 > 0 else 0
    arm = rounded_box(name + "_arm", (-0.075, 0.0, -0.03), (0.13, 0.05, 0.035), mats["Trim"], levels=1)
    ob = join([head, arm], name)
    m = Matrix.Translation(Vector(base) + Vector((side * (sx * 0.5 + 0.06), 0.0, 0.04)))
    if side < 0:
        m = m @ Matrix.Scale(-1, 4, (1, 0, 0))
    ob.data.transform(m)
    if side < 0:
        ob.data.flip_normals()
    return ob


def tube_along(name, pts, radius, mat, segs=12, caps=True):
    """Round tube through 3D points (exhaust tips, rails)."""
    bm = bmesh.new()
    rings = []
    for i, p in enumerate(pts):
        p = Vector(p)
        q0 = Vector(pts[max(i - 1, 0)])
        q1 = Vector(pts[min(i + 1, len(pts) - 1)])
        t = (q1 - q0).normalized()
        u = t.orthogonal().normalized()
        w = t.cross(u)
        ring = []
        for k in range(segs):
            a = 2 * math.pi * k / segs
            ring.append(bm.verts.new(p + (u * math.cos(a) + w * math.sin(a)) * radius))
        rings.append(ring)
    for i in range(len(rings) - 1):
        a, b = rings[i], rings[i + 1]
        for k in range(segs):
            k2 = (k + 1) % segs
            bm.faces.new((a[k], a[k2], b[k2], b[k]))
    if caps:
        bm.faces.new(rings[0][::-1])
        bm.faces.new(rings[-1])
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return bm_object(name, bm, mat)


def blade_along(name, frames, width, depth, mat, closed=False, base_face=False):
    """Rectangular bar along a surface: frames are (point, normal, side) with
    `side` the in-surface direction across the bar. The bar's base sits on the
    surface and it stands `depth` out of it (grille slats, frames, blades).
    The base face is left out unless asked for: it lies on the body."""
    bm = bmesh.new()
    rings, mids = [], []
    for p, n, sd in frames:
        p, n, sd = Vector(p), Vector(n).normalized(), Vector(sd).normalized()
        h = sd * (width * 0.5)
        rings.append([bm.verts.new(q) for q in (p - h, p + h, p + h + n * depth, p - h + n * depth)])
        mids.append(p + n * (depth * 0.5))
    m = len(rings) if closed else len(rings) - 1
    for i in range(m):
        j = (i + 1) % len(rings)
        a, b = rings[i], rings[j]
        mid = (mids[i] + mids[j]) * 0.5
        for k in range(4):
            if k == 0 and not base_face:
                continue
            k2 = (k + 1) % 4
            f = bm.faces.new((a[k], a[k2], b[k2], b[k]))
            f.normal_update()
            if f.normal.dot(f.calc_center_median() - mid) < 0:
                f.normal_flip()
    if not closed:
        for r, mid, nb in ((rings[0], mids[0], mids[1]), (rings[-1], mids[-1], mids[-2])):
            f = bm.faces.new(r)
            f.normal_update()
            if f.normal.dot(mid - nb) < 0:
                f.normal_flip()
    return bm_object(name, bm, mat)


def wing_profile_object(name, span, chord, thick, center, mat, angle=-6.0):
    """Extruded airfoil (rear wing)."""
    foil = []
    n = 12
    for i in range(n + 1):
        t = i / n
        yt = 5 * thick * (0.2969 * math.sqrt(t) - 0.126 * t - 0.3516 * t ** 2 + 0.2843 * t ** 3 - 0.1015 * t ** 4)
        foil.append((t * chord, yt))
    for i in range(n - 1, 0, -1):
        t = i / n
        yt = 5 * thick * (0.2969 * math.sqrt(t) - 0.126 * t - 0.3516 * t ** 2 + 0.2843 * t ** 3 - 0.1015 * t ** 4)
        foil.append((t * chord, -yt * 0.4))
    bm = bmesh.new()
    rings = []
    for xs in (-span / 2, -span / 2 + 0.02, span / 2 - 0.02, span / 2):
        end = abs(xs) == span / 2
        ring = []
        for (c, yv) in foil:
            sc = 0.92 if end else 1.0
            ring.append(bm.verts.new((xs, c * sc, yv * sc)))
        rings.append(ring)
    m = len(foil)
    for i in range(3):
        a, b = rings[i], rings[i + 1]
        for k in range(m):
            k2 = (k + 1) % m
            bm.faces.new((a[k], b[k], b[k2], a[k2]))
    bm.faces.new(rings[0])
    bm.faces.new(rings[-1][::-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    ob = bm_object(name, bm, mat)
    ob.data.transform(Matrix.Translation(Vector(center)) @ Matrix.Rotation(math.radians(angle), 4, "X"))
    return ob


# ----------------------------------------------------------------------------
# Body finishing: wheel wells, inner shell, material slot clean-up
# ----------------------------------------------------------------------------

def cut_wheel_wells(body_ob, body, D, mats):
    """Boolean (EXACT) cylinders -> real wheel arches and well tubs."""
    W = D["wheel"]
    R = W["radius"]
    gap = D.get("arch_gap", 0.05)
    parts = []
    for (s_ax, front) in ((body.axle_f, True), (body.axle_r, False)):
        y = body.y(s_ax)
        track = D["track_f"] if front else D["track_r"]
        w = W["width_f"] if front else W["width_r"]
        x_in = track - w / 2 - (0.17 if front else 0.08)
        length = 3.0 - x_in
        for side in (1, -1):
            bm = bmesh.new()
            m = Matrix.Translation((side * (x_in + length / 2), y, R + D.get("arch_dz", 0.0))) @ \
                Matrix.Rotation(math.pi / 2, 4, "Y")
            bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=64, radius1=R + gap,
                                  radius2=R + gap, depth=length, matrix=m)
            parts.append(bm_object("WellCut", bm, mats["WheelWell"], smooth=False))
    cutter = join(parts, "WellCutter")
    mod = body_ob.modifiers.new("Wells", "BOOLEAN")
    mod.operation = "DIFFERENCE"
    mod.operand_type = "OBJECT"
    mod.object = cutter
    mod.solver = "EXACT"
    mod.material_mode = "TRANSFER"
    apply_modifiers(body_ob)
    me = cutter.data
    bpy.data.objects.remove(cutter)
    bpy.data.meshes.remove(me)
    return body_ob


INNER_KEEP = ("Glass", "WheelWell", "Underbody")


def add_inner_shell(body_ob, mats, thickness=0.02, keep_y=None):
    """Solidify inward: the inner faces become the cabin lining (Interior),
    glass stays glass (thin pane), wells and floor keep their material."""
    me = body_ob.data
    n = len(me.materials)
    for i in range(n):
        m = me.materials[i]
        me.materials.append(m if m.name in INNER_KEEP else mats["Interior"])
    me.materials.append(mats["Interior"])  # rim
    mod = body_ob.modifiers.new("Shell", "SOLIDIFY")
    mod.thickness = thickness
    mod.offset = -1.0
    mod.use_even_offset = True
    mod.use_quality_normals = True
    mod.material_offset = n
    mod.material_offset_rim = 2 * n
    apply_modifiers(body_ob)
    if keep_y is not None:
        # The lining is only seen through the glass: drop it outside the cabin.
        y0, y1 = keep_y
        bm = bmesh.new()
        bm.from_mesh(body_ob.data)
        drop = [f for f in bm.faces if f.material_index >= n and not (y0 <= f.calc_center_median().y <= y1)]
        bmesh.ops.delete(bm, geom=drop, context="FACES")
        bm.to_mesh(body_ob.data)
        bm.free()
    return body_ob


def merge_material_slots(ob):
    """One slot per material, unused slots removed (each slot = one draw call)."""
    me = ob.data
    mats = list(me.materials)
    if not mats:
        return
    idx = [0] * len(me.polygons)
    me.polygons.foreach_get("material_index", idx)
    remap = {}
    order = []
    for i in sorted(set(idx)):
        m = mats[i] if i < len(mats) else mats[0]
        if m not in order:
            order.append(m)
        remap[i] = order.index(m)
    me.materials.clear()
    for m in order:
        me.materials.append(m)
    me.polygons.foreach_set("material_index", [remap[i] for i in idx])
    me.update()


def face_out(ob, bvh):
    """Flips an open patch so it faces away from the body surface."""
    me = ob.data
    tot = 0.0
    for p in me.polygons:
        loc, nor, _i, _d = bvh.find_nearest(p.center)
        if nor is not None:
            tot += p.normal.dot(nor) * p.area
    if tot < 0:
        me.flip_normals()


def box_uv(ob, scale=1.0):
    """Box-projected UVs in metres (no textures are used; this gives the
    engine valid UVs for tangents, lightmaps or later tiling detail)."""
    me = ob.data
    uv = me.uv_layers.get("UVMap") or me.uv_layers.new(name="UVMap")
    co = [v.co for v in me.vertices]
    data = uv.data
    for p in me.polygons:
        n = p.normal
        ax = max(range(3), key=lambda i: abs(n[i]))
        u_i, v_i = {0: (1, 2), 1: (0, 2), 2: (0, 1)}[ax]
        for li in p.loop_indices:
            c = co[me.loops[li].vertex_index]
            data[li].uv = (c[u_i] * scale, c[v_i] * scale)
