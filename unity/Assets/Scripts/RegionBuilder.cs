using System.Collections.Generic;
using UnityEngine;
using UnityEngine.Rendering;

namespace PortSolano
{
    /// Builds one OSM region (ground, kerbs, quay, sea, buildings) from its
    /// JSON data. Phase U0: buildings are extruded footprints with a window
    /// grid drawn by the shader; the 3D facade kit comes in a later phase.
    public class RegionBuilder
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

        public RegionBuilder(RegionData data, Material cityMat, Material waterMat, Transform root)
        {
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
            GroundLayer("pavement", kerb, new Color32(158, 156, 150, 0));
            GroundLayer("pedestrian", kerb + 0.006f, new Color32(184, 171, 153, 0));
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

        void BuildBuildings()
        {
            if (data.buildings == null)
                return;
            int count = data.buildings.Count;
            buildingBase = new float[count];
            var pts = new List<Vector2>(64);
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
                float hmin = float.MaxValue;
                float hmax = float.MinValue;
                for (int i = 0; i < n; i++)
                {
                    var q = new Vector2(bd.p[i * 2], bd.p[i * 2 + 1]);
                    pts.Add(q);
                    float hh = HeightAt(q.x, q.y);
                    hmin = Mathf.Min(hmin, hh);
                    hmax = Mathf.Max(hmax, hh);
                }
                // Ground-floor level: the highest ground along the street-facing
                // walls, so a sloping pavement never cuts into the shop fronts.
                float baseY = float.MinValue;
                if (bd.f != null)
                {
                    foreach (float e in bd.f)
                    {
                        int ei = (int)e;
                        if (ei >= 0 && ei < n)
                        {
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

                float area = Mathf.Abs(SignedArea(pts));
                string kind = string.IsNullOrEmpty(bd.k) ? "building" : bd.k;
                float seed = bd.s / 997f;
                float height = bd.h > 0.5f ? bd.h : 12f;
                Color tint = Palette[Mathf.Abs((int)(seed * 9973f)) % Palette.Length];
                float body = height;
                bool windows = kind == "building" || kind == "commercial";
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
                tint = Color.Lerp(tint, new Color(0.5f, 0.5f, 0.5f), Mathf.Repeat(seed * 7.3f, 1f) * 0.18f);

                float eave = Mathf.Max(baseY, hmax - 2f) + body;
                if (eave - baseY < 3f)
                    windows = false;
                Color roof = bd.r == "hip" ? new Color(0.62f, 0.33f, 0.25f) : new Color(0.40f, 0.40f, 0.41f);
                roof = Color.Lerp(roof, tint, 0.15f);
                Extrude(pts, baseY, eave, -0.5f, true, tint, roof, windows);
                BuildingCount++;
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
                Extrude(pts, baseY + pd.h0, baseY + pd.h, fromGround ? -0.5f : 0f, fromGround, col, Color.Lerp(col, Color.gray, 0.3f), false);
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

        /// Walls from the terrain (or `y0`) up to `y1` and a flat roof.
        /// `pts` are data XZ positions; the wall UVs give bays and floors.
        void Extrude(List<Vector2> pts, float y0, float y1, float sink, bool followGround, Color wallCol, Color roofCol, bool windows)
        {
            int n = pts.Count;
            Vector2 centre = Vector2.zero;
            for (int i = 0; i < n; i++)
                centre += pts[i];
            centre /= n;
            MeshBuilder mb = TileFor(centre);
            float wallH = Mathf.Max(0.1f, y1 - y0);
            int upper = Mathf.Max(0, Mathf.RoundToInt((wallH - GroundFloorH) / FloorH));
            float rows = 1f + upper;
            // Data XZ is mirrored into Unity (z -> -z): a positive data area is
            // clockwise seen from above in Unity.
            float sign = SignedArea(pts) > 0f ? 1f : -1f;
            Color32 plain = wallCol;
            plain.a = 0;
            Color32 withWin = wallCol;
            withWin.a = 255;
            for (int i = 0; i < n; i++)
            {
                Vector2 a = pts[i];
                Vector2 c = pts[(i + 1) % n];
                float dx = c.x - a.x;
                float dz = c.y - a.y;
                float len = Mathf.Sqrt(dx * dx + dz * dz);
                if (len < 0.02f)
                    continue;
                // outward normal in Unity space
                Vector3 nrm = new Vector3(dz / len * sign, 0f, dx / len * sign);
                float ba = followGround ? Mathf.Min(y0, HeightAt(a.x, a.y)) + sink : y0;
                float bc = followGround ? Mathf.Min(y0, HeightAt(c.x, c.y)) + sink : y0;
                bool win = windows && len >= 1.9f;
                float bays = Mathf.Max(1f, Mathf.Round(len / BayW));
                Vector3 a0 = new Vector3(a.x, ba, -a.y);
                Vector3 c0 = new Vector3(c.x, bc, -c.y);
                Vector3 c1 = new Vector3(c.x, y1, -c.y);
                Vector3 a1 = new Vector3(a.x, y1, -a.y);
                float va = (ba - y0) / wallH * rows;
                float vc = (bc - y0) / wallH * rows;
                mb.Quad(a0, c0, c1, a1, nrm, win ? withWin : plain,
                    new Vector2(0f, va), new Vector2(bays, vc), new Vector2(bays, rows), new Vector2(0f, rows));
            }
            Color32 rc = roofCol;
            rc.a = 0;
            List<int> roof = Triangulator.Triangulate(pts);
            for (int t = 0; t + 2 < roof.Count; t += 3)
            {
                Vector2 p0 = pts[roof[t]];
                Vector2 p1 = pts[roof[t + 1]];
                Vector2 p2 = pts[roof[t + 2]];
                mb.Tri(new Vector3(p0.x, y1, -p0.y), new Vector3(p1.x, y1, -p1.y), new Vector3(p2.x, y1, -p2.y), Vector3.up, rc);
            }
        }

        MeshBuilder TileFor(Vector2 p)
        {
            int tx = Mathf.FloorToInt(p.x / Tile);
            int tz = Mathf.FloorToInt(p.y / Tile);
            long key = ((long)tx << 32) ^ (uint)tz;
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
                TriangleCount += kv.Value.tris.Count / 3;
                AddObject("buildings_" + k, kv.Value.ToMesh("buildings_" + k), cityMat, true, true);
                k++;
            }
            tiles.Clear();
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
