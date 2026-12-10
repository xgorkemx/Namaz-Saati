using System.Collections.Generic;
using UnityEngine;

namespace PortSolano
{
    /// Mouldings, roof storeys and rooftop clutter that break the extruded-box
    /// look of the footprints. All 2D points are in data space (x, z); V()
    /// converts to Unity (x, y, -z).
    public partial class RegionBuilder
    {
        public int CorniceCount;
        public int PenthouseCount;
        public int RoofClutterCount;
        public int RoofTankCount;
        public int ChimneyCount;

        const float PenthouseH = 3.4f;

        static Vector3 V(Vector2 p, float y) { return new Vector3(p.x, y, -p.y); }
        static Vector3 D(float x, float y, float z) { return new Vector3(x, y, -z); }

        static Color32 Opaque(Color c)
        {
            Color32 r = c;
            r.a = 0;
            return r;
        }

        /// Footprint pushed out by `dist` (mitred corners), same vertex order.
        static Vector2[] Outline(List<Vector2> pts, bool flip, float dist)
        {
            int n = pts.Count;
            float sg = flip ? -1f : 1f;
            var o = new Vector2[n];
            for (int i = 0; i < n; i++)
            {
                Vector2 cur = pts[i];
                Vector2 e1 = cur - pts[(i - 1 + n) % n];
                Vector2 e2 = pts[(i + 1) % n] - cur;
                Vector2 n1 = new Vector2(e1.y, -e1.x).normalized * sg;
                Vector2 n2 = new Vector2(e2.y, -e2.x).normalized * sg;
                Vector2 m = n1 + n2;
                if (m.sqrMagnitude < 1e-6f)
                    m = n1;
                m.Normalize();
                o[i] = cur + m * dist / Mathf.Max(0.5f, Vector2.Dot(m, n1));
            }
            return o;
        }

        static bool Inside(List<Vector2> poly, Vector2 p)
        {
            bool inside = false;
            int n = poly.Count;
            for (int i = 0, j = n - 1; i < n; j = i++)
            {
                Vector2 a = poly[i];
                Vector2 b = poly[j];
                if ((a.y > p.y) != (b.y > p.y) && p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x)
                    inside = !inside;
            }
            return inside;
        }

        /// Footprint pulled in by `dist`; null when the result is not a clean
        /// simple polygon of at least `minArea` (narrow or very irregular plans).
        static List<Vector2> Inset(List<Vector2> pts, float dist, float minArea)
        {
            int n = pts.Count;
            if (n < 3 || n > 80)
                return null;
            float a0 = SignedArea(pts);
            var q = new List<Vector2>(Outline(pts, a0 < 0f, -dist));
            float a1 = SignedArea(q);
            if (a0 * a1 <= 0f || Mathf.Abs(a1) < minArea)
                return null;
            float need = dist * 0.7f;
            for (int i = 0; i < n; i++)
            {
                if (!Inside(pts, q[i]))
                    return null;
                Vector2 e0 = pts[(i + 1) % n] - pts[i];
                Vector2 e1 = q[(i + 1) % n] - q[i];
                if (e0.sqrMagnitude > 0.01f && Vector2.Dot(e0, e1) <= 0f)
                    return null;
                for (int k = 0; k < n; k++)
                {
                    Vector2 c = ClosestOnSegment(q[i], pts[k], pts[(k + 1) % n]);
                    if ((c - q[i]).sqrMagnitude < need * need)
                        return null;
                }
            }
            return q;
        }

