"""OpenStreetMap -> Port Solano region package (real city districts).

Reads an Overpass JSON export (ways + multipolygon relations with their nodes)
and writes a compact JSON the Godot `OsmRegion` builder turns into meshes:

  ground layers   land (pavement), asphalt (car roads, cut out of the land,
                  so there is a real kerb), pedestrian streets / steps, parks
                  -> pre-triangulated (earcut) in local metres
  curbs           asphalt boundary rings (kerb faces)
  quay            land/sea boundary (sea wall + invisible barrier)
  buildings       footprint + height + kind (mosque, church, tower, ...)
  roads           centre lines with class / width / name (spawns, lamps, AI)

Coordinates: local metres around `origin`, X = east, Z = south (Godot -Z is
north), y = 0 is street level. Data (c) OpenStreetMap contributors, ODbL.

Usage:
  python3 tools/osm/osm_to_region.py overpass.json data/regions/istanbul_beyoglu.json \
      --bbox 41.0205 28.968 41.0385 28.990 --id istanbul_beyoglu --name "Beyoğlu"
"""
import argparse
import hashlib
import json
import math

import mapbox_earcut as earcut
import numpy as np
import shapely
from shapely.geometry import LineString, MultiPolygon, Point, Polygon, box
from shapely.ops import linemerge, polygonize, unary_union
from shapely.strtree import STRtree

# Drivable city: every car road is at least two comfortable lanes wide and
# the buildings are cut back from it (carriageway + SIDEWALK each side), so
# the real street network can be driven. Per highway class:
#   (min width two-way, lanes two-way, min width one-way, lanes one-way, lane width)
CAR = {"motorway": (15.5, 4, 15.5, 4, 3.6), "motorway_link": (7.6, 2, 7.6, 2, 3.5), "trunk": (15.0, 4, 11.4, 3, 3.6),
       "trunk_link": (7.6, 2, 7.6, 2, 3.5), "primary": (14.6, 4, 11.1, 3, 3.5),
       "primary_link": (7.4, 2, 7.4, 2, 3.4), "secondary": (9.0, 2, 7.4, 2, 3.4), "secondary_link": (7.4, 2, 7.4, 2, 3.4),
       "tertiary": (8.0, 2, 7.4, 2, 3.4), "tertiary_link": (7.0, 2, 7.0, 2, 3.2), "residential": (7.0, 2, 7.0, 2, 3.2),
       "unclassified": (7.0, 2, 7.0, 2, 3.2), "living_street": (6.5, 2, 6.5, 2, 3.0), "service": (6.0, 1, 6.0, 1, 3.0)}
SIDEWALK = 2.2          # pavement kept clear between the carriageway and the buildings
EDGE_LINED = ("motorway", "motorway_link", "trunk", "trunk_link", "primary", "primary_link")
LINE_W = 0.15           # painted line width (m)
DASH, GAP = 3.0, 5.0    # lane divider dashes
WALK = {"pedestrian": 6, "footway": 2.6, "steps": 3, "path": 2, "cycleway": 2.2, "track": 3}
KERB = 0.12
GROUND_CELL = 16.0  # ground mesh vertex spacing (m) so it follows the terrain


class Proj:
    def __init__(self, lat0, lon0):
        self.lat0, self.lon0 = lat0, lon0
        self.kx = math.cos(math.radians(lat0)) * 111320.0
        self.ky = 110574.0

    def __call__(self, lat, lon):
        # (east, north) in metres; flipped to Z = south only on output.
        return ((lon - self.lon0) * self.kx, (lat - self.lat0) * self.ky)

    def inverse(self, x, y):
        return (self.lat0 + y / self.ky, self.lon0 + x / self.kx)


SEA_LEVEL_LAND = 1.5  # metres: lowest land / quay top above the sea surface (y = 0)
TERRAIN_STEP = 10.0


def terrain_grid(dem_path, proj, x0, y0, x1, y1):
    """Ground height grid (output coords, X east / Z south) from the
    Copernicus GLO-30 DEM. GLO-30 is a surface model (roofs included), so the
    bare ground is estimated with a low-percentile filter (street level between
    the buildings) and smoothed; the sea is 0 and land starts SEA_LEVEL_LAND
    above it."""
    import tifffile
    from scipy import ndimage
    # One or more N41 tiles side by side (E028, E029, ...), west to east:
    # row 0 = 42 N, col 0 = the first tile's west edge (1 arc-second pixels).
    paths = dem_path if isinstance(dem_path, (list, tuple)) else [dem_path]
    tiles = sorted(paths, key=lambda q: int(q.split("_E")[-1][:3]) if "_E" in q else (29 if "E029" in q else 28))
    dem = np.concatenate([tifffile.imread(q).astype(np.float64) for q in tiles], axis=1)
    rows = dem.shape[0]
    cols = dem.shape[1] // len(tiles)  # pixels per degree of longitude
    lat_top, lon_left = 42.0, 28.0
    s_lat, n_lat = proj.inverse(0, y0)[0] - 0.01, proj.inverse(0, y1)[0] + 0.01
    w_lon, e_lon = proj.inverse(x0, 0)[1] - 0.01, proj.inverse(x1, 0)[1] + 0.01
    r0, r1 = int((lat_top - n_lat) * rows), int((lat_top - s_lat) * rows) + 1
    c0, c1 = int((w_lon - lon_left) * cols), int((e_lon - lon_left) * cols) + 1
    crop = np.maximum(dem[r0:r1, c0:c1], 0.0)
    ground = ndimage.percentile_filter(crop, 12, size=5)
    ground = ndimage.gaussian_filter(ground, 1.6)
    nx = int(math.ceil((x1 - x0) / TERRAIN_STEP)) + 1
    nz = int(math.ceil((y1 - y0) / TERRAIN_STEP)) + 1
    xs = x0 + np.arange(nx) * TERRAIN_STEP
    zs = -y1 + np.arange(nz) * TERRAIN_STEP  # output Z = -north, rows go south
    X, Z = np.meshgrid(xs, zs)
    lat, lon = proj.inverse(X, -Z)
    rr = (lat_top - lat) * rows - r0
    cc = (lon - lon_left) * cols - c0
    h = ndimage.map_coordinates(ground, [rr.ravel(), cc.ravel()], order=1, mode="nearest").reshape(nz, nx)
    h = SEA_LEVEL_LAND + h
    return {"x0": r2(x0), "z0": r2(-y1), "step": TERRAIN_STEP, "nx": nx, "nz": nz,
            "h": [r2(v) for v in h.ravel()]}, (xs, zs, h)


