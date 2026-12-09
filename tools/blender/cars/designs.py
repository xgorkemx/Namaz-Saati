"""Car designs: original, brand-less shapes (no real-world logos or designs).

Length stations `s` run from the rear bumper (0) to the front bumper (length).
Curves are monotone-cubic keyframes {s: value} in metres:
  z_bot   underside height            hw      half width at the widest line
  z_wide  height of the widest line   z_sh    shoulder / beltline height
  hw_sh   shoulder half width         top     centre-line top (hood/roof/deck)
  cab     0 = deck shape, 1 = greenhouse (glass + pillars + roof)
  hw_roof roof half width (greenhouse only)
Markers (s): cowl (windshield base), ws_top (windshield top), roof_rear,
deck (rear glass base), side_front/side_rear (side glass extent).
"""
import math

from mathutils import Matrix, Vector

import car_lib as cl


def K(d):
    return sorted(d.items())


# ----------------------------------------------------------------------------
# Shared detail helpers
# ----------------------------------------------------------------------------

def light_unit(ctx, name, outline, view, mirror=True, lit="Headlight", housing="LightHousing",
               lens="LightLens", inner=None, lift=0.0018):
    """Housing + emissive elements + clear lens, all projected."""
    P, M = ctx.P, ctx.M
    out = []
    out += P.patch(name + "_housing", outline, view, M[housing], lift=lift, mirror=mirror)
    for i, el in enumerate(inner or []):
        kind = el[0]
        if kind == "strip":
            _, pts, width, mat = el
            out += P.strip(f"{name}_el{i}", pts, width, view, M[mat], lift=lift + 0.0018, mirror=mirror)
        elif kind == "poly":
            _, pts, mat = el
            out += P.patch(f"{name}_el{i}", pts, view, M[mat], lift=lift + (0.0036 if mat in ("Headlight", "TailLight") else 0.0018), mirror=mirror, skirt=True)
    out += P.patch(name + "_lens", outline, view, M[lens], lift=lift + 0.008, mirror=mirror, skirt=True)
    return out


def opening(ctx, name, outline, view, mirror=True, surround="Trim", inside="Gap", slats=None,
            slat_mat="Trim", lift=0.0018):
    """A dark opening (intake, grille, vent) with a glossy surround and slats."""
    P, M = ctx.P, ctx.M
    out = P.patch(name, outline, view, M[inside], lift=lift, mirror=mirror)
    out += P.strip(name + "_rim", outline, 0.012, view, M[surround], lift=lift + 0.0018, mirror=mirror,
                   closed=True)
    for i, sl in enumerate(slats or []):
        out += P.strip(f"{name}_slat{i}", sl[0], sl[1], view, M[slat_mat], lift=lift + 0.0018 * (3 if len(sl) > 2 else 2),
                       mirror=mirror, skirt=True)
    return out


def hslats(x0, x1, z0, z1, n, inset=0.0):
    return [([(x0 + inset, z0 + (z1 - z0) * (i + 0.5) / n), (x1 - inset, z0 + (z1 - z0) * (i + 0.5) / n)], 0.008)
            for i in range(n)]


def mesh_grid(x0, x1, z0, z1, nx, nz):
    out = []
    for i in range(1, nx):
        x = x0 + (x1 - x0) * i / nx
        out.append(([(x, z0 + 0.01), (x, z1 - 0.01)], 0.005, 2))
    for j in range(1, nz):
        z = z0 + (z1 - z0) * j / nz
        out.append(([(x0 + 0.01, z), (x1 - 0.01, z)], 0.005))
    return out


def gap_line(ctx, name, pts, view="right", width=0.004, mirror=True):
    return ctx.P.strip(name, pts, width, view, ctx.M["Gap"], lift=0.0018, mirror=mirror)


def handle(ctx, name, s0, s1, z, mat="Chrome", h=0.028):
    outline = cl.rounded_rect(0.5 * (s0 + s1), z, s1 - s0, h, h * 0.45, 3)
    out = ctx.P.patch(name + "_cup", cl.rounded_rect(0.5 * (s0 + s1), z, s1 - s0 + 0.03, h + 0.022, 0.02, 3),
                      "right", ctx.M["Gap"], lift=0.0018, mirror=True, skirt=False)
    out += ctx.P.patch(name, outline, "right", ctx.M[mat], lift=0.0036, mirror=True)
    return out


def plate(ctx, name, cx, cz, view, w=0.52, h=0.112):
    P, M = ctx.P, ctx.M
    out = P.patch(name + "_recess", cl.rounded_rect(cx, cz, w + 0.03, h + 0.03, 0.02, 3), view, M["TrimMatte"],
                  lift=0.0018, mirror=False)
    out += P.patch(name, cl.rounded_rect(cx, cz, w, h, 0.012, 3), view, M["Plate"], lift=0.0036, mirror=False)
    out += P.strip(name + "_band", [(cx - w / 2 + 0.006, cz), (cx - w / 2 + 0.04, cz)], h - 0.01, view,
                   M["Trim"], lift=0.0054, mirror=False, skirt=True)
    return out


def surface_point(ctx, view, a, b, push=0.0):
    loc, nor = ctx.P.hit(view, a, b)
    if loc is None:
        raise RuntimeError(f"no surface at {view} {a:.3f} {b:.3f}")
    return loc + nor * push, nor


def _span_in(outline, x):
    """Lowest and highest crossing of the vertical line `x` with a closed outline."""
    zs = []
    n = len(outline)
    for i in range(n):
        (x0, z0), (x1, z1) = outline[i], outline[(i + 1) % n]
        if (x0 - x) * (x1 - x) <= 0 and x0 != x1:
            zs.append(z0 + (z1 - z0) * (x - x0) / (x1 - x0))
    return (min(zs), max(zs)) if len(zs) >= 2 else None


