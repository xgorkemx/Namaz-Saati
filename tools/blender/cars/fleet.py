"""Fleet: 20 more original vehicles from one parametric archetype factory.

Every vehicle is a short spec (`p`): its centre-line silhouette (`top`), its
beltline (`belt`), the glass markers and a `look` block of front/rear/side
features. `make(p)` derives the other loft curves (underside, plan width,
shoulder width, greenhouse blend, roof width) so the shapes stay smooth and
rounded, and `fleet_details` places lights, grilles, doors, handles, mirrors,
trim and type-specific parts (bed rails, cargo box, bus doors, roof sign...).

Front/rear features are given as fractions of the face they sit on:
  u = x / face half-width, v = (z - face bottom) / face height
so the same numbers adapt to a city car or a bus.
"""
import math

from mathutils import Matrix, Vector

import car_lib as cl
from designs import (K, light_unit, opening, hslats, mesh_grid, gap_line, plate, surface_point, grille_3d,
                     blade_on_surface, exhaust, mirrors, standard_interior, arch_cladding, roof_rails, rear_wing)


# ----------------------------------------------------------------------------
# Archetype factory
# ----------------------------------------------------------------------------

def _keys(pairs, min_gap=0.025):
    out = []
    for s, v in sorted(pairs):
        if out and s - out[-1][0] < min_gap:
            continue
        out.append((round(s, 4), round(v, 4)))
    return out


def make(p):
    L, ar, af = p["L"], p["axle_r"], p["axle_f"]
    hw = p["hw"]
    ride = p["ride"]
    lr, lf = p.get("lift", (0.10, 0.09))
    W = dict(p["wheel"])
    W.setdefault("segments", 48)
    W.setdefault("dish", 0.04)
    W.setdefault("hub_radius", 0.08 if W["radius"] < 0.42 else 0.11)
    flare = p.get("flare", 0.02)
    m = dict(p["markers"])
    m.setdefault("side_front", m["cowl"] - 0.12)
    m.setdefault("side_rear", m["roof_rear"] - 0.05)
    top = cl.Curve(_keys(p["top"]))
    belt = cl.Curve(_keys(p["belt"]))

    # Underside: ride height between the axles, lifted at the overhangs.
    if "zbot" in p:
        zb = _keys(p["zbot"])
    else:
        oh_r, oh_f = ar, L - af
        zb = _keys([(0.0, ride + lr), (min(0.3, oh_r * 0.4), ride + lr * 0.4), (ar, ride), (af, ride),
                    (L - min(0.3, oh_f * 0.4), ride + lf * 0.4), (L, ride + lf)])
    # Plan view: rounded ends.
    tr, tf = p.get("taper", (0.10, 0.14))
    hwk = _keys([(0.0, hw - tr), (0.12, hw - tr * 0.45), (0.42, hw - tr * 0.1), (ar, hw), (af, hw - 0.004),
                 (L - 0.42, hw - tf * 0.12), (L - 0.16, hw - tf * 0.5), (L, hw - tf)])
    hwc = cl.Curve(hwk)
    tumble = p.get("tumble", 0.05)
    hsk = []
    for s, v in hwk:
        end = 1.0 + 0.6 * max(0.0, 1.0 - min(s, L - s) / 0.3)
        hsk.append((s, v - tumble * end))
    # Shoulder: the beltline, kept under the centre-line top.
    n = max(24, int(L / 0.12))
    zsk = []
    for i in range(n + 1):
        s = L * i / n
        zsk.append((s, min(belt(s), top(s) - 0.02)))
    for s, _v in _keys(p["belt"]):
        zsk.append((s, min(belt(s), top(s) - 0.02)))
    zsk = _keys(zsk, 0.02)
    zw = p.get("z_wide")
    if zw is None:
        bm_ = belt(0.5 * (ar + af))
        zw = ride + p.get("zw_frac", 0.42) * (bm_ - ride)
    # Greenhouse blend
    deck, cowl = m["deck"], m["cowl"]
    ramp = p.get("cab_ramp", 0.10)
    cab = _keys([(0.0, 0.0), (max(0.005, deck - ramp), 0.0), (deck, 1.0), (cowl - 0.04, 1.0),
                 (min(L - 0.01, cowl + 0.08), 0.0), (L, 0.0)], 0.005)
    ri = p.get("roof_inset", 0.22)
    hs_mid = hwc(0.5 * (ar + af)) - tumble
    hr = _keys([(deck, hwc(deck) - tumble - 0.10), (m["roof_rear"], hs_mid - ri), (m["ws_top"], hs_mid - ri + 0.02),
                (cowl, hwc(cowl) - tumble - 0.07)])
    curves = {
        "z_bot": zb,
        "hw": hwk,
        "z_wide": K({0.0: zw, L: zw}),
        "z_sh": zsk,
        "hw_sh": _keys(hsk),
        "top": _keys(p["top"]),
        "cab": cab,
        "hw_roof": hr,
    }
    if "hood_dome" in p:
        curves["hood_dome"] = _keys(p["hood_dome"])
    extra = list(p.get("extra_stations", []))
    for a, b in p.get("pillars", []):
        extra += [a, b]
    m["extra"] = extra
    tw = W["width_f"]
    track = p.get("track", hw + flare - tw / 2 - 0.012)
    D = {
        "id": p["id"],
        "name": p["name"],
        "kind": p["kind"],
        "length": L, "axle_r": ar, "axle_f": af,
        "track_f": track, "track_r": track,
        "paint": p["paint"],
        "paint2": p.get("paint2", p["paint"]),
        "interior_accent": p.get("interior_accent", (0.30, 0.30, 0.32)),
        "caliper_color": p.get("caliper_color", (0.30, 0.30, 0.32)),
        "glass_tint": p.get("glass_tint", (0.62, 0.68, 0.70)),
        "rim": p.get("rim", {"color": (0.70, 0.71, 0.73), "accent": (0.85, 0.86, 0.88), "roughness": 0.3}),
        "wheel": W,
        "flare": flare, "flare_len": p.get("flare_len", 0.45),
        "arch_gap": p.get("arch_gap", 0.05),
        "glass_bow": p.get("glass_bow", 0.012),
        "gt_drop": p.get("gt_drop", 0.075), "rail_drop": p.get("rail_drop", 0.028),
        "stations": p.get("stations", 56),
        "curves": curves,
        "markers": m,
        "pillars": p.get("pillars", []),
        "look": p.get("look", {}),
        "phys": p.get("phys", {}),
        "seats": p.get("seats", {}),
        "details": fleet_details,
        "interior": fleet_interior,
    }
    D["shoulder_crease"] = p.get("shoulder_crease", 0.8)
    for k in ("a_pillar", "pillar_mat", "c_pillar", "frame_trim", "belt_trim", "roof_mat", "rail_mat", "frit",
              "shoulder_crease", "shell"):
        if k in p:
            D[k] = p[k]
    D.setdefault("a_pillar", "Trim")
    D.setdefault("pillar_mat", "Trim")
    D.setdefault("frame_trim", "Trim")
    D.setdefault("belt_trim", "Trim")
    return D


# ----------------------------------------------------------------------------
# Shape helpers (2D outlines)
# ----------------------------------------------------------------------------

def rr_poly(x0, z0, x1, z1, taper=1.0, r=0.03):
    """Rounded trapezoid: bottom from x0..x1, top narrowed by `taper` about the centre."""
    cx = 0.5 * (x0 + x1)
    tx0, tx1 = cx + (x0 - cx) * taper, cx + (x1 - cx) * taper
    r = min(r, 0.3 * (z1 - z0), 0.3 * (x1 - x0))
    pts = [(x0 + r, z0), (x1 - r, z0), (x1, z0 + r), (tx1, z1 - r), (tx1 - r, z1), (tx0 + r, z1), (tx0, z1 - r),
           (x0, z0 + r)]
    return cl.chaikin(pts, 2)


def light_outline(style, x0, x1, z, h, slant=0.0):
    if style == "round":
        return cl.ellipse(0.5 * (x0 + x1), z, 0.5 * (x1 - x0), 0.5 * h, 32)
    if style == "rect":
        return cl.rounded_rect(0.5 * (x0 + x1), z + slant * 0.5, x1 - x0, h, min(h, x1 - x0) * 0.32, 4)
    if style == "slim":
        pts = [(x0, z - h * 0.22), (x1 - 0.04, z + slant - h * 0.5), (x1, z + slant - h * 0.1),
               (x1 - 0.02, z + slant + h * 0.5), (x0 + 0.01, z + h * 0.3)]
        return cl.chaikin(pts, 2)
    if style == "swept":
        pts = [(x0, z - h * 0.5), (x1 - 0.06, z + slant - h * 0.42), (x1, z + slant - h * 0.05),
               (x1 - 0.03, z + slant + h * 0.5), (x0 + 0.04, z + h * 0.5), (x0 - 0.01, z + h * 0.1)]
        return cl.chaikin(pts, 2)
    if style == "wedge":  # taillight wedge, taller at the outer end
        pts = [(x0, z - h * 0.3), (x1 - 0.03, z + slant - h * 0.5), (x1, z + slant - h * 0.2),
               (x1, z + slant + h * 0.45), (x1 - 0.04, z + slant + h * 0.5), (x0, z + h * 0.3)]
        return cl.chaikin(pts, 2)
    if style == "vertical":
        return cl.rounded_rect(0.5 * (x0 + x1), z, x1 - x0, h, min(x1 - x0, h) * 0.4, 4)
    if style == "drop":
        pts = [(x0, z), (0.5 * (x0 + x1), z - h * 0.5), (x1, z - h * 0.2), (x1, z + h * 0.25),
               (0.5 * (x0 + x1) + 0.02, z + h * 0.5), (x0 + 0.02, z + h * 0.2)]
        return cl.chaikin(pts, 2)
    raise ValueError(style)


class Face:
    """Front or rear face frame: fractions (u, v) -> view coords (x, z)."""

    def __init__(self, B, front):
        L = B.L
        s_in = L - 0.10 if front else 0.10
        s_end = L - 0.04 if front else 0.04
        self.W = B.hw(s_in)
        self.bot = B.zb(s_end) + 0.03
        self.top = min(B.zs(s_in), B.top(s_in))
        self.H = max(self.top - self.bot, 0.15)

    def x(self, u):
        return u * self.W

    def z(self, v):
        return self.bot + v * self.H


# ----------------------------------------------------------------------------
# Generic details
# ----------------------------------------------------------------------------

def _door_gap(ctx, name, s_f, s_r, z_top_off=0.012, view="right", mirror=True, bottom=0.16):
    """Door shut line: up the rear edge, along the sill, up the front edge;
    edges that would cross a wheel arch follow it at a small offset."""
    B, D = ctx.B, ctx.D
    R = D["wheel"]["radius"]
    rr = R + D.get("arch_gap", 0.05) + 0.06

    def zt(s):
        return B.zs(s) - z_top_off

    def zb(s):
        return B.zb(s) + bottom

    pts = []
    # rear edge (top -> bottom)
    clear_r = B.axle_r + rr
    if s_r < clear_r:
        pts.append((s_r, zt(s_r)))
        a0 = math.acos(max(-1.0, min(1.0, (s_r - B.axle_r) / rr)))
        for k in range(9):
            a = a0 * (1 - k / 8)
            pts.append((B.axle_r + rr * math.cos(a), R + rr * math.sin(a)))
        s_rb = clear_r
        pts.append((s_rb + 0.04, zb(s_rb)))
    else:
        pts += [(s_r, zt(s_r)), (s_r - 0.015, 0.5 * (zt(s_r) + zb(s_r))), (s_r + 0.01, zb(s_r) + 0.05),
                (s_r + 0.07, zb(s_r))]
    # front edge (bottom -> top)
    clear_f = B.axle_f - rr
    if s_f > clear_f:
        pts.append((clear_f - 0.04, zb(clear_f)))
        a0 = math.acos(max(-1.0, min(1.0, (B.axle_f - s_f) / rr)))
        for k in range(9):
            a = a0 * k / 8
            pts.append((B.axle_f - rr * math.cos(a), R + rr * math.sin(a)))
        pts.append((s_f, zt(s_f)))
    else:
        pts += [(s_f - 0.07, zb(s_f)), (s_f - 0.01, zb(s_f) + 0.05), (s_f + 0.012, 0.5 * (zt(s_f) + zb(s_f))),
                (s_f, zt(s_f))]
    return ctx.P.strip(name, pts, 0.004, view, ctx.M["Gap"], lift=0.0018, mirror=mirror)