def make_height_fn(grid):
    xs, zs, h = grid

    def f(x, z):
        fx = min(max((x - xs[0]) / TERRAIN_STEP, 0.0), len(xs) - 1.001)
        fz = min(max((z - zs[0]) / TERRAIN_STEP, 0.0), len(zs) - 1.001)
        i, j = int(fx), int(fz)
        tx, tz = fx - i, fz - j
        return float(h[j, i] * (1 - tx) * (1 - tz) + h[j, i + 1] * tx * (1 - tz)
                     + h[j + 1, i] * (1 - tx) * tz + h[j + 1, i + 1] * tx * tz)
    return f


def bridge_axis(path, proj):
    """Deck axis ends of the suspension bridge, the same way BosphorusBridge
    (scripts/world/builders/bosphorus_bridge.gd) derives them from the OSM
    outline: output coords (X east, Z south), west end first."""
    d = json.load(open(path, encoding="utf-8"))
    outline = None
    for e in d.get("elements", []):
        if e.get("type") == "way" and "geometry" in e and e.get("tags", {}).get("man_made") == "bridge":
            outline = [(x, -y) for x, y in (proj(g["lat"], g["lon"]) for g in e["geometry"])]
    if not outline or len(outline) < 4:
        return None
    dist = lambda p, q: math.hypot(p[0] - q[0], p[1] - q[1])
    far_b = max(outline, key=lambda q: dist(q, outline[0]))
    far_a = max(outline, key=lambda q: dist(q, far_b))
    L = dist(far_a, far_b)
    dx, dz = (far_b[0] - far_a[0]) / L, (far_b[1] - far_a[1]) / L
    ga, gb = [], []
    for q in outline[:-1]:
        (ga if (q[0] - far_a[0]) * dx + (q[1] - far_a[1]) * dz < L * 0.5 else gb).append(q)
    a = (sum(q[0] for q in ga) / len(ga), sum(q[1] for q in ga) / len(ga))
    b = (sum(q[0] for q in gb) / len(gb), sum(q[1] for q in gb) / len(gb))
    return (a, b) if a[0] <= b[0] else (b, a)


def grade_bridge_ends(grid, axis, half=18.0, fall=15.0, landing=15.0, blend=70.0, under=60.0, abut=15.0):
    """Cut / fill the terrain where the bridge deck meets the land: a level
    road bed (`half` m either side of the axis) at height E for `landing` m,
    easing back into the natural ground over `blend` m, with a lateral
    fall-off of `fall` m; under the deck the ground is kept below E.
    Returns the levels E of the ends that lie in this grid (deck end
    heights for BosphorusBridge.LAND_END_HEIGHTS)."""
    xs, zs, h = grid
    X, Z = np.meshgrid(xs, zs)
    (ax, az), (bx, bz) = axis
    L = math.hypot(bx - ax, bz - az)
    dx, dz = (bx - ax) / L, (bz - az) / L
    out = {}
    nat = h.copy()
    hf = make_height_fn((xs, zs, nat))
    for name, (ex, ez), sgn in (("west", (ax, az), -1.0), ("east", (bx, bz), 1.0)):
        if not (xs[0] <= ex <= xs[-1] and zs[0] <= ez <= zs[-1]):
            continue
        ox, oz = dx * sgn, dz * sgn            # outward (onto the land)
        sx, sz = -oz, ox                       # lateral
        t_out = (X - ex) * ox + (Z - ez) * oz
        s = (X - ex) * sx + (Z - ez) * sz
        zone = [nat[j, i] for j in range(len(zs)) for i in range(len(xs))
                if abs(s[j, i]) <= half and 0.0 <= t_out[j, i] <= landing]
        E = float(np.median(zone)) if zone else hf(ex, ez)
        # Natural centre-line height, smoothed along the axis.
        def centre(t):
            return float(np.mean([hf(ex + ox * (t + k), ez + oz * (t + k)) for k in (-10, -5, 0, 5, 10)]))
        w_lat = 1.0 - np.clip((np.abs(s) - half) / fall, 0.0, 1.0)
        w_lat = w_lat * w_lat * (3 - 2 * w_lat)
        tgt = np.full_like(h, E)
        k = np.clip((t_out - landing) / (blend - landing), 0.0, 1.0)
        k = k * k * (3 - 2 * k)
        cl = np.vectorize(centre)(np.clip(t_out, landing, blend))
        tgt = E + (cl - E) * k
        # The level bed runs `abut` m under the deck end (just below its
        # surface, hidden in the girder) so the 10 m grid is flat at the joint.
        tgt = np.where(t_out < 0.0, E - 0.08, tgt)
        on = (t_out >= -abut) & (t_out <= blend) & (w_lat > 0)
        w_long = 1.0 - np.clip((t_out - 0.6 * blend) / (0.4 * blend), 0.0, 1.0)
        w = np.where(on, w_lat * w_long, 0.0)
        h[:] = h * (1 - w) + tgt * w
        # Under the deck: keep the ground clearly below the deck surface.
        uz = (t_out < -abut) & (t_out >= -under) & (w_lat > 0)
        cap = E - 0.4 + (-t_out - abut) * 0.02
        h[:] = np.where(uz, np.minimum(h, cap * w_lat + h * (1 - w_lat)), h)
        out[name] = round(E, 2)
    return out


# Vehicle specs the spawns cycle through (existing res:// resources).
FLEET = ["res://data/vehicles/sedan.tres", "res://data/vehicles/terra_ev.tres",
         "res://data/vehicles/aurora_gt.tres", "res://data/vehicles/vento_r.tres"]


def r2(v):
    return round(float(v), 2)


def seed_of(s):
    return int(hashlib.md5(str(s).encode()).hexdigest()[:8], 16)


def polys(g):
    if g.is_empty:
        return []
    if isinstance(g, Polygon):
        return [g]
    if isinstance(g, MultiPolygon):
        return list(g.geoms)
    return [p for p in getattr(g, "geoms", []) if isinstance(p, Polygon)]


def dice(geom, cell):
    """Cut polygons along a `cell` metre grid (two levels, so huge pavement
    polygons are not intersected thousands of times), so the ground mesh has
    vertices every `cell` metres and follows the terrain."""
    out = []
    for coarse in (cell * 8, cell):
        src = out if out else polys(geom)
        out = []
        for p in src:
            minx, miny, maxx, maxy = p.bounds
            if maxx - minx <= coarse and maxy - miny <= coarse:
                out.append(p)
                continue
            gx = np.arange(math.floor(minx / coarse) * coarse, maxx, coarse)
            gy = np.arange(math.floor(miny / coarse) * coarse, maxy, coarse)
            cells = [box(x, y, x + coarse, y + coarse) for x in gx for y in gy]
            for piece in shapely.intersection(p, np.array(cells, dtype=object)):
                out += [q for q in polys(piece) if q.area > 0.01]
    return MultiPolygon(out) if out else Polygon()


