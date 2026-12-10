using System.Collections.Generic;
using UnityEngine;
using UnityEngine.Rendering;

namespace PortSolano
{
    /// Builds one OSM region (ground, kerbs, quay, sea, buildings) from its
    /// JSON data. Phase U0: buildings are extruded footprints with a window
    /// grid drawn by the shader; the 3D facade kit comes in a later phase.
    public partial class RegionBuilder
    {
        const float SeaY = 0f;
        const float FloorH = 3.25f;
        const float GroundFloorH = 3.75f;
        const float BayW = 3.0f;
        const float Tile = 200f;

        static readonly Color[] Palette =
        {
            new Color(0.86f, 0.80f, 0.68f), new Color(0.82f, 0.66f, 0.44f), new Color(0.84f, 0.60f, 0.50f), new Color(0.82f, 0.68f, 0.64f),
            new Color(0.90f, 0.82f, 0.58f), new Color(0.70f, 0.69f, 0.66f), new Color(0.90f, 0.88f, 0.84f), new Color(0.66f, 0.70f, 0.60f),
            new Color(0.72f, 0.46f, 0.36f), new Color(0.60f, 0.64f, 0.68f), new Color(0.78f, 0.74f, 0.70f), new Color(0.88f, 0.76f, 0.60f),
        };
        static readonly Color Stone = new Color(0.80f, 0.76f, 0.68f);

        readonly RegionData data;
        readonly Material cityMat;
        readonly Material waterMat;
        readonly Transform root;
        readonly HeightGrid terrain;
        readonly Dictionary<long, MeshBuilder> tiles = new Dictionary<long, MeshBuilder>();
        float[] buildingBase;

        public int BuildingCount;
        public int TriangleCount;

        readonly KitRenderer kit;
        public int KitWallCount;
        public int KitModuleCount;

        public RegionBuilder(RegionData data, Material cityMat, Material waterMat, Transform root, KitRenderer kit)
        {
            this.kit = kit;
            this.data = data;
            this.cityMat = cityMat;
            this.waterMat = waterMat;
            this.root = root;
            terrain = data.terrain;
        }

        /// Ground height at a data (Godot) XZ position.
        public float HeightAt(float x, float z)
        {
            if (terrain == null || terrain.h == null || terrain.h.Length == 0 || terrain.nx < 2 || terrain.nz < 2)
                return 0f;
            float fx = Mathf.Clamp((x - terrain.x0) / terrain.step, 0f, terrain.nx - 1.001f);
            float fz = Mathf.Clamp((z - terrain.z0) / terrain.step, 0f, terrain.nz - 1.001f);
            int i = (int)fx;
            int j = (int)fz;
            float tx = fx - i;
            float tz = fz - j;
            int k = j * terrain.nx + i;
            float[] h = terrain.h;
            return Mathf.Lerp(Mathf.Lerp(h[k], h[k + 1], tx), Mathf.Lerp(h[k + terrain.nx], h[k + terrain.nx + 1], tx), tz);
        }

        public void Build()
        {
            BuildGround();
            BuildKerbsAndQuay();
            BuildSea();
            BuildBridges();
            BuildBuildings();
            BuildParts();
            FlushTiles();
        }

        // --- Ground -----------------------------------------------------------------

        void BuildGround()
        {
            if (data.ground == null)
                return;
            float kerb = data.kerb;
            GroundLayer("asphalt", 0f, new Color32(52, 52, 55, 0));
            GroundLayer("marking", 0f, new Color32(219, 219, 209, 0));
            GroundLayer("pavement", kerb, new Color32(142, 140, 135, 0));
            GroundLayer("pedestrian", kerb + 0.006f, new Color32(166, 155, 139, 0));
            GroundLayer("park", kerb + 0.012f, new Color32(84, 120, 62, 0));
        }

        void GroundLayer(string layer, float yOffset, Color32 col)
        {
            TriLayer src;
            if (!data.ground.TryGetValue(layer, out src) || src == null || src.v == null || src.i == null)
                return;
            int n = src.v.Length / 2;
            if (n < 3 || src.i.Length < 3)
                return;
            var verts = new Vector3[n];
            var cols = new Color32[n];
            for (int k = 0; k < n; k++)
            {
                float x = src.v[k * 2];
                float z = src.v[k * 2 + 1];
                verts[k] = new Vector3(x, HeightAt(x, z) + yOffset, -z);
                cols[k] = col;
            }
            int triCount = src.i.Length / 3;
            var tris = new int[triCount * 3];
            for (int t = 0; t < triCount; t++)
            {
                int a = src.i[t * 3];
                int b = src.i[t * 3 + 1];
                int c = src.i[t * 3 + 2];
                if (a < 0 || b < 0 || c < 0 || a >= n || b >= n || c >= n)
                {
                    a = 0; b = 0; c = 0;
                }
                else if (Vector3.Cross(verts[b] - verts[a], verts[c] - verts[a]).y < 0f)
                {
                    int tmp = b; b = c; c = tmp;
                }
                tris[t * 3] = a;
                tris[t * 3 + 1] = b;
                tris[t * 3 + 2] = c;
            }
            var mesh = new Mesh();
            mesh.name = "ground_" + layer;
            mesh.indexFormat = n > 65000 ? IndexFormat.UInt32 : IndexFormat.UInt16;
            mesh.vertices = verts;
            mesh.colors32 = cols;
            mesh.triangles = tris;
            mesh.RecalculateNormals();
            mesh.RecalculateBounds();
            TriangleCount += triCount;
            AddObject("ground_" + layer, mesh, cityMat, false, true);
        }

        void BuildKerbsAndQuay()
        {
            float kerb = data.kerb;
            var mb = new MeshBuilder();
            var kerbCol = new Color32(150, 148, 142, 0);
            if (data.curbs != null)
            {
                foreach (float[] ring in data.curbs)
                {
                    if (ring == null)
                        continue;
                    int n = ring.Length / 2;
                    for (int i = 0; i < n; i++)
                    {
                        int j = (i + 1) % n;
                        Strip(mb, ring[i * 2], ring[i * 2 + 1], ring[j * 2], ring[j * 2 + 1], 6f, -0.05f, kerb, false, kerbCol);
                    }
                }
            }
            if (!mb.Empty)
            {
                TriangleCount += mb.tris.Count / 3;
                AddObject("kerbs", mb.ToMesh("kerbs"), cityMat, false, false);
            }

            var quay = new MeshBuilder();
            var quayCol = new Color32(120, 116, 108, 0);
            if (data.quay != null)
            {
                foreach (float[] line in data.quay)
                {
                    if (line == null)
                        continue;
                    int n = line.Length / 2;
                    for (int i = 0; i < n - 1; i++)
                        Strip(quay, line[i * 2], line[i * 2 + 1], line[i * 2 + 2], line[i * 2 + 3], 8f, 0f, kerb, true, quayCol);
                }
            }
            if (!quay.Empty)
            {
                TriangleCount += quay.tris.Count / 3;
                AddObject("quay", quay.ToMesh("quay"), cityMat, false, true);
            }
        }

