shader_type spatial;
// Muzzle / impact flash: additive, unshaded, fully procedural (no textures).
// One shader for every flash part; the part is picked per instance with the
// `shape` instance uniform so all parts share a single material:
//   0 = petal star disc (perpendicular to the barrel, seen from front/behind)
//   1 = crossed side plumes (quads containing the barrel axis, seen from the side)
//   2 = forward cone (open lathe cone along the barrel)
//   3 = camera-facing core glow (spherical billboard, never disappears)
// `seed` randomises petal count / lengths / plume lobes per shot,
// `intensity` is driven by WeaponFX over the flash life (1 -> 0).
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

global uniform float city_night;

instance uniform float seed = 0.0;
instance uniform float intensity = 1.0;
instance uniform int shape = 0;

uniform vec3 hot_color : source_color = vec3(1.0, 0.93, 0.74);
uniform vec3 mid_color : source_color = vec3(1.0, 0.6, 0.18);
uniform vec3 edge_color : source_color = vec3(0.9, 0.28, 0.05);
uniform float brightness = 7.0;
uniform float night_boost = 0.6;

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

float vnoise(float x) {
	float i = floor(x);
	float f = fract(x);
	float u = f * f * (3.0 - 2.0 * f);
	return mix(hash11(i), hash11(i + 1.0), u);
}

// h: 0 = cool orange edge, 1 = white-hot core.
vec3 flame_ramp(float h) {
	vec3 c = mix(edge_color, mid_color, smoothstep(0.0, 0.5, h));
	return mix(c, hot_color, smoothstep(0.45, 1.0, h));
}

void vertex() {
	if (shape == 3) {
		// Spherical billboard that keeps the instance (uniform) scale.
		float sx = length(MODEL_MATRIX[0].xyz);
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * sx, INV_VIEW_MATRIX[1] * sx,
				INV_VIEW_MATRIX[2] * sx, MODEL_MATRIX[3]);
	}
}

void fragment() {
	float s = seed;
	float a = 0.0;
	float heat = 0.0;
	float facing = abs(dot(normalize(NORMAL), VIEW));
	if (shape == 0) {
		vec2 p = UV * 2.0 - 1.0;
		float r = length(p);
		float n = 4.0 + floor(hash11(s * 7.13) * 4.0); // 4..7 petals
		float x = (atan(p.y, p.x) / TAU + hash11(s * 3.7)) * n;
		float idx = mod(floor(x + 0.5), n);
		float ph = abs(fract(x + 0.5) - 0.5) * 2.0; // 0 = petal centre, 1 = between petals
		float len = 0.4 + 0.6 * hash11(idx * 1.37 + s * 11.1);
		float petal = len * pow(1.0 - ph, 0.9 + hash11(idx * 2.1 + s) * 1.4);
		float rim = max(petal, 0.26 + 0.08 * vnoise(x * 3.0 + s * 5.0));
		a = smoothstep(rim, rim * 0.5, r);
		heat = exp(-r * r * 10.0) + 0.3 * a;
		a *= smoothstep(0.08, 0.5, facing);
	} else if (shape == 1) {
		float x = UV.x; // 0 at the muzzle -> 1 at the plume tip
		float y = abs(UV.y - 0.5) * 2.0;
		float w = 1.25 * pow(x, 0.4) * pow(1.0 - x, 0.85);
		w *= 0.65 + 0.7 * vnoise(x * 7.0 + s * 13.0);
		float lobe = exp(-pow((x - 0.2) / 0.17, 2.0))
				+ 0.8 * hash11(s * 5.3) * exp(-pow((x - 0.58) / 0.15, 2.0));
		a = smoothstep(w, w * 0.25, y) * clamp(lobe * 1.4, 0.0, 1.0);
		heat = (1.0 - y / max(w, 0.001)) * lobe;
		a *= smoothstep(0.06, 0.45, facing);
	} else if (shape == 2) {
		float x = UV.y; // 0 at the muzzle -> 1 at the wide end
		float lim = 0.5 + 0.5 * hash11(s * 9.1);
		a = pow(clamp(1.0 - x / lim, 0.0, 1.0), 1.5) * pow(facing, 1.5) * 0.55;
		heat = a * 1.4;
	} else {
		float r = length(UV * 2.0 - 1.0);
		a = exp(-r * r * 6.0) * smoothstep(1.0, 0.65, r);
		heat = a;
	}
	float gain = brightness * intensity * (1.0 + night_boost * city_night);
	ALBEDO = flame_ramp(clamp(heat, 0.0, 1.0)) * gain;
	ALPHA = clamp(a, 0.0, 1.0);
}