def tri_layer(geom, min_area=0.5, cell=0.0):
    """Polygon(s) with holes -> {v: [x, z, ...], i: [...]} (Z = south)."""
    verts, idx = [], []
    if cell > 0:
        geom = dice(geom, cell)
    for p in polys(geom):
        if p.area < min_area:
            continue
        p = shapely.geometry.polygon.orient(p, 1.0)
        rings = [list(p.exterior.coords)[:-1]] + [list(r.coords)[:-1] for r in p.interiors]
        rings = [r for r in rings if len(r) >= 3]
        if not rings:
            continue
        flat = np.array([c for r in rings for c in r], dtype=np.float64).reshape(-1, 2)
        ends = np.cumsum([len(r) for r in rings]).astype(np.uint32)
        tri = earcut.triangulate_float64(flat, ends)
        base = len(verts) // 2
        for x, y in flat:
            verts += [r2(x), r2(-y)]
        idx += [int(t) + base for t in tri]
    return {"v": verts, "i": idx}


def lane_markings(car_lines, car):
    """Painted road lines as polygons (cut out of the asphalt layer, so they
    lie exactly in the road surface): lane dividers (dashed), the centre line
    of two-way roads (double solid from four lanes), edge lines on the big
    roads and zebra crossings where a wider road reaches a junction. Lines
    stop short of junctions (the area of any other road)."""
    groups = {}
    for ln, wd, lanes, oneway, hw in car_lines:
        groups.setdefault((wd, lanes, oneway, hw in EDGE_LINED, hw.startswith("motorway")), []).append(ln)
    merged = []  # (line, width, lanes, oneway, edge, motorway)
    for (wd, lanes, oneway, edge, mway), lns in groups.items():
        m = linemerge(lns) if len(lns) > 1 else lns[0]
        for g in getattr(m, "geoms", [m]):
            if g.length > 6:
                merged.append((g, wd, lanes, oneway, edge, mway))
    if not merged:
        return Polygon()
    areas = [g.buffer(wd / 2 + 1.0, cap_style="flat") for g, wd, _l, _o, _e, _m in merged]
    tree = STRtree(areas)
    paint = []

    def pieces(geom, min_len):
        return [p for p in getattr(geom, "geoms", [geom]) if isinstance(p, LineString) and p.length >= min_len]

    def stroke(ln, width=LINE_W):
        paint.append(ln.buffer(width / 2, cap_style="flat", join_style="mitre", mitre_limit=2.0))

    for i, (g, wd, lanes, oneway, edge, mway) in enumerate(merged):
        others = [areas[j] for j in tree.query(g.buffer(wd)) if j != i]
        block = unary_union(others) if others else None
        lane_w = (wd - 0.8) / max(lanes, 1)
        offsets = []  # (offset from the centre line, style)
        for k in range(1, lanes):
            off = -wd / 2 + 0.4 + k * lane_w
            centre = not oneway and lanes % 2 == 0 and k == lanes // 2
            if centre and lanes >= 4:
                offsets += [(off - 0.16, "solid"), (off + 0.16, "solid")]
            else:
                offsets.append((off, "dash"))
        if edge:
            offsets += [(-wd / 2 + 0.3, "solid"), (wd / 2 - 0.3, "solid")]
        for off, style in offsets:
            try:
                ol = g if abs(off) < 1e-6 else g.offset_curve(off, join_style="mitre")
            except Exception:
                continue
            if ol.is_empty:
                continue
            if block is not None:
                ol = ol.difference(block)
            for part in pieces(ol, 4.0):
                if style == "solid":
                    stroke(part)
                else:
                    d = GAP / 2
                    while d + DASH <= part.length:
                        stroke(shapely.ops.substring(part, d, d + DASH))
                        d += DASH + GAP
        # Zebra crossing where a two-lane-or-wider through road is cut by a junction.
        if block is not None and wd >= 8.0 and not mway:
            for part in pieces(g.difference(block), 30.0):
                for end, inner in ((0.0, 2.2), (part.length, part.length - 2.2)):
                    a_pt = part.interpolate(end)
                    if a_pt.distance(g.boundary) < 0.5:
                        continue  # a real end of the road, not a junction
                    c_pt = part.interpolate(inner)
                    dx, dy = c_pt.x - a_pt.x, c_pt.y - a_pt.y
                    L = math.hypot(dx, dy) or 1.0
                    dx, dy = dx / L, dy / L
                    nx, ny = -dy, dx
                    k = -wd / 2 + 0.8
                    while k <= wd / 2 - 0.8:
                        cx, cy = a_pt.x + dx * 2.0 + nx * k, a_pt.y + dy * 2.0 + ny * k
                        paint.append(Polygon([(cx - dx * 1.5 - nx * 0.25, cy - dy * 1.5 - ny * 0.25),
                                              (cx + dx * 1.5 - nx * 0.25, cy + dy * 1.5 - ny * 0.25),
                                              (cx + dx * 1.5 + nx * 0.25, cy + dy * 1.5 + ny * 0.25),
                                              (cx - dx * 1.5 + nx * 0.25, cy - dy * 1.5 + ny * 0.25)]))
                        k += 1.0
    if not paint:
        return Polygon()
    out = unary_union(paint).intersection(car.buffer(-0.12))
    return MultiPolygon([p for p in polys(out) if p.area > 0.05])