def grille_3d(ctx, name, outline, view="front", slat_dx=0.045, slat_w=0.010, slat_depth=0.020,
              frame_w=0.026, frame_depth=0.024, mat="Chrome", base=0.003):
    """Real-relief grille: dark backing, a raised frame around the outline and
    upright blades standing out of the surface (not flat decals)."""
    P, M = ctx.P, ctx.M
    out = P.patch(name + "_back", outline, view, M["Gap"], lift=0.0018, mirror=False)
    up = Vector((0, 0, 1))
    # Frame: a bar following the outline.
    pts = [surface_point(ctx, view, a, b, push=base) for a, b in outline]
    frames = []
    for i, (p, n) in enumerate(pts):
        tng = pts[(i + 1) % len(pts)][0] - pts[i - 1][0]
        frames.append((p, n, n.cross(tng)))
    out.append(cl.blade_along(name + "_frame", frames, frame_w, frame_depth, M[mat], closed=True))
    # Upright slats.
    xs = [a for a, _ in outline]
    x0, x1 = min(xs), max(xs)
    k = int((x1 - x0) / slat_dx)
    for i in range(1, k):
        x = x0 + (x1 - x0) * i / k
        span = _span_in(outline, x)
        if span is None:
            continue
        z0, z1 = span[0] + frame_w * 0.4, span[1] - frame_w * 0.4
        fr = []
        for j in range(9):
            p, n = surface_point(ctx, view, x, z0 + (z1 - z0) * j / 8, push=base)
            fr.append((p, n, n.cross(up)))
        out.append(cl.blade_along(f"{name}_slat{i}", fr, slat_w, slat_depth, M[mat]))
    return out


def blade_on_surface(ctx, name, pts2d, view, width, depth, mat, base=0.0013, mirror=True):
    """Raised bar along a 2D path on the surface (bumper blades, trim)."""
    out = []
    for sx in ((1, -1) if mirror else (1,)):
        pts = [surface_point(ctx, view, sx * a, b, push=base) for a, b in pts2d]
        fr = []
        for i, (p, n) in enumerate(pts):
            tng = pts[min(i + 1, len(pts) - 1)][0] - pts[max(i - 1, 0)][0]
            fr.append((p, n, n.cross(tng)))
        out.append(cl.blade_along(f"{name}{'' if sx > 0 else '_m'}", fr, width, depth, ctx.M[mat]))
    return out


def exhaust(ctx, x, z, r=0.042, depth=0.12, out_=0.025, oval=1.0):
    """Hollow tip: polished outer pipe, rolled lip, dark inner pipe and back."""
    loc, nor = surface_point(ctx, "rear", x, z)
    d = Vector((0, 1, 0))
    p0 = loc - d * depth
    p1 = loc + d * out_
    M = ctx.M
    tag = f"{x:+.2f}"
    outer = cl.tube_along("ExhaustOut" + tag, [p0 + (p1 - p0) * t for t in (0.0, 0.5, 1.0)], r, M["Chrome"],
                          segs=28, caps=False)
    inner = cl.tube_along("ExhaustIn" + tag, [p1, p0 + d * 0.02], r * 0.84, M["Gap"], segs=28, caps=False)
    # Lip: annulus joining the two tubes at the open end.
    v, f, fm = cl.revolve([(r * 0.84, 0.0), (r * 0.93, 0.004), (r, 0.0)], 28)
    lip = cl.mesh_object("ExhaustLip" + tag, v, f, [M["Chrome"]], fm)
    lip.data.transform(Matrix.Translation(p1) @ Matrix.Rotation(math.pi / 2, 4, "Z"))
    cl.orient_outward(lip, d)
    back = cl.mesh_object("ExhaustBack" + tag, *cl.revolve([(0.0, 0.0), (r * 0.85, 0.0)], 28)[:2], [M["Gap"]])
    back.data.transform(Matrix.Translation(p0 + d * 0.02) @ Matrix.Rotation(math.pi / 2, 4, "Z"))
    cl.orient_outward(back, d)
    parts = [outer, inner, lip, back]
    for o in parts:
        if oval != 1.0:
            o.data.transform(Matrix.Translation(loc) @ Matrix.Diagonal((oval, 1, 1, 1)) @ Matrix.Translation(-loc))
    # inner pipe must face inward (seen from inside the tip)
    radial_facing(outer, p0, p1, inward=False)
    radial_facing(inner, p0, p1, inward=True)
    return parts


def radial_facing(ob, p0, p1, inward):
    """Points a tube's faces away from (or toward) its axis."""
    me = ob.data
    axis = (p1 - p0).normalized()
    tot = 0.0
    for p in me.polygons:
        c = p.center
        radial = c - (p0 + axis * (c - p0).dot(axis))
        tot += p.normal.dot(radial)
    if (tot > 0) == inward:
        me.flip_normals()


def mirrors(ctx, s, z, size=(0.2, 0.09, 0.105)):
    out = []
    for side, view in ((1, "right"), (-1, "left")):
        loc, nor = surface_point(ctx, view, s, z)
        out.append(cl.build_mirror(f"Mirror_{'R' if side > 0 else 'L'}", loc, side, ctx.M, size=size))
    return out