        /// Vertical two-sided strip along a ground segment, split so it follows the slope.
        void Strip(MeshBuilder mb, float ax, float az, float cx, float cz, float maxStep, float bottom, float top, bool fromSea, Color32 col)
        {
            float dx = cx - ax;
            float dz = cz - az;
            float len = Mathf.Sqrt(dx * dx + dz * dz);
            if (len < 0.02f)
                return;
            int steps = Mathf.Max(1, Mathf.CeilToInt(len / maxStep));
            Vector3 nrm = new Vector3(dz / len, 0f, dx / len);
            for (int s = 0; s < steps; s++)
            {
                float t0 = (float)s / steps;
                float t1 = (float)(s + 1) / steps;
                float x0 = ax + dx * t0, z0 = az + dz * t0;
                float x1 = ax + dx * t1, z1 = az + dz * t1;
                float h0 = HeightAt(x0, z0);
                float h1 = HeightAt(x1, z1);
                float b0 = fromSea ? SeaY - 3f : h0 + bottom;
                float b1 = fromSea ? SeaY - 3f : h1 + bottom;
                Vector3 a0 = new Vector3(x0, b0, -z0);
                Vector3 c0 = new Vector3(x1, b1, -z1);
                Vector3 c1 = new Vector3(x1, h1 + top, -z1);
                Vector3 a1 = new Vector3(x0, h0 + top, -z0);
                mb.Quad(a0, c0, c1, a1, nrm, col);
                mb.Quad(a0, c0, c1, a1, -nrm, col);
            }
        }

        void BuildSea()
        {
            var sea = GameObject.CreatePrimitive(PrimitiveType.Quad);
            sea.name = "Sea";
            sea.transform.SetParent(root, false);
            sea.transform.position = new Vector3(0f, SeaY, 0f);
            sea.transform.rotation = Quaternion.Euler(90f, 0f, 0f);
            sea.transform.localScale = new Vector3(60000f, 60000f, 1f);
            var col = sea.GetComponent<Collider>();
            if (col != null)
                Object.Destroy(col);
            var mr = sea.GetComponent<MeshRenderer>();
            mr.sharedMaterial = waterMat;
            mr.shadowCastingMode = ShadowCastingMode.Off;

            var bed = new GameObject("SeaBed");
            bed.transform.SetParent(root, false);
            bed.transform.position = new Vector3(0f, SeaY - 6.5f, 0f);
            var box = bed.AddComponent<BoxCollider>();
            box.size = new Vector3(8000f, 1f, 8000f);
        }

        // --- Buildings --------------------------------------------------------------

        static readonly string[] KitTypes = { "u_a", "u_b", "u_balcony", "u_bay" };
        static readonly Dictionary<string, Color[]> KitTints = new Dictionary<string, Color[]>
        {
            { "ahsap", new[] { new Color(0.72f, 0.55f, 0.30f), new Color(0.50f, 0.20f, 0.16f), new Color(0.45f, 0.52f, 0.56f), new Color(0.86f, 0.84f, 0.80f),
                new Color(0.40f, 0.28f, 0.20f), new Color(0.36f, 0.45f, 0.36f), new Color(0.82f, 0.68f, 0.36f), new Color(0.62f, 0.40f, 0.30f) } },
            { "tugla", new[] { new Color(0.56f, 0.26f, 0.20f), new Color(0.62f, 0.32f, 0.22f), new Color(0.48f, 0.24f, 0.20f), new Color(0.66f, 0.42f, 0.30f) } },
            { "han", new[] { new Color(0.78f, 0.74f, 0.66f), new Color(0.70f, 0.66f, 0.60f), new Color(0.82f, 0.76f, 0.64f), new Color(0.66f, 0.64f, 0.60f) } },
            { "modern", new[] { new Color(0.90f, 0.90f, 0.88f), new Color(0.28f, 0.29f, 0.31f), new Color(0.78f, 0.74f, 0.68f), new Color(0.55f, 0.57f, 0.58f),
                new Color(0.70f, 0.50f, 0.36f) } },
            { "ofis", new[] { new Color(0.70f, 0.70f, 0.68f), new Color(0.62f, 0.64f, 0.66f), new Color(0.76f, 0.72f, 0.66f) } },
            { "brutal", new[] { new Color(0.66f, 0.65f, 0.62f), new Color(0.60f, 0.60f, 0.58f), new Color(0.70f, 0.67f, 0.62f) } },
        };
        static readonly string[] PoolSmall = { "ahsap", "ahsap", "sivali", "sivali", "tugla", "neoosmanli", "levanten", "ahsap" };
        static readonly string[] PoolCommercial = { "han", "han", "ofis", "modern", "levanten", "artnouveau", "brutal", "apartman80" };
        static readonly string[] PoolTall = { "ofis", "modern", "apartman80", "apartman60", "brutal", "modern", "apartman80" };
        static readonly string[] PoolMid = { "levanten", "levanten", "artnouveau", "apartman60", "apartman60", "apartman80", "apartman80",
            "sivali", "sivali", "neoosmanli", "tugla", "modern", "han", "artnouveau" };

        static float Frac(float v) { return v - Mathf.Floor(v); }

        static string KitStyle(int kindId, int storeys, float area, float seed)
        {
            string[] pool;
            if (storeys <= 3 && area < 170f) pool = PoolSmall;
            else if (kindId == 1) pool = PoolCommercial;
            else if (storeys >= 8) pool = PoolTall;
            else pool = PoolMid;
            return pool[(int)(Frac(seed * 53.17f) * pool.Length) % pool.Length];
        }

        static float KitHash(int i, int j, float seed)
        {
            return Frac(Mathf.Sin(i * 12.9898f + j * 78.233f + seed * 437.58f) * 43758.5453f);
        }