def rings_of(geom, min_len=1.0):
    out = []
    for p in polys(geom):
        for r in [p.exterior] + list(p.interiors):
            if r.length >= min_len:
                out.append([c for x, y in r.coords for c in (r2(x), r2(-y))])
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("src")
    ap.add_argument("out")
    ap.add_argument("--bbox", nargs=4, type=float, required=True, help="south west north east")
    ap.add_argument("--id", required=True)
    ap.add_argument("--name", required=True)
    ap.add_argument("--origin", nargs=2, type=float, help="lat lon of the shared world origin (default bbox centre)")
    ap.add_argument("--dem", nargs="+", help="Copernicus GLO-30 DEM GeoTIFF tiles, west to east from N41 E028 "
                    "(name must contain E028 / E029) for terrain heights")
    ap.add_argument("--grade-bridge", help="OSM export of the suspension bridge outline (data/osm/bosphorus_bridge.json): "
                    "level the terrain where its deck meets the land")
    a = ap.parse_args()
    s, w, n, e = a.bbox
    proj = Proj(*a.origin) if a.origin else Proj(0.5 * (s + n), 0.5 * (w + e))
    data = json.load(open(a.src, encoding="utf-8"))["elements"]
    nodes = {el["id"]: proj(el["lat"], el["lon"]) for el in data if el["type"] == "node"}
    ways = {el["id"]: el for el in data if el["type"] == "way"}
    x0, y0 = proj(s, w)
    x1, y1 = proj(n, e)
    frame = box(x0, y0, x1, y1)

    def coords(way):
        return [nodes[i] for i in way["nodes"] if i in nodes]

    # --- Coastline -> land ---------------------------------------------------
    coast = [LineString(coords(wy)) for wy in ways.values()
             if wy.get("tags", {}).get("natural") == "coastline" and len(coords(wy)) >= 2]
    merged = linemerge(coast) if coast else None
    land = frame
    if merged is not None and not merged.is_empty:
        lines = list(getattr(merged, "geoms", [merged]))
        faces = list(polygonize(unary_union(lines + [frame.exterior])))
        segs = []
        for ln in lines:
            cs = list(ln.coords)
            segs += [(cs[i], cs[i + 1]) for i in range(len(cs) - 1)]
        land_faces = []
        for f in faces:
            if not frame.buffer(1.0).contains(f):
                continue
            pt = f.representative_point()
            best, side = 1e18, 0.0
            for (ax, ay), (bx, by) in segs:
                dx, dy = bx - ax, by - ay
                L2 = dx * dx + dy * dy or 1e-9
                t = max(0.0, min(1.0, ((pt.x - ax) * dx + (pt.y - ay) * dy) / L2))
                d = math.hypot(ax + t * dx - pt.x, ay + t * dy - pt.y)
                if d < best:
                    best, side = d, dx * (pt.y - ay) - dy * (pt.x - ax)
            if side > 0:  # OSM coastline: land on the left
                land_faces.append(f)
        land = unary_union(land_faces).intersection(frame)
    land = land.buffer(0)

    # --- Terrain -----------------------------------------------------------------
    terrain, H = None, (lambda x, z: 0.0)
    if a.dem:
        terrain, grid = terrain_grid(a.dem, proj, x0, y0, x1, y1)
        if a.grade_bridge:
            axis = bridge_axis(a.grade_bridge, proj)
            if axis:
                ends = grade_bridge_ends(grid, axis)
                if ends:
                    terrain["h"] = [r2(v) for v in grid[2].ravel()]
                    terrain["bridge_end_levels"] = ends
                    print("  bridge ends graded:", ends)
        H = make_height_fn(grid)

    # --- Roads -----------------------------------------------------------------
    roads_out = []
    car_geoms, walk_geoms = [], []
    car_lines = []  # (centre line, width, lanes, one-way, class)
    bridge_lines = []
    suspension = []
    for wy in ways.values():
        t = wy.get("tags", {})
        hw = t.get("highway")
        if hw not in CAR and hw not in WALK:
            continue
        if t.get("tunnel") in ("yes", "building_passage") or t.get("area") == "yes":
            continue
        cs = coords(wy)
        if len(cs) < 2:
            continue
        line = LineString(cs)
        # Suspension bridges (Bosphorus) get a dedicated 3D structure in game
        # (BosphorusBridge); only their axis is exported, no ground road.
        if t.get("bridge:structure") == "suspension" or "Şehitler Köprüsü" in t.get("name", ""):
            suspension.append({"name": t.get("name", ""), "osm_id": wy.get("id"), "layer": t.get("layer", ""),
                               "lanes": t.get("lanes", ""),
                               "points": [[r2(x), r2(-y)] for x, y in line.coords]})
            continue
        oneway = t.get("oneway") == "yes" or hw in ("motorway", "motorway_link") or t.get("junction") == "roundabout"
        lanes = 0
        if hw in CAR:
            w2, n2, w1, n1, lane_w = CAR[hw]
            width, lanes = (w1, n1) if oneway else (w2, n2)
            try:
                tagged = int(t.get("lanes", "0"))
            except ValueError:
                tagged = 0
            if tagged > lanes and tagged <= 8:
                lanes = tagged
                width = max(width, tagged * lane_w + 0.8)
            car_lines.append((line, width, lanes, oneway, hw))
        else:
            width = WALK[hw]
            if t.get("width"):
                try:
                    width = float(t["width"].split()[0])
                except ValueError:
                    pass
        geom = line.buffer(width / 2, cap_style="flat", join_style="round", quad_segs=4)
        (car_geoms if hw in CAR else walk_geoms).append(geom)
        if t.get("bridge") not in (None, "no") and hw not in ("steps",):
            bridge_lines.append((line, width, hw, t.get("name", "")))
        clipped = line.intersection(frame)
        for part in getattr(clipped, "geoms", [clipped]):
            if part.is_empty or not isinstance(part, LineString) or part.length < 2:
                continue
            roads_out.append({"k": hw, "w": r2(width), "n": t.get("name", ""), "ow": oneway, "l": lanes,
                              "p": [c for x, y in part.simplify(0.3).coords for c in (r2(x), r2(-y))]})

    # --- Buildings -----------------------------------------------------------
    # Corridor every ordinary building is cut back from: carriageway + pavement.
    road_clear = unary_union([ln.buffer(wd / 2 + SIDEWALK, cap_style="flat", join_style="round", quad_segs=3)
                              for ln, wd, _n, _o, _h in car_lines]) if car_lines else Polygon()
    shapely.prepare(road_clear)
    # Buildings modelled with OSM 3D parts (domes, towers ...) keep their outline.
    part_polys = []
    for wy in ways.values():
        if wy.get("tags", {}).get("building:part") not in (None, "no"):
            cs = coords(wy)
            if len(cs) >= 4:
                part_polys.append(Polygon(cs).buffer(0))
    parts_area = unary_union(part_polys) if part_polys else Polygon()
    clipped_n = dropped_n = 0
    blds = []
    rel_outer = set()
    for el in data:
        rt = el.get("tags", {})
        if el["type"] != "relation" or ("building" not in rt and "building:part" not in rt):
            continue
        for m in el.get("members", []):
            if m["type"] == "way" and m.get("role") == "outer" and m["ref"] in ways:
                wt = ways[m["ref"]].setdefault("tags", {})
                if "building:part" in rt and "building" in wt:
                    continue  # the outline way stays a building; S3DB parts must not overwrite it
                wt.update({k: v for k, v in rt.items() if k != "type"})
                rel_outer.add(m["ref"])
    for wy in ways.values():
        t = wy.get("tags", {})
        if "building" not in t or t.get("building") in ("roof", "no"):
            continue
        cs = coords(wy)
        if len(cs) < 4 or cs[0] != cs[-1] and wy["nodes"][0] != wy["nodes"][-1]:
            continue
        p = Polygon(cs).buffer(0)
        if p.is_empty or p.area < 8 or not frame.contains(p.centroid):
            continue
        if isinstance(p, MultiPolygon):
            p = max(p.geoms, key=lambda g: g.area)
        p = p.simplify(0.2, preserve_topology=True)
        p = shapely.geometry.polygon.orient(p, 1.0)
        rnd = seed_of(wy["id"])
        kind = "building"
        name = t.get("name", "")
        b = t.get("building")
        if name == "Galata Kulesi" or t.get("man_made") == "tower" and "Galata" in name:
            kind = "galata_tower"
        elif b == "mosque" or t.get("amenity") == "place_of_worship" and t.get("religion") == "muslim":
            kind = "mosque"
        elif b in ("church", "cathedral", "chapel") or t.get("religion") == "christian":
            kind = "church"
        elif b == "minaret" or t.get("man_made") == "minaret":
            kind = "minaret"
        elif b in ("commercial", "retail", "office", "hotel") or t.get("tourism") == "hotel":
            kind = "commercial"
        elif b in ("industrial", "warehouse", "train_station", "transportation", "service", "kiosk", "shed",
                   "garage", "construction"):
            kind = "utility"
        h = None
        try:
            if t.get("height"):
                h = float(t["height"].replace("m", "").strip())
        except ValueError:
            h = None
        levels = None
        try:
            levels = float(t.get("building:levels", "")) if t.get("building:levels") else None
        except ValueError:
            levels = None
        if h is None:
            if levels is None:
                # Beyoğlu: 19th-century 4-7 storey apartment blocks; small
                # footprints and utility sheds stay low.
                if p.area < 30:
                    levels = 2 + rnd % 2
                elif kind == "utility":
                    levels = 1 + rnd % 2
                else:
                    levels = 4 + rnd % 4
            h = levels * 3.25 + 1.0
        if kind == "galata_tower":
            h = max(h, 51.6)  # body; the cone roof is added on top
        if kind in ("building", "commercial", "utility") and road_clear.intersects(p) \
                and (parts_area.is_empty or p.intersection(parts_area).area < 0.2 * p.area):
            # Cut back from the widened road; drop slivers and thin leftovers.
            q = p.difference(road_clear).buffer(-1.3, join_style="mitre").buffer(1.3, join_style="mitre")
            q = max(polys(q), key=lambda g: g.area, default=None)
            if q is not None:
                q = q.simplify(0.25, preserve_topology=True)
                mr = q.minimum_rotated_rectangle
                mc = list(mr.exterior.coords) if isinstance(mr, Polygon) else []
                thin = min(math.dist(mc[0], mc[1]), math.dist(mc[1], mc[2])) if len(mc) >= 4 else 0.0
            if q is None or q.area < 35 or thin < 4.5:
                dropped_n += 1
                continue
            if len(q.interiors):
                q = Polygon(q.exterior)
            p = shapely.geometry.polygon.orient(q, 1.0)
            clipped_n += 1
        blds.append({"p": [c for x, y in list(p.exterior.coords)[:-1] for c in (r2(x), r2(-y))], "h": r2(h),
                     "k": kind, "s": rnd % 997, "n": name})

    bld_union = unary_union([Polygon([(b["p"][i], -b["p"][i + 1]) for i in range(0, len(b["p"]), 2)])
                             for b in blds]).buffer(0)

    # --- Building parts (OSM Simple 3D Buildings: domes, minarets, towers) --------
    def num(v):
        try:
            return float(str(v).replace("m", "").strip()) if v not in (None, "") else None
        except ValueError:
            return None

    parts = []
    for wy in ways.values():
        t = wy.get("tags", {})
        if t.get("building:part") in (None, "no"):
            continue
        cs = coords(wy)
        if len(cs) < 4:
            continue
        p = Polygon(cs).buffer(0)
        if p.is_empty or p.area < 0.8 or not frame.contains(p.centroid):
            continue
        if isinstance(p, MultiPolygon):
            p = max(p.geoms, key=lambda g: g.area)
        p = shapely.geometry.polygon.orient(p.simplify(0.05, preserve_topology=True), 1.0)
        lv = num(t.get("building:levels"))
        h = num(t.get("height")) or num(t.get("building:height")) or (lv * 3.25 if lv else 6.0)
        h0 = num(t.get("min_height")) or (num(t.get("building:min_level")) or 0.0) * 3.25
        minaret = t.get("tower:type") == "minaret" or t.get("building:part") == "minaret"
        rs = t.get("roof:shape", "pyramidal" if minaret else "flat")
        rh = num(t.get("roof:height"))
        if rh is None:
            rh = {"dome": None, "onion": None, "pyramidal": 6.0 if minaret else 3.0, "hipped": 2.5, "gabled": 2.5}.get(rs, 0.0)
        colour = (t.get("roof:colour") or t.get("building:colour") or t.get("colour") or "").lower()
        mat = (t.get("building:material") or t.get("roof:material") or "").lower()
        parts.append({"p": [c for x, y in list(p.exterior.coords)[:-1] for c in (r2(x), r2(-y))],
                      "h0": r2(h0), "h": r2(max(h, h0 + 0.5)), "rs": rs, "rh": r2(rh) if rh is not None else -1,
                      "m": 1 if minaret else 0, "c": colour, "mt": mat})
    if parts:
        ppts = np.array([Polygon([(q["p"][i], -q["p"][i + 1]) for i in range(0, len(q["p"]), 2)]).representative_point()
                         for q in parts], dtype=object)
        btree0 = STRtree([Polygon([(b["p"][i], -b["p"][i + 1]) for i in range(0, len(b["p"]), 2)]) for b in blds])
        pairs = btree0.query(ppts, predicate="within")
        for pi, bi in zip(pairs[0].tolist(), pairs[1].tolist()):
            blds[bi]["hp"] = 1
            parts[pi]["pb"] = bi
        # S3DB data often leaves gaps (a dome hovering above a drum that was
        # never mapped) or forgets min_height on finials. Close the gaps:
        # a part resting on nothing drops to the top of what is under it, and
        # a small finial standing on the ground is lifted onto its dome.
        ppoly = [Polygon([(q["p"][i], -q["p"][i + 1]) for i in range(0, len(q["p"]), 2)]) for q in parts]
        ptree = STRtree(ppoly)
        new_h0 = []
        for i, q in enumerate(parts):
            h0 = q["h0"]
            under = [j for j in ptree.query(ppoly[i].representative_point(), predicate="within").tolist() if j != i]
            if q["m"] == 0 and h0 > 0.5:
                tops = [parts[j]["h"] for j in under if parts[j]["h"] <= h0 + 0.5]
                if tops and max(tops) < h0 - 0.5:
                    h0 = max(tops)
                elif not under and "pb" in q:
                    h0 = 0.0  # body never mapped (türbe domes): walls from the ground
            elif q["m"] == 0 and h0 < 0.01 and ppoly[i].area < 30 and q["rs"] in ("dome", "onion", "pyramidal", "cone"):
                tops = [parts[j]["h"] for j in under
                        if 0.35 * q["h"] < parts[j]["h"] < q["h"] - 0.3 and ppoly[j].area > ppoly[i].area * 2]
                if tops:
                    h0 = max(tops)
            new_h0.append(h0)
        fixed = sum(1 for q, h0 in zip(parts, new_h0) if abs(q["h0"] - h0) > 0.01)
        for q, h0 in zip(parts, new_h0):
            q["h0"] = r2(h0)
        print(f"  parts: {fixed} floating/grounded parts re-seated")

    # Street-facing walls (cumba / balcony candidates) and roof types.
    bp_all = [Polygon([(b["p"][i], -b["p"][i + 1]) for i in range(0, len(b["p"]), 2)]) for b in blds]
    btree_all = STRtree(bp_all)
    probes, owners = [], []
    for bi, b in enumerate(blds):
        pts = b["p"]
        nn = len(pts) // 2
        for i in range(nn):
            ax, ay = pts[i * 2], -pts[i * 2 + 1]
            bx, by = pts[(i + 1) % nn * 2], -pts[(i + 1) % nn * 2 + 1]
            L = math.hypot(bx - ax, by - ay)
            if L < 4.5:
                continue
            probes.append(Point((ax + bx) / 2 + (by - ay) / L * 3.0, (ay + by) / 2 - (bx - ax) / L * 3.0))
            owners.append((bi, i))
    blocked = set(btree_all.query(np.array(probes, dtype=object), predicate="intersects")[0].tolist()) \
        if probes else set()
    for k, (bi, i) in enumerate(owners):
        if k not in blocked and land.contains(probes[k]):
            blds[bi].setdefault("f", []).append(i)
    for bi, b in enumerate(blds):
        pg = bp_all[bi]
        if b["k"] not in ("building", "commercial") or b.get("hp"):
            continue
        obb = pg.minimum_rotated_rectangle
        oc = list(obb.exterior.coords)[:4]
        e1 = (oc[1][0] - oc[0][0], oc[1][1] - oc[0][1])
        e2 = (oc[2][0] - oc[1][0], oc[2][1] - oc[1][1])
        l1, l2 = math.hypot(*e1), math.hypot(*e2)
        if l1 < 0.1 or l2 < 0.1:
            continue
        ux, uy = (e1[0] / l1, e1[1] / l1) if l1 >= l2 else (e2[0] / l2, e2[1] / l2)
        L, W = max(l1, l2), min(l1, l2)
        fill = pg.area / max(obb.area, 1e-6)
        if fill >= 0.8 and 30 <= pg.area <= 1100 and W >= 5 and b["s"] % 100 < 62:
            c = obb.centroid
            b["r"] = "hip"
            b["ob"] = [r2(c.x), r2(-c.y), round(ux, 4), round(-uy, 4), r2(L), r2(W)]

    # --- Ground layers ---------------------------------------------------------
    car = unary_union(car_geoms).intersection(land).difference(bld_union).buffer(0.05).buffer(-0.05)
    # Drop the sub-decimetre arc vertices of the buffered road joins: the kerb
    # and ground meshes are built from these rings at runtime.
    car = car.simplify(0.18, preserve_topology=True).buffer(0)
    marks = lane_markings(car_lines, car)
    print(f"  buildings cut back {clipped_n}, removed {dropped_n}; lane paint {marks.area:.0f} m2 "
          f"in {len(polys(marks))} pieces")
    walk = unary_union(walk_geoms).intersection(land).difference(car).difference(bld_union) \
        .simplify(0.18, preserve_topology=True).buffer(0)
    green = []
    for wy in ways.values():
        t = wy.get("tags", {})
        if t.get("leisure") in ("park", "garden") or t.get("landuse") in ("grass", "forest") or \
                t.get("natural") in ("wood", "scrub"):
            cs = coords(wy)
            if len(cs) >= 4:
                green.append(Polygon(cs).buffer(0))
    park = unary_union(green).intersection(land).difference(car).difference(walk).difference(bld_union) \
        if green else Polygon()
    pavement = land.difference(car)

    # Trees: tree rows + a scatter inside parks (seeded).
    trees = []
    for wy in ways.values():
        if wy.get("tags", {}).get("natural") == "tree_row":
            ln = LineString(coords(wy))
            k = int(ln.length // 7)
            for i in range(k + 1):
                pt = ln.interpolate(i / max(k, 1), normalized=True)
                if land.contains(pt) and not car.contains(pt) and not bld_union.contains(pt):
                    trees += [r2(pt.x), r2(-pt.y)]
    rng = np.random.default_rng(1453)
    for pg in polys(park):
        if pg.area < 60:
            continue
        nt = int(pg.area / 90)
        minx, miny, maxx, maxy = pg.bounds
        got = 0
        for _ in range(nt * 8):
            if got >= nt:
                break
            q = Point(rng.uniform(minx, maxx), rng.uniform(miny, maxy))
            if pg.buffer(-1.5).contains(q):
                trees += [r2(q.x), r2(-q.y)]
                got += 1

    # --- Quay (land/sea edge inside the frame) ---------------------------------
    quay = []
    edge = land.boundary.difference(frame.exterior.buffer(0.5))
    for ln in getattr(edge, "geoms", [edge]):
        if isinstance(ln, LineString) and ln.length > 2:
            quay.append([c for x, y in ln.coords for c in (r2(x), r2(-y))])

    # --- Street lighting -------------------------------------------------------
    # Pole lamps on the pavement of the wider roads; on narrow streets without
    # a pavement the light hangs on the nearest facade (wall lamp) instead.

    bpolys = [Polygon([(b["p"][i], -b["p"][i + 1]) for i in range(0, len(b["p"]), 2)]) for b in blds]
    btree = STRtree(bpolys)
    pave_in = pavement.buffer(-0.3)
    lamps, wall_lights, lit = [], [], []
    for r in roads_out:
        if r["k"] not in CAR:
            continue
        ln = LineString([(r["p"][i], -r["p"][i + 1]) for i in range(0, len(r["p"]), 2)])
        spacing = 28.0 if r["k"] in ("primary", "secondary", "tertiary") else 36.0
        d, side = spacing * 0.5, 1.0
        while d < ln.length - 4:
            pt = ln.interpolate(d)
            q = ln.interpolate(min(ln.length, d + 1.0))
            tx, ty = q.x - pt.x, q.y - pt.y
            L = math.hypot(tx, ty) or 1.0
            nx, ny = -ty / L * side, tx / L * side
            d += spacing
            side = -side
            if any(math.hypot(pt.x - u, pt.y - v) < spacing * 0.6 for u, v in lit[-40:]):
                continue
            lp = Point(pt.x + nx * (r["w"] / 2 + 0.7), pt.y + ny * (r["w"] / 2 + 0.7))
            if pave_in.contains(lp) and not bpolys[btree.nearest(lp)].buffer(0.9).contains(lp):
                # piece +Z faces the road; output coords are (x, z = -y)
                lamps += [r2(lp.x), r2(-lp.y), r2(math.degrees(math.atan2(-nx, ny)))]
                lit.append((pt.x, pt.y))
                continue
            near = bpolys[btree.nearest(pt)]
            if near.distance(pt) > r["w"] / 2 + 5:
                continue
            wp = near.exterior.interpolate(near.exterior.project(pt))
            dx, dy = pt.x - wp.x, pt.y - wp.y
            Ld = math.hypot(dx, dy) or 1.0
            wall_lights += [r2(wp.x + dx / Ld * 0.45), 4.3, r2(-(wp.y + dy / Ld * 0.45))]
            lit.append((pt.x, pt.y))

    # --- Spawns ----------------------------------------------------------------
    spawns = []
    order = ["primary", "secondary", "tertiary", "residential"]
    cand = sorted([r for r in roads_out if r["k"] in order], key=lambda r: order.index(r["k"]))
    used = []
    for r in cand:
        pts = [(r["p"][i], r["p"][i + 1]) for i in range(0, len(r["p"]), 2)]
        ln = LineString(pts)
        if ln.length < 30:
            continue
        for f in (0.3, 0.7):
            pt = ln.interpolate(f, normalized=True)
            q = ln.interpolate(min(ln.length, ln.project(pt) + 2.0))
            dx, dz = q.x - pt.x, q.y - pt.y
            L = math.hypot(dx, dz) or 1.0
            # right-hand traffic: offset to the right of the travel direction
            off = r["w"] / 2 - 1.6
            px, pz = pt.x - dz / L * off, pt.y + dx / L * off
            if any(math.hypot(px - u, pz - v) < 25 for u, v in used):
                continue
            if not car.contains(Point(px, -pz)):
                continue
            used.append((px, pz))
            spawns.append({"vehicle": FLEET[len(spawns) % len(FLEET)], "position": [r2(px), 0.0, r2(pz)],
                           "yaw_degrees": r2(math.degrees(math.atan2(dx, dz)))})
        if len(spawns) >= 24:
            break

    # Test-drive spawn first: a right-hand lane with ~110 m of straight, empty
    # carriageway ahead (the smoke test accelerates, brakes, steers, reverses).
    drive = None
    for r in sorted(roads_out, key=lambda r: -r["w"]):
        if r["k"] not in ("primary", "secondary", "tertiary") or drive:
            continue
        ln = LineString([(r["p"][i], -r["p"][i + 1]) for i in range(0, len(r["p"]), 2)])
        for f in np.linspace(0.05, 0.6, 12):
            pt = ln.interpolate(f, normalized=True)
            q = ln.interpolate(min(ln.length, ln.project(pt) + 1.0))
            tx, ty = q.x - pt.x, q.y - pt.y
            L = math.hypot(tx, ty) or 1.0
            tx, ty = tx / L, ty / L
            off = max(0.0, r["w"] / 2 - 2.2)
            sx, sy = pt.x + ty * off, pt.y - tx * off
            lane = LineString([(sx - tx * 8, sy - ty * 8), (sx + tx * 110, sy + ty * 110)]).buffer(2.2)
            if car.contains(lane):
                drive = ({"vehicle": FLEET[0], "position": [r2(sx), 0.0, r2(-sy)],
                          "yaw_degrees": r2(math.degrees(math.atan2(tx, -ty)))}, lane)
                break
    if drive:
        spawns = [drive[0]] + [sp for sp in spawns
                               if not drive[1].buffer(4).contains(Point(sp["position"][0], -sp["position"][2]))][:23]
        for k, sp in enumerate(spawns):
            sp["vehicle"] = FLEET[k % len(FLEET)]

    # Player spawn: next to Galata Tower if present, else map centre on land.
    ps = [0.0, 0.0]
    gt = [b for b in blds if b["k"] == "galata_tower"]
    cands = []
    if gt:
        c = Polygon([(gt[0]["p"][i], -gt[0]["p"][i + 1]) for i in range(0, len(gt[0]["p"]), 2)]).centroid
        cands = [Point(c.x + 14 * math.cos(t), c.y + 14 * math.sin(t)) for t in np.linspace(0, 2 * math.pi, 24)]
    cands.append(land.representative_point())
    for q in cands:
        if pavement.contains(q) and not bld_union.buffer(1.0).contains(q):
            ps = [q.x, -q.y]
            break

    # Spawn facing: the direction with the longest free walk on open ground.
    open_ground = pavement.union(walk).difference(bld_union.buffer(0.8))
    best_yaw, best_len = 0.0, -1.0
    for t in np.linspace(0, 2 * math.pi, 36, endpoint=False):
        dx, dy = math.cos(t), math.sin(t)
        run = 0.0
        while run < 20 and open_ground.contains(Point(ps[0] + dx * (run + 1), -ps[1] + dy * (run + 1))):
            run += 1
        if run > best_len:
            best_len, best_yaw = run, math.degrees(math.atan2(dx, -dy))

    # --- Test anchors (gameplay smoke test) -----------------------------------
    # kerb: asphalt point next to a pavement, walking direction onto it;
    # sprint: straight, empty stretch of a main road; boundary: land point
    # 4 m inside the east edge with nothing between it and the edge.
    obstacles = bld_union.union(unary_union([Point(trees[i], -trees[i + 1]).buffer(1.2) for i in range(0, len(trees), 2)]))
    obstacles = obstacles.union(unary_union([Point(lamps[i], -lamps[i + 1]).buffer(1.0) for i in range(0, len(lamps), 3)]))
    obstacles = obstacles.union(unary_union([Point(sp["position"][0], -sp["position"][2]).buffer(4.0) for sp in spawns]))
    anchors = {}
    for r in roads_out:
        if r["k"] not in ("primary", "secondary") or "kerb" in anchors and "sprint" in anchors:
            continue
        ln = LineString([(r["p"][i], -r["p"][i + 1]) for i in range(0, len(r["p"]), 2)])
        for f in np.linspace(0.15, 0.85, 8):
            pt = ln.interpolate(f, normalized=True)
            q = ln.interpolate(min(ln.length, ln.project(pt) + 1.0))
            tx, ty = q.x - pt.x, q.y - pt.y
            L = math.hypot(tx, ty) or 1.0
            tx, ty = tx / L, ty / L
            nx, ny = -ty, tx
            if "kerb" not in anchors:
                a0 = Point(pt.x + nx * (r["w"] / 2 - 1.2), pt.y + ny * (r["w"] / 2 - 1.2))
                a1 = Point(pt.x + nx * (r["w"] / 2 + 3.5), pt.y + ny * (r["w"] / 2 + 3.5))
                path = LineString([a0, a1]).buffer(0.6)
                if car.contains(a0) and pave_in.contains(a1) and not path.intersects(obstacles):
                    anchors["kerb"] = {"position": [r2(a0.x), 0.0, r2(-a0.y)],
                                       "yaw_degrees": r2(math.degrees(math.atan2(nx, -ny))),
                                       "kerb_line": [r2(pt.x + nx * r["w"] / 2), r2(-(pt.y + ny * r["w"] / 2))]}
            if "sprint" not in anchors:
                b0 = Point(pt.x, pt.y)
                b1 = Point(pt.x + tx * 26, pt.y + ty * 26)
                path = LineString([b0, b1]).buffer(1.0)
                if car.buffer(-0.2).contains(path) and not path.intersects(obstacles):
                    anchors["sprint"] = {"position": [r2(b0.x), 0.0, r2(-b0.y)],
                                         "yaw_degrees": r2(math.degrees(math.atan2(tx, -ty)))}
    # Edges in shapely coords (y = north): try east, west, north, south.
    edges = [((1, 0), x1, 90.0), ((-1, 0), x0, -90.0), ((0, 1), y1, 180.0), ((0, -1), y0, 0.0)]
    for (ux, uy), edge, yaw in edges:
        lo, hi = (y0, y1) if ux else (x0, x1)
        for t in np.linspace(lo + 40, hi - 40, 300):
            ex, ey = (edge, t) if ux else (t, edge)
            p0 = Point(ex - ux * 4, ey - uy * 4)
            path = LineString([(ex - ux * 7, ey - uy * 7), (ex - ux * 1.5, ey - uy * 1.5)]).buffer(0.6)
            if land.buffer(-0.3).contains(path) and not path.intersects(obstacles):
                anchors["boundary"] = {"position": [r2(p0.x), 0.0, r2(-p0.y)], "yaw_degrees": yaw,
                                       "axis": [ux, -uy], "edge": r2(edge if ux else -edge)}
                break
        if "boundary" in anchors:
            break

    # --- Bridges (decks over the water; the on-land part is normal road) ---------
    bridges = []
    land_in = land.buffer(-3.0)
    for line, width, hw, name in bridge_lines:
        over = line.intersection(frame).difference(land_in)
        for part in getattr(over, "geoms", [over]):
            if isinstance(part, LineString) and part.length > 4:
                bridges.append({"k": hw, "w": r2(width), "n": name,
                                "p": [c for x, y in part.coords for c in (r2(x), r2(-y))]})

    # --- Bake terrain heights into the spawn / anchor positions ---------------
    def lift(pos, extra=0.0):
        pos[1] = r2(H(pos[0], pos[2]) + extra)
    for sp in spawns:
        lift(sp["position"])
    for an in anchors.values():
        lift(an["position"])

    out = {
        "id": a.id,
        "name": a.name,
        "source": "OpenStreetMap",
        "attribution": "© OpenStreetMap contributors (ODbL)",
        "origin": {"lat": proj.lat0, "lon": proj.lon0},
        "bounds": {"min": [r2(x0), r2(-y1)], "max": [r2(x1), r2(-y0)]},
        "kerb": KERB,
        "ground": {"pavement": tri_layer(pavement, cell=GROUND_CELL),
                   "asphalt": tri_layer(car.difference(marks), cell=GROUND_CELL),
                   "marking": tri_layer(marks, min_area=0.05, cell=GROUND_CELL),
                   "pedestrian": tri_layer(walk, cell=GROUND_CELL), "park": tri_layer(park, cell=GROUND_CELL)},
        "terrain": terrain,
        "parts": parts,
        "bridges": bridges,
        "suspension_bridges": suspension,
        "sea": tri_layer(frame.difference(land), 1.0),
        "curbs": rings_of(car),
        "quay": quay,
        "buildings": blds,
        "roads": roads_out,
        "trees": trees,
        "lamps": lamps,
        "wall_lights": wall_lights,
        "player_spawn": {"position": [r2(ps[0]), r2(H(ps[0], ps[1]) + 0.3), r2(ps[1])], "yaw_degrees": r2(best_yaw)},
        "test_anchors": anchors,
        "vehicle_spawns": spawns,
    }
    with open(a.out, "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, separators=(",", ":"))
    print(f"parts={len(parts)} bridges={len(bridges)} hip_roofs={sum(1 for b in blds if b.get('r'))} "
          f"street_walls={sum(len(b.get('f', [])) for b in blds)} lamps={len(lamps) // 3} wall_lights={len(wall_lights) // 3} buildings={len(blds)} roads={len(roads_out)} trees={len(trees) // 2} spawns={len(spawns)} "
          f"land={land.area / 1e6:.2f}km2 sea={frame.difference(land).area / 1e6:.2f}km2 "
          f"asphalt={car.area / 1e3:.0f}k m2 kinds={sorted({b['k'] for b in blds})}")


if __name__ == "__main__":
    main()