        /// Profiled cornice at the roof line: bed moulding, corona (soffit and
        /// face) and a weathered top sloping back to the wall.
        void Cornice(List<Vector2> pts, bool flip, float eave, bool hip, Color tint, MeshBuilder mb)
        {
            float proj = hip ? 0.26f : 0.42f;
            float yBed = eave - (hip ? 0.78f : 0.72f);
            float y0 = eave - (hip ? 0.62f : 0.55f);
            float y1 = eave - (hip ? 0.30f : 0.18f);
            Vector2[] bed = Outline(pts, flip, proj * 0.4f);
            Vector2[] outer = Outline(pts, flip, proj);
            Color colour = Color.Lerp(tint, new Color(0.93f, 0.91f, 0.86f), 0.45f);
            Color32 col = Opaque(colour);
            Color32 shade = Opaque(colour * 0.82f);
            float sg = flip ? -1f : 1f;
            int n = pts.Count;
            for (int i = 0; i < n; i++)
            {
                int j = (i + 1) % n;
                Vector2 a = pts[i];
                Vector2 c = pts[j];
                Vector2 e = c - a;
                if (e.sqrMagnitude < 0.25f)
                    continue;
                Vector2 on = new Vector2(e.y, -e.x).normalized * sg;
                Vector3 nrm = new Vector3(on.x, 0f, -on.y);
                mb.Quad(V(a, yBed), V(c, yBed), V(bed[j], y0), V(bed[i], y0), nrm - Vector3.up * 0.5f, shade);
                mb.Quad(V(bed[i], y0), V(bed[j], y0), V(outer[j], y0), V(outer[i], y0), Vector3.down, shade);
                mb.Quad(V(outer[i], y0), V(outer[j], y0), V(outer[j], y1), V(outer[i], y1), nrm, col);
                mb.Quad(V(outer[i], y1), V(outer[j], y1), V(c, y1 + 0.12f), V(a, y1 + 0.12f), nrm * 0.12f + Vector3.up * proj, col);
            }
            CorniceCount++;
        }

        /// Ledge over the ground floor: the canopy above shop fronts or a string course.
        void Ledge(List<Vector2> pts, bool flip, float y, float depth, float thick, Color colour, MeshBuilder mb)
        {
            Vector2[] outer = Outline(pts, flip, depth);
            Color32 face = Opaque(colour);
            Color32 under = Opaque(colour * 0.8f);
            Color32 topCol = Opaque(colour * 0.9f);
            float sg = flip ? -1f : 1f;
            float y1 = y + thick;
            int n = pts.Count;
            for (int i = 0; i < n; i++)
            {
                int j = (i + 1) % n;
                Vector2 a = pts[i];
                Vector2 c = pts[j];
                Vector2 e = c - a;
                if (e.sqrMagnitude < 0.04f)
                    continue;
                // uphill walls bury the ledge: skip where the street is above it
                if (Mathf.Min(HeightAt(a.x, a.y), HeightAt(c.x, c.y)) > y - 2.6f)
                    continue;
                Vector2 on = new Vector2(e.y, -e.x).normalized * sg;
                Vector3 nrm = new Vector3(on.x, 0f, -on.y);
                mb.Quad(V(a, y), V(c, y), V(outer[j], y), V(outer[i], y), Vector3.down, under);
                mb.Quad(V(outer[i], y), V(outer[j], y), V(outer[j], y1), V(outer[i], y1), nrm, face);
                mb.Quad(V(outer[i], y1), V(outer[j], y1), V(c, y1 + 0.03f), V(a, y1 + 0.03f), Vector3.up, topCol);
            }
        }