def standard_interior(ctx, seat_s, z_floor, dash_s, dash_z, wheel_s, wheel_z, seat_x=0.37, sport=True,
                      rear_seats=None, dash_w=1.40):
    B, M = ctx.B, ctx.M
    out = []
    for sx in (1, -1):
        out += cl.build_seat(f"Seat_{sx}", sx * seat_x, B.y(seat_s), z_floor, M, sport=sport)
    if rear_seats:
        rs, rz = rear_seats
        out.append(cl.rounded_box("RearBench", (0, B.y(rs), rz + 0.09), (1.2, 0.48, 0.13), M["Interior"], bevel=0.03))
        out.append(cl.rounded_box("RearBenchBase", (0, B.y(rs), rz - 0.06), (1.1, 0.42, 0.3), M["TrimMatte"],
                                  levels=1))
        rot = Matrix.Rotation(math.radians(-14), 3, "X")
        out.append(cl.rounded_box("RearBack", (0, B.y(rs - 0.21), rz + 0.36), (1.2, 0.12, 0.56), M["Interior"],
                                  rot=rot, bevel=0.03))
    # Dashboard: main body + upper pad + accent band + screen + vents
    yd = B.y(dash_s)
    out.append(cl.rounded_box("Dash", (0, yd, dash_z), (dash_w, 0.42, 0.16), M["Interior"], levels=2, bevel=0.04))
    out.append(cl.rounded_box("DashPad", (0, yd + 0.04, dash_z + 0.075), (dash_w - 0.06, 0.34, 0.06),
                              M["Interior"], levels=2, bevel=0.02))
    out.append(cl.rounded_box("DashAccent", (0, yd + 0.2, dash_z - 0.03), (dash_w - 0.1, 0.03, 0.025),
                              M["InteriorAccent"], levels=1))
    rot = Matrix.Rotation(math.radians(-15), 3, "X")
    out.append(cl.rounded_box("Screen", (0.0, yd + 0.12, dash_z + 0.125), (0.36, 0.02, 0.18), M["Screen"],
                              rot=rot, levels=1))
    out.append(cl.rounded_box("Cluster", (seat_x, yd + 0.13, dash_z + 0.095), (0.30, 0.02, 0.11), M["Screen"],
                              rot=rot, levels=1))
    for vx in (-0.45, -0.17, 0.17, 0.45):
        out.append(cl.rounded_box(f"Vent{vx}", (vx, yd + 0.2, dash_z + 0.02), (0.13, 0.03, 0.045), M["Chrome"],
                                  levels=1))
    # Centre console + shifter
    cs = 0.5 * (seat_s + dash_s)
    out.append(cl.rounded_box("Console", (0, B.y(cs), z_floor + 0.12), (0.22, abs(dash_s - seat_s) + 0.25, 0.42),
                              M["Interior"], levels=2))
    out.append(cl.rounded_box("ConsoleTrim", (0, B.y(cs), z_floor + 0.29), (0.16, abs(dash_s - seat_s), 0.03),
                              M["InteriorAccent"], levels=1))
    out.append(cl.rounded_box("Shifter", (0, B.y(cs + 0.1), z_floor + 0.32), (0.05, 0.08, 0.07), M["Chrome"],
                              levels=2))
    out.append(cl.build_steering("Steering", (seat_x, B.y(wheel_s), wheel_z), M))
    return out


# ----------------------------------------------------------------------------
# 1) Solano Aurora GT — front-engine grand-tourer coupe (red)
# ----------------------------------------------------------------------------

def aurora_details(ctx):
    B, P, M = ctx.B, ctx.P, ctx.M
    out = []
    # --- Front -------------------------------------------------------------
    hl = cl.chaikin([(0.33, 0.515), (0.60, 0.540), (0.78, 0.590), (0.83, 0.632), (0.79, 0.650), (0.58, 0.612),
                     (0.36, 0.572), (0.31, 0.545)], 2)
    out += light_unit(ctx, "Headlight", hl, "front", inner=[
        ("strip", [(0.35, 0.556), (0.60, 0.586), (0.80, 0.634)], 0.010, "Headlight"),
        ("poly", cl.ellipse(0.50, 0.548, 0.034, 0.016, 20), "Chrome"),
        ("poly", cl.ellipse(0.50, 0.548, 0.022, 0.010, 20), "Headlight"),
        ("poly", cl.ellipse(0.64, 0.570, 0.032, 0.015, 20), "Chrome"),
        ("poly", cl.ellipse(0.64, 0.570, 0.021, 0.0095, 20), "Headlight"),
    ])
    grille = cl.chaikin([(-0.42, 0.235), (0.42, 0.235), (0.50, 0.30), (0.46, 0.44), (0.30, 0.462),
                         (-0.30, 0.462), (-0.46, 0.44), (-0.50, 0.30)], 2)
    out += opening(ctx, "Grille", grille, "front", mirror=False, surround="Trim",
                   slats=mesh_grid(-0.48, 0.48, 0.245, 0.455, 16, 5), slat_mat="TrimMatte")
    intake = cl.chaikin([(0.555, 0.225), (0.70, 0.24), (0.74, 0.36), (0.60, 0.39), (0.545, 0.32)], 2)
    out += opening(ctx, "Intake", intake, "front", surround="Trim", slats=mesh_grid(0.55, 0.73, 0.23, 0.38, 5, 4),
                   slat_mat="TrimMatte")
    out += P.strip("Splitter", [(-0.60, 0.215), (0.0, 0.208), (0.60, 0.215)], 0.03, "front", M["Carbon"],
                   lift=0.0018)
    # --- Sides (right view: a = s, b = z) ------------------------------------
    door = [(1.80, 0.875), (1.76, 0.62), (1.79, 0.34), (1.88, 0.29), (2.92, 0.29), (2.99, 0.34), (3.01, 0.62),
            (2.99, 0.875)]
    out += gap_line(ctx, "DoorGap", door)
    out += handle(ctx, "Handle", 1.93, 2.10, 0.79)
    out += gap_line(ctx, "FuelDoor", cl.ellipse(0.62, 0.79, 0.07, 0.07, 24) + [(0.69, 0.79)], mirror=False)
    gill = cl.chaikin([(3.07, 0.56), (3.21, 0.585), (3.25, 0.665), (3.10, 0.65)], 2)
    out += opening(ctx, "Gill", gill, "right", surround="Chrome",
                   slats=[([(3.09 + 0.045 * i, 0.572 + 0.01 * i), (3.11 + 0.045 * i, 0.645)], 0.007) for i in range(3)])
    out += P.strip("Skirt", [(1.30, 0.215), (2.2, 0.205), (3.20, 0.215)], 0.035, "right", M["Trim"], lift=0.0018,
                   mirror=True)
    out += P.strip("SideMarker", [(3.95, 0.55), (4.05, 0.555)], 0.014, "right", M["Indicator"], lift=0.0018,
                   mirror=True)
    # --- Rear (rear view: a = x, b = z) --------------------------------------
    tl = cl.chaikin([(0.34, 0.765), (0.68, 0.775), (0.80, 0.785), (0.83, 0.815), (0.70, 0.822), (0.34, 0.808)], 2)
    out += light_unit(ctx, "Taillight", tl, "rear", lit="TailLight", housing="Trim", lens="TailLens", inner=[
        ("strip", [(0.36, 0.79), (0.80, 0.80)], 0.012, "TailLight"),
        ("strip", [(0.55, 0.776), (0.79, 0.784)], 0.005, "Indicator"),
    ])
    out += P.strip("LightBar", [(-0.34, 0.792), (0.34, 0.792)], 0.007, "rear", M["TailLight"], lift=0.0036)
    out += P.strip("LightBarBase", [(-0.34, 0.792), (0.34, 0.792)], 0.022, "rear", M["Trim"], lift=0.0018)
    out += plate(ctx, "PlateRear", 0.0, 0.56, "rear")
    diff = cl.chaikin([(-0.62, 0.265), (0.62, 0.265), (0.62, 0.37), (0.30, 0.41), (-0.30, 0.41), (-0.62, 0.37)], 2)
    out += opening(ctx, "Diffuser", diff, "rear", mirror=False, surround="Carbon", inside="Carbon",
                   slats=[([(x, 0.275), (x, 0.39)], 0.012) for x in (-0.22, -0.08, 0.08, 0.22)], slat_mat="Trim")
    out += P.strip("TrunkGap", [(-0.66, 0.855), (-0.3, 0.87), (0.3, 0.87), (0.66, 0.855)], 0.004, "rear", M["Gap"],
                   lift=0.0018)
    for x in (0.40, 0.51):
        for sx in (1, -1):
            out += exhaust(ctx, sx * x, 0.325, r=0.038)
    out += mirrors(ctx, 3.0, 0.94)
    return out