def _handle(ctx, name, s, z, length=0.17, h=0.026, mat="Chrome", view="right", mirror=True):
    P, M = ctx.P, ctx.M
    out = P.patch(name + "_cup", cl.rounded_rect(s, z, length + 0.03, h + 0.02, 0.02, 3), view, M["Gap"],
                  lift=0.0018, mirror=mirror)
    out += P.patch(name, cl.rounded_rect(s, z, length, h, h * 0.45, 3), view, M[mat], lift=0.0036, mirror=mirror)
    return out


def front_details(ctx, F, lk):
    P, M = ctx.P, ctx.M
    out = []
    hl = lk.get("hl")
    if hl:
        style, u0, u1, v, hv, sl = hl
        x0, x1, z, h = F.x(u0), F.x(u1), F.z(v), hv * F.H
        slant = sl * F.H
        ol = light_outline(style, x0, x1, z, h, slant)
        inner = []
        if style == "round":
            cx, r = 0.5 * (x0 + x1), 0.5 * (x1 - x0)
            inner += [("poly", cl.ellipse(cx, z, r * 0.86, h * 0.43, 32), "Chrome"),
                      ("poly", cl.ellipse(cx, z, r * 0.55, h * 0.27, 28), "Headlight"),
                      ("strip", [(cx + r * 0.7 * math.cos(a), z + h * 0.35 * math.sin(a))
                                 for a in [math.radians(15 * k) for k in range(25)]], 0.006, "Headlight")]
        else:
            # DRL along the upper edge + one or two projectors
            zs_ = z + h * 0.26
            inner.append(("strip", [(x0 + 0.03, zs_), (0.5 * (x0 + x1), zs_ + slant * 0.5), (x1 - 0.035, zs_ + slant)],
                          max(0.005, min(0.012, h * 0.16)), "Headlight"))
            npj = lk.get("projectors", 2 if (x1 - x0) > 0.22 else 1)
            for k in range(npj):
                t = (k + 0.5) / npj
                px = x0 + 0.05 + (x1 - x0 - 0.1) * t
                pz = z - h * 0.12 + slant * t
                pr = min(0.034, h * 0.26)
                inner += [("poly", cl.ellipse(px, pz, pr, pr * 0.8, 20), "Chrome"),
                          ("poly", cl.ellipse(px, pz, pr * 0.62, pr * 0.5, 20), "Headlight")]
        out += light_unit(ctx, "Headlight", ol, "front", inner=inner)
        if lk.get("drl_bar"):
            zb_ = z + h * 0.26
            out += P.strip("DrlBarBase", [(-x0, zb_), (x0, zb_)], 0.024, "front", M["Trim"], lift=0.0018)
            out += P.strip("DrlBar", [(-x0 + 0.01, zb_), (x0 - 0.01, zb_)], 0.007, "front", M["Headlight"],
                           lift=0.0036)
    if lk.get("hl2"):  # second pair (round twins / fog lamps)
        style, u0, u1, v, hv = lk["hl2"]
        x0, x1, z, h = F.x(u0), F.x(u1), F.z(v), hv * F.H
        cx, r = 0.5 * (x0 + x1), 0.5 * (x1 - x0)
        out += light_unit(ctx, "Lamp2", light_outline(style, x0, x1, z, h), "front", inner=[
            ("poly", cl.ellipse(cx, z, r * 0.8, h * 0.4, 24), "Chrome"),
            ("poly", cl.ellipse(cx, z, r * 0.5, h * 0.25, 20), "Headlight")])
    g = lk.get("grille")
    if g:
        style, uw, v0, v1, taper = g
        w, z0, z1 = F.x(uw), F.z(v0), F.z(v1)
        ol = rr_poly(-w, z0, w, z1, taper, r=0.04)
        if style == "mesh":
            out += opening(ctx, "Grille", ol, "front", mirror=False, surround=lk.get("grille_rim", "Trim"),
                           slats=mesh_grid(-w, w, z0, z1, max(4, int(2 * w / 0.05)), max(2, int((z1 - z0) / 0.045))),
                           slat_mat="TrimMatte")
        elif style == "bars":
            nb = max(2, int((z1 - z0) / 0.05))
            out += opening(ctx, "Grille", ol, "front", mirror=False, surround=lk.get("grille_rim", "Chrome"),
                           slats=hslats(-w * min(1.0, taper), w * min(1.0, taper), z0, z1, nb, 0.02),
                           slat_mat=lk.get("bar_mat", "Chrome"))
        elif style == "3d":
            out += grille_3d(ctx, "Grille", ol, slat_dx=lk.get("slat_dx", 0.045), mat=lk.get("grille_mat", "Chrome"))
        elif style == "slot":
            out += opening(ctx, "Grille", ol, "front", mirror=False, surround=lk.get("grille_rim", "Trim"))
    lo = lk.get("lower")
    if lo:
        uw, v0, v1 = lo
        w, z0, z1 = F.x(uw), F.z(v0), F.z(v1)
        ol = rr_poly(-w, z0, w, z1, 1.06, r=0.035)
        out += opening(ctx, "LowerIntake", ol, "front", mirror=False, surround="Trim",
                       slats=mesh_grid(-w, w, z0, z1, max(4, int(2 * w / 0.055)), 2), slat_mat="TrimMatte")
    ci = lk.get("corner")
    if ci:
        u0, u1, v0, v1 = ci
        ol = rr_poly(F.x(u0), F.z(v0), F.x(u1), F.z(v1), 1.0, r=0.03)
        out += opening(ctx, "CornerIntake", ol, "front", surround="Trim",
                       slats=hslats(F.x(u0), F.x(u1), F.z(v0), F.z(v1), 2, 0.015), slat_mat="TrimMatte")
    fog = lk.get("fog")
    if fog:
        u, v, r = fog
        out += light_unit(ctx, "Fog", cl.ellipse(F.x(u), F.z(v), r, r * 0.85, 20), "front", inner=[
            ("poly", cl.ellipse(F.x(u), F.z(v), r * 0.6, r * 0.5, 16), "Headlight")])
    if lk.get("splitter") is not None:
        v = lk["splitter"]
        w = F.W * 0.82
        out += P.strip("Splitter", [(-w, F.z(v)), (0.0, F.z(v) - 0.006), (w, F.z(v))], 0.035, "front",
                       M["Carbon"], lift=0.0018)
    if lk.get("plate_f") is not None:
        out += plate(ctx, "PlateFront", 0.0, F.z(lk["plate_f"]), "front")
    if lk.get("bumper_f"):  # chrome bumper bar (retro / work vehicles)
        v, mat = lk["bumper_f"]
        out += blade_on_surface(ctx, "BumperF", [(-F.W * 0.92, F.z(v)), (-F.W * 0.5, F.z(v) - 0.004), (0.0, F.z(v) - 0.006),
                                                (F.W * 0.5, F.z(v) - 0.004), (F.W * 0.92, F.z(v))], "front", 0.07,
                                0.035, mat, mirror=False)
    return out


def rear_details(ctx, R_, lk):
    P, M = ctx.P, ctx.M
    out = []
    tl = lk.get("tl")
    if tl:
        style, u0, u1, v, hv, sl = tl
        x0, x1, z, h = R_.x(u0), R_.x(u1), R_.z(v), hv * R_.H
        slant = sl * R_.H
        ol = light_outline(style, x0, x1, z, h, slant)
        if style == "round":
            cx, r = 0.5 * (x0 + x1), 0.5 * (x1 - x0)
            inner = [("poly", cl.ellipse(cx, z, r * 0.72, h * 0.36, 24), "TailLight")]
        elif style == "vertical":
            cx = 0.5 * (x0 + x1)
            inner = [("strip", [(cx, z - h * 0.42), (cx, z + h * 0.42)], (x1 - x0) * 0.35, "TailLight"),
                     ("strip", [(cx, z - h * 0.42), (cx, z - h * 0.25)], (x1 - x0) * 0.6, "Indicator")]
        else:
            inner = [("strip", [(x0 + 0.03, z + h * 0.05), (0.5 * (x0 + x1), z + slant * 0.5 + h * 0.05),
                                (x1 - 0.03, z + slant + h * 0.05)], max(0.008, h * 0.22), "TailLight"),
                     ("strip", [(0.5 * (x0 + x1), z - h * 0.22 + slant * 0.5), (x1 - 0.05, z + slant - h * 0.22)],
                      0.005, "Indicator")]
        out += light_unit(ctx, "Taillight", ol, "rear", lit="TailLight", housing="Trim", lens="TailLens", inner=inner)
        if lk.get("tl_twin"):  # second round lamp inboard (muscle)
            d = (x1 - x0) * 1.15
            ol2 = light_outline(style, x0 - d, x1 - d, z, h)
            cx = 0.5 * (x0 + x1) - d
            out += light_unit(ctx, "Taillight2", ol2, "rear", lit="TailLight", housing="Trim", lens="TailLens",
                              inner=[("poly", cl.ellipse(cx, z, (x1 - x0) * 0.36, h * 0.36, 24), "TailLight")])
        if lk.get("tl_bar"):
            zb_ = z + slant * 0.0 + h * 0.05
            out += P.strip("TailBarBase", [(-x0, zb_), (x0, zb_)], 0.03, "rear", M["Trim"], lift=0.0018)
            out += P.strip("TailBar", [(-x0 + 0.01, zb_), (x0 - 0.01, zb_)], 0.008, "rear", M["TailLight"],
                           lift=0.0036)
    if lk.get("plate_r") is not None:
        out += plate(ctx, "PlateRear", 0.0, R_.z(lk["plate_r"]), "rear")
    rl = lk.get("rear_lower")
    if rl:
        uw, v0, v1, mat = rl
        ol = rr_poly(-R_.x(uw), R_.z(v0), R_.x(uw), R_.z(v1), 0.96, r=0.03)
        if mat == "diffuser":
            xs = [R_.x(uw) * f for f in (-0.6, -0.2, 0.2, 0.6)]
            out += opening(ctx, "Diffuser", ol, "rear", mirror=False, surround="Carbon", inside="Carbon",
                           slats=[([(x, R_.z(v0) + 0.01), (x, R_.z(v1) - 0.02)], 0.014) for x in xs], slat_mat="Trim")
        else:
            out += P.patch("RearLower", ol, "rear", M[mat], lift=0.0018)
    for i, ex in enumerate(lk.get("exhaust", [])):
        u, v, r, oval = ex
        out += exhaust(ctx, R_.x(u), R_.z(v), r=r, oval=oval)
    if lk.get("trunk_gap") is not None:
        v = lk["trunk_gap"]
        w = R_.W * 0.78
        out += P.strip("TrunkGap", [(-w, R_.z(v)), (0.0, R_.z(v) + 0.01), (w, R_.z(v))], 0.004, "rear", M["Gap"],
                       lift=0.0018)
    if lk.get("bumper_r"):
        v, mat = lk["bumper_r"]
        out += blade_on_surface(ctx, "BumperR", [(-R_.W * 0.92, R_.z(v)), (0.0, R_.z(v)), (R_.W * 0.92, R_.z(v))],
                                "rear", 0.07, 0.035, mat, mirror=False)
    return out


