shader_type spatial;
// Procedural facade for footprint-extruded OpenStreetMap buildings.
//
// Mesh inputs (built by osm_region.gd):
//   UV      = (metres along the wall from its start corner, metres above ground)
//   UV2     = (per-building seed 0..1, length of this wall in metres)
//   COLOR   = plaster tint
//   CUSTOM0 = (building height m, kind, shop ground floor 0/1, wall index)
// kind: 0 apartment, 1 commercial, 2 utility, 3 mosque, 4 church, 5 tower, 6 monument (S3DB part)
//
// Draws storeys of windows, a shop ground floor with sign band, cornice and
// string courses, ashlar for stone buildings, grime near the ground.
//
// Depth without extra geometry:
//  * The tangent frame comes from screen-space derivatives (no mesh tangents),
//    so a relief height field (plaster, stone joints, cornices, window
//    surrounds) perturbs the normal: sunlight catches the mouldings.
//  * Windows are recessed: the view ray is carried 0.18 m into the wall, so
//    the jambs, sill and lintel show at an angle (parallax).
//  * Behind the glass a room is ray-cast (interior mapping, the city kit's
//    room renders), dimmed by Fresnel; the glass itself is a smooth dielectric
//    that reflects the sky / SSR. Rooms light up at night (city_night).

render_mode cull_back;

global uniform float city_night;

uniform float floor_h = 3.25;
uniform float bay_w = 3.0;
uniform vec3 glass_color : source_color = vec3(0.05, 0.065, 0.075);
uniform vec3 frame_color : source_color = vec3(0.86, 0.84, 0.8);
uniform vec3 lamp_color : source_color = vec3(1.0, 0.78, 0.5);
uniform sampler2D room_a : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D room_b : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D room_c : source_color, filter_linear_mipmap, repeat_disable;
// Shop sign boards: 4 x 16 atlas of 512x128 boards (tools/signs/make_shop_signs.py).
uniform sampler2D sign_atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
// Room box depth in half-widths, matching the kit's one-point renders.
uniform float room_depth = 0.72;
uniform float window_recess = 0.18;
uniform float relief_strength = 1.0;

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

// Surface gradient directions of UV.x / UV.y (view space), from derivatives.
void uv_frame(vec3 N, vec3 p, vec2 uv, out vec3 T, out vec3 B) {
	vec3 dp1 = dFdx(p);
	vec3 dp2 = dFdy(p);
	vec2 duv1 = dFdx(uv);
	vec2 duv2 = dFdy(uv);
	vec3 dp2perp = cross(dp2, N);
	vec3 dp1perp = cross(N, dp1);
	float det = dot(dp1, dp2perp);
	float sg = det < 0.0 ? -1.0 : 1.0;
	T = (dp2perp * duv1.x + dp1perp * duv2.x) * sg;
	B = (dp2perp * duv1.y + dp1perp * duv2.y) * sg;
	T = normalize(T - N * dot(N, T) + vec3(1e-6));
	B = normalize(B - N * dot(N, B) + vec3(1e-6));
}

// Interior mapping in one cell (c in 0..1 across the cell), ray `r` in
// (along u, along v, along the wall normal) with r.z < 0 going into the wall.
// Returns the UV in the kit's one-point room render; the texture is sampled
// in fragment() (sampling uniforms inside a helper gave wrong texels on
// some drivers in testing).
vec2 room_uv(vec2 c, vec3 r, float cw, float ch) {
	vec3 o = vec3((c.x - 0.5) * 2.0, (c.y - 0.5) * 2.0, 0.0);
	vec3 d = vec3(r.x / (cw * 0.5), r.y / (ch * 0.5), -r.z / (cw * 0.5));
	d = normalize(d);
	d.x = abs(d.x) < 1e-4 ? 1e-4 : d.x;
	d.y = abs(d.y) < 1e-4 ? 1e-4 : d.y;
	d.z = max(d.z, 1e-4);
	vec3 ta = (sign(d) - o) / d;
	ta.z = room_depth / d.z;
	float t = min(min(ta.x, ta.y), ta.z);
	vec3 hit = o + d * t;
	vec2 uv = 0.5 + 0.5 * hit.xy / (1.0 + hit.z);
	// Room renders are shown upright: +v is up on the wall, down in the image.
	uv.y = 1.0 - uv.y;
	return clamp(uv, vec2(0.002), vec2(0.998));
}