def aurora_interior(ctx):
    return standard_interior(ctx, seat_s=1.98, z_floor=0.20, dash_s=2.88, dash_z=0.72, wheel_s=2.56, wheel_z=0.78)


AURORA_GT = {
    "id": "aurora_gt",
    "name": "Solano Aurora GT",
    "length": 4.62, "axle_r": 0.96, "axle_f": 3.66,
    "track_f": 0.80, "track_r": 0.80,
    "paint": {"color": (0.72, 0.03, 0.035), "metallic": 0.0, "roughness": 0.34},
    "interior_accent": (0.58, 0.36, 0.22),
    "caliper_color": (0.95, 0.78, 0.08),
    "rim": {"color": (0.18, 0.185, 0.19), "accent": (0.75, 0.76, 0.78), "roughness": 0.3},
    "wheel": {"radius": 0.345, "rim_radius": 0.254, "width_f": 0.255, "width_r": 0.285, "style": "split5",
              "dish": 0.05, "hub_radius": 0.08},
    "flare": 0.055, "flare_len": 0.45,
    "glass_bow": 0.014,
    "stations": 72,
    "curves": {
        "z_bot": K({0.0: 0.26, 0.2: 0.18, 0.9: 0.135, 3.7: 0.125, 4.3: 0.14, 4.62: 0.20}),
        "hw": K({0.0: 0.70, 0.12: 0.80, 0.35: 0.87, 1.0: 0.905, 2.3: 0.895, 3.66: 0.89, 4.2: 0.855, 4.45: 0.79,
                 4.62: 0.62}),
        "z_wide": K({0.0: 0.55, 1.0: 0.50, 2.3: 0.46, 3.66: 0.48, 4.62: 0.40}),
        "z_sh": K({0.0: 0.80, 0.3: 0.85, 1.0: 0.875, 1.8: 0.872, 2.6: 0.862, 3.1: 0.842, 3.66: 0.795, 4.2: 0.72,
                   4.45: 0.64, 4.62: 0.55}),
        "hw_sh": K({0.0: 0.60, 0.15: 0.71, 0.45: 0.82, 0.95: 0.86, 1.6: 0.84, 2.4: 0.82, 3.1: 0.835, 3.7: 0.845,
                    4.2: 0.795, 4.45: 0.72, 4.62: 0.55}),
        "top": K({0.0: 0.86, 0.08: 0.935, 0.3: 0.945, 0.62: 0.975, 0.85: 1.02, 1.2: 1.10, 1.7: 1.215, 2.05: 1.275,
                  2.35: 1.285, 2.6: 1.26, 2.85: 1.14, 3.12: 0.93, 3.3: 0.865, 3.8: 0.80, 4.25: 0.71, 4.48: 0.62,
                  4.62: 0.555}),
        "cab": K({0.0: 0.0, 0.68: 0.0, 0.80: 1.0, 3.08: 1.0, 3.20: 0.0, 4.62: 0.0}),
        "hw_roof": K({0.8: 0.68, 1.4: 0.60, 2.1: 0.575, 2.55: 0.60, 2.9: 0.68, 3.12: 0.74}),
    },
    "markers": {"cowl": 3.12, "ws_top": 2.55, "roof_rear": 1.80, "deck": 0.80, "side_rear": 1.45,
                "side_front": 3.0},
    "pillars": [(1.97, 2.0)],
    "a_pillar": "Paint",
    "frame_trim": "Trim",
    "belt_trim": "Trim",
    "roof_mat": "Paint",
    "details": aurora_details,
    "interior": aurora_interior,
}


# ----------------------------------------------------------------------------
# More helpers (SUV / supercar)
# ----------------------------------------------------------------------------

def arch_cladding(ctx, name, s_ax, width=0.06, a0=-14, a1=194, mat="TrimMatte"):
    D = ctx.D
    R = D["wheel"]["radius"]
    rc = R + D.get("arch_gap", 0.05) + width * 0.45
    pts = []
    for k in range(41):
        t = math.radians(a0 + (a1 - a0) * k / 40)
        # side view: a = s (front is larger s), b = z
        pts.append((s_ax - rc * math.cos(t), R + D.get("arch_dz", 0.0) + rc * math.sin(t)))
    return ctx.P.strip(name, pts, width, "right", ctx.M[mat], lift=0.0036, mirror=True)


def roof_rails(ctx, x, s0, s1, h=0.055, r=0.016):
    out = []
    for sx in (1, -1):
        pts = []
        n = 24
        for i in range(n + 1):
            sv = s0 + (s1 - s0) * i / n
            loc, nor = surface_point(ctx, "top", sx * x, sv)
            pts.append(loc + Vector((0, 0, h)))
        rail = cl.tube_along(f"RoofRail_{sx}", pts, r, ctx.M["Aluminium"], segs=10)
        rail.data.transform(Matrix.Translation(pts[0]) @ Matrix.Diagonal((1.6, 1, 0.75, 1)) @
                            Matrix.Translation(-pts[0]))
        out.append(rail)
        for sv in (s0 + 0.04, 0.5 * (s0 + s1), s1 - 0.04):
            loc, nor = surface_point(ctx, "top", sx * x, sv)
            out.append(cl.rounded_box(f"RailFoot_{sx}_{sv:.2f}", loc + Vector((0, 0, h * 0.5)), (0.04, 0.09, h + 0.01),
                                      ctx.M["TrimMatte"], levels=1))
    return out


