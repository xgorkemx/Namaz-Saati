// Port Solano city surface: vertex colour (sRGB) as albedo. Walls whose vertex
// alpha is 1 get a procedural window grid from the UVs (u = bays, v = floors
// above the ground-floor level; v < 0 is the stone base on sloping streets).
Shader "PortSolano/CityLit"
{
    Properties
    {
        _Color ("Tint", Color) = (1,1,1,1)
        _Glossiness ("Smoothness", Range(0,1)) = 0.12
        _Windows ("Window grid", Range(0,1)) = 1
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
        };

        void vert (inout appdata_full v, out Input o)
        {
            UNITY_INITIALIZE_OUTPUT(Input, o);
            o.wuv = v.texcoord.xy;
            o.vcol = v.color;
        }

        void surf (Input IN, inout SurfaceOutputStandard o)
        {
            float3 col = GammaToLinearSpace(IN.vcol.rgb) * _Color.rgb;
            float smooth = _Glossiness;
            float wall = step(0.5, IN.vcol.a) * _Windows;

            float2 g = IN.wuv;
            float2 f = frac(g);
            float2 w = fwidth(g) * 0.75 + 0.002;
            float shop = step(g.y, 1.0);
            float2 lo = lerp(float2(0.26, 0.24), float2(0.10, 0.10), shop);
            float2 hi = lerp(float2(0.74, 0.80), float2(0.90, 0.78), shop);
            float2 e = smoothstep(lo - w, lo + w, f) * (1.0 - smoothstep(hi - w, hi + w, f));
            float win = e.x * e.y * step(0.0, g.y) * wall;
            win *= saturate(1.3 - max(w.x, w.y) * 2.5);

            // frame around the opening, slightly lighter than the wall
            float2 lo2 = lo - 0.05;
            float2 hi2 = hi + 0.05;
            float2 e2 = smoothstep(lo2 - w, lo2 + w, f) * (1.0 - smoothstep(hi2 - w, hi2 + w, f));
            float frame = e2.x * e2.y * step(0.0, g.y) * wall * (1.0 - win);
            col = lerp(col, col * 1.18 + 0.03, frame * 0.6);

            // stone base below the ground-floor level
            float plinth = step(g.y, 0.0) * wall;
            col = lerp(col, float3(0.36, 0.34, 0.31), plinth);

            float3 glass = lerp(float3(0.035, 0.05, 0.065), float3(0.06, 0.07, 0.075), shop);
            col = lerp(col, glass, win);
            smooth = lerp(smooth, 0.86, win);

            o.Albedo = col;
            o.Metallic = 0.0;
            o.Smoothness = smooth;
            o.Alpha = 1.0;
        }
        ENDCG
    }
    FallBack "Diffuse"
}
