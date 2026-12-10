shader_type spatial;
// Procedural facade for footprint-extruded OpenStreetMap buildings.
//
// Mesh inputs (built by osm_region.gd):
//   UV      = (metres along the wall from its start corner, metres above ground)
//   UV2     = (per-building seed 0..1, length of this wall in metres)
//   COLOR   = plaster tint
//   CUSTOM0 = (building height m, kind, shop ground floor 0/1, wall index)
// kind: 0 apartment, 1 commercial, 2 utility, 3 mosque, 4 church, 5 tower
//
// Draws storeys of windows (frames, sills, lintel shadow, curtains), a shop
// ground floor with sign band, cornice and string courses, ashlar for stone
// buildings, grime near the ground, and windows lit at night (city_night).

render_mode cull_back;

global uniform float city_night;

uniform float floor_h = 3.25;
uniform float bay_w = 3.0;
uniform vec3 glass_color : source_color = vec3(0.05, 0.065, 0.075);
uniform vec3 frame_color : source_color = vec3(0.86, 0.84, 0.8);
uniform vec3 lamp_color : source_color = vec3(1.0, 0.78, 0.5);

varying vec4 info;
varying vec2 seed_len;

void vertex() {
	info = CUSTOM0;
	seed_len = UV2;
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

// Anti-aliased box mask of x inside [a, b].
float band(float x, float a, float b, float aa) {
	return smoothstep(a - aa, a + aa, x) * (1.0 - smoothstep(b - aa, b + aa, x));
}

void fragment() {
	float u = UV.x;
	float v = UV.y;
	float H = info.x;
	int kind = int(info.y + 0.5);
	bool shop = info.z > 0.5;
	float seed = seed_len.x;
	float wall_len = seed_len.y;

	vec3 plaster = COLOR.rgb;
	// Plaster: large blotches + fine grain + rain streaks + grime at street level.
	float blotch = vnoise(vec2(u, v) * 0.35 + seed * 91.0);
	float grain = vnoise(vec2(u, v) * 6.0);
	float streak = vnoise(vec2(u * 2.2 + seed * 37.0, v * 0.08));
	plaster *= 0.9 + 0.12 * blotch + 0.05 * grain;
	plaster *= mix(0.82, 1.0, smoothstep(0.0, 5.0, v));
	plaster *= 1.0 - 0.1 * smoothstep(0.55, 0.9, streak) * smoothstep(H, H - 6.0, v);

	vec3 alb = plaster;
	float rough = 0.88;
	float metal = 0.0;
	float ao = 1.0;
	vec3 emit = vec3(0.0);

	bool stone = kind == 3 || kind == 4 || kind == 5;
	if (stone) {
		// Ashlar courses: 0.55 m rows, staggered 1.1 m blocks.
		float row = floor(v / 0.55);
		float bx = fract((u + mod(row, 2.0) * 0.55) / 1.1);
		float by = fract(v / 0.55);
		float joint = max(1.0 - band(by, 0.04, 0.96, 0.01), 1.0 - band(bx, 0.02, 0.98, 0.006));
		alb *= (0.92 + 0.1 * hash12(vec2(row, floor((u + mod(row, 2.0) * 0.55) / 1.1)) + seed)) * (1.0 - 0.28 * joint);
	}

	float aa = max(fwidth(u), fwidth(v)) * 1.2 + 0.004;

	// Bays: whole number of bays along this wall, centred.
	float bays = floor(wall_len / bay_w);
	float bw = bays >= 1.0 ? wall_len / bays : wall_len;
	float bay = floor(u / bw);
	float fu = fract(u / bw);
	float storey = floor(v / floor_h);
	float fv = fract(v / floor_h);
	float storeys = floor((H - 0.9) / floor_h);
	float ground_top = floor_h * 1.15;

	// Cornice and parapet band at the roof line, string course per storey.
	float cornice = band(v, H - 0.75, H - 0.35, aa);
	float course = (kind <= 1 && v > ground_top) ? band(fv, 0.0, 0.05, aa / floor_h) : 0.0;
	alb = mix(alb, plaster * 1.12 + 0.04, max(cornice, course * 0.6));
	ao *= 1.0 - 0.35 * band(v, H - 0.95, H - 0.75, aa);

	bool has_windows = bays >= 1.0 && kind != 2 && H > 3.0;
	if (kind == 3) {
		has_windows = bays >= 1.0;
	}

	// Upper storey windows.
	if (has_windows && v > ground_top && storey < storeys && storey >= 1.0) {
		float wx0 = kind >= 3 ? 0.36 : 0.24;
		float wx1 = 1.0 - wx0;
		float wy0 = 0.24;
		float wy1 = kind >= 3 ? 0.7 : 0.84;
		float win = band(fu, wx0, wx1, aa / bw) * band(fv, wy0, wy1, aa / floor_h);
		float frame = band(fu, wx0 - 0.035, wx1 + 0.035, aa / bw) * band(fv, wy0 - 0.03, wy1 + 0.03, aa / floor_h) - win;
		float sill = band(fu, wx0 - 0.06, wx1 + 0.06, aa / bw) * band(fv, wy0 - 0.06, wy0 - 0.03, aa / floor_h);
		vec2 cell = vec2(bay, storey) + seed * 113.0;
		float h1 = hash12(cell);
		float h2 = hash12(cell + 7.1);
		// Glass with a lintel shadow, curtains or shutters behind some panes.
		float inner_v = (fv - wy0) / (wy1 - wy0);
		float inner_u = (fu - wx0) / (wx1 - wx0);
		vec3 pane = glass_color * (0.8 + 0.5 * inner_v);
		float curtain = step(0.55, h1) * (1.0 - smoothstep(0.35, 0.4, abs(inner_u - 0.5) * (1.0 + h2)));
		pane = mix(pane, vec3(0.55, 0.5, 0.42) * (0.5 + 0.5 * h2), curtain * 0.5);
		float shutters = step(0.86, h2);
		pane = mix(pane, vec3(0.3, 0.36, 0.28) * (0.7 + 0.3 * step(0.5, fract(inner_v * 9.0))), shutters);
		float mullion = band(inner_u, 0.48, 0.52, aa / bw * 3.0) * (1.0 - shutters);
		alb = mix(alb, pane, win);
		alb = mix(alb, frame_color * 0.9, max(frame * 0.85, mullion * win));
		alb = mix(alb, plaster * 1.18 + 0.03, sill);
		rough = mix(rough, mix(0.08, 0.6, max(curtain * 0.4, shutters)), win);
		metal = mix(metal, 0.35 * (1.0 - shutters), win);
		ao *= 1.0 - 0.5 * win * smoothstep(0.82, 1.0, inner_v);
		// Lit rooms: a few by day (dim), many at night.
		float on = step(h1 * 0.93 + h2 * 0.07, mix(0.05, 0.42, city_night)) * (1.0 - shutters);
		vec3 room = lamp_color * mix(vec3(1.0), vec3(0.85, 0.95, 1.15), step(0.8, h2));
		emit += room * on * win * mix(0.15, 2.2, city_night) * (0.6 + 0.4 * inner_v) * (0.7 + 0.6 * curtain);
	}

	// Ground floor.
	if (v <= ground_top && kind <= 1 && bays >= 1.0) {
		vec2 cell = vec2(bay, -1.0) + seed * 57.0;
		float h1 = hash12(cell);
		if (shop) {
			float glass = band(fu, 0.07, 0.93, aa / bw) * band(v, 0.18, 2.75, aa);
			float sign_band = band(v, 2.95, 3.55, aa);
			vec3 sign_col = vec3(hash12(cell + 1.0), hash12(cell + 2.0), hash12(cell + 3.0));
			// Muted shop signs: dark or cream boards with an occasional colour.
			float sl = hash12(cell + 4.0);
			sign_col = sl < 0.35 ? vec3(0.08, 0.08, 0.09) : (sl < 0.6 ? vec3(0.82, 0.78, 0.68) : mix(vec3(0.3), sign_col, 0.55));
			vec3 shopglass = vec3(0.07, 0.08, 0.085) + vec3(0.25, 0.2, 0.14) * vnoise(vec2(u * 1.3, v * 2.0) + h1 * 20.0);
			alb = mix(alb, vec3(0.08, 0.08, 0.085), band(fu, 0.04, 0.96, aa / bw) * band(v, 0.0, 2.85, aa) - glass);
			alb = mix(alb, shopglass, glass);
			alb = mix(alb, sign_col, sign_band);
			rough = mix(rough, 0.12, glass);
			metal = mix(metal, 0.4, glass);
			// Shops glow after dusk; signs read at night.
			emit += vec3(1.0, 0.82, 0.6) * glass * mix(0.04, 0.55, city_night) * step(0.25, h1) * (0.6 + 0.4 * vnoise(vec2(u * 0.8, v) + h1 * 9.0));
			emit += sign_col * sign_band * city_night * 1.2 * step(0.4, h1);
		} else {
			float door = step(0.82, h1) * band(fu, 0.3, 0.7, aa / bw) * band(v, 0.0, 2.6, aa);
			float win = (1.0 - step(0.82, h1)) * band(fu, 0.28, 0.72, aa / bw) * band(v, 1.0, 2.6, aa);
			alb = mix(alb, vec3(0.2, 0.13, 0.08), door);
			alb = mix(alb, glass_color * 1.4, win);
			// Iron window guards.
			alb = mix(alb, vec3(0.04), win * band(fract(u * 6.0), 0.0, 0.12, 0.05));
			rough = mix(rough, 0.15, win);
		}
		// Plinth.
		alb = mix(alb, plaster * 0.62, band(v, 0.0, 0.35, aa) * (shop ? 0.0 : 1.0));
	}

	ALBEDO = clamp(alb, 0.0, 1.0);
	ROUGHNESS = rough;
	METALLIC = metal;
	AO = ao;
	AO_LIGHT_AFFECT = 0.6;
	EMISSION = emit;
}