        void BuildBuildings()
        {
            if (data.buildings == null)
                return;
            int count = data.buildings.Count;
            buildingBase = new float[count];
            var pts = new List<Vector2>(64);
            var street = new HashSet<int>();
            bool kitOn = kit != null && kit.HasModules;
            var stoneBase = new Color32(160, 154, 146, Ashlar);
            for (int bi = 0; bi < count; bi++)
            {
                BuildingData bd = data.buildings[bi];
                buildingBase[bi] = 0f;
                if (bd == null || bd.p == null)
                    continue;
                int n = bd.p.Length / 2;
                if (n < 3)
                    continue;
                pts.Clear();
                float hmax = float.MinValue;
                for (int i = 0; i < n; i++)
                {
                    var q = new Vector2(bd.p[i * 2], bd.p[i * 2 + 1]);
                    pts.Add(q);
                    hmax = Mathf.Max(hmax, HeightAt(q.x, q.y));
                }
                // Ground-floor level: the highest ground along the street-facing
                // walls, so a sloping pavement never cuts into the shop fronts.
                street.Clear();
                float baseY = float.MinValue;
                if (bd.f != null)
                {
                    foreach (float e in bd.f)
                    {
                        int ei = (int)e;
                        if (ei >= 0 && ei < n)
                        {
                            street.Add(ei);
                            Vector2 p0 = pts[ei];
                            Vector2 p1 = pts[(ei + 1) % n];
                            baseY = Mathf.Max(baseY, Mathf.Max(HeightAt(p0.x, p0.y), HeightAt(p1.x, p1.y)));
                        }
                    }
                }
                if (baseY == float.MinValue)
                    baseY = hmax;
                buildingBase[bi] = baseY;
                if (bd.hp > 0.5f)
                    continue;   // drawn from its 3D parts

                float signedArea = SignedArea(pts);
                bool flip = signedArea < 0f;
                float area = Mathf.Abs(signedArea);
                string kind = string.IsNullOrEmpty(bd.k) ? "building" : bd.k;
                int kid = kind == "commercial" ? 1 : (kind == "building" ? 0 : 2);
                float seed = bd.s / 997f;
                float height = bd.h > 0.5f ? bd.h : 12f;
                Color tint = Palette[Mathf.Abs((int)(seed * 9973f)) % Palette.Length];
                bool shop = kid == 1 || (kid == 0 && Frac(seed * 31.7f) < 0.62f && height > 6f);
                float body = height;
                if (kind == "galata_tower")
                {
                    body = Mathf.Max(6f, height - 11.5f);
                    tint = new Color(0.74f, 0.69f, 0.60f);
                }
                else if (kind == "mosque")
                {
                    tint = Stone;
                    if (area > 110f)
                        body = Mathf.Max(6f, height * 0.55f);
                }
                else if (kind == "church")
                    tint = new Color(0.76f, 0.72f, 0.65f);
                else if (kind == "utility")
                    tint = new Color(0.62f, 0.62f, 0.60f);
                tint = Color.Lerp(tint, new Color(0.5f, 0.5f, 0.5f), Frac(seed * 7.3f) * 0.18f);

                float eave = Mathf.Max(baseY, hmax - 2f) + body;
                bool ordinary = kid <= 1 && eave - baseY >= 3f;
                string style = "";
                int kitFloors = Mathf.Max(0, Mathf.RoundToInt((eave - baseY - GroundFloorH) / FloorH));
                float kitS = (eave - baseY) / (GroundFloorH + kitFloors * FloorH);
                if (ordinary && kitOn)
                {
                    style = KitStyle(kid, kitFloors + 1, area, seed);
                    if (!kit.Has(style + "__u_a"))
                        style = "";
                    Color[] tl;
                    if (style != "" && KitTints.TryGetValue(style, out tl))
                    {
                        tint = tl[Mathf.Abs((int)(seed * 7919f)) % tl.Length];
                        tint = Color.Lerp(tint, new Color(0.5f, 0.5f, 0.5f), Frac(seed * 7.3f) * 0.1f);
                    }
                }
                bool hip = bd.r == "hip" && bd.ob != null && bd.ob.Length >= 6;
                float parapet = (hip || kind == "galata_tower" || kind == "mosque") ? 0f : 0.9f;
                float top = eave + parapet;
                float rows = 1f + kitFloors;
                float wallH = Mathf.Max(0.1f, eave - baseY);

                Vector2 centre = Vector2.zero;
                for (int i = 0; i < n; i++)
                    centre += pts[i];
                centre /= n;
                MeshBuilder solid = TileFor(GroupSolid, centre, Tile);
                MeshBuilder col = TileFor(GroupCollision, centre, Tile);
                long kitKey = TileKey(0, centre, KitTile);
                Color32 plain = tint;
                plain.a = (kind == "galata_tower" || kind == "mosque" || kind == "church") ? Ashlar : (byte)0;
                Color32 withWin = tint;
                withWin.a = StreetWindows;
                Color32 rearWin = tint;
                rearWin.a = RearWindows;
                Color linearTint = tint.linear;
                bool kitDoor = true;

                for (int i = 0; i < n; i++)
                {
                    Vector2 a = pts[i];
                    Vector2 c = pts[(i + 1) % n];
                    if (flip)
                    {
                        Vector2 tmp = a; a = c; c = tmp;
                    }
                    float dx = c.x - a.x;
                    float dz = c.y - a.y;
                    float len = Mathf.Sqrt(dx * dx + dz * dz);
                    if (len < 0.05f)
                        continue;
                    dx /= len;
                    dz /= len;
                    // outward normal: data (dz, 0, -dx) -> Unity (dz, 0, dx)
                    Vector3 nrm = new Vector3(dz, 0f, dx);
                    float ya = HeightAt(a.x, a.y) - 0.6f;
                    float yc = HeightAt(c.x, c.y) - 0.6f;
                    Vector3 a0 = new Vector3(a.x, ya, -a.y);
                    Vector3 c0 = new Vector3(c.x, yc, -c.y);
                    Vector3 ab = new Vector3(a.x, baseY, -a.y);
                    Vector3 cb = new Vector3(c.x, baseY, -c.y);
                    Vector3 ae = new Vector3(a.x, eave, -a.y);
                    Vector3 ce = new Vector3(c.x, eave, -c.y);
                    Vector3 a1 = new Vector3(a.x, top, -a.y);
                    Vector3 c1 = new Vector3(c.x, top, -c.y);
                    float bays = Mathf.Max(1f, Mathf.Round(len / BayW));
                    bool kitWall = style != "" && street.Contains(i) && len >= 1.9f;
                    col.Quad(a0, c0, c1, a1, nrm, plain);
                    if (parapet > 0f)
                        solid.Quad(ae, ce, c1, a1, nrm, plain);
                    if (kitWall)
                    {
                        // Stone base under the ground floor; between base and eave the
                        // kit modules near the camera, a flat wall 5 cm behind them
                        // for the distance, and a shadow caster behind the recesses.
                        solid.Quad(a0, c0, cb, ab, nrm, stoneBase);
                        Vector3 back = -nrm * 0.05f;
                        TileFor(GroupFar, centre, Tile).Quad(ab + back, cb + back, ce + back, ae + back, nrm, withWin,
                            new Vector2(0f, 0f), new Vector2(bays, 0f), new Vector2(bays, rows), new Vector2(0f, rows));
                        Vector3 ext = new Vector3(dx, 0f, -dz) * 0.35f;
                        back = -nrm * 0.34f;
                        TileFor(GroupShadow, centre, Tile).Quad(ab + back - ext, cb + back + ext, ce + back + ext, ae + back - ext, nrm, plain);
                        KitWall(style, kitKey, a, c, len, baseY, kitS, kitFloors, i, kitDoor, shop, seed, linearTint);
                        kitDoor = false;
                    }
                    else
                    {
                        bool win = ordinary && len >= 1.9f;
                        float va = (ya - baseY) / wallH * rows;
                        float vc = (yc - baseY) / wallH * rows;
                        solid.Quad(a0, c0, ce, ae, nrm, win ? (street.Contains(i) ? withWin : rearWin) : plain,
                            new Vector2(0f, va), new Vector2(bays, vc), new Vector2(bays, rows), new Vector2(0f, rows));
                    }
                }

                // Mouldings that break the extruded-box silhouette: a projecting
                // cornice at the roof line and a ledge over the ground floor
                // (the canopy over shop fronts, a string course elsewhere).
                if (kid <= 1 && body > 6f)
                {
                    Cornice(pts, flip, eave, hip, tint, solid);
                    float gtop = baseY + (style != "" ? GroundFloorH * kitS : FloorH * 1.15f);
                    if (shop)
                        Ledge(pts, flip, gtop - 0.12f, 0.62f, 0.14f, Color.Lerp(new Color(0.62f, 0.61f, 0.58f), tint, 0.25f), solid);
                    else
                        Ledge(pts, flip, gtop + 0.02f, 0.18f, 0.24f, Color.Lerp(tint, new Color(0.9f, 0.88f, 0.84f), 0.3f) * 0.92f, solid);
                }

                if (kind == "galata_tower")
                {
                    FlatRoof(pts, eave, new Color(0.45f, 0.48f, 0.50f), solid, col);
                    GalataRoof(pts, centre, eave, solid);
                }
                else if (hip)
                {
                    HipRoof(pts, bd.ob, eave, seed, solid, col);
                    if (Frac(seed * 29.9f) < 0.6f)
                        HipChimneys(bd.ob, eave, seed, solid);
                }
                else
                {
                    Color roofCol;
                    if (kind == "utility")
                        roofCol = new Color(0.36f, 0.37f, 0.38f);
                    else if (Frac(seed * 53.1f) < 0.6f)
                        roofCol = Color.Lerp(new Color(0.44f, 0.43f, 0.41f), new Color(0.32f, 0.32f, 0.31f), Frac(seed * 11f));
                    else
                        roofCol = new Color(0.24f, 0.24f, 0.25f);
                    FlatRoof(pts, eave, roofCol, solid, col);
                    if (parapet > 0f)
                    {
                        Color32 inner = tint * 0.85f;
                        inner.a = 0;
                        for (int i = 0; i < n; i++)
                        {
                            Vector2 a = pts[i];
                            Vector2 c = pts[(i + 1) % n];
                            if (flip)
                            {
                                Vector2 tmp = a; a = c; c = tmp;
                            }
                            Vector2 d = c - a;
                            if (d.sqrMagnitude < 0.01f)
                                continue;
                            d.Normalize();
                            Vector3 inward = new Vector3(-d.y, 0f, -d.x);
                            solid.Quad(new Vector3(a.x, eave, -a.y), new Vector3(c.x, eave, -c.y),
                                new Vector3(c.x, top, -c.y), new Vector3(a.x, top, -a.y), inward, inner);
                        }
                        float roofY = eave;
                        List<Vector2> roofPoly = pts;
                        if (kid <= 1 && area > 120f && body > 11f && Frac(seed * 61.7f) < 0.35f)
                        {
                            List<Vector2> pent = Penthouse(pts, eave, tint, solid, col);
                            if (pent != null)
                            {
                                roofPoly = pent;
                                roofY = eave + PenthouseH;
                            }
                        }
                        if (area > 60f && Frac(seed * 19.3f) < 0.45f && roofPoly == pts)
                            RoofTank(centre, eave, seed, solid);
                        if (kid <= 1)
                            RoofClutterCount += RoofClutter(roofPoly, roofY, seed, solid);
                    }
                }
                if (kind == "mosque" && area > 110f)
                    Mosque(pts, centre, area, eave, height, solid);
                BuildingCount++;
            }
        }

