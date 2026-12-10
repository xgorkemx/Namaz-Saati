using System.Collections.Generic;
using UnityEngine;
using UnityEngine.Rendering;

namespace PortSolano
{
    /// Triangle soup accumulator with vertex colours and one UV set.
    public class MeshBuilder
    {
        public readonly List<Vector3> verts = new List<Vector3>();
        public readonly List<Color32> cols = new List<Color32>();
        public readonly List<Vector2> uvs = new List<Vector2>();
        public readonly List<int> tris = new List<int>();

        public bool Empty { get { return tris.Count == 0; } }

        /// Adds a triangle whose front side faces `facing`.
        public void Tri(Vector3 a, Vector3 b, Vector3 c, Vector3 facing, Color32 col, Vector2 ua, Vector2 ub, Vector2 uc)
        {
            if (Vector3.Dot(Vector3.Cross(b - a, c - a), facing) < 0f)
            {
                Vector3 tp = b; b = c; c = tp;
                Vector2 tu = ub; ub = uc; uc = tu;
            }
            int k = verts.Count;
            verts.Add(a); verts.Add(b); verts.Add(c);
            cols.Add(col); cols.Add(col); cols.Add(col);
            uvs.Add(ua); uvs.Add(ub); uvs.Add(uc);
            tris.Add(k); tris.Add(k + 1); tris.Add(k + 2);
        }

        public void Tri(Vector3 a, Vector3 b, Vector3 c, Vector3 facing, Color32 col)
        {
            Tri(a, b, c, facing, col, Vector2.zero, Vector2.zero, Vector2.zero);
        }

        /// Quad a0-c0-c1-a1 (bottom start, bottom end, top end, top start).
        public void Quad(Vector3 a0, Vector3 c0, Vector3 c1, Vector3 a1, Vector3 facing, Color32 col,
            Vector2 ua0, Vector2 uc0, Vector2 uc1, Vector2 ua1)
        {
            Tri(a0, c0, c1, facing, col, ua0, uc0, uc1);
            Tri(a0, c1, a1, facing, col, ua0, uc1, ua1);
        }

        public void Quad(Vector3 a0, Vector3 c0, Vector3 c1, Vector3 a1, Vector3 facing, Color32 col)
        {
            Tri(a0, c0, c1, facing, col);
            Tri(a0, c1, a1, facing, col);
        }

        /// Surface of revolution around a vertical axis through `centre`.
        /// The profile (radius, height above centre) runs from bottom to top
        /// along the outside of the shape.
        public void Lathe(Vector3 centre, float[] radius, float[] height, int segments, Color32 col)
        {
            for (int k = 0; k + 1 < radius.Length; k++)
            {
                float r0 = radius[k], r1 = radius[k + 1];
                float y0 = height[k], y1 = height[k + 1];
                float dr = r1 - r0, dy = y1 - y0;
                if (Mathf.Abs(dr) < 1e-5f && Mathf.Abs(dy) < 1e-5f)
                    continue;
                for (int i = 0; i < segments; i++)
                {
                    float a0 = (float)i / segments * Mathf.PI * 2f;
                    float a1 = (float)(i + 1) / segments * Mathf.PI * 2f;
                    Vector3 d0 = new Vector3(Mathf.Cos(a0), 0f, Mathf.Sin(a0));
                    Vector3 d1 = new Vector3(Mathf.Cos(a1), 0f, Mathf.Sin(a1));
                    Vector3 facing = (d0 + d1) * (0.5f * dy) + Vector3.up * (-dr);
                    Vector3 p00 = centre + d0 * r0 + Vector3.up * y0;
                    Vector3 p10 = centre + d1 * r0 + Vector3.up * y0;
                    Vector3 p11 = centre + d1 * r1 + Vector3.up * y1;
                    Vector3 p01 = centre + d0 * r1 + Vector3.up * y1;
                    if (r1 > 1e-4f)
                        Tri(p00, p10, p11, facing, col);
                    if (r0 > 1e-4f || r1 > 1e-4f)
                    {
                        if (r1 > 1e-4f)
                            Tri(p00, p11, p01, facing, col);
                        else
                            Tri(p00, p10, p01, facing, col);
                    }
                }
            }
        }

