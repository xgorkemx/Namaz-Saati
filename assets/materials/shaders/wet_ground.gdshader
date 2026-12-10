shader_type spatial;
// Street ground (asphalt / pavers) with a wet-after-rain state.
//
// World-space planar mapping of a Poly Haven PBR set (diffuse, GL normal,
// ARM = AO / roughness / metal), the same look as the dry triplanar
// StandardMaterial it replaces, plus `city_wetness` (0 dry .. 1 just rained):
//  * porous darkening of the albedo and lower roughness (damp film),
//  * puddles in the low spots (noise + texture cavities): flat normal, mirror
//    smooth, so screen-space reflections show lamps, signs and windows,
//  * puddles shrink first as the ground dries (wetness falls).

global uniform float city_wetness;
// While it rains: expanding rings where drops hit puddles and wet ground.
global uniform float city_rain;

uniform sampler2D tex_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_arm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 tint : source_color = vec3(1.0);
uniform float uv_scale = 0.18;
// How much of the surface can hold puddles (asphalt more than raised pavers).
uniform float puddle_amount = 1.0;
uniform float darkening = 0.5;

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1, 0)), f.x),
		mix(hash12(i + vec2(0, 1)), hash12(i + vec2(1, 1)), f.x), f.y);
}

vec2 hash22(vec2 p) {
	return vec2(hash12(p), hash12(p + 19.19));
}

// Raindrop ripples: one drop per 0.4 m cell, each on its own cycle; returns
// the slope (x, z) of the ring surface. Two layers at different rates.
vec2 ripples(vec2 p, float t) {
	vec2 g = vec2(0.0);
	for (int layer = 0; layer < 2; layer++) {
		vec2 q = p * (layer == 0 ? 2.5 : 3.3) + float(layer) * 7.3;
		vec2 cell = floor(q);
		for (int j = -1; j <= 1; j++) {
			for (int i = -1; i <= 1; i++) {
				vec2 c = cell + vec2(float(i), float(j));
				vec2 h = hash22(c);
				vec2 centre = c + 0.15 + 0.7 * h;
				float ph = fract(t * (0.9 + 0.4 * h.x) + h.y);
				vec2 d = q - centre;
				float r = length(d);
				float front = ph * 0.9;
				float w = r - front;
				float amp = (1.0 - ph) * (1.0 - ph) * smoothstep(0.22, 0.0, abs(w));
				float wave = cos(w * 38.0) * amp;
				g += (r > 1e-4 ? d / r : vec2(0.0)) * wave;
			}
		}
	}
	return g;
}

void fragment() {
	vec2 uv = wpos.xz * uv_scale;
	vec3 alb = texture(tex_albedo, uv).rgb * tint;
	vec3 arm = texture(tex_arm, uv).rgb;
	// RG only (normal maps may be imported as two-channel RGTC): rebuild z.
	vec2 nxy = texture(tex_normal, uv).rg * 2.0 - 1.0;
	vec3 nt = vec3(nxy, sqrt(max(0.0, 1.0 - dot(nxy, nxy))));
	float rough = arm.g;
	float ao = arm.r;

	// Tangent frame of the planar mapping: u = +X, v = +Z.
	vec3 N = normalize(wnrm);
	vec3 T = normalize(vec3(1.0, 0.0, 0.0) - N * N.x);
	vec3 B = normalize(cross(T, N));
	if (dot(B, vec3(0.0, 0.0, 1.0)) < 0.0) {
		B = -B;
	}

	float wet = clamp(city_wetness, 0.0, 1.0);
	// Puddles: large blotches + texture cavities; appear as wetness rises.
	float n = vnoise(wpos.xz * 0.11) * 0.65 + vnoise(wpos.xz * 0.47 + 17.0) * 0.35;
	float cavity = (1.0 - ao) * 0.6 + (1.0 - rough) * 0.15;
	float level = n + cavity * 0.4;
	float th = mix(1.25, 0.62, wet * puddle_amount);
	float puddle = smoothstep(th, th + 0.05, level) * step(0.05, wet);
	// Edge of the puddle: a darker damp rim.
	float rim = smoothstep(th - 0.12, th, level) * (1.0 - puddle);

	float damp = wet * (0.75 + 0.25 * rim);
	alb *= mix(1.0, 1.0 - darkening, damp);
	rough = mix(rough, rough * 0.35 + 0.06, damp);
	// Puddle water: dark, flat, very smooth.
	alb = mix(alb, alb * 0.55, puddle);
	rough = mix(rough, 0.02, puddle);
	vec3 nflat = vec3(0.0, 0.0, 1.0);
	nt = normalize(mix(nt, nflat, max(puddle, damp * 0.5)));

	if (city_rain > 0.01) {
		vec2 rg = ripples(wpos.xz, TIME) * city_rain;
		float k = mix(0.12, 0.45, puddle) * (1.0 - smoothstep(15.0, 40.0, length(VERTEX)));
		nt = normalize(nt + vec3(rg * k, 0.0));
		// Rain on the surface: a little rougher than still water.
		rough = mix(rough, rough + 0.06, city_rain * (1.0 - puddle));
	}
	vec3 wn = normalize(T * nt.x + B * nt.y + N * nt.z);
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	ALBEDO = alb;
	ROUGHNESS = clamp(rough, 0.02, 1.0);
	AO = mix(ao, 1.0, puddle);
	AO_LIGHT_AFFECT = 0.3;
	SPECULAR = mix(0.5, 0.6, wet);
}