        static readonly Color32 Lead = new Color32(115, 122, 128, 0);
        static readonly Color32 StoneCol = new Color32(204, 194, 173, 0);
        static readonly Color32 Gold = new Color32(212, 173, 56, 0);

        /// Drum, dome and minarets of a mosque (data-space footprint).
        void Mosque(List<Vector2> pts, Vector2 centroid, float area, float top, float height, MeshBuilder solid)
        {
            int n = pts.Count;
            float inner = float.MaxValue;
            for (int i = 0; i < n; i++)
                inner = Mathf.Min(inner, Vector2.Distance(ClosestOnSegment(centroid, pts[i], pts[(i + 1) % n]), centroid));
            float r = Mathf.Clamp(Mathf.Min(inner * 0.82f, 0.18f * Mathf.Sqrt(area) + 2f), 2.5f, 22f);
            Vector3 c = new Vector3(centroid.x, top, -centroid.y);
            float drum = r * 0.28f;
            solid.Lathe(c, new[] { r * 1.05f, r * 1.02f, r }, new[] { 0f, drum, drum }, 28, StoneCol);
            const int rings = 9;
            var rr = new float[rings + 1];
            var hh = new float[rings + 1];
            for (int k = 0; k <= rings; k++)
            {
                float t = (float)k / rings * Mathf.PI * 0.5f;
                rr[k] = r * Mathf.Cos(t);
                hh[k] = drum + r * Mathf.Sin(t);
            }
            rr[rings] = 0f;
            solid.Lathe(c, rr, hh, 28, Lead);
            solid.Lathe(c + Vector3.up * (drum + r), new[] { 0.16f, 0.22f, 0.05f, 0f }, new[] { 0f, 0.5f, 1.3f, 1.9f }, 8, Gold);
            MosqueCount++;

            int far = 0;
            for (int i = 0; i < n; i++)
            {
                if ((pts[i] - centroid).sqrMagnitude > (pts[far] - centroid).sqrMagnitude)
                    far = i;
            }
            var corners = new List<Vector2> { pts[far] };
            if (area > 700f)
            {
                int opp = far;
                for (int i = 0; i < n; i++)
                {
                    if ((pts[i] - pts[far]).sqrMagnitude > (pts[opp] - pts[far]).sqrMagnitude)
                        opp = i;
                }
                corners.Add(pts[opp]);
            }
            float tall = Mathf.Clamp(height + 14f + Mathf.Sqrt(area) * 0.35f, 18f, 62f);
            foreach (Vector2 corner in corners)
            {
                Vector2 at = corner + (corner - centroid).normalized * 1.2f;
                Minaret(new Vector3(at.x, HeightAt(at.x, at.y) - 0.5f, -at.y), tall, solid);
            }
        }