// Relief height (metres, + out of the wall) for the normal perturbation.
float relief(vec2 p, float H, int kind, float bw, float storeys, float ground_top, bool has_windows, float wx0, float wy1) {
	float u = p.x;
	float v = p.y;
	float r = 0.0;
	if (kind >= 3) {
		float row = floor(v / 0.55);
		float bx = fract((u + mod(row, 2.0) * 0.55) / 1.1);
		float by = fract(v / 0.55);
		float joint = max(1.0 - band(by, 0.05, 0.95, 0.03), 1.0 - band(bx, 0.025, 0.975, 0.015));
		r -= 0.012 * joint;
		r += 0.003 * vnoise(p * 5.0);
	} else {
		r += 0.004 * vnoise(p * 2.7) + 0.0015 * vnoise(p * 13.0);
	}
	// Cornice and string courses stand proud of the wall.
	r += 0.07 * band(v, H - 0.75, H - 0.35, 0.03);
	float fv = fract(v / floor_h);
	if (kind <= 1 && v > ground_top) {
		r += 0.025 * band(fv, 0.0, 0.05, 0.01);
	}
	if (has_windows) {
		float storey = floor(v / floor_h);
		if (v > ground_top && storey < storeys && storey >= 1.0) {
			float fu = fract(u / bw);
			float wx1 = 1.0 - wx0;
			float wy0 = 0.24;
			float surround = band(fu, wx0 - 0.05, wx1 + 0.05, 0.012) * band(fv, wy0 - 0.07, wy1 + 0.04, 0.008);
			float opening = band(fu, wx0, wx1, 0.008) * band(fv, wy0, wy1, 0.006);
			r += 0.025 * surround;
			r -= 0.025 * opening; // reveal edge; the recess itself is parallax
		}
	}
	return r;
}

