#!/usr/bin/env python3
"""Pause-menu map data for the Istanbul regions.

Reads the generated region packages (data/regions/istanbul_*.json, the same
world frame the game uses: metres, X east, Z south) and the raw OSM exports
(data/osm/*_overpass.json) and writes:

  assets/textures/map/<region>.png   1 px = 1 m map image of each region
  data/istanbul/map.json             tile placement, POIs, GPS road graph

Usage:  python3 tools/map/build_map.py
"""
import json
import math
import os
import sys

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "tools", "osm"))
from osm_to_region import Proj, bridge_axis  # noqa: E402

SS = 2  # supersampling for anti-aliased edges
ORIGIN = (41.0295, 28.979)

COL = {
    "sea": (22, 48, 63), "land": (40, 44, 49), "park": (44, 70, 52), "pavement": (55, 59, 65),
    "pedestrian": (66, 66, 70), "asphalt": (86, 91, 99), "building": (70, 74, 82),
    "building_edge": (95, 100, 109), "quay": (120, 124, 130), "major": (196, 160, 92),
    "motorway": (226, 150, 70), "bridge": (215, 220, 228),
}
MAJOR = {"primary", "primary_link", "secondary", "secondary_link", "trunk", "trunk_link"}
MOTOR = {"motorway", "motorway_link"}
CAR = {"motorway", "motorway_link", "trunk", "trunk_link", "primary", "primary_link", "secondary",
       "secondary_link", "tertiary", "tertiary_link", "unclassified", "residential", "living_street",
       "service", "road"}


def pairs(p):
    """[[x, z], ...] or flat [x, z, x, z, ...] -> [(x, z), ...]."""
    if p and isinstance(p[0], (list, tuple)):
        return [(q[0], q[1]) for q in p]
    return [(p[k], p[k + 1]) for k in range(0, len(p) - 1, 2)]


def load(p):
    return json.load(open(os.path.join(ROOT, p), encoding="utf-8"))


BRIDGE = None


def render_region(reg, out_png):
    (x0, z0), (x1, z1) = reg["bounds"]["min"], reg["bounds"]["max"]
    w, h = int(math.ceil(x1 - x0)), int(math.ceil(z1 - z0))
    d = load(reg["data"].replace("res://", ""))
    img = Image.new("RGB", (w * SS, h * SS), COL["land"])
    dr = ImageDraw.Draw(img)

    def P(x, z):
        return ((x - x0) * SS, (z - z0) * SS)

    def tris(mesh, col):
        v, ii = mesh["v"], mesh["i"]
        for k in range(0, len(ii), 3):
            pts = [P(v[2 * ii[k + m]], v[2 * ii[k + m] + 1]) for m in range(3)]
            dr.polygon(pts, fill=col)

    tris(d["sea"], COL["sea"])
    g = d["ground"]
    # Lane paint is cut out of the asphalt mesh, so it is filled as road here.
    for layer in ("park", "pavement", "pedestrian", "asphalt", "marking"):
        if layer in g:
            tris(g[layer], COL["asphalt" if layer == "marking" else layer])
    for q in d.get("quay", []):
        pts = [P(q[k], q[k + 1]) for k in range(0, len(q) - 1, 2)]
        if len(pts) > 1:
            dr.line(pts, fill=COL["quay"], width=2 * SS)
    for r in d["roads"]:
        col = COL["motorway"] if r["k"] in MOTOR else COL["major"] if r["k"] in MAJOR else None
        if col:
            pts = [P(*q) for q in pairs(r["p"])]
            dr.line(pts, fill=col, width=max(2, int(min(r.get("w", 8.0), 14.0) * 0.45 * SS)), joint="curve")
    for b in d["buildings"]:
        p = b["p"]
        pts = [P(p[k], p[k + 1]) for k in range(0, len(p) - 1, 2)]
        if len(pts) >= 3:
            dr.polygon(pts, fill=COL["building"], outline=COL["building_edge"])
    for br in d.get("bridges", []):
        pts = [P(*q) for q in pairs(br.get("p", []))]
        if len(pts) > 1:
            dr.line(pts, fill=COL["bridge"], width=max(2, int(br.get("w", 8.0) * 0.6)) * SS)
    if BRIDGE:
        (ax, az), (bx, bz) = BRIDGE
        dr.line([P(ax, az), P(bx, bz)], fill=COL["bridge"], width=int(31 * SS))
        dr.line([P(ax, az), P(bx, bz)], fill=COL["asphalt"], width=int(22 * SS))
    img = img.resize((w, h), Image.LANCZOS)
    img.save(out_png, optimize=True)
    return {"id": reg["id"], "name": reg["name"], "x0": x0, "z0": z0, "w": w, "h": h,
            "texture": "res://" + os.path.relpath(out_png, ROOT).replace(os.sep, "/")}