        void Minaret(Vector3 foot, float tall, MeshBuilder solid)
        {
            float t = Mathf.Round(tall * 0.5f) * 2f;
            float gallery = t * 0.68f;
            // square-ish base, shaft, balcony (serefe), upper shaft, lead cone, finial
            solid.Lathe(foot, new[] { 1.45f, 1.45f, 1.0f, 0.95f, 1.5f, 1.5f, 0.8f, 0.78f, 0.95f },
                new[] { 0f, 3.2f, 4.4f, gallery - 0.5f, gallery, gallery + 0.25f, gallery + 0.25f, t - 6.2f, t - 6.0f }, 14, StoneCol);
            solid.Lathe(foot, new[] { 1.55f, 1.55f }, new[] { gallery + 0.25f, gallery + 1.25f }, 14, StoneCol);
            solid.Lathe(foot, new[] { 0.95f, 0f }, new[] { t - 6.0f, t - 0.8f }, 14, Lead);
            solid.Lathe(foot, new[] { 0.09f, 0.14f, 0.03f, 0f }, new[] { t - 0.9f, t - 0.5f, t + 0.3f, t + 0.7f }, 6, Gold);
            var cg = new GameObject("MinaretCollider");
            cg.transform.SetParent(root, false);
            cg.transform.position = foot + Vector3.up * (t * 0.5f);
            var cap = cg.AddComponent<CapsuleCollider>();
            cap.radius = 1.3f;
            cap.height = t;
            MinaretCount++;
        }

        /// Galata Tower: gallery, cornice, conical lead roof and finial.
        void GalataRoof(List<Vector2> pts, Vector2 centroid, float bodyTop, MeshBuilder solid)
        {
            float r = 0f;
            foreach (Vector2 q in pts)
                r += Vector2.Distance(q, centroid);
            r /= pts.Count;
            Vector3 c = new Vector3(centroid.x, bodyTop, -centroid.y);
            solid.Lathe(c, new[] { r, r + 0.4f, r + 1.1f, r + 1.1f, r }, new[] { -5.9f, -5.5f, -4.9f, -4.75f, -4.75f }, 32, StoneCol);
            solid.Lathe(c, new[] { r + 0.2f, r + 0.2f, r + 0.25f }, new[] { 0f, 0.5f, 0.5f }, 32, StoneCol);
            solid.Lathe(c, new[] { r + 0.25f, 0f }, new[] { 0.5f, 12f }, 32, Lead);
            solid.Lathe(c, new[] { 0.14f, 0.02f, 0f }, new[] { 11.9f, 13.9f, 14f }, 8, Gold);
        }

        public int MosqueCount;
        public int MinaretCount;
        public int BridgeCount;

        // --- Bridges ----------------------------------------------------------------

        static bool OnOtherDeck(Vector2 p, List<BridgeData> bridges, int self)
        {
            for (int li = 0; li < bridges.Count; li++)
            {
                if (li == self || bridges[li] == null || bridges[li].p == null)
                    continue;
                float[] q = bridges[li].p;
                for (int i = 0; i + 3 < q.Length; i += 2)
                {
                    Vector2 s0 = new Vector2(q[i], q[i + 1]);
                    Vector2 s1 = new Vector2(q[i + 2], q[i + 3]);
                    if (Vector2.Distance(ClosestOnSegment(p, s0, s1), p) <= bridges[li].w * 0.5f + 0.8f)
                        return true;
                }
            }
            return false;
        }