def side_details(ctx, lk):
    B, P, M, D = ctx.B, ctx.P, ctx.M, ctx.D
    m = D["markers"]
    R = D["wheel"]["radius"]
    out = []
    doors = lk.get("doors")
    if doors is None:
        sf = m["side_front"] + 0.03
        pil = D.get("pillars", [])
        if lk.get("n_doors", 4) == 4 and pil:
            b = pil[-1]
            doors = [(sf, 0.5 * (b[0] + b[1])), (0.5 * (b[0] + b[1]) - 0.01, max(m["side_rear"] - 0.02, B.axle_r))]
        else:
            doors = [(sf, max(m["side_rear"] + 0.15, sf - 1.25))]
    for i, (s_f, s_r) in enumerate(doors):
        out += _door_gap(ctx, f"Door{i}", s_f, s_r, bottom=lk.get("door_bottom", 0.16))
        if lk.get("handles", True):
            hz = B.zs(s_r + 0.2) - lk.get("handle_drop", 0.075)
            out += _handle(ctx, f"Handle{i}", s_r + 0.17, hz, mat=lk.get("handle_mat", "Chrome"))
    # Sill trim between the arches
    s0, s1 = B.axle_r + R + 0.12, B.axle_f - R - 0.12
    if s1 > s0 and lk.get("sill", True):
        z = B.zb(0.5 * (s0 + s1)) + 0.07
        out += P.strip("Sill", [(s0, z), (0.5 * (s0 + s1), z - 0.004), (s1, z)], lk.get("sill_w", 0.07), "right",
                       M[lk.get("sill_mat", "TrimMatte")], lift=0.0036, mirror=True)
    if lk.get("cladding"):
        w = lk["cladding"]
        for tag, s_ax in (("F", B.axle_f), ("R", B.axle_r)):
            out += arch_cladding(ctx, "Arch" + tag, s_ax, width=w)
    if lk.get("side_stripe"):
        z, wdt, mat = lk["side_stripe"]
        out += P.strip("SideStripe", [(0.12, z), (B.L * 0.5, z), (B.L - 0.15, z)], wdt, "right", M[mat],
                       lift=0.0036, mirror=True)
    if lk.get("chrome_belt", False):
        s_a, s_b = m["side_rear"] - 0.05, m["side_front"] + 0.05
        pts = [(s_a + (s_b - s_a) * k / 10, B.zs(s_a + (s_b - s_a) * k / 10) + 0.012) for k in range(11)]
        out += P.strip("BeltChrome", pts, 0.012, "right", M["Chrome"], lift=0.0036, mirror=True)
    if lk.get("fuel", True):
        s = B.axle_r + R + 0.25 if B.axle_r + R + 0.25 < doors[-1][1] - 0.1 else max(0.3, B.axle_r - 0.35)
        z = B.zs(s) - 0.12
        out += gap_line(ctx, "FuelDoor", cl.ellipse(s, z, 0.065, 0.065, 24) + [(s + 0.065, z)], mirror=False)
    ms = lk.get("mirror", (m["side_front"] - 0.03, None, (0.2, 0.09, 0.105)))
    s_m, z_m, size = ms
    if z_m is None:
        z_m = B.zs(s_m) + 0.05
    out += mirrors(ctx, s_m, z_m, size=size)
    return out


def top_details(ctx, lk):
    B, P, M, D = ctx.B, ctx.P, ctx.M, ctx.D
    m = D["markers"]
    out = []
    L = B.L
    if lk.get("hood_gap", True):
        hs = B.hs(m["cowl"] + 0.2)
        s0, s1 = m["cowl"] + 0.07, L - 0.16
        if s1 - s0 > 0.25:
            x0 = hs * 0.86
            out += P.strip("HoodGap", [(-x0, s0), (-x0 * 0.92, s1 - 0.12), (0.0, s1), (x0 * 0.92, s1 - 0.12), (x0, s0)],
                           0.004, "top", M["Gap"], lift=0.0018)
    if lk.get("hood_vent"):
        s0, s1, uw = lk["hood_vent"]
        x = uw * B.hs(s0)
        ol = rr_poly(-x, s0, x, s1, 0.85, r=0.03)
        out += opening(ctx, "HoodVent", ol, "top", mirror=False, surround="Trim",
                       slats=[([(-x * 0.85, s0 + (s1 - s0) * (k + 0.5) / 4), (x * 0.85, s0 + (s1 - s0) * (k + 0.5) / 4)],
                               0.008) for k in range(4)], slat_mat="TrimMatte")
    if lk.get("stripes"):
        x, wdt = lk["stripes"]
        for (a, b) in ((m["cowl"] + 0.04, L - 0.08), (m["roof_rear"] + 0.06, m["ws_top"] - 0.06), (0.1, m["deck"] - 0.06)):
            if b - a < 0.1:
                continue
            for sx in (1, -1):
                pts = [(sx * x, a + (b - a) * k / 20) for k in range(21)]
                out += P.strip(f"Stripe{sx}_{a:.2f}", pts, wdt, "top", M["Paint2"], lift=0.0036)
    if lk.get("rails"):
        x, s0, s1 = lk["rails"]
        out += roof_rails(ctx, x, s0, s1)
    if lk.get("sunroof"):
        s0, s1, uw = lk["sunroof"]
        x = uw
        out += P.patch("Sunroof", cl.rounded_rect(0.0, 0.5 * (s0 + s1), 2 * x, s1 - s0, 0.06, 4), "top", M["Trim"],
                       lift=0.0036)
        out += P.strip("SunroofRim", cl.rounded_rect(0.0, 0.5 * (s0 + s1), 2 * x, s1 - s0, 0.06, 4), 0.01, "top",
                       M["TrimMatte"], lift=0.0045, closed=True)
    sp = lk.get("spoiler")
    if sp:
        kind = sp[0]
        if kind == "wing":
            _, s_w, z, span, chord = sp
            out += rear_wing(ctx, s_w, z, span=span, chord=chord, strut_x=span * 0.28)
        elif kind == "roof":  # spoiler over the tailgate glass
            _, s_w, chord, mat = sp
            loc, _n = surface_point(ctx, "top", 0.0, s_w)
            span = 2 * B.hr(s_w + 0.1) + 0.04
            out.append(cl.wing_profile_object("RoofSpoiler", span, chord, 0.09, (0, B.y(s_w), loc.z + 0.004), M[mat],
                                              angle=-10.0))
        elif kind == "lip":
            _, s_w, mat = sp
            hs = B.hs(s_w)
            out += blade_on_surface(ctx, "DeckLip", [(-hs * 0.9, s_w), (0.0, s_w), (hs * 0.9, s_w)], "top", 0.02,
                                    0.04, mat, mirror=False)
    return out


def fleet_details(ctx):
    D, B = ctx.D, ctx.B
    lk = D["look"]
    out = []
    out += front_details(ctx, Face(B, True), lk)
    out += rear_details(ctx, Face(B, False), lk)
    out += side_details(ctx, lk)
    out += top_details(ctx, lk)
    for fn in lk.get("extras", []):
        out += fn(ctx)
    return out


def seat_layout(D, B):
    """Derived cabin positions (also used for the Godot spec)."""
    m = D["markers"]
    S = D.get("seats", {})
    belt = B.zs(m["cowl"] - 0.3)
    dash_s = S.get("dash_s", m["cowl"] - 0.32)
    dash_z = S.get("dash_z", belt - 0.13)
    wheel_s = S.get("wheel_s", dash_s - 0.30)
    wheel_z = S.get("wheel_z", dash_z + 0.07)
    seat_s = S.get("seat_s", wheel_s - 0.58)
    z_floor = S.get("z_floor", B.zb(seat_s) + 0.07 + max(0.0, belt - 0.92) * 0.55)
    seat_x = S.get("seat_x", min(0.37, B.hw(seat_s) * 0.41))
    return dict(dash_s=dash_s, dash_z=dash_z, wheel_s=wheel_s, wheel_z=wheel_z, seat_s=seat_s, z_floor=z_floor,
                seat_x=seat_x)


def fleet_interior(ctx):
    D, B = ctx.D, ctx.B
    S = seat_layout(D, B)
    rear = None
    if D["seats"].get("rear", True):
        rear = (S["seat_s"] - 0.92, S["z_floor"] + 0.04)
    out = standard_interior(ctx, seat_s=S["seat_s"], z_floor=S["z_floor"], dash_s=S["dash_s"], dash_z=S["dash_z"],
                            wheel_s=S["wheel_s"], wheel_z=S["wheel_z"], seat_x=S["seat_x"],
                            sport=D["seats"].get("sport", False), rear_seats=rear,
                            dash_w=min(1.5, 2 * B.hw(S["dash_s"]) - 0.36))
    for fn in D["seats"].get("extras", []):
        out += fn(ctx, S)
    return out


# ----------------------------------------------------------------------------
# Type-specific parts
# ----------------------------------------------------------------------------

def taxi_sign(ctx):
    B, M = ctx.B, ctx.M
    m = ctx.D["markers"]
    s = 0.5 * (m["roof_rear"] + m["ws_top"])
    loc, _n = surface_point(ctx, "top", 0.0, s)
    out = [cl.rounded_box("TaxiSignBase", (0, B.y(s), loc.z + 0.02), (0.5, 0.2, 0.04), M["TrimMatte"], levels=1),
           cl.rounded_box("TaxiSign", (0, B.y(s), loc.z + 0.1), (0.62, 0.16, 0.13), M["Plate"], levels=2, bevel=0.03)]
    for sy in (1, -1):
        out.append(cl.rounded_box(f"TaxiSignLit{sy}", (0, B.y(s) + sy * 0.081, loc.z + 0.1), (0.5, 0.006, 0.06),
                                  M["Indicator"], levels=0))
    return out


def checker_band(ctx):
    """Taxi checker band along both sides (two staggered rows of squares)."""
    B, P, M = ctx.B, ctx.P, ctx.M
    out = []
    sq = 0.045
    s = 0.45
    k = 0
    z0 = B.zs(2.0) - 0.16
    while s < B.L - 0.6:
        for row in (0, 1):
            if (k + row) % 2 == 0:
                out += P.patch(f"Chk{k}_{row}", cl.rounded_rect(s, z0 + row * sq, sq, sq, 0.002, 1), "right",
                               M["TrimMatte"], lift=0.0036, mirror=True)
        s += sq
        k += 1
    return out


def spare_wheel(ctx):
    D, B, M = ctx.D, ctx.B, ctx.M
    w = cl.build_wheel("Spare", D, M, front=False)
    R = D["wheel"]["radius"]
    z = B.zb(0.0) + R + 0.18
    loc, _n = surface_point(ctx, "rear", 0.0, z)
    hw_ = D["wheel"]["width_r"]
    w.data.transform(Matrix.Translation((0, loc.y + hw_ * 0.5 + 0.03, z)) @ Matrix.Rotation(-math.pi / 2, 4, "Z"))
    cover = cl.rounded_box("SpareMount", (0, loc.y + 0.02, z), (0.18, 0.08, 0.18), M["TrimMatte"], levels=1)
    return [w, cover]