        /// Set-back roof storey (çatı katı) on a flat roof. Returns its footprint.
        List<Vector2> Penthouse(List<Vector2> pts, float eave, Color tint, MeshBuilder solid, MeshBuilder col)
        {
            List<Vector2> q = Inset(pts, 2.0f, 40f);
            if (q == null)
                return null;
            bool qflip = SignedArea(q) < 0f;
            float top = eave + PenthouseH;
            Color32 wall = Color.Lerp(tint, new Color(0.92f, 0.90f, 0.86f), 0.25f);
            wall.a = RearWindows;
            int n = q.Count;
            for (int i = 0; i < n; i++)
            {
                Vector2 a = q[i];
                Vector2 c = q[(i + 1) % n];
                if (qflip)
                {
                    Vector2 tmp = a; a = c; c = tmp;
                }
                Vector2 d = c - a;
                float len = d.magnitude;
                if (len < 0.05f)
                    continue;
                d /= len;
                Vector3 nrm = new Vector3(d.y, 0f, d.x);
                float bays = Mathf.Max(1f, Mathf.Round(len / BayW));
                // v 1..2: one row of upper-floor windows
                solid.Quad(V(a, eave), V(c, eave), V(c, top), V(a, top), nrm, wall,
                    new Vector2(0f, 1f), new Vector2(bays, 1f), new Vector2(bays, 2f), new Vector2(0f, 2f));
                col.Quad(V(a, eave), V(c, eave), V(c, top), V(a, top), nrm, wall);
            }
            FlatRoof(q, top, new Color(0.40f, 0.39f, 0.37f), solid, col);
            // slab edge projecting over the penthouse walls
            Vector2[] rim = Outline(q, qflip, 0.3f);
            Color32 slab = Opaque(new Color(0.72f, 0.71f, 0.68f));
            float sg = qflip ? -1f : 1f;
            for (int i = 0; i < n; i++)
            {
                int j = (i + 1) % n;
                Vector2 e = q[j] - q[i];
                if (e.sqrMagnitude < 0.04f)
                    continue;
                Vector2 on = new Vector2(e.y, -e.x).normalized * sg;
                Vector3 nrm = new Vector3(on.x, 0f, -on.y);
                mb_Slab(solid, q[i], q[j], rim[i], rim[j], top - 0.02f, top + 0.16f, nrm, slab);
            }
            PenthouseCount++;
            return q;
        }

        static void mb_Slab(MeshBuilder mb, Vector2 a, Vector2 c, Vector2 oa, Vector2 oc, float y0, float y1, Vector3 nrm, Color32 col)
        {
            mb.Quad(V(a, y0), V(c, y0), V(oc, y0), V(oa, y0), Vector3.down, col);
            mb.Quad(V(oa, y0), V(oc, y0), V(oc, y1), V(oa, y1), nrm, col);
            mb.Quad(V(oa, y1), V(oc, y1), V(c, y1), V(a, y1), Vector3.up, col);
        }

        /// Istanbul roofscape: satellite dishes (all aimed the same way), solar
        /// water heaters facing south, chimneys and TV aerials.
        int RoofClutter(List<Vector2> poly, float y, float seed, MeshBuilder mb)
        {
            List<Vector2> q = Inset(poly, 1.1f, 4f);
            if (q == null)
                return 0;
            Vector2 lo = q[0], hi = q[0];
            foreach (Vector2 p in q)
            {
                lo = Vector2.Min(lo, p);
                hi = Vector2.Max(hi, p);
            }
            var items = new List<int>(5);
            if (Frac(seed * 7.77f) < 0.65f)
            {
                items.Add(0);
                if (Frac(seed * 3.3f) < 0.5f)
                    items.Add(0);
            }
            if (Frac(seed * 5.51f) < 0.4f)
                items.Add(1);
            if (Frac(seed * 9.13f) < 0.5f)
                items.Add(2);
            if (Frac(seed * 2.71f) < 0.3f)
                items.Add(3);
            var used = new List<Vector2>(5);
            int placed = 0;
            float h = seed;
            foreach (int item in items)
            {
                for (int attempt = 0; attempt < 6; attempt++)
                {
                    h = Frac(h * 97.31f + 0.1234f);
                    float h2 = Frac(h * 31.7f + 0.37f);
                    var p = new Vector2(Mathf.Lerp(lo.x, hi.x, h), Mathf.Lerp(lo.y, hi.y, h2));
                    if (!Inside(q, p))
                        continue;
                    bool clear = true;
                    foreach (Vector2 o in used)
                    {
                        if ((o - p).sqrMagnitude < 1.6f * 1.6f)
                        {
                            clear = false;
                            break;
                        }
                    }
                    if (!clear)
                        continue;
                    used.Add(p);
                    Vector3 foot = V(p, y);
                    if (item == 0)
                        SatDish(mb, foot, 0.32f + 0.18f * h2);
                    else if (item == 1)
                        SolarHeater(mb, foot);
                    else if (item == 2)
                        Chimney(mb, foot, 1.0f + h2, h);
                    else
                        Aerial(mb, foot, h2);
                    placed++;
                    break;
                }
            }
            return placed;
        }