        /// Bridge decks over the water (Galata Bridge): deck, side faces,
        /// parapets on outer edges and piers.
        void BuildBridges()
        {
            if (data.bridges == null || data.bridges.Count == 0)
                return;
            var deck = new MeshBuilder();
            var rest = new MeshBuilder();
            var carCol = new Color32(52, 52, 55, 0);
            var walkCol = new Color32(150, 147, 140, 0);
            var concrete = new Color32(143, 143, 140, 0);
            var iron = new Color32(46, 66, 70, 0);
            var carKinds = new HashSet<string> { "primary", "secondary", "tertiary", "residential", "service", "unclassified", "primary_link" };
            for (int li = 0; li < data.bridges.Count; li++)
            {
                BridgeData br = data.bridges[li];
                if (br == null || br.p == null || br.p.Length < 4)
                    continue;
                float w = br.w;
                Color32 top = carKinds.Contains(br.k ?? "") ? carCol : walkCol;
                var dense = new List<Vector2>();
                int np = br.p.Length / 2;
                for (int i = 0; i < np - 1; i++)
                {
                    Vector2 p0 = new Vector2(br.p[i * 2], br.p[i * 2 + 1]);
                    Vector2 p1 = new Vector2(br.p[i * 2 + 2], br.p[i * 2 + 3]);
                    int steps = Mathf.Max(1, Mathf.CeilToInt(Vector2.Distance(p0, p1) / 4f));
                    for (int k = 0; k < steps; k++)
                        dense.Add(Vector2.Lerp(p0, p1, (float)k / steps));
                }
                dense.Add(new Vector2(br.p[np * 2 - 2], br.p[np * 2 - 1]));
                float travelled = 0f;
                for (int i = 0; i < dense.Count - 1; i++)
                {
                    Vector2 a = dense[i];
                    Vector2 c = dense[i + 1];
                    Vector2 d = (c - a).normalized;
                    Vector2 side = new Vector2(-d.y, d.x) * (w * 0.5f);
                    float ya = Mathf.Max(HeightAt(a.x, a.y), 1.5f) + 0.03f;
                    float yc = Mathf.Max(HeightAt(c.x, c.y), 1.5f) + 0.03f;
                    Vector3 al = new Vector3(a.x + side.x, ya, -(a.y + side.y));
                    Vector3 ar = new Vector3(a.x - side.x, ya, -(a.y - side.y));
                    Vector3 cl = new Vector3(c.x + side.x, yc, -(c.y + side.y));
                    Vector3 cr = new Vector3(c.x - side.x, yc, -(c.y - side.y));
                    deck.Quad(al, ar, cr, cl, Vector3.up, top);
                    for (int sg = 0; sg < 2; sg++)
                    {
                        float sgn = sg == 0 ? 1f : -1f;
                        Vector3 e0 = sgn > 0f ? al : ar;
                        Vector3 e1 = sgn > 0f ? cl : cr;
                        Vector3 outward = new Vector3(side.x * sgn, 0f, -side.y * sgn).normalized;
                        Vector3 down = new Vector3(0f, -1.1f, 0f);
                        rest.Quad(e0, e1, e1 + down, e0 + down, outward, concrete);
                        Vector2 probe = (a + c) * 0.5f + side.normalized * sgn * (w * 0.5f + 1f);
                        if (OnOtherDeck(probe, data.bridges, li))
                            continue;
                        Vector3 up = new Vector3(0f, 1f, 0f);
                        rest.Quad(e0, e1, e1 + up, e0 + up, outward, iron);
                        rest.Quad(e0, e1, e1 + up, e0 + up, -outward, iron);
                    }
                    travelled += Vector2.Distance(a, c);
                    if (travelled > 28f && HeightAt(a.x, a.y) <= 1.55f)
                    {
                        travelled = 0f;
                        float pierTop = ya - 1.1f;
                        float pierBottom = -4f;
                        Vector3 along = new Vector3(d.x, 0f, -d.y);
                        Vector3 across = new Vector3(-d.y, 0f, -d.x);
                        rest.Box(new Vector3(a.x, (pierTop + pierBottom) * 0.5f, -a.y), along * 0.8f,
                            Vector3.up * ((pierTop - pierBottom) * 0.5f), across * (w * 0.4f), concrete);
                    }
                }
                BridgeCount++;
            }
            if (!deck.Empty)
            {
                TriangleCount += deck.tris.Count / 3;
                AddObject("bridge_deck", deck.ToMesh("bridge_deck"), cityMat, true, true);
            }
            if (!rest.Empty)
            {
                TriangleCount += rest.tris.Count / 3;
                AddObject("bridge_structure", rest.ToMesh("bridge_structure"), cityMat, true, true);
            }
        }

        /// Kit modules of one street wall (a -> c in data space, already in
        /// outward order). Columns keep one type over the height (window /
        /// balcony / bay window) in a symmetric rhythm picked per wall.
        void KitWall(string style, long kitKey, Vector2 a, Vector2 c, float len, float baseY, float scaleY, int floors,
            int edge, bool door, bool shop, float seed, Color linearTint)
        {
            int bays = Mathf.Max(1, Mathf.RoundToInt(len / BayW));
            float sx = len / (bays * BayW);
            // modules run from c towards a (data space)
            float dirX = (a.x - c.x) / len;
            float dirZ = (a.y - c.y) / len;
            // outward normal in data space: for d = (c - a) / len it is (d.z, 0, -d.x)
            float nx = -dirZ;
            float nz = dirX;
            bool hasBal = kit.Has(style + "__u_balcony");
            bool hasBay = kit.Has(style + "__u_bay");
            float h = Frac(seed * 113f + edge * 0.618f);
            int mode = (int)(h * 5f);
            int mid = (bays - 1) / 2;
            var cols = new int[bays];
            for (int i = 0; i < bays; i++)
            {
                int m = Mathf.Min(i, bays - 1 - i);
                int t;
                switch (mode)
                {
                    case 0: t = m % 2 == 1 ? 1 : 0; break;
                    case 1: t = (m == mid && bays >= 2) ? 2 : 0; break;
                    case 2: t = m == mid ? 3 : (m % 2 == 1 ? 1 : 0); break;
                    case 3: t = (bays < 4 || m > 0) ? 2 : 0; break;
                    default: t = m % 2 == mid % 2 ? 2 : 0; break;
                }
                if (t == 3 && (!hasBay || floors < 1 || sx < 0.8f))
                    t = 2;
                if (t == 2 && !hasBal)
                    t = 0;
                cols[i] = t;
            }
            bool sparse = Frac(h * 3.7f) < 0.3f;
            int doorCol = door ? (int)(Frac(h * 29f) * bays) : -1;
            for (int i = 0; i < bays; i++)
            {
                float off = i * BayW * sx;
                float ox = c.x + dirX * off;
                float oz = c.y + dirZ * off;
                for (int level = 0; level <= floors; level++)
                {
                    string mod;
                    float y = 0f;
                    if (level == 0)
                        mod = i == doorCol ? "g_door" : (shop ? "g_shop" : "g_plain");
                    else
                    {
                        y = (GroundFloorH + (level - 1) * FloorH) * scaleY;
                        int t = cols[i];
                        if (t == 2 && sparse && (level + (int)(h * 7f)) % 2 == 1)
                            t = 0;
                        if (t == 0 && KitHash(i + edge * 31, level, seed) < 0.2f)
                            t = 1;
                        mod = KitTypes[t];
                    }
                    float rnd = KitHash(i * 7 + edge * 131, level * 3 + 1, seed);
                    // Data basis (X = dir * sx, Y = up * scale, Z = outward). The imported
                    // mesh is mirrored in X and the scene in Z, so the Unity columns are
                    // (-M X, M Y, M Z) with M = diag(1, 1, -1).
                    var mtx = new Matrix4x4();
                    mtx.SetColumn(0, new Vector4(-dirX * sx, 0f, dirZ * sx, 0f));
                    mtx.SetColumn(1, new Vector4(0f, scaleY, 0f, 0f));
                    mtx.SetColumn(2, new Vector4(nx, 0f, -nz, 0f));
                    mtx.SetColumn(3, new Vector4(ox, baseY + y, -oz, 1f));
                    kit.Add(kitKey, style + "__" + mod, mtx, new Vector4(linearTint.r, linearTint.g, linearTint.b, rnd));
                    KitModuleCount++;
                }
            }
            KitWallCount++;
        }