def engine_bay(ctx, s0, s1, z):
    """Visible engine under the glass cover: block, 10 intake trumpets, covers."""
    B, M = ctx.B, ctx.M
    out = []
    sc = 0.5 * (s0 + s1)
    out.append(cl.rounded_box("EngineBlock", (0, B.y(sc), z - 0.15), (0.62, abs(s1 - s0), 0.52), M["Carbon"],
                              levels=1, bevel=0.03))
    for sx in (1, -1):
        out.append(cl.rounded_box(f"Plenum{sx}", (sx * 0.17, B.y(sc), z + 0.15), (0.16, abs(s1 - s0) * 0.95, 0.08),
                                  M["Aluminium"], levels=2, bevel=0.02))
        for i in range(5):
            sv = s0 + (s1 - s0) * (i + 0.5) / 5
            v, f, fm = cl.revolve([(0.0, 0.0), (0.028, 0.0), (0.03, 0.09), (0.036, 0.1)], 16)
            ob = cl.mesh_object(f"Trumpet{sx}{i}", v, f, [M["Chrome"]], fm)
            ob.data.transform(Matrix.Translation((sx * 0.17, B.y(sv), z + 0.165)) @ Matrix.Rotation(-math.pi / 2, 4, "Y"))
            out.append(ob)
    return out


def rear_wing(ctx, s_wing, z, span=1.62, chord=0.30, strut_x=0.42):
    B, M = ctx.B, ctx.M
    out = [cl.wing_profile_object("Wing", span, chord, 0.12, (0, B.y(s_wing) - chord * 0.5, z), M["Carbon"],
                                  angle=-8.0)]
    for sx in (1, -1):
        loc, nor = surface_point(ctx, "top", sx * strut_x, s_wing)
        hgt = z - loc.z + 0.01
        out.append(cl.rounded_box(f"WingStrut{sx}", (sx * strut_x, B.y(s_wing) - 0.02, loc.z + hgt / 2 - 0.01),
                                  (0.014, 0.14, hgt), M["Trim"], levels=0))
    for sx in (1, -1):  # end plates
        out.append(cl.rounded_box(f"EndPlate{sx}", (sx * span / 2, B.y(s_wing) + 0.0, z + 0.015),
                                  (0.008, 0.34, 0.11), M["Carbon"], levels=0))
    return out


# ----------------------------------------------------------------------------
# 2) Solano Terra EV — electric mid-size SUV (teal, black floating roof)
# ----------------------------------------------------------------------------