# --- POIs -------------------------------------------------------------------------

def poi_category(t):
    a = t.get("amenity", "")
    if a == "police":
        return "police"
    if a in ("hospital",) or t.get("healthcare") == "hospital":
        return "hospital"
    if a == "fuel":
        return "fuel"
    if a == "parking" and t.get("parking") in ("multi-storey", "underground"):
        return "garage"
    if t.get("shop") in ("supermarket", "mall", "department_store") or a == "marketplace":
        return "shop"
    if a == "ferry_terminal":
        return "ferry"
    if t.get("name") and (t.get("tourism") in ("attraction", "museum")
                          or t.get("historic") in ("castle", "palace", "monument", "tower", "fort")):
        return "landmark"
    return None


def collect_pois(proj, bounds):
    seen, out = [], []
    for fn in sorted(os.listdir(os.path.join(ROOT, "data", "osm"))):
        if not fn.endswith("_overpass.json"):
            continue
        els = load("data/osm/" + fn)["elements"]
        nodes = {e["id"]: (e["lat"], e["lon"]) for e in els if e["type"] == "node"}
        for e in els:
            t = e.get("tags") or {}
            cat = poi_category(t)
            if not cat:
                continue
            if e["type"] == "node":
                lat, lon = e["lat"], e["lon"]
            elif e["type"] == "way":
                pts = [nodes[i] for i in e.get("nodes", []) if i in nodes]
                if not pts:
                    continue
                lat, lon = sum(p[0] for p in pts) / len(pts), sum(p[1] for p in pts) / len(pts)
            else:
                continue
            x, y = proj(lat, lon)
            z = -y
            if not any(b[0][0] <= x <= b[1][0] and b[0][1] <= z <= b[1][1] for b in bounds):
                continue
            if any(c == cat and math.hypot(x - sx, z - sz) < 40.0 for c, sx, sz in seen):
                continue
            seen.append((cat, x, z))
            out.append({"c": cat, "x": round(x, 1), "z": round(z, 1), "n": t.get("name:tr") or t.get("name", "")})
    return out


# --- GPS road graph ---------------------------------------------------------------

