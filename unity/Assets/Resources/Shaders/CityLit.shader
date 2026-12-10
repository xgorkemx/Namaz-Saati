// Port Solano city surface: vertex colour (sRGB) as albedo, weathered with
// world-space noise. The vertex alpha selects the surface type:
//   0     plain (ground, blind walls, roofs, mouldings)
//   0.16  coursed ashlar stone (towers, mosques, plinths)
//   0.5   clay roof tiles, UV = metres along the eave / up the slope
//   0.85  wall with a window grid, UV = (bays, floors above the ground floor)
//   1     the same with shop fronts on the ground floor
// On walls v < 0 is the stone base on sloping streets.
Shader "PortSolano/CityLit"
{
    Properties
    {
        _Color ("Tint", Color) = (1,1,1,1)
        _Glossiness ("Smoothness", Range(0,1)) = 0.12
        _Windows ("Surface detail", Range(0,1)) = 1
    }
    SubShader
    {
        Tags { "RenderType"="Opaque" }
        LOD 200

        CGPROGRAM
        #pragma surface surf Standard fullforwardshadows vertex:vert
        #pragma target 3.0

        fixed4 _Color;
        half _Glossiness;
        half _Windows;

        struct Input
        {
            float2 wuv;
            float4 vcol;
            float3 worldPos;
            float3 worldNormal;
        };

        void vert (inout appdata_full v, out Input o)
        {
            UNITY_INITIALIZE_OUTPUT(Input, o);
            o.wuv = v.texcoord.xy;
            o.vcol = v.color;
        }

        float hash21 (float2 p)
        {
            p = frac(p * float2(123.34, 456.21));
            p += dot(p, p + 45.32);
            return frac(p.x * p.y);
        }

        float vnoise (float2 p)
        {
            float2 i = floor(p);
            float2 f = frac(p);
            f = f * f * (3.0 - 2.0 * f);
            return lerp(lerp(hash21(i), hash21(i + float2(1.0, 0.0)), f.x),
                        lerp(hash21(i + float2(0.0, 1.0)), hash21(i + float2(1.0, 1.0)), f.x), f.y);
        }

        void surf (Input IN, inout SurfaceOutputStandard o)
        {
            float3 tint = GammaToLinearSpace(IN.vcol.rgb) * _Color.rgb;
            float3 col = tint;
            float smooth = _Glossiness;
            float kind = IN.vcol.a;
            float wall = step(0.75, kind) * _Windows;
            float shopWall = step(0.93, kind);
            float tiles = step(0.25, kind) * step(kind, 0.75) * _Windows;
            float dist = distance(_WorldSpaceCameraPos, IN.worldPos);

            // --- weathering: blotchy plaster and rain streaks on walls, worn
            // patches and fine grain on the ground and roofs
            float3 an = abs(IN.worldNormal);
            float flat = step(0.6, an.y);
            float2 pw = lerp(IN.worldPos.zy, IN.worldPos.xy, step(an.x, an.z));
            float2 pg = IN.worldPos.xz;
            float blot = vnoise(pw * 0.33) * 0.6 + vnoise(pw * 1.9) * 0.4;
            float streak = smoothstep(0.55, 0.92, vnoise(float2(pw.x * 2.6, pw.y * 0.16)));
            float wallTone = 0.89 + 0.17 * blot - 0.09 * streak;
            float grain = (vnoise(pg * 9.0) - 0.5) * saturate(1.0 - dist / 45.0);
            float groundTone = 0.90 + 0.13 * vnoise(pg * 0.42) + 0.10 * grain;
            float tone = lerp(wallTone, groundTone, flat);
            col *= lerp(1.0, tone, _Windows * lerp(0.45, 1.0, saturate(1.0 - dist / 320.0)));

            // --- ashlar: staggered stone courses in the wall plane
            {
                float stone = step(0.08, kind) * step(kind, 0.25) * _Windows * (1.0 - flat);
                float2 sp = float2(pw.x / 0.95, pw.y / 0.44);
                sp.x += fmod(abs(floor(sp.y)), 2.0) * 0.5;
                float2 sf = frac(sp);
                float2 sw = fwidth(sp);
                float sh = hash21(floor(sp));
                float jx = smoothstep(0.0, 0.035 + sw.x, min(sf.x, 1.0 - sf.x));
                float jy = smoothstep(0.0, 0.07 + sw.y, min(sf.y, 1.0 - sf.y));
                float3 scol = col * (0.85 + 0.30 * sh) * (0.60 + 0.40 * jx * jy);
                float sfade = saturate(1.0 - max(sw.x, sw.y) * 2.2);
                col = lerp(col, lerp(col * 0.97, scol, sfade), stone);
            }

            float2 g = IN.wuv;

            // --- clay roof tiles: overlapping barrel tiles in courses
            {
                float row = floor(g.y / 0.32);
                float fy = frac(g.y / 0.32);
                float x = g.x / 0.24 + fmod(row, 2.0) * 0.5;
                float fx = frac(x);
                float h = hash21(float2(floor(x), row));
                float barrel = sin(fx * 3.14159);
                float course = smoothstep(0.0, 0.22, fy);
                float3 tcol = col * (0.82 + 0.30 * h) * (0.75 + 0.25 * barrel) * (0.70 + 0.30 * course);
                float tw = max(fwidth(g.x) / 0.24, fwidth(g.y) / 0.32);
                tcol = lerp(tcol, col * 0.86, saturate(tw * 1.4 - 0.2));
                float soot = hash21(float2(floor(g.x * 1.5), floor(g.y * 0.6)));
                tcol = lerp(tcol, float3(0.040, 0.040, 0.027), 0.22 * soot * (1.0 - smoothstep(0.0, 3.0, g.y)));
                col = lerp(col, tcol, tiles);
                smooth = lerp(smooth, 0.22 + 0.16 * barrel, tiles);
            }

            // --- window grid
            float2 cell = floor(g);
            float2 f = frac(g);
            float2 w = fwidth(g) * 0.75 + 0.002;
            float lod = saturate(1.3 - max(w.x, w.y) * 2.5);        // windows fade to wall colour far away
            float fine = saturate(1.0 - max(w.x, w.y) * 9.0);       // glazing bars, curtains, sills
            float shop = step(g.y, 1.0) * shopWall;
            float upper = step(0.0, g.y) * wall;
            float bid = dot(IN.vcol.rgb, float3(37.0, 91.0, 53.0));
            float h1 = hash21(cell + floor(bid * 9.0));
            float h2 = hash21(cell * 1.7 + 13.0 + floor(bid * 5.0));

            float2 lo = lerp(float2(0.27, 0.22), float2(0.08, 0.06), shop);
            float2 hi = lerp(float2(0.73, 0.80), float2(0.92, 0.74), shop);
            float2 e = smoothstep(lo - w, lo + w, f) * (1.0 - smoothstep(hi - w, hi + w, f));
            float win = e.x * e.y * upper * lod;

            // stone surround, lighter than the wall, and a projecting sill
            float2 lo2 = lo - 0.045;
            float2 hi2 = hi + 0.045;
            float2 e2 = smoothstep(lo2 - w, lo2 + w, f) * (1.0 - smoothstep(hi2 - w, hi2 + w, f));
            float frame = e2.x * e2.y * upper * lod * (1.0 - win);
            col = lerp(col, tint * 1.22 + 0.035, frame * 0.7);
            float sill = step(lo.x - 0.09, f.x) * step(f.x, hi.x + 0.09) * step(lo.y - 0.085, f.y) * step(f.y, lo.y - 0.04);
            col = lerp(col, tint * 1.35 + 0.05, sill * upper * fine * (1.0 - shop) * 0.8);
            // damp streaks under the sills
            float under = step(lo.x - 0.05, f.x) * step(f.x, hi.x + 0.05) * (1.0 - smoothstep(0.0, lo.y - 0.05, lo.y - 0.05 - f.y + 0.001));
            col *= 1.0 - 0.10 * under * upper * fine * (1.0 - shop) * step(f.y, lo.y - 0.085) * h2;

            // glass: darker at the bottom, sky-lit towards the top
            float2 wf = saturate((f - lo) / (hi - lo));
            float3 glass = lerp(float3(0.020, 0.028, 0.036), float3(0.070, 0.090, 0.110), wf.y * 0.8 + h2 * 0.2);
            glass = lerp(glass, float3(0.035, 0.040, 0.045) + 0.05 * h1, shop);
            float winSmooth = 0.88;
            // curtains: a blind pulled down from the top, or a pair drawn to the sides
            float3 cloth = lerp(float3(0.62, 0.58, 0.50), float3(0.55, 0.60, 0.62), h2);
            cloth = lerp(cloth, float3(0.50, 0.36, 0.30), step(0.82, h2));
            float blind = step(h1, 0.30) * step(1.0 - (0.25 + 0.5 * h2), wf.y);
            float pair = step(0.30, h1) * step(h1, 0.62) * step(0.5 - (0.12 + 0.3 * h2), abs(wf.x - 0.5));
            float curtain = max(blind, pair) * (1.0 - shop) * fine;
            glass = lerp(glass, cloth * (0.55 + 0.25 * wf.y), curtain * 0.85);
            winSmooth = lerp(winSmooth, 0.35, curtain * 0.8);
            // glazing bars and the shadow of the reveal along the top and one side
            float bar = step(abs(wf.x - 0.5), 0.035) + step(abs(wf.y - 0.66), 0.03) * step(0.5, h2);
            bar += shop * step(abs(frac(wf.x * 2.0) - 0.5), 0.47) * 0.0;
            glass = lerp(glass, tint * 0.55 + 0.25, saturate(bar) * fine * (1.0 - shop) * 0.9);
            glass *= 1.0 - 0.45 * smoothstep(0.86, 1.0, wf.y) * fine;
            glass *= 1.0 - 0.30 * (1.0 - smoothstep(0.0, 0.10, wf.x)) * fine;

            // shop fronts: a coloured fascia (sign board) above the window
            float3 board = lerp(float3(0.10, 0.16, 0.30), float3(0.42, 0.07, 0.06), step(0.5, h1));
            board = lerp(board, float3(0.05, 0.22, 0.16), step(0.78, h1));
            board = lerp(board, float3(0.55, 0.50, 0.38), step(h1, 0.18));
            float fascia = step(0.04, f.x) * step(f.x, 0.96) * step(0.78, f.y) * step(f.y, 0.93) * shop * upper * lod;
            col = lerp(col, board, fascia * 0.9);

            col = lerp(col, glass, win);
            smooth = lerp(smooth, winSmooth, win);

            // stone base below the ground-floor level
            float plinth = step(g.y, 0.0) * wall;
            col = lerp(col, float3(0.110, 0.097, 0.080) * (0.8 + 0.4 * blot), plinth);

            o.Albedo = col;
            o.Metallic = 0.0;
            o.Smoothness = smooth;
            o.Alpha = 1.0;
        }
        ENDCG
    }
    FallBack "Diffuse"
}