def terra_details(ctx):
    B, P, M = ctx.B, ctx.P, ctx.M
    out = []
    # --- Front: upright face, 3D grille, corner headlights, sculpted bumper -----
    grille = cl.chaikin([(-0.40, 0.935), (0.40, 0.935), (0.445, 0.905), (0.455, 0.655), (0.415, 0.615),
                         (-0.415, 0.615), (-0.455, 0.655), (-0.445, 0.905)], 2)
    out += grille_3d(ctx, "Grille", grille)
    hl = cl.chaikin([(0.485, 0.848), (0.80, 0.842), (0.885, 0.868), (0.875, 0.918), (0.62, 0.926),
                     (0.495, 0.892)], 2)
    out += light_unit(ctx, "Headlight", hl, "front", inner=[
        # signature: two blades joined at the outer end, like a "]"
        ("strip", [(0.56, 0.913), (0.845, 0.906), (0.858, 0.876), (0.845, 0.852), (0.60, 0.857)], 0.006,
         "Headlight"),
        ("poly", cl.ellipse(0.66, 0.882, 0.025, 0.021, 20), "Chrome"),
        ("poly", cl.ellipse(0.66, 0.882, 0.016, 0.014, 20), "Headlight"),
        ("poly", cl.ellipse(0.755, 0.881, 0.025, 0.021, 20), "Chrome"),
        ("poly", cl.ellipse(0.755, 0.881, 0.016, 0.014, 20), "Headlight"),
    ])
    out += plate(ctx, "PlateFront", 0.0, 0.522, "front")
    # Bumper corners: tall intakes with a chrome blade and an LED fog strip.
    side = cl.chaikin([(0.585, 0.44), (0.745, 0.44), (0.775, 0.50), (0.765, 0.625), (0.60, 0.625),
                       (0.575, 0.58)], 2)
    out += opening(ctx, "SideIntake", side, "front", surround="Trim",
                   slats=hslats(0.59, 0.76, 0.45, 0.57, 2, 0.01), slat_mat="TrimMatte")
    out += P.strip("Fog", [(0.62, 0.60), (0.74, 0.60)], 0.010, "front", M["Headlight"], lift=0.0054,
                   mirror=True, skirt=True)
    out += blade_on_surface(ctx, "SideBlade", [(0.79, 0.45), (0.795, 0.54), (0.785, 0.63)], "front",
                            0.016, 0.014, "Chrome")
    # Lower intake across the bumper with a chrome lip under it.
    low = cl.chaikin([(-0.54, 0.392), (0.54, 0.392), (0.57, 0.425), (0.55, 0.452), (-0.55, 0.452),
                      (-0.57, 0.425)], 2)
    out += opening(ctx, "LowerGrille", low, "front", mirror=False, surround="Trim",
                   slats=mesh_grid(-0.55, 0.55, 0.395, 0.45, 22, 2), slat_mat="TrimMatte")
    out += blade_on_surface(ctx, "BumperLip", [(-0.60, 0.378), (-0.3, 0.372), (0.0, 0.371), (0.3, 0.372),
                                               (0.60, 0.378)], "front", 0.012, 0.010, "Chrome", mirror=False)
    # Bonnet shut line (top view: a = x, b = s)
    out += P.strip("HoodGap", [(-0.80, 3.90), (-0.70, 4.62), (0.0, 4.72), (0.70, 4.62), (0.80, 3.90)], 0.004, "top",
                   M["Gap"], lift=0.0018)
    # --- Sides ----------------------------------------------------------------
    for tag, s_ax in (("F", B.axle_f), ("R", B.axle_r)):
        out += arch_cladding(ctx, "Arch" + tag, s_ax, width=0.07)
    out += P.strip("SillCladding", [(1.47, 0.29), (2.5, 0.285), (3.49, 0.29)], 0.16, "right", M["TrimMatte"],
                   lift=0.0036, mirror=True)
    out += P.strip("SillChrome", [(1.50, 0.375), (2.5, 0.37), (3.46, 0.375)], 0.012, "right", M["Aluminium"],
                   lift=0.0054, mirror=True, skirt=True)
    out += gap_line(ctx, "FrontDoor", [(2.25, 1.06), (2.22, 0.70), (2.24, 0.40), (2.32, 0.37), (3.38, 0.37),
                                       (3.46, 0.45), (3.50, 0.75), (3.48, 1.06)])
    out += gap_line(ctx, "RearDoor", [(1.10, 1.08), (1.16, 0.80), (1.40, 0.60), (1.42, 0.40), (1.50, 0.37),
                                      (2.20, 0.37)])
    out += handle(ctx, "HandleF", 2.48, 2.66, 0.915, mat="Chrome", h=0.024)
    out += handle(ctx, "HandleR", 1.36, 1.52, 0.925, mat="Chrome", h=0.024)
    out += gap_line(ctx, "ChargeDoor", cl.rounded_rect(0.62, 0.92, 0.16, 0.11, 0.025, 3) + [(0.70, 0.94)],
                    mirror=False)
    out += P.strip("Shoulder", [(0.3, 0.995), (2.5, 0.975), (4.3, 0.93)], 0.006, "right", M["Aluminium"],
                   lift=0.0036, mirror=True)
    # --- Rear -----------------------------------------------------------------
    tl = cl.chaikin([(0.40, 1.00), (0.80, 1.005), (0.86, 1.03), (0.80, 1.06), (0.40, 1.05)], 2)
    out += light_unit(ctx, "Taillight", tl, "rear", housing="Trim", lens="TailLens", inner=[
        ("strip", [(0.42, 1.03), (0.84, 1.032)], 0.012, "TailLight"),
        ("strip", [(0.60, 1.012), (0.82, 1.014)], 0.005, "Indicator"),
    ])
    out += P.strip("TailBarBase", [(-0.40, 1.03), (0.40, 1.03)], 0.03, "rear", M["Trim"], lift=0.0018)
    out += P.strip("TailBar", [(-0.40, 1.03), (0.40, 1.03)], 0.008, "rear", M["TailLight"], lift=0.0036)
    out += plate(ctx, "PlateRear", 0.0, 0.83, "rear")
    out += P.strip("TailgateGap", [(-0.70, 0.74), (0.0, 0.75), (0.70, 0.74)], 0.004, "rear", M["Gap"], lift=0.0018)
    rlow = cl.chaikin([(-0.75, 0.38), (0.75, 0.38), (0.78, 0.52), (-0.78, 0.52)], 2)
    out += P.patch("RearBumperLow", rlow, "rear", M["TrimMatte"], lift=0.0018)
    out += P.patch("SkidRear", cl.rounded_rect(0.0, 0.43, 0.9, 0.06, 0.02, 3), "rear", M["Aluminium"], lift=0.0036)
    for sx in (1, -1):
        out += P.strip(f"Reflector{sx}", [(sx * 0.62, 0.55), (sx * 0.76, 0.55)], 0.016, "rear", M["TailLens"],
                       lift=0.0018)
    out += roof_rails(ctx, 0.60, 0.55, 2.95)
    sp, _n = surface_point(ctx, "top", 0.0, 0.47)
    out.append(cl.wing_profile_object("RoofSpoiler", 1.30, 0.22, 0.10, (0, B.y(0.47), sp.z + 0.004), M["Trim"],
                                      angle=-12.0))
    out += mirrors(ctx, 3.50, 1.13, size=(0.24, 0.10, 0.13))
    return out


def terra_interior(ctx):
    return standard_interior(ctx, seat_s=2.40, z_floor=0.36, dash_s=3.36, dash_z=0.92, wheel_s=3.02, wheel_z=1.0,
                             sport=False, rear_seats=(1.45, 0.40), dash_w=1.50)