        static void Post(MeshBuilder mb, Vector3 foot, float half, float tall, Color32 col)
        {
            mb.Box(foot + Vector3.up * (tall * 0.5f), Vector3.right * half, Vector3.up * (tall * 0.5f), Vector3.forward * half, col);
        }

        static void SatDish(MeshBuilder mb, Vector3 foot, float r)
        {
            Post(mb, foot, 0.03f, 0.9f, Opaque(new Color(0.30f, 0.30f, 0.32f)));
            float az = 20f * Mathf.Deg2Rad;
            float el = 40f * Mathf.Deg2Rad;
            Vector3 dir = D(Mathf.Sin(az) * Mathf.Cos(el), Mathf.Sin(el), Mathf.Cos(az) * Mathf.Cos(el));
            Vector3 right = Vector3.Cross(dir, Vector3.up).normalized;
            Vector3 up = Vector3.Cross(right, dir).normalized;
            Vector3 c = foot + Vector3.up * 0.95f + dir * 0.05f;
            Vector3 apex = c - dir * (r * 0.28f);
            Color32 front = Opaque(new Color(0.82f, 0.82f, 0.80f));
            Color32 back = Opaque(new Color(0.70f, 0.70f, 0.68f));
            const int seg = 10;
            for (int i = 0; i < seg; i++)
            {
                float t0 = Mathf.PI * 2f * i / seg;
                float t1 = Mathf.PI * 2f * (i + 1) / seg;
                Vector3 p0 = c + (right * Mathf.Cos(t0) + up * Mathf.Sin(t0)) * r;
                Vector3 p1 = c + (right * Mathf.Cos(t1) + up * Mathf.Sin(t1)) * r;
                mb.Tri(apex, p0, p1, dir, front);
                mb.Tri(apex, p0, p1, -dir, back);
            }
            mb.Box(c + dir * (r * 0.45f), dir * (r * 0.45f), right * 0.015f, up * 0.015f, Opaque(new Color(0.2f, 0.2f, 0.22f)));
        }

        static void SolarHeater(MeshBuilder mb, Vector3 foot)
        {
            // collector tilted 40 degrees towards the south (data +z), tank along its top edge
            float tilt = 40f * Mathf.Deg2Rad;
            Vector3 slope = D(0f, Mathf.Sin(tilt), -Mathf.Cos(tilt));
            Vector3 nrm = D(0f, Mathf.Cos(tilt), Mathf.Sin(tilt));
            Vector3 c = foot + Vector3.up * 0.15f + slope * 0.95f;
            mb.Box(c, Vector3.right, slope * 0.95f, nrm * 0.04f, Opaque(new Color(0.06f, 0.08f, 0.14f)));
            Color32 frame = Opaque(new Color(0.55f, 0.56f, 0.58f));
            Vector3 top = foot + Vector3.up * 0.15f + slope * 1.9f;
            for (int k = -1; k <= 1; k += 2)
            {
                float legH = top.y - foot.y;
                mb.Box(new Vector3(top.x + k * 0.9f, foot.y + legH * 0.5f, top.z), Vector3.right * 0.025f, Vector3.up * (legH * 0.5f),
                    Vector3.forward * 0.025f, frame);
            }
            Vector3 tank = top + Vector3.up * 0.22f + nrm * 0.12f;
            mb.Box(tank, Vector3.right * 1.05f, Vector3.up * 0.24f, Vector3.forward * 0.24f, Opaque(new Color(0.88f, 0.88f, 0.86f)));
        }