        /// Axis-aligned-in-its-own-frame box: centre, half extents along right/up/forward.
        public void Box(Vector3 centre, Vector3 right, Vector3 up, Vector3 forward, Color32 col)
        {
            Vector3[] n = { right, -right, up, -up, forward, -forward };
            Vector3[] u = { forward, forward, right, right, right, right };
            Vector3[] v = { up, up, forward, forward, up, up };
            for (int f = 0; f < 6; f++)
            {
                Vector3 c = centre + n[f];
                Quad(c - u[f] - v[f], c + u[f] - v[f], c + u[f] + v[f], c - u[f] + v[f], n[f], col);
            }
        }

        public Mesh ToMesh(string name)
        {
            var m = new Mesh();
            m.name = name;
            m.indexFormat = verts.Count > 65000 ? IndexFormat.UInt32 : IndexFormat.UInt16;
            m.SetVertices(verts);
            m.SetColors(cols);
            m.SetUVs(0, uvs);
            m.SetTriangles(tris, 0);
            m.RecalculateNormals();
            m.RecalculateBounds();
            return m;
        }
    }

    public static class Triangulator
    {
        static float Cross(Vector2 a, Vector2 b) { return a.x * b.y - a.y * b.x; }

        static bool InTriangle(Vector2 p, Vector2 a, Vector2 b, Vector2 c)
        {
            float d1 = Cross(b - a, p - a);
            float d2 = Cross(c - b, p - b);
            float d3 = Cross(a - c, p - c);
            return d1 >= 0f && d2 >= 0f && d3 >= 0f;
        }

        /// Ear clipping of a simple polygon; returns indices into `p`.
        public static List<int> Triangulate(IList<Vector2> p)
        {
            int n = p.Count;
            var result = new List<int>(Mathf.Max(0, (n - 2) * 3));
            if (n < 3)
                return result;
            float area = 0f;
            for (int i = 0; i < n; i++)
            {
                Vector2 a = p[i];
                Vector2 b = p[(i + 1) % n];
                area += a.x * b.y - b.x * a.y;
            }
            var idx = new List<int>(n);
            if (area > 0f)
                for (int i = 0; i < n; i++) idx.Add(i);
            else
                for (int i = n - 1; i >= 0; i--) idx.Add(i);

            int guard = n * n + 16;
            while (idx.Count > 3 && guard-- > 0)
            {
                bool cut = false;
                int m = idx.Count;
                for (int i = 0; i < m; i++)
                {
                    int i0 = idx[(i + m - 1) % m];
                    int i1 = idx[i];
                    int i2 = idx[(i + 1) % m];
                    Vector2 a = p[i0];
                    Vector2 b = p[i1];
                    Vector2 c = p[i2];
                    float cr = Cross(b - a, c - b);
                    if (Mathf.Abs(cr) <= 1e-7f)
                    {
                        idx.RemoveAt(i);    // collinear point
                        cut = true;
                        break;
                    }
                    if (cr < 0f)
                        continue;           // reflex corner
                    bool blocked = false;
                    for (int j = 0; j < m; j++)
                    {
                        int k = idx[j];
                        if (k == i0 || k == i1 || k == i2)
                            continue;
                        if (InTriangle(p[k], a, b, c))
                        {
                            blocked = true;
                            break;
                        }
                    }
                    if (blocked)
                        continue;
                    result.Add(i0); result.Add(i1); result.Add(i2);
                    idx.RemoveAt(i);
                    cut = true;
                    break;
                }
                if (!cut)
                    break;                  // degenerate outline: fan the rest
            }
            for (int i = 1; i < idx.Count - 1; i++)
            {
                result.Add(idx[0]); result.Add(idx[i]); result.Add(idx[i + 1]);
            }
            return result;
        }
    }
}