TERRA_EV = {
    "id": "terra_ev",
    "name": "Solano Terra EV",
    "length": 4.90, "axle_r": 1.0, "axle_f": 3.96,
    "track_f": 0.835, "track_r": 0.835,
    "paint": {"color": (0.06, 0.42, 0.45), "metallic": 1.0, "roughness": 0.36},
    "interior_accent": (0.82, 0.80, 0.76),
    "caliper_color": (0.10, 0.55, 0.85),
    "glass_tint": (0.55, 0.62, 0.64),
    "rim": {"color": (0.26, 0.27, 0.29), "accent": (0.80, 0.81, 0.83), "roughness": 0.25},
    "wheel": {"radius": 0.38, "rim_radius": 0.267, "width_f": 0.265, "width_r": 0.265, "style": "turbine",
              "dish": 0.035, "hub_radius": 0.085},
    "flare": 0.02, "flare_len": 0.5,
    "arch_gap": 0.055,
    "glass_bow": 0.010,
    "gt_drop": 0.12, "rail_drop": 0.05,
    "stations": 72,
    "curves": {
        "z_bot": K({0.0: 0.38, 0.35: 0.25, 1.0: 0.205, 3.96: 0.205, 4.55: 0.27, 4.90: 0.36}),
        "hw": K({0.0: 0.82, 0.15: 0.91, 0.55: 0.945, 1.0: 0.955, 2.5: 0.95, 3.96: 0.95, 4.5: 0.925, 4.75: 0.88,
                 4.90: 0.80}),
        "z_wide": K({0.0: 0.66, 1.0: 0.64, 2.5: 0.60, 3.96: 0.64, 4.9: 0.60}),
        "z_sh": K({0.0: 1.02, 0.4: 1.08, 1.2: 1.09, 2.5: 1.07, 3.4: 1.05, 3.96: 1.03, 4.5: 1.0, 4.9: 0.955}),
        "hw_sh": K({0.0: 0.78, 0.25: 0.85, 1.0: 0.885, 2.5: 0.875, 3.4: 0.885, 4.2: 0.88, 4.6: 0.85, 4.9: 0.74}),
        "top": K({0.0: 1.07, 0.08: 1.14, 0.25: 1.40, 0.45: 1.54, 0.8: 1.59, 1.5: 1.62, 2.6: 1.625, 3.0: 1.60,
                  3.3: 1.48, 3.55: 1.31, 3.78: 1.14, 3.96: 1.11, 4.5: 1.065, 4.8: 1.025, 4.9: 0.975}),
        "hood_dome": K({3.82: 0.0, 3.98: 0.012, 4.2: 0.02, 4.62: 0.02, 4.84: 0.01, 4.9: 0.0}),
        "cab": K({0.0: 0.0, 0.03: 0.0, 0.09: 1.0, 3.72: 1.0, 3.86: 0.0, 4.9: 0.0}),
        "hw_roof": K({0.1: 0.66, 0.5: 0.70, 1.5: 0.72, 3.0: 0.71, 3.5: 0.76, 3.78: 0.80}),
    },
    "markers": {"cowl": 3.78, "ws_top": 3.0, "roof_rear": 0.45, "deck": 0.09, "side_rear": 0.62,
                "side_front": 3.62},
    "pillars": [(1.08, 1.16), (2.18, 2.28)],
    "a_pillar": "Trim", "pillar_mat": "Trim", "c_pillar": "Trim",
    "frame_trim": "Chrome", "belt_trim": "Chrome", "roof_mat": "Trim", "rail_mat": "Trim",
    "details": terra_details,
    "interior": terra_interior,
}


# ----------------------------------------------------------------------------
# 3) Solano Vento R — mid-engine supercar (silver)
# ----------------------------------------------------------------------------

def vento_details(ctx):
    B, P, M = ctx.B, ctx.P, ctx.M
    out = []
    # --- Front: no grille, three intakes, angular lights ----------------------
    hl = cl.chaikin([(0.40, 0.470), (0.66, 0.49), (0.80, 0.53), (0.84, 0.575), (0.78, 0.585), (0.62, 0.545),
                     (0.42, 0.51), (0.37, 0.49)], 1)
    out += light_unit(ctx, "Headlight", hl, "front", inner=[
        ("strip", [(0.40, 0.488), (0.62, 0.508), (0.79, 0.545), (0.82, 0.572)], 0.010, "Headlight"),
        ("poly", cl.rounded_rect(0.56, 0.505, 0.07, 0.018, 0.006, 3), "Headlight"),
        ("poly", cl.rounded_rect(0.68, 0.525, 0.07, 0.018, 0.006, 3), "Headlight"),
    ])
    mid = cl.chaikin([(-0.36, 0.20), (0.36, 0.20), (0.40, 0.29), (0.30, 0.34), (-0.30, 0.34), (-0.40, 0.29)], 2)
    out += opening(ctx, "FrontIntake", mid, "front", mirror=False, surround="Carbon",
                   slats=mesh_grid(-0.38, 0.38, 0.205, 0.335, 14, 4), slat_mat="TrimMatte")
    side = cl.chaikin([(0.47, 0.20), (0.72, 0.21), (0.75, 0.30), (0.60, 0.37), (0.46, 0.30)], 1)
    out += opening(ctx, "SideIntake", side, "front", surround="Carbon",
                   slats=[([(0.50, 0.225 + 0.035 * i), (0.72, 0.235 + 0.03 * i)], 0.008) for i in range(3)])
    out += P.strip("Splitter", [(-0.62, 0.175), (0.0, 0.168), (0.62, 0.175)], 0.04, "front", M["Carbon"], lift=0.0018)
    # Front lid shut line (top view)
    out += P.strip("LidGap", [(-0.46, 3.25), (-0.42, 4.22), (0.0, 4.34), (0.42, 4.22), (0.46, 3.25)], 0.004, "top",
                   M["Gap"], lift=0.0018)
    v = cl.chaikin([(-0.22, 3.98), (0.22, 3.98), (0.18, 3.86), (-0.18, 3.86)], 2)
    out += opening(ctx, "HoodVent", v, "top", mirror=False, surround="Carbon",
                   slats=[([(-0.17, 3.885 + 0.03 * i), (0.17, 3.885 + 0.03 * i)], 0.007) for i in range(3)])
    # --- Sides ----------------------------------------------------------------
    out += gap_line(ctx, "DoorGap", [(1.98, 0.82), (1.92, 0.55), (1.96, 0.30), (2.05, 0.25), (2.92, 0.25),
                                     (3.0, 0.32), (3.02, 0.55), (2.98, 0.79)])
    intake = [(1.87, 0.46), (1.875, 0.73), (1.66, 0.785), (1.40, 0.665), (1.36, 0.52), (1.45, 0.455)]
    out += opening(ctx, "SideScoop", intake, "right", surround="Carbon", slat_mat="TrimMatte",
                   slats=[([(1.42, 0.52 + 0.06 * i), (1.85, 0.51 + 0.06 * i)], 0.008) for i in range(4)])
    out += P.strip("Blade", [(1.30, 0.40), (1.60, 0.38), (1.95, 0.40)], 0.03, "right", M["Carbon"], lift=0.0036,
                   mirror=True)
    out += P.strip("Skirt", [(1.25, 0.19), (2.2, 0.18), (3.10, 0.19)], 0.05, "right", M["Carbon"], lift=0.0018,
                   mirror=True, skirt=True)
    out += handle(ctx, "Handle", 2.03, 2.17, 0.70, mat="Trim", h=0.022)
    # Engine cover louvres (top view over the rear glass)
    for i in range(10):
        sv = 0.78 + 0.088 * i
        out += P.strip(f"Louvre{i}", [(-0.48, sv), (0.48, sv)], 0.03, "top", M["Trim"], lift=0.0018)
    # --- Rear -----------------------------------------------------------------
    tl = cl.chaikin([(0.30, 0.80), (0.70, 0.805), (0.82, 0.83), (0.80, 0.86), (0.66, 0.85), (0.30, 0.835)], 1)
    out += light_unit(ctx, "Taillight", tl, "rear", housing="Trim", lens="TailLens", inner=[
        ("strip", [(0.32, 0.82), (0.68, 0.825), (0.80, 0.845)], 0.012, "TailLight"),
        ("strip", [(0.50, 0.808), (0.72, 0.81)], 0.005, "Indicator"),
    ])
    vent = cl.chaikin([(-0.62, 0.58), (0.62, 0.58), (0.66, 0.76), (-0.66, 0.76)], 2)
    out += opening(ctx, "EngineVent", vent, "rear", mirror=False, surround="Carbon",
                   slats=mesh_grid(-0.64, 0.64, 0.585, 0.755, 22, 5), slat_mat="TrimMatte")
    out += plate(ctx, "PlateRear", 0.0, 0.47, "rear", w=0.48, h=0.105)
    diff = cl.chaikin([(-0.80, 0.24), (0.80, 0.24), (0.80, 0.36), (0.30, 0.40), (-0.30, 0.40), (-0.80, 0.36)], 2)
    out += opening(ctx, "Diffuser", diff, "rear", mirror=False, surround="Carbon", inside="Carbon",
                   slats=[([(x, 0.245), (x, 0.39)], 0.014) for x in (-0.58, -0.40, -0.14, 0.14, 0.40, 0.58)],
                   slat_mat="Trim")
    for sx in (1, -1):
        out += exhaust(ctx, sx * 0.27, 0.315, r=0.05, oval=1.35)
    out += rear_wing(ctx, 0.20, 1.07, span=1.52, chord=0.27)
    out += mirrors(ctx, 2.86, 0.86, size=(0.18, 0.085, 0.095))
    return out