        void Chimney(MeshBuilder mb, Vector3 foot, float tall, float h)
        {
            Color colour = h < 0.5f ? new Color(0.55f, 0.32f, 0.24f) : new Color(0.72f, 0.70f, 0.66f);
            Post(mb, foot, 0.28f, tall, Opaque(colour));
            mb.Box(foot + Vector3.up * (tall + 0.05f), Vector3.right * 0.36f, Vector3.up * 0.05f, Vector3.forward * 0.36f, Opaque(colour * 0.8f));
            mb.Box(foot + Vector3.up * (tall + 0.18f), Vector3.right * 0.12f, Vector3.up * 0.08f, Vector3.forward * 0.12f,
                Opaque(new Color(0.25f, 0.25f, 0.26f)));
            ChimneyCount++;
        }

        static void Aerial(MeshBuilder mb, Vector3 foot, float h)
        {
            Color32 col = Opaque(new Color(0.42f, 0.43f, 0.45f));
            float tall = 2.2f + h;
            Post(mb, foot, 0.025f, tall, col);
            Vector3 dir = new Vector3(Mathf.Sin(h * 6f), 0f, Mathf.Cos(h * 6f));
            Vector3 side = new Vector3(dir.z, 0f, -dir.x);
            Vector3 boom = foot + Vector3.up * (tall - 0.1f);
            mb.Box(boom, dir * 0.8f, Vector3.up * 0.015f, side * 0.015f, col);
            for (int k = 0; k < 5; k++)
                mb.Box(boom + dir * (-0.7f + k * 0.35f), side * (0.45f - k * 0.06f), Vector3.up * 0.012f, dir * 0.012f, col);
        }

        /// Water tank (white plastic or black) on a flat roof.
        void RoofTank(Vector2 centre, float eave, float seed, MeshBuilder mb)
        {
            Color colour = Frac(seed * 3.1f) < 0.6f ? new Color(0.85f, 0.85f, 0.82f) : new Color(0.12f, 0.12f, 0.13f);
            Vector2 p = centre + new Vector2(Frac(seed * 41f) - 0.5f, Frac(seed * 23f) - 0.5f) * 3f;
            mb.Lathe(V(p, eave), new[] { 0.62f, 0.62f, 0.5f, 0.12f, 0.12f, 0f }, new[] { 0f, 0.95f, 1.12f, 1.16f, 1.24f, 1.24f }, 12, Opaque(colour));
            RoofTankCount++;
        }

        /// Chimneys rising through a hip roof near its ridge.
        void HipChimneys(float[] ob, float eave, float seed, MeshBuilder mb)
        {
            var c = new Vector2(ob[0], ob[1]);
            Vector2 u = new Vector2(ob[2], ob[3]).normalized;
            float L = ob[4];
            float W = ob[5];
            float pitch = 0.48f + 0.14f * Frac(seed * 13f);
            float rise = W * 0.5f * pitch;
            int count = 1 + (Frac(seed * 3.7f) < 0.5f ? 1 : 0);
            Vector3 ax = new Vector3(u.x, 0f, -u.y);
            Vector3 az = new Vector3(-u.y, 0f, -u.x);
            for (int k = 0; k < count; k++)
            {
                float t = (Frac(seed * (11f + k * 7f)) - 0.5f) * Mathf.Max(0f, L - W * 0.6f);
                float side = (Frac(seed * (5f + k)) - 0.5f) * W * 0.25f;
                Vector2 p = c + u * t + new Vector2(u.y, -u.x) * side;
                float yRoof = eave + rise * (1f - Mathf.Abs(side) / (W * 0.5f));
                float tall = (yRoof - eave) + 0.9f;
                Color colour = Frac(seed * 17f + k) < 0.6f ? new Color(0.55f, 0.32f, 0.24f) : new Color(0.74f, 0.72f, 0.68f);
                mb.Box(V(p, eave + tall * 0.5f), ax * 0.3f, Vector3.up * (tall * 0.5f), az * 0.3f, Opaque(colour));
                mb.Box(V(p, eave + tall + 0.05f), ax * 0.38f, Vector3.up * 0.05f, az * 0.38f, Opaque(colour * 0.8f));
                ChimneyCount++;
            }
        }
    }
}