def bed_parts(ctx):
    """Pickup: covered bed with rails, tonneau seams, tailgate and step bars."""
    B, P, M, D = ctx.B, ctx.P, ctx.M, ctx.D
    m = D["markers"]
    out = []
    s_end = m["deck"] - 0.10
    hs = B.hs(1.0)
    for sx in (1, -1):
        pts = [(sx * (hs - 0.035), 0.06 + (s_end - 0.06) * k / 20) for k in range(21)]
        out += P.strip(f"BedRail{sx}", pts, 0.06, "top", M["TrimMatte"], lift=0.0036)
    for k in range(1, 4):
        s = 0.06 + (s_end - 0.06) * k / 4
        out += P.strip(f"Tonneau{k}", [(-hs + 0.07, s), (hs - 0.07, s)], 0.005, "top", M["Gap"], lift=0.0018)
    out += P.patch("Tonneau", cl.rounded_rect(0.0, 0.5 * (0.06 + s_end), 2 * hs - 0.15, s_end - 0.08, 0.03, 3), "top",
                   M["TrimMatte"], lift=0.0018)
    R_ = Face(B, False)
    z_t = B.zs(0.08) - 0.03
    out += P.strip("Tailgate", [(-R_.W * 0.86, z_t), (R_.W * 0.86, z_t)], 0.004, "rear", M["Gap"], lift=0.0018)
    out += P.patch("TailgateHandle", cl.rounded_rect(0.0, z_t - 0.07, 0.2, 0.04, 0.015, 3), "rear", M["TrimMatte"],
                   lift=0.0036)
    # Cab rear window on the back wall
    zr0, zr1 = B.top(1.9) + 0.22, B.top(m["roof_rear"]) - 0.12
    hr = B.hr(m["roof_rear"]) - 0.06
    out += P.patch("CabRearWindow", rr_poly(-hr, zr0, hr, zr1, 0.92, r=0.05), "rear", M["Trim"], lift=0.0036)
    # Step bars between the arches
    R = D["wheel"]["radius"]
    s0, s1 = B.axle_r + R + 0.1, B.axle_f - R - 0.1
    z = B.zb(2.5) - 0.02
    for sx in (1, -1):
        x = B.hw(2.5) - 0.06
        out.append(cl.tube_along(f"StepBar{sx}", [Vector((sx * x, B.y(s0), z)), Vector((sx * x, B.y(s1), z))], 0.035,
                                 M["Aluminium"], segs=12))
    return out


def box_parts(ctx):
    """Box truck: cab/box gap, roll-up rear door, chassis, tank, guards."""
    B, P, M, D = ctx.B, ctx.P, ctx.M, ctx.D
    m = D["markers"]
    out = []
    s_gap = m["deck"] - 0.11
    zt = B.top(s_gap - 0.1)
    out += P.strip("BoxGap", [(s_gap, B.zb(s_gap) + 0.02), (s_gap, zt + 0.2)], 0.03, "right", M["Gap"], lift=0.0018,
                   mirror=True)
    R_ = Face(B, False)
    rt = B.zs(0.1) - 0.05
    for k in range(1, 9):
        z = R_.bot + 0.12 + (rt - R_.bot - 0.12) * k / 9
        out += P.strip(f"Roller{k}", [(-R_.W * 0.82, z), (R_.W * 0.82, z)], 0.006, "rear", M["Gap"], lift=0.0018)
    out += P.strip("DoorFrame", rr_poly(-R_.W * 0.88, R_.bot + 0.08, R_.W * 0.88, rt, 1.0, r=0.04), 0.025, "rear",
                   M["Aluminium"], lift=0.0036, closed=True)
    # Chassis rails and tank under the box
    R = D["wheel"]["radius"]
    zc = R + 0.05
    for sx in (1, -1):
        out.append(cl.rounded_box(f"Rail{sx}", (sx * 0.45, B.y(0.5 * B.L), zc), (0.12, B.L - 0.8, 0.22), M["Underbody"],
                                  levels=0))
    s_t = B.axle_r + R + 0.9
    out.append(cl.tube_along("Tank", [Vector((B.hw(s_t) - 0.42, B.y(s_t - 0.4), zc)),
                                      Vector((B.hw(s_t) - 0.42, B.y(s_t + 0.4), zc))], 0.24, M["Aluminium"], segs=20))
    for sx in (1, -1):
        for zz in (zc - 0.12, zc + 0.08):
            s0, s1 = B.axle_r + R + 0.12, B.axle_f - R - 0.12
            if sx > 0:
                s0 = s_t + 0.48
            out.append(cl.rounded_box(f"Guard{sx}{zz:.2f}", (sx * (B.hw(2.0) - 0.08), B.y(0.5 * (s0 + s1)), zz),
                                      (0.04, s1 - s0, 0.07), M["Aluminium"], levels=0))
    out.append(cl.rounded_box("UnderRun", (0, B.y(0.08), zc - 0.05), (2 * B.hw(0.1) - 0.3, 0.1, 0.12), M["Underbody"],
                              levels=0))
    return out


def bus_parts(ctx):
    """City bus: two passenger doors on the kerb side, destination display,
    engine grille and rear window."""
    B, P, M, D = ctx.B, ctx.P, ctx.M, ctx.D
    out = []
    R = D["wheel"]["radius"]
    for i, (s0, s1) in enumerate(((B.axle_f + R + 0.22, B.L - 0.35), (4.55, 5.75))):
        zb_, zt = B.zb(s0) + 0.1, B.zs(s0) + 0.75
        ol = cl.rounded_rect(0.5 * (s0 + s1), 0.5 * (zb_ + zt), s1 - s0, zt - zb_, 0.06, 3)
        out += P.patch(f"BusDoor{i}", ol, "left", M["Trim"], lift=0.0036)
        out += P.strip(f"BusDoorRim{i}", ol, 0.03, "left", M["TrimMatte"], lift=0.0054, closed=True)
        sm = 0.5 * (s0 + s1)
        out += P.strip(f"BusDoorSplit{i}", [(sm, zb_ + 0.02), (sm, zt - 0.02)], 0.02, "left", M["TrimMatte"],
                       lift=0.0054)
    F = Face(B, True)
    zt = B.top(B.L - 0.3) - 0.1
    out += P.patch("DestSign", cl.rounded_rect(0.0, zt - 0.12, 1.5, 0.2, 0.03, 3), "front", M["Trim"], lift=0.0036)
    out += P.strip("DestLed", [(-0.6, zt - 0.12), (0.6, zt - 0.12)], 0.06, "front", M["Indicator"], lift=0.0054)
    R_ = Face(B, False)
    out += P.patch("RearWindow", rr_poly(-R_.W * 0.75, R_.top + 0.5, R_.W * 0.75, R_.top + 1.15, 1.0, r=0.08), "rear",
                   M["Trim"], lift=0.0036)
    eg = rr_poly(-R_.W * 0.7, R_.bot + 0.25, R_.W * 0.7, R_.bot + 0.75, 1.0, r=0.05)
    out += opening(ctx, "EngineGrille", eg, "rear", mirror=False, surround="TrimMatte",
                   slats=hslats(-R_.W * 0.66, R_.W * 0.66, R_.bot + 0.27, R_.bot + 0.73, 7, 0.0), slat_mat="TrimMatte")
    return out


def bus_interior(ctx, S):
    B, M = ctx.B, ctx.M
    out = []
    zf = S["z_floor"]
    for i in range(9):
        s = 1.2 + i * 0.82
        if 4.4 < s < 5.9:
            continue
        for sx in (1, -1):
            x = sx * (B.hw(s) - 0.42)
            out.append(cl.rounded_box(f"BusSeat{i}{sx}", (x, B.y(s), zf + 0.42), (0.85, 0.42, 0.1), M["InteriorAccent"],
                                      levels=1))
            out.append(cl.rounded_box(f"BusSeatBack{i}{sx}", (x, B.y(s - 0.2), zf + 0.68), (0.85, 0.06, 0.5),
                                      M["InteriorAccent"], levels=1))
    for i in range(6):
        s = 1.6 + i * 1.3
        out.append(cl.tube_along(f"Pole{i}", [Vector((0.45, B.y(s), zf)), Vector((0.45, B.y(s), zf + 1.95))], 0.018,
                                 M["Aluminium"], segs=8, caps=False))
    out.append(cl.rounded_box("BusFloor", (0, B.y(B.L * 0.5), zf - 0.02), (2 * B.hw(5.0) - 0.2, B.L - 0.8, 0.04),
                              M["TrimMatte"], levels=0))
    return out


def micro_front(ctx):
    """Retro microbus: two-tone V panel on the nose."""
    B, P, M = ctx.B, ctx.P, ctx.M
    F = Face(B, True)
    zt = F.top - 0.02
    v = [(-F.W * 0.95, zt), (F.W * 0.95, zt), (F.W * 0.98, zt - 0.08), (0.18, F.z(0.30)), (-0.18, F.z(0.30)),
         (-F.W * 0.98, zt - 0.08)]
    return P.patch("NoseV", cl.chaikin(v, 2), "front", M["Paint2"], lift=0.0018)


def muscle_bits(ctx):
    B, P, M = ctx.B, ctx.P, ctx.M
    F = Face(B, True)
    out = []
    # Hood scoop
    m = ctx.D["markers"]
    s0, s1 = m["cowl"] + 0.25, m["cowl"] + 0.85
    loc, nor = surface_point(ctx, "top", 0.0, 0.5 * (s0 + s1))
    out.append(cl.rounded_box("HoodScoop", (0, B.y(0.5 * (s0 + s1)), loc.z + 0.02), (0.5, s1 - s0, 0.09), M["Paint"],
                              levels=2, bevel=0.035))
    out.append(cl.rounded_box("ScoopMouth", (0, B.y(s1) - 0.01, loc.z + 0.045), (0.4, 0.03, 0.04), M["Gap"], levels=1))
    return out


def van_parts(ctx):
    """Panel van: sliding door track and rear barn doors."""
    B, P, M = ctx.B, ctx.P, ctx.M
    out = []
    R_ = Face(B, False)
    rt = B.zs(0.1) - 0.06
    out += P.strip("BarnSplit", [(0.0, R_.bot + 0.12), (0.0, rt)], 0.005, "rear", M["Gap"], lift=0.0018)
    out += P.strip("BarnFrame", rr_poly(-R_.W * 0.86, R_.bot + 0.1, R_.W * 0.86, rt, 1.0, r=0.06), 0.004, "rear",
                   M["Gap"], lift=0.0018, closed=True)
    for sx in (1, -1):
        out += P.patch(f"BarnWindow{sx}", cl.rounded_rect(sx * R_.W * 0.42, rt - 0.3, R_.W * 0.66, 0.36, 0.05, 3),
                       "rear", M["Trim"], lift=0.0036)
    out += P.patch("BarnHandle", cl.rounded_rect(0.09, R_.z(0.5), 0.05, 0.16, 0.015, 3), "rear", M["TrimMatte"],
                   lift=0.0036)
    # sliding door on the kerb side (left view = -X)
    s0, s1 = 2.35, 3.35
    z0, z1 = B.zb(2.8) + 0.16, B.zs(2.8) + 0.62
    out += P.strip("SlideDoor", cl.rounded_rect(0.5 * (s0 + s1), 0.5 * (z0 + z1), s1 - s0, z1 - z0, 0.05, 3), 0.004,
                   "left", M["Gap"], lift=0.0018, closed=True)
    out += P.strip("SlideTrack", [(0.3, B.zs(1.5) + 0.45), (s0, B.zs(1.5) + 0.45)], 0.012, "left", M["TrimMatte"],
                   lift=0.0036)
    out += _handle(ctx, "SlideHandle", s1 - 0.12, B.zs(s1) - 0.06, view="left", mirror=False, mat="TrimMatte")
    return out


# ----------------------------------------------------------------------------
# Physics presets (Godot VehicleSpec)
# ----------------------------------------------------------------------------