        void FlatRoof(List<Vector2> pts, float y, Color colour, MeshBuilder solid, MeshBuilder col)
        {
            Color32 rc = colour;
            rc.a = 0;
            List<int> roof = Triangulator.Triangulate(pts);
            for (int t = 0; t + 2 < roof.Count; t += 3)
            {
                Vector2 p0 = pts[roof[t]];
                Vector2 p1 = pts[roof[t + 1]];
                Vector2 p2 = pts[roof[t + 2]];
                Vector3 v0 = new Vector3(p0.x, y, -p0.y);
                Vector3 v1 = new Vector3(p1.x, y, -p1.y);
                Vector3 v2 = new Vector3(p2.x, y, -p2.y);
                solid.Tri(v0, v1, v2, Vector3.up, rc);
                if (col != null)
                    col.Tri(v0, v1, v2, Vector3.up, rc);
            }
        }

        static Vector2 ClosestOnSegment(Vector2 p, Vector2 s0, Vector2 s1)
        {
            Vector2 d = s1 - s0;
            float l2 = d.sqrMagnitude;
            if (l2 < 1e-8f)
                return s0;
            return s0 + d * Mathf.Clamp01(Vector2.Dot(p - s0, d) / l2);
        }

        /// Tiled hip roof over the footprint's oriented box (ob = centre x, z,
        /// axis x, z, length, width) with a 40 cm overhang.
        void HipRoof(List<Vector2> pts, float[] ob, float eave, float seed, MeshBuilder solid, MeshBuilder col)
        {
            var c = new Vector2(ob[0], ob[1]);
            Vector2 u = new Vector2(ob[2], ob[3]).normalized;
            float L = ob[4];
            float W = ob[5];
            float pitch = 0.48f + 0.14f * Frac(seed * 13f);
            float rise = W * 0.5f * pitch;
            Vector2 r0 = c - u * Mathf.Max(0f, (L - W) * 0.5f);
            Vector2 r1 = c + u * Mathf.Max(0f, (L - W) * 0.5f);
            float ridgeY = eave + rise;
            int n = pts.Count;
            Vector2 cen = Vector2.zero;
            for (int i = 0; i < n; i++)
                cen += pts[i];
            cen /= n;
            var outer = new Vector2[n];
            for (int i = 0; i < n; i++)
            {
                Vector2 prev = pts[(i - 1 + n) % n];
                Vector2 cur = pts[i];
                Vector2 nxt = pts[(i + 1) % n];
                Vector2 e1 = cur - prev;
                Vector2 e2 = nxt - cur;
                Vector2 n1 = new Vector2(e1.y, -e1.x).normalized;
                Vector2 n2 = new Vector2(e2.y, -e2.x).normalized;
                Vector2 bis = (n1 + n2).sqrMagnitude > 1e-6f ? (n1 + n2).normalized : n1;
                if (Vector2.Dot(bis, cur - cen) < 0f)
                    bis = -bis;
                outer[i] = cur + bis * 0.4f;
            }
            Color32 tile = Color.Lerp(new Color(0.62f, 0.30f, 0.20f), new Color(0.50f, 0.34f, 0.27f), Frac(seed * 17f));
            tile.a = RoofTiles;
            var soffit = new Color32(89, 77, 69, 0);
            for (int i = 0; i < n; i++)
            {
                int j = (i + 1) % n;
                Vector2 a = outer[i];
                Vector2 b = outer[j];
                if ((b - a).sqrMagnitude < 0.0025f)
                    continue;
                Vector2 ra = ClosestOnSegment(a, r0, r1);
                Vector2 rb = ClosestOnSegment(b, r0, r1);
                Vector3 A = new Vector3(a.x, eave - 0.15f, -a.y);
                Vector3 B = new Vector3(b.x, eave - 0.15f, -b.y);
                Vector3 RA = new Vector3(ra.x, ridgeY, -ra.y);
                Vector3 RB = new Vector3(rb.x, ridgeY, -rb.y);
                // UV: metres along the eave, metres up the slope
                Vector2 edge = b - a;
                float elen = edge.magnitude;
                Vector2 ed = edge / Mathf.Max(elen, 1e-4f);
                Vector2 slopeDir = new Vector2(-ed.y, ed.x);
                if (Vector2.Dot(slopeDir, cen - a) < 0f)
                    slopeDir = -slopeDir;
                float sa = Vector2.Dot(ra - a, slopeDir);
                float sb = Vector2.Dot(rb - b, slopeDir);
                var uvA = new Vector2(0f, 0f);
                var uvB = new Vector2(elen, 0f);
                var uvRA = new Vector2(Vector2.Dot(ra - a, ed), Mathf.Sqrt(sa * sa + rise * rise));
                var uvRB = new Vector2(elen + Vector2.Dot(rb - b, ed), Mathf.Sqrt(sb * sb + rise * rise));
                solid.Tri(A, B, RB, Vector3.up, tile, uvA, uvB, uvRB);
                col.Tri(A, B, RB, Vector3.up, tile);
                if ((ra - rb).sqrMagnitude > 1e-4f)
                {
                    solid.Tri(A, RB, RA, Vector3.up, tile, uvA, uvRB, uvRA);
                    col.Tri(A, RB, RA, Vector3.up, tile);
                }
                Vector3 pa = new Vector3(pts[i].x, eave - 0.15f, -pts[i].y);
                Vector3 pb = new Vector3(pts[j].x, eave - 0.15f, -pts[j].y);
                solid.Tri(pa, pb, B, Vector3.down, soffit);
                solid.Tri(pa, B, A, Vector3.down, soffit);
            }
        }