void fragment() {
	float u = UV.x;
	float v = UV.y;
	float H = info.x;
	int kind = int(info.y + 0.5);
	bool shop = info.z > 0.5;
	// Quantised: interpolation jitters UV2 by a few ulps and the hashes
	// below would flip per pixel (speckled windows).
	float seed = floor(seed_len.x * 1024.0 + 0.5) / 1024.0;
	float wall_len = seed_len.y;

	vec3 Nv = normalize(NORMAL);
	vec3 Tv;
	vec3 Bv;
	uv_frame(Nv, VERTEX, UV, Tv, Bv);
	vec3 into = -VIEW;
	// View ray in wall space (x along u, y along v, z along the normal; z < 0 = into the wall).
	vec3 tray = vec3(dot(into, Tv), dot(into, Bv), dot(into, Nv));
	float cosv = clamp(-tray.z, 0.0, 1.0);
	float fres = 0.04 + 0.96 * pow(1.0 - cosv, 5.0);
	float dist = length(VERTEX);
	// Room textures (512 px per ~3 m cell): pick the mip from distance, the
	// per-pixel derivatives jump at every cell edge.
	float room_lod = clamp(log2(dist / 2.0) + 1.5, 1.0, 8.0);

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

	bool stone = kind >= 3;
	if (stone) {
		// Ashlar courses: 0.55 m rows, staggered 1.1 m blocks.
		float row = floor(v / 0.55);
		float bx = fract((u + mod(row, 2.0) * 0.55) / 1.1);
		float by = fract(v / 0.55);
		float joint = max(1.0 - band(by, 0.04, 0.96, 0.01), 1.0 - band(bx, 0.02, 0.98, 0.006));
		alb *= (0.92 + 0.1 * hash12(vec2(row, floor((u + mod(row, 2.0) * 0.55) / 1.1)) + seed)) * (1.0 - 0.28 * joint);
		rough = 0.78;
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

	bool has_windows = bays >= 1.0 && kind != 2 && kind != 6 && H > 3.0;
	if (kind == 3) {
		has_windows = bays >= 1.0;
	}
	float wx0 = kind >= 3 ? 0.36 : 0.24;
	float wx1 = 1.0 - wx0;
	float wy0 = 0.24;
	float wy1 = kind >= 3 ? 0.7 : 0.84;

	if (kind == 6) {
		// Monumental masonry: tall round-arched windows in two or three tiers
		// (6 m apart) on ~4.5 m bays; no shops, no lit rooms.
		float mb = max(1.0, floor(wall_len / 4.5));
		float mw = wall_len / mb;
		float mu = fract(u / mw);
		float tier = floor(v / 6.0);
		float tv = fract(v / 6.0);
		float tiers = min(3.0, floor((H - 2.0) / 6.0));
		if (mw > 2.2 && tier >= 0.0 && tier < tiers) {
			float hw = 0.13;
			float dx = (mu - 0.5) * mw;
			float y = tv * 6.0;
			float r = hw * mw;
			float rect = band(mu, 0.5 - hw, 0.5 + hw, aa / mw) * band(y, 1.4, 3.6, aa);
			float arch = 1.0 - smoothstep(r - aa * 2.0, r, length(vec2(dx, y - 3.6)));
			float win = max(rect, arch * step(3.6, y));
			float rim = (1.0 - smoothstep(r + 0.12 - aa * 2.0, r + 0.12, length(vec2(dx, y - 3.6)))) * step(3.6, y)
					+ band(mu, 0.5 - hw - 0.03, 0.5 + hw + 0.03, aa / mw) * band(y, 1.3, 3.6, aa);
			alb = mix(alb, plaster * 0.78, clamp(rim, 0.0, 1.0) * (1.0 - win));
			alb = mix(alb, glass_color * 0.55, win);
			rough = mix(rough, 0.12, win);
			ao *= 1.0 - 0.3 * win;
		}
	}

	// Upper storey windows: recessed opening, glazing at the back, a room behind.
	if (has_windows && v > ground_top && storey < storeys && storey >= 1.0) {
		float recess = window_recess * (kind >= 3 ? 2.0 : 1.0);
		vec2 shift = tray.xy / max(-tray.z, 0.12) * recess;
		float fug = fu + shift.x / bw;
		float fvg = fv + shift.y / floor_h;
		float opening = band(fu, wx0, wx1, aa / bw) * band(fv, wy0, wy1, aa / floor_h);
		float glass_m = band(fug, wx0, wx1, aa / bw) * band(fvg, wy0, wy1, aa / floor_h);
		float win = opening * glass_m;
		float reveal = opening * (1.0 - glass_m);
		// Architrave around the opening (on the wall face) and the sill below it.
		float frame = band(fu, wx0 - 0.035, wx1 + 0.035, aa / bw) * band(fv, wy0 - 0.03, wy1 + 0.03, aa / floor_h) - opening;
		float sill = band(fu, wx0 - 0.06, wx1 + 0.06, aa / bw) * band(fv, wy0 - 0.06, wy0 - 0.03, aa / floor_h);
		vec2 cell = vec2(bay, storey) + seed * 113.0;
		float h1 = hash12(cell);
		float h2 = hash12(cell + 7.1);
		float inner_v = (fvg - wy0) / (wy1 - wy0);
		float inner_u = (fug - wx0) / (wx1 - wx0);
		// Glazing bars at the glass plane.
		float sash = 1.0 - band(inner_u, 0.04, 0.96, aa / bw * 4.0) * band(inner_v, 0.03, 0.97, aa / floor_h * 4.0);
		float shutters = step(0.86, h2);
		float mullion = band(inner_u, 0.48, 0.52, aa / bw * 3.0) * (1.0 - shutters);
		float transom = band(inner_v, 0.7, 0.73, aa / floor_h * 3.0) * (1.0 - shutters);
		float bars = clamp(sash + mullion + transom, 0.0, 1.0);
		float curtain = step(0.55, h1) * (1.0 - smoothstep(0.35, 0.4, abs(inner_u - 0.5) * (1.0 + h2)));

		// The room: lit by daylight through the window, or its own lamp at night.
		float lit = step(fract(h1 * 13.7), mix(0.06, 0.46, city_night));
		vec3 lamp = lamp_color * mix(vec3(1.0), vec3(0.85, 0.95, 1.15), step(0.8, h2));
		vec2 ruv = room_uv(vec2(fug, fvg), tray, bw, floor_h);
		float rsel = hash12(cell + 3.3);
		vec3 rm = rsel < 0.4 ? textureLod(room_a, ruv, room_lod).rgb
				: (rsel < 0.75 ? textureLod(room_b, ruv, room_lod).rgb : textureLod(room_c, ruv, room_lod).rgb);
		// Seen from the street the room reads as its overall tone; fine
		// texture detail (concrete stains, brick) only speckles at distance.
		rm = mix(rm, vec3(0.5, 0.46, 0.42), smoothstep(12.0, 45.0, dist) * 0.65);
		vec3 inside = rm * (0.32 * (1.0 - city_night) + lit * lamp * mix(0.35, 2.0, city_night));
		vec3 curtain_col = vec3(0.62, 0.56, 0.46) * (0.5 + 0.5 * h2);
		inside = mix(inside, curtain_col * (0.25 * (1.0 - city_night) + lit * lamp * mix(0.3, 1.4, city_night)), curtain * 0.65);
		float trans = (1.0 - fres) * (1.0 - shutters) * (1.0 - bars);

		// Glass: dark, smooth dielectric (reflections from sky / SSR).
		alb = mix(alb, vec3(0.015, 0.018, 0.02), win);
		rough = mix(rough, 0.04, win * (1.0 - bars));
		emit += inside * win * trans;
		// Glazing bars and shutters.
		vec3 shut = vec3(0.3, 0.36, 0.28) * (0.7 + 0.3 * step(0.5, fract(inner_v * 9.0)));
		alb = mix(alb, shut, win * shutters);
		rough = mix(rough, 0.7, win * shutters);
		alb = mix(alb, frame_color * 0.9, win * bars * (1.0 - shutters));
		rough = mix(rough, 0.5, win * bars * (1.0 - shutters));
		// Reveal (jambs, sill, lintel): plaster in shade.
		float lintel = step(0.0, tray.y) * reveal;
		alb = mix(alb, plaster * 0.9, reveal);
		ao *= 1.0 - reveal * (0.35 + 0.25 * lintel);
		alb = mix(alb, frame_color * 0.9, frame * 0.85);
		alb = mix(alb, plaster * 1.18 + 0.03, sill);
		ao *= 1.0 - 0.4 * win * smoothstep(0.85, 1.0, inner_v);
	}

	// Ground floor.
	if (v <= ground_top && kind <= 1 && bays >= 1.0) {
		vec2 cell = vec2(bay, -1.0) + seed * 57.0;
		float h1 = hash12(cell);
		if (shop) {
			float glass = band(fu, 0.07, 0.93, aa / bw) * band(v, 0.18, 2.75, aa);
			// Named shop board (Turkish shop signs) over the shop front.
			float sign_band = band(v, 2.95, 3.6, aa) * band(fu, 0.03, 0.97, aa / bw);
			float sidx = floor(hash12(cell + 4.0) * 64.0);
			vec2 tile = vec2(mod(sidx, 4.0), floor(sidx / 4.0));
			vec2 sl = vec2((fu - 0.03) / 0.94, (3.6 - v) / 0.65);
			// Wall u runs left-to-right or right-to-left depending on the
			// footprint winding: read the text the right way round.
			float mirror = dot(Tv, cross(-Nv, Bv)) < 0.0 ? -1.0 : 1.0;
			sl.x = mirror < 0.0 ? 1.0 - sl.x : sl.x;
			vec2 suv_s = (tile + clamp(sl, vec2(0.004, 0.01), vec2(0.996, 0.99))) / vec2(4.0, 16.0);
			// Gradients from the continuous wall coordinates (fract() jumps at bay edges).
			vec2 sdx = dFdx(vec2(mirror * u / (bw * 0.94), -v / 0.65)) / vec2(4.0, 16.0);
			vec2 sdy = dFdy(vec2(mirror * u / (bw * 0.94), -v / 0.65)) / vec2(4.0, 16.0);
			vec3 sign_col = textureGrad(sign_atlas, suv_s, sdx, sdy).rgb;
			// Shop interior seen through the window.
			vec2 suv = room_uv(vec2((fu - 0.07) / 0.86, (v - 0.18) / 2.57), tray, bw * 0.86, 2.57);
			vec3 shop_room = hash12(cell + 5.0) < 0.5 ? textureLod(room_a, suv, room_lod).rgb : textureLod(room_b, suv, room_lod).rgb;
			float open = step(0.25, h1);
			vec3 inside = shop_room * (0.3 + open * mix(0.25, 1.1, city_night)) * vec3(1.0, 0.92, 0.82);
			alb = mix(alb, vec3(0.08, 0.08, 0.085), band(fu, 0.04, 0.96, aa / bw) * band(v, 0.0, 2.85, aa) - glass);
			alb = mix(alb, vec3(0.015, 0.017, 0.02), glass);
			alb = mix(alb, sign_col, sign_band);
			rough = mix(rough, 0.04, glass);
			rough = mix(rough, 0.32, sign_band);
			emit += inside * glass * (1.0 - fres);
			// Most boards are light boxes, lit from dusk.
			emit += sign_col * sign_band * city_night * 1.1 * step(0.2, h1);
		} else {
			float door = step(0.82, h1) * band(fu, 0.3, 0.7, aa / bw) * band(v, 0.0, 2.6, aa);
			float win = (1.0 - step(0.82, h1)) * band(fu, 0.28, 0.72, aa / bw) * band(v, 1.0, 2.6, aa);
			alb = mix(alb, vec3(0.2, 0.13, 0.08), door);
			rough = mix(rough, 0.55, door);
			alb = mix(alb, glass_color * 1.4, win);
			// Iron window guards.
			alb = mix(alb, vec3(0.04), win * band(fract(u * 6.0), 0.0, 0.12, 0.05));
			rough = mix(rough, 0.08, win);
		}
		// Plinth.
		alb = mix(alb, plaster * 0.62, band(v, 0.0, 0.35, aa) * (shop ? 0.0 : 1.0));
	}

	// Relief normal (fades out with distance, where it would only alias).
	float k = relief_strength * (1.0 - smoothstep(25.0, 110.0, dist));
	if (k > 0.001) {
		float e = 0.02;
		vec2 p0 = vec2(u, v);
		float r0 = relief(p0, H, kind, bw, storeys, ground_top, has_windows, wx0, wy1);
		float ru = relief(p0 + vec2(e, 0.0), H, kind, bw, storeys, ground_top, has_windows, wx0, wy1);
		float rv = relief(p0 + vec2(0.0, e), H, kind, bw, storeys, ground_top, has_windows, wx0, wy1);
		vec2 g = vec2(ru - r0, rv - r0) / e;
		g = clamp(g, vec2(-3.0), vec2(3.0)) * k;
		NORMAL = normalize(Nv - g.x * Tv - g.y * Bv);
	}

	ALBEDO = clamp(alb, 0.0, 1.0);
	ROUGHNESS = rough;
	METALLIC = metal;
	AO = ao;
	AO_LIGHT_AFFECT = 0.6;
	EMISSION = emit;
}