def vento_interior(ctx):
    out = standard_interior(ctx, seat_s=2.0, z_floor=0.17, dash_s=2.72, dash_z=0.64, wheel_s=2.44, wheel_z=0.70,
                            seat_x=0.36, dash_w=1.36)
    out.append(cl.rounded_box("Bulkhead", (0, ctx.B.y(1.74), 0.55), (1.40, 0.04, 0.70), ctx.M["Interior"], levels=1))
    out += engine_bay(ctx, 0.85, 1.60, 0.55)
    return out


VENTO_R = {
    "id": "vento_r",
    "name": "Solano Vento R",
    "length": 4.45, "axle_r": 0.92, "axle_f": 3.57,
    "track_f": 0.81, "track_r": 0.81,
    "paint": {"color": (0.66, 0.67, 0.69), "metallic": 1.0, "roughness": 0.34},
    "glass_tint": (0.42, 0.45, 0.47),
    "interior_accent": (0.70, 0.08, 0.06),
    "caliper_color": (0.85, 0.12, 0.05),
    "rim": {"color": (0.12, 0.12, 0.13), "accent": (0.85, 0.86, 0.88), "roughness": 0.35},
    "wheel": {"radius": 0.34, "rim_radius": 0.254, "width_f": 0.245, "width_r": 0.30, "style": "y5",
              "dish": 0.055, "hub_radius": 0.08},
    "flare": 0.045, "flare_len": 0.42,
    "glass_bow": 0.014,
    "stations": 72,
    "curves": {
        "z_bot": K({0.0: 0.24, 0.25: 0.15, 0.9: 0.115, 3.6: 0.11, 4.2: 0.13, 4.45: 0.16}),
        "hw": K({0.0: 0.78, 0.15: 0.88, 0.5: 0.925, 0.92: 0.93, 1.6: 0.915, 2.4: 0.895, 3.57: 0.90, 4.1: 0.86,
                 4.3: 0.79, 4.45: 0.62}),
        "z_wide": K({0.0: 0.52, 0.92: 0.48, 2.2: 0.40, 3.57: 0.44, 4.45: 0.36}),
        "z_sh": K({0.0: 0.86, 0.5: 0.92, 0.92: 0.91, 1.6: 0.85, 2.3: 0.80, 2.9: 0.79, 3.3: 0.80, 3.57: 0.80,
                   3.9: 0.77, 4.15: 0.68, 4.32: 0.58, 4.45: 0.49}),
        "hw_sh": K({0.0: 0.64, 0.3: 0.79, 0.92: 0.855, 1.6: 0.82, 2.3: 0.77, 3.0: 0.80, 3.57: 0.83, 4.1: 0.78,
                    4.3: 0.70, 4.45: 0.52}),
        "top": K({0.0: 0.90, 0.1: 0.95, 0.4: 0.97, 0.66: 1.0, 1.0: 1.065, 1.45: 1.15, 1.75: 1.195, 2.05: 1.22,
                  2.3: 1.205, 2.6: 1.06, 3.0: 0.80, 3.3: 0.745, 3.8: 0.69, 4.2: 0.60, 4.45: 0.50}),
        "cab": K({0.0: 0.0, 0.45: 0.0, 0.72: 1.0, 2.92: 1.0, 3.06: 0.0, 4.45: 0.0}),
        "hw_roof": K({0.7: 0.56, 1.4: 0.56, 2.0: 0.57, 2.4: 0.60, 2.8: 0.70, 3.0: 0.74}),
    },
    "markers": {"cowl": 3.0, "ws_top": 2.32, "roof_rear": 1.72, "deck": 0.68, "side_rear": 1.86,
                "side_front": 2.92},
    "a_pillar": "Paint", "c_pillar": "Paint",
    "frame_trim": "Trim", "belt_trim": "Trim", "roof_mat": "Carbon", "rail_mat": "Paint",
    "details": vento_details,
    "interior": vento_interior,
}


CARS = {
    "aurora_gt": AURORA_GT,
    "terra_ev": TERRA_EV,
    "vento_r": VENTO_R,
}


# 20 more vehicles from the archetype factory (fleet.py).
from fleet import FLEET  # noqa: E402

CARS.update(FLEET)
