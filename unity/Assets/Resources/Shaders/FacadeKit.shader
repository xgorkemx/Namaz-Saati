// Port Solano facade kit modules (assets/models/buildings/facade_kit.glb).
// One material for every module: the surface kind comes from UV2.x, the
// surface colour from the vertex colour (linear) and the building's wall tint
// plus a random number from the per-instance _Custom (rgb = tint, a = random).
Shader "PortSolano/FacadeKit"
{
    Properties
    {
        _LampColor ("Lamp colour", Color) = (1, 0.78, 0.5, 1)
    }
    SubShader
    {
        Tags { "RenderType"="Opaque" }
        LOD 200

        CGPROGRAM
        #pragma surface surf Standard fullforwardshadows vertex:vert
        #pragma multi_compile_instancing
        #pragma target 3.5

        fixed4 _LampColor;
        float _CityNight;

        UNITY_INSTANCING_BUFFER_START(Props)
            UNITY_DEFINE_INSTANCED_PROP(float4, _Custom)
        UNITY_INSTANCING_BUFFER_END(Props)

        struct Input
        {
            float2 kuv;
            float4 vcol;
            float matId;
            float4 custom;
        };

        float kitHash (float2 p)
        {
            return frac(sin(dot(p, float2(127.1, 311.7))) * 43758.5453);
        }

        void vert (inout appdata_full v, out Input o)
        {
            UNITY_INITIALIZE_OUTPUT(Input, o);
            // the importer flips V; the patterns were authored with glTF UVs
            o.kuv = float2(v.texcoord.x, 1.0 - v.texcoord.y);
            o.vcol = v.color;
            o.matId = floor(v.texcoord1.x * 16.0 + 0.5);
            o.custom = UNITY_ACCESS_INSTANCED_PROP(Props, _Custom);
        }

        void surf (Input IN, inout SurfaceOutputStandard o)
        {
            float3 col = IN.vcol.rgb;
            float3 tint = IN.custom.rgb;
            float rnd = IN.custom.a;
            float rough = 0.86;
            float metal = 0.0;
            float3 emit = float3(0.0, 0.0, 0.0);
            float id = floor(IN.matId + 0.5);
            float2 uv = IN.kuv;

            if (id < 0.5)                   // rendered plaster
            {
                col *= tint;
            }
            else if (id < 1.5)              // brick
            {
                float2 b = uv / float2(0.24, 0.08);
                b.x += 0.5 * fmod(floor(b.y), 2.0);
                float2 f = frac(b);
                float mortar = max(1.0 - smoothstep(0.0, 0.05, f.x), 1.0 - smoothstep(0.0, 0.14, f.y));
                float v = kitHash(floor(b) + rnd);
                col = lerp(tint * (0.78 + 0.34 * v), float3(0.6, 0.57, 0.52), mortar);
                rough = 0.92;
            }
            else if (id < 2.5)              // timber boards
            {
                float row = uv.y / 0.17;
                float groove = smoothstep(0.0, 0.1, frac(row));
                float v = kitHash(float2(floor(row), rnd * 17.0));
                col = tint * (0.86 + 0.14 * v) * lerp(0.5, 1.0, groove);
                rough = 0.8;
            }
            else if (id < 3.5)              // ashlar stone
            {
                float2 b = uv / float2(0.64, 0.32);
                b.x += 0.5 * fmod(floor(b.y), 2.0);
                float2 f = frac(b);
                float joint = max(1.0 - smoothstep(0.0, 0.03, f.x), 1.0 - smoothstep(0.0, 0.06, f.y));
                float v = kitHash(floor(b));
                col *= lerp(tint, float3(0.74, 0.71, 0.65), 0.45) * (0.9 + 0.14 * v) * lerp(1.0, 0.6, joint);
                rough = 0.9;
            }
            else if (id < 4.5)              // painted trim, mouldings, doors
            {
                rough = 0.7;
            }
            else if (id < 5.5)              // iron / aluminium
            {
                metal = 0.75;
                rough = 0.42;
            }
            else if (id < 6.5 || (id > 10.5 && id < 11.5))  // window glass / shop glass
            {
                rough = 0.06;
                float shop = step(10.5, id);
                float lit = step(frac(rnd * 13.7), lerp(0.05, lerp(0.42, 0.8, shop), _CityNight));
                float3 lamp = lerp(_LampColor.rgb, float3(0.86, 0.92, 1.0), step(0.8, frac(rnd * 71.3)) * 0.8);
                // a curtain behind part of the pane keeps daytime windows from looking empty
                float curtain = step(0.45, frac(rnd * 5.3)) * step(frac(uv.x * 0.9 + rnd), 0.42) * (1.0 - shop);
                col = lerp(col, float3(0.62, 0.6, 0.55), curtain * 0.55);
                rough = lerp(rough, 0.5, curtain);
                emit = lamp * lit * _CityNight * lerp(1.1, 1.25, shop) * lerp(1.0, 0.55, curtain);
            }
            else if (id < 7.5)              // light trim in the building colour
            {
                col = lerp(tint, float3(0.92, 0.9, 0.86), 0.55);
                rough = 0.75;
            }
            else if (id < 8.5)              // louvred shutters
            {
                col *= lerp(0.55, 1.0, smoothstep(0.1, 0.55, frac(uv.y / 0.055)));
                rough = 0.65;
            }
            else if (id < 9.5)              // glazed tile / mosaic panel
            {
                float2 f = frac(uv / 0.1);
                float joint = max(1.0 - smoothstep(0.0, 0.08, f.x), 1.0 - smoothstep(0.0, 0.08, f.y));
                col *= (0.82 + 0.3 * kitHash(floor(uv / 0.1))) * lerp(1.0, 0.55, joint);
                rough = 0.28;
            }
            else if (id < 10.5)             // concrete (takes a little of the building colour)
            {
                float m = max(max(tint.r, tint.g), max(tint.b, 0.001));
                col *= lerp(float3(1.0, 1.0, 1.0), tint / m, 0.3) * (0.94 + 0.08 * kitHash(floor(uv / float2(1.2, 0.6))));
                rough = 0.93;
            }
            else                            // cladding panels
            {
                float2 f = frac(uv / float2(1.5, 0.8125));
                float joint = max(1.0 - smoothstep(0.0, 0.012, f.x), 1.0 - smoothstep(0.0, 0.022, f.y));
                col *= tint * lerp(1.0, 0.5, joint);
                rough = 0.55;
            }

            o.Albedo = col;
            o.Metallic = metal;
            o.Smoothness = 1.0 - rough;
            o.Emission = emit;
            o.Alpha = 1.0;
        }
        ENDCG
    }
    FallBack "Diffuse"
}