PHYS = {
    "city": dict(mass=980, force=6200, vmax=150, gears=(3.6, 2.1, 1.4, 1.05, 0.85), fd=4.0, red=6400, rwd=False,
                 fwd=True, brake=38, steer=38, stiff=40, damp=(1.6, 2.1), slip=3.0, roll=0.16),
    "car": dict(mass=1420, force=8600, vmax=195, gears=(3.4, 2.15, 1.5, 1.12, 0.9, 0.74), fd=3.7, red=6600,
                rwd=False, fwd=True, brake=48, steer=35, stiff=44, damp=(1.7, 2.2), slip=3.2, roll=0.12),
    "sport": dict(mass=1480, force=12000, vmax=250, gears=(3.6, 2.4, 1.75, 1.35, 1.08, 0.88), fd=3.4, red=7200,
                  rwd=True, fwd=False, brake=60, steer=34, stiff=55, damp=(2.0, 2.6), slip=3.6, roll=0.08),
    "hyper": dict(mass=1450, force=15500, vmax=320, gears=(3.3, 2.3, 1.75, 1.4, 1.15, 0.95, 0.8), fd=3.3,
                  red=8500, rwd=True, fwd=True, brake=72, steer=32, stiff=64, damp=(2.2, 2.8), slip=4.1, roll=0.06),
    "suv": dict(mass=2150, force=13500, vmax=200, gears=(3.3, 2.1, 1.5, 1.15, 0.92, 0.76), fd=3.7, red=6400,
                rwd=True, fwd=True, brake=72, steer=35, stiff=40, damp=(1.8, 2.4), slip=3.3, roll=0.14),
    "offroad": dict(mass=2050, force=12500, vmax=170, gears=(3.8, 2.3, 1.55, 1.15, 0.9), fd=4.1, red=6000,
                    rwd=True, fwd=True, brake=66, steer=38, stiff=34, damp=(1.6, 2.2), slip=3.4, roll=0.16),
    "pickup": dict(mass=2300, force=13500, vmax=185, gears=(3.6, 2.2, 1.5, 1.12, 0.9, 0.75), fd=3.9, red=6000,
                   rwd=True, fwd=True, brake=72, steer=36, stiff=38, damp=(1.7, 2.3), slip=3.2, roll=0.15),
    "van": dict(mass=2400, force=11500, vmax=160, gears=(3.9, 2.3, 1.5, 1.1, 0.85), fd=4.1, red=5600, rwd=False,
                fwd=True, brake=70, steer=36, stiff=38, damp=(1.7, 2.3), slip=3.1, roll=0.18),
    "truck": dict(mass=6500, force=26000, vmax=115, gears=(5.2, 3.2, 2.1, 1.45, 1.0, 0.8), fd=4.6, red=3200,
                  rwd=True, fwd=False, brake=150, steer=36, stiff=36, damp=(1.8, 2.4), slip=3.0, roll=0.22),
    "bus": dict(mass=11000, force=40000, vmax=95, gears=(4.8, 2.9, 1.9, 1.35, 1.0), fd=5.0, red=2600, rwd=True,
                fwd=False, brake=240, steer=40, stiff=34, damp=(1.9, 2.5), slip=3.0, roll=0.25),
}


def godot_tres(D):
    """VehicleSpec resource text for this design."""
    B = cl.Body(D)
    m = D["markers"]
    S = seat_layout(D, B)
    ph = dict(PHYS[D["phys"].get("preset", "car")])
    ph.update({k: v for k, v in D["phys"].items() if k != "preset"})
    sm = B.s_mid
    L = D["length"]
    hw = max(v for _s, v in D["curves"]["hw"])
    ride = B.zb(sm)
    belt = B.zs(sm)
    roof = max(B.top(s) for s in [m["roof_rear"] + (m["ws_top"] - m["roof_rear"]) * k / 8 for k in range(9)])
    if D["kind"] in ("truck",):
        roof = max(roof, max(v for _s, v in D["curves"]["top"]))
    body_h = belt - ride
    hl_v = D["look"].get("hl", (None, 0.6, 0.9, 0.8, 0.1, 0.0))
    F = Face(B, True)
    hl_z = F.z(hl_v[3])
    hl_u = 0.5 * (hl_v[1] + hl_v[2]) * F.W / (2 * hw)
    seat = (S["seat_x"], S["z_floor"] + 0.02, S["seat_s"] - sm)
    door = (hw + 0.17, S["z_floor"] + 0.25, S["seat_s"] - sm + 0.42)
    hood = (0.0, B.top(m["cowl"]) + 0.12, m["cowl"] + 0.14 - sm)
    if D["kind"] in ("truck", "bus", "van"):
        hood = (0.0, B.zs(m["cowl"]) + 0.5, m["cowl"] - 0.25 - sm)
    cab_s0 = m["deck"] if D["kind"] not in ("pickup", "truck", "van") else max(m["deck"], m["roof_rear"] - 0.1)
    cab_len = (m["cowl"] - cab_s0) * 0.92
    cab_c = 0.5 * (m["cowl"] + cab_s0) - sm
    cab_h = max(0.2, roof - belt - 0.06)
    hr = B.hr(0.5 * (m["roof_rear"] + m["ws_top"]))
    W_ = D["wheel"]
    R = W_["radius"]
    gears = ", ".join(f"{g:g}" for g in ph["gears"])
    lines = [
        '[gd_resource type="Resource" script_class="VehicleSpec" load_steps=2 format=3]',
        "",
        '[ext_resource type="Script" path="res://scripts/vehicles/vehicle_spec.gd" id="1"]',
        "",
        "[resource]",
        'script = ExtResource("1")',
        f'id = "{D["id"]}"',
        f'display_name = "{D["name"]}"',
        f'model_path = "res://assets/vehicles/solano/{D["id"]}.glb"',
        'front_left_wheel = "Wheel_FL"',
        'front_right_wheel = "Wheel_FR"',
        'rear_axle = ""',
        'rear_left_wheel = "Wheel_RL"',
        'rear_right_wheel = "Wheel_RR"',
        'caliper_prefix = "Caliper_"',
        "detailed_materials = true",
        f"seat_offset = Vector3({seat[0]:.2f}, {seat[1]:.2f}, {seat[2]:.2f})",
        f"driver_door_offset = Vector3({door[0]:.2f}, {door[1]:.2f}, {door[2]:.2f})",
        f"headlight_height = {hl_z:.2f}",
        f"headlight_spread = {min(0.42, max(0.22, hl_u)):.2f}",
        f"hood_camera = Vector3({hood[0]:.2f}, {hood[1]:.2f}, {hood[2]:.2f})",
        f"mass = {float(ph['mass']):.1f}",
        f"center_of_mass = Vector3(0, {ride + 0.45 * body_h:.2f}, {0.04 if D['kind'] != 'bus' else -0.3:.2f})",
        f"body_size = Vector3({2 * hw - 0.04:.2f}, {body_h + 0.02:.2f}, {L - 0.06:.2f})",
        f"body_offset = Vector3(0, {ride + body_h * 0.5:.2f}, {0.5 * L - sm:.2f})",
        f"cabin_size = Vector3({2 * hr + 0.1:.2f}, {cab_h:.2f}, {cab_len:.2f})",
        f"cabin_offset = Vector3(0, {belt + 0.03 + cab_h * 0.5:.2f}, {cab_c:.2f})",
        f"max_engine_force = {float(ph['force']):.1f}",
        f"max_speed_kmh = {float(ph['vmax']):.1f}",
        f"reverse_speed_kmh = {min(34.0, ph['vmax'] * 0.25):.1f}",
        f"gear_ratios = PackedFloat32Array({gears})",
        f"final_drive = {ph['fd']}",
        f"redline_rpm = {float(ph['red']):.1f}",
        f"drive_rear = {'true' if ph['rwd'] else 'false'}",
        f"drive_front = {'true' if ph['fwd'] else 'false'}",
        f"brake_force = {float(ph['brake']):.1f}",
        f"handbrake_force = {float(ph['brake']) * 1.25:.1f}",
        f"max_steer_deg = {float(ph['steer']):.1f}",
        f"high_speed_steer_deg = {8.0 if ph['vmax'] > 140 else 12.0:.1f}",
        "steer_speed = 3.2",
        f"wheel_radius = {R:.3f}",
        f"suspension_rest = {0.15 if R < 0.37 else 0.2:.2f}",
        f"static_sag = {0.1 if R < 0.37 else 0.12:.2f}",
        f"suspension_travel = {0.16 if R < 0.37 else 0.22:.2f}",
        f"suspension_stiffness = {float(ph['stiff']):.1f}",
        f"suspension_max_force = {ph['mass'] * 7.0:.1f}",
        f"damping_compression = {ph['damp'][0]}",
        f"damping_relaxation = {ph['damp'][1]}",
        f"friction_slip = {ph['slip']}",
        "rear_handbrake_slip = 1.2",
        f"roll_influence = {ph['roll']}",
        "",
    ]
    return "\n".join(lines)


# ----------------------------------------------------------------------------
# The 20 designs
# ----------------------------------------------------------------------------

def W_(r, rim, w, style, wr=None, **kw):
    d = {"radius": r, "rim_radius": rim, "width_f": w, "width_r": wr or w, "style": style}
    d.update(kw)
    return d


def P_(color, metallic=0.0, roughness=0.32):
    return {"color": color, "metallic": metallic, "roughness": roughness}