def build_graph(regions, bridge):
    key = lambda x, z: (round(x * 2) / 2, round(z * 2) / 2)  # 0.5 m merge grid
    idx, pos, adj = {}, [], {}

    def node(x, z):
        k = key(x, z)
        if k not in idx:
            idx[k] = len(pos)
            pos.append(k)
            adj[idx[k]] = {}
        return idx[k]

    def link(a, b, cost):
        if a != b and (b not in adj[a] or adj[a][b] > cost):
            adj[a][b] = cost
            adj[b][a] = cost

    lines = []
    for reg in regions:
        d = load(reg["data"].replace("res://", ""))
        for r in d["roads"]:
            if r["k"] in CAR:
                lines.append([tuple(q) for q in pairs(r["p"])])
    # T-junctions: a road ending on the side of another shares no OSM vertex
    # after conversion; split the other road there (ends within SNAP m).
    from shapely.geometry import LineString, Point
    from shapely.strtree import STRtree
    SNAP = 2.5
    geoms = [LineString(l) for l in lines]
    tree = STRtree(geoms)
    cuts = {i: [] for i in range(len(lines))}
    for i, l in enumerate(lines):
        for e in (l[0], l[-1]):
            pt = Point(e)
            for j in tree.query(pt.buffer(SNAP)):
                j = int(j)
                if j == i:
                    continue
                g = geoms[j]
                dd = g.distance(pt)
                if dd <= SNAP:
                    t = g.project(pt)
                    if 0.5 < t < g.length - 0.5:
                        cuts[j].append((t, e))
    for i, l in enumerate(lines):
        if cuts[i]:
            g = geoms[i]
            pts = [(g.project(Point(q)), q) for q in l] + sorted(cuts[i])
            pts.sort(key=lambda a: a[0])
            lines[i] = [q for _, q in pts]
    for l in lines:
        ids = [node(*q) for q in l]
        for a, b in zip(ids, ids[1:]):
            pa, pb = pos[a], pos[b]
            link(a, b, math.hypot(pa[0] - pb[0], pa[1] - pb[1]))
    def components():
        comp, size = {}, []
        for s0 in adj:
            if s0 in comp:
                continue
            st, n = [s0], 0
            comp[s0] = len(size)
            while st:
                u = st.pop()
                n += 1
                for v in adj[u]:
                    if v not in comp:
                        comp[v] = comp[s0]
                        st.append(v)
            size.append(n)
        return comp, size

    # Small gaps between a dead end and another network (OSM / clipping).
    comp, size = components()
    by_cell = {}
    for i, (x, z) in enumerate(pos):
        by_cell.setdefault((int(x // 10), int(z // 10)), []).append(i)
    for i in list(adj):
        if len(adj[i]) != 1:
            continue
        x, z = pos[i]
        best, bd = None, 6.0
        for cx in (int(x // 10) - 1, int(x // 10), int(x // 10) + 1):
            for cz in (int(z // 10) - 1, int(z // 10), int(z // 10) + 1):
                for j in by_cell.get((cx, cz), []):
                    if comp[j] != comp[i]:
                        dd = math.hypot(pos[j][0] - x, pos[j][1] - z)
                        if dd < bd:
                            best, bd = j, dd
        if best is not None:
            link(i, best, bd)
    if bridge:
        # Each deck end joins the nearest junction of a large network on its
        # side (the motorway stubs right at the deck ends are isolated pieces).
        comp, size = components()
        (ax, az), (bx, bz) = bridge
        a, b = node(ax, az), node(bx, bz)
        link(a, b, math.hypot(bx - ax, bz - az))
        for e, (ex, ez) in ((a, (ax, az)), (b, (bx, bz))):
            cand = [i for i in range(len(pos)) if i not in (a, b) and size[comp.get(i, 0)] >= 100
                    and (pos[i][0] - ex) ** 2 + (pos[i][1] - ez) ** 2 < 400.0 ** 2]
            if cand:
                n = min(cand, key=lambda i: (pos[i][0] - ex) ** 2 + (pos[i][1] - ez) ** 2)
                link(e, n, math.hypot(pos[n][0] - ex, pos[n][1] - ez))
    # Contract degree-2 chains into edges with polyline geometry.
    keep = {i for i in adj if len(adj[i]) != 2}
    new_id = {}
    nodes_out, edges_out = [], []
    for i in sorted(keep):
        new_id[i] = len(nodes_out)
        nodes_out.append([round(pos[i][0], 1), round(pos[i][1], 1)])
    done = set()
    for s in sorted(keep):
        for nb in adj[s]:
            if (s, nb) in done:
                continue
            chain, cost, prev, cur = [s], adj[s][nb], s, nb
            while cur not in keep:
                chain.append(cur)
                nxt = [n for n in adj[cur] if n != prev][0]
                cost += adj[cur][nxt]
                prev, cur = cur, nxt
            chain.append(cur)
            done.add((s, chain[1]))
            done.add((cur, chain[-2]))
            geom = [c for p in chain[1:-1] for c in (round(pos[p][0], 1), round(pos[p][1], 1))]
            edges_out.append([new_id[s], new_id[cur], round(cost, 1), geom])
    return nodes_out, edges_out


def main():
    world = load("data/regions/world.json")
    regions = [r for r in world["regions"] if r["id"].startswith("istanbul_") and r.get("enabled")]
    out_dir = os.path.join(ROOT, "assets", "textures", "map")
    os.makedirs(out_dir, exist_ok=True)
    global BRIDGE
    proj = Proj(*ORIGIN)
    BRIDGE = bridge_axis(os.path.join(ROOT, "data", "osm", "bosphorus_bridge.json"), proj)
    tiles = []
    for reg in regions:
        tiles.append(render_region(reg, os.path.join(out_dir, reg["id"] + ".png")))
        print("tile", reg["id"], tiles[-1]["w"], "x", tiles[-1]["h"])
    bridge = BRIDGE
    bounds = [(r["bounds"]["min"], r["bounds"]["max"]) for r in regions]
    pois = collect_pois(proj, bounds)
    nodes, edges = build_graph(regions, bridge)
    xs = [b[0][0] for b in bounds] + [b[1][0] for b in bounds]
    zs = [b[0][1] for b in bounds] + [b[1][1] for b in bounds]
    out = {
        "_comment": "Generated by tools/map/build_map.py from data/regions + data/osm (© OpenStreetMap contributors, ODbL).",
        "bounds": [min(xs), min(zs), max(xs), max(zs)],
        "sea_color": "#%02x%02x%02x" % COL["sea"],
        "tiles": tiles,
        "bridge": [list(bridge[0]), list(bridge[1])] if bridge else [],
        "pois": pois,
        "graph": {"nodes": nodes, "edges": edges},
    }
    with open(os.path.join(ROOT, "data", "istanbul", "map.json"), "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, separators=(",", ":"))
    cats = {}
    for p in pois:
        cats[p["c"]] = cats.get(p["c"], 0) + 1
    print("pois", cats, "graph nodes", len(nodes), "edges", len(edges))


if __name__ == "__main__":
    main()