        void BuildParts()
        {
            if (data.parts == null)
                return;
            var pts = new List<Vector2>(64);
            foreach (PartData pd in data.parts)
            {
                if (pd == null || pd.p == null)
                    continue;
                int n = pd.p.Length / 2;
                if (n < 3)
                    continue;
                pts.Clear();
                float hmin = float.MaxValue;
                for (int i = 0; i < n; i++)
                {
                    var q = new Vector2(pd.p[i * 2], pd.p[i * 2 + 1]);
                    pts.Add(q);
                    hmin = Mathf.Min(hmin, HeightAt(q.x, q.y));
                }
                float baseY = hmin;
                if (buildingBase != null && pd.pb >= 0 && pd.pb < buildingBase.Length)
                    baseY = buildingBase[(int)pd.pb];
                if (pd.h - pd.h0 < 0.05f)
                    continue;
                Color col = Stone;
                Color parsed;
                if (!string.IsNullOrEmpty(pd.c) && ColorUtility.TryParseHtmlString(pd.c, out parsed))
                    col = parsed;
                bool fromGround = pd.h0 <= 0.01f;
                Extrude(pts, baseY + pd.h0, baseY + pd.h, fromGround ? -0.5f : 0f, fromGround, col, Color.Lerp(col, Color.gray, 0.3f));
            }
        }

        static float SignedArea(List<Vector2> p)
        {
            float a = 0f;
            for (int i = 0; i < p.Count; i++)
            {
                Vector2 u = p[i];
                Vector2 v = p[(i + 1) % p.Count];
                a += u.x * v.y - v.x * u.y;
            }
            return a * 0.5f;
        }

        /// Plain walls from the terrain (or `y0`) up to `y1` and a flat roof (3D parts).
        void Extrude(List<Vector2> pts, float y0, float y1, float sink, bool followGround, Color wallCol, Color roofCol)
        {
            int n = pts.Count;
            Vector2 centre = Vector2.zero;
            for (int i = 0; i < n; i++)
                centre += pts[i];
            centre /= n;
            MeshBuilder solid = TileFor(GroupSolid, centre, Tile);
            MeshBuilder col = TileFor(GroupCollision, centre, Tile);
            float sign = SignedArea(pts) > 0f ? 1f : -1f;
            Color32 plain = wallCol;
            plain.a = 0;
            for (int i = 0; i < n; i++)
            {
                Vector2 a = pts[i];
                Vector2 c = pts[(i + 1) % n];
                float dx = c.x - a.x;
                float dz = c.y - a.y;
                float len = Mathf.Sqrt(dx * dx + dz * dz);
                if (len < 0.02f)
                    continue;
                Vector3 nrm = new Vector3(dz / len * sign, 0f, dx / len * sign);
                float ba = followGround ? Mathf.Min(y0, HeightAt(a.x, a.y)) + sink : y0;
                float bc = followGround ? Mathf.Min(y0, HeightAt(c.x, c.y)) + sink : y0;
                Vector3 a0 = new Vector3(a.x, ba, -a.y);
                Vector3 c0 = new Vector3(c.x, bc, -c.y);
                Vector3 c1 = new Vector3(c.x, y1, -c.y);
                Vector3 a1 = new Vector3(a.x, y1, -a.y);
                solid.Quad(a0, c0, c1, a1, nrm, plain);
                col.Quad(a0, c0, c1, a1, nrm, plain);
            }
            FlatRoof(pts, y1, roofCol, solid, col);
        }

        // vertex alpha selects the surface type in CityLit.shader
        const byte StreetWindows = 255; // window grid with shop fronts on the ground floor
        const byte RearWindows = 216;   // window grid, no shop fronts
        const byte RoofTiles = 128;     // clay tiles, UV in metres
        const byte Ashlar = 40;         // coursed stone

        const int GroupSolid = 0;       // drawn, casts shadows
        const int GroupFar = 1;         // flat street walls behind the kit modules
        const int GroupShadow = 2;      // shadow casters behind the kit recesses
        const int GroupCollision = 3;   // collider only
        const float KitTile = 100f;

        static long TileKey(int group, Vector2 p, float size)
        {
            long tx = Mathf.FloorToInt(p.x / size) + 100000;
            long tz = Mathf.FloorToInt(p.y / size) + 100000;
            return ((long)group << 48) | (tx << 24) | tz;
        }

        MeshBuilder TileFor(int group, Vector2 p, float size)
        {
            long key = TileKey(group, p, size);
            MeshBuilder mb;
            if (!tiles.TryGetValue(key, out mb))
            {
                mb = new MeshBuilder();
                tiles[key] = mb;
            }
            return mb;
        }

        void FlushTiles()
        {
            int k = 0;
            foreach (KeyValuePair<long, MeshBuilder> kv in tiles)
            {
                if (kv.Value.Empty)
                    continue;
                int group = (int)(kv.Key >> 48);
                Mesh mesh = kv.Value.ToMesh("buildings_" + group + "_" + k);
                var go = new GameObject(mesh.name);
                go.transform.SetParent(root, false);
                go.isStatic = true;
                if (group == GroupCollision)
                {
                    go.AddComponent<MeshCollider>().sharedMesh = mesh;
                }
                else
                {
                    TriangleCount += kv.Value.tris.Count / 3;
                    go.AddComponent<MeshFilter>().sharedMesh = mesh;
                    var mr = go.AddComponent<MeshRenderer>();
                    mr.sharedMaterial = cityMat;
                    mr.receiveShadows = true;
                    mr.shadowCastingMode = group == GroupSolid ? ShadowCastingMode.On
                        : (group == GroupShadow ? ShadowCastingMode.ShadowsOnly : ShadowCastingMode.Off);
                }
                k++;
            }
            tiles.Clear();
            if (kit != null)
                kit.Finish();
        }

        void AddObject(string name, Mesh mesh, Material mat, bool castShadows, bool collide)
        {
            var go = new GameObject(name);
            go.transform.SetParent(root, false);
            go.isStatic = true;
            go.AddComponent<MeshFilter>().sharedMesh = mesh;
            var mr = go.AddComponent<MeshRenderer>();
            mr.sharedMaterial = mat;
            mr.shadowCastingMode = castShadows ? ShadowCastingMode.On : ShadowCastingMode.Off;
            mr.receiveShadows = true;
            if (collide)
                go.AddComponent<MeshCollider>().sharedMesh = mesh;
        }
    }
}