SPECS = [
    # 1) Mid-size family sedan
    dict(id="brisa_sedan", name="Marea Brisa", kind="car", L=4.78, axle_r=1.02, axle_f=3.80, hw=0.905, ride=0.155,
         wheel=W_(0.33, 0.229, 0.225, "y5", spokes=6), paint=P_((0.86, 0.87, 0.86), 0.4, 0.3),
         top=[(0, .80), (.07, .92), (.3, .965), (.7, .99), (1.0, 1.02), (1.3, 1.14), (1.7, 1.32), (2.05, 1.425),
              (2.5, 1.455), (2.85, 1.43), (3.1, 1.33), (3.3, 1.18), (3.48, 1.04), (3.9, .955), (4.35, .885), (4.6, .80),
              (4.78, .66)],
         belt=[(0, .84), (.3, .92), (1.0, .945), (2.0, .93), (3.0, .905), (3.5, .89), (3.9, .87), (4.4, .82),
               (4.65, .74), (4.78, .60)],
         markers=dict(cowl=3.45, ws_top=2.88, roof_rear=2.0, deck=1.02, side_rear=1.42, side_front=3.32),
         pillars=[(2.36, 2.44)], taper=(0.12, 0.16), hood_dome=[(3.5, 0), (3.7, .01), (4.4, .01), (4.7, 0)],
         look=dict(hl=("swept", .44, .97, .80, .20, .07), grille=("mesh", .38, .52, .82, .88), lower=(.50, .02, .17),
                   plate_f=.33, tl=("wedge", .42, .97, .84, .16, .05), plate_r=.48,
                   trunk_gap=.80, rear_lower=(.75, .04, .2, "TrimMatte"), chrome_belt=True),
         phys=dict(preset="car")),
    # 2) Tiny city car
    dict(id="pico_city", name="Pico", kind="city", L=3.45, axle_r=0.62, axle_f=2.92, hw=0.80, ride=0.15,
         wheel=W_(0.29, 0.19, 0.175, "steel", hubcap=0.17, holes=6), paint=P_((0.96, 0.76, 0.16), 0.0, 0.28),
         rim={"color": (0.85, 0.86, 0.87), "accent": (0.92, 0.92, 0.93), "roughness": 0.3},
         top=[(0, .86), (.06, 1.06), (.15, 1.30), (.3, 1.48), (.7, 1.55), (1.6, 1.56), (2.05, 1.50), (2.35, 1.30),
              (2.55, 1.08), (2.75, .98), (3.1, .90), (3.35, .80), (3.45, .66)],
         belt=[(0, .88), (.2, .95), (1.0, .95), (2.0, .92), (2.5, .88), (2.9, .83), (3.25, .74), (3.45, .62)],
         markers=dict(deck=0.10, roof_rear=0.32, ws_top=2.08, cowl=2.55, side_rear=0.42, side_front=2.42),
         pillars=[(1.30, 1.37)], taper=(0.12, 0.16), roof_inset=0.17, flare=0.01,
         look=dict(hl=("round", .40, .84, .78, .36, 0), grille=("slot", .26, .52, .62, 1.0), lower=(.45, .08, .3),
                   plate_f=None, tl=("vertical", .80, .97, 1.05, .55, 0), plate_r=.45, trunk_gap=None,
                   rear_lower=(.7, .04, .2, "TrimMatte"), handle_mat="TrimMatte"),
         seats=dict(rear=True), phys=dict(preset="city")),
    # 3) Five-door hatchback
    dict(id="rio_hatch", name="Rio", kind="car", L=4.20, axle_r=0.78, axle_f=3.40, hw=0.88, ride=0.15,
         wheel=W_(0.315, 0.216, 0.205, "split5"), paint=P_((0.10, 0.30, 0.72), 0.8, 0.32),
         top=[(0, .95), (.06, 1.10), (.15, 1.30), (.3, 1.40), (.6, 1.445), (1.6, 1.46), (2.3, 1.44), (2.55, 1.35),
              (2.8, 1.17), (3.0, 1.03), (3.4, .95), (3.9, .87), (4.08, .79), (4.2, .65)],
         belt=[(0, .92), (.3, .97), (1.2, .96), (2.2, .93), (2.8, .89), (3.3, .84), (3.9, .75), (4.2, .60)],
         markers=dict(deck=0.14, roof_rear=0.45, ws_top=2.40, cowl=3.0, side_rear=0.55, side_front=2.85),
         pillars=[(1.70, 1.78)], taper=(0.10, 0.15),
         look=dict(hl=("slim", .48, .98, .82, .16, .08), grille=("mesh", .36, .50, .70, 1.1), lower=(.56, .05, .3),
                   plate_f=.38, tl=("wedge", .55, .98, .85, .2, .06), plate_r=.42,
                   rear_lower=(.78, .04, .22, "TrimMatte"), spoiler=("roof", 0.36, 0.18, "Paint")),
         phys=dict(preset="car", mass=1250, force=7800)),
    # 4) Station wagon
    dict(id="costa_wagon", name="Costa Familia", kind="car", L=4.85, axle_r=0.98, axle_f=3.82, hw=0.915, ride=0.15,
         wheel=W_(0.335, 0.241, 0.225, "y5"), paint=P_((0.10, 0.27, 0.20), 0.9, 0.3),
         top=[(0, .98), (.06, 1.13), (.15, 1.33), (.3, 1.42), (.6, 1.45), (2.0, 1.47), (2.6, 1.45), (2.9, 1.36),
              (3.2, 1.17), (3.45, 1.05), (3.9, .98), (4.4, .90), (4.68, .80), (4.85, .66)],
         belt=[(0, .92), (.4, .97), (1.5, .955), (2.6, .93), (3.3, .89), (3.9, .85), (4.4, .77), (4.7, .66),
               (4.85, .58)],
         markers=dict(deck=0.12, roof_rear=0.42, ws_top=2.72, cowl=3.42, side_rear=0.48, side_front=3.28),
         pillars=[(1.48, 1.56), (2.52, 2.60)], taper=(0.11, 0.16),
         look=dict(hl=("swept", .46, .98, .84, .17, .05), grille=("bars", .42, .45, .76, .92), lower=(.55, .05, .28),
                   plate_f=.30, tl=("wedge", .50, .98, .9, .2, .04), plate_r=.42, rails=(0.58, 0.35, 2.55),
                   rear_lower=(.78, .04, .22, "TrimMatte"), chrome_belt=True,
                   doors=[(3.30, 2.56), (2.54, 1.52)]),
         phys=dict(preset="car", mass=1560, force=9300)),
    # 5) 2+2 fastback coupe
    dict(id="onda_coupe", name="Onda Coupé", kind="sport", L=4.55, axle_r=0.92, axle_f=3.55, hw=0.915, ride=0.13,
         wheel=W_(0.335, 0.241, 0.245, "mesh10", wr=0.265), paint=P_((0.95, 0.40, 0.06), 0.3, 0.3),
         caliper_color=(0.08, 0.08, 0.09), flare=0.04,
         top=[(0, .86), (.07, .95), (.3, .98), (.55, 1.0), (.8, 1.06), (1.2, 1.17), (1.6, 1.27), (1.95, 1.32),
              (2.25, 1.325), (2.5, 1.30), (2.75, 1.17), (3.0, .98), (3.15, .91), (3.6, .85), (4.1, .77), (4.4, .67),
              (4.55, .55)],
         belt=[(0, .86), (.3, .92), (1.0, .90), (1.8, .86), (2.6, .84), (3.2, .82), (3.6, .79), (4.1, .71),
               (4.4, .62), (4.55, .52)],
         markers=dict(deck=0.80, roof_rear=1.85, ws_top=2.50, cowl=3.08, side_rear=1.45, side_front=2.95),
         taper=(0.16, 0.22), roof_inset=0.26, c_pillar="Paint",
         look=dict(hl=("slim", .42, .96, .95, .17, .12), lower=(.48, .05, .45), grille=None,
                   corner=(.60, .86, .08, .42), splitter=0.0, plate_f=None,
                   tl=("wedge", .30, .97, .70, .16, .06), tl_bar=True, plate_r=.40, n_doors=2,
                   rear_lower=(.70, .02, .24, "diffuser"), exhaust=[(.42, .17, .04, 1.0), (-.42, .17, .04, 1.0)],
                   spoiler=("lip", 0.12, "Carbon")),
         seats=dict(sport=True, rear=False), phys=dict(preset="sport")),
    # 6) Muscle car
    dict(id="furia_muscle", name="Furia", kind="sport", L=4.80, axle_r=0.98, axle_f=3.75, hw=0.95, ride=0.14,
         wheel=W_(0.345, 0.254, 0.26, "split5", wr=0.29), paint=P_((0.05, 0.08, 0.22), 0.6, 0.3),
         paint2=P_((0.92, 0.92, 0.9), 0.0, 0.3), caliper_color=(0.85, 0.1, 0.05), flare=0.045,
         top=[(0, .86), (.07, .97), (.35, 1.0), (.8, 1.01), (1.05, 1.04), (1.4, 1.18), (1.75, 1.30), (2.05, 1.335),
              (2.35, 1.33), (2.6, 1.27), (2.85, 1.10), (3.0, .99), (3.4, .97), (3.9, .95), (4.4, .90), (4.65, .82),
              (4.8, .68)],
         belt=[(0, .90), (.3, .95), (1.2, .94), (2.0, .90), (2.8, .88), (3.4, .88), (4.0, .87), (4.5, .82),
               (4.8, .66)],
         hood_dome=[(3.02, 0), (3.2, .022), (4.3, .022), (4.55, 0)],
         markers=dict(deck=1.02, roof_rear=1.90, ws_top=2.58, cowl=2.97, side_rear=1.65, side_front=2.85),
         taper=(0.08, 0.12), roof_inset=0.27, c_pillar="Paint",
         look=dict(hl=("rect", .52, .95, .72, .26, 0), grille=("mesh", .92, .52, .92, 1.0), grille_rim="Chrome",
                   lower=(.6, .08, .3), plate_f=None, tl=("round", .74, .95, .68, .3, 0), tl_twin=True, plate_r=.35,
                   exhaust=[(.58, .1, .045, 1.0), (-.58, .1, .045, 1.0)], stripes=(0.13, 0.13), n_doors=2,
                   spoiler=("lip", 0.18, "Paint"), rear_lower=(.8, .02, .16, "TrimMatte"),
                   extras=[muscle_bits]),
         seats=dict(sport=True, rear=True), phys=dict(preset="sport", mass=1620, force=13500)),
    # 7) Soft-top roadster
    dict(id="brezza_spider", name="Brezza Spider", kind="sport", L=4.0, axle_r=0.85, axle_f=3.20, hw=0.87,
         ride=0.13, wheel=W_(0.315, 0.229, 0.215, "y5", wr=0.225), paint=P_((0.42, 0.64, 0.86), 0.6, 0.3),
         rim={"color": (0.82, 0.83, 0.85), "accent": (0.9, 0.9, 0.92), "roughness": 0.25}, flare=0.035,
         top=[(0, .82), (.07, .90), (.3, .93), (.65, .95), (.95, .97), (1.2, 1.12), (1.45, 1.22), (1.75, 1.245),
              (2.0, 1.23), (2.15, 1.12), (2.4, .92), (2.55, .86), (3.0, .81), (3.55, .75), (3.85, .67), (4.0, .55)],
         belt=[(0, .84), (.3, .89), (1.0, .87), (1.8, .83), (2.4, .80), (2.9, .79), (3.4, .74), (3.8, .64),
               (4.0, .52)],
         markers=dict(deck=0.95, roof_rear=1.45, ws_top=2.05, cowl=2.52, side_rear=1.40, side_front=2.40),
         taper=(0.14, 0.2), roof_inset=0.25, roof_mat="TrimMatte", rail_mat="TrimMatte", c_pillar="TrimMatte",
         look=dict(hl=("drop", .46, .92, .92, .30, 0), grille=("mesh", .36, .30, .62, 1.0), grille_rim="Chrome",
                   plate_f=None, tl=("drop", .55, .96, .78, .3, 0), plate_r=.38, n_doors=2,
                   rear_lower=(.65, .02, .2, "TrimMatte"), exhaust=[(.35, .14, .035, 1.0), (-.35, .14, .035, 1.0)]),
         seats=dict(sport=True, rear=False), phys=dict(preset="sport", mass=1180, force=9800, vmax=230)),
    # 8) Hypercar
    dict(id="saetta_hyper", name="Saetta", kind="hyper", L=4.65, axle_r=0.95, axle_f=3.65, hw=0.99, ride=0.10,
         wheel=W_(0.35, 0.267, 0.27, "turbine", wr=0.33), paint=P_((0.30, 0.10, 0.55), 1.0, 0.3),
         caliper_color=(0.95, 0.75, 0.1), flare=0.06, lift=(0.08, 0.05),
         top=[(0, .86), (.1, .92), (.4, .95), (.7, .98), (1.0, 1.03), (1.4, 1.09), (1.8, 1.12), (2.15, 1.115),
              (2.4, 1.07), (2.75, .88), (3.05, .74), (3.3, .70), (3.8, .64), (4.3, .52), (4.65, .40)],
         belt=[(0, .84), (.5, .90), (1.0, .88), (1.6, .80), (2.2, .74), (2.8, .71), (3.3, .70), (3.65, .68),
               (4.1, .58), (4.4, .48), (4.65, .37)],
         markers=dict(deck=0.80, roof_rear=1.65, ws_top=2.30, cowl=3.08, side_rear=1.75, side_front=2.92),
         taper=(0.12, 0.30), roof_inset=0.33, roof_mat="Carbon", c_pillar="Paint",
         look=dict(hl=("slim", .40, .90, 1.25, .14, .20), lower=(.42, .05, .55), grille=None,
                   corner=(.52, .86, .05, .6), splitter=0.0, plate_f=None, tl=("wedge", .25, .97, .95, .1, .1),
                   tl_bar=True, plate_r=.55, rear_lower=(.85, .0, .38, "diffuser"), exhaust=[(0.0, .5, .055, 1.3)],
                   spoiler=("wing", 0.25, 1.15, 1.6, 0.28), n_doors=2, fuel=False, hood_gap=False,
                   hood_vent=(3.75, 4.05, 0.42)),
         seats=dict(sport=True, rear=False, z_floor=0.16), phys=dict(preset="hyper")),
    # 9) Hot hatch (3-door)
    dict(id="tormenta_rs", name="Tormenta RS", kind="sport", L=4.05, axle_r=0.80, axle_f=3.30, hw=0.92, ride=0.13,
         wheel=W_(0.32, 0.229, 0.235, "split5"), paint=P_((0.93, 0.93, 0.92), 0.0, 0.28),
         paint2=P_((0.05, 0.25, 0.75), 0.3, 0.3), caliper_color=(0.9, 0.1, 0.05), flare=0.05, roof_mat="Paint2",
         rail_mat="Paint2",
         top=[(0, .96), (.06, 1.12), (.15, 1.30), (.3, 1.385), (.6, 1.415), (1.6, 1.42), (2.2, 1.40), (2.45, 1.30),
              (2.7, 1.12), (2.92, .99), (3.3, .92), (3.8, .82), (3.95, .74), (4.05, .60)],
         belt=[(0, .92), (.3, .96), (1.2, .94), (2.0, .91), (2.7, .86), (3.2, .81), (3.8, .72), (4.05, .58)],
         markers=dict(deck=0.14, roof_rear=0.40, ws_top=2.30, cowl=2.90, side_rear=0.75, side_front=2.78),
         taper=(0.1, 0.15), c_pillar="Paint",
         look=dict(hl=("swept", .50, .98, .85, .18, .08), grille=("mesh", .40, .50, .72, 1.08), lower=(.62, .04, .34),
                   corner=(.70, .92, .04, .3), splitter=0.0, plate_f=None, tl=("wedge", .58, .98, .9, .2, .05),
                   plate_r=.45, rear_lower=(.7, .02, .22, "diffuser"), exhaust=[(.0, .14, .05, 1.0)], n_doors=2,
                   spoiler=("roof", 0.33, 0.26, "Paint2"), hood_vent=(3.35, 3.6, 0.4),
                   side_stripe=(0.36, 0.05, "Paint2")),
         seats=dict(sport=True, rear=True), phys=dict(preset="sport", mass=1290, force=10500, vmax=235, rwd=False,
                                                      fwd=True)),
    # 10) Compact crossover
    dict(id="nube_cross", name="Nube", kind="suv", L=4.40, axle_r=0.88, axle_f=3.50, hw=0.91, ride=0.20,
         wheel=W_(0.35, 0.229, 0.225, "y5"), paint=P_((0.78, 0.70, 0.55), 0.6, 0.32), roof_mat="Trim",
         rail_mat="Trim", c_pillar="Trim", pillar_mat="Trim", lift=(0.14, 0.12), gt_drop=0.1, rail_drop=0.04,
         top=[(0, 1.05), (.06, 1.22), (.18, 1.45), (.35, 1.55), (.7, 1.585), (1.8, 1.60), (2.4, 1.575), (2.7, 1.45),
              (2.95, 1.26), (3.15, 1.13), (3.6, 1.06), (4.1, .99), (4.3, .92), (4.4, .80)],
         belt=[(0, 1.00), (.35, 1.06), (1.2, 1.05), (2.3, 1.02), (3.0, .99), (3.5, .96), (4.05, .88), (4.4, .74)],
         markers=dict(deck=0.10, roof_rear=0.40, ws_top=2.62, cowl=3.13, side_rear=0.52, side_front=2.98),
         pillars=[(0.95, 1.05), (1.86, 1.94)], taper=(0.1, 0.14), roof_inset=0.18,
         look=dict(hl=("slim", .50, .98, .88, .12, .05), grille=("mesh", .44, .42, .72, 1.12), lower=(.5, .06, .3),
                   fog=(.80, .25, .035), plate_f=.34, tl=("wedge", .48, .98, .92, .18, .04), tl_bar=True, plate_r=.42,
                   rear_lower=(.8, .02, .26, "TrimMatte"), cladding=0.065, sill_w=0.12,
                   rails=(0.56, 0.5, 2.4), doors=[(2.99, 1.90), (1.88, 1.0)]),
         seats=dict(rear=True), phys=dict(preset="suv", mass=1650, force=10500, vmax=190)),
    # 11) Large SUV (rounded front, upright grille)
    dict(id="atlas_suv", name="Atlas", kind="suv", L=5.00, axle_r=1.0, axle_f=3.98, hw=0.97, ride=0.22,
         wheel=W_(0.385, 0.267, 0.265, "mesh10"), paint=P_((0.20, 0.21, 0.23), 1.0, 0.34), lift=(0.15, 0.13),
         glass_tint=(0.45, 0.5, 0.52), gt_drop=0.12, rail_drop=0.05, c_pillar="Trim", frame_trim="Chrome",
         belt_trim="Chrome",
         top=[(0, 1.10), (.06, 1.28), (.15, 1.55), (.3, 1.70), (.6, 1.76), (2.0, 1.78), (2.9, 1.76), (3.2, 1.62),
              (3.5, 1.40), (3.75, 1.23), (4.2, 1.17), (4.65, 1.11), (4.88, 1.03), (5.0, .92)],
         belt=[(0, 1.08), (.35, 1.13), (1.5, 1.12), (2.6, 1.10), (3.4, 1.08), (3.95, 1.05), (4.6, .99), (5.0, .86)],
         hood_dome=[(3.8, 0), (3.95, .012), (4.7, .012), (4.9, 0)],
         markers=dict(deck=0.09, roof_rear=0.36, ws_top=3.12, cowl=3.72, side_rear=0.50, side_front=3.58),
         pillars=[(1.15, 1.24), (2.38, 2.47)], taper=(0.12, 0.16), roof_inset=0.17,
         look=dict(hl=("slim", .50, .98, .90, .13, .03), grille=("3d", .40, .45, .90, 1.0), lower=(.58, .05, .3),
                   plate_f=.34, corner=(.70, .90, .1, .32), tl=("vertical", .80, .99, 1.15, .62, 0), plate_r=.55,
                   rear_lower=(.8, .02, .22, "TrimMatte"), cladding=0.05, rails=(0.62, 0.45, 2.95),
                   sunroof=(1.5, 2.8, 0.45), doors=[(3.59, 2.43), (2.41, 1.2)],
                   mirror=(3.55, None, (0.24, 0.10, 0.13)), chrome_belt=True),
         seats=dict(rear=True), phys=dict(preset="suv")),
    # 12) Rounded off-roader
    dict(id="duna_4x4", name="Duna 4x4", kind="offroad", L=4.20, axle_r=0.72, axle_f=3.30, hw=0.95, ride=0.28,
         wheel=W_(0.40, 0.229, 0.27, "steel", holes=6), paint=P_((0.38, 0.42, 0.26), 0.0, 0.5),
         paint2=P_((0.92, 0.91, 0.86), 0.0, 0.4), rim={"color": (0.08, 0.08, 0.09), "accent": (0.3, 0.3, 0.3),
                                                       "roughness": 0.5, "metallic": 0.2},
         roof_mat="Paint2", rail_mat="Paint2", c_pillar="Paint", lift=(0.1, 0.1), gt_drop=0.1, rail_drop=0.05,
         top=[(0, 1.25), (.05, 1.45), (.12, 1.72), (.3, 1.84), (.7, 1.88), (2.1, 1.89), (2.5, 1.86), (2.7, 1.72),
              (2.88, 1.50), (3.05, 1.38), (3.6, 1.33), (4.05, 1.27), (4.2, 1.12)],
         belt=[(0, 1.22), (.3, 1.28), (1.5, 1.28), (2.6, 1.27), (3.1, 1.26), (3.6, 1.23), (4.0, 1.16), (4.2, 1.02)],
         markers=dict(deck=0.10, roof_rear=0.30, ws_top=2.55, cowl=2.95, side_rear=0.45, side_front=2.80),
         pillars=[(1.55, 1.65)], taper=(0.08, 0.12), roof_inset=0.14, arch_gap=0.07,
         look=dict(hl=("round", .54, .86, .76, .42, 0), grille=("bars", .40, .40, .86, 1.0), grille_rim="TrimMatte",
                   bar_mat="TrimMatte", plate_f=.22, tl=("vertical", .82, .98, .95, .55, 0), plate_r=.25,
                   bumper_f=(.10, "TrimMatte"), bumper_r=(.1, "TrimMatte"), cladding=0.09, sill_w=0.1,
                   rails=(0.66, 0.35, 2.4), handle_mat="TrimMatte", doors=[(2.81, 1.60), (1.58, 0.72)],
                   mirror=(2.76, None, (0.2, 0.09, 0.13)), extras=[spare_wheel]),
         seats=dict(rear=True), phys=dict(preset="offroad")),
    # 13) Double-cab pickup with covered bed
    dict(id="carga_pickup", name="Carga", kind="pickup", L=5.50, axle_r=1.05, axle_f=4.40, hw=1.0, ride=0.26,
         wheel=W_(0.41, 0.254, 0.28, "y5"), paint=P_((0.62, 0.06, 0.05), 0.6, 0.32), lift=(0.12, 0.14),
         cab_ramp=0.04, gt_drop=0.1, rail_drop=0.05, arch_gap=0.07, stations=64,
         extra_stations=[1.93, 1.97, 2.01, 2.05, 2.09],
         top=[(0, 1.08), (.05, 1.15), (.2, 1.18), (1.8, 1.19), (1.95, 1.20), (2.05, 1.85), (2.2, 1.92), (3.1, 1.92),
              (3.4, 1.78), (3.72, 1.38), (3.95, 1.32), (4.6, 1.27), (5.25, 1.20), (5.5, 1.05)],
         belt=[(0, 1.13), (.3, 1.16), (1.9, 1.16), (2.0, 1.16), (3.0, 1.14), (3.7, 1.12), (4.4, 1.10), (5.2, 1.02),
               (5.5, .92)],
         markers=dict(deck=2.05, roof_rear=2.18, ws_top=3.30, cowl=3.72, side_rear=2.20, side_front=3.60),
         pillars=[(2.88, 2.97)], taper=(0.06, 0.14), roof_inset=0.16, c_pillar="Paint",
         look=dict(hl=("rect", .56, .98, .82, .2, 0), grille=("bars", .50, .40, .86, 1.0), grille_rim="Chrome",
                   lower=(.45, .06, .26), plate_f=.3, fog=(.80, .2, .04), tl=("vertical", .86, .99, .65, .55, 0),
                   plate_r=.25, bumper_r=(.12, "Chrome"), cladding=0.08, doors=[(3.61, 2.93), (2.91, 2.12)],
                   mirror=(3.57, None, (0.24, 0.1, 0.15)), fuel=False, extras=[bed_parts]),
         seats=dict(rear=True), phys=dict(preset="pickup")),
    # 14) MPV / minivan
    dict(id="viaggio_mpv", name="Viaggio", kind="van", L=4.90, axle_r=1.0, axle_f=3.95, hw=0.95, ride=0.17,
         wheel=W_(0.34, 0.241, 0.225, "turbine"), paint=P_((0.70, 0.72, 0.74), 1.0, 0.3), lift=(0.12, 0.10),
         gt_drop=0.1, rail_drop=0.04,
         top=[(0, 1.10), (.06, 1.30), (.15, 1.58), (.3, 1.72), (.7, 1.78), (2.2, 1.79), (2.8, 1.75), (3.2, 1.55),
              (3.6, 1.26), (3.95, 1.10), (4.4, 1.02), (4.75, .92), (4.9, .78)],
         belt=[(0, 1.02), (.35, 1.07), (1.5, 1.05), (2.6, 1.01), (3.3, .97), (3.9, .92), (4.4, .86), (4.9, .70)],
         markers=dict(deck=0.10, roof_rear=0.38, ws_top=2.70, cowl=3.62, side_rear=0.45, side_front=3.45),
         pillars=[(1.30, 1.38), (2.55, 2.63)], taper=(0.1, 0.16), roof_inset=0.16,
         look=dict(hl=("swept", .45, .98, .82, .2, .1), grille=("mesh", .38, .44, .68, 1.2), lower=(.55, .06, .32),
                   plate_f=.34, tl=("vertical", .80, .99, 1.05, .7, 0), plate_r=.42,
                   rear_lower=(.8, .02, .24, "TrimMatte"), doors=[(3.46, 2.59), (2.57, 1.36)],
                   rails=(0.6, 0.5, 2.6), side_stripe=None),
         seats=dict(rear=True), phys=dict(preset="van", mass=1950, force=10500, vmax=185)),
    # 15) High-roof panel van
    dict(id="posta_van", name="Posta Cargo", kind="van", L=5.40, axle_r=1.0, axle_f=4.30, hw=1.0, ride=0.20,
         wheel=W_(0.36, 0.216, 0.215, "steel", hubcap=0.2), paint=P_((0.93, 0.93, 0.91), 0.0, 0.3),
         paint2=P_((0.95, 0.45, 0.05), 0.0, 0.3), lift=(0.12, 0.12), cab_ramp=0.08, tumble=0.03, gt_drop=0.08,
         rail_drop=0.04, stations=60, extra_stations=[3.30, 3.36, 3.42],
         top=[(0, 1.85), (.05, 2.20), (.12, 2.38), (.4, 2.45), (3.4, 2.47), (3.7, 2.40), (3.95, 2.12), (4.3, 1.52),
              (4.55, 1.30), (4.95, 1.18), (5.25, 1.08), (5.4, .92)],
         belt=[(0, 2.0), (.3, 2.05), (3.25, 2.05), (3.40, 1.20), (4.2, 1.17), (4.6, 1.12), (5.0, 1.05), (5.4, .86)],
         markers=dict(deck=3.40, roof_rear=3.46, ws_top=3.98, cowl=4.38, side_rear=3.46, side_front=4.25),
         taper=(0.06, 0.15), roof_inset=0.12, c_pillar="Paint",
         look=dict(hl=("swept", .50, .98, .80, .22, .06), grille=("mesh", .45, .45, .70, 1.0), lower=(.6, .06, .30),
                   plate_f=.34, tl=("vertical", .86, .99, .55, .55, 0), plate_r=.18,
                   rear_lower=(.86, .0, .1, "TrimMatte"), side_stripe=(1.0, 0.09, "Paint2"),
                   doors=[(4.26, 3.48)], handle_mat="TrimMatte", fuel=False,
                   mirror=(4.22, None, (0.24, 0.1, 0.2)), extras=[van_parts]),
         seats=dict(rear=False), phys=dict(preset="van")),
    # 16) Cab-over box truck
    dict(id="forte_truck", name="Forte Box", kind="truck", L=7.0, axle_r=1.6, axle_f=5.9, hw=1.15, ride=0.45,
         wheel=W_(0.48, 0.30, 0.30, "steel", holes=8, hubcap=0.16), paint=P_((0.94, 0.94, 0.93), 0.0, 0.32),
         paint2=P_((0.10, 0.32, 0.62), 0.3, 0.3), rim={"color": (0.75, 0.76, 0.78), "accent": (0.85, 0.86, 0.88),
                                                       "roughness": 0.35},
         cab_ramp=0.06, tumble=0.03, gt_drop=0.08, rail_drop=0.04, arch_gap=0.07, stations=64, taper=(0.05, 0.14),
         zbot=[(0, .62), (1.0, .60), (4.7, .60), (4.9, .52), (5.4, .50), (6.6, .52), (7.0, .56)],
         extra_stations=[4.80, 4.86, 4.92, 4.98],
         top=[(0, 2.95), (.04, 3.15), (.12, 3.22), (4.75, 3.22), (4.85, 3.10), (4.95, 2.78), (5.1, 2.80), (6.3, 2.78),
              (6.6, 2.55), (6.85, 2.0), (6.95, 1.75), (7.0, 1.45)],
         belt=[(0, 2.90), (4.75, 2.90), (4.85, 2.70), (4.95, 1.78), (5.5, 1.78), (6.5, 1.75), (6.9, 1.68),
               (7.0, 1.40)],
         markers=dict(deck=4.95, roof_rear=5.02, ws_top=6.55, cowl=6.92, side_rear=5.70, side_front=6.80),
         roof_inset=0.12, c_pillar="Paint",
         look=dict(hl=("rect", .62, .96, .30, .14, 0), grille=("bars", .45, .22, .55, 1.0), grille_rim="TrimMatte",
                   bar_mat="TrimMatte", plate_f=.10, bumper_f=(.04, "TrimMatte"), tl=("vertical", .88, .99, .12, .18, 0),
                   plate_r=.06, side_stripe=(2.2, 0.25, "Paint2"), doors=[(6.81, 5.72)], handle_mat="TrimMatte",
                   fuel=False, sill=False, hood_gap=False, mirror=(6.75, None, (0.26, 0.1, 0.32)),
                   extras=[box_parts]),
         seats=dict(rear=False), phys=dict(preset="truck")),
    # 17) City bus
    dict(id="linea_bus", name="Linea City", kind="bus", L=10.6, axle_r=2.7, axle_f=8.2, hw=1.26, ride=0.32,
         wheel=W_(0.50, 0.30, 0.30, "steel", holes=10, hubcap=0.2), paint=P_((0.10, 0.52, 0.34), 0.2, 0.3),
         paint2=P_((0.94, 0.94, 0.92), 0.0, 0.3), roof_mat="Paint2", rail_mat="Paint2", c_pillar="Paint",
         pillar_mat="Trim", tumble=0.02, gt_drop=0.10, rail_drop=0.05, arch_gap=0.07, stations=72, lift=(0.1, 0.06),
         cab_ramp=0.05, glass_bow=0.006, taper=(0.06, 0.08),
         top=[(0, 2.60), (.08, 2.90), (.25, 3.03), (.5, 3.06), (9.9, 3.06), (10.15, 3.0), (10.35, 2.85), (10.5, 2.0),
              (10.56, 1.1), (10.6, .95)],
         belt=[(0, 1.25), (10.3, 1.22), (10.5, 1.12), (10.6, 0.92)],
         markers=dict(deck=0.25, roof_rear=0.30, ws_top=10.30, cowl=10.54, side_rear=0.95, side_front=10.25),
         pillars=[(2.05, 2.15), (3.25, 3.35), (4.45, 4.55), (5.75, 5.85), (7.0, 7.1), (8.30, 8.40), (9.35, 9.45)],
         roof_inset=0.10,
         look=dict(hl=("rect", .58, .94, .16, .12, 0), grille=None, plate_f=.06, bumper_f=(.03, "TrimMatte"),
                   tl=("vertical", .88, .99, .55, .4, 0), plate_r=.08, rear_lower=(.92, .0, .12, "TrimMatte"),
                   doors=[], fuel=False, hood_gap=False, sill=False, mirror=(10.2, None, (0.22, 0.1, 0.3)),
                   extras=[bus_parts]),
         seats=dict(rear=False, extras=[bus_interior], dash_s=10.05, seat_s=9.35, z_floor=0.55),
         phys=dict(preset="bus")),
    # 18) Retro microbus (two-tone)
    dict(id="sole_micro", name="Sole Camper", kind="van", L=4.50, axle_r=0.95, axle_f=3.35, hw=0.88, ride=0.22,
         wheel=W_(0.34, 0.19, 0.19, "steel", hubcap=0.19, holes=5), paint=P_((0.15, 0.55, 0.62), 0.0, 0.3),
         paint2=P_((0.95, 0.92, 0.84), 0.0, 0.32), roof_mat="Paint2", rail_mat="Paint2", c_pillar="Paint2",
         pillar_mat="Paint2", a_pillar="Paint2", frame_trim="Paint2", belt_trim="Chrome", tumble=0.03,
         rim={"color": (0.95, 0.92, 0.84), "accent": (0.9, 0.9, 0.92), "roughness": 0.3, "metallic": 0.0},
         gt_drop=0.1, rail_drop=0.06, lift=(0.08, 0.08), glass_bow=0.008, taper=(0.12, 0.16),
         top=[(0, 1.55), (.08, 1.80), (.25, 1.92), (.6, 1.97), (3.6, 1.97), (4.0, 1.90), (4.25, 1.72), (4.4, 1.35),
              (4.5, 1.05)],
         belt=[(0, 1.20), (4.3, 1.20), (4.45, 1.10), (4.5, .95)],
         markers=dict(deck=0.15, roof_rear=0.30, ws_top=4.08, cowl=4.38, side_rear=0.45, side_front=4.20),
         pillars=[(1.25, 1.35), (2.25, 2.35), (3.30, 3.40)], roof_inset=0.12,
         look=dict(hl=("round", .52, .82, .58, .30, 0), grille=None, plate_f=.18, bumper_f=(.12, "Chrome"),
                   tl=("round", .78, .94, .55, .18, 0), plate_r=.3, bumper_r=(.1, "Chrome"), hood_gap=False,
                   doors=[(4.21, 3.36)], fuel=False, chrome_belt=False, extras=[micro_front]),
         seats=dict(rear=True, dash_s=4.10, seat_s=3.55), phys=dict(preset="van", mass=1500, force=7600, vmax=140)),
    # 19) Taxi (liftback)
    dict(id="solano_taxi", name="Solano Taxi", kind="car", L=4.60, axle_r=1.0, axle_f=3.70, hw=0.90, ride=0.15,
         wheel=W_(0.325, 0.216, 0.215, "steel", hubcap=0.2), paint=P_((0.98, 0.76, 0.08), 0.0, 0.3),
         top=[(0, .92), (.06, 1.02), (.2, 1.06), (.45, 1.10), (.9, 1.25), (1.4, 1.39), (1.9, 1.47), (2.3, 1.485),
              (2.65, 1.45), (2.95, 1.30), (3.25, 1.10), (3.45, 1.0), (3.9, .94), (4.35, .86), (4.6, .66)],
         belt=[(0, .90), (.4, .95), (1.5, .94), (2.5, .91), (3.2, .88), (3.8, .84), (4.3, .75), (4.6, .58)],
         markers=dict(deck=0.45, roof_rear=1.85, ws_top=2.72, cowl=3.30, side_rear=1.05, side_front=3.18),
         pillars=[(2.18, 2.26)], taper=(0.12, 0.16),
         look=dict(hl=("swept", .46, .97, .82, .18, .06), grille=("slot", .40, .55, .66, .95), lower=(.55, .06, .32),
                   plate_f=.38, tl=("wedge", .40, .98, .85, .2, .05), tl_bar=True, plate_r=.42,
                   rear_lower=(.75, .02, .22, "TrimMatte"), extras=[taxi_sign, checker_band]),
         seats=dict(rear=True), phys=dict(preset="car", mass=1450)),
    # 20) Luxury long-wheelbase sedan
    dict(id="lusso_limo", name="Lusso", kind="car", L=5.30, axle_r=1.10, axle_f=4.30, hw=0.96, ride=0.16,
         wheel=W_(0.36, 0.267, 0.245, "mesh10"), paint=P_((0.03, 0.03, 0.035), 0.6, 0.25), frame_trim="Chrome",
         belt_trim="Chrome", glass_tint=(0.4, 0.44, 0.46), interior_accent=(0.62, 0.45, 0.30),
         rim={"color": (0.82, 0.83, 0.85), "accent": (0.95, 0.95, 0.96), "roughness": 0.15},
         top=[(0, .88), (.08, 1.0), (.35, 1.04), (.8, 1.07), (1.15, 1.10), (1.5, 1.25), (1.9, 1.42), (2.3, 1.50),
              (3.0, 1.51), (3.35, 1.47), (3.65, 1.33), (3.92, 1.16), (4.4, 1.10), (4.95, 1.04), (5.18, .96),
              (5.30, .80)],
         belt=[(0, .92), (.4, 1.0), (1.2, 1.01), (2.5, .99), (3.5, .97), (4.3, .95), (4.9, .91), (5.2, .84),
               (5.3, .74)],
         hood_dome=[(3.95, 0), (4.1, .012), (5.0, .012), (5.2, 0)],
         markers=dict(deck=1.15, roof_rear=2.05, ws_top=3.38, cowl=3.90, side_rear=1.52, side_front=3.78),
         pillars=[(2.70, 2.79)], taper=(0.1, 0.12), roof_inset=0.22,
         look=dict(hl=("slim", .52, .98, .82, .14, .03), grille=("3d", .30, .30, .92, .96), slat_dx=0.04,
                   lower=(.55, .05, .22), plate_f=None, tl=("wedge", .45, .98, .70, .16, .03), tl_bar=True,
                   plate_r=.42, trunk_gap=.85, rear_lower=(.78, .02, .2, "TrimMatte"), chrome_belt=True,
                   exhaust=[(.55, .14, .04, 1.6), (-.55, .14, .04, 1.6)], doors=[(3.79, 2.75), (2.73, 1.56)]),
         seats=dict(rear=True), phys=dict(preset="car", mass=2100, force=13500, vmax=240, rwd=True, fwd=False,
                                          brake=64)),
]


FLEET = {p["id"]: make(p) for p in SPECS}
